*Read this in other languages: [English](README.md), [한국어](README.ko.md), [Polski](README.pl.md)*

# 📧 Outlook Template: Fast Email Dispatch & Standardized To/CC/Body Workflow Suite

<p align="center">
  <img src="assets/outlook_template_infographic.svg" width="950" alt="Outlook Template Keyboard-First Email Approval and Workflow Engine">
</p>

> **Pre-configured To/CC Recipients · Rich HTML Body Templates · Fast Keyboard-First Execution**

**Outlook Template** is a practical Windows desktop tool designed to help team members draft recurring emails, reports, and approval requests in Microsoft Outlook quickly and consistently.

In routine administration, workers repeatedly type the same recipient lists, forget mandatory CC contacts, and copy-paste standard email bodies. Outlook Template allows users to pre-configure frequently used To addresses, CC recipients, and rich HTML body templates. With a simple shortcut (Win + Shift + Z), both authors and team members can compose accurate, standardized messages instantly across New Outlook and classic Outlook without missing key recipients.

## ⚡ Core Features

1. **Keyboard-First Workflow (`Win + Shift + Z`)**:
   - `Win + Shift + Z` (1st press): Instantly opens the first-level approval menu.
   - Hold `Win + Shift` and press `Z` again: Cycles to the second-level approval menu, and on through any further steps you define.
   - Release modifiers to display the native popup menu, selectable via arrow keys or numbers.
2. **One-Click Automated Forwarding (New Outlook Optimized)**:
   - Automatically populates resolved `To` recipients, deduplicated `CC` recipients, and rich HTML approval bodies into the active Outlook draft window.
3. **Non-Technical Team Settings Manager (`ManagerWindow`)**:
   - Four tabs—approval menus, recipient groups, HTML bodies, and per-PC settings—with full undo. Nothing is written to disk until you press Save, and nothing at all is written if validation fails.
   - **Safe Excel Round-Trip**: Edit the tables in Excel, save, and reload. Every row that will change is shown *before* it is adopted, including reordering, hand-added columns Excel dropped, and the leading apostrophe Excel sometimes inserts.
   - **Backup History**: Pick an earlier version from a list and see exactly what it reverts before adopting it. A slot missing any of the four tables is refused rather than half-restored.
   - **HTML Bodies**: Built-in editor, browser preview, and one-click capture of formatting copied from an Outlook draft.
   - **Tab-Move Test**: Fills a draft with findable markers so you can tell the app how many Tab presses your Outlook layout actually needs, instead of guessing.
4. **Flexible Action Types**:
   - `Forward`: Automated email preparation and recipient dispatching.
   - `PasteSnippet`: Rich HTML template pasting.
   - `OpenUrl`: Web/portal workflow link launching.
   - `RunCommand`: Custom command/script execution.
5. **Persistent User Data (`UserSetting`)**:
   - All active CSV configuration is preserved in `%LOCALAPPDATA%\Programs\OutlookTemplate\UserSetting`.
   - Data is never deleted during upgrades or uninstallation (`uninsneveruninstall`).
6. **Atomic Settings Persistence**:
   - Sibling temporary files + `FlushFileBuffers` + atomic Windows API replacement prevent file corruption.
   - An empty settings folder is always filled from the packaged defaults. Nothing else writes it: 1.1.0 briefly shipped a v0.5 INI importer that ran ahead of seeding, read the old format wrong, and left a configuration the app refused to start on — 1.1.1 removed it.
7. **Opt-In Automatic Updates (off by default)**:
   - Two channels, one updater: GitHub releases (`GitHub`, no token needed for a public repository) or a folder on a company share (`LocalShare`). The verification chain—size, SHA-256, then Authenticode—is identical for both. Updates are off until you turn them on.
   - The downloaded installer must be signed by the **same publisher as the running app**. No certificate thumbprint is stored in the source, and a publisher change stops automatic updates until a release is installed by hand.
   - A read-only token is only needed if you point the updater at a private repository. It is kept in Windows Credential Manager only: never in the source, the executable, the settings file, or a release asset.
   - Checking is quiet and deferred; installing is always the user's choice. `UserSetting` is never written to by an update.

---

## 🚀 Installation & Distribution

**Outlook Template** is distributed as a **standard per-user Windows installer (`App08_OutlookTemplate_Setup_vX.Y.Z.exe`)**, requiring NO administrator privileges (UAC elevation).

- **Official Release Installer**: `App08_OutlookTemplate_Setup_v<version>.exe` (available on the [Releases](https://github.com/KwangBeomPark/08_OutlookTemplate/releases) tab along with `build-manifest.json` and `SHA256SUMS.txt`).
- **Zero-Admin Installation**: Installs to `%LOCALAPPDATA%\Programs\OutlookTemplate` with desktop and start menu shortcuts.
- **Data Protection**: Existing user templates and approval addresses are strictly preserved during updates.

---

## 🛠️ Build & Test Pipeline

```powershell
# 1. Static quality & syntax checks
powershell -NoProfile -File scripts/static-check.ps1

# 2. Build binaries & Inno Setup installer
powershell -NoProfile -File scripts/build.ps1

# 3. Authenticode code signing & official staging (Requires SimplySign session)
powershell -NoProfile -File scripts/sign.ps1

# 4. One-click automated release
powershell -NoProfile -File scripts/release.ps1

# 5. User data backup & non-destructive restore test
powershell -NoProfile -File scripts/test_user_data_backup.ps1
```

---

## 📄 License

This project is licensed under the [MIT License](LICENSE).
