import Foundation

public enum ChangeFrequency: String, CaseIterable, Codable, Identifiable, Sendable {
    case manual
    case every15Minutes
    case every30Minutes
    case hourly
    case every6Hours
    case daily

    public var id: String { rawValue }

    public var interval: TimeInterval? {
        switch self {
        case .manual:
            return nil
        case .every15Minutes:
            return 15 * 60
        case .every30Minutes:
            return 30 * 60
        case .hourly:
            return 60 * 60
        case .every6Hours:
            return 6 * 60 * 60
        case .daily:
            return 24 * 60 * 60
        }
    }

    public var displayName: String {
        switch self {
        case .manual:
            return "Manual only"
        case .every15Minutes:
            return "Every 15 minutes"
        case .every30Minutes:
            return "Every 30 minutes"
        case .hourly:
            return "Every hour"
        case .every6Hours:
            return "Every 6 hours"
        case .daily:
            return "Daily"
        }
    }

    public var shortLabel: String {
        switch self {
        case .manual:
            return "Manual"
        case .every15Minutes:
            return "15 min"
        case .every30Minutes:
            return "30 min"
        case .hourly:
            return "1 hour"
        case .every6Hours:
            return "6 hours"
        case .daily:
            return "Daily"
        }
    }
}
