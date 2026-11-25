import Foundation

public enum DisplayScope: String, CaseIterable, Codable, Identifiable, Sendable {
    case allDisplays
    case mainDisplay

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .allDisplays:
            return "All displays"
        case .mainDisplay:
            return "Main display"
        }
    }
}
