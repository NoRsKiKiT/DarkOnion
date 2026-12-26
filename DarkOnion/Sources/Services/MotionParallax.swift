import Foundation
import CoreMotion
import SwiftUI
import Combine

@MainActor
final class MotionParallaxManager: ObservableObject {
    static let shared = MotionParallaxManager()
    @Published var offset: CGSize = .zero

    private let manager = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "darkonion.parallax"
        q.qualityOfService = .userInteractive
        q.maxConcurrentOperationCount = 1
        return q
    }()
    private var active = false
    private var suspended = false
    private var desiredEnabled = false

    private init() {}

    func setEnabled(_ enabled: Bool) {
        desiredEnabled = enabled
        updateRunningState()
    }

    func setSuspended(_ isSuspended: Bool) {
        suspended = isSuspended
        updateRunningState()
    }

    private func updateRunningState() {
        let shouldRun = desiredEnabled && !suspended && !AppSettings.shared.reducedMotionOverride
        if shouldRun { start() } else { stop() }
    }

    func start() {
        guard !active, manager.isDeviceMotionAvailable else { return }
        active = true
        manager.deviceMotionUpdateInterval = 1.0 / 24.0
        manager.startDeviceMotionUpdates(to: motionQueue) { [weak self] data, _ in
            guard let data else { return }
            let pitch = max(-0.42, min(0.42, data.attitude.pitch - 0.7))
            let roll = max(-0.42, min(0.42, data.attitude.roll))
            let target = CGSize(width: roll * 20, height: pitch * 16)
            DispatchQueue.main.async {
                guard let self, self.active else { return }
                let nextW = self.offset.width * 0.72 + target.width * 0.28
                let nextH = self.offset.height * 0.72 + target.height * 0.28
                if abs(nextW - self.offset.width) > 0.35 || abs(nextH - self.offset.height) > 0.35 {
                    self.offset = CGSize(width: nextW, height: nextH)
                }
            }
        }
    }

    func stop() {
        guard active else { return }
        active = false
        manager.stopDeviceMotionUpdates()
        if offset != .zero { offset = .zero }
    }
}
