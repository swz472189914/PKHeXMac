using System.Text.Json;
using PKHeX.Core;

namespace PKHeXMac.Bridge;

internal static class Program
{
    internal static readonly JsonSerializerOptions Json = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase };

    public static int Main(string[] args)
    {
        if (args.Contains("--self-test"))
            return SelfTest.Run();

        var session = new SaveSession();
        string? line;
        while ((line = Console.ReadLine()) != null)
        {
            try
            {
                if (line.Length > 64 * 1024)
                    throw new InvalidOperationException("请求过大。");
                using var document = JsonDocument.Parse(line);
                var result = session.Handle(document.RootElement);
                Console.WriteLine(JsonSerializer.Serialize(new { ok = true, data = result }, Json));
            }
            catch (Exception ex)
            {
                Console.WriteLine(JsonSerializer.Serialize(new { ok = false, error = ex.Message }, Json));
            }
        }
        return 0;
    }
}

internal sealed class SaveSession
{
    private SaveFile? save;
    private string? source;
    private bool demo;
    private readonly GameStrings strings = GameInfo.GetStrings("zh-Hans");

    internal object Handle(JsonElement request)
    {
        return request.GetProperty("command").GetString() switch
        {
            "open" => Open(request.GetProperty("path").GetString() ?? ""),
            "demo" => Demo(),
            "box" => Box(request.GetProperty("box").GetInt32()),
            "detail" => Detail(request.GetProperty("box").GetInt32(), request.GetProperty("slot").GetInt32()),
            "update" => Update(request),
            "export" => Export(request.GetProperty("path").GetString() ?? ""),
            _ => throw new InvalidOperationException("未知命令。"),
        };
    }

    internal SaveOverview Open(string path)
    {
        var fullPath = Path.GetFullPath(path);
        var info = new FileInfo(fullPath);
        if (!info.Exists || info.Length == 0 || info.Length > 32 * 1024 * 1024)
            throw new InvalidOperationException("请选择有效的存档文件（最大 32 MB）。");
        var candidate = SaveUtil.GetSaveFile(fullPath)
            ?? throw new InvalidOperationException("无法识别存档。请使用从主机导出的、已解密的游戏存档，而不是 ROM 或压缩包。");
        if (candidate.HasParty && candidate.PartyCount is < 0 or > 6)
            throw new InvalidOperationException("存档中的队伍数量异常，请检查文件是否损坏。");
        // Commit only after parsing succeeds, so a failed open keeps the previous session.
        var overview = Overview(candidate, Path.GetFileName(fullPath), false);
        save = candidate;
        source = fullPath;
        demo = false;
        return overview;
    }

    internal SaveOverview Demo()
    {
        var candidate = CreateDemo();
        var overview = Overview(candidate, "演示存档 · 不可导出", true);
        save = candidate;
        source = null;
        demo = true;
        return overview;
    }

    private SaveOverview Overview(SaveFile sav, string fileName, bool isDemo)
    {
        var boxes = Enumerable.Range(0, sav.HasBox ? sav.BoxCount : 0).Select(i =>
        {
            var name = sav is IBoxDetailName names ? names.GetBoxName(i) : "";
            var count = Enumerable.Range(0, sav.BoxSlotCount).Count(s => sav.GetBoxSlotAtIndex(i, s).Species != 0);
            return new BoxSummary(i, string.IsNullOrWhiteSpace(name) ? $"盒子 {i + 1:00}" : name, count);
        }).ToArray();
        return new SaveOverview(fileName, sav.Version.ToString(), sav.Generation, sav.OT, sav.DisplayTID,
            sav.PlayTimeString, sav.ChecksumsValid, isDemo, boxes, sav.HasParty ? sav.PartyCount : 0,
            sav.BoxSlotCount, Math.Clamp(sav.CurrentBox, 0, Math.Max(0, boxes.Length - 1)));
    }

    internal BoxContents Box(int box)
    {
        var sav = RequireSave();
        ValidateBox(sav, box);
        int count = box == -1 ? sav.PartyCount : sav.BoxSlotCount;
        return new BoxContents(box, Enumerable.Range(0, count).Select(slot =>
            Summary(sav, GetEntity(sav, box, slot), box, slot)).ToArray());
    }

    internal PokemonDetail Detail(int box, int slot)
    {
        var sav = RequireSave();
        ValidateSlot(sav, box, slot);
        return Describe(sav, GetEntity(sav, box, slot), box, slot);
    }

    private PokemonSummary Summary(SaveFile sav, PKM pk, int box, int slot)
    {
        bool occupied = pk.Species != 0;
        var pi = occupied ? sav.Personal.GetFormEntry(pk.Species, pk.Form) : null;
        return new PokemonSummary(slot, pk.Species, pk.Form, occupied ? Name(strings.specieslist, pk.Species) : "空位",
            occupied ? pk.Nickname : "", occupied ? pk.CurrentLevel : 0, pk.IsShiny, pk.IsEgg,
            occupied && pk.Valid, box >= 0 && sav.IsBoxSlotLocked(box, slot),
            pi?.Type1 ?? 0, pi?.Type2 ?? 0);
    }

