# Build NeuralEnhancer

Requirements: Apple Silicon recommended, macOS 15+, Xcode 16+, and XcodeGen.

```bash
brew install xcodegen
cd ~/mac-enhancer
git pull --ff-only origin main
xcodegen generate
open NeuralEnhancer.xcodeproj
```

In Xcode, select **NeuralEnhancer** and **My Mac**, then press ⌘B.

## Neural model

No manual model setup is required. On the first Enhance or Export video action, the app downloads the BSD-3-Clause Real-ESRGAN x4plus Core ML model from Hugging Face, verifies its SHA-256 checksum, extracts and compiles it, and installs it in:

`~/Library/Application Support/NeuralEnhancer/Models/`

The model is approximately 31 MB. An internet connection is required once. Later runs use the local compiled model. No NVIDIA DLL, NVIDIA runtime, or MLX-DLSS package is used.

## Processing

- Images: tiled Real-ESRGAN x4plus inference using Core ML.
- Videos: sequential frame extraction, Core ML inference, H.264 encoding, and optional audio muxing if FFmpeg is installed.
- Apple Neural Engine is selected through Core ML when available, with Core ML-managed fallback to CPU.

This is a Real-ESRGAN based enhancer, not an exact implementation of NVIDIA DLSS.
