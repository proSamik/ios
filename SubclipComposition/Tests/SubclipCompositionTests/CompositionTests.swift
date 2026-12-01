import CryptoKit
import Foundation
import Testing
@testable import SubclipComposition

let fixturesRoot = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SUBCLIP_FIXTURES"]
    ?? "/Volumes/Projects/prod_app/Subclip/cloud-render/fixtures")
let oracle = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("harness/js-oracle.mjs")

let fixtureNames = ["talking-head", "remotion-heavy", "hyperframes-heavy", "three-d", "sync-10min", "hour", "qa-mix-2h"]

func bundle(_ name: String) throws -> SubclipBundle {
    try SubclipBundle(url: fixturesRoot.appendingPathComponent("\(name).subclip"))
}

func node(_ args: [String]) throws -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = ["node", oracle.path] + args
    let out = Pipe(); let err = Pipe()
    p.standardOutput = out; p.standardError = err
    try p.run()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    let errText = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    guard p.terminationStatus == 0 else { throw EditError(description: "node failed: \(errText)") }
    return String(decoding: data, as: UTF8.self)
}

func tempFile(_ name: String, _ data: Data) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("subclip-\(UUID().uuidString)-\(name)")
    try data.write(to: url)
    return url
}

// MARK: 1. The composition survives Swift byte-for-byte

@Suite("Round trip") struct RoundTrip {
    @Test("project.json → Swift → project.json is byte-identical", arguments: fixtureNames)
    func byteIdentical(name: String) throws {
        let b = try bundle(name)
        let original = try Data(contentsOf: b.url.appendingPathComponent("project.json"))
        #expect(b.storedBytes == original, "\(name): \(original.count) bytes in, \(b.storedBytes.count) out")
    }

    @Test("every data/*.json sidecar round-trips byte-for-byte and matches its sha256 name")
    func sidecars() throws {
        var checked = 0
        for name in fixtureNames {
            let dir = fixturesRoot.appendingPathComponent("\(name).subclip/data")
            guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { continue }
            for file in files where file.hasSuffix(".json") {
                let data = try Data(contentsOf: dir.appendingPathComponent(file))
                let reserialized = Data(try JSON.parse(data).serialized().utf8)
                #expect(reserialized == data, "\(name)/\(file)")
                let sha = SHA256.hash(data: reserialized).map { String(format: "%02x", $0) }.joined()
                #expect(file == "\(sha).json", "\(name)/\(file) content address")
                checked += 1
            }
        }
        print("sidecars checked: \(checked)")
        #expect(checked > 90)
    }

    @Test("resolve $refs then re-externalize gives back the stored document", arguments: ["remotion-heavy", "qa-mix-2h"])
    func externalize(name: String) throws {
        let b = try bundle(name)
        let paths = b.refPaths()
        let (resolved, count) = try b.resolved()
        #expect(count == paths.count && count > 0)
        let (stored, sidecars) = SubclipBundle.externalize(resolved, refPaths: paths)
        #expect(stored == b.stored)
        for (rel, bytes) in sidecars {
            #expect(try Data(contentsOf: b.url.appendingPathComponent(rel)) == bytes, "\(rel)")
        }
    }

    @Test("a plain Codable struct silently drops fields — why the model is a lens over JSON")
    func codableLoses() throws {
        struct NaiveText: Codable { var id: String; var text: String; var startTime: Double; var endTime: Double }
        let b = try bundle("qa-mix-2h")
        let c = Composition(document: b.stored)
        var lostKeys = 0
        for item in c.items(in: "customTextData") {
            let data = Data(JSON.object(item).serialized().utf8)
            let decoded = try JSONDecoder().decode(NaiveText.self, from: data)
            let back = try JSON.parse(try JSONEncoder().encode(decoded))
            lostKeys += item.count - (back.objectValue?.count ?? 0)
        }
        print("naive Codable dropped \(lostKeys) top-level keys across text items (style, keyframes, …)")
        #expect(lostKeys > 0)
    }
}

// MARK: 2. Same cloud-sync fingerprint as the desktop app

@Suite("Content hash parity with the desktop's real JS") struct HashParity {
    @Test("Swift projectContentHash == JS projectContentHash for every fixture")
    func parity() throws {
        let paths = fixtureNames.map { fixturesRoot.appendingPathComponent("\($0).subclip/project.json").path }
        let js = try node(["hash"] + paths).split(separator: "\n").map(String.init)
        #expect(js.count == paths.count)
        for (i, name) in fixtureNames.enumerated() {
            let swift = ContentHash.projectContentHash(try bundle(name).stored)
            #expect(swift == js[i], "\(name): swift \(swift) js \(js[i])")
        }
    }

