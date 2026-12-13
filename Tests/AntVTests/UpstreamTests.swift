// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import CryptoKit
import Foundation
@testable import AntV
import Testing

/// The bundle, lockfile, fonts and licences agree with Upstream.json.
@Suite struct Upstream {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func sha256(_ url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }

    @Test func bundledFilesMatchTheManifestAndLockfile() throws {
        let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: Self.root.appending(path: "Upstream.json"))) as? [String: Any])
        let packages = try #require(manifest["packages"] as? [String: [String: String]])
        #expect(packages["@antv/g2"]?["version"] == G2Renderer.g2Version)
        #expect(packages["@antv/g"]?["version"] == G2Renderer.gVersion)
        let lock = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: Self.root.appending(path: "Scripts/upstream/package-lock.json"))) as? [String: Any])
        let locked = try #require(lock["packages"] as? [String: Any])
        for (name, entry) in packages {
            let pinned = try #require(locked["node_modules/\(name)"] as? [String: Any], "\(name)")
            #expect(pinned["version"] as? String == entry["version"] && pinned["integrity"] as? String == entry["npmIntegrity"], "\(name)")
        }
        let resources = Self.root.appending(path: "Sources/AntV/Resources")
        let files = try #require(manifest["files"] as? [String: String])
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: resources.appending(path: "antv").path)) == Set(files.keys))
        for (path, sha) in files { #expect(try Self.sha256(resources.appending(path: "antv/\(path)")) == sha, "\(path)") }
        let fonts = try #require((manifest["fonts"] as? [String: Any])?["files"] as? [String: String])
        #expect(Set(fonts.keys) == Set(AntVFonts.Face.allCases.map(\.file)))
        for (path, sha) in fonts { #expect(try Self.sha256(resources.appending(path: "fonts/\(path)")) == sha, "\(path)") }
        #expect(G2Engine.scripts.allSatisfy { G2Engine.resource($0) != nil })
    }

    @Test func licencesArePresent() throws {
        let licenses = Self.root.appending(path: "Licenses")
        let notices = try String(contentsOf: licenses.appending(path: "THIRD-PARTY.md"), encoding: .utf8)
        #expect(notices.contains("| @antv/g2 | \(G2Renderer.g2Version) | MIT |"))
        #expect(notices.contains("| @antv/g | \(G2Renderer.gVersion) | MIT |"))
        let fonts = try String(contentsOf: licenses.appending(path: "Liberation-Fonts-OFL.txt"), encoding: .utf8)
        #expect(fonts.contains("SIL OPEN FONT LICENSE Version 1.1"))
        let notice = try String(contentsOf: Self.root.appending(path: "NOTICE"), encoding: .utf8)
        #expect(notice.contains("G2") && notice.contains("Liberation"))
    }
}
#endif
