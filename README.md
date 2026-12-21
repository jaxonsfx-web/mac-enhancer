# NeuralEnhancer — Apple Silicon Visual Enhancement Engine

Practical neural + classical image/video enhancer for **fanless MacBook Air** (M1/M2/M3/M4).  
All UI controls drive real processing. Classical Metal path always works; Core ML Real-ESRGAN path activates when a model is present.

Also includes a **Python CLI / studio** path for CLT-only machines and a quarantined `vendor/nvidia-src` reference from the NVIDIA/Qt-era desktop.

See **[INTEGRATION.md](INTEGRATION.md)** for the full port plan.

---

## 1. Create the Xcode project (exact steps)

1. **Xcode → File → New → Project**
2. **macOS → App**
3. Product Name: `NeuralEnhancer`
4. Interface: **SwiftUI**
5. Language: **Swift**
6. Minimum Deployments: **macOS 14.0**

### Add source
Drag `App/`, `UI/`, `Engine/`, `Shaders/`, `Models/`, `Tools/` into the project with target membership **NeuralEnhancer**.

### Frameworks
Metal, MetalKit, CoreML, Vision, AVFoundation, CoreImage, CoreVideo, UniformTypeIdentifiers, AppKit

### Build
Destination: **My Mac** (Apple Silicon) → ⌘B then ⌘R

---

## 2. Convert & install a Real-ESRGAN model

```bash
cd Tools
python3 -m venv .venv && source .venv/bin/activate
pip install torch coremltools pillow numpy
python3 convert_model.py
mkdir -p ~/Library/Application\ Support/NeuralEnhancer/Models
cp -R RealESRGAN.mlpackage ~/Library/Application\ Support/NeuralEnhancer/Models/
```

---

## 3. Python CLI (no Xcode required)

```bash
cd python
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
export PYTHONPATH=.
python scripts/smoke_coreml.py
python -m neuralenhancer.studio.cli probe -i /path/to/video.mp4
python -m neuralenhancer.studio.cli upscale -i in.png -o out.png --scale 4
```

Models: `~/Library/Application Support/NeuralEnhancer/Models/` or `./Models/`.

---

## 4. Vendor quarantine

`vendor/nvidia-src/` holds the upstream NVIDIA/Qt tree for **reference only**.  
Do not import CUDA/NGX/Qt modules into `python/neuralenhancer`.

Portable patterns: jobs, paths, naming, settings, ffmpeg helpers, Core ML runner.

---

## 5. Honest limits

- Not NVIDIA DLSS (no engine motion vectors).
- Video temporal consistency is basic (per-frame).
- Real-time 4K neural preview is not the design target.


## Experimental MLX neural-rendering backend

The project now pins the upstream MLX-DLSS Swift package at revision `0ca2dea` and requires macOS 26 / Xcode Swift 6.2 for this backend.

Prepare the neural model locally (the DLL is not included):

```bash
./scripts/prepare-dlss-model.sh /path/to/nvngx_dlssnr.dll
```

The prepared model is written to `Models/NR.dlss`. Do not commit the DLL, extracted weights, or model package. This is an experimental Apple Silicon port, not NVIDIA's official DLSS runtime and not guaranteed to match NVIDIA output.
