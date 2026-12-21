# Integrating vendor NVIDIA/Qt sources into NeuralEnhancer

## Layout
- `vendor/nvidia-src/` — quarantined upstream (reference only)
- `python/neuralenhancer/` — macOS runtime (ffmpeg, jobs, settings, Core ML)
- `App/`, `Engine/`, `UI/`, `Shaders/` — Swift / Metal / Core ML app

## Portable modules copied
- `core/jobs`, `batch_progress`, `naming`, `disk_paths`, `app_log`, `cache_cleanup`
- `core/ffmpeg/*` (CREATE_NO_WINDOW stripped)
- `settings/*`

## Excluded from runtime
CUDA pipelines, NGX, Qt desktop, MPV embed, Windows frameless helpers.

## CLI
```bash
cd python
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
export PYTHONPATH=.
python scripts/smoke_coreml.py
python -m neuralenhancer.studio.cli probe -i /path/to/video.mp4
python -m neuralenhancer.studio.cli upscale -i in.png -o out.png --scale 4
```

Place `RealESRGAN.mlpackage` in `~/Library/Application Support/NeuralEnhancer/Models/` or `./Models/`.
