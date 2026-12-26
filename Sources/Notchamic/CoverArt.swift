import AppKit

/// Loads the cover of the current track on macOS versions that don't hand it over themselves, see `NowPlaying`. Besides
/// `UpdateChecker`, this is the only thing Notchamic goes online for.
///
/// The address comes from a music app or a web page, so it is not trusted: only the picture servers of Spotify
/// and YouTube are asked, also after a redirect, and only for pictures of a sensible size.
enum CoverArt {
    private static let maxBytes = 5_000_000
    private static let hosts = ["scdn.co", "ytimg.com", "ggpht.com", "googleusercontent.com"]

    static func isAllowed(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.port == nil, url.user == nil, let host = url.host?.lowercased() else { return false }
        return hosts.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    static func load(_ address: String) async -> NSImage? {
        guard let url = URL(string: address), isAllowed(url),
              let (bytes, response) = try? await session.bytes(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              response.mimeType?.hasPrefix("image/") == true,
              response.expectedContentLength <= maxBytes else { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > maxBytes { return nil }
            }
        } catch {
            return nil
        }
        return NSImage(data: data)
    }

    /// Keeps no cookies and nothing on disk: that would be a list of what was played.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration, delegate: RedirectGuard(), delegateQueue: nil)
    }()

    private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(request.url.map(CoverArt.isAllowed) == true ? request : nil)
        }
    }
}
