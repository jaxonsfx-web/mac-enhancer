"""NeuralEnhancer CLI — Core ML upscale + ffmpeg probe (no CUDA)."""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path


def cmd_probe(args: argparse.Namespace) -> int:
    from neuralenhancer.core.paths import FFPROBE
    import subprocess

    path = Path(args.input)
    if not path.exists():
        print(f"not found: {path}", file=sys.stderr)
        return 1
    cmd = [FFPROBE, "-v", "quiet", "-print_format", "json", "-show_format", "-show_streams", str(path)]
    try:
        out = subprocess.check_output(cmd, text=True)
    except FileNotFoundError:
        print("ffprobe not found; install ffmpeg (brew install ffmpeg) or set NE_FFPROBE", file=sys.stderr)
        return 2
    except subprocess.CalledProcessError as e:
        print(f"ffprobe failed: {e}", file=sys.stderr)
        return 1
    if args.json:
        print(out)
    else:
        data = json.loads(out)
        fmt = data.get("format", {})
        print(f"file: {path}")
        print(f"format: {fmt.get('format_name')}  duration: {fmt.get('duration')}s")
        for s in data.get("streams", []):
            if s.get("codec_type") == "video":
                print(f"video: {s.get('width')}x{s.get('height')} {s.get('codec_name')}")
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


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(prog="neuralenhancer", description="Apple Silicon neural enhance CLI")
    sub = p.add_subparsers(dest="cmd", required=True)

    probe = sub.add_parser("probe", help="ffprobe media")
    probe.add_argument("-i", "--input", required=True)
    probe.add_argument("--json", action="store_true")
    probe.set_defaults(func=cmd_probe)

    up = sub.add_parser("upscale", help="upscale image via Core ML or Lanczos")
    up.add_argument("-i", "--input", required=True)
    up.add_argument("-o", "--output", required=True)
    up.add_argument("--scale", type=float, default=4.0)
    up.add_argument("--intensity", type=float, default=1.0)
    up.add_argument("--model", default=None, help="path to .mlpackage")
    up.set_defaults(func=cmd_upscale)

    args = p.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
