# Build NeuralEnhancer

Requirements: Apple Silicon, macOS 26+, Xcode 26 / Swift 6.2+, and XcodeGen.

```bash
brew install xcodegen
cd ~/mac-enhancer
git pull origin main
xcodegen generate
open NeuralEnhancer.xcodeproj
```

In Xcode, select the **NeuralEnhancer** scheme and **My Mac**, then press ⌘B.

## Prepare the neural model

The app uses the upstream MLX-DLSS neural-rendering transformer. The weights are not included in this repository.

Obtain a compatible `nvngx_dlssnr.dll` through a source you are legally permitted to use, then run:

```bash
./scripts/prepare-dlss-model.sh /path/to/nvngx_dlssnr.dll
```

This creates `Models/NR.dlss`. Alternatively, place the prepared directory at:

`~/Library/Application Support/NeuralEnhancer/Models/NR.dlss`

Never commit or redistribute the DLL or extracted model weights without checking the applicable rights.

## Processing

- Image preview: MLX neural rendering, single-frame mode.
- Video export: MLX neural rendering with sequential temporal history and optical-flow estimation.
- MP4 export: existing video pipeline and audio muxing retained.
- Scale: output resize after neural rendering; it is not learned super-resolution.

If the model is missing or cannot be loaded, the app reports the error instead of silently using the old classical filter path.
