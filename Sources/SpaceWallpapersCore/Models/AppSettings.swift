import Foundation

public struct AppSettings: Codable, Equatable, Sendable {
    public var frequency: ChangeFrequency
    public var displayScope: DisplayScope
    public var isPaused: Bool

    public init(
        frequency: ChangeFrequency = .hourly,
        displayScope: DisplayScope = .allDisplays,
        isPaused: Bool = false
    ) {
        self.frequency = frequency
        self.displayScope = displayScope
        self.isPaused = isPaused
    }
}
