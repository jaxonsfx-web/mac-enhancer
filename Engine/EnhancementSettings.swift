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
