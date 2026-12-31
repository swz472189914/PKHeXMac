import XCTest
import AppKit
import SwiftUI
import Combine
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
        XCTAssertEqual(overview.catalog.natures.count, 25)
        XCTAssertTrue(overview.catalog.moves.contains(where: { $0.id == 85 }))
        XCTAssertFalse(overview.history.hasChanges)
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

    @MainActor
    func testBoxRearrangeAndUndo() async {
        let model = AppModel(bridge: CoreBridge(executableURL: executable))
        await complete(model, action: model.loadDemo)
        XCTAssertTrue(model.canRearrange)
        await complete(model) { model.rearrange(toBox: 1, slot: 29, confirmed: false) }
        XCTAssertNil(model.error)
        XCTAssertEqual(model.selectedBox, 1)
        XCTAssertEqual(model.selectedSlot, 29)
        XCTAssertEqual(model.detail?.pokemon.species, 25)
        XCTAssertEqual(model.overview?.boxes[0].count, 11)
        await complete(model, action: model.undo)
        XCTAssertEqual(model.detail?.pokemon.species, 0)
        XCTAssertFalse(model.hasUnsavedChanges)
        await complete(model, action: model.redo)
        XCTAssertEqual(model.detail?.pokemon.species, 25)
    }

    @MainActor
    func testAbilityAndBallEditing() async {
        let model = AppModel(bridge: CoreBridge(executableURL: executable))
        await complete(model, action: model.loadDemo)
        XCTAssertTrue(model.detail?.canEditAbility == true)
        XCTAssertTrue(model.overview?.catalog.balls.contains(where: { $0.id == 3 }) == true)
        model.draft?.abilitySlot = 2
        model.draft?.ballId = 3
        XCTAssertTrue(model.canApply)
        await complete(model, action: model.apply)
        XCTAssertEqual(model.detail?.abilitySlot, 2)
        XCTAssertEqual(model.detail?.ballId, 3)
        await complete(model, action: model.undo)
        XCTAssertEqual(model.detail?.ballId, 4)
        model.draft?.formId = 255
        XCTAssertFalse(model.canApply)
    }

    func testAdvancedEditingAndUndoRedo() async throws {
        let bridge = CoreBridge(executableURL: executable)
        let overview = try await bridge.request(BridgeRequest(command: "demo"), as: SaveOverview.self)
        let detail = try await bridge.request(BridgeRequest(command: "detail", box: 0, slot: 0), as: PokemonDetail.self)
        var draft = EditDraft(detail)
        draft.evs = [252, 0, 0, 252, 6, 0]
        draft.natureId = 3
        draft.itemId = try XCTUnwrap(overview.catalog.items.first(where: { $0.id > 0 })).id
        draft.moveIds = [85, 98, 33, 0]
        XCTAssertNil(draft.validationError(for: detail))
        let updated = try await bridge.request(BridgeRequest(command: "update", box: 0, slot: 0,
            nickname: draft.nickname, level: draft.level, friendship: draft.friendship, ivs: draft.ivs,
            evs: draft.evs, natureId: draft.natureId, itemId: draft.itemId, moveIds: draft.moveIds), as: PokemonDetail.self)
        XCTAssertEqual(updated.evs, draft.evs)
        XCTAssertEqual(updated.natureId, 3)
        XCTAssertEqual(updated.moveIds, [85, 98, 33, 0])
        XCTAssertTrue(updated.history.canUndo)
        XCTAssertTrue(updated.history.hasChanges)
        let undone = try await bridge.request(BridgeRequest(command: "undo", box: 0, slot: 0), as: HistoryResult.self)
        XCTAssertEqual(undone.detail?.evs, detail.evs)
        XCTAssertFalse(undone.history.hasChanges)
        XCTAssertTrue(undone.history.canRedo)
        let redone = try await bridge.request(BridgeRequest(command: "redo", box: 0), as: HistoryResult.self)
        XCTAssertNil(redone.detail)
        XCTAssertTrue(redone.history.hasChanges)
        XCTAssertEqual(redone.contents.slots.first?.species, 25)
        draft.evs = [252, 252, 252, 0, 0, 0]
        XCTAssertNotNil(draft.validationError(for: updated))
        draft = EditDraft(updated)
        draft.moveIds = [85, 85, 0, 0]
        XCTAssertNotNil(draft.validationError(for: updated))
        draft.moveIds = [85, 0, 98, 0]
        XCTAssertNotNil(draft.validationError(for: updated))
        draft = EditDraft(updated)
        draft.natureId = 25
        XCTAssertNotNil(draft.validationError(for: updated))
    }

    @MainActor
    func testEntityImportAndBoxMetadata() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixture = root.appendingPathComponent("Upstream/Tests/PKHeX.Core.Tests/Legality/Legal/Generation 6/263 - Zigzagoon - 2746E8288E7E.pk6")
        let originalBytes = try Data(contentsOf: fixture)
        let model = AppModel(bridge: CoreBridge(executableURL: executable))
        await complete(model, action: model.loadDemo)
        await complete(model) { model.selectSlot(29) }
        XCTAssertTrue(model.canImportEntity)
        XCTAssertFalse(model.canExportEntity)
        await complete(model) { model.importEntity(from: fixture, replacing: false) }
        XCTAssertNil(model.error)
        XCTAssertEqual(model.detail?.pokemon.species, 263)
        XCTAssertEqual(model.overview?.boxes.first?.count, 13)
        XCTAssertTrue(model.hasAppliedChanges)
        XCTAssertEqual(try Data(contentsOf: fixture), originalBytes)
        await complete(model) { model.renameBox("Favorites") }
        XCTAssertEqual(model.boxName, "Favorites")
        await complete(model, action: model.undo)
        XCTAssertNotEqual(model.boxName, "Favorites")
        XCTAssertEqual(model.overview?.boxes.first?.count, 13)
        await complete(model, action: model.undo)
        XCTAssertFalse(model.hasUnsavedChanges)
        XCTAssertEqual(model.overview?.boxes.first?.count, 12)
        XCTAssertEqual(model.detail?.pokemon.species, 0)
        await complete(model, action: model.redo)
        XCTAssertEqual(model.overview?.boxes.first?.count, 13)
        XCTAssertEqual(model.detail?.pokemon.species, 263)
        XCTAssertFalse(model.canExportEntity, "Demo entity exports are blocked")
    }

    @MainActor
    func testAppModelAppliesAndRestoresHistory() async {
        let model = AppModel(bridge: CoreBridge(executableURL: executable))
        await complete(model, action: model.loadDemo)
        XCTAssertNil(model.error)
        XCTAssertNotNil(model.detail)
        XCTAssertFalse(model.hasUnsavedChanges)
        model.draft?.evs = [252, 0, 0, 252, 6, 0]
        model.draft?.natureId = 3
        XCTAssertTrue(model.canApply)
        await complete(model, action: model.apply)
        XCTAssertNil(model.error)
        XCTAssertTrue(model.canUndo)
        XCTAssertTrue(model.hasAppliedChanges)
        XCTAssertEqual(model.detail?.evs, [252, 0, 0, 252, 6, 0])
        await complete(model, action: model.undo)
        XCTAssertFalse(model.hasUnsavedChanges)
        XCTAssertTrue(model.canRedo)
        XCTAssertEqual(model.draft?.evs, [0, 0, 0, 0, 0, 0])
        await complete(model, action: model.redo)
        XCTAssertTrue(model.hasAppliedChanges)
        XCTAssertFalse(model.canExport)
        model.draft?.nickname = "Unsaved"
        XCTAssertFalse(model.canUndo, "Don't silently discard an unapplied draft")
        model.resetDraft()
        XCTAssertTrue(model.canUndo)
    }

    @MainActor
    private func complete(_ model: AppModel, action: () -> Void) async {
        let done = expectation(description: "Model operation completed")
        let subscription = model.$busy.dropFirst().filter { !$0 }.first().sink { _ in done.fulfill() }
        action()
        await fulfillment(of: [done], timeout: 10)
        withExtendedLifetime(subscription) {}
    }

    func testSafetyStoreIsolatedBySession() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("pkhex-safety-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let first = SafetyConfiguration(directory: root)
        let second = SafetyConfiguration(directory: root)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Recovery"), withIntermediateDirectories: true)
        try Data("first".utf8).write(to: first.recoveryFile)
        try Data("second".utf8).write(to: second.recoveryFile)
        try first.discardOwnRecovery()
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.recoveryFile.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.recoveryFile.path))
        try second.discardOwnRecovery()
        let bridge = CoreBridge(executableURL: executable, safety: first)
        let records = try await bridge.request(BridgeRequest(command: "listRecovery"), as: [RecoveryInfo].self)
        XCTAssertTrue(records.isEmpty)
        _ = try await bridge.request(BridgeRequest(command: "demo"), as: SaveOverview.self)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.recoveryFile.path), "Demo never checkpoints")
        do {
            _ = try await bridge.request(BridgeRequest(command: "restoreRecovery", recoveryId: "../escape"), as: SaveOverview.self)
            XCTFail("Invalid recovery ID must be rejected")
        } catch { XCTAssertFalse(error.localizedDescription.isEmpty) }
    }

    @MainActor
    func testBatchSelectionAndAtomicUndo() async {
        let model = AppModel(bridge: CoreBridge(executableURL: executable))
        await complete(model, action: model.loadDemo)
        model.selectVisibleBatchSlots()
        XCTAssertEqual(model.selectedBatchSlots.count, 12)
        model.search = "25"
        XCTAssertTrue(model.selectedBatchSlots.isEmpty)
        model.selectVisibleBatchSlots()
        XCTAssertEqual(model.selectedBatchSlots, [0])
        model.search = ""
        model.selectedBatchSlots = [0, 1]
        var value = BatchDraft()
        value.editLevel = true
        value.level = 50
        XCTAssertNil(value.validationError(generation: 6))
        await complete(model) { model.applyBatch(value, confirmed: true) }
        XCTAssertNil(model.error)
        XCTAssertEqual(model.contents?.slots[0].level, 50)
        XCTAssertEqual(model.contents?.slots[1].level, 50)
        XCTAssertTrue(model.selectedBatchSlots.isEmpty)
        await complete(model, action: model.undo)
        XCTAssertFalse(model.hasUnsavedChanges)
        XCTAssertEqual(model.contents?.slots[0].level, 15)
        XCTAssertEqual(model.contents?.slots[1].level, 18)
        model.selectedBatchSlots = [0]
        await complete(model) { model.selectBox(1) }
        XCTAssertTrue(model.selectedBatchSlots.isEmpty)
        value.level = 101
        XCTAssertNotNil(value.validationError(generation: 6))
    }

    @MainActor
    func testTrainerProfileAndModalProtection() async throws {
        let model = AppModel(bridge: CoreBridge(executableURL: executable))
        await complete(model, action: model.loadDemo)
        let profile = try XCTUnwrap(model.overview?.profile)
        XCTAssertTrue(model.canEditTrainer)
        let value = TrainerDraft(name: "MacTrainer", money: 123456)
        XCTAssertNil(value.validationError(for: profile))
        await complete(model) { model.updateTrainer(value, confirmedName: true) }
        XCTAssertEqual(model.overview?.trainer, "MacTrainer")
        XCTAssertEqual(model.overview?.profile.money, 123456)
        XCTAssertEqual(model.detail?.trainer, "Preview")
        await complete(model, action: model.undo)
        XCTAssertEqual(model.overview?.trainer, "Preview")
        XCTAssertEqual(model.overview?.profile.money, 0)
        XCTAssertFalse(model.hasUnsavedChanges)
        XCTAssertNotNil(TrainerDraft(name: "", money: 0).validationError(for: profile))
        XCTAssertNotNil(TrainerDraft(name: "Preview", money: profile.maxMoney + 1).validationError(for: profile))
        let delegate = AppDelegate()
        delegate.model = model
        model.showingTrainerEditor = true
        XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateCancel)
        model.showingTrainerEditor = false
        model.showingBoxNameEditor = true
        XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateCancel)
        model.showingBoxNameEditor = false
    }

    @MainActor
    func testInventoryEditingAndUndo() async throws {
        let model = AppModel(bridge: CoreBridge(executableURL: executable)); await complete(model, action: model.loadDemo)
        await complete(model, action: model.openInventory)
        let pouch = try XCTUnwrap(model.inventory?.pouches.first(where: { $0.canEdit && $0.options.contains(where: { $0.maxCount > 1 }) }))
        let item = try XCTUnwrap(pouch.options.first(where: { $0.maxCount > 1 }))
        await complete(model) { model.updateInventory(pouch: pouch.id, row: 0, item: item.id, count: 5, confirmed: false) }
        XCTAssertNil(model.error); XCTAssertTrue(model.hasAppliedChanges)
        XCTAssertEqual(model.inventory?.pouches.first(where: { $0.id == pouch.id })?.rows[0].count, 5)
        model.showingInventory = false
        await complete(model, action: model.undo); XCTAssertFalse(model.hasUnsavedChanges)
    }

    @MainActor
    func testDexEditingAndUndo() async {
        let model = AppModel(bridge: CoreBridge(executableURL: executable)); await complete(model, action: model.loadDemo)
        await complete(model, action: model.openDex); XCTAssertTrue(model.dex?.canEdit == true)
        await complete(model) { model.updateDex(species: 25, seen: true, caught: true) }
        XCTAssertNil(model.error); XCTAssertTrue(model.dex?.entries.first(where: { $0.id == 25 })?.caught == true)
        model.showingDex = false; await complete(model, action: model.undo); XCTAssertFalse(model.hasUnsavedChanges)
    }

    @MainActor
    func testPartyTransferAndUndo() async {
        let model = AppModel(bridge: CoreBridge(executableURL: executable)); await complete(model, action: model.loadDemo)
        await complete(model) { model.rearrange(toBox: -1, slot: 3, confirmed: false) }
        XCTAssertNil(model.error); XCTAssertEqual(model.selectedBox, -1); XCTAssertEqual(model.overview?.partyCount, 4)
        await complete(model, action: model.undo); XCTAssertEqual(model.overview?.partyCount, 3); XCTAssertFalse(model.hasUnsavedChanges)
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
