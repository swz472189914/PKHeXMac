using System.Text.Json;
using PKHeX.Core;

namespace PKHeXMac.Bridge;

internal static class SelfTest
{
    internal static int Run()
    {
        string directory = Path.Combine(Path.GetTempPath(), $"pkhexmac-test-{Guid.NewGuid():N}");
        Directory.CreateDirectory(directory);
        try
        {
            var session = new SaveSession();
            Reject(() => session.Box(0));
            var overview = session.Demo();
            Check(overview.IsDemo && overview.Boxes[0].Count == 12, "Demo overview");
            Check(session.Box(-1).Slots.Length == 3, "Party browsing");
            Reject(() => session.Box(-2));
            Reject(() => session.Detail(0, 30));
            Reject(() => session.Export(Path.Combine(directory, "demo.sav")));

            string input = Path.Combine(directory, "original.sav");
            var fixture = SaveSession.CreateDemo();
            // Blank constructors omit the on-disk identification footer; add it only to this parser fixture.
            System.Buffers.Binary.BinaryPrimitives.WriteUInt32LittleEndian(fixture.Data[^0x1F0..], 0x42454546);
            var pk = fixture.GetBoxSlotAtIndex(0, 0);
            pk.EXP += 7;
            pk.Move1_PP = 7;
            pk.Move1_PPUps = 1;
            fixture.SetBoxSlotAtIndex(pk, 0, 0, EntityImportSettings.FromFlags(EntityImportFlags.Checksum));
            var injured = fixture.GetPartySlotAtIndex(0);
            injured.Stat_HPCurrent = 5;
            injured.Status_Condition = 0x10;
            fixture.SetPartySlotAtIndex(injured, 0, EntityImportSettings.FromFlags(EntityImportFlags.Checksum));
            File.WriteAllBytes(input, fixture.Write().ToArray());
            byte[] original = File.ReadAllBytes(input);
            overview = session.Open(input);
            Check(!overview.IsDemo && overview.ChecksumsValid, "Real file detection and checksums");
            var before = session.Detail(0, 0);

            Reject(() => Edit(session, before, level: 101));
            Reject(() => Edit(session, before, nickname: ""));
            Reject(() => Edit(session, before, ivs: new[] { 32, 1, 1, 1, 1, 1 }));
            Reject(() => Edit(session, before, evs: new[] { 252, 252, 252, 0, 0, 0 }));
            Reject(() => Edit(session, before, evs: new[] { -1, 0, 0, 0, 0, 0 }));
            Reject(() => Edit(session, before, nature: 25));
            Reject(() => Edit(session, before, item: 99999));
            Reject(() => Edit(session, before, moves: new[] { 85, 85, 0, 0 }));
            Reject(() => Edit(session, before, moves: new[] { 85, 0, 98, 0 }));
            Reject(() => Edit(session, before, moves: new[] { 99999, 0, 0, 0 }));
            Check(session.Detail(0, 0).Pokemon.Nickname == before.Pokemon.Nickname, "Failed edits are atomic");
            Reject(() => session.Open(Path.Combine(directory, "missing.sav")));
            string invalid = Path.Combine(directory, "invalid.sav");
            File.WriteAllText(invalid, "not a save");
            Reject(() => session.Open(invalid));
            Check(session.Detail(0, 0).Pokemon.Species == 25, "Failed open preserves session");

            var edited = Edit(session, before, nickname: "MacPreview");
            Check(edited.Pokemon.Nickname == "MacPreview", "Nickname editing");
            Check(session.History.CanUndo && session.History.HasChanges, "Applied edit creates history");
            var undone = ChangeHistory(session, true);
            Check(undone.Detail!.Pokemon.Nickname == before.Pokemon.Nickname && !undone.History.HasChanges && undone.History.CanRedo, "Undo restores original");
            var redone = ChangeHistory(session, false);
            Check(redone.Detail!.Pokemon.Nickname == "MacPreview" && redone.History.HasChanges, "Redo restores edit");
            string output = Path.Combine(directory, "edited.sav");
            Reject(() => session.Export(input));
            session.Export(output);
            Check(File.ReadAllBytes(input).SequenceEqual(original), "Source unchanged");
            var exported = SaveUtil.GetSaveFile(output)!;
            Check(exported.ChecksumsValid, "Export checksums");
            Check(exported.GetBoxSlotAtIndex(0, 0).EXP == pk.EXP, "Nickname edits preserve precise EXP");
            Check(exported.GetBoxSlotAtIndex(0, 0).Move1_PP == 7 && exported.GetBoxSlotAtIndex(0, 0).Move1_PPUps == 1, "Unchanged PP preserved");
            Check(!session.History.HasChanges, "Export marks current revision saved");
            Check(ChangeHistory(session, true).History.HasChanges, "Undo after export is unsaved");
            Check(!ChangeHistory(session, false).History.HasChanges, "Redo back to exported revision is saved");
            Check(exported.GetBoxSlotAtIndex(0, 1).Data.SequenceEqual(fixture.GetBoxSlotAtIndex(0, 1).Data), "Unrelated slot unchanged");
            byte[] firstExport = File.ReadAllBytes(output);
            Reject(() => session.Export(output));
            Check(File.ReadAllBytes(output).SequenceEqual(firstExport), "Existing output never overwritten");
            Reject(() => session.Export(Path.Combine(directory, "missing-dir", "save.sav")));
            Check(Directory.GetFiles(directory, ".pkhex-*.tmp").Length == 0, "Temporary files cleaned");

            int item = overview.Catalog.Items.First(x => x.Id > 0).Id;
            var advanced = Edit(session, session.Detail(0, 0), evs: new[] { 252, 0, 0, 252, 6, 0 },
                nature: 3, item: item, moves: new[] { 85, 98, 33, 0 });
            Check(advanced.Evs.Sum() == 510 && advanced.NatureId == 3 && advanced.ItemId == item, "Advanced editing");
            string advancedOutput = Path.Combine(directory, "advanced.sav");
            session.Export(advancedOutput);
            var advancedPK = SaveUtil.GetSaveFile(advancedOutput)!.GetBoxSlotAtIndex(0, 0);
            Check(advancedPK.Move1 == 85 && advancedPK.Move1_PPUps == 0 && advancedPK.Move1_PP == advancedPK.GetMovePP(85, 0), "Changed move PP refreshed");
            Check(advancedPK.PID == pk.PID && advancedPK.EncryptionConstant == pk.EncryptionConstant, "Identity unchanged");

            var party = session.Detail(-1, 0);
            Edit(session, party, level: 50, ivs: new[] { 31, 30, 29, 28, 27, 26 }, evs: new[] { 252, 0, 0, 252, 6, 0 });
            string partyOutput = Path.Combine(directory, "party.sav");
            session.Export(partyOutput);
            var partySave = SaveUtil.GetSaveFile(partyOutput)!;
            var partyPK = partySave.GetPartySlotAtIndex(0);
            Check(partyPK.CurrentLevel == 50 && partyPK.Stat_Level == 50 && partyPK.IV_SPE == 26, "Party editing and stats");
            Check(partySave.PartyCount == 3 && partySave.ChecksumsValid, "Party count and checksums preserved");
            Check(partyPK.Stat_HPCurrent == 5 && partyPK.Status_Condition == 0x10, "Party edits do not heal HP or status");
            ChangeHistory(session, true, -1);
            Edit(session, session.Detail(-1, 0), nickname: "NewBranch");
            Check(!session.History.CanRedo && session.History.HasChanges, "New edits discard redo without aliasing saved revisions");
            session.Open(input);
            Check(!session.History.CanUndo && !session.History.CanRedo && !session.History.HasChanges, "Open resets history");
            Check(!Edit(session, session.Detail(0, 0)).History.CanUndo, "No-op edit does not dirty the save");
            for (int i = 0; i < 25; i++) Edit(session, session.Detail(0, 0), nickname: $"History{i}");
            for (int i = 0; i < 20; i++) ChangeHistory(session, true);
            Reject(() => ChangeHistory(session, true));
            Check(session.Detail(0, 0).Pokemon.Nickname == "History4", "History bounded to 20 edits");
            Check(File.ReadAllBytes(input).SequenceEqual(original), "Source still unchanged after history operations");
            TestOtherFormats(directory);
            Console.WriteLine("PASS: parsing, advanced editing, validation, atomic edits, source protection, checksums, EXP/PP preservation, party stats, undo/redo, history limits, format-specific rules.");
            return 0;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine(ex);
            return 1;
        }
        finally
        {
            // Only this test's uniquely created directory is removed.
            Directory.Delete(directory, true);
        }
    }

