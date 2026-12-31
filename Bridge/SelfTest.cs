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
            TestEntityFiles(directory, input, original);
            TestRearrange(input, original);
            TestAppearance(directory, input);
            TestSafety(directory, input, original);
            TestBatch(input, original);
            TestTrainer(input, original);
            TestInventory(input, original);
            TestDex(input);
            TestPartyTransfer(input);
            Console.WriteLine("PASS: parsing, editing, atomic batches, trainer profiles, source protection, checksums, EXP/PP, party stats, history, format rules, entity files, box arrangement, private backups and recovery.");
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
        int[]? ivs = null, int[]? evs = null, int? nature = null, int? item = null, int[]? moves = null,
        int? form = null, int? ability = null, int? ball = null)
    {
        using var json = JsonDocument.Parse(JsonSerializer.Serialize(new
        {
            command = "update", box = detail.Box, slot = detail.Pokemon.Slot,
            nickname = nickname ?? detail.Pokemon.Nickname, level = level ?? detail.Pokemon.Level,
            friendship = detail.Friendship, ivs = ivs ?? detail.Ivs,
            evs = evs ?? detail.Evs, natureId = nature ?? detail.NatureId, itemId = item ?? detail.ItemId,
            moveIds = moves ?? detail.MoveIds,
            formId = form ?? detail.Pokemon.Form, abilitySlot = ability ?? detail.AbilitySlot, ballId = ball ?? detail.BallId,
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
        sword.SetPartyData([minted], EntityImportSettings.SlotTransition);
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
        ExerciseVerifiedExtensions(session);

        // Build only the sector layout/identifiers required by the parser, not a playable game save.
        byte[] raw = new byte[SaveUtil.SIZE_G3RAW];
        for (int bank = 0; bank < 2; bank++)
            for (int sector = 0; sector < 14; sector++)
                System.Buffers.Binary.BinaryPrimitives.WriteInt16LittleEndian(raw.AsSpan(bank * 0xE000 + sector * 0x1000 + 0xFF4), (short)sector);
        // Gen3 distinguishes INT from JP by the final two bytes of the trainer-name buffer, not Language.
        raw[6] = raw[7] = raw[0xE006] = raw[0xE007] = 0xFF;
        var emerald = new SAV3E(raw) { OT = "Preview", Language = 2 };
        emerald.SmallBlock.SecurityKey = 2;
        emerald.Small[0x890] = 1;
        var gen3 = new PK3 { Species = 25, Nickname = "Pikachu", Language = 2, Version = GameVersion.E,
            PID = 0x12345678, CurrentLevel = 20, Move1 = 85 };
        emerald.SetBoxSlotAtIndex(gen3, 0, 0, settings);
        emerald.SetPartyData([gen3], EntityImportSettings.SlotTransition);
        string emeraldPath = Path.Combine(directory, "emerald.sav");
        File.WriteAllBytes(emeraldPath, emerald.Write().ToArray());
        session.Open(emeraldPath);
        detail = session.Detail(0, 0);
        Check(!detail.CanEditNature && detail.MaxEV == 255, "Gen3 nature and EV limits");
        Reject(() => Edit(session, detail, nature: (detail.NatureId + 1) % 25));
        Edit(session, detail, evs: new[] { 255, 255, 0, 0, 0, 0 });
        Check(session.Detail(0, 0).Evs.Sum() == 510, "Gen3 permits 255 per stat");
        var trainer = Trainer(session, "Mac", 54321, true);
        Check(trainer.Profile.Name == "Mac" && trainer.Profile.Money == 54321 && trainer.Profile.MaxMoney == 999999, "Gen3 trainer and money limits");
        ExerciseVerifiedExtensions(session);
        byte[] jpRaw = raw.ToArray();
        jpRaw[6] = jpRaw[7] = jpRaw[0xE006] = jpRaw[0xE007] = 0;
        var japanese = new SAV3E(jpRaw) { OT = "サトシ", Language = 1 };
        string japanesePath = Path.Combine(directory, "japanese.sav");
        File.WriteAllBytes(japanesePath, japanese.Write().ToArray());
        var jpOverview = session.Open(japanesePath);
        Check(jpOverview.Profile.MaxNameLength == 5, "Japanese Gen3 trainer limit is 5");
        Reject(() => Trainer(session, "Mac", 0, true));
        Check(!session.History.HasChanges, "Unsupported Japanese glyphs rejected atomically");
        Check(Trainer(session, "マック", 12345, true).Profile.Name == "マック", "Japanese trainer glyphs round trip");
    }

    private static void ExerciseVerifiedExtensions(SaveSession session)
    {
        using var dex = JsonDocument.Parse("{\"box\":0,\"slot\":0,\"speciesId\":25,\"seen\":true,\"caught\":true}");
        Check(session.UpdateDex(dex.RootElement).Dex.Entries.First(x => x.Id == 25).Caught, "Verified format dex update");
        var pouch = session.Inventory().Pouches.FirstOrDefault(p => p.CanEdit && p.Options.Any(x => x.MaxCount > 1));
        if (pouch != null)
        {
            var item = pouch.Options.First(x => x.MaxCount > 1);
            using var inventory = JsonDocument.Parse(JsonSerializer.Serialize(new { box = 0, slot = 0, pouchId = pouch.Id, inventorySlot = 0, itemId = item.Id, count = 2 }));
            Check(session.UpdateInventory(inventory.RootElement).Inventory.Pouches.First(p => p.Id == pouch.Id).Rows[0].Count == 2, "Verified format inventory update");
        }
        using var transfer = JsonDocument.Parse("{\"command\":\"swapBoxSlots\",\"box\":0,\"slot\":0,\"targetBox\":-1,\"targetSlot\":1}");
        Check(((HistoryResult)session.Handle(transfer.RootElement)).PartyCount == 2, "Verified format party append");
    }

    private static void TestEntityFiles(string directory, string input, byte[] original)
    {
        var session = new SaveSession();
        session.Open(input);
        string entityPath = Path.Combine(directory, "pikachu.pk6");
        ExportEntity(session, entityPath);
        byte[] entityBytes = File.ReadAllBytes(entityPath);
        var pk = EntityFormat.GetFromBytes(entityBytes, EntityContext.Gen6)!;
        Check(pk.Species == 25 && pk.Valid, "Entity export parses with valid checksum");
        Check(!session.History.HasChanges, "Entity export does not dirty save");
        Reject(() => ExportEntity(session, entityPath));
        Reject(() => ExportEntity(session, Path.Combine(directory, "wrong-extension.pk7")));
        Reject(() => ExportEntity(session, Path.Combine(directory, "empty.pk6"), slot: 29));
        Reject(() => ImportEntity(session, entityPath, slot: 0));
        Check(!session.History.HasChanges, "Unconfirmed replacement leaves history untouched");
        string originalName = ((SAV6XY)SaveUtil.GetSaveFile(input)!).GetBoxName(0);
        Check(!Rename(session, originalName).History.HasChanges, "No-op box rename");
        Reject(() => Rename(session, ""));
        Reject(() => Rename(session, "Bad\nName"));
        Reject(() => Rename(session, new string('a', 32)));
        Reject(() => Rename(session, "Party", box: -1));
        var renamed = Rename(session, "Favorites");
        Check(renamed.Boxes[0].Name == "Favorites" && renamed.Boxes[0].Count == 12, "Box rename metadata");
        var imported = ImportEntity(session, entityPath, slot: 29);
        Check(imported.Detail!.Pokemon.Species == 25 && imported.Boxes[0].Count == 13, "Import into empty slot updates count");
        Check(File.ReadAllBytes(entityPath).SequenceEqual(entityBytes), "Import source file unchanged");
        Check(ChangeHistoryAt(session, true, 29).Boxes[0].Count == 12, "Undo import updates count");
        var undone = ChangeHistoryAt(session, true, 29);
        Check(undone.Boxes[0].Name == originalName && !undone.History.HasChanges, "Undo rename restores original state");
        ChangeHistoryAt(session, false, 29);
        ChangeHistoryAt(session, false, 29);
        ExportEntity(session, Path.Combine(directory, "imported.pk6"), slot: 29);
        Check(session.History.HasChanges, "Entity export must not mark whole save exported");

        string shortFile = Path.Combine(directory, "short.pk6");
        File.WriteAllBytes(shortFile, new byte[10]);
        Reject(() => ImportEntity(session, shortFile));
        string corrupted = Path.Combine(directory, "corrupted.pk6");
        var corruptedBytes = entityBytes.ToArray();
        corruptedBytes[8] ^= 1;
        File.WriteAllBytes(corrupted, corruptedBytes);
        Reject(() => ImportEntity(session, corrupted));
        string oversized = Path.Combine(directory, "oversized.pk6");
        File.WriteAllBytes(oversized, new byte[65537]);
        Reject(() => ImportEntity(session, oversized));
        string wrongExtension = Path.Combine(directory, "wrong.pk7");
        File.WriteAllBytes(wrongExtension, entityBytes);
        Reject(() => ImportEntity(session, wrongExtension));
        var wrongFormat = new PK3 { Species = 25, Nickname = "Pikachu", Language = 2 };
        var wrongBytes = new byte[wrongFormat.SIZE_STORED];
        wrongFormat.WriteDecryptedDataStored(wrongBytes);
        string wrongFormatPath = Path.Combine(directory, "wrong-format.pk6");
        File.WriteAllBytes(wrongFormatPath, wrongBytes);
        Reject(() => ImportEntity(session, wrongFormatPath));
        Check(session.Box(0).Slots[28].Species == 0 && session.Box(0).Slots[29].Species == 25, "Rejected imports preserve target slots");
        var replaced = ImportEntity(session, entityPath, slot: 1, replace: true);
        Check(replaced.Detail!.Pokemon.Species == 25 && replaced.Boxes[0].Count == 13, "Confirmed replacement keeps count");
        string output = Path.Combine(directory, "entity-save.sav");
        session.Export(output);
        var exported = (SAV6XY)SaveUtil.GetSaveFile(output)!;
        Check(exported.GetBoxName(0) == "Favorites" && exported.GetBoxSlotAtIndex(0, 29).Species == 25 && exported.ChecksumsValid,
            "Imported entity and box name persist in exported save");
        Check(File.ReadAllBytes(input).SequenceEqual(original), "Original save unchanged after entity operations");

        session.Demo();
        Reject(() => ExportEntity(session, Path.Combine(directory, "demo.pk6")));
        TestPartyEggProtection(directory, entityBytes);
        TestLockedImport(directory);
    }

    private static void TestPartyEggProtection(string directory, byte[] entityBytes)
    {
        var fixture = SaveSession.CreateDemo();
        System.Buffers.Binary.BinaryPrimitives.WriteUInt32LittleEndian(fixture.Data[^0x1F0..], 0x42454546);
        for (int i = 1; i < 3; i++)
        {
            var member = fixture.GetPartySlotAtIndex(i);
            member.IsEgg = true;
            fixture.SetPartySlotAtIndex(member, i, EntityImportSettings.FromFlags(EntityImportFlags.Checksum));
        }
        // Unused party slots can contain leftover data; they must not count as active non-egg members.
        var leftover = fixture.GetPartySlotAtIndex(0);
        byte[] leftoverBytes = new byte[fixture.SIZE_PARTYSLOT];
        leftover.WriteEncryptedDataParty(leftoverBytes);
        fixture.SetPartySlotRaw(leftoverBytes, 3, updatePartyCount: false);
        string input = Path.Combine(directory, "egg-party.sav");
        File.WriteAllBytes(input, fixture.Write().ToArray());
        var egg = EntityFormat.GetFromBytes(entityBytes.ToArray(), EntityContext.Gen6)!;
        egg.IsEgg = true;
        byte[] eggBytes = new byte[egg.SIZE_STORED];
        egg.WriteDecryptedDataStored(eggBytes);
        string eggPath = Path.Combine(directory, "egg.pk6");
        File.WriteAllBytes(eggPath, eggBytes);
        var session = new SaveSession();
        session.Open(input);
        Reject(() => ImportEntity(session, eggPath, slot: 0, replace: true, box: -1));
        Check(!session.History.HasChanges && !session.Detail(-1, 0).Pokemon.IsEgg, "Reject replacing the last non-egg party member");
    }

    private static void TestLockedImport(string directory)
    {
        var fixture = new SAV8BS { Version = GameVersion.BD, OT = "Preview", Language = 2 };
        var pk = new PB8 { Species = 25, Nickname = "Pikachu", Language = 2, Version = GameVersion.BD, Move1 = 85 };
        fixture.SetBoxSlotAtIndex(pk, 0, 0, EntityImportSettings.FromFlags(EntityImportFlags.Checksum));
        fixture.BoxLayout.ClearBattleTeams();
        fixture.BoxLayout.TeamSlots[0] = 0;
        fixture.BoxLayout.LockedTeam = 1;
        fixture.BoxLayout.SaveBattleTeams();
        string input = Path.Combine(directory, "locked.sav");
        File.WriteAllBytes(input, fixture.Write().ToArray());
        var session = new SaveSession();
        session.Open(input);
        Check(session.Detail(0, 0).Pokemon.ImportProtected, "Protected slot exposed to native client");
        string entity = Path.Combine(directory, "locked.pb8");
        ExportEntity(session, entity);
        Reject(() => ImportEntity(session, entity, slot: 0, replace: true));
        Check(!session.History.HasChanges, "Protected imports do not mutate history");
        using var swap = JsonDocument.Parse("{\"command\":\"swapBoxSlots\",\"box\":0,\"slot\":0,\"targetBox\":0,\"targetSlot\":29}");
        Reject(() => session.Handle(swap.RootElement));
        Check(!session.History.HasChanges, "Locked swap leaves history unchanged");
    }

    private static void TestPartyTransfer(string input)
    {
        var session = new SaveSession(); session.Open(input);
        HistoryResult Transfer(int box, int slot, int targetBox, int targetSlot, bool confirm = false)
        {
            using var json = JsonDocument.Parse(JsonSerializer.Serialize(new { command = "swapBoxSlots", box, slot, targetBox, targetSlot, confirmSwap = confirm }));
            return (HistoryResult)session.Handle(json.RootElement);
        }
        Check(Transfer(0, 1, -1, 3).PartyCount == 4, "Box to party append");
        Check(session.Box(0).Slots[1].Species == 0, "Append clears source box");
        Check(ChangeHistory(session, true).PartyCount == 3, "Undo restores party count");
        Check(Transfer(-1, 0, 0, 29).PartyCount == 2, "Party to empty box shifts remaining members");
        Check(session.Detail(0, 29).Pokemon.Species == 25, "Party entity moved into box");
        ChangeHistoryAt(session, true, 29);
        Reject(() => Transfer(0, 1, -1, 0));
        Check(Transfer(0, 1, -1, 0, true).Detail!.Pokemon.Species == 1, "Confirmed party swap");
        Check(session.Detail(0, 1).Pokemon.Species == 25, "Swapped party member remains in box");
        Reject(() => Transfer(0, 0, -1, 6));
        var fixture = SaveSession.CreateDemo();
        System.Buffers.Binary.BinaryPrimitives.WriteUInt32LittleEndian(fixture.Data[^0x1F0..], 0x42454546);
        fixture.SetPartyData([fixture.GetPartySlotAtIndex(0)], EntityImportSettings.FromFlags(EntityImportFlags.Checksum));
        string single = Path.Combine(Path.GetDirectoryName(input)!, "single-party.sav");
        File.WriteAllBytes(single, fixture.Write().ToArray()); session.Open(single);
        Reject(() => Transfer(-1, 0, 0, 29));
        Check(!session.History.HasChanges && session.Box(-1).Slots.Length == 1, "Last non-egg party member cannot be deposited");
    }

    private static void TestDex(string input)
    {
        var session = new SaveSession(); session.Open(input);
        Check(session.Dex().CanEdit && session.Dex().Entries.Any(x => x.Id == 25), "Dex catalog available");
        DexResult Update(bool seen, bool caught)
        {
            using var json = JsonDocument.Parse(JsonSerializer.Serialize(new { box = 0, slot = 0, speciesId = 25, seen, caught }));
            return session.UpdateDex(json.RootElement);
        }
        Reject(() => Update(false, true));
        Check(Update(true, true).Dex.Entries.First(x => x.Id == 25).Caught, "Dex flags updated");
        ChangeHistory(session, true); Check(!session.History.HasChanges, "Dex undo"); ChangeHistory(session, false);
        string output = Path.Combine(Path.GetDirectoryName(input)!, "dex.sav"); session.Export(output);
        var sav = SaveUtil.GetSaveFile(output)!; Check(sav.GetCaught(25) && sav.GetSeen(25) && sav.ChecksumsValid, "Dex flags persist");
    }

    private static void TestInventory(string input, byte[] original)
    {
        var session = new SaveSession(); session.Open(input);
        var pouch = session.Inventory().Pouches.First(p => p.CanEdit && p.Options.Any(x => x.MaxCount > 1));
        var item = pouch.Options.First(x => x.MaxCount > 1);
        InventoryResult Update(int row, int id, int count, bool confirmed = false)
        {
            using var json = JsonDocument.Parse(JsonSerializer.Serialize(new { box = 0, slot = 0, pouchId = pouch.Id, inventorySlot = row, itemId = id, count, confirmed }));
            return session.UpdateInventory(json.RootElement);
        }
        Reject(() => Update(0, item.Id, item.MaxCount + 1));
        var result = Update(0, item.Id, 5);
        Check(result.Inventory.Pouches.First(p => p.Id == pouch.Id).Rows[0].Count == 5, "Inventory updates item quantity");
        Reject(() => Update(1, item.Id, 1));
        Reject(() => Update(0, 0, 0));
        ChangeHistory(session, true); Check(!session.History.HasChanges, "Inventory undo restores original");
        ChangeHistory(session, false);
        string output = Path.Combine(Path.GetDirectoryName(input)!, "inventory.sav"); session.Export(output);
        var sav = SaveUtil.GetSaveFile(output)!;
        Check(sav.Inventory.GetPouch((InventoryType)pouch.Id).Items[0].Count == 5 && sav.ChecksumsValid, "Inventory round trip");
        Check(File.ReadAllBytes(input).SequenceEqual(original), "Inventory preserves original file");
        Check(Update(0, 0, 0, true).Inventory.Pouches.First(p => p.Id == pouch.Id).Rows[0].ItemId == 0, "Confirmed inventory removal");
    }

    private static HistoryResult Trainer(SaveSession session, string name, long money, bool confirmName = false)
    {
        using var json = JsonDocument.Parse(JsonSerializer.Serialize(new { command = "updateTrainer", box = 0, slot = 0, name, money, confirmTrainerName = confirmName }));
        return (HistoryResult)session.Handle(json.RootElement);
    }

    private static void TestTrainer(string input, byte[] original)
    {
        var session = new SaveSession();
        var overview = session.Open(input);
        var before = overview.Profile;
        Reject(() => Trainer(session, "", 0, true));
        Reject(() => Trainer(session, new string('x', before.MaxNameLength + 1), 0, true));
        Reject(() => Trainer(session, before.Name, -1));
        Reject(() => Trainer(session, before.Name, (long)before.MaxMoney + 1));
        Reject(() => Trainer(session, "MacTrainer", 1000));
        Check(!session.History.HasChanges, "Rejected trainer edits are atomic");
        Check(!Trainer(session, before.Name, before.Money).History.HasChanges, "No-op trainer edit");
        var updated = Trainer(session, "MacTrainer", 123456, true);
        Check(updated.Profile.Name == "MacTrainer" && updated.Profile.Money == 123456 && updated.Profile.TrainerId == before.TrainerId, "Trainer profile updated without ID changes");
        Check(updated.Detail!.Trainer == "Preview", "Pokemon original trainer not rewritten");
        var undone = ChangeHistory(session, true);
        Check(undone.Profile.Name == before.Name && undone.Profile.Money == before.Money && !undone.History.HasChanges, "Undo trainer edit updates profile");
        ChangeHistory(session, false);
        string output = Path.Combine(Path.GetDirectoryName(input)!, "trainer.sav");
        session.Export(output);
        var actual = SaveUtil.GetSaveFile(output)!;
        var expected = SaveUtil.GetSaveFile(input)!;
        Check(actual.OT == "MacTrainer" && actual.Money == 123456 && actual.ChecksumsValid, "Trainer values persist with valid checksums");
        Check(actual.GetBoxSlotAtIndex(0, 0).Data.SequenceEqual(expected.GetBoxSlotAtIndex(0, 0).Data), "Trainer edits preserve Pokemon bytes");
        Check(File.ReadAllBytes(input).SequenceEqual(original), "Trainer edits preserve source file");
    }

    private static BatchResult Batch(SaveSession session, int[] slots, int? level = null, int[]? evs = null, bool confirmed = true)
    {
        var request = new Dictionary<string, object> { ["command"] = "batchUpdate", ["box"] = 0, ["slot"] = 0, ["slots"] = slots, ["confirmed"] = confirmed };
        if (level.HasValue) request["level"] = level.Value;
        if (evs != null) request["evs"] = evs;
        using var json = JsonDocument.Parse(JsonSerializer.Serialize(request));
        return (BatchResult)session.Handle(json.RootElement);
    }

    private static void TestBatch(string input, byte[] original)
    {
        var session = new SaveSession();
        session.Open(input);
        int firstLevel = session.Detail(0, 0).Pokemon.Level;
        int secondLevel = session.Detail(0, 1).Pokemon.Level;
        Reject(() => Batch(session, [0, 1], level: 50, confirmed: false));
        Reject(() => Batch(session, [0, 0], level: 50));
        Reject(() => Batch(session, [0, 29], level: 50));
        Reject(() => Batch(session, [0, 1], level: 101));
        Reject(() => Batch(session, [0, 1], evs: [252, 252, 252, 0, 0, 0]));
        Reject(() => Batch(session, [0]));
        Check(!session.History.HasChanges && session.Detail(0, 0).Pokemon.Level == firstLevel, "Failed batches are atomic");
        var noOp = Batch(session, [0], level: firstLevel);
        Check(noOp.Changed == 0 && !session.History.HasChanges, "No-op batch does not dirty save");
        var result = Batch(session, [0, 1], level: 50);
        Check(result.Changed == 2 && result.Issues <= 2 && session.Detail(0, 1).Pokemon.Level == 50, "Batch applies every selected entity");
        var undo = ChangeHistory(session, true);
        Check(!undo.History.CanUndo && !undo.History.HasChanges && session.Detail(0, 1).Pokemon.Level == secondLevel, "Whole batch is one undo step");
        ChangeHistory(session, false);
        string output = Path.Combine(Path.GetDirectoryName(input)!, "batch.sav");
        session.Export(output);
        var actual = SaveUtil.GetSaveFile(output)!;
        var expected = SaveUtil.GetSaveFile(input)!;
        Check(actual.GetBoxSlotAtIndex(0, 2).Data.SequenceEqual(expected.GetBoxSlotAtIndex(0, 2).Data), "Unselected entity untouched");
        Check(actual.GetBoxSlotAtIndex(0, 0).Move1_PP == expected.GetBoxSlotAtIndex(0, 0).Move1_PP, "Unselected fields preserved");
        Check(actual.ChecksumsValid && File.ReadAllBytes(input).SequenceEqual(original), "Batch export preserves source and checksums");
    }

    private static void TestSafety(string directory, string input, byte[] original)
    {
        string root = Path.Combine(directory, "safety");
        string id = Guid.NewGuid().ToString("N");
        var store = new SafetyStore(root, id);
        var session = new SaveSession(store);
        session.Open(input);
        string backup = Directory.GetFiles(Path.Combine(root, "Backups")).Single();
        Check(File.ReadAllBytes(backup).SequenceEqual(original), "Automatic backup is byte-exact");
        session.Open(input);
        Check(Directory.GetFiles(Path.Combine(root, "Backups")).Length == 1, "Backups deduplicated by content");
        Edit(session, session.Detail(0, 0), nickname: "Recovery");
        string recordPath = Path.Combine(root, "Recovery", id + ".json");
        Check(File.Exists(recordPath) && store.List().Length == 0, "Applied edits checkpointed; live sessions excluded");
        Check(File.GetUnixFileMode(recordPath) == (UnixFileMode.UserRead | UnixFileMode.UserWrite), "Recovery files private");
        byte[] before = File.ReadAllBytes(recordPath);
        Reject(() => Edit(session, session.Detail(0, 0), level: 101));
        Check(File.ReadAllBytes(recordPath).SequenceEqual(before), "Rejected edits preserve checkpoint");
        string output = Path.Combine(directory, "safety-export.sav");
        session.Export(output);
        Check(!File.Exists(recordPath), "Save export clears own checkpoint");
        ChangeHistory(session, true);
        Check(File.Exists(recordPath), "Undo after save creates checkpoint");
        ChangeHistory(session, false);
        Check(!File.Exists(recordPath), "Redo to saved revision clears checkpoint");
        Edit(session, session.Detail(0, 0), nickname: "RecoverMe");
        var record = JsonSerializer.Deserialize<RecoveryRecord>(File.ReadAllBytes(recordPath), Program.Json)!;
        File.WriteAllBytes(recordPath, JsonSerializer.SerializeToUtf8Bytes(record with { ProcessId = int.MaxValue }, Program.Json));
        var secondStore = new SafetyStore(root, Guid.NewGuid().ToString("N"));
        Check(secondStore.List().Length == 1, "Inactive recovery offered");
        var restored = new SaveSession(secondStore);
        var overview = restored.RestoreRecovery(id);
        Check(overview.History.HasChanges && !overview.History.CanUndo && restored.Detail(0, 0).Pokemon.Nickname == "RecoverMe", "Recovery restores data but not old undo history");
        restored.Export(Path.Combine(directory, "recovered.sav"));
        Check(File.ReadAllBytes(input).SequenceEqual(original), "Recovery never overwrites source");
        secondStore.Delete(id);
        Check(secondStore.List().Length == 0, "Explicit recovery deletion");
        Reject(() => restored.RestoreRecovery("../escape"));
        record = record with { ProcessId = int.MaxValue, DataHash = "BAD" };
        File.WriteAllBytes(recordPath, JsonSerializer.SerializeToUtf8Bytes(record, Program.Json));
        Reject(() => restored.RestoreRecovery(id));
        Check(File.Exists(recordPath) && !restored.History.HasChanges, "Damaged recovery preserved without replacing session");
        string blocked = Path.Combine(directory, "blocked-safety");
        File.WriteAllText(blocked, "not a directory");
        var failing = new SaveSession(new SafetyStore(blocked, Guid.NewGuid().ToString("N")));
        failing.Demo();
        Reject(() => failing.Open(input));
        Check(failing.Detail(0, 0).Pokemon.Species == 25 && !failing.History.HasChanges, "Backup failure preserves old session");
        string failedRoot = Path.Combine(directory, "failed-checkpoint");
        var failingEdit = new SaveSession(new SafetyStore(failedRoot, Guid.NewGuid().ToString("N")));
        failingEdit.Open(input);
        Directory.Delete(Path.Combine(failedRoot, "Recovery"));
        File.WriteAllText(Path.Combine(failedRoot, "Recovery"), "blocked");
        Reject(() => Edit(failingEdit, failingEdit.Detail(0, 0), nickname: "NotApplied"));
        Check(!failingEdit.History.HasChanges && failingEdit.Detail(0, 0).Pokemon.Nickname != "NotApplied", "Checkpoint failure aborts edit atomically");
        Reject(() => Batch(failingEdit, [0, 1], level: 50));
        Check(!failingEdit.History.HasChanges && failingEdit.Detail(0, 1).Pokemon.Level != 50, "Checkpoint failure aborts whole batch");
        Reject(() => Trainer(failingEdit, "MacTrainer", 123, true));
        Check(!failingEdit.History.HasChanges, "Checkpoint failure aborts trainer edit");
    }

    private static void TestAppearance(string directory, string input)
    {
        var session = new SaveSession();
        session.Open(input);
        var original = session.Detail(0, 0);
        Reject(() => Edit(session, original, form: 255));
        Reject(() => Edit(session, original, ability: 99));
        Reject(() => Edit(session, original, ball: 255));
        Check(!session.History.HasChanges, "Invalid appearance edits are atomic");
        var updated = Edit(session, original, ability: 2, ball: 3);
        Check(updated.AbilitySlot == 2 && updated.BallId == 3, "Ability slot and ball editing");
        string output = Path.Combine(directory, "appearance.sav");
        session.Export(output);
        var pk = SaveUtil.GetSaveFile(output)!.GetBoxSlotAtIndex(0, 0);
        var before = SaveUtil.GetSaveFile(input)!.GetBoxSlotAtIndex(0, 0);
        Check(pk.AbilityNumber == 4 && pk.Ability == pk.PersonalInfo.GetAbilityAtIndex(2) && pk.PID == before.PID, "Ability flags consistent, PID unchanged");
        var fixture = SaveSession.CreateDemo();
        System.Buffers.Binary.BinaryPrimitives.WriteUInt32LittleEndian(fixture.Data[^0x1F0..], 0x42454546);
        var deoxys = new PK6 { Species = 386, Gender = 2, Version = GameVersion.X, Language = 2, Nickname = "Deoxys", Ball = 4 };
        deoxys.CurrentLevel = 20;
        deoxys.RefreshAbility(0);
        fixture.SetBoxSlotAtIndex(deoxys, 0, 0, EntityImportSettings.FromFlags(EntityImportFlags.Checksum));
        string formInput = Path.Combine(directory, "forms.sav");
        File.WriteAllBytes(formInput, fixture.Write().ToArray());
        session.Open(formInput);
        var detail = session.Detail(0, 0);
        Check(detail.Forms.Any(x => x.Id == 1), "Game-sensitive form catalog");
        Check(Edit(session, detail, form: 1).Pokemon.Form == 1, "Form editing");
        Check(ChangeHistory(session, true).Detail!.Pokemon.Form == 0, "Undo form edit");
    }

    private static void TestRearrange(string input, byte[] original)
    {
        var session = new SaveSession();
        session.Open(input);
        HistoryResult Swap(int box, int slot, int targetBox, int targetSlot, bool confirm = false)
        {
            using var json = JsonDocument.Parse(JsonSerializer.Serialize(new { command = "swapBoxSlots", box, slot, targetBox, targetSlot, confirmSwap = confirm }));
            return (HistoryResult)session.Handle(json.RootElement);
        }
        Check(!Swap(0, 0, 0, 0).History.HasChanges, "Same-slot swap is a no-op");
        Reject(() => Swap(0, 0, 0, 1));
        Reject(() => Swap(-2, 0, 0, 29));
        Reject(() => Swap(0, 0, 0, 30));
        Reject(() => Swap(0, 29, 0, 0));
        var moved = Swap(0, 0, 1, 29);
        Check(moved.Detail!.Pokemon.Species == 25 && moved.Boxes[0].Count == 11 && moved.Boxes[1].Count == 1, "Cross-box move updates counts");
        Check(session.Box(0).Slots[0].Species == 0, "Move clears source");
        ChangeHistoryAt(session, true, 0);
        Check(session.Detail(0, 0).Pokemon.Species == 25 && !session.History.HasChanges, "Undo cross-box move");
        var swapped = Swap(0, 0, 0, 1, true);
        Check(swapped.Detail!.Pokemon.Species == 25 && session.Detail(0, 0).Pokemon.Species == 1, "Confirmed swap keeps both entities");
        var expected = (SAV6XY)SaveUtil.GetSaveFile(input)!;
        string output = Path.Combine(Path.GetDirectoryName(input)!, "swapped.sav");
        session.Export(output);
        var actual = SaveUtil.GetSaveFile(output)!;
        Check(actual.GetBoxSlotAtIndex(0, 1).Data.SequenceEqual(expected.GetBoxSlotAtIndex(0, 0).Data), "Swap preserves exact entity data and PP");
        Check(File.ReadAllBytes(input).SequenceEqual(original), "Rearrange never changes source file");
    }

    private static HistoryResult ImportEntity(SaveSession session, string path, int slot = 28, bool replace = false, int box = 0)
    {
        using var json = JsonDocument.Parse(JsonSerializer.Serialize(new { command = "importEntity", path, box, slot, replace }));
        return (HistoryResult)session.Handle(json.RootElement);
    }

    private static ExportResult ExportEntity(SaveSession session, string path, int slot = 0)
    {
        using var json = JsonDocument.Parse(JsonSerializer.Serialize(new { command = "exportEntity", path, box = 0, slot }));
        return (ExportResult)session.Handle(json.RootElement);
    }

    private static HistoryResult Rename(SaveSession session, string name, int box = 0)
    {
        using var json = JsonDocument.Parse(JsonSerializer.Serialize(new { command = "renameBox", name, box, slot = 0 }));
        return (HistoryResult)session.Handle(json.RootElement);
    }

    private static HistoryResult ChangeHistoryAt(SaveSession session, bool backwards, int slot)
    {
        using var json = JsonDocument.Parse(JsonSerializer.Serialize(new { box = 0, slot }));
        return session.ChangeHistory(backwards, json.RootElement);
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
