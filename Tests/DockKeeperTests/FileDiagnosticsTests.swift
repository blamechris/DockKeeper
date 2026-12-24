import Testing
import Foundation
@testable import DockKeeperCore

@Suite("FileDiagnostics")
@MainActor
struct FileDiagnosticsTests {

    private func makeSUT(maxBytes: Int = 200) -> (FileDiagnostics, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dockkeeper-tests-\(UUID().uuidString)", isDirectory: true)
        return (FileDiagnostics(directory: dir, maxBytes: maxBytes), dir)
    }

    @Test("Disabled by default: writes nothing (DK-PRIV-001 S2)")
    func disabledWritesNothing() {
        let (sut, dir) = makeSUT()
        sut.note("test", "should not appear")
        #expect(!FileManager.default.fileExists(atPath: sut.fileURL.path))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Enabled: appends timestamped lines")
    func appendsLines() throws {
        let (sut, dir) = makeSUT()
        sut.isEnabled = true
        sut.note("state", "monitoring")
        sut.note("pin", "pinned")
        let content = try String(contentsOf: sut.fileURL, encoding: .utf8)
        #expect(content.contains("[state] monitoring"))
        #expect(content.contains("[pin] pinned"))
        #expect(content.split(separator: "\n").count == 2)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Rotates past the byte cap; keeps exactly one predecessor (bounded)")
    func rotates() throws {
        let (sut, dir) = makeSUT(maxBytes: 120)
        sut.isEnabled = true
        for i in 0..<12 {
            sut.note("fill", "line \(i) padding padding padding")
        }
        let rotated = dir.appendingPathComponent("dockkeeper.log.1")
        #expect(FileManager.default.fileExists(atPath: rotated.path))
        let liveSize = (try FileManager.default.attributesOfItem(atPath: sut.fileURL.path)[.size] as? Int) ?? 0
        #expect(liveSize < 240, "live file must stay near the cap after rotation")
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        #expect(names == ["dockkeeper.log", "dockkeeper.log.1"], "exactly one predecessor is kept")
        try? FileManager.default.removeItem(at: dir)
    }

    /// #95: enabling diagnostics prunes old files, but only the ones it wrote.
    @Test("Pruning on enable spares unrelated old files and removes its own")
    func pruneIsScopedToOwnFiles() throws {
        let (_, dir) = makeSUT()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let old = Date().addingTimeInterval(-30 * 24 * 3600)
        let names = ["saved-for-issue.log", "notes.txt", "dockkeeper.log", "dockkeeper.log.1"]
        for name in names {
            let url = dir.appendingPathComponent(name)
            FileManager.default.createFile(atPath: url.path, contents: Data("x".utf8))
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
        }
        let sut = FileDiagnostics(directory: dir, maxBytes: 200)
        sut.isEnabled = true
        let left = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        #expect(left == ["notes.txt", "saved-for-issue.log"])
        try? FileManager.default.removeItem(at: dir)
    }
}

@Suite("RecoveryState menu symbol")
struct MenuSymbolTests {

    @Test("Every state maps to a visually distinct, intentional symbol")
    func mapping() {
        #expect(RecoveryState.disabled.menuSymbolName == "rectangle.dashed")
        #expect(RecoveryState.monitoring.menuSymbolName == "dock.rectangle")
        #expect(RecoveryState.restoring.menuSymbolName == "dock.rectangle")
        #expect(RecoveryState.preferredDisplayMissing.menuSymbolName == "dock.rectangle")
        #expect(RecoveryState.degraded.menuSymbolName == "exclamationmark.triangle")
        #expect(RecoveryState.error(.oscillation).menuSymbolName == "exclamationmark.triangle")
        #expect(RecoveryState.paused.menuSymbolName == "pause.rectangle")
        // The v0.1 bug was enabled == disabled; pin the distinction.
        #expect(RecoveryState.monitoring.menuSymbolName != RecoveryState.disabled.menuSymbolName)
    }
}
