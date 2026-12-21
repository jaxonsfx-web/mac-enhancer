# Integrating vendor NVIDIA/Qt sources into NeuralEnhancer

## Layout
- `vendor/nvidia-src/` — quarantined upstream (reference only)
- `python/neuralenhancer/` — macOS runtime (ffmpeg, jobs, settings, Core ML)
- `App/`, `Engine/`, `UI/`, `Shaders/` — Swift / Metal / Core ML app

## Portable modules
- `core/jobs`, `naming`, `paths`
- `upscale/coreml_runner.py` — RealESRGAN.mlpackage
- `upscale/video_pipeline.py` — ffmpeg → Core ML → encode (no CUDA)

## Excluded from runtime
CUDA pipelines, NGX, Qt desktop, MPV embed, Windows frameless helpers.

## CLI

```bash
cd python
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
export PYTHONPATH=.

python scripts/smoke_coreml.py
python -m neuralenhancer.studio.cli probe -i clip.mp4
python -m neuralenhancer.studio.cli upscale -i in.png -o out.png --scale 4

# Video (prefer --scale 2 on fanless Air)
python -m neuralenhancer.studio.cli upscale-video -i clip.mp4 -o out.mp4 --scale 2
# Smoke: first 24 frames only
python -m neuralenhancer.studio.cli upscale-video -i clip.mp4 -o out.mp4 --scale 2 --max-frames 24
```

Place `RealESRGAN.mlpackage` in `~/Library/Application Support/NeuralEnhancer/Models/` or `./Models/`.

### Video pipeline notes
1. ffprobe metadata  
2. Extract PNG frames (one pass)  
3. Per-frame Core ML or Lanczos  
4. Encode H.264 via **h264_videotoolbox** if available, else **libx264**  
5. Optional AAC audio mux from source  

One frame in flight; `JobController` supports cancel. Disk-backed frames keep unified memory pressure low on 16 GB Air.
