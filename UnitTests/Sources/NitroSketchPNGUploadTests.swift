//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import SwiftUI
import Testing

final class NitroSketchPNGUploadTests {
    private let root: URL
    
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    }
    
    isolated deinit { try? FileManager.default.removeItem(at: root) }
    
    @Test("Sketchbook preserves an actual Excalidraw PNG while ordinary uploads remain optimized", arguments: [false, true])
    func processing(preservesSketchPNG: Bool) async throws {
        let original = try #require(Data(base64Encoded: Self.editablePNG))
        let input = root.appendingPathComponent("sketch.png")
        try original.write(to: input)
        let settings = UserSettings.mock()
        settings.app.optimizeMediaUploads = true
        let processor = MediaUploadingPreprocessor(userSettings: settings, preservesSketchPNG: preservesSketchPNG)
        let result = await processor.processMedia(at: input, maxUploadSize: 10_000_000)
        guard case let .success(.image(url, thumbnail, _)) = result else {
            Issue.record("PNG preparation failed")
            return
        }
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let output = try Data(contentsOf: url)
        #expect((output == original) == preservesSketchPNG)
        if preservesSketchPNG {
            _ = try NitroSketchImport(data: output)
        } else {
            #expect(throws: (any Error).self) { try NitroSketchImport(data: output) }
        }
        #expect(UIImage(contentsOfFile: thumbnail.path) != nil)
        #expect(try Data(contentsOf: input) == original)
    }
    
    // Produced by the browser round-trip test using Excalidraw's public PNG export.
    private static let editablePNG =
        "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" +
        "Bw8ewKNHjzSgKyoqoLKyEqqqqjToa2pq4NOnT/DlyxdobGzEW9fG9fX12o0ib5I3b95oc+XNUVZWBg+a4sr4t27d0taUa587dw5k" +
        "PhKEI0eOwMGDByE/P1+DJCcnR7s5JDypqaka9BIsqcuyZcs06CIjI2HmzJkQGBioaTt27FhNXy0Z4v+QAiMTpcivd+/e0L9/fxg4" +
        "cCAMGTIE5B0roZPA+fj4aHe8BC0kJATCw8M1V1i4cCEsXboUli9fDomJiS5zSCgWL14M0pEiIiI01wsICAA/Pz/NvTw9PTWnGzp0" +
        "KAwaNAgGDBgA/fr1g+a/GpBuSFGT5hhdmgcUf8o7RLYbvceTJ0+09iRb09WrV+HChQsg78Djx49rLlFQUAB79+6F3Nxcy90n287G" +
        "jRtBtpykpCRwlUM66+bNmyE9PR2ysrI015SOWVRUBNItT548CdKhrly5Ajdu3NBaemlpKZSXl2vt6dSpUxSltcQgBcYSlQcuqwAD" +
        "47KldczGKIBxTGYcVUkFGBgly6JuUgyMurVRMjMGRsmyqJsUA6NubZTMjIFRsizqJsXAqFsbJTPrVMAoWQGTJcXAmKxgRqfLwBhd" +
        "AZOtz8CYrGBGp8vAGF0Bk63PwJisYEany8AYXQGTrc/AqFgwhXNiYBQujoqp/Q8AAP//7wKLaAAAAAZJREFUAwAKT/9StFiMXQAA" +
        "AuN0RVh0YXBwbGljYXRpb24vdm5kLmV4Y2FsaWRyYXcranNvbgB7InZlcnNpb24iOiIxIiwiZW5jb2RpbmciOiJic3RyaW5nIiwi" +
        "Y29tcHJlc3NlZCI6dHJ1ZSwiZW5jb2RlZCI6InicdVI9T8MwXHUwMDEw3fsronQtbWxok3ZcdTAwMDQ6dIClXHUwMDAzXHUwMDAz" +
        "YnDia2LFtS3b6Vx1MDAwN1X/O7ZcdTAwMGJJXGJcIpEs3Xv39e7uMoqi2J5cdTAwMTXEqyiGU0E4o5pcdTAwMWPjicdcdTAwMGag" +
        "XHKTwlE42EY2ulxinpW1ajWboSWeokU2TaZcdTAwMTjjXHUwMDE1ytJscYtcdTAwMDRcdTAwMGV7XHUwMDEw1jjfd2dH0SW8jmHU" +
        "xytR3uXyXHUwMDE0nFx1MDAwM/zTgobCXHUwMDEyUXLoqJOvnyStfVx1MDAxZdhHRm3lMNTDKmBlZVx1MDAwN+BATlx1MDAxZnuV" +
        "XCJcYkM4TVx1MDAxMU5cdTAwMTbpQ+vBXHUwMDA0XHUwMDA130JMkq4nZp6dRFx1MDAwYl7MjnBcdTAwMDMts2Ocb+2ZXHUwMDA3" +
        "NUa6cXZRxmpZw9t3v3iA/1x1MDAxN6VlU1ZcdTAwMDKMXHUwMDFmJmpRqUjB7Hkg8Ta6VZRcZnI/SS61zz1G4P8ue06KunQlXHUw" +
        "MDA0bX2sJsIoot1cdTAwMDJ7vUNcdTAwMTDbNeCD1IaGXHUwMDE1f3TyNdnDxnuKhvO+XHUwMDA2Qb81/Fwick+se9fSpWpcdTAw" +
        "MTQlt1x0o3S5wEmaZfMsu295zkQ9TMdlUXdLXHTo1b0haUyU2lqX0tG3c3RcdTAwMWFcdTAwMTjdsk9cYlx1MDAxNzXpYVx1MDAx" +
        "NpTD5j3oRVJYXHUwMDBikvPhzuNcdTAwMDOD4+PfKY534Yud0zWUd5dcdTAwMDFe4uU6un5cdTAwMDHWXHUwMDE15EkifYfv2JgA" +
        "AAAASUVORK5CYII="
}