    private static PokemonDetail Edit(SaveSession session, PokemonDetail detail, string? nickname = null, int? level = null,
        int[]? ivs = null, int[]? evs = null, int? nature = null, int? item = null, int[]? moves = null)
    {
        using var json = JsonDocument.Parse(JsonSerializer.Serialize(new
        {
            command = "update", box = detail.Box, slot = detail.Pokemon.Slot,
            nickname = nickname ?? detail.Pokemon.Nickname, level = level ?? detail.Pokemon.Level,
            friendship = detail.Friendship, ivs = ivs ?? detail.Ivs,
            evs = evs ?? detail.Evs, natureId = nature ?? detail.NatureId, itemId = item ?? detail.ItemId,
            moveIds = moves ?? detail.MoveIds,
        }));
        return session.Update(json.RootElement);
    }

    private static HistoryResult ChangeHistory(SaveSession session, bool backwards, int box = 0)
    {
        using var json = JsonDocument.Parse(JsonSerializer.Serialize(new { box, slot = 0 }));
        return session.ChangeHistory(backwards, json.RootElement);
    }

    private static void TestOtherFormats(string directory)
    {
        var settings = EntityImportSettings.FromFlags(EntityImportFlags.Checksum);
        var sword = new SAV8BS { Version = GameVersion.BD, OT = "Preview", Language = 2 };
        var minted = new PB8 { Species = 25, Nickname = "Pikachu", Language = 2, Version = GameVersion.BD,
            Nature = Nature.Hardy, StatAlignment = Nature.Jolly, CurrentLevel = 20, Move1 = 85 };
        sword.SetBoxSlotAtIndex(minted, 0, 0, settings);
        string swordPath = Path.Combine(directory, "diamond.sav");
        File.WriteAllBytes(swordPath, sword.Write().ToArray());
        var session = new SaveSession();
        session.Open(swordPath);
        var detail = session.Detail(0, 0);
        Edit(session, detail, nature: 3);
        string swordOutput = Path.Combine(directory, "diamond-edited.sav");
        session.Export(swordOutput);
        var result = SaveUtil.GetSaveFile(swordOutput)!.GetBoxSlotAtIndex(0, 0);
        Check(result.Nature == Nature.Adamant && result.StatAlignment == Nature.Jolly, "Existing mint nature preserved");

        // Build only the sector layout/identifiers required by the parser, not a playable game save.
        byte[] raw = new byte[SaveUtil.SIZE_G3RAW];
        for (int bank = 0; bank < 2; bank++)
            for (int sector = 0; sector < 14; sector++)
                System.Buffers.Binary.BinaryPrimitives.WriteInt16LittleEndian(raw.AsSpan(bank * 0xE000 + sector * 0x1000 + 0xFF4), (short)sector);
        var emerald = new SAV3E(raw) { OT = "Preview", Language = 2 };
        emerald.SmallBlock.SecurityKey = 2;
        emerald.Small[0x890] = 1;
        var gen3 = new PK3 { Species = 25, Nickname = "Pikachu", Language = 2, Version = GameVersion.E,
            PID = 0x12345678, CurrentLevel = 20, Move1 = 85 };
        emerald.SetBoxSlotAtIndex(gen3, 0, 0, settings);
        string emeraldPath = Path.Combine(directory, "emerald.sav");
        File.WriteAllBytes(emeraldPath, emerald.Write().ToArray());
        session.Open(emeraldPath);
        detail = session.Detail(0, 0);
        Check(!detail.CanEditNature && detail.MaxEV == 255, "Gen3 nature and EV limits");
        Reject(() => Edit(session, detail, nature: (detail.NatureId + 1) % 25));
        Edit(session, detail, evs: new[] { 255, 255, 0, 0, 0, 0 });
        Check(session.Detail(0, 0).Evs.Sum() == 510, "Gen3 permits 255 per stat");
    }

    private static void Reject(Action action)
    {
        try { action(); }
        catch { return; }
        throw new Exception("Expected operation to be rejected.");
    }

    private static void Check(bool value, string message)
    {
        if (!value) throw new Exception($"Failed: {message}");
    }
}