    private PokemonDetail Describe(SaveFile sav, PKM pk, int box, int slot)
    {
        var summary = Summary(sav, pk, box, slot);
        var analysis = pk.Species == 0 ? null : new LegalityAnalysis(pk, sav.Personal,
            box == -1 ? StorageSlotType.Party : StorageSlotType.Box);
        return new PokemonDetail(box, summary, pk.OriginalTrainerName, pk.DisplayTID, pk.CurrentFriendship,
            Name(strings.natures, (int)pk.Nature), Name(strings.abilitylist, pk.Ability),
            Name(strings.itemlist, pk.HeldItem),
            new[] { pk.IV_HP, pk.IV_ATK, pk.IV_DEF, pk.IV_SPA, pk.IV_SPD, pk.IV_SPE },
            new[] { pk.EV_HP, pk.EV_ATK, pk.EV_DEF, pk.EV_SPA, pk.EV_SPD, pk.EV_SPE },
            new[] { pk.Move1, pk.Move2, pk.Move3, pk.Move4 }.Select(m => Name(strings.movelist, m)).ToArray(),
            sav.MaxIV, sav.MaxStringLengthNickname, sav.Generation >= 3,
            analysis?.Valid ?? false, analysis?.Parsed ?? false,
            analysis?.Report("zh-Hans", true) ?? "空位无需检查。");
    }

    internal PokemonDetail Update(JsonElement request)
    {
        var sav = RequireSave();
        int box = request.GetProperty("box").GetInt32();
        int slot = request.GetProperty("slot").GetInt32();
        ValidateSlot(sav, box, slot);
        var pk = GetEntity(sav, box, slot);
        if (pk.Species == 0 || !pk.Valid)
            throw new InvalidOperationException("第一版不支持创建宝可梦或编辑校验失败的数据。");
        if (box >= 0 && sav.IsBoxSlotLocked(box, slot))
            throw new InvalidOperationException("该位置已被游戏锁定，不能编辑。");

        string nickname = request.GetProperty("nickname").GetString() ?? "";
        int level = request.GetProperty("level").GetInt32();
        int friendship = request.GetProperty("friendship").GetInt32();
        int[] ivs = request.GetProperty("ivs").EnumerateArray().Select(x => x.GetInt32()).ToArray();
        if (string.IsNullOrWhiteSpace(nickname) || nickname.Length > sav.MaxStringLengthNickname || nickname.Any(char.IsControl))
            throw new InvalidOperationException($"昵称不能为空，最多 {sav.MaxStringLengthNickname} 个 UTF-16 字符，且不能包含控制字符。");
        if (level is < 1 or > 100 || friendship is < 0 or > 255)
            throw new InvalidOperationException("等级应为 1–100，亲密度应为 0–255。");
        if (ivs.Length != 6 || ivs.Any(x => x < 0 || x > sav.MaxIV))
            throw new InvalidOperationException($"需要 6 项个体值，每项为 0–{sav.MaxIV}。");
        int[] originalIVs = { pk.IV_HP, pk.IV_ATK, pk.IV_DEF, pk.IV_SPA, pk.IV_SPD, pk.IV_SPE };
        if (sav.Generation < 3 && !ivs.SequenceEqual(originalIVs))
            throw new InvalidOperationException("第一、二世代的个体值暂不支持编辑。");

        bool statsChanged = level != pk.CurrentLevel || !ivs.SequenceEqual(originalIVs);
        if (nickname != pk.Nickname)
        {
            pk.Nickname = nickname;
            if (pk.Nickname != nickname)
                throw new InvalidOperationException("该游戏无法完整保存这个昵称，请换用支持的字符。");
            pk.IsNicknamed = true;
        }
        // Keep exact EXP for nickname-only edits instead of rounding it down to the level threshold.
        if (level != pk.CurrentLevel)
            pk.CurrentLevel = (byte)level;
        if (friendship != pk.CurrentFriendship)
            pk.CurrentFriendship = (byte)friendship;
        if (sav.Generation >= 3)
        {
            pk.IV_HP = ivs[0]; pk.IV_ATK = ivs[1]; pk.IV_DEF = ivs[2];
            pk.IV_SPA = ivs[3]; pk.IV_SPD = ivs[4]; pk.IV_SPE = ivs[5];
        }
        if (statsChanged && (box == -1 || pk.PartyStatsPresent))
        {
            int hp = pk.Stat_HPCurrent;
            Span<ushort> stats = stackalloc ushort[6];
            pk.LoadStats(pk.PersonalInfo, stats);
            pk.SetStats(stats);
            pk.Stat_HPCurrent = Math.Min(hp, pk.Stat_HPMax);
            pk.Stat_Level = pk.CurrentLevel;
        }
        // Stage on a clone: a failed write/report must not leave a half-applied edit.
        var staged = sav.Clone();
        var settings = EntityImportSettings.FromFlags(EntityImportFlags.Checksum);
        if (box == -1) staged.SetPartySlotAtIndex(pk, slot, settings);
        else staged.SetBoxSlotAtIndex(pk, box, slot, settings);
        var result = Describe(staged, GetEntity(staged, box, slot), box, slot);
        save = staged;
        return result;
    }

