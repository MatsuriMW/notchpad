import Foundation

public enum NotchShieldCommand: String, Equatable, Sendable {
    case enable
    case disable
    case toggle
}

public enum NotchURLAction: Equatable, Sendable {
    case shield(NotchShieldCommand)
    case toggle
    case selectTab(name: String)
    case stopCue
}

/// Strict allowlist parser for `notchpad://` automation URLs.
/// Intentionally rejects file paths, write requests, and unknown hosts/parameters.
public enum NotchURLSchemeParser {
    public static let scheme = "notchpad"

    public static func parse(_ url: URL) -> NotchURLAction? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == scheme,
              let host = components.host?.lowercased(),
              !host.isEmpty
        else { return nil }

        let items = components.queryItems ?? []
        switch host {
        case "shield":
            guard onlyAllowedKeys(["enabled"], in: items) else { return nil }
            guard let raw = value(for: "enabled", in: items)?.lowercased() else {
                return .shield(.toggle)
            }
            switch raw {
            case "1", "true", "on": return .shield(.enable)
            case "0", "false", "off": return .shield(.disable)
            case "toggle": return .shield(.toggle)
            default: return nil
            }

        case "toggle":
            guard items.isEmpty else { return nil }
            return .toggle

        case "tab":
            guard onlyAllowedKeys(["name"], in: items),
                  let raw = value(for: "name", in: items)
            else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : .selectTab(name: trimmed)

        case "cue":
            guard onlyAllowedKeys(["action"], in: items),
                  let raw = value(for: "action", in: items)?.lowercased(),
                  raw == "stop"
            else { return nil }
            return .stopCue

        default:
            return nil
        }
    }

    private static func onlyAllowedKeys(_ allowed: Set<String>, in items: [URLQueryItem]) -> Bool {
        items.allSatisfy { allowed.contains($0.name.lowercased()) }
    }

    private static func value(for key: String, in items: [URLQueryItem]) -> String? {
        items.first { $0.name.lowercased() == key }?.value
    }
}
