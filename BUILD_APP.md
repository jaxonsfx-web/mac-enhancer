# Build Neural Enhancer as a real macOS app

You need **Xcode** from the Mac App Store. Terminal-only Command Line Tools cannot build the full GUI app.

## Steps

```bash
brew install xcodegen
cd ~/mac-enhancer
git pull origin main
xcodegen generate
open NeuralEnhancer.xcodeproj
```

In Xcode:
1. Scheme **NeuralEnhancer**
2. Destination **My Mac**
3. Press **Run** (⌘R)

A dark window opens with DLSS-style settings + preview.

## Neural rendering model

The MLX-DLSS backend dependency is pinned in `project.yml`. The neural model itself is not included. Obtain a compatible `nvngx_dlssnr.dll` through your own lawful source, then prepare it locally:

```bash
./scripts/prepare-dlss-model.sh /path/to/nvngx_dlssnr.dll
```

This creates `Models/NR.dlss`. Do not commit the DLL or extracted model weights. The current app still needs the MLX renderer wired into the image/video processing path before this model is used by the UI.

## What the app does

- Import image or video
- Adjust NR Style / Scale / Intensity / masks
- Process with Core ML + Metal
- Export result
