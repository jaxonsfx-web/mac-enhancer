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

enum PerformancePreset: String, CaseIterable, Identifiable, Sendable {
    case quality     = "Quality"
    case balanced    = "Balanced"
    case performance = "Performance"
    var id: String { rawValue }
    var hint: String {
        switch self {
        case .quality:
            return "Highest quality tile processing. Uses the Apple Neural Engine when available."
        case .balanced:
            return "Balanced tile size for image quality and memory use. Recommended for M2 Air."
        case .performance:
            return "Smaller tiles reduce memory pressure and may be faster on large images."
        }
    }
}

@MainActor
final class EnhancementSettings: ObservableObject {

    @Published var nrStyle: NRStyle = .default
    @Published var scale: ScaleFactor = .x2
    @Published var nrIntensity: Double = 0.38
    @Published var performancePreset: PerformancePreset = .balanced

    @Published var nrPasses: Double = 1
    @Published var localToneStrength: Double = 0.15
    @Published var localStructureStrength: Double = 0.15
    @Published var skinStructureStrength: Double = 0.1
    @Published var nrColourStrength: Double = 0.15
    @Published var tonePreservation: Double = 0.8
    @Published var faceSkinProtection: Double = 0.8
    @Published var grainPreservation: Double = 0.5
    @Published var maskFeather: Double = 0.5

    var composition: CompositionSettings {
        CompositionSettings(passes: Int(nrPasses.rounded()),
            tone: localToneStrength, structure: localStructureStrength,
            skinStructure: skinStructureStrength, colour: nrColourStrength,
            tonePreservation: tonePreservation, skinProtection: faceSkinProtection,
            grainPreservation: grainPreservation, feather: maskFeather)
    }

    var effectiveIntensity: Float { Float(nrIntensity) }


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
        case .default: nrIntensity = 0.38
        case .natural: nrIntensity = 0.28
        case .cinematic: nrIntensity = 0.48
        }
    }

    func applyPerformancePreset(_ preset: PerformancePreset) {
        performancePreset = preset
    }
}

struct CompositionSettings: Sendable {
    let passes: Int
    let tone: Double
    let structure: Double
    let skinStructure: Double
    let colour: Double
    let tonePreservation: Double
    let skinProtection: Double
    let grainPreservation: Double
    let feather: Double
}
