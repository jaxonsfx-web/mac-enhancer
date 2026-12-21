import Foundation
import SwiftUI

enum NRStyle: String, CaseIterable, Identifiable, Sendable {
    case `default` = "Default"
    case natural   = "Natural"
    case cinematic = "Cinematic"
    var id: String { rawValue }
}

enum ScaleFactor: String, CaseIterable, Identifiable {
    case original = "Source (Original)"
    case x15      = "1.5×"
    case x2       = "2×"
    case x4       = "4×"
    var id: String { rawValue }
    var multiplier: Float {
        switch self {
        case .original: return 1.0
        case .x15:      return 1.5
        case .x2:       return 2.0
        case .x4:       return 4.0
        }
    }
}

enum PerformancePreset: String, CaseIterable, Identifiable {
    case quality     = "Quality"
    case balanced    = "Balanced"
    case performance = "Performance"
    var id: String { rawValue }
    var hint: String {
        switch self {
        case .quality:
            return "Full resolution tiles, more passes. Best detail; warmer on Air under sustained load."
        case .balanced:
            return "Recommended for M1/M2/M3/M4 Air. Good quality with moderate heat."
        case .performance:
            return "Smaller tiles, fewer passes, Neural Engine preferred. Coolest & fastest."
        }
    }
}

@MainActor
final class EnhancementSettings: ObservableObject {

    @Published var nrStyle: NRStyle = .default
    @Published var scale: ScaleFactor = .x2
    @Published var nrIntensity: Double = 0.38
    @Published var nrPasses: Double = 1
    @Published var localToneStrength: Double = 0.16
    @Published var localStructureStrength: Double = 0.28
    @Published var skinStructureStrength: Double = 0.20
    @Published var automaticMask: Bool = true

    @Published var applyDetailOnlyPreset: Bool = false
    @Published var nrColorStrength: Double = 0.12
    @Published var tonePreservation: Double = 0.78
    @Published var faceSkinProtection: Double = 0.88
    @Published var grainPreservation: Double = 0.65
    @Published var maskFeather: Double = 24
    @Published var customMaskURL: URL? = nil

    @Published var performancePreset: PerformancePreset = .balanced
    @Published var preferNeuralEngine: Bool = true
    @Published var enableTileProcessing: Bool = true

    var effectiveIntensity: Float { Float(nrIntensity) }
    var effectiveMaskFeather: Float { Float(min(1.0, max(0.0, maskFeather / 128.0))) }
    var passes: Int { max(1, min(4, Int(nrPasses.rounded()))) }

    func makeEnhanceParams() -> EnhanceParams {
        EnhanceParams(
            intensity: effectiveIntensity,
            localTone: Float(localToneStrength),
            localStructure: Float(localStructureStrength),
            skinStrength: Float(skinStructureStrength),
            colorStrength: Float(nrColorStrength),
            tonePreserve: Float(tonePreservation),
            grainPreserve: Float(grainPreservation),
            faceProtect: Float(faceSkinProtection),
            feather: effectiveMaskFeather
        )
    }

    var tileSize: Int {
        switch performancePreset {
        case .quality:     return 256
        case .balanced:    return 192
        case .performance: return 128
        }
    }

    var tileOverlap: Int {
        switch performancePreset {
        case .quality:     return 24
        case .balanced:    return 16
        case .performance: return 12
        }
    }

    func applyStylePreset(_ style: NRStyle) {
        switch style {
        case .default:
            // Balanced, restrained enhancement for real-world video.
            nrIntensity = 0.38
            localToneStrength = 0.16
            localStructureStrength = 0.28
            skinStructureStrength = 0.20
            nrColorStrength = 0.12
            tonePreservation = 0.78
            grainPreservation = 0.65
            faceSkinProtection = 0.88
            nrPasses = 1
            maskFeather = 24
        case .natural:
            nrIntensity = 0.28
            localToneStrength = 0.10
            localStructureStrength = 0.20
            skinStructureStrength = 0.16
            nrColorStrength = 0.06
            tonePreservation = 0.88
            grainPreservation = 0.75
            faceSkinProtection = 0.92
            nrPasses = 1
            maskFeather = 24
        case .cinematic:
            // A little more definition, without the crunchy oversharpened look.
            nrIntensity = 0.48
            localToneStrength = 0.22
            localStructureStrength = 0.36
            skinStructureStrength = 0.22
            nrColorStrength = 0.16
            tonePreservation = 0.70
            grainPreservation = 0.55
            faceSkinProtection = 0.86
            nrPasses = 1
            maskFeather = 28
        }
    }

    func applyDetailOnly() {
        nrColorStrength = 0.05
        tonePreservation = 0.90
        grainPreservation = 0.70
        localToneStrength = 0.12
        localStructureStrength = 0.30
        nrIntensity = 0.32
        nrPasses = 1
    }

    func applyPerformancePreset(_ preset: PerformancePreset) {
        switch preset {
        case .quality:
            nrPasses = 2
            preferNeuralEngine = false
            enableTileProcessing = true
        case .balanced:
            nrPasses = 1
            preferNeuralEngine = true
            enableTileProcessing = true
        case .performance:
            nrPasses = 1
            preferNeuralEngine = true
            enableTileProcessing = true
            localStructureStrength = min(localStructureStrength, 0.50)
        }
    }
}
