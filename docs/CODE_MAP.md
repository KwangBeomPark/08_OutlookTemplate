# Outlook Template (App08) Code Map

## Core Structure & Entrypoints

- `OutlookTemplate.ahk`: Root entry wrapper that includes `src/OutlookTemplate.ahk`.
- `src/OutlookTemplate.ahk`: The composition root and the **only** file that uses `#Include`.
  It wires the layers together, owns the mutex (`Local\App08_OutlookTemplate`), prepares the
  settings folder, and runs the self-test (`--self-test`). It holds no rules of its own: no
  `A_TrayMenu`, no hotkey definitions, no `Send`, no `Run`.

`src/` has nothing else directly under it. Everything else lives in a layer folder. The old engine
files and the `src/legacy/` archive were removed; they are still in git history (see CHANGELOG).

## The Stack (`docs/ARCHITECTURE.md`)

There is one engine. A stale `Engine=` line in an older `settings.ini` is kept as an unknown key
and ignored. `ui/MenuPresenter.ahk` owns `Win+Shift+Z` and the tray outright.

- `src/infra/` (L0, no domain knowledge): `AppPaths.ahk` where the settings folder is and what
  the first run copies into it (it canonicalizes the seed path first — measuring an
  un-canonicalized one truncated every copied filename). Seeding only makes the
  first example set; after that the folder changes through the settings window (menu apply, `.otset` or `.xlsx`
  import, backup restore). There is no importer for the old formats, and two tests keep it out.
  `CsvStore.ahk` encoding/TSV/atomic writes/backups, `HtmlClipboard.ahk` the Win32 CF_HTML format,
  `ClipboardService.ahk` clipboard boundary, `WindowDriver.ahk` the single keystroke boundary
  with the never-send guard; it also reads the mail page and its fields in Edge through UI Automation,
  `ExcelBridge.ahk` the only file that talks to Excel (COM), `ShellRunner.ahk` the single `Run` boundary (http/https only;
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
  `ActionRegistry.ahk` the single Validate/Prepare/Execute registry, plus the action names and
  the rules for which actions use recipients and bodies,
  `EditSession.ahk` read-only queries for the settings screen (which rows
  sit at a level, where a body is used). It changes nothing; `MenuDraft` is the editor,
  `GroupDraft.ahk` the group table inside that editing copy: addresses, new groups, wrong addresses,
  `MenuDraft.ahk` the editing copy of the menu, level and body tables: cell edits, adding, moving,
  copying and renaming rows, what changed since it was made, and which cells are wrong,
  `MenuTableView.ahk` what each menu-table row shows (texts, unused cells, repeated level 1,
  changed and wrong cells) and the one column order; colours and widths belong to the window,
  `FirstSetup.ahk` whether the installed example row is still untouched. These are the pure
  part of the in-app menu editor (`docs/design/menu-editor.md`); the settings window draws them,
  `HtmlTidy.ahk` body HTML, pure: `Clean` drops only what does nothing in an email (comments,
  `data-` attributes, meta/script tags, CSS variables and app-only style properties) and keeps the
  formatting; `ToText` turns HTML into text with its line breaks (the plain-text alternative and
  the import confirm use it); `FromText` turns plain clipboard text into a body document (escapes,
  paragraphs, `<br>`) and `EmptyDocument` is the blank file an import can create and
  `IsEmptyDocument` recognises it, so an untouched blank file counts as "no body";
  `Readable` breaks long HTML into lines for display only,
  `TableDiff.ahk` what differs between two configs, in the user's words (order change vs
  content change, lost extra columns, mistakes validation does not block); `RecipientDiff` lists
  the menus whose real recipients change, person by person, and `FirstSendable` names the menu
  that can forward first when none could before,
  `WorkbookSchema.ahk` the sheets and columns of the Excel copy (names only, no Excel),
  `RecipientMigration.ahk` moves addresses out of the group cells of an old (two recipient
  columns, up to 1.5.0) menu table and proves the recipients stay the same,
  `ReleaseJson.ahk` a strict bounded JSON reader for release metadata (ported from the suite so
  two apps cannot read the same manifest differently),
  `UpdatePlan.ahk` every judgement about updating — version comparison, the channel values
  (`Off`, `GitHub`) and their old-name aliases (defined only here), which
  asset is ours, whether a manifest may be trusted, when to check again. It is pure, so the
  whole update decision is tested with strings: no network, no signed build,
  `I18n.ahk` UI-language lookup (ko / en / pl), pure and stateless: `I18n` resolves the setting
  (`auto|ko|en|pl`, `auto` = a pure function of the Windows LANGID) and looks a key up with
  `{1}` `{2}` placeholders; a missing key shows as `[[key]]`, a missing translation falls back
  to en, then ko. `Lang` is the small instance the root builds once and passes to windows
  (`Lang("pl").Tr(key, args*)`) — there is no mutable "current language". The function is `Tr`,
  never `T` (AHK v2 is case-insensitive and `T` is the test tool),
  `StringsCore.ahk` the string table for the tray menu and the About/Update window: one row per
  key, `[key, ko, en, pl]`. Later phases add one file per area (`I18n.Sources` lists them):
  `StringsSettings.ahk` (settings window, `settings.*`, split into parts because one AHK array
  literal has a length limit) and `StringsPreview.ahk` (preview window, `prev.*`), and the P2
  tables for everything else: `StringsRoot` (`root.*`: startup, menu, compose), `StringsWorkbook`
  (`wb.*`: Excel, restore), `StringsData` (`data.*`: settings folder, publish, checks) and
  `StringsDomain` (`dom.*`: validation, diff, update, OS boundaries). The P2 tables set
  `EnglishDefault := true`: their Polish column may be empty and then **English** shows - rare,
  technical text falls back to English, never to Korean.
  Errors a user can see are thrown as `I18n.Err(key, args*)`: `.Message` stays Korean (logs and old
  callers), `MsgKey`/`MsgArgs` let a screen show it with `Lang.ErrText(err)` - screens never show
  `err.Message` directly. Functions that return user-visible text take an optional `useLang`.
  `tests/test_i18n.ahk` checks every key has ko and en (pl too outside the P2 tables), no Hangul in
  en/pl, the `{n}` sets agree, keys are unique and each P2 table keeps its prefix.
  `scripts/static-check.ps1` fails on any Hangul string literal in `src/` outside `Strings*.ahk`;
  text that must stay Korean (stored values, workbook content, the schema's own labels, the backup
  README marker) is marked `; i18n-keep` or wrapped in `; i18n-keep-begin` / `; i18n-keep-end`.
  `scripts/test_hangul_check.ps1` pins the scanner's cases.
