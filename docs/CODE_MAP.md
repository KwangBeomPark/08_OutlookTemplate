# Outlook Template (App08) Code Map

## Core Structure & Entrypoints

- `OutlookTemplate.ahk`: Root entry wrapper that includes `src/OutlookTemplate.ahk`.
- `src/OutlookTemplate.ahk`: The composition root and the **only** file that uses `#Include`.
  It wires the layers together, owns the mutex (`Local\App08_OutlookTemplate`), prepares the
  settings folder, and runs the self-test (`--self-test`). It holds no rules of its own: no
  `A_TrayMenu`, no hotkey definitions, no `Send`, no `Run`.

`src/` has nothing else directly under it. Everything else lives in a layer folder, and the
legacy engine (`Config.ahk`, `MenuBuilder.ahk`, `OutlookForwarder.ahk`, `ActionDispatcher.ahk`,
`ManagerGui.ahk`, `CsvReader.ahk`, `AtomicSettings.ahk`) and the `src/legacy/` v0.5 archive were
removed in stage 6. They are still readable in git history, at the commit before that one.

## The Stack (`docs/ARCHITECTURE.md`)

There is one engine. The `Engine` setting is gone (stage 6); a stale `Engine=` line in an older
`settings.ini` is preserved as an unknown key and ignored. `ui/MenuPresenter.ahk` owns
`Win+Shift+Z` and the tray outright.

- `src/infra/` (L0, no domain knowledge): `AppPaths.ahk` where the settings folder is and what
  the first run copies into it (it canonicalizes the seed path first — measuring an
  un-canonicalized one truncated every copied filename). Seeding is the **only** way the
  folder gets populated: 1.1.0 briefly wired a v0.5 INI importer ahead of it, which read the
  old format wrong and left a config that could not start, so 1.1.1 removed it and two tests
  keep it out, `CsvStore.ahk` encoding/TSV/atomic
  writes/backups, `HtmlClipboard.ahk` the Win32 CF_HTML format,
  `ClipboardService.ahk` clipboard boundary, `WindowDriver.ahk` the single keystroke boundary
  with the never-send guard, `ShellRunner.ahk` the single `Run` boundary (http/https only;
  `RunCommand` refuses without an injected confirmation step; `OpenPath` canonicalizes
  the path first and open it only when it is inside the settings folder and really exists),
  `StartupManager.ahk` the Windows startup shortcut,
  `HttpClient.ahk` the only place this app reaches the network — https only, and it turns
  auto-redirect **off** so the second request to GitHub's storage server goes without the
  `Authorization` header (the updater no longer sends one — the repository is public — but
  the guard stays so a header added later cannot leak to another server),
  `FileHasher.ahk` streaming SHA-256,
  `SignatureVerifier.ahk` asks the OS whether a downloaded installer is signed by the **same
  publisher as the running exe** — no certificate thumbprint is written down anywhere.
- `src/domain/` (L1, no I/O, no GUI, no OS): `Models.ahk` row schemas and `RowMapper`,
  `Catalog.ahk` the immutable snapshot and `BuildComposeDraft` merge rules,
  `ActionRegistry.ahk` the single Validate/Prepare/Execute registry,
  `EditSession.ahk` every settings edit as a pure operation on a working copy — reference
  checks, cascading renames, the Outlook recipient-string parser and undo,
  `HtmlTidy.ahk` body HTML, pure: `Clean` drops only what does nothing in an email (comments,
  `data-` attributes, meta/script tags, CSS variables and app-only style properties) and keeps the
  formatting; `ToText` turns HTML into text with its line breaks (the plain-text alternative and
  the import confirm use it); `Readable` breaks long HTML into lines for display only,
  `TableDiff.ahk` what differs between two configs, in the user's words (order change vs
  content change, lost extra columns, mistakes validation does not block),
  `ReleaseJson.ahk` a strict bounded JSON reader for release metadata (ported from the suite so
  two apps cannot read the same manifest differently),
  `UpdatePlan.ahk` every judgement about updating — version comparison, channel rules, which
  asset is ours, whether a manifest may be trusted, when to check again. It is pure, so the
  whole update decision is tested with strings: no network, no signed build.
