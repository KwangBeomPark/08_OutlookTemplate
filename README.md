*Read this in other languages: [English](README.md), [한국어](README.ko.md), [Polski](README.pl.md)*

# 📧 Outlook Template: Keyboard-First Forward Drafts with Standard To/CC/Body

<p align="center">
  <img src="assets/outlook_template_infographic.svg" width="950" alt="Outlook Template: keyboard-first forward drafts for the new Outlook and Outlook on the web in Edge">
</p>

> **Pre-configured To/CC Recipients · Rich HTML Body Templates · Fast Keyboard-First Drafting**

**Outlook Template** is a Windows desktop tool that helps team members prepare recurring emails, reports, and approval requests in Microsoft Outlook quickly and consistently.

In routine administration, people retype the same recipient lists, forget mandatory CC contacts, and copy-paste standard email bodies. Outlook Template lets you pre-configure To addresses, CC recipients, and rich HTML bodies. With one shortcut (`Win + Shift + Z`) it prepares a forward draft of the selected mail in the **new Outlook**, or in **Outlook on the web in Edge**, with the right recipients and body. **The app never sends mail — you review the draft and press Send.**

> The app's interface is available in **English**, Korean and Polish (see item 8). Button names below are given as they appear in the English interface. Step-by-step installation: [docs/INSTALL.md](docs/INSTALL.md).

## ⚡ Core Features

1. **Keyboard-First Workflow (`Win + Shift + Z`)**:
   - `Win + Shift + Z` (1st press): opens the first-level approval menu.
   - Hold `Win + Shift` and press `Z` again: cycles to the second-level approval menu, and on through any further levels you define.
   - Release the modifiers to show the popup menu, selectable with arrow keys or numbers.
2. **Forward Drafts for the New Outlook and Outlook on the Web in Edge**:
   - Opens Forward on the selected mail and fills the resolved `To` recipients, deduplicated `CC` recipients, and the rich HTML body. Subject and Bcc are left as Outlook made them; send keys are never pressed.
   - In Outlook on the web in Edge the app checks the mail tab and each field as it fills them, and stops if it cannot confirm them. Set the keyboard shortcuts in Outlook on the web to **Outlook** once ([how](docs/INSTALL.md)).
   - Classic Outlook and other browsers are not supported.
