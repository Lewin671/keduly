import Foundation

/// The claim secret stays in memory; only the public approval link can be shared.
struct DeviceLoginRequest: Decodable, Sendable {
    struct Request: Decodable, Sendable {
        let id: String
        let expiresAt: Date
    }
    let request: Request
    let pin: String
    let secret: String

    func approvalURL(server: URL) -> URL? {
        var parts = URLComponents(url: server, resolvingAgainstBaseURL: false)
        parts?.path = "/"
        parts?.query = nil
        parts?.fragment = "approve=\(request.id)"
        return parts?.url
    }
}

struct DeviceLoginClaim: Decodable, Sendable {
    let status: String
    let user: User?
}
