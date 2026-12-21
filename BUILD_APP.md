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

## Model

Your model is already at:
`~/Library/Application Support/NeuralEnhancer/Models/RealESRGAN.mlpackage`

The app looks there automatically.

## What the app does

- Import image or video
- Adjust NR Style / Scale / Intensity / masks
- Process with Core ML + Metal
- Export result