- `src/app/` (L2): `SettingsStore.ahk` validated `settings.ini` (`Language` is read early by
  `PeekLanguage`, before any dialog can appear),
  `Repository.ahk` the four-table reader (format check; `Reload` validates before it commits,
  `Load` does not - its caller validates: the root before it turns the engine on, so a broken
  config can still be opened in the settings screen to repair it; `Parts` and `OpenDraft` give the settings screen its copy; `WriteParts` is the only
  table writer, and it is handed to `SettingsPublisher` as the stage step; `.csv` is not read),
  `SettingsPublisher.ahk` writes the four tables together and recovers after an interruption
  (`pending.tsv` / `applied.tsv`), `WorkbookService.ahk` create and read an Excel copy, `PackageService.ahk` the `.otset` share file,
  `CandidateCheck.ahk` and `SnapshotRestore.ahk` (checks before anything is adopted),
  `SettingsSnapshots.ahk` the automatic backup taken right before anything on disk is overwritten
  (a complete set or `Ok: false`; a file that must stay out of the set but cannot be removed is a
  failure too),
  `SettingsChanges.ahk` the order of a settings change — publish (pending -> replace -> applied ->
  cleanup) and backup restore (plan, then publish); no screen of its own, it returns result
  objects the window turns into questions and messages,
  `UpdateManager.ahk` the order of an update: fetch, then the **one**
  verification chain — size, SHA-256, then Authenticode. Every boundary is
  injected, so the refusals are tested with fakes. It never writes to `UserSetting` (the last
  check time goes to `%APPDATA%`), and checking never throws: a failed check is a status, not an
  interruption,
  `ComposeAdapter.ahk` the keystroke sequence: `NewOutlookAdapter` (counts Tabs, cannot see the fields)
  and `EdgeOutlookAdapter` for Outlook on the web in Edge (confirms the draft and each field, stops if it cannot); every stop carries its own name (`StopError`)
  and `ComposeTrace` turns it into the text behind the copy-diagnostics button (no addresses, subject or body), `Wiring.ahk` `BodyLoader` (body file -> draft HTML) and `ComposerBridge`
  (registry's Composer contract -> `ComposeService`).
- `src/ui/` (L3): `MenuPresenter.ahk` the `Win+Shift+Z` state machine and the tray — it is the
  tray's only owner, and the items the old tray had that no screen replaced (open the settings
  folder, the Windows-startup toggle, About) moved here rather than being dropped. About is not
  its own item but the top of the update window (`ℹ 정보 · 업데이트`),
  `AskDialog.ahk` the one way to ask a question: buttons in the app's language (a MsgBox's
  [Yes]/[No] follow the Windows language), every visible window of the app locked while it is open,
  long text in a scrolling box; it also holds the settings window's three large dialogs
  (`LongConfirm`, `ReadOnly`, `Pick`), each taking its button text from the caller;
  `scripts/static-check.ps1` refuses a `"YesNo` MsgBox anywhere,
  `PreviewWindow.ahk` the preview by level, one row per combination (rows are not multiplied by
  levels, DEC-10), with no Outlook involved,
  `ListDraw.ahk` the custom-draw offsets the menu table and the preview share,
  `MenuTable.ahk` the editable menu table (paints `MenuTableView`, hands input to `MenuDraft`; keys
  come from this window's messages, not global hotkeys), `GroupTable.ahk` the same table
  with the address columns, `MenuDialogs.ahk` the two small dialogs,
  `SettingsWindow.ahk` the four-tab settings screen — it only renders and dispatches; the
  rules live in `Repository`, `CandidateCheck` and `SettingsPublisher`, so redrawing it changes no behaviour.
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
  fields and the token buttons are not there.

  > **Update path.** The tray's **ℹ About · Updates** opens `UpdateWindow`,
  > which falls back to the releases page only when the updater failed to start. The tray label
  > comes from the root (`UpdatePlan.TrayLabel`); the one-time question is `OfferUpdateCheck`;
  > the hourly schedule (`RunUpdateCheck`) only goes to the network after 24 hours;
  > `InstallBlocker` holds the install while the settings window is open. Tests use fakes, so the
  > end-to-end check (signed old build -> signed new build, `UserSetting` unchanged, app back up
  > afterwards) is done by hand as part of install acceptance.

A settings change therefore travels: `SettingsWindow` (the menu table's `[적용]`, `[설정 가져오기…]`
or a backup restore) -> `SettingsChanges.PlanMenuEdit` / `PlanImport` (from `PackageService` or `WorkbookService`) /
`SnapshotRestore.Plan` -> `CandidateCheck` -> `TableDiff` (the
user confirms) -> `SettingsPublisher.Publish` (the four tables and bodies together, with
pending/applied records) -> `ApplyManagerChanges` in the root through `OnApplied` (swap the
snapshot the menu and preview read). Nothing is written before the validation passes, and
opening the window writes nothing at all.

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
- `scripts/release.ps1` signs and verifies the Windows installer. With `-Publish`, it also pushes the verified source commit and calls the publisher. A retry reuses a matching signed installer or resumes its draft.
- `scripts/publish.ps1`: Explicit repository checks, verified draft upload and remote digest checks. Existing releases are preserved.
- `scripts/test_release_safety.ps1`: Failure injection for hashes, source provenance, signed-component metadata and promotion preservation; signatures are mocked.
- `scripts/static-check.ps1`: Script syntax, line endings, mail domains in tracked files, version agreement, removed button names in the user guides, and the string rules above.
- `scripts/Verify-UpdateInstaller.ps1`: Authenticode check of a downloaded update (same publisher as the running app). `SignatureVerifier.ahk` embeds it in the compiled app.
- `scripts/Manage-UserData.ps1`: Backup, verification, and non-destructive restore engine (`user-data-profile.json` names the app and its folder).
- `scripts/test_user_data_backup.ps1`, `scripts/test_native_timeout.ps1`: Checks for the backup engine and for the per-test time limit. `build.ps1` runs them with the other `scripts/test_*.ps1`.
- `templates/default_data/` (plus `_ko`, `_pl`): one-row first-run seeds without addresses; the installer lays down the one for the chosen language. The larger example lives in `tests/fixtures/full_example/`. Installed `data/` is preserved when files already exist; active `UserSetting/` is excluded from Git.

Certum approval, installed payload and uninstaller signatures, upgrade cancellation, and live Outlook forwarding are checked in the interactive Windows session.
