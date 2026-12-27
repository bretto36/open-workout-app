import Foundation
import OpenWorkoutKit

enum Preferences {
    static let unitKey = "weightUnit"
    static let soundsKey = "timerSounds"

    static let defaultUnit: WeightUnit = Locale.current.measurementSystem == .us ? .lb : .kg
    static var timerSounds: Bool { UserDefaults.standard.object(forKey: soundsKey) as? Bool ?? true }
}