3. **Settings Are Edited in the App (tray → ⚙ Edit settings (manager))**:
   - On the **Menu layout** and **Recipient groups** tabs, double-click a cell, change it and press **Apply**. Excel is not required.
   - Everything is validated, and the changed rows and the menus whose recipients change are shown *before* anything is replaced. Wrong cells turn red and nothing is applied until they are fixed.
   - **Share with someone**: **Export settings…** → **Share with someone** puts the menus, group addresses and bodies into one file (`.otset`). The other person picks it with **Import settings…**. An import replaces their whole set; the settings from just before are kept as an automatic backup.
   - **Excel for bulk edits**: **Export settings…** → **Edit in Excel** creates an `.xlsx`; edit it, save and close it, then pick it with **Import settings…**. Cells are pre-formatted as text so `1-2` and leading zeros survive; columns you add are kept; formulas are refused.
   - Rows that **run a program** are imported switched off (unless the same command is already on in this PC's settings).
   - The four tables are replaced together. If that is interrupted, the app finishes the job on the next start before it uses the settings.
   - **Automatic backup & restore** (**Restore earlier menu layout, recipient groups and email bodies**, on the **General** tab): a copy is taken automatically before every change (the last 10 are kept); pick one and see what it reverts before adopting it.
   - **HTML Bodies** are edited in the app too: built-in editor, browser preview, and one-click import of formatting copied from Outlook (or plain text copied from anywhere).
   - **Step-by-step forwarding timing**: the settings window's **General** tab lists the macro in the order it runs (open forward → To → Cc → body → clipboard), one row per step with the key it presses and its own wait time, so you only adjust the step that misbehaves.
4. **Action Types**:
   - `forward`: forward draft with recipients and body.
   - `pastesnippet`: pastes a rich HTML snippet at the cursor.
   - `openurl`: opens an http/https link.
   - `runcommand`: runs a local command — it shows the command and asks every time. Such a row can be created, and its command changed, only through Excel.
5. **Persistent User Data (`UserSetting`)**:
   - Settings live in `%LOCALAPPDATA%\Programs\OutlookTemplate\UserSetting`: the four tables the app reads (`*_current.tsv`), HTML bodies, and `settings.ini`.
   - They are never deleted by upgrades or uninstallation (`uninsneveruninstall`).
6. **Safe Writes**:
   - Sibling temporary files + `FlushFileBuffers` + atomic Windows API replacement prevent half-written files.
   - A fresh install starts with **one** example menu row. Its address is empty, and the settings window opens on that cell. If a colleague gave you a settings file (`.otset`), you can import it instead of typing an address.
7. **Opt-In Automatic Updates (off by default)**:
   - Updates come from this repository's GitHub releases. It is public, so there is no token and nothing to configure. A downloaded installer is checked for size, SHA-256 and Authenticode, in that order, and is not installed if any of them fails.
   - The downloaded installer must be signed by the **same publisher as the running app**. The app stores no certificate thumbprint; a publisher change stops automatic updates until a release is installed by hand.
   - Checking is quiet and deferred; installing is always your choice. `UserSetting` is never written to by an update.
   - The tray menu's **ℹ About · Updates** window shows the version, how to use the hotkey, which menu group each Z press opens in your settings, and the settings folder; below that, the update status, **Check now**, **Download and install**, **Open releases page**, and one checkbox: **Check automatically once a day**. Check now works even when the daily check is off.
   - Once the first menu has an address, the next start asks once whether to check for new versions (it never asks again, whatever the answer). When a new version exists only the tray label changes; no window pops up.
   - Installing closes the app, runs the installer with a progress bar only, and **starts the app again** afterwards. If the settings window is open you are asked to close it first. An update leaves your autostart setting as it was.
8. **Display language: English, Korean, Polish**:
   - Settings window → **General** tab → **Language** → *Automatic (Windows)*, 한국어, English or Polski → **Save settings**. The app asks whether to restart; the new language shows after the restart.
   - On a first install the language chosen in the installer becomes the app's language. An upgrade keeps your current setting.
   - A few rare technical messages show in **English** in the Polish interface.
   - Not translated: sheet and column names in the Excel file, stored action names (`forward` etc.), input speeds (Fast · Balanced · Safe · Custom) and key names (`Ctrl + F`).

---

## 🚀 Installation & Distribution

**Outlook Template** is distributed as a **standard per-user Windows installer (`App08_OutlookTemplate-Setup_vX.Y.Z.exe`)**, requiring no administrator privileges (UAC elevation).

- **Official Release Installer**: `App08_OutlookTemplate-Setup_v<version>.exe`, available on the [Releases](https://github.com/KwangBeomPark/08_OutlookTemplate/releases) tab along with `build-manifest.json` and `SHA256SUMS.txt`. The installer and the app are code-signed.
- **Zero-Admin Installation**: installs to `%LOCALAPPDATA%\Programs\OutlookTemplate` with a Start menu shortcut (a desktop shortcut is optional).
- **Data Protection**: your settings, bodies and automatic backups are preserved during updates.
- **Step-by-step guide**: [docs/INSTALL.md](docs/INSTALL.md) — download, language, first setup, changing the language, updates and uninstalling.

---

## 🛠️ Build & Test Pipeline

To publish a new version, commit the reviewed changes and the matching file in
`docs/release-notes` on `main`. On Windows, open SimplySign and use the existing
Git or GitHub CLI login. From the repository root, run:

```powershell
.\scripts\release.ps1 -Publish
```

This command runs the build and tests, signs and verifies the installer, pushes
the exact commit to `origin/main`, then uploads and verifies the GitHub release.
If interrupted, run the same command to reuse a verified installer or resume a
matching draft. An already published version requires a new version number.

The individual commands are also available:

```powershell
# 1. Static quality & contract checks
powershell -NoProfile -File scripts/static-check.ps1

# 2. Run all tests in an isolated copy and compile an unsigned build
powershell -NoProfile -File scripts/build.ps1

# 3. Sign, self-test the signed app, and package the installer
#    (needs the maintainer's code-signing certificate)
powershell -NoProfile -File scripts/release.ps1

# 4. Publish a verified draft release to GitHub (never pushes; -Publish makes it public)
powershell -NoProfile -File scripts/publish.ps1

# User data backup & non-destructive restore test
powershell -NoProfile -File scripts/test_user_data_backup.ps1
```

---

## 📄 License

This project is licensed under the [MIT License](LICENSE).
