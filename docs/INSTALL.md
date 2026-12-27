*Read this in other languages: [English](INSTALL.md), [한국어](INSTALL.ko.md), [Polski](INSTALL.pl.md)*

# Installing Outlook Template

Outlook Template fills a **forward draft** in the new Outlook for Windows, or in Outlook on the web in
Microsoft Edge — recipients, CC and the email body — from a menu you open with `Win + Shift + Z`. It never
presses Send.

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

Forwarding needs the **new Outlook** for Windows or **Outlook on the web in Microsoft Edge** (classic Outlook
and other browsers are not supported). **Excel is not required** — you need desktop Excel only if
you export the settings to an Excel file to edit them there.

The app installs to `%LOCALAPPDATA%\Programs\OutlookTemplate`. Your settings are in the `UserSetting`
folder there.

## 3. First start — enter one address, or pick a settings file you received

If you use Outlook on the web, do the one-time step in **Use it with Outlook on the web in Edge** below first.

### Start with one address

1. The settings window opens by itself, with the **To addresses** cell of the one example menu
   (**Forward › Default**) ready for typing.
2. Type the recipient's email address and press Enter.
3. Press **Apply**. The app shows what will change — press **Yes, apply**.
4. Try it: select a mail in Outlook, press `Win + Shift + Z` → **Forward › Default**. Check the
   draft before you send.

You may close the window without typing anything; it opens again at each start until the address is there.
Once the address is there, the next start asks **once** whether to check for new versions every day. You can change it later in
**ℹ About · Updates**.

### Start with a settings file you received (`.otset`)

If a colleague gave you a settings file, you do not need to type an address.

1. In the settings window that opened by itself, **leave the address cell empty**, press **Import settings…** at the
   bottom and choose the file. Only use a file from someone you know. (If you have already typed an address, the app
   first asks whether to discard that edit.)
2. The app shows what will change. Check it and press **Yes, apply**. Menus, group addresses and bodies come in together.
3. Try it: when the closing message names a forward menu and how many times to press `Z`, select a mail in Outlook and
   do just that. If it names none, first read in the message whether the settings took effect, then check
   on the **Menu layout** tab that a menu is ready to forward. Check the draft before you send.

### Use it with Outlook on the web in Edge

Once, in Outlook on the web, open **Settings (gear) → General → Accessibility** and set the keyboard shortcuts
to **Outlook**. With another style the forward draft does not open.

- Select the mail in the message list, then press `Win + Shift + Z`. If a draft is already open on the page, close it first.
- For a menu with CC, the forward draft must **show the Cc field**. The app looks for Cc after it has filled To, so if it
  cannot find the field it stops, tells you, and leaves a draft with only the To recipients.
- While the draft is being filled, do not switch to another tab or window, and leave the keyboard alone. If the app
  cannot confirm the same draft and the field it expects, it stops.
- It works when Outlook on the web is displayed in English, Korean or Polish.

## 4. Set up your menus, recipients and bodies

Right-click the tray icon → **⚙ Edit settings (manager)**.

- **Menu layout** tab: double-click a cell to edit it. **Add** adds a row; **Add level** adds the menu for
  pressing `Z` two or three times.
- **Recipient groups** tab: if several menus go to the same people, put them in a group. When someone
  changes, you edit it here once.
- **Email bodies** tab: create one with **Add body**, press **Apply** on the **Menu layout** tab, then fill it in
  (you can copy formatted text from Outlook and import it).
- Edits take effect only after you press **Apply**. The settings from just before are backed up
  automatically (restore them on the **General** tab).

### Use someone else's settings, or give them yours

- **To give**: **Export settings…** → **Share with someone** creates one file (`.otset`). It contains
  email addresses and the text of the bodies, so give it only to people who may see them.
- **To receive**: **Import settings…** → choose the file. The app shows what will change and asks. With
  **Yes, apply**, your current settings are replaced **as a whole** by the ones in the file. Rows that run a program
  come in switched off (unless the same command is already on and usable in your current menu). The display language and the forwarding speed stay as they are.

### Change many rows at once in Excel

**Export settings…** → **Edit in Excel** → edit, **save and close Excel** → choose that file with
**Import settings…**. If something is wrong, nothing changes and the message names the sheet and row.

## 5. Change the display language

Settings window → **General** tab → **Language** → choose *Automatic (Windows)*, 한국어, English or
Polski → **Save settings**. The app asks whether to restart now; the new language shows after the restart.

Some rare technical messages are only in Korean and English. In the Polish interface they appear in **English**.

## 6. Updates

Tray → **ℹ About · Updates** → **Check now** / **Download and install**. (Once a new version has been
found, that tray item reads **⬆ Install new version v…** instead.) The installer is checked (size,
SHA-256, signature) before it runs; the app closes and starts again by itself. Your `UserSetting` folder
is never changed by an update.

**Coming from 1.5.2 or earlier**: your settings stay as they are, and you now edit them in the settings window.
The app no longer uses `AppSetting.xlsx`, but it does not delete it either. If you saved changes in that file
and had not imported them yet, choose it once with **Import settings…**.

## 7. Uninstall

Windows **Settings → Apps → Installed apps → Outlook Template → Uninstall**. The `UserSetting` folder is
**kept**: installing again **into the same folder** finds your settings again — including their display
language, which then wins over the setup language. Delete that folder yourself if you want them gone.

## Troubleshooting

| What you see | What to do |
|---|---|
| Nothing happens on `Win + Shift + Z` | Check the tray icon is there. If the settings have an error, the app does not register the hotkey: it says what is wrong and offers to open the settings window. |
| The draft is filled in the wrong field | Settings → **General**: raise the waits of the step that misbehaves, or switch the input speed to *Safe*. |
| In Outlook on the web in Edge, no draft opens | Check that the keyboard shortcuts in Outlook on the web are set to **Outlook** (step 3), and that a mail is selected in the message list. |
| In Outlook on the web in Edge, it stops part-way | The message names the step. Check that the draft on the page is the forward draft the app just opened, close only that one and try again. If drafts open slowly: Settings → **General** → set **Input speed** to *Custom*, enter more than 3500 for **Window open** in **① Open forward window**, and press **Save settings**. |
| It keeps stopping at the same place | Press **Copy diagnostics** in the message and paste the text when you report the problem. It holds details such as where it stopped, the keys pressed, how long it waited, the kind of window and the versions — no mail addresses, subject or body. |
| “still in use or cannot be replaced” during setup | Exit the app from the tray (**× Exit**) and run the installer again. |
| A menu does not forward because a group needs an address | Its group has no address yet. Press the button in the message, or add the address on the **Recipient groups** tab and press **Apply**. |
| The interface is in the wrong language | Change it in step 5. A first install uses the setup language; an upgrade keeps your current setting. |
