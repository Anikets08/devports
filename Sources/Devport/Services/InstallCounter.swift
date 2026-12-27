import Foundation

/// Tells devports.anikt.com that one more Mac runs Devports. Sent once, on first launch, with nothing
/// in it: no identifier, version, or details about the Mac.
///
/// Turn it off before the first launch with:
///   defaults write dev.aniket.devports skipInstallCount -bool true
struct InstallCounter {
    static let countedKey = "installCounted"
    static let skipKey = "skipInstallCount"

    var defaults: UserDefaults = .standard
    var send: @Sendable (URLRequest) async throws -> URLResponse = { try await Self.session.data(for: $0).1 }

    static var request: URLRequest {
        var request = URLRequest(url: URL(string: "https://devports.anikt.com/api/install")!)
        request.httpMethod = "POST"
        // The default names the app's build and the macOS version
        request.setValue("Devports", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// If it fails, for example offline, the next launch tries again
    func countOnce() async {
        guard !defaults.bool(forKey: Self.countedKey), !defaults.bool(forKey: Self.skipKey) else { return }
        guard let response = try? await send(Self.request) as? HTTPURLResponse, response.statusCode == 204 else { return }
        defaults.set(true, forKey: Self.countedKey)
    }

    /// No cookies or cache
    private static let session = URLSession(configuration: .ephemeral)
}
