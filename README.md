# NeuralEnhancer — MLX Neural Rendering for Apple Silicon

NeuralEnhancer is a native macOS image and video application built around the experimental MLX-DLSS neural-rendering implementation.

## Requirements

- Apple Silicon Mac (M-series)
- macOS 26 or later
- Xcode 26 / Swift 6.2 toolchain
- XcodeGen

## Build

```bash
brew install xcodegen
cd ~/mac-enhancer
git pull origin main
xcodegen generate
open NeuralEnhancer.xcodeproj
```

Choose the NeuralEnhancer scheme, select **My Mac**, then build with ⌘B.

## Neural model setup

The MLX-DLSS Swift package is pinned at revision `0ca2deab092fe6f3e331bf4f616271dbc64521d0`.

The model weights are not included. The model preparation script requires a compatible `nvngx_dlssnr.dll` that you have the right to use:

```bash
./scripts/prepare-dlss-model.sh /path/to/nvngx_dlssnr.dll
```

The script creates `Models/NR.dlss`. The app searches the bundled `Models/NR.dlss` directory and `~/Library/Application Support/NeuralEnhancer/Models/NR.dlss`.

Do not commit the DLL, extracted safetensors, or model package. These files are excluded from Git.

## Processing architecture

- MLX transformer inference on the Apple GPU.
- Temporal history for sequential video frames.
- Optical-flow estimation through the upstream DLSSMedia implementation.
- Native IOSurface / Metal pixel-buffer exchange.
- Existing SwiftUI preview and MP4 export interface retained.

The Scale control resizes the neural-rendered output using Core Image; it is not a learned super-resolution model. Neural rendering requires the prepared `NR.dlss` package. The app intentionally reports a missing model instead of silently substituting Lanczos or the old custom Metal filter.

## Important

This is an experimental community implementation, not NVIDIA's official DLSS runtime. Output is not guaranteed to match NVIDIA's implementation. NeuralEnhancer is not affiliated with NVIDIA.
