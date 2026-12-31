import hashlib
import plistlib
import sys
import zipfile
from pathlib import Path

version, architecture = sys.argv[1:]
dist = Path("dist")
base = f"PKHeXMac-{version}-{architecture}"
expected = {f"{base}.dmg", f"{base}.app.zip", f"PKHeXMac-{version}-source.zip"}
checksums = {}
for line in (dist / "SHA256SUMS").read_text().splitlines():
    digest, name = line.split(maxsplit=1)
    checksums[name.strip()] = digest
assert set(checksums) == expected, "Unexpected or missing release asset"
for name, digest in checksums.items():
    with (dist / name).open("rb") as stream:
        assert hashlib.file_digest(stream, "sha256").hexdigest() == digest, f"Checksum mismatch: {name}"
with zipfile.ZipFile(dist / f"{base}.app.zip") as archive:
    assert archive.testzip() is None
    info = plistlib.loads(archive.read("PKHeX for Mac.app/Contents/Info.plist"))
    assert info["CFBundleShortVersionString"] == version
    names = archive.namelist()
    assert not any("/Backups/" in name or "/Recovery/" in name or name.lower().endswith((".sav", ".dsv", ".pk6", ".pb8")) for name in names)
    assert not any("/Sprites/" in name and name.endswith(".png") for name in names), "Release must not bundle unlicensed artwork"
with zipfile.ZipFile(dist / f"PKHeXMac-{version}-source.zip") as archive:
    assert archive.testzip() is None
    names = archive.namelist()
    assert any(name.endswith("Upstream/PKHeX.Core/PKHeX.Core.csproj") for name in names)
    assert not any(Path(name).name.startswith("._") or "__MACOSX" in Path(name).parts for name in names), "AppleDouble metadata in source archive"
    assert any(name.endswith("scripts/build.sh") for name in names)
    assert not any(part in {".git", ".dotnet", ".build", "Backups", "Recovery", "bin", "obj"} for name in names for part in Path(name).parts)
print("Verified release checksums, version, corresponding source and privacy constraints.")
