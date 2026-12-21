# NeuralEnhancer — Apple Silicon Visual Enhancement Engine

Practical neural + classical image/video enhancer for **fanless MacBook Air** (M1/M2/M3/M4).  
All UI controls drive real processing. Classical Metal path always works; Core ML Real-ESRGAN path activates when a model is present.

---

## 1. Create the Xcode project (exact steps)

1. **Xcode → File → New → Project**
2. **macOS → App**
3. Product Name: `NeuralEnhancer`
4. Interface: **SwiftUI**
5. Language: **Swift**
6. Minimum Deployments: **macOS 14.0**
7. Uncheck “Include Tests” (optional)

### Add source
1. Delete the generated `ContentView.swift` and `*App.swift`.
2. Drag these folders from this archive into the project navigator:
   - `App/`
   - `UI/`
   - `Engine/`
   - `Shaders/`
   - `Models/`
   - `Tools/` (optional, for conversion)
3. Check **“Copy items if needed”** and **“Create groups”**.
4. Target membership = **NeuralEnhancer** for every file.

### Metal
- Select `Shaders/Enhancement.metal`
- File Inspector → Target Membership → ✅ NeuralEnhancer
- Build Settings → search “Metal” → **Metal Language Revision** = Metal 3.0 (or default)

### Frameworks (Target → General → Frameworks and Libraries)
Add if not already linked:
- Metal.framework
- MetalKit.framework
- CoreML.framework
- Vision.framework
- AVFoundation.framework
- CoreImage.framework
- CoreVideo.framework
- UniformTypeIdentifiers.framework
- AppKit.framework (usually automatic)

### Signing & Capabilities
- Signing: your team / personal team
- No special entitlements required for local models

### Build
- Destination: **My Mac** (Apple Silicon)
- ⌘B then ⌘R

Without a model you still get classical enhancement.  
With a model the status bar shows **Neural**.

---

## 2. Convert & install a Real-ESRGAN model

```bash
cd Tools
python3 -m venv .venv
source .venv/bin/activate
pip install torch coremltools pillow numpy
python3 convert_model.py
```

This downloads `realesr-general-x4v3.pth` (BSD-3-Clause) and writes **`RealESRGAN.mlpackage`**.

**Install options**
1. Drag `RealESRGAN.mlpackage` into Xcode → Models group → Target Membership ✅  
2. Or:
   ```bash
   mkdir -p ~/Library/Application\ Support/NeuralEnhancer/Models
   cp -R RealESRGAN.mlpackage ~/Library/Application\ Support/NeuralEnhancer/Models/
   ```

Restart the app (or click nothing — it reloads on next Process). Status should show **Neural**.

### Converter notes
- Fixed 256×256 RGB input → 1024×1024 RGB output (×4)
- FP16 ML Program, macOS 14+
- Input scale 1/255 (0…1)
- Output clamped 0…1
- Prefer **cpuAndNeuralEngine** on Air (toggle in Performance panel)

If conversion fails, any community Core ML Real-ESRGAN package with ImageType input named `image` (or auto-detected) will also work.

---

## 3. Architecture (what each control does)

| Control | Path |
|---------|------|
| Scale 1.5× / 2× / 4× | Core ML tiled SR when model present, else Lanczos |
| NR Intensity | Blend neural ↔ classical |
| NR Passes | Repeated Metal enhancement |
| Local Tone / Structure / Skin | Metal CAS-style + local operators |
| Automatic Mask | Vision face rectangles → soft protection mask |
| Face / Skin Protection | Mask-modulated intensity |
| Color / Tone / Grain | Metal colour, luma lock, high-freq reinjection |
| Detail-Only Preset | Parameter vector |
| Quality / Balanced / Performance | Tile size, passes, ANE vs GPU preference |

---

## 4. Air thermal guidance

| Preset | Tile | Passes | Compute | Heat |
|--------|------|--------|---------|------|
| Quality | 256 | 2 | GPU preferred | Higher |
| Balanced (default) | 192 | 1 | ANE preferred | Medium |
| Performance | 128 | 1 | ANE preferred | Lowest |

- Process one frame / tile at a time  
- Video export inserts micro-yields every 8 frames  
- Avoid sustained 4K×4 on battery if the chassis gets warm  

---

## 5. Manual test checklist (Air)

1. **Cold start, no model**  
   Import a 1080p photo → Process → visible sharpening / tone change → Export PNG.

2. **With RealESRGAN.mlpackage**  
   Status shows Neural. Scale 2× and 4× produce larger images. Intensity 0 vs 1 shows blend.

3. **Face protection**  
   Photo with faces, Automatic Mask on, Face/Skin Protection high → faces stay softer.

4. **Custom mask**  
   Load a grayscale PNG → Clear works.

5. **Performance presets**  
   Switch Performance → smaller tiles, cooler. Quality → more detail, warmer.

6. **Video**  
   Import short 720p clip → Process (preview frame) → Export (full timeline, progress updates).

7. **Memory**  
   Activity Monitor while processing 4K: should stay well under 16 GB unified (tiled path).

8. **Cancel**  
   Start Process on large image, quit window — no hang / leak.

---

## 6. Honest limits

- Not NVIDIA DLSS (no engine motion vectors).  
- Heavy RRDBNet models are slower than the compact general-x4v3 on Air.  
- Video temporal consistency is basic (per-frame).  
- Real-time 4K neural preview is not the design target.

This build prioritises **stable compilation, real end-to-end processing, and Air-friendly thermals**.