- `src/app/` (L2): `SettingsStore.ahk` validated `settings.ini`,
  `Repository.ahk` format
  detection plus the in-memory legacy loader, the `OpenDraft`/`SaveDraft` pair that
  validates before it writes, and `PeekParts`/`BackupHistory`/`PeekBackupParts` which read
  without committing so a change can be shown before it is accepted,
  `UpdateManager.ahk` the order of an update: pick the channel, fetch, then the **one**
  verification chain both channels share — size, SHA-256, then Authenticode. Every boundary is
  injected, so the refusals are tested with fakes. It never writes to `UserSetting` (the last
  check time goes to `%APPDATA%`), and checking never throws: a failed check is a status, not an
  interruption,
  `ComposeAdapter.ahk` the New Outlook keystroke
  sequence, `Wiring.ahk` `BodyLoader` (body file -> draft HTML) and `ComposerBridge`
  (registry's Composer contract -> `ComposeService`).
- `src/ui/` (L3): `MenuPresenter.ahk` the `Win+Shift+Z` state machine and the tray — it is the
  tray's only owner, and the items the old tray had that no screen replaced (open the settings
  folder, the Windows-startup toggle, About) moved here rather than being dropped — since
  1.4.1 About is not its own item but the top of the update window (`ℹ 정보 · 업데이트`),
  `PreviewWindow.ahk` every (level x item) combination with no Outlook involved,
  `ManagerWindow.ahk` the four-tab settings screen — it only renders and dispatches; the
  rules live in `EditSession` and `Repository`, so redrawing it changes no behaviour.
  Its settings tab reads labels and bounds from `SettingsStore.Schema` rather than
  repeating them, and Excel reload and backup restore both go through `TableDiff` before
  anything is adopted,
  `UpdateWindow.ahk` the About & Update screen — app name and version, a usage section in
  generic words (hotkey, each Z press = next menu group, a forward draft is built, nothing
  is sent; no approval wording, INV-08), the user's current menu groups and settings folder,
  then status, [Check now], [Download and install], [Open releases page] and one "check once
  a day" checkbox. The usage text grows with the group names, so its controls are stacked
  from their measured height. Nothing else: since
  1.4.1 there is one public repository to read from, so the source/repository/share/interval
  fields and the token buttons were removed along with `CredentialStore` and the `LocalShare`
  channel ("too much", the owner said).

  > ### Re-wired in 1.4.0 — was frozen from 1.1.4 to 1.3.x
  >
  > From 1.1.4 the tray item only opened the GitHub releases page, so nothing called
  > `ShowUpdateWindow`, and on 2026-11-10 the owner froze the updater until the project
  > had a public repository to download from. 1.4.0 is that repository, so the tray's
  > **[Update...]** opens `UpdateWindow` again (it falls back to the releases page only
  > when the updater failed to start).
  >
  > What came with the re-wiring: the tray label comes from the root
  > (`UpdatePlan.TrayLabel`, the presenter still knows no update state); a one-time
  > "check for new versions?" question (`OfferUpdateCheck`, `UpdateAsked`); an hourly
  > schedule that only goes to the network when 24 hours have passed; the
  > installer runs `/SILENT /NOCANCEL /NORESTART /UPDATE=1` and `setup.iss` relaunches the
  > app; installing waits while the settings window is open (`InstallBlocker`); and an
  > upgrade keeps the user's current autostart choice instead of the first install's.
  >
  > **Treat it as unverified code, not as code that used to work.** It was last exercised
  > against a real release in 1.1.3. The end-to-end check (signed old build -> signed new
  > build, `UserSetting` unchanged, app back up afterwards) belongs to install acceptance.

A settings edit therefore travels: `ManagerWindow` (click) -> `EditSession` (judge, mutate the
working copy) -> `Repository.SaveDraft` (validate, then snapshot the set, then atomic write) ->
`ApplyManagerChanges` in the root (swap the snapshot the menu and preview read). Nothing is
written before the validation passes, and opening the window writes nothing at all.

When the config fails validation at startup there is no longer an older engine to fall back to,
so the root says what is wrong, offers to open the settings screen to repair it, names the
settings folder and the `presets\_snapshots\` folder — and does **not** register the hotkey. Doing nothing beats
sending keystrokes into Outlook from a broken config.

Tests live in `tests/` with one file per module; `tests/test_wiring.ahk` and
`tests/test_entrypoint.ahk` cover the composition. `tests/test_settings_window.ahk` builds the
settings window with `Show(false)` — every control and every row is created and filled, but no
window appears, so layout and data-binding mistakes still fail the build. `scripts/build.ps1`
**discovers** `tests/test_*.ahk` rather than listing them, so a new test file runs in the
release build the moment it exists.

`TestHarness.ahk` sets `#Warn All, StdOut` (with `LocalSameAsGlobal` off) and `build.ps1` fails
on any `==> Warning:` in the output. AHK v2 otherwise shows warnings in a modal dialog, so a
test referencing a class it forgot to `#Include` would stop the build until someone clicked it.

`T.Throws` also refuses to count an unset-variable error as the exception under test. **AHK v2
does not carry a `for`-loop variable into an arrow function** (ordinary locals are captured
fine), so `for bad in [...] T.Throws(() => Thing.Check(bad), "")` threw because `bad` could not
be read — and with an empty expected substring that counted as a pass. Six tests were green
without checking anything, two of them `ShellRunner`'s path-escape and scheme refusals. Copy the
loop variable into a local first, and give `T.Throws` a substring whenever you can.

## Packaging & Scripts

- `installer/setup.iss`: Inno Setup Per-User installer definition with `uninsneveruninstall` for `UserSetting`.
- `scripts/Common.ps1`: Shared helper functions and process invocation.
- `scripts/ReleaseSafety.ps1`: Signature and archive verification assertions.
- `scripts/build.ps1`: Isolated tests, unsigned application compilation and source/hash receipt. Installer packaging belongs to the signing phase.
- `scripts/sign.ps1`: Clean receipt verification, application signing/self-test, signed Inno packaging, exact three-file manifest verification and preservation of previous releases.
- `scripts/release.ps1`: Signing entry point; rejects skipped tests and does not publish.
- `scripts/publish.ps1`: Explicit repository checks, verified draft upload and remote digest checks. Existing releases are preserved.
- `scripts/test_release_safety.ps1`: Failure injection for hashes, source provenance, signed-component metadata and promotion preservation; signatures are mocked.
- `scripts/Manage-UserData.ps1`: Backup, verification, and non-destructive restore engine.
- `templates/default_data/`: Neutral packaged seeds. Installed `data/` is preserved when files already exist; active `UserSetting/` is excluded from Git.

Native signing, installed payload/uninstaller signatures, upgrade cancellation and actual Outlook forwarding are separate manual checks; the scripts never perform them.
