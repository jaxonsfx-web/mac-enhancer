#!/usr/bin/env python3
"""
Real-ESRGAN realesr-general-x4v3 → Core ML (FP16 ML Program)

Upstream: xinntao/Real-ESRGAN (BSD-3-Clause)
Model:   realesr-general-x4v3.pth (SRVGGNetCompact, ×4)

Usage:
  python3 convert_model.py
  # produces RealESRGAN.mlpackage in the current directory

Requires:
  pip install torch coremltools pillow numpy

Notes for NeuralEnhancer:
  - Fixed 256×256 RGB input, 1024×1024 RGB output
  - Input normalised 0…1 (scale=1/255 on ImageType)
  - Output is float 0…1 (we clamp inside the network)
  - Prefer .cpuAndNeuralEngine on M-series Air
"""

from __future__ import annotations
import os
import sys
import urllib.request
from pathlib import Path

import torch
import torch.nn as nn
import torch.nn.functional as F
import coremltools as ct

WEIGHTS_URL = "https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.5.0/realesr-general-x4v3.pth"
WEIGHTS_FILE = "realesr-general-x4v3.pth"
OUTPUT_PACKAGE = "RealESRGAN.mlpackage"
TILE = 256
SCALE = 4


class SRVGGNetCompact(nn.Module):
    """Minimal SRVGGNetCompact matching realesr-general-x4v3 topology."""

    def __init__(self, num_in_ch: int = 3, num_out_ch: int = 3,
                 num_feat: int = 64, num_conv: int = 32, upscale: int = 4):
        super().__init__()
        self.upscale = upscale
        self.body = nn.ModuleList()
        self.body.append(nn.Conv2d(num_in_ch, num_feat, 3, 1, 1))
        self.body.append(nn.PReLU(num_parameters=num_feat))
        for _ in range(num_conv):
            self.body.append(nn.Conv2d(num_feat, num_feat, 3, 1, 1))
            self.body.append(nn.PReLU(num_parameters=num_feat))
        self.body.append(nn.Conv2d(num_feat, num_out_ch * (upscale ** 2), 3, 1, 1))

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        out = x
        for layer in self.body:
            out = layer(out)
        out = F.pixel_shuffle(out, self.upscale)
        base = F.interpolate(x, scale_factor=self.upscale, mode="nearest")
        return (out + base).clamp(0.0, 1.0)


def download_weights(path: Path) -> None:
    if path.exists():
        print(f"[skip] weights already present: {path}")
        return
    print(f"[download] {WEIGHTS_URL}")
    urllib.request.urlretrieve(WEIGHTS_URL, path)
    print(f"[ok] saved {path}")


def load_network(weights_path: Path) -> SRVGGNetCompact:
    net = SRVGGNetCompact(num_feat=64, num_conv=32, upscale=SCALE)
    ckpt = torch.load(weights_path, map_location="cpu")
    state = ckpt["params"] if isinstance(ckpt, dict) and "params" in ckpt else ckpt
    net.load_state_dict(state, strict=True)
    net.eval()
    return net


def convert(net: SRVGGNetCompact, out_path: Path) -> None:
    example = torch.rand(1, 3, TILE, TILE)
    with torch.no_grad():
        traced = torch.jit.trace(net, example)
        traced = torch.jit.freeze(traced)

    print("[convert] Core ML ML Program (FP16)…")
    mlmodel = ct.convert(
        traced,
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.macOS14,
        compute_precision=ct.precision.FLOAT16,
        inputs=[
            ct.ImageType(
                name="image",
                shape=(1, 3, TILE, TILE),
                scale=1 / 255.0,
                bias=[0, 0, 0],
                color_layout=ct.colorlayout.RGB,
            )
        ],
        outputs=[
            ct.ImageType(
                name="output",
                color_layout=ct.colorlayout.RGB,
            )
        ],
    )
    mlmodel.author = "NeuralEnhancer (converted from xinntao/Real-ESRGAN)"
    mlmodel.license = "BSD-3-Clause"
    mlmodel.short_description = "realesr-general-x4v3 ×4 super-resolution (SRVGGNetCompact)"
    mlmodel.version = "0.2.5.0"

    if out_path.exists():
        import shutil
        shutil.rmtree(out_path)
    mlmodel.save(str(out_path))
    print(f"[ok] wrote {out_path.resolve()}")


def main() -> int:
    root = Path.cwd()
    weights = root / WEIGHTS_FILE
    out = root / OUTPUT_PACKAGE

    try:
        download_weights(weights)
        net = load_network(weights)
        convert(net, out)
    except Exception as exc:
        print(f"[error] {exc}", file=sys.stderr)
        return 1

    print("\nNext steps:")
    print("  1. Drag RealESRGAN.mlpackage into Xcode → Models group")
    print("  2. Target Membership → NeuralEnhancer")
    print("  3. Or copy to ~/Library/Application Support/NeuralEnhancer/Models/")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
