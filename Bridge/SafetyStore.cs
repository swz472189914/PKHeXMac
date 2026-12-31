using System.Diagnostics;
using System.Security.Cryptography;
using System.Text.Json;

namespace PKHeXMac.Bridge;

internal sealed class SafetyStore
{
    private readonly string root;
    private readonly string sessionId;
    private readonly string processStarted = Process.GetCurrentProcess().StartTime.ToUniversalTime().ToString("O");
    private const int MaxRecordSize = 48 * 1024 * 1024;
    private static readonly UnixFileMode PrivateDirectory = UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute;
    private static readonly UnixFileMode PrivateFile = UnixFileMode.UserRead | UnixFileMode.UserWrite;

    internal SafetyStore(string root, string sessionId)
    {
        this.root = Path.GetFullPath(root);
        this.sessionId = ValidateId(sessionId);
    }

    internal string BackupOriginal(byte[] data)
    {
        EnsureDirectories();
        string hash = Hash(data);
        string path = Path.Combine(root, "Backups", hash + ".bin");
        if (!File.Exists(path))
        {
            try { AtomicWrite(path, data, false); }
            catch (IOException) when (File.Exists(path)) { /* Another instance may have backed up the same bytes. */ }
        }
        if (new FileInfo(path).Length != data.Length || Hash(File.ReadAllBytes(path)) != hash)
            throw new IOException("原始存档备份校验失败，未打开存档。请检查备份目录。");
        return hash;
    }

    internal void Checkpoint(byte[] data, string sourcePath, string sourceHash)
    {
        EnsureDirectories();
        var record = new RecoveryRecord(1, sourcePath, sourceHash, DateTime.UtcNow.ToString("O"),
            Environment.ProcessId, processStarted, Hash(data), data);
        AtomicWrite(RecordPath(sessionId), JsonSerializer.SerializeToUtf8Bytes(record, Program.Json), true);
    }

    internal void Clear() { if (File.Exists(RecordPath(sessionId))) File.Delete(RecordPath(sessionId)); }

    internal RecoveryInfo[] List()
    {
        var result = new List<RecoveryInfo>();
        if (!Directory.Exists(Path.Combine(root, "Recovery"))) return [];
        foreach (string path in Directory.EnumerateFiles(Path.Combine(root, "Recovery"), "*.json")
                     .OrderByDescending(File.GetLastWriteTimeUtc).Take(20))
        {
            try
            {
                string id = ValidateId(Path.GetFileNameWithoutExtension(path));
                var record = Read(id);
                if (!IsActive(record)) result.Add(new RecoveryInfo(id, Path.GetFileName(record.SourcePath), record.SavedAt));
            }
            catch (Exception ex) when (ex is IOException or JsonException or InvalidOperationException or UnauthorizedAccessException)
            {
                // Leave damaged records untouched for manual inspection; never hide them by deleting user data.
            }
        }
        return result.ToArray();
    }

    internal RecoveryRecord Load(string id)
    {
        var record = Read(ValidateId(id));
        if (IsActive(record)) throw new InvalidOperationException("这个恢复记录仍被另一个运行中的窗口使用。");
        if (record.Version != 1 || record.Data.Length == 0 || record.Data.Length > 32 * 1024 * 1024 || Hash(record.Data) != record.DataHash)
            throw new InvalidOperationException("恢复记录校验失败；原记录未删除。");
        return record;
    }

    internal void Delete(string id)
    {
        var record = Read(ValidateId(id));
        if (IsActive(record)) throw new InvalidOperationException("不能删除运行中窗口的恢复记录。");
        File.Delete(RecordPath(id));
    }

    private RecoveryRecord Read(string id)
    {
        string path = RecordPath(id);
        if (new FileInfo(path).Length > MaxRecordSize) throw new InvalidOperationException("恢复记录过大。");
        var record = JsonSerializer.Deserialize<RecoveryRecord>(File.ReadAllBytes(path), Program.Json);
        if (record is null || record.Data is null || string.IsNullOrWhiteSpace(record.SourcePath) || record.SourcePath.Length > 4096 ||
            !Path.IsPathFullyQualified(record.SourcePath) || record.SourceHash is null || record.DataHash is null ||
            record.SourceHash.Length != 64 || record.DataHash.Length != 64 ||
            !record.SourceHash.All(Uri.IsHexDigit) || !record.DataHash.All(Uri.IsHexDigit) ||
            !DateTimeOffset.TryParse(record.SavedAt, out _) || record.ProcessStarted is null)
            throw new InvalidOperationException("恢复记录无效。");
        return record;
    }

    private void EnsureDirectories()
    {
        Directory.CreateDirectory(root, PrivateDirectory);
        Directory.CreateDirectory(Path.Combine(root, "Backups"), PrivateDirectory);
        Directory.CreateDirectory(Path.Combine(root, "Recovery"), PrivateDirectory);
    }

    private string RecordPath(string id) => Path.Combine(root, "Recovery", ValidateId(id) + ".json");
    private static string ValidateId(string id) => Guid.TryParseExact(id, "N", out var guid)
        ? guid.ToString("N") : throw new InvalidOperationException("恢复记录编号无效。");
    private static string Hash(byte[] data) => Convert.ToHexString(SHA256.HashData(data));

    private static bool IsActive(RecoveryRecord record)
    {
        try
        {
            using var process = Process.GetProcessById(record.ProcessId);
            return !process.HasExited && process.StartTime.ToUniversalTime().ToString("O") == record.ProcessStarted;
        }
        catch (ArgumentException) { return false; }
        catch (InvalidOperationException) { return false; }
        catch (System.ComponentModel.Win32Exception) { return false; }
    }

    private static void AtomicWrite(string path, byte[] data, bool overwrite)
    {
        string temp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            using (var stream = new FileStream(temp, new FileStreamOptions
                   { Mode = FileMode.CreateNew, Access = FileAccess.Write, Share = FileShare.None, UnixCreateMode = PrivateFile }))
            {
                stream.Write(data);
                stream.Flush(true);
            }
            File.Move(temp, path, overwrite);
        }
        finally { if (File.Exists(temp)) File.Delete(temp); }
    }
}

internal record RecoveryRecord(int Version, string SourcePath, string SourceHash, string SavedAt,
    int ProcessId, string ProcessStarted, string DataHash, byte[] Data);
internal record RecoveryInfo(string Id, string FileName, string SavedAt);
