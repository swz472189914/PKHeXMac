using System.Text.Json;
using System.Runtime.Versioning;
using PKHeX.Core;

[assembly: SupportedOSPlatform("macos")]

namespace PKHeXMac.Bridge;

internal static class Program
{
    internal static readonly JsonSerializerOptions Json = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase };

    public static int Main(string[] args)
    {
        if (args.Contains("--self-test"))
            return SelfTest.Run();

        SafetyStore? safety = args.Length == 4 && args[0] == "--safety-directory" && args[2] == "--session-id"
            ? new SafetyStore(args[1], args[3]) : null;
        var session = new SaveSession(safety);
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

internal sealed partial class SaveSession
{
    private SaveFile? save;
    private string? source;
    private bool demo;
    private readonly GameStrings strings = GameInfo.GetStrings("zh-Hans");
    private readonly GameDataSource dataSource;
    private readonly List<HistoryEntry> undo = [];
    private readonly List<HistoryEntry> redo = [];
    private int revision;
    private int nextRevision;
    private int exportedRevision;
    private readonly SafetyStore? safety;
    private string sourceHash = "";
    private string? safetyWarning;
    internal HistoryState History => new(undo.Count > 0, redo.Count > 0, revision != exportedRevision, safetyWarning);

    internal SaveSession(SafetyStore? safety = null)
    {
        this.safety = safety;
        dataSource = new GameDataSource(strings);
    }

    internal object Handle(JsonElement request)
    {
        return request.GetProperty("command").GetString() switch
        {
            "open" => Open(request.GetProperty("path").GetString() ?? ""),
            "demo" => Demo(),
            "box" => Box(request.GetProperty("box").GetInt32()),
            "detail" => Detail(request.GetProperty("box").GetInt32(), request.GetProperty("slot").GetInt32()),
            "update" => Update(request),
            "batchUpdate" => BatchUpdate(request),
            "updateTrainer" => UpdateTrainer(request),
            "inventory" => Inventory(),
            "updateInventory" => UpdateInventory(request),
            "dex" => Dex(),
            "updateDex" => UpdateDex(request),
            "undo" => ChangeHistory(true, request),
            "redo" => ChangeHistory(false, request),
            "importEntity" => ImportEntity(request),
            "exportEntity" => ExportEntity(request),
            "renameBox" => RenameBox(request),
            "swapBoxSlots" => SwapBoxSlots(request),
            "listRecovery" => safety?.List() ?? [],
            "restoreRecovery" => RestoreRecovery(request.GetProperty("recoveryId").GetString() ?? ""),
            "deleteRecovery" => DeleteRecovery(request.GetProperty("recoveryId").GetString() ?? ""),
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
        byte[] original = ReadBoundedFile(fullPath, 32 * 1024 * 1024);
        var candidate = SaveUtil.GetSaveFile(original.ToArray(), fullPath)
            ?? throw new InvalidOperationException("无法识别存档。请使用从主机导出的、已解密的游戏存档，而不是 ROM 或压缩包。");
        if (candidate.HasParty && candidate.PartyCount is < 0 or > 6)
            throw new InvalidOperationException("存档中的队伍数量异常，请检查文件是否损坏。");
        // Commit only after parsing succeeds, so a failed open keeps the previous session.
        var overview = Overview(candidate, Path.GetFileName(fullPath), false);
        string hash = safety?.BackupOriginal(original) ?? "";
        safety?.Clear();
        save = candidate;
        source = fullPath;
        sourceHash = hash;
        demo = false;
        ResetHistory();
        return overview;
    }

    internal SaveOverview Demo()
    {
        var candidate = CreateDemo();
        var overview = Overview(candidate, "演示存档 · 不可导出", true);
        safety?.Clear();
        save = candidate;
        source = null;
        demo = true;
        ResetHistory();
        return overview;
    }

    private SaveOverview Overview(SaveFile sav, string fileName, bool isDemo)
    {
        var boxes = BoxSummaries(sav);
        return new SaveOverview(fileName, sav.Version.ToString(), sav.Generation, sav.OT, sav.DisplayTID,
            sav.PlayTimeString, sav.ChecksumsValid, isDemo, boxes, sav.HasParty ? sav.PartyCount : 0,
            sav.BoxSlotCount, Math.Clamp(sav.CurrentBox, 0, Math.Max(0, boxes.Length - 1)),
            Catalog(sav), new HistoryState(false, false, false), sav is IBoxDetailName,
            sav.Generation >= 3, sav.BlankPKM.Extension, Profile(sav), sav is SAV3E or SAV6XY or SAV8BS);
    }

    private static TrainerProfile Profile(SaveFile sav) => new(sav.OT, sav.DisplayTID, sav.Money, sav.MaxMoney,
        sav is SAV3 { Japanese: true } ? 5 : sav.MaxStringLengthTrainer, (sav.HasBox || sav.HasParty) &&
        sav is SAV1 or SAV2 or SAV3 or SAV4 or SAV5 or SAV6 or SAV7 or SAV7b or SAV8SWSH or SAV8BS or SAV8LA or SAV9SV or SAV9ZA);

    private static BoxSummary[] BoxSummaries(SaveFile sav) =>
        Enumerable.Range(0, sav.HasBox ? sav.BoxCount : 0).Select(i =>
        {
            var name = sav is IBoxDetailNameRead names ? names.GetBoxName(i) : "";
            var count = Enumerable.Range(0, sav.BoxSlotCount).Count(s => sav.GetBoxSlotAtIndex(i, s).Species != 0);
            return new BoxSummary(i, string.IsNullOrWhiteSpace(name) ? $"盒子 {i + 1:00}" : name, count);
        }).ToArray();

    private EditorCatalog Catalog(SaveFile sav)
    {
        // Use PKHeX's own game-sensitive catalogs, including old item IDs and LGPE move restrictions.
        var filtered = new FilteredGameDataSource(sav, dataSource);
        var heldItems = Options(filtered.Items);
        var moves = Options(filtered.Moves);
        var natures = filtered.Natures.Select(x => new EditorOption(x.Value, x.Text)).ToArray();
        var balls = filtered.Balls.Where(x => x.Value > 0).Select(x => new EditorOption(x.Value, x.Text)).ToArray();
        return new EditorCatalog(heldItems, moves, natures, balls);
    }

    private static EditorOption[] Options(IReadOnlyList<ComboItem> source) => source
        .Select(x => new EditorOption(x.Value, x.Value == 0 ? "无" : x.Text))
        .Append(new EditorOption(0, "无")).DistinctBy(x => x.Id).OrderBy(x => x.Id).ToArray();

    internal BoxContents Box(int box)
    {
        var sav = RequireSave();
        ValidateBox(sav, box);
        return Box(sav, box);
    }

    private BoxContents Box(SaveFile sav, int box)
    {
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
            pi?.Type1 ?? 0, pi?.Type2 ?? 0, box >= 0 && sav.IsBoxSlotOverwriteProtected(box, slot));
    }

    private PokemonDetail Describe(SaveFile sav, PKM pk, int box, int slot)
    {
        var summary = Summary(sav, pk, box, slot);
        var analysis = pk.Species == 0 ? null : new LegalityAnalysis(pk, sav.Personal,
            box == -1 ? StorageSlotType.Party : StorageSlotType.Box);
        return new PokemonDetail(box, summary, pk.OriginalTrainerName, pk.DisplayTID, pk.CurrentFriendship,
            Name(strings.natures, (int)pk.Nature), Name(strings.abilitylist, pk.Ability),
            Name(strings.GetItemStrings(sav.Context, sav.Version), pk.HeldItem),
            new[] { pk.IV_HP, pk.IV_ATK, pk.IV_DEF, pk.IV_SPA, pk.IV_SPD, pk.IV_SPE },
            new[] { pk.EV_HP, pk.EV_ATK, pk.EV_DEF, pk.EV_SPA, pk.EV_SPD, pk.EV_SPE },
            new[] { pk.Move1, pk.Move2, pk.Move3, pk.Move4 }.Select(m => Name(strings.movelist, m)).ToArray(),
            sav.MaxIV, sav.MaxStringLengthNickname, sav.Generation >= 3,
            analysis?.Valid ?? false, analysis?.Parsed ?? false,
            analysis?.Report("zh-Hans", true) ?? "空位无需检查。",
            (int)pk.Nature, pk.HeldItem, new[] { (int)pk.Move1, pk.Move2, pk.Move3, pk.Move4 },
            Math.Min(sav.MaxEV, pk.MaxEV), CanEditEVs(sav, pk), pk.Format >= 5,
            Name(strings.natures, (int)pk.StatAlignment), History, Forms(sav, pk), AbilitySlot(pk), pk.Ball,
            Name(strings.balllist, pk.Ball), pk.Format >= 6 && pk is not (PB7 or PA8), pk.Format >= 6, pk.Format >= 3);
    }

    private static int AbilitySlot(PKM pk) => pk.AbilityNumber switch { 1 => 0, 2 => 1, 4 => 2, _ => -1 };

    private FormOption[] Forms(SaveFile sav, PKM pk)
    {
        if (pk.Species == 0) return [];
        var names = FormConverter.GetFormList(pk.Species, strings.types, strings.forms, sav.Context);
        var result = new List<FormOption>();
        for (int form = 0; form < Math.Max(names.Length, pk.Form + 1); form++)
        {
            if (form != pk.Form && (!sav.Personal.IsPresentInGame(pk.Species, (byte)form) ||
                FormInfo.IsBattleOnlyForm(pk.Species, (byte)form, pk.Format) || FormInfo.IsFusedForm(pk.Species, (byte)form, pk.Format))) continue;
            var pi = sav.Personal.GetFormEntry(pk.Species, (byte)form);
            int fixedGender = pi.Gender switch { 0 => 0, 254 => 1, 255 => 2, _ => -1 };
            if (form != pk.Form && fixedGender >= 0 && pk.Gender != fixedGender) continue;
            var abilities = Enumerable.Range(0, pi.AbilityCount).Where(slot => pi.GetAbilityAtIndex(slot) > 0)
                .Select(slot => new EditorOption(slot, Name(strings.abilitylist, pi.GetAbilityAtIndex(slot)) + (slot == 2 ? "（隐藏）" : $"（{slot + 1}）"))).ToArray();
            string name = form < names.Length && !string.IsNullOrWhiteSpace(names[form]) ? names[form] : form == 0 ? "一般形态" : $"形态 {form}";
            result.Add(new FormOption(form, name, abilities));
        }
        return result.ToArray();
    }

    private static bool CanEditEVs(SaveFile sav, PKM pk) => sav.Generation >= 3 && pk is not (PB7 or PA8);

    internal PokemonDetail Update(JsonElement request)
    {
        var sav = RequireSave();
        int box = request.GetProperty("box").GetInt32();
        int slot = request.GetProperty("slot").GetInt32();
        var pk = EditEntity(sav, box, slot, request, out bool changed);
        if (!changed) return Describe(sav, pk, box, slot);
        var staged = sav.Clone();
        var settings = EntityImportSettings.FromFlags(EntityImportFlags.Checksum);
        if (box == -1) staged.SetPartySlotAtIndex(pk, slot, settings);
        else staged.SetBoxSlotAtIndex(pk, box, slot, settings);
        var result = Describe(staged, GetEntity(staged, box, slot), box, slot);
        CommitEdit(staged);
        return result with { History = History };
    }

    private PKM EditEntity(SaveFile sav, int box, int slot, JsonElement request, out bool changed)
    {
        ValidateSlot(sav, box, slot);
        var pk = GetEntity(sav, box, slot);
        if (pk.Species == 0 || !pk.Valid)
            throw new InvalidOperationException("第一版不支持创建宝可梦或编辑校验失败的数据。");
        if (box >= 0 && sav.IsBoxSlotLocked(box, slot))
            throw new InvalidOperationException("该位置已被游戏锁定，不能编辑。");

        string nickname = request.TryGetProperty("nickname", out var nicknameValue) ? nicknameValue.GetString() ?? "" : pk.Nickname;
        int level = request.TryGetProperty("level", out var levelValue) ? levelValue.GetInt32() : pk.CurrentLevel;
        int friendship = request.TryGetProperty("friendship", out var friendshipValue) ? friendshipValue.GetInt32() : pk.CurrentFriendship;
        int[] originalIVs = { pk.IV_HP, pk.IV_ATK, pk.IV_DEF, pk.IV_SPA, pk.IV_SPD, pk.IV_SPE };
        int[] ivs = ReadArray(request, "ivs", originalIVs);
        if (request.TryGetProperty("nickname", out _) && (string.IsNullOrWhiteSpace(nickname) || nickname.Length > sav.MaxStringLengthNickname || nickname.Any(char.IsControl)))
            throw new InvalidOperationException($"昵称不能为空，最多 {sav.MaxStringLengthNickname} 个 UTF-16 字符，且不能包含控制字符。");
        if (level is < 1 or > 100 || friendship is < 0 or > 255)
            throw new InvalidOperationException("等级应为 1–100，亲密度应为 0–255。");
        if (pk.Format == 1 && friendship != pk.CurrentFriendship)
            throw new InvalidOperationException("第一世代没有可编辑的亲密度字段。");
        if (ivs.Length != 6 || ivs.Any(x => x < 0 || x > sav.MaxIV))
            throw new InvalidOperationException($"需要 6 项个体值，每项为 0–{sav.MaxIV}。");
        if (sav.Generation < 3 && !ivs.SequenceEqual(originalIVs))
            throw new InvalidOperationException("第一、二世代的个体值暂不支持编辑。");

        int[] originalEVs = { pk.EV_HP, pk.EV_ATK, pk.EV_DEF, pk.EV_SPA, pk.EV_SPD, pk.EV_SPE };
        int[] originalMoves = { pk.Move1, pk.Move2, pk.Move3, pk.Move4 };
        int[] evs = ReadArray(request, "evs", originalEVs);
        int[] moves = ReadArray(request, "moveIds", originalMoves);
        int nature = request.TryGetProperty("natureId", out var natureValue) ? natureValue.GetInt32() : (int)pk.Nature;
        int item = request.TryGetProperty("itemId", out var itemValue) ? itemValue.GetInt32() : pk.HeldItem;
        bool evsChanged = !evs.SequenceEqual(originalEVs);
        bool movesChanged = !moves.SequenceEqual(originalMoves);
        bool natureChanged = nature != (int)pk.Nature;
        bool itemChanged = item != pk.HeldItem;
        int form = request.TryGetProperty("formId", out var formValue) ? formValue.GetInt32() : pk.Form;
        int abilitySlot = request.TryGetProperty("abilitySlot", out var abilityValue) ? abilityValue.GetInt32() : AbilitySlot(pk);
        int ball = request.TryGetProperty("ballId", out var ballValue) ? ballValue.GetInt32() : pk.Ball;
        bool formChanged = form != pk.Form, abilityChanged = abilitySlot != AbilitySlot(pk), ballChanged = ball != pk.Ball;
        if (formChanged && (pk.Format < 6 || !Forms(sav, pk).Any(x => x.Id == form)))
            throw new InvalidOperationException("形态不适用于当前游戏/性别，或是战斗/合体形态；前五世代暂为只读。");
        if (abilityChanged && (pk.Format < 6 || pk is PB7 or PA8))
            throw new InvalidOperationException("当前格式的特性暂为只读。");
        if (abilityChanged || formChanged)
        {
            var pi = sav.Personal.GetFormEntry(pk.Species, (byte)form);
            if (abilitySlot < 0 || abilitySlot >= pi.AbilityCount || pi.GetAbilityAtIndex(abilitySlot) == 0)
                throw new InvalidOperationException("请选择目标形态支持的特性位置。");
        }
        if (ballChanged && (pk.Format < 3 || !Catalog(sav).Balls.Any(x => x.Id == ball)))
            throw new InvalidOperationException("该格式不支持这个球种。");
        if (evs.Length != 6)
            throw new InvalidOperationException("需要 6 项努力值。");
        if (evsChanged && (!CanEditEVs(sav, pk) || evs.Any(x => x < 0 || x > Math.Min(sav.MaxEV, pk.MaxEV)) || evs.Sum() > EffortValues.Max510))
            throw new InvalidOperationException($"该格式不支持这些努力值。每项最多 {Math.Min(sav.MaxEV, pk.MaxEV)}，总和最多 510；LGPE、阿尔宙斯和第一、二世代暂为只读。");
        if (natureChanged && (pk.Format < 5 || nature is < 0 or > 24))
            throw new InvalidOperationException("性格值应为 0–24；前四世代的性格关联 PID，暂不支持修改。");
        if (itemChanged && (item < 0 || item > sav.MaxItemID || (item != 0 && !sav.HeldItems.Contains((ushort)item))))
            throw new InvalidOperationException("该游戏不支持携带这个道具。");
        if (moves.Length != 4)
            throw new InvalidOperationException("需要 4 个招式位置。");
        if (movesChanged)
        {
            var allowedMoves = Catalog(sav).Moves.Select(x => x.Id).ToHashSet();
            if (moves.Any(x => !allowedMoves.Contains(x)))
                throw new InvalidOperationException("招式编号无效或该游戏不支持此招式。");
            var nonzero = moves.Where(x => x != 0).ToArray();
            if (nonzero.Length == 0 || nonzero.Distinct().Count() != nonzero.Length || !moves.Take(nonzero.Length).SequenceEqual(nonzero))
                throw new InvalidOperationException("至少保留一个招式；招式不能重复，空位置必须在末尾。");
        }

        bool statsChanged = level != pk.CurrentLevel || !ivs.SequenceEqual(originalIVs) || evsChanged || natureChanged || formChanged;
        changed = statsChanged || movesChanged || itemChanged || abilityChanged || ballChanged || nickname != pk.Nickname || friendship != pk.CurrentFriendship;
        if (!changed) return pk;
        if (formChanged) pk.Form = (byte)form;
        if (abilityChanged || formChanged)
        {
            pk.RefreshAbility(abilitySlot);
            pk.Ability = sav.Personal.GetFormEntry(pk.Species, pk.Form).GetAbilityAtIndex(abilitySlot);
        }
        if (ballChanged) pk.Ball = (byte)ball;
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
        if (evsChanged)
        {
            pk.EV_HP = evs[0]; pk.EV_ATK = evs[1]; pk.EV_DEF = evs[2];
            pk.EV_SPA = evs[3]; pk.EV_SPD = evs[4]; pk.EV_SPE = evs[5];
        }
        if (natureChanged)
        {
            bool minted = pk.StatAlignment != pk.Nature;
            pk.Nature = (Nature)nature;
            // Keep an existing mint's stat nature; otherwise both natures follow the edit.
            if (!minted) pk.StatAlignment = (Nature)nature;
        }
        if (itemChanged) pk.HeldItem = item;
        for (int i = 0; i < moves.Length; i++)
        {
            if (moves[i] == originalMoves[i]) continue;
            pk.SetMove(i, (ushort)moves[i]);
            switch (i)
            {
                case 0: pk.Move1_PPUps = 0; break;
                case 1: pk.Move2_PPUps = 0; break;
                case 2: pk.Move3_PPUps = 0; break;
                case 3: pk.Move4_PPUps = 0; break;
            }
            pk.HealPPIndex(i);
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
        return pk;
    }

    internal BatchResult BatchUpdate(JsonElement request)
    {
        var sav = RequireSave();
        int box = request.GetProperty("box").GetInt32();
        ValidateBox(sav, box);
        if (box < 0) throw new InvalidOperationException("批量编辑目前仅支持盒子。");
        int? focus = request.TryGetProperty("slot", out var focusValue) ? focusValue.GetInt32() : null;
        if (focus.HasValue) ValidateSlot(sav, box, focus.Value);
        int[] slots = request.GetProperty("slots").EnumerateArray().Select(x => x.GetInt32()).ToArray();
        if (slots.Length == 0 || slots.Length > sav.BoxSlotCount || slots.Distinct().Count() != slots.Length)
            throw new InvalidOperationException("请选择当前盒子中不重复的位置。");
        string[] allowed = ["command", "box", "slot", "slots", "confirmed", "level", "friendship", "ivs", "evs"];
        if (request.EnumerateObject().Any(x => !allowed.Contains(x.Name)) || !new[] { "level", "friendship", "ivs", "evs" }.Any(x => request.TryGetProperty(x, out _)))
            throw new InvalidOperationException("批量编辑只支持等级、亲密度、个体值和努力值，至少选择一项。");
        if (!(request.TryGetProperty("confirmed", out var confirm) && confirm.GetBoolean()))
            throw new InvalidOperationException("请明确确认覆盖所选宝可梦的指定字段。");
        var staged = sav.Clone();
        int count = 0, issues = 0;
        foreach (int slot in slots)
        {
            var pk = EditEntity(staged, box, slot, request, out bool changed);
            if (changed)
            {
                staged.SetBoxSlotAtIndex(pk, box, slot, EntityImportSettings.FromFlags(EntityImportFlags.Checksum));
                count++;
            }
            if (!new LegalityAnalysis(pk, staged.Personal, StorageSlotType.Box).Valid) issues++;
        }
        var result = Snapshot(staged, box, focus);
        if (count > 0) CommitEdit(staged);
        result = result with { History = History, Detail = result.Detail is null ? null : result.Detail with { History = History } };
        return new BatchResult(result, count, issues);
    }

    private void CommitEdit(SaveFile staged)
    {
        Checkpoint(staged, true);
        undo.Add(new HistoryEntry(RequireSave(), revision));
        if (undo.Count > 20) undo.RemoveAt(0);
        redo.Clear();
        revision = ++nextRevision;
        save = staged;
    }

    private static int[] ReadArray(JsonElement request, string name, int[] original) =>
        request.TryGetProperty(name, out var value) ? value.EnumerateArray().Select(x => x.GetInt32()).ToArray() : original;

    private void ResetHistory()
    {
        undo.Clear();
        redo.Clear();
        revision = nextRevision = exportedRevision = 0;
        safetyWarning = null;
    }

    internal HistoryResult ChangeHistory(bool backwards, JsonElement request)
    {
        var sav = RequireSave();
        int box = request.GetProperty("box").GetInt32();
        int? slot = request.TryGetProperty("slot", out var slotValue) ? slotValue.GetInt32() : null;
        ValidateBox(sav, box);
        if (slot.HasValue) ValidateSlot(sav, box, slot.Value);
        var from = backwards ? undo : redo;
        var to = backwards ? redo : undo;
        if (from.Count == 0)
            throw new InvalidOperationException(backwards ? "没有可撤销的修改。" : "没有可重做的修改。");
        var entry = from[^1];
        if (box == -1 && slot.HasValue && slot.Value >= entry.Save.PartyCount)
            slot = entry.Save.PartyCount > 0 ? 0 : null;
        var contents = Box(entry.Save, box);
        var detail = slot.HasValue ? Describe(entry.Save, GetEntity(entry.Save, box, slot.Value), box, slot.Value) : null;
        var boxes = BoxSummaries(entry.Save);
        Checkpoint(entry.Save, entry.Revision != exportedRevision);
        to.Add(new HistoryEntry(sav, revision));
        from.RemoveAt(from.Count - 1);
        save = entry.Save;
        revision = entry.Revision;
        return new HistoryResult(History, contents, detail is null ? null : detail with { History = History }, boxes, Profile(entry.Save), entry.Save.PartyCount);
    }

    internal HistoryResult ImportEntity(JsonElement request)
    {
        var sav = RequireSave();
        if (sav.Generation < 3)
            throw new InvalidOperationException("第一、二世代的单体文件还包含昵称列表，暂不支持导入。");
        int box = request.GetProperty("box").GetInt32();
        int slot = request.GetProperty("slot").GetInt32();
        ValidateSlot(sav, box, slot);
        if (box >= 0 && sav.IsBoxSlotOverwriteProtected(box, slot))
            throw new InvalidOperationException("该位置被游戏锁定或被队伍/战斗队伍引用，不能用导入替换。");
        var previous = GetEntity(sav, box, slot);
        bool replace = request.TryGetProperty("replace", out var replaceValue) && replaceValue.GetBoolean();
        if (previous.Species != 0 && !replace)
            throw new InvalidOperationException("该位置已有宝可梦，请明确确认替换，或选择空位。");
        string path = Path.GetFullPath(request.GetProperty("path").GetString() ?? "");
        if (!string.Equals(Path.GetExtension(path), "." + sav.BlankPKM.Extension, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException($"当前存档只接受 .{sav.BlankPKM.Extension} 文件，不会自动做跨格式转换。");
        var info = new FileInfo(path);
        if (!info.Exists || info.Length == 0 || info.Length > 64 * 1024)
            throw new InvalidOperationException("请选择有效的单只宝可梦文件（最大 64 KB）。");
        var pk = EntityFormat.GetFromBytes(ReadBoundedFile(path, 64 * 1024), sav.Context)
            ?? throw new InvalidOperationException("无法识别宝可梦文件，请检查内容和扩展名。");
        if (pk.GetType() != sav.PKMType || !pk.Valid || pk.Species == 0)
            throw new InvalidOperationException("宝可梦格式不兼容、数据校验失败或文件为空。");
        if (pk.Species > sav.MaxSpeciesID || !sav.Personal.IsPresentInGame(pk.Species, pk.Form))
            throw new InvalidOperationException("该游戏不支持这个物种或形态。");
        if (box == -1 && pk.IsEgg && !Enumerable.Range(0, sav.PartyCount)
            .Any(i => i != slot && sav.GetPartySlotAtIndex(i) is { Species: > 0, IsEgg: false }))
            throw new InvalidOperationException("队伍至少要保留一只非蛋的宝可梦。");
        var staged = sav.Clone();
        if (box == -1) staged.SetPartySlotAtIndex(pk, slot, EntityImportSettings.SlotTransition);
        else staged.SetBoxSlotAtIndex(pk, box, slot, EntityImportSettings.SlotTransition);
        var result = Snapshot(staged, box, slot);
        CommitEdit(staged);
        return result with { History = History, Detail = result.Detail! with { History = History } };
    }

    internal HistoryResult RenameBox(JsonElement request)
    {
        var sav = RequireSave();
        int box = request.GetProperty("box").GetInt32();
        int? slot = request.TryGetProperty("slot", out var slotValue) ? slotValue.GetInt32() : null;
        ValidateBox(sav, box);
        if (box < 0 || sav is not IBoxDetailName names)
            throw new InvalidOperationException("当前存档不支持重命名这个盒子。");
        if (slot.HasValue) ValidateSlot(sav, box, slot.Value);
        string name = request.GetProperty("name").GetString() ?? "";
        if (string.IsNullOrWhiteSpace(name) || name.Length > 32 || name.Any(char.IsControl))
            throw new InvalidOperationException("盒子名称不能为空，不能含控制字符，最多 32 个 UTF-16 字符；实际限制由游戏决定。");
        if (names.GetBoxName(box) == name) return Snapshot(sav, box, slot);
        var staged = sav.Clone();
        var changedNames = (IBoxDetailName)staged;
        changedNames.SetBoxName(box, name);
        if (changedNames.GetBoxName(box) != name)
            throw new InvalidOperationException("该游戏无法完整保存这个盒子名称，请缩短名称或换用支持的字符。");
        var result = Snapshot(staged, box, slot);
        CommitEdit(staged);
        return result with { History = History, Detail = result.Detail is null ? null : result.Detail with { History = History } };
    }

    private HistoryResult Snapshot(SaveFile sav, int box, int? slot) => new(History, Box(sav, box),
        slot.HasValue ? Describe(sav, GetEntity(sav, box, slot.Value), box, slot.Value) : null, BoxSummaries(sav), Profile(sav), sav.PartyCount);

    internal HistoryResult UpdateTrainer(JsonElement request)
    {
        var sav = RequireSave();
        var profile = Profile(sav);
        if (!profile.CanEdit) throw new InvalidOperationException("当前存档格式的训练家资料暂为只读。");
        string[] allowed = ["command", "box", "slot", "name", "money", "confirmTrainerName"];
        if (request.EnumerateObject().Any(x => !allowed.Contains(x.Name)))
            throw new InvalidOperationException("当前只支持训练家名称和金钱，不支持修改 ID 或其他资料。");
        int box = request.GetProperty("box").GetInt32();
        int? slot = request.TryGetProperty("slot", out var slotValue) ? slotValue.GetInt32() : null;
        ValidateBox(sav, box);
        if (slot.HasValue) ValidateSlot(sav, box, slot.Value);
        string name = request.GetProperty("name").GetString() ?? "";
        long money = request.GetProperty("money").GetInt64();
        if (string.IsNullOrWhiteSpace(name) || name.Length > profile.MaxNameLength || name.Any(char.IsControl))
            throw new InvalidOperationException($"训练家名称不能为空，最多 {profile.MaxNameLength} 个 UTF-16 字符，不能含控制字符。");
        if (money < 0 || money > profile.MaxMoney)
            throw new InvalidOperationException($"当前游戏金钱范围为 0–{profile.MaxMoney}。");
        bool nameChanged = name != sav.OT;
        if (nameChanged && !(request.TryGetProperty("confirmTrainerName", out var confirm) && confirm.GetBoolean()))
            throw new InvalidOperationException("请确认改名不会同步宝可梦的原训练家信息，可能改变归属判断。");
        if (!nameChanged && money == sav.Money) return Snapshot(sav, box, slot);
        var staged = sav.Clone();
        if (nameChanged) staged.OT = name;
        if (money != sav.Money) staged.Money = (uint)money;
        if (staged.OT != name || staged.Money != money)
            throw new InvalidOperationException("该游戏无法完整保存所输入的名称或金钱，修改未应用。");
        var result = Snapshot(staged, box, slot);
        CommitEdit(staged);
        return result with { History = History, Detail = result.Detail is null ? null : result.Detail with { History = History } };
    }

    internal HistoryResult SwapBoxSlots(JsonElement request)
    {
        var sav = RequireSave();
        int box = request.GetProperty("box").GetInt32(), slot = request.GetProperty("slot").GetInt32();
        int targetBox = request.GetProperty("targetBox").GetInt32(), targetSlot = request.GetProperty("targetSlot").GetInt32();
        if (box < 0 || targetBox < 0) return TransferParty(sav, box, slot, targetBox, targetSlot, request);
        ValidateSlot(sav, box, slot);
        ValidateSlot(sav, targetBox, targetSlot);
        if (box < 0 || targetBox < 0)
            throw new InvalidOperationException("目前只支持盒子之间整理，不支持与队伍互换。");
        var pk = sav.GetBoxSlotAtIndex(box, slot);
        if (pk.Species == 0 || !pk.Valid)
            throw new InvalidOperationException("请选择数据校验正常的宝可梦作为来源。");
        if (box == targetBox && slot == targetSlot) return Snapshot(sav, box, slot);
        bool occupied = sav.GetBoxSlotAtIndex(targetBox, targetSlot).Species != 0;
        if (occupied && !(request.TryGetProperty("confirmSwap", out var confirm) && confirm.GetBoolean()))
            throw new InvalidOperationException("目标位置已有宝可梦，请明确确认交换，或选择空位。");
        var staged = sav.Clone();
        // Raw swap preserves entity bytes and lets PKHeX update game-specific slot pointers.
        if (!staged.SwapBoxSlots(box, slot, targetBox, targetSlot))
            throw new InvalidOperationException("来源或目标被游戏锁定/保护，无法移动或交换。");
        var result = Snapshot(staged, targetBox, targetSlot);
        CommitEdit(staged);
        return result with { History = History, Detail = result.Detail! with { History = History } };
    }

    internal ExportResult ExportEntity(JsonElement request)
    {
        var sav = RequireSave();
        if (demo || sav.Generation < 3)
            throw new InvalidOperationException("演示模式和第一、二世代暂不支持单体导出，请打开第三世代及以后的实际存档。");
        int box = request.GetProperty("box").GetInt32();
        int slot = request.GetProperty("slot").GetInt32();
        ValidateSlot(sav, box, slot);
        var pk = GetEntity(sav, box, slot);
        if (pk.Species == 0 || !pk.Valid)
            throw new InvalidOperationException("空位置或数据校验失败的宝可梦不能导出。");
        string path = request.GetProperty("path").GetString() ?? "";
        if (!string.Equals(Path.GetExtension(path), "." + pk.Extension, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException($"请使用 .{pk.Extension} 扩展名。");
        byte[] bytes = new byte[pk.SIZE_STORED];
        pk.WriteDecryptedDataStored(bytes);
        return new ExportResult(WriteNewFile(path, bytes), bytes.Length, History);
    }

    internal object Export(string path)
    {
        var sav = RequireSave();
        if (demo)
            throw new InvalidOperationException("演示数据不是可游玩的存档，不能导出。请先打开自己的存档。");
        byte[] bytes = sav.Clone().Write().ToArray();
        string output = WriteNewFile(path, bytes);
        exportedRevision = revision;
        try { safety?.Clear(); safetyWarning = null; }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { safetyWarning = "存档已导出，但旧恢复记录未清理：" + ex.Message; }
        return new ExportResult(output, bytes.Length, History);
    }

    private void Checkpoint(SaveFile sav, bool dirty)
    {
        if (safety is null || demo) return;
        if (dirty) safety.Checkpoint(sav.Clone().Write().ToArray(), source!, sourceHash);
        else safety.Clear();
        safetyWarning = null;
    }

    internal SaveOverview RestoreRecovery(string id)
    {
        if (safety is null) throw new InvalidOperationException("当前会话没有启用恢复存储。");
        var record = safety.Load(id);
        var candidate = SaveUtil.GetSaveFile(record.Data.ToArray(), record.SourcePath)
            ?? throw new InvalidOperationException("无法识别恢复记录中的存档；原记录未删除。");
        if (candidate.HasParty && candidate.PartyCount is < 0 or > 6)
            throw new InvalidOperationException("恢复记录中的队伍数量无效。");
        var overview = Overview(candidate, Path.GetFileName(record.SourcePath), false);
        safety.Checkpoint(candidate.Clone().Write().ToArray(), record.SourcePath, record.SourceHash);
        save = candidate;
        source = record.SourcePath;
        sourceHash = record.SourceHash;
        demo = false;
        ResetHistory();
        revision = nextRevision = 1;
        return overview with { History = History };
    }

    private object DeleteRecovery(string id)
    {
        if (safety is null) throw new InvalidOperationException("当前会话没有启用恢复存储。");
        safety.Delete(id);
        return safety.List();
    }

    private string WriteNewFile(string path, byte[] bytes)
    {
        string output = Path.GetFullPath(path);
        if (output == source || File.Exists(output) || Directory.Exists(output))
            throw new InvalidOperationException("为保护存档，请选择一个尚不存在的新文件名；不能覆盖原文件或其他文件。");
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
        return output;
    }

    private SaveFile RequireSave() => save ?? throw new InvalidOperationException("请先打开存档。");
    private static byte[] ReadBoundedFile(string path, int maximum)
    {
        using var stream = File.OpenRead(path);
        if (stream.Length <= 0 || stream.Length > maximum) throw new IOException("文件大小无效。");
        byte[] bytes = new byte[(int)stream.Length];
        stream.ReadExactly(bytes);
        if (stream.ReadByte() != -1) throw new IOException("读取时文件发生变化，请重新打开。");
        return bytes;
    }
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
    string PlayTime, bool ChecksumsValid, bool IsDemo, BoxSummary[] Boxes, int PartyCount, int BoxSlotCount, int CurrentBox,
    EditorCatalog Catalog, HistoryState History, bool CanRenameBoxes, bool CanUseEntityFiles, string EntityExtension, TrainerProfile Profile, bool CanTransferParty);
internal record BoxContents(int Box, PokemonSummary[] Slots);
internal record PokemonSummary(int Slot, int Species, int Form, string SpeciesName, string Nickname, int Level,
    bool IsShiny, bool IsEgg, bool DataValid, bool Locked, int Type1, int Type2, bool ImportProtected);
internal record PokemonDetail(int Box, PokemonSummary Pokemon, string Trainer, uint TrainerId, int Friendship,
    string Nature, string Ability, string Item, int[] Ivs, int[] Evs, string[] Moves, int MaxIV, int MaxNicknameLength,
    bool CanEditIVs, bool Legal, bool Parsed, string Report, int NatureId, int ItemId, int[] MoveIds,
    int MaxEV, bool CanEditEVs, bool CanEditNature, string StatNature, HistoryState History, FormOption[] Forms,
    int AbilitySlot, int BallId, string Ball, bool CanEditAbility, bool CanEditForm, bool CanEditBall);
internal record EditorOption(int Id, string Name);
internal record FormOption(int Id, string Name, EditorOption[] Abilities);
internal record EditorCatalog(EditorOption[] Items, EditorOption[] Moves, EditorOption[] Natures, EditorOption[] Balls);
internal record HistoryState(bool CanUndo, bool CanRedo, bool HasChanges, string? SafetyWarning = null);
internal record HistoryEntry(SaveFile Save, int Revision);
internal record TrainerProfile(string Name, uint TrainerId, uint Money, int MaxMoney, int MaxNameLength, bool CanEdit);
internal record HistoryResult(HistoryState History, BoxContents Contents, PokemonDetail? Detail, BoxSummary[] Boxes, TrainerProfile Profile, int PartyCount);
internal record ExportResult(string Path, int Bytes, HistoryState History);
internal record BatchResult(HistoryResult State, int Changed, int Issues);
