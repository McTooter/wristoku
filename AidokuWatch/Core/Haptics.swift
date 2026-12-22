import Foundation
import WatchKit

enum Haptics {
    enum Kind {
        case tap, success, failure, directionUp, directionDown, pageTurn
    }

    static func play(_ kind: Kind) {
        let enabled = SettingsManager.shared.settings.hapticsEnabled
        guard enabled else { return }
        let device = WKInterfaceDevice.current()
        switch kind {
        case .tap: device.play(.click)
        case .success: device.play(.success)
        case .failure: device.play(.failure)
        case .directionUp: device.play(.directionUp)
        case .directionDown: device.play(.directionDown)
        case .pageTurn: device.play(.click)
        }
    }
}
