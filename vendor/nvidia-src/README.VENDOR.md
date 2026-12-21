# Quarantined upstream (NVIDIA / Qt-era desktop)

This tree is **reference only**. Do not import CUDA, NGX, or Qt modules into `python/neuralenhancer`.

## Safe to port patterns from
- `core/ffmpeg/` — probe, mux, encode, preview
- `core/jobs.py`, `batch_progress.py`, `naming.py`, `disk_paths.py`
- `settings/` — models, presets, storage

## Exclude from macOS runtime
- `*cuda_pipeline*`, `*cuda_transfer*`
- `ngx_runtime.py`, heavy `neural_bridge.py`
- `desktop/` (Qt/QML), `live/mpv_embed.py`, `win_frameless.py`
- native CUDA frame-interpolation paths

Runtime code lives under `python/neuralenhancer/` and Swift under `App/`, `Engine/`, `UI/`, `Shaders/`.