    internal object Export(string path)
    {
        var sav = RequireSave();
        if (demo)
            throw new InvalidOperationException("演示数据不是可游玩的存档，不能导出。请先打开自己的存档。");
        string output = Path.GetFullPath(path);
        if (output == source || File.Exists(output) || Directory.Exists(output))
            throw new InvalidOperationException("为保护存档，请选择一个尚不存在的新文件名；不能覆盖原文件或其他文件。");
        byte[] bytes = sav.Clone().Write().ToArray();
        string temp = Path.Combine(Path.GetDirectoryName(output)!, $".pkhex-{Guid.NewGuid():N}.tmp");
        try
        {
            using (var stream = new FileStream(temp, FileMode.CreateNew, FileAccess.Write))
            {
                stream.Write(bytes);
                stream.Flush(true);
            }
            File.Move(temp, output, false);
        }
        finally
        {
            if (File.Exists(temp)) File.Delete(temp);
        }
        return new { path = output, bytes = bytes.Length };
    }

    private SaveFile RequireSave() => save ?? throw new InvalidOperationException("请先打开存档。");
    private static string Name(string[] list, int id) => id >= 0 && id < list.Length ? list[id] : $"#{id}";
    private static PKM GetEntity(SaveFile sav, int box, int slot) =>
        box == -1 ? sav.GetPartySlotAtIndex(slot) : sav.GetBoxSlotAtIndex(box, slot);

    private static void ValidateBox(SaveFile sav, int box)
    {
        if (box == -1 && sav.HasParty) return;
        if (box < 0 || !sav.HasBox || box >= sav.BoxCount)
            throw new InvalidOperationException("盒子编号无效。");
    }

    private static void ValidateSlot(SaveFile sav, int box, int slot)
    {
        ValidateBox(sav, box);
        if (slot < 0 || slot >= (box == -1 ? sav.PartyCount : sav.BoxSlotCount))
            throw new InvalidOperationException("位置编号无效。");
    }

    internal static SAV6XY CreateDemo()
    {
        var sav = new SAV6XY { Version = GameVersion.X, OT = "Preview", Language = 2, TID16 = 12345,
            PlayedHours = 42, PlayedMinutes = 18 };
        ushort[] species = { 25, 1, 4, 7, 133, 149, 143, 39, 94, 131, 37, 54 };
        var english = GameInfo.GetStrings("en");
        for (int i = 0; i < species.Length; i++)
        {
            var pk = new PK6 { Species = species[i], Language = 2, Version = GameVersion.X,
                OriginalTrainerName = "Preview", TID16 = 12345, PID = (uint)(0x12340000 + i),
                EncryptionConstant = (uint)(0xABC00000 + i), Nature = Nature.Hardy,
                Nickname = english.specieslist[species[i]], CurrentFriendship = 120,
                Ball = 4, MetLevel = 5, MetLocation = 6, MetDate = new DateOnly(2026, 12, 1),
                IV_HP = 20, IV_ATK = 24, IV_DEF = 18, IV_SPA = 25, IV_SPD = 21, IV_SPE = 28,
                Move1 = 33, Move1_PP = 35 };
            pk.CurrentLevel = (byte)(15 + i * 3);
            pk.RefreshAbility(0);
            pk.ResetPartyStats();
            sav.SetBoxSlotAtIndex(pk, 0, i, EntityImportSettings.FromFlags(EntityImportFlags.Checksum));
            if (i < 3) sav.SetPartySlotAtIndex(pk, i, EntityImportSettings.FromFlags(EntityImportFlags.Checksum));
        }
        sav.SetBoxName(0, "初次见面");
        sav.Write();
        return sav;
    }
}

internal record BoxSummary(int Id, string Name, int Count);
internal record SaveOverview(string FileName, string Game, int Generation, string Trainer, uint TrainerId,
    string PlayTime, bool ChecksumsValid, bool IsDemo, BoxSummary[] Boxes, int PartyCount, int BoxSlotCount, int CurrentBox);
internal record BoxContents(int Box, PokemonSummary[] Slots);
internal record PokemonSummary(int Slot, int Species, int Form, string SpeciesName, string Nickname, int Level,
    bool IsShiny, bool IsEgg, bool DataValid, bool Locked, int Type1, int Type2);
internal record PokemonDetail(int Box, PokemonSummary Pokemon, string Trainer, uint TrainerId, int Friendship,
    string Nature, string Ability, string Item, int[] Ivs, int[] Evs, string[] Moves, int MaxIV, int MaxNicknameLength,
    bool CanEditIVs, bool Legal, bool Parsed, string Report);
