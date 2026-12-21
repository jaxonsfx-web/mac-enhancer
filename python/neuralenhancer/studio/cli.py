"""NeuralEnhancer CLI — Core ML upscale + ffmpeg probe/video (no CUDA)."""
from __future__ import annotations

import argparse
import sys
from pathlib import Path


def cmd_probe(args: argparse.Namespace) -> int:
    from neuralenhancer.upscale.video_pipeline import probe_video
    from neuralenhancer.core.paths import FFPROBE
    import subprocess

    path = Path(args.input)
    if not path.exists():
        print(f"not found: {path}", file=sys.stderr)
        return 1

    if args.json:
        cmd = [FFPROBE, "-v", "quiet", "-print_format", "json",
               "-show_format", "-show_streams", str(path)]
        try:
            print(subprocess.check_output(cmd, text=True))
        except FileNotFoundError:
            print("ffprobe not found; brew install ffmpeg or set NE_FFPROBE", file=sys.stderr)
            return 2
        return 0

    try:
        info = probe_video(path)
    except Exception as e:
        print(f"probe failed: {e}", file=sys.stderr)
        return 1
    print(f"file:     {path}")
    print(f"video:    {info.width}x{info.height} {info.codec}")
    print(f"fps:      {info.fps:.3f}")
    print(f"duration: {info.duration:.2f}s")
    print(f"frames:   ~{info.frame_count}")
    print(f"audio:    {'yes' if info.has_audio else 'no'}")
    return 0


def cmd_upscale(args: argparse.Namespace) -> int:
    from PIL import Image
    from neuralenhancer.upscale.coreml_runner import CoreMLUpscaler

    src = Path(args.input)
    dst = Path(args.output)
    if not src.exists():
        print(f"not found: {src}", file=sys.stderr)
        return 1
    img = Image.open(src).convert("RGB")
    runner = CoreMLUpscaler(Path(args.model) if args.model else None)
    print(f"model: {'yes — ' + str(runner.model_path) if runner.available else 'no (Lanczos fallback)'}")
    out = runner.upscale_image(img, scale=args.scale, intensity=args.intensity)
    dst.parent.mkdir(parents=True, exist_ok=True)
    out.save(dst)
    print(f"wrote {dst} ({out.width}x{out.height})")
    return 0


def cmd_upscale_video(args: argparse.Namespace) -> int:
    from neuralenhancer.core.jobs import Cancelled, JobController
    from neuralenhancer.upscale.video_pipeline import upscale_video

    src = Path(args.input)
    dst = Path(args.output)
    if not src.exists():
        print(f"not found: {src}", file=sys.stderr)
        return 1

    ctrl = JobController()

    def on_progress(p: float, msg: str) -> None:
        pct = int(p * 100)
        print(f"[{pct:3d}%] {msg}", flush=True)

    try:
        out = upscale_video(
            src,
            dst,
            scale=args.scale,
            intensity=args.intensity,
            model_path=Path(args.model) if args.model else None,
            max_frames=args.max_frames,
            controller=ctrl,
            progress=on_progress,
            keep_audio=not args.no_audio,
        )
    except Cancelled:
        print("cancelled", file=sys.stderr)
        return 130
    except Exception as e:
        print(f"failed: {e}", file=sys.stderr)
        return 1
    print(f"done → {out}")
    return 0


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(
        prog="neuralenhancer",
        description="Apple Silicon neural enhance CLI (Core ML + ffmpeg)",
    )
    sub = p.add_subparsers(dest="cmd", required=True)

    probe = sub.add_parser("probe", help="Probe media with ffprobe")
    probe.add_argument("-i", "--input", required=True)
    probe.add_argument("--json", action="store_true")
    probe.set_defaults(func=cmd_probe)

    up = sub.add_parser("upscale", help="Upscale a still image")
    up.add_argument("-i", "--input", required=True)
    up.add_argument("-o", "--output", required=True)
    up.add_argument("--scale", type=float, default=4.0)
    up.add_argument("--intensity", type=float, default=1.0)
    up.add_argument("--model", default=None, help="path to .mlpackage")
    up.set_defaults(func=cmd_upscale)

    vid = sub.add_parser("upscale-video", help="Upscale video frame-by-frame (Air-friendly)")
    vid.add_argument("-i", "--input", required=True)
    vid.add_argument("-o", "--output", required=True)
    vid.add_argument("--scale", type=float, default=2.0, help="default 2.0 (4x is heavy on Air)")
    vid.add_argument("--intensity", type=float, default=1.0)
    vid.add_argument("--model", default=None, help="path to .mlpackage")
    vid.add_argument("--max-frames", type=int, default=None, help="limit frames (smoke tests)")
    vid.add_argument("--no-audio", action="store_true", help="drop source audio")
    vid.set_defaults(func=cmd_upscale_video)

    args = p.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