    @Test("parity also holds on the sidecar-resolved document")
    func parityResolved() throws {
        let (resolved, _) = try bundle("qa-mix-2h").resolved()
        let file = try tempFile("resolved.json", Data(resolved.serialized().utf8))
        let js = try node(["hash", file.path]).trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(ContentHash.projectContentHash(resolved) == js)
    }

    @Test("volatile UI state does not change the hash; a real edit does")
    func volatility() throws {
        let b = try bundle("talking-head")
        let base = ContentHash.projectContentHash(b.stored)
        var doc = b.stored
        try doc.apply([PatchOp(op: .replace, path: "/editorState/currentTime", value: .num(12.5))])
        #expect(ContentHash.projectContentHash(doc) == base)
        var c = Composition(document: b.stored)
        try c.apply(.setText(itemId: "text-1795776883270-9bd5fba1", text: "EDITED ON iOS"))
        #expect(ContentHash.projectContentHash(c.document) != base)
    }
}

// MARK: 3. Agent edits as portable patches

@Suite("Agent edit operations") struct Edits {
    let edits: [EditOp] = [
        .setText(itemId: "text-1795776883270-9bd5fba1", text: "Made by a Swift agent"),
        .setTiming(itemId: "text-1795776885518-0070136e", start: 2, end: 9.5),
        .moveText(itemId: "text-1795776885518-0070136e", x: 50, y: 82),
        .addText(id: "text-ios-agent-1", text: "New from iPhone", start: 12, end: 18, x: 50, y: 50),
        .delete(itemId: "text-1795776883270-9bd5fba1"),
    ]

    @Test("forward patches applied by JS produce the exact bytes Swift produced")
    func jsAppliesSwiftPatches() throws {
        let b = try bundle("talking-head")
        var c = Composition(document: b.stored)
        var allForward: [PatchOp] = []
        for e in edits { allForward += try c.apply(e).forward }
        let patchFile = try tempFile("patch.json", Data(JSON.array(allForward.map(\.json)).serialized().utf8))
        let jsResult = try node(["patch", b.url.appendingPathComponent("project.json").path, patchFile.path])
        #expect(jsResult == c.document.serialized() + "\n")
        print("\(edits.count) edits → \(allForward.count) RFC 6902 ops, \(try Data(contentsOf: patchFile).count) bytes on the wire")
    }

    @Test("inverse patches undo everything back to the original bytes and hash")
    func undo() throws {
        let b = try bundle("talking-head")
        var c = Composition(document: b.stored)
        var inverses: [[PatchOp]] = []
        for e in edits { inverses.append(try c.apply(e).inverse) }
        for inv in inverses.reversed() { try c.document.apply(inv) }
        #expect(c.document.serialized() == b.stored.serialized())
        #expect(ContentHash.projectContentHash(c.document) == ContentHash.projectContentHash(b.stored))
    }

    @Test("invalid intents are rejected before touching the document")
    func validation() throws {
        let c = Composition(document: try bundle("talking-head").stored)
        #expect(throws: EditError.self) { try c.compile(.setTiming(itemId: "text-1795776883270-9bd5fba1", start: 5, end: 2)) }
        #expect(throws: EditError.self) { try c.compile(.delete(itemId: "nope")) }
    }
}

// MARK: 4. What a native renderer would have to cover

@Suite("Native render coverage") struct Coverage {
    @Test("classify every layer by what it needs to render")
    func inventory() throws {
        var itemsByTier: [RenderTier: Int] = [:]
        var secondsByTier: [RenderTier: Double] = [:]
        for name in fixtureNames {
            let c = Composition(document: try bundle(name).stored)
            let inv = c.inventory()
            let tiers = Dictionary(grouping: inv, by: \.tier).mapValues(\.count)
            print(String(format: "%-18@ %6.0fs  ", name as NSString, c.durationSeconds)
                + RenderTier.allCases.map { "\($0.rawValue)=\(tiers[$0] ?? 0)" }.joined(separator: " "))
            for e in inv { itemsByTier[e.tier, default: 0] += 1; secondsByTier[e.tier, default: 0] += e.seconds }
        }
        let total = itemsByTier.values.reduce(0, +)
        for t in RenderTier.allCases {
            print(String(format: "  %-22@ %4d items (%4.1f%%)  %8.0f layer-seconds", t.rawValue as NSString,
                         itemsByTier[t] ?? 0, 100 * Double(itemsByTier[t] ?? 0) / Double(total), secondsByTier[t] ?? 0))
        }
        #expect(total > 300)
    }
}
