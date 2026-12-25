import Foundation
import CoreMotion
import SwiftUI
import Combine

@MainActor
final class MotionParallaxManager: ObservableObject {
    static let shared = MotionParallaxManager()
    @Published var offset: CGSize = .zero

    private let manager = CMMotionManager()
    private var active = false

    private init() {}

    func setEnabled(_ enabled: Bool) {
        if enabled {
            start()
        } else {
            stop()
        }
    }

    func start() {
        guard !active, manager.isDeviceMotionAvailable else { return }
        active = true
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            let pitch = max(-0.45, min(0.45, data.attitude.pitch - 0.7))
            let roll = max(-0.45, min(0.45, data.attitude.roll))
            self.offset = CGSize(width: roll * 22, height: pitch * 18)
        }
    }

    func stop() {
        guard active else { return }
        active = false
        manager.stopDeviceMotionUpdates()
        offset = .zero
    }
}
