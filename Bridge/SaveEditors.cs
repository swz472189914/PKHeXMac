using System.Text.Json;
using PKHeX.Core;

namespace PKHeXMac.Bridge;

internal sealed partial class SaveSession
{
    internal InventoryOverview Inventory() => Inventory(RequireSave());

    private InventoryOverview Inventory(SaveFile sav)
    {
        var bag = sav.Inventory;
        var names = strings.GetItemStrings(sav.Context, sav.Version);
        bool supported = sav is SAV3E or SAV6XY;
        var pouches = bag.Pouches.Select(p => new BagPouch((int)p.Type, p.Type.ToString(),
            supported && p.Type is InventoryType.Items or InventoryType.Medicine or InventoryType.Berries or InventoryType.Balls or InventoryType.TMHMs,
            p.Items.Select((item, slot) => new BagRow(slot, item.Index, item.Index == 0 ? "空位" : Name(names, item.Index), item.Count)).ToArray(),
            bag.Info.GetItems(p.Type).ToArray().Where(id => id <= sav.MaxItemID && bag.IsLegal(p.Type, id, 1))
                .Select(id => new BagOption(id, Name(names, id), bag.GetMaxCount(p.Type, id))).ToArray())).ToArray();
        return new InventoryOverview(pouches);
    }

    internal InventoryResult UpdateInventory(JsonElement request)
    {
        var sav = RequireSave();
        var overview = Inventory(sav);
        int pouchId = request.GetProperty("pouchId").GetInt32();
        var descriptor = overview.Pouches.FirstOrDefault(p => p.Id == pouchId);
        if (descriptor is null || !descriptor.CanEdit) throw new InvalidOperationException("当前格式或重要道具分类暂为只读。");
        int index = request.GetProperty("inventorySlot").GetInt32();
        int itemId = request.GetProperty("itemId").GetInt32(), count = request.GetProperty("count").GetInt32();
        int box = request.GetProperty("box").GetInt32();
        int? focus = request.TryGetProperty("slot", out var focusValue) ? focusValue.GetInt32() : null;
        ValidateBox(sav, box);
        if (focus.HasValue) ValidateSlot(sav, box, focus.Value);
        if (index < 0 || index >= descriptor.Rows.Length || itemId < 0 || count < 0 || (itemId == 0 && count != 0))
            throw new InvalidOperationException("道具位置、编号或数量无效。");
        var staged = sav.Clone();
        var bag = staged.Inventory;
        var pouch = bag.GetPouch((InventoryType)pouchId);
        var old = pouch.Items[index];
        if (count == 0 && old.Index != 0 && !(request.TryGetProperty("confirmed", out var confirmation) && confirmation.GetBoolean()))
            throw new InvalidOperationException("请确认删除这个道具。");
        if (count > 0)
        {
            var option = descriptor.Options.FirstOrDefault(x => x.Id == itemId);
            if (option is null || count > option.MaxCount || !bag.IsLegal(pouch.Type, itemId, count))
                throw new InvalidOperationException("道具或数量不符合当前游戏的分类和上限。");
            if (pouch.Items.Where((_, slot) => slot != index).Any(x => x.Index == itemId))
                throw new InvalidOperationException("该分类已存在此道具，请修改已有位置，避免重复。");
        }
        if (count == 0) itemId = 0;
        if (old.Index != itemId || old.Count != count)
        {
            if (itemId == 0) old.Clear();
            else { if (old.Index != itemId) old.SetNewDetails(count); old.Index = itemId; old.Count = count; }
            bag.CopyTo(staged);
            var result = Snapshot(staged, box, focus);
            var changed = Inventory(staged);
            CommitEdit(staged);
            return new InventoryResult(result with { History = History, Detail = result.Detail is null ? null : result.Detail with { History = History } }, changed);
        }
        return new InventoryResult(Snapshot(sav, box, focus), overview);
    }
}

internal record BagOption(int Id, string Name, int MaxCount);
internal record BagRow(int Slot, int ItemId, string Name, int Count);
internal record BagPouch(int Id, string Name, bool CanEdit, BagRow[] Rows, BagOption[] Options);
internal record InventoryOverview(BagPouch[] Pouches);
internal record InventoryResult(HistoryResult State, InventoryOverview Inventory);
