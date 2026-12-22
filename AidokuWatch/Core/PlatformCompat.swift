import Foundation
import WatchKit

/// Runtime capability checks. The app deploys to watchOS 8 (Series 3),
/// so every newer API must be behind `if #available`.
enum Platform {
    static var isWatchOS9OrLater: Bool {
        if #available(watchOS 9.0, *) { return true }
        return false
    }

    static var isWatchOS10OrLater: Bool {
        if #available(watchOS 10.0, *) { return true }
        return false
    }

    /// Series 3 has 512 MB of RAM. We tune caches and concurrency from this.
    static var isLowMemoryDevice: Bool {
        ProcessInfo.processInfo.physicalMemory < 1_000_000_000
    }

    static var screenSize: CGSize {
        WKInterfaceDevice.current().screenBounds.size
    }

    static var screenScale: CGFloat {
        WKInterfaceDevice.current().screenScale
    }

    /// Pixel size of the display, used for downsampling.
    static var screenPixelSize: CGSize {
        let size = screenSize
        let scale = screenScale
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    static var deviceDescription: String {
        let device = WKInterfaceDevice.current()
        return "\(device.name) \(device.systemVersion)"
    }
}
