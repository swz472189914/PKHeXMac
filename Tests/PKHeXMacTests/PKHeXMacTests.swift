import XCTest
import AppKit
import SwiftUI
@testable import PKHeXMac

final class PKHeXMacTests: XCTestCase {
    private var executable: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["PKHEX_BRIDGE_EXECUTABLE"] ??
            FileManager.default.currentDirectoryPath + "/dist/PKHeX for Mac.app/Contents/Helpers/PKHeXMac.Bridge")
    }

    func testBridgeAndDraftValidation() async throws {
        let bridge = CoreBridge(executableURL: executable)
        let overview = try await bridge.request(BridgeRequest(command: "demo"), as: SaveOverview.self)
        XCTAssertTrue(overview.isDemo)
        XCTAssertEqual(overview.boxes.first?.count, 12)
        let box = try await bridge.request(BridgeRequest(command: "box", box: 0), as: BoxContents.self)
        XCTAssertEqual(box.slots.count, 30)
        XCTAssertEqual(box.slots.filter(\.occupied).count, 12)
        let detail = try await bridge.request(BridgeRequest(command: "detail", box: 0, slot: 0), as: PokemonDetail.self)
        XCTAssertEqual(detail.pokemon.species, 25)
        XCTAssertEqual(detail.ivs.count, 6)
        var draft = EditDraft(detail)
        XCTAssertNil(draft.validationError(for: detail))
        draft.level = 101
        XCTAssertNotNil(draft.validationError(for: detail))
        draft = EditDraft(detail)
        draft.nickname = "\n"
        XCTAssertNotNil(draft.validationError(for: detail))
        draft = EditDraft(detail)
        draft.nickname = String(repeating: "😀", count: detail.maxNicknameLength)
        XCTAssertNotNil(draft.validationError(for: detail))
        draft = EditDraft(detail)
        draft.ivs[0] = 32
        XCTAssertNotNil(draft.validationError(for: detail))

        let edited = try await bridge.request(BridgeRequest(command: "update", box: 0, slot: 0,
            nickname: "MacPreview", level: 42, friendship: 200, ivs: [31, 30, 29, 28, 27, 26]), as: PokemonDetail.self)
        XCTAssertEqual(edited.pokemon.nickname, "MacPreview")
        XCTAssertEqual(edited.pokemon.level, 42)
        XCTAssertEqual(edited.friendship, 200)
        do {
            _ = try await bridge.request(BridgeRequest(command: "export", path: "/unused/demo.sav"), as: ExportResult.self)
            XCTFail("Demo must not export")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("演示"))
        }
        // A rejected request must not desynchronize the next JSON response.
        let party = try await bridge.request(BridgeRequest(command: "box", box: -1), as: BoxContents.self)
        XCTAssertEqual(party.slots.count, 3)
    }

    func testMissingHelperReportsActionableError() async {
        let bridge = CoreBridge(executableURL: URL(fileURLWithPath: "/nonexistent/pkhex-helper"))
        do {
            _ = try await bridge.request(BridgeRequest(command: "demo"), as: SaveOverview.self)
            XCTFail("Missing helper should fail")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("scripts/build.sh"))
        }
    }

    @MainActor
    func testNativeLayoutAndEditorState() async throws {
        let bridge = CoreBridge(executableURL: executable)
        let overview = try await bridge.request(BridgeRequest(command: "demo"), as: SaveOverview.self)
        let contents = try await bridge.request(BridgeRequest(command: "box", box: 0), as: BoxContents.self)
        let detail = try await bridge.request(BridgeRequest(command: "detail", box: 0, slot: 0), as: PokemonDetail.self)
        let model = AppModel()
        model.overview = overview
        model.contents = contents
        model.detail = detail
        model.draft = EditDraft(detail)
        model.selectedSlot = 0
        XCTAssertFalse(model.hasDraftChanges)
        XCTAssertFalse(model.canExport, "Demo cannot export")
        model.search = "25"
        XCTAssertEqual(model.visibleSlots.map(\.species), [25])
        model.search = "no matching species"
        XCTAssertTrue(model.visibleSlots.isEmpty)
        model.search = ""
        model.draft?.nickname = "MacPreview"
        XCTAssertTrue(model.hasDraftChanges)
        XCTAssertTrue(model.canApply)
        model.resetDraft()
        XCTAssertFalse(model.hasDraftChanges)

        // Render an offscreen AppKit-hosted SwiftUI view; no screen-recording or GUI automation permissions needed.
        let delegate = AppDelegate()
        delegate.model = model
        let host = NSHostingView(rootView: ContentView(model: model, delegate: delegate))
        host.frame = NSRect(x: 0, y: 0, width: 1240, height: 820)
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertGreaterThan(bitmap.pixelsWide, 0)
        XCTAssertGreaterThan(bitmap.pixelsHigh, 0)
    }
}
