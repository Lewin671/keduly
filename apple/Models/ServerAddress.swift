import Foundation

/// The server address as typed, made into a URL. Cleartext HTTP is for development: only debug builds take it.
enum ServerAddress {
    enum Problem: Error, Equatable { case invalid, insecure }

    static func parse(_ text: String, allowsHTTP: Bool = allowsCleartext) throws -> URL {
        var string = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while string.hasSuffix("/") { string.removeLast() }
        guard !string.isEmpty else { throw Problem.invalid }
        if !string.contains("://") { string = "https://" + string }
        guard let components = URLComponents(string: string), let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty, components.query == nil, components.fragment == nil,
              let url = components.url else { throw Problem.invalid }
        switch scheme {
        case "https": return url
        case "http":
            guard allowsHTTP else { throw Problem.insecure }
            return url
        default: throw Problem.invalid
        }
    }

    static var allowsCleartext: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }
}
