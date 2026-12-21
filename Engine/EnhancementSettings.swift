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
            return "Reference execution at full precision. Highest fidelity, slowest on an M2 Air."
        case .balanced:
            return "Fused Metal execution at half precision. Recommended for Apple Silicon."
        case .performance:
            return "Quantized fast path at half precision. Fastest option; compare output quality."
        }
    }
}

@MainActor
final class EnhancementSettings: ObservableObject {

    @Published var nrStyle: NRStyle = .default
    @Published var scale: ScaleFactor = .x2
    @Published var nrIntensity: Double = 0.38
    @Published var localToneStrength: Double = 0.16
    @Published var localStructureStrength: Double = 0.28
    @Published var skinStructureStrength: Double = 0.20
    @Published var automaticMask: Bool = true

    @Published var applyDetailOnlyPreset: Bool = false
    @Published var nrColorStrength: Double = 0.12

    @Published var performancePreset: PerformancePreset = .balanced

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
        case .default:
            // Balanced, restrained enhancement for real-world video.
            nrIntensity = 0.38
            localToneStrength = 0.16
            localStructureStrength = 0.28
            skinStructureStrength = 0.20
            nrColorStrength = 0.12
        case .natural:
            nrIntensity = 0.28
            localToneStrength = 0.10
            localStructureStrength = 0.20
            skinStructureStrength = 0.16
            nrColorStrength = 0.06
        case .cinematic:
            // A little more definition, without the crunchy oversharpened look.
            nrIntensity = 0.48
            localToneStrength = 0.22
            localStructureStrength = 0.36
            skinStructureStrength = 0.22
            nrColorStrength = 0.16
        }
    }

    func applyDetailOnly() {
        nrColorStrength = 0.05
        nrIntensity = 0.32
        localToneStrength = 0.12
        localStructureStrength = 0.30
        nrIntensity = 0.32
        nrPasses = 1
    }

    func applyPerformancePreset(_ preset: PerformancePreset) {
        performancePreset = preset
    }
}
