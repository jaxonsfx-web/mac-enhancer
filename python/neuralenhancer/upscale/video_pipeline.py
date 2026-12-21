"""ffmpeg decode → Core ML (or Lanczos) per-frame upscale → ffmpeg encode.

Designed for fanless Apple Silicon MacBook Air:
- One frame in flight (low memory)
- Periodic yields / cancel checks
- No CUDA / NVENC; uses libx264 or VideoToolbox when available
"""
from __future__ import annotations

import json
import shutil
import subprocess
import tempfile
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Optional

from PIL import Image

from ..core.jobs import Cancelled, JobController
from ..core.paths import APP_TEMP, FFMPEG, FFPROBE
from .coreml_runner import CoreMLUpscaler


ProgressCb = Callable[[float, str], None]


@dataclass
class VideoInfo:
    width: int
    height: int
    fps: float
    duration: float
    frame_count: int
    codec: str
    has_audio: bool


def probe_video(path: Path) -> VideoInfo:
    cmd = [
        FFPROBE, "-v", "quiet", "-print_format", "json",
        "-show_format", "-show_streams", str(path),
    ]
    try:
        raw = subprocess.check_output(cmd, text=True)
    except FileNotFoundError as e:
        raise RuntimeError(
            f"ffprobe not found ({FFPROBE}). Install ffmpeg (brew install ffmpeg) "
            "or set NE_FFPROBE."
        ) from e
    data = json.loads(raw)
    vstreams = [s for s in data.get("streams", []) if s.get("codec_type") == "video"]
    if not vstreams:
        raise RuntimeError(f"No video stream in {path}")
    vs = vstreams[0]
    width = int(vs.get("width") or 0)
    height = int(vs.get("height") or 0)
    fps = 30.0
    for key in ("avg_frame_rate", "r_frame_rate"):
        rate = vs.get(key) or "0/1"
        if "/" in rate:
            num, den = rate.split("/", 1)
            try:
                if float(den) != 0:
                    fps = float(num) / float(den)
                    if fps > 0:
                        break
            except ValueError:
                pass
    duration = float(data.get("format", {}).get("duration") or vs.get("duration") or 0)
    nframes = vs.get("nb_frames")
    try:
        frame_count = int(nframes) if nframes and nframes != "N/A" else max(1, int(duration * fps))
    except (TypeError, ValueError):
        frame_count = max(1, int(duration * fps))
    has_audio = any(s.get("codec_type") == "audio" for s in data.get("streams", []))
    return VideoInfo(
        width=width,
        height=height,
        fps=fps or 30.0,
        duration=duration,
        frame_count=frame_count,
        codec=str(vs.get("codec_name") or "unknown"),
        has_audio=has_audio,
    )


def _encoder_args(width: int, height: int, fps: float, crf: int = 18) -> list[str]:
    """Prefer VideoToolbox H.264 on Apple Silicon; fall back to libx264."""
    try:
        help_out = subprocess.check_output(
            [FFMPEG, "-hide_banner", "-encoders"], text=True, stderr=subprocess.STDOUT
        )
        has_vt = "h264_videotoolbox" in help_out
    except Exception:
        has_vt = False

    args = ["-c:v"]
    if has_vt:
        args += ["h264_videotoolbox", "-allow_sw", "1", "-q:v", "65"]
    else:
        args += ["libx264", "-preset", "medium", "-crf", str(crf)]
    args += ["-pix_fmt", "yuv420p", "-r", f"{fps:.6f}"]
    return args


