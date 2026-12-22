import Foundation

enum Log {
    static func info(_ message: String) {
        #if DEBUG
        print("[AidokuWatch] \(message)")
        #endif
    }

    static func error(_ message: String) {
        #if DEBUG
        print("[AidokuWatch][ERROR] \(message)")
        #endif
    }
}
