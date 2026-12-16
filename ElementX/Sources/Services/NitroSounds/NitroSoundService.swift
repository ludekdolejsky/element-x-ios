// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

import CryptoKit
import SwiftUI

nonisolated struct NitroSoundClip: Decodable, Identifiable, Sendable {
    let id: String
    let title: String
    let url: URL
    let duration: Int
    let size: Int
    let sha256: String
    let waveform: [Int]
}

nonisolated struct NitroSoundCatalog: Decodable, Sendable {
    let schemaVersion: Int
    let title: String
    let displayName: String?
    let clips: [NitroSoundClip]
    
    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case displayName = "display_name"
        case title, clips
    }
}

nonisolated enum NitroSoundError: Error {
    case invalidResponse
}

nonisolated protocol NitroSoundServiceProtocol: Sendable {
    func catalog() async throws -> NitroSoundCatalog
    func download(_ clip: NitroSoundClip) async throws -> Data
}

final nonisolated class NitroSoundService: NSObject, NitroSoundServiceProtocol, URLSessionTaskDelegate {
    static let catalogURL = URL(string: "https://pub-artifacts.nitrovery.com/artifacts/ce36dd009cfdcff7faa41ce1/2df745ddf9ba568f-pack.json")!
    
    @concurrent func catalog() async throws -> NitroSoundCatalog {
        let data = try await fetch(Self.catalogURL, limit: 256 * 1024)
        return try Self.decodeCatalog(data)
    }
    
    static func decodeCatalog(_ data: Data) throws -> NitroSoundCatalog {
        let catalog = try JSONDecoder().decode(NitroSoundCatalog.self, from: data)
        guard catalog.schemaVersion == 1, catalog.clips.count <= 200,
              Set(catalog.clips.map(\.id)).count == catalog.clips.count,
              catalog.clips.allSatisfy({ Self.isAllowed($0.url) && (1...3 * 1024 * 1024).contains($0.size) &&
                      (1...60000).contains($0.duration) && $0.sha256.count == 64 &&
                      $0.waveform.count == 64 && $0.waveform.allSatisfy { (0...1024).contains($0) } }) else {
            throw NitroSoundError.invalidResponse
        }
        return catalog
    }
    
    @concurrent func download(_ clip: NitroSoundClip) async throws -> Data {
        let data = try await fetch(clip.url, limit: min(clip.size, 3 * 1024 * 1024))
        return try Self.verified(data, for: clip)
    }
    
    static func verified(_ data: Data, for clip: NitroSoundClip) throws -> Data {
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard data.count == clip.size, hash == clip.sha256 else { throw NitroSoundError.invalidResponse }
        return data
    }
    
    static func isAllowed(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "pub-artifacts.nitrovery.com" &&
            url.port == nil && url.user == nil && url.password == nil &&
            url.query == nil && url.fragment == nil && url.path.hasPrefix("/artifacts/")
    }
    
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    
    @concurrent private func fetch(_ url: URL, limit: Int) async throws -> Data {
        guard limit > 0, Self.isAllowed(url) else { throw NitroSoundError.invalidResponse }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200,
              response.expectedContentLength <= limit else { throw NitroSoundError.invalidResponse }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < limit else { throw NitroSoundError.invalidResponse }
            data.append(byte)
        }
        return data
    }
}
