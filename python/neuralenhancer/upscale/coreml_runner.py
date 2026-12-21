"""Core ML Real-ESRGAN runner for Apple Silicon (no CUDA).

Expects RealESRGAN.mlpackage under Models/ or NE_MODELS.
Falls back to Lanczos if coremltools native libs or the model are unavailable.
"""
from __future__ import annotations

import os
import warnings
from pathlib import Path
from typing import Optional

# coremltools on bleeding-edge CPython (e.g. 3.14) often lacks libcoremlpython.
ct = None
try:
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        import coremltools as _ct  # type: ignore
    try:
        from coremltools.libcoremlpython import _MLModelProxy  # type: ignore  # noqa: F401
        ct = _ct
    except Exception:
        ct = None
except Exception:
    ct = None

from ..core.paths import MODELS


class CoreMLUpscaler:
    def __init__(self, model_path: Optional[Path] = None) -> None:
        self.model = None
        self.model_path: Optional[Path] = None
        self.tile = 256
        self.scale = 4
        path = model_path or self._discover()
        if path is not None and ct is not None:
            self._load(path)

    @property
    def available(self) -> bool:
        return self.model is not None

    def _discover(self) -> Optional[Path]:
        names = (
            "RealESRGAN.mlpackage",
            "realesr-general-x4v3.mlpackage",
            "RealESRGAN_x4.mlpackage",
        )
        search = [
            MODELS,
            Path(os.environ.get("NE_MODELS", "")),
            Path.cwd() / "Models",
            Path.cwd().parent / "Models",
        ]
        for root in search:
            if not root or not Path(root).is_dir():
                continue
            for name in names:
                p = Path(root) / name
                if p.exists():
                    return p
        return None

    def _load(self, path: Path) -> None:
        assert ct is not None
        try:
            self.model = ct.models.MLModel(str(path))
            self.model_path = path
            self.tile = 256
            self.scale = 4
        except Exception as e:
            print(f"[CoreML] could not load {path.name}: {e}")
            self.model = None
            self.model_path = None

    def upscale_image(self, image, scale: float = 4.0, intensity: float = 1.0):
        """Upscale a PIL Image. Falls back to Lanczos if no model."""
        from PIL import Image

        if not isinstance(image, Image.Image):
            raise TypeError("expected PIL.Image.Image")

        classical = image.resize(
            (max(1, int(image.width * scale)), max(1, int(image.height * scale))),
            Image.Resampling.LANCZOS,
        )
        if self.model is None or intensity <= 0:
            return classical

        neural = self._infer_tiled(image)
        if neural is None:
            return classical
        if abs(scale - float(self.scale)) > 0.05:
            neural = neural.resize(classical.size, Image.Resampling.LANCZOS)
        if intensity >= 0.999:
            return neural
        return Image.blend(classical.convert("RGB"), neural.convert("RGB"), intensity)

    def _infer_tiled(self, image):
        from PIL import Image
        import numpy as np

        if self.model is None:
            return None
        w, h = image.size
        tw, th = self.tile, self.tile
        out_scale = self.scale
        out = Image.new("RGB", (w * out_scale, h * out_scale))
        try:
            for y in range(0, h, th):
                for x in range(0, w, tw):
                    tile = image.crop((x, y, min(x + tw, w), min(y + th, h)))
                    if tile.size != (tw, th):
                        padded = Image.new("RGB", (tw, th))
                        padded.paste(tile, (0, 0))
                        tile = padded
                    pred = None
                    for key in ("image", "input", "x"):
                        try:
                            pred = self.model.predict({key: tile})
                            break
                        except Exception:
                            continue
                    if pred is None:
                        return None
                    out_img = None
                    for v in pred.values():
                        if hasattr(v, "size") and hasattr(v, "mode"):
                            out_img = v
                            break
                        if hasattr(v, "shape"):
                            a = np.array(v)
                            if a.ndim == 4:
                                a = a[0]
                            if a.shape[0] in (1, 3):
                                a = np.transpose(a, (1, 2, 0))
                            if a.max() > 1.5:
                                a = np.clip(a, 0, 255).astype(np.uint8)
                            else:
                                a = np.clip(a * 255.0, 0, 255).astype(np.uint8)
                            out_img = Image.fromarray(a[..., :3] if a.shape[-1] >= 3 else a)
                            break
                    if out_img is None:
                        return None
                    vw = min(tw, w - x) * out_scale
                    vh = min(th, h - y) * out_scale
                    out.paste(out_img.crop((0, 0, vw, vh)), (x * out_scale, y * out_scale))
            return out
        except Exception as e:
            print(f"[CoreML] inference failed, using Lanczos: {e}")
            return None
