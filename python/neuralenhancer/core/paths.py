"""macOS path roots for NeuralEnhancer Python tooling."""
from __future__ import annotations

import os
import shutil
from pathlib import Path


def _which(name: str, fallback: str) -> str:
    found = shutil.which(name)
    return found if found else fallback


FFMPEG = os.environ.get("NE_FFMPEG", _which("ffmpeg", "/opt/homebrew/bin/ffmpeg"))
FFPROBE = os.environ.get("NE_FFPROBE", _which("ffprobe", "/opt/homebrew/bin/ffprobe"))

APP_SUPPORT = Path.home() / "Library" / "Application Support" / "NeuralEnhancer"
APP_SUPPORT.mkdir(parents=True, exist_ok=True)

MODELS = Path(os.environ.get("NE_MODELS", str(APP_SUPPORT / "Models")))
MODELS.mkdir(parents=True, exist_ok=True)

JOBS = APP_SUPPORT / "Jobs"
JOBS.mkdir(parents=True, exist_ok=True)

APP_TEMP = APP_SUPPORT / "Temp"
APP_TEMP.mkdir(parents=True, exist_ok=True)
