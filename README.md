# NeuralEnhancer — Real-ESRGAN for Apple Silicon

NeuralEnhancer is a native macOS image and video enhancer. It uses the BSD-3-Clause Real-ESRGAN x4plus model through Core ML, with Apple Neural Engine acceleration when available.

## Requirements

- Apple Silicon Mac (M-series recommended)
- macOS 15 or later
- Xcode 16 or later
- XcodeGen

## Build

```bash
brew install xcodegen
cd ~/mac-enhancer
git pull --ff-only origin main
xcodegen generate
open NeuralEnhancer.xcodeproj
```

Choose the NeuralEnhancer scheme, select **My Mac**, then build with ⌘B.

## Model installation

No NVIDIA DLL or manual model preparation is required. On the first Enhance or Export video action, the app downloads the Real-ESRGAN x4plus Core ML package, verifies its SHA-256 checksum, extracts it, compiles it for macOS, and stores it in:

`~/Library/Application Support/NeuralEnhancer/Models/`

The model is approximately 31 MB. An internet connection is required for the first download; subsequent runs use the installed model.

Model source: [VincentGOURBIN/RealESRGAN-CoreML](https://huggingface.co/VincentGOURBIN/RealESRGAN-CoreML). The converted model and original Real-ESRGAN weights are BSD-3-Clause licensed.

## Processing

- Image enhancement: Real-ESRGAN x4plus neural inference with tiled processing.
- Video enhancement: frame-by-frame Core ML inference, H.264 output, and optional source-audio muxing when FFmpeg is installed.
- Scale: model output is resized to the selected output scale (1×, 1.5×, 2×, or 4×).
- Performance presets adjust tile size to manage memory on fanless Apple Silicon Macs.

Real-ESRGAN is a neural super-resolution model. It is not NVIDIA DLSS and does not reproduce DLSS frame generation, temporal reconstruction, or NVIDIA's proprietary rendering pipeline. Output quality and speed vary by source content and hardware.

## Privacy

The model is downloaded from Hugging Face on first use and stored locally. User images and videos are processed locally by Core ML; the app does not upload media to a remote inference service.
