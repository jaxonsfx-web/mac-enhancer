import Foundation
import SwiftUI

enum NRStyle: String, CaseIterable, Identifiable {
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
    @Published var nrIntensity: Double = 0.85
    @Published var nrPasses: Double = 1
    @Published var localToneStrength: Double = 0.45
    @Published var localStructureStrength: Double = 0.65
    @Published var skinStructureStrength: Double = 0.40
    @Published var automaticMask: Bool = true

    @Published var applyDetailOnlyPreset: Bool = false
    @Published var nrColorStrength: Double = 0.55
    @Published var tonePreservation: Double = 0.55
    @Published var faceSkinProtection: Double = 0.75
    @Published var grainPreservation: Double = 0.35
    @Published var maskFeather: Double = 32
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
            nrIntensity = 0.85
            localToneStrength = 0.45
            localStructureStrength = 0.65
            skinStructureStrength = 0.40
            nrColorStrength = 0.55
            tonePreservation = 0.55
            grainPreservation = 0.35
        case .natural:
            nrIntensity = 0.55
            localToneStrength = 0.30
            localStructureStrength = 0.40
            skinStructureStrength = 0.25
            nrColorStrength = 0.40
            tonePreservation = 0.80
            grainPreservation = 0.55
        case .cinematic:
            nrIntensity = 0.95
            localToneStrength = 0.60
            localStructureStrength = 0.80
            skinStructureStrength = 0.50
            nrColorStrength = 0.70
            tonePreservation = 0.40
            grainPreservation = 0.25
        }
    }

    func applyDetailOnly() {
        nrColorStrength = 0.15
        tonePreservation = 0.85
        grainPreservation = 0.70
        localToneStrength = 0.25
        localStructureStrength = 0.75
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
