*Read this in other languages: [English](INSTALL.md), [한국어](INSTALL.ko.md), [Polski](INSTALL.pl.md)*

# Installing Outlook Template

Outlook Template fills a **forward draft** in the new Outlook for Windows — recipients, CC and the
email body — from a menu you open with `Win + Shift + Z`. It never presses Send.

## 1. Download

1. Open the [Releases](https://github.com/KwangBeomPark/08_OutlookTemplate/releases) page.
2. Under the newest release, download `App08_OutlookTemplate-Setup_v<version>.exe`.

The installer and the app are code-signed. No administrator rights are needed.

## 2. Install

1. Run the downloaded file.
2. **Choose the setup language**: 한국어, English or Polski. It starts on your Windows language — English if
   Windows uses another language; when upgrading, the language you used last time.
   On a first install this is also the **app's display language**. You can change it later (step 5).
3. Choose the options:
   - **Create a desktop shortcut** (off by default).
   - **Run at Windows startup** — only decides the first install; later you switch it from the tray menu.
4. Finish. With **Launch Outlook Template** ticked (the default) the app starts and sits in the
   **notification area (tray)**; otherwise start it from the Start menu.

You also need the **desktop Excel** (Microsoft 365 / Office) to edit the settings workbook, and the
**new Outlook** for Windows to forward with it.

The app installs to `%LOCALAPPDATA%\Programs\OutlookTemplate`. Your settings are in the `UserSetting`
folder there.

## 3. First start

- The app asks **once** whether to check for new versions every day. Either answer is fine; you can
  change it later in **ℹ About · Updates**.
- The settings start with **example data** (`@corp.example` addresses). Replace them with your own before
  you forward real mail (step 4).

## 4. Set up your menus, recipients and bodies

1. Right-click the tray icon → **⚙ Edit settings (manager)**.
2. Press **Edit in Excel**. The first time, the app asks whether to create the workbook — answer **Yes**.
   The workbook `AppSetting.xlsx` opens: menu layout, recipient groups, email bodies.
3. Edit, **save and close Excel**, then press **Import from Excel**. The app shows what will change and
   asks before it adopts anything. If something is wrong, nothing changes and the message says what — for a
   wrong cell, the sheet and row.
4. Write the email bodies on the **Email bodies** tab (or copy formatted text from Outlook and import it).
5. Try it: select a mail in Outlook, press `Win + Shift + Z`, pick a menu item. Check the draft before you send.

## 5. Change the display language

Settings window → **General** tab → **Language** → choose *Automatic (Windows)*, 한국어, English or
Polski → **Save settings**. The app asks whether to restart now; the new language shows after the restart.

Some rare technical messages are only in Korean and English. In the Polish interface they appear in **English**.

## 6. Updates

Tray → **ℹ About · Updates** → **Check now** / **Download and install**. (Once a new version has been
found, that tray item reads **⬆ Install new version v…** instead.) The installer is checked (size,
SHA-256, signature) before it runs; the app closes and starts again by itself. Your `UserSetting` folder
is never changed by an update.

## 7. Uninstall

Windows **Settings → Apps → Installed apps → Outlook Template → Uninstall**. The `UserSetting` folder is
**kept**: installing again **into the same folder** finds your settings again — including their display
language, which then wins over the setup language. Delete that folder yourself if you want them gone.

## Troubleshooting

| What you see | What to do |
|---|---|
| Nothing happens on `Win + Shift + Z` | Check the tray icon is there. If the settings have an error, the app does not register the hotkey: it says what is wrong and offers to open the settings window. |
| The draft is filled in the wrong field | Settings → **General**: raise the waits of the step that misbehaves, or switch the input speed to *Safe*. |
| “still in use or cannot be replaced” during setup | Exit the app from the tray (**× Exit**) and run the installer again. |
| The interface is in the wrong language | Change it in step 5. A first install uses the setup language; an upgrade keeps your current setting. |
