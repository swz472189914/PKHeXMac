# 1.0 release gates

- Scope: practical release, not Windows feature parity.
- Distribution: GitHub Releases, Apple Silicon binary only, explicitly NOT notarized.
- All Swift integration tests and C# save/regression tests must pass on the packaged helper.
- `codesign --verify --deep --strict` must pass for the packaged app and the DMG copy; this does not mean Apple trust or notarization.
- DMG must mount read-only and include the app plus an Applications shortcut.
- App ZIP version must match the tag; no personal saves, backups, recovery data, or upstream artwork may be bundled.
- Source ZIP must include the fixed PKHeX.Core source, license, build scripts and required test fixture, but no SDK, build output or secrets.
- Extracted source ZIP must build and test without fetching the Git submodule.
- SHA256SUMS must cover DMG, app ZIP and source ZIP.
- Draft GitHub Release assets must match the local file sizes/digests before publishing.
- Release notes must disclose tested formats, synthetic-data validation, unsupported/experimental features and macOS security limitations.
- Git working tree and remote main must be synchronized at the released commit.

Deferred: Developer ID/notarization, Intel builds, complete real-save and macOS-version coverage, cross-generation transfers, mystery gifts, automatic updating.
