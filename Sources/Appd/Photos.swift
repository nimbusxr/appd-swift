import Foundation
import ImageIO

/// Pictures at an application's own address, for an app that says whose certificates it believes (`AppdAuthority`): nothing on the device
/// but its node can ask for them there. For all others it is nil, and `AsyncImage` does it.
public enum Photos {
    public static func isThroughNode(_ url: URL?) -> Bool { url.map { Node.request(for: $0).url != $0 } ?? false }

    /// The picture, or the one that was there last time where nobody can be asked. Whoever comes while many are sent waits for a moment.
    public static func load(_ url: URL) async -> CGImage? {
        for wait in [0.4, 1, 2, 0] {
            if let (data, response) = try? await URLSession.shared.data(for: Node.request(for: url)), let http = response as? HTTPURLResponse {
                if http.statusCode == 200, let image = decoded(data) {
                    // Kept by its own address: the node's is another one each time the app starts.
                    if let of = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) { URLCache.shared.storeCachedResponse(CachedURLResponse(response: of, data: data), for: URLRequest(url: url)) }
                    return image
                }
                if http.statusCode == 404 { return nil }
            }
            if let had = URLCache.shared.cachedResponse(for: URLRequest(url: url)), let image = decoded(had.data) { return image }
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if Task.isCancelled { return nil }
        }
        return nil
    }
    private static func decoded(_ data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) }
    }
}
