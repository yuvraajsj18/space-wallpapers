import Foundation

public enum ChangeFrequency: String, CaseIterable, Codable, Identifiable, Sendable {
    case manual
    case every5Minutes
    case every15Minutes
    case hourly
    case daily

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "manual":
            self = .manual
        case "every5Minutes":
            self = .every5Minutes
        case "every15Minutes":
            self = .every15Minutes
        case "hourly", "every30Minutes", "every6Hours":
            self = .hourly
        case "daily":
            self = .daily
        default:
            self = .hourly
        }
    }

    public var id: String { rawValue }

    public var interval: TimeInterval? {
        switch self {
        case .manual:
            return nil
        case .every5Minutes:
            return 5 * 60
        case .every15Minutes:
            return 15 * 60
        case .hourly:
            return 60 * 60
        case .daily:
            return 24 * 60 * 60
        }
    }

    public var displayName: String {
        switch self {
        case .manual:
            return "Manual only"
        case .every5Minutes:
            return "Every 5 minutes"
        case .every15Minutes:
            return "Every 15 minutes"
        case .hourly:
            return "Every hour"
        case .daily:
            return "Daily"
        }
    }

    public var shortLabel: String {
        switch self {
        case .manual:
            return "Manual"
        case .every5Minutes:
            return "5 min"
        case .every15Minutes:
            return "15 min"
        case .hourly:
            return "1 hour"
        case .daily:
            return "Daily"
        }
    }
}
