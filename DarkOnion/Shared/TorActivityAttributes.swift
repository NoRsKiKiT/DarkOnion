import Foundation
import ActivityKit

struct TorActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var statusText: String
        var transportLabel: String
        var progress: Int
        var latencyMs: Int
        var isConnected: Bool
        var isError: Bool
    }

    var modeTitle: String
}
