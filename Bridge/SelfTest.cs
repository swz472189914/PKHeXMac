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
            fixture.SetBoxSlotAtIndex(pk, 0, 0, EntityImportSettings.FromFlags(EntityImportFlags.Checksum));
            File.WriteAllBytes(input, fixture.Write().ToArray());
            byte[] original = File.ReadAllBytes(input);
            overview = session.Open(input);
            Check(!overview.IsDemo && overview.ChecksumsValid, "Real file detection and checksums");
            var before = session.Detail(0, 0);

            Reject(() => Edit(session, before, level: 101));
            Reject(() => Edit(session, before, nickname: ""));
            Reject(() => Edit(session, before, ivs: new[] { 32, 1, 1, 1, 1, 1 }));
            Check(session.Detail(0, 0).Pokemon.Nickname == before.Pokemon.Nickname, "Failed edits are atomic");
            Reject(() => session.Open(Path.Combine(directory, "missing.sav")));
            string invalid = Path.Combine(directory, "invalid.sav");
            File.WriteAllText(invalid, "not a save");
            Reject(() => session.Open(invalid));
            Check(session.Detail(0, 0).Pokemon.Species == 25, "Failed open preserves session");

            var edited = Edit(session, before, nickname: "MacPreview");
            Check(edited.Pokemon.Nickname == "MacPreview", "Nickname editing");
            string output = Path.Combine(directory, "edited.sav");
            Reject(() => session.Export(input));
            session.Export(output);
            Check(File.ReadAllBytes(input).SequenceEqual(original), "Source unchanged");
            var exported = SaveUtil.GetSaveFile(output)!;
            Check(exported.ChecksumsValid, "Export checksums");
            Check(exported.GetBoxSlotAtIndex(0, 0).EXP == pk.EXP, "Nickname edits preserve precise EXP");
            Check(exported.GetBoxSlotAtIndex(0, 1).Data.SequenceEqual(fixture.GetBoxSlotAtIndex(0, 1).Data), "Unrelated slot unchanged");
            byte[] firstExport = File.ReadAllBytes(output);
            Reject(() => session.Export(output));
            Check(File.ReadAllBytes(output).SequenceEqual(firstExport), "Existing output never overwritten");
            Reject(() => session.Export(Path.Combine(directory, "missing-dir", "save.sav")));
            Check(Directory.GetFiles(directory, ".pkhex-*.tmp").Length == 0, "Temporary files cleaned");

            var party = session.Detail(-1, 0);
            Edit(session, party, level: 50, ivs: new[] { 31, 30, 29, 28, 27, 26 });
            string partyOutput = Path.Combine(directory, "party.sav");
            session.Export(partyOutput);
            var partySave = SaveUtil.GetSaveFile(partyOutput)!;
            var partyPK = partySave.GetPartySlotAtIndex(0);
            Check(partyPK.CurrentLevel == 50 && partyPK.Stat_Level == 50 && partyPK.IV_SPE == 26, "Party editing and stats");
            Check(partySave.PartyCount == 3 && partySave.ChecksumsValid, "Party count and checksums preserved");
            Console.WriteLine("PASS: bridge parsing, demo, browsing, validation, atomic edits, export, checksums, source protection, EXP preservation, party stats.");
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

    private static PokemonDetail Edit(SaveSession session, PokemonDetail detail, string? nickname = null, int? level = null, int[]? ivs = null)
    {
        using var json = JsonDocument.Parse(JsonSerializer.Serialize(new
        {
            command = "update", box = detail.Box, slot = detail.Pokemon.Slot,
            nickname = nickname ?? detail.Pokemon.Nickname, level = level ?? detail.Pokemon.Level,
            friendship = detail.Friendship, ivs = ivs ?? detail.Ivs,
        }));
        return session.Update(json.RootElement);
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