def upscale_video(
    input_path: Path,
    output_path: Path,
    *,
    scale: float = 2.0,
    intensity: float = 1.0,
    model_path: Optional[Path] = None,
    max_frames: Optional[int] = None,
    controller: Optional[JobController] = None,
    progress: Optional[ProgressCb] = None,
    keep_audio: bool = True,
) -> Path:
    """Upscale every frame. Writes H.264 MP4. Raises Cancelled on stop."""
    input_path = Path(input_path)
    output_path = Path(output_path)
    if not input_path.exists():
        raise FileNotFoundError(input_path)

    ctrl = controller or JobController()
    report = progress or (lambda _p, _m: None)

    report(0.0, "Probing…")
    info = probe_video(input_path)
    total = info.frame_count if max_frames is None else min(info.frame_count, max_frames)
    if total <= 0:
        total = 1

    out_w = max(2, int(info.width * scale) // 2 * 2)
    out_h = max(2, int(info.height * scale) // 2 * 2)

    runner = CoreMLUpscaler(model_path)
    mode = f"Core ML ({runner.model_path.name})" if runner.available else "Lanczos fallback"
    report(0.02, f"{info.width}x{info.height} → ~{out_w}x{out_h} @ {info.fps:.2f}fps · {mode}")

    work = Path(tempfile.mkdtemp(prefix="ne_vid_", dir=str(APP_TEMP)))
    frames_in = work / "in"
    frames_out = work / "out"
    frames_in.mkdir()
    frames_out.mkdir()

    try:
        report(0.05, "Extracting frames…")
        extract = [
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-i", str(input_path),
            "-fps_mode", "passthrough",
        ]
        if max_frames is not None:
            extract += ["-frames:v", str(max_frames)]
        extract += [str(frames_in / "f_%06d.png")]
        _run(extract, ctrl)

        frame_files = sorted(frames_in.glob("f_*.png"))
        if not frame_files:
            raise RuntimeError("No frames extracted (ffmpeg produced empty set)")
        total = len(frame_files)

        for i, src in enumerate(frame_files):
            if ctrl.cancel.is_set():
                raise Cancelled("Stopped by user")
            img = Image.open(src).convert("RGB")
            out = runner.upscale_image(img, scale=scale, intensity=intensity)
            w, h = out.size
            ew, eh = w - (w % 2), h - (h % 2)
            if (ew, eh) != (w, h):
                out = out.crop((0, 0, ew, eh))
            dest = frames_out / src.name
            out.save(dest, format="PNG", optimize=False)
            if i % 4 == 0:
                time.sleep(0.002)
            report(0.08 + 0.80 * (i + 1) / total, f"Frame {i + 1}/{total}")

        report(0.90, "Encoding…")
        output_path.parent.mkdir(parents=True, exist_ok=True)
        encoded = work / "video_only.mp4"
        encode = [
            FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
            "-framerate", f"{info.fps:.6f}",
            "-i", str(frames_out / "f_%06d.png"),
            *_encoder_args(out_w, out_h, info.fps),
            "-an",
            str(encoded),
        ]
        _run(encode, ctrl)

        if keep_audio and info.has_audio:
            report(0.96, "Muxing audio…")
            mux = [
                FFMPEG, "-y", "-hide_banner", "-loglevel", "error",
                "-i", str(encoded),
                "-i", str(input_path),
                "-map", "0:v:0", "-map", "1:a:0?",
                "-c:v", "copy", "-c:a", "aac", "-b:a", "192k",
                "-shortest",
                str(output_path),
            ]
            try:
                _run(mux, ctrl)
            except Exception:
                shutil.copy2(encoded, output_path)
        else:
            shutil.copy2(encoded, output_path)

        report(1.0, f"Wrote {output_path}")
        return output_path
    finally:
        shutil.rmtree(work, ignore_errors=True)


def _run(cmd: list[str], ctrl: JobController) -> None:
    if ctrl.cancel.is_set():
        raise Cancelled("Stopped by user")
    try:
        proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
    except FileNotFoundError as e:
        raise RuntimeError(
            f"ffmpeg not found ({FFMPEG}). Install via brew install ffmpeg or set NE_FFMPEG."
        ) from e
    ctrl.register(proc)
    try:
        while True:
            if ctrl.cancel.is_set():
                proc.terminate()
                raise Cancelled("Stopped by user")
            ret = proc.poll()
            if ret is not None:
                break
            time.sleep(0.05)
        stderr = (proc.stderr.read() if proc.stderr else b"").decode("utf-8", "replace")
        if ret != 0:
            raise RuntimeError(
                f"Command failed ({ret}): {' '.join(cmd[:6])}…\n{stderr[-2000:]}"
            )
    finally:
        ctrl.unregister(proc)
