#!/usr/bin/env python3
"""Smoke test: package imports + optional model presence."""
from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

def main() -> int:
    from neuralenhancer.core import paths
    print("FFMPEG ", paths.FFMPEG)
    print("FFPROBE", paths.FFPROBE)
    print("MODELS ", paths.MODELS)
    try:
        from neuralenhancer.upscale.coreml_runner import CoreMLUpscaler
        u = CoreMLUpscaler()
        print("CoreML model available:", u.available, u.model_path)
    except Exception as e:
        print("CoreML runner:", e)
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
