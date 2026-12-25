#Requires AutoHotkey v2.0

; ==============================================================================
; domain/StringsSettings.ahk - 화면 글자 표 (Settings). 키 -> [ko, en, pl]
;
; 계층: L1 도메인. 순수 자료. 조회는 I18n 이 한다 (I18n.Sources 에 이 클래스가 있다).
;
; - SettingsWindow(설정 창) 안에 적혀 있던 글자다. 키 이름은 settings.* 다.
; - 이 표에 넣지 않는 것: 전달 키 이름(Ctrl + F), 프리셋 값(Fast/Balanced/Safe/Custom),
;   Tab · ms · ⏱ 같은 키/단위 글자 - 저장되거나 비교되거나 되읽히는 값이다.
;   app/domain 코드가 만든 글(검증 · 거절 문구, 스키마 라벨, 동작 이름)은 다음 단계(P2)다.
; - {1} {2} 는 자리 표시자다. 버튼 이름을 안내문에 넣을 때는 이름을 따로 적지 않고
;   {n} 으로 받는다 - 버튼 글자를 고치면 안내문이 따라온다.
; - 폴란드어는 복수형을 피한다: 숫자는 콜론 뒤에 둔다 ("Pliki: 5").
; - 고정 너비 버튼 글자는 짧은 동사로 쓴다 (tests/test_settings_window.ahk 가 글자 폭을 잰다).
; ==============================================================================

class StringsSettings {
    static Part1 := [
        ; --- 공통 글자 ---
        ["settings.sepText"
            , "── 구분선 ──"
            , "── Separator ──"
            , "── Separator ──"],
        ["settings.markOff"
            , "꺼짐"
            , "Off"
            , "Wył."],
        ["settings.markOn"
            , "켜짐"
            , "On"
            , "Wł."],
        ["settings.noDataDir"
            , "설정 폴더를 알 수 없습니다."
            , "The settings folder is unknown."
            , "Folder ustawień jest nieznany."],
        ["settings.noDataDirFound"
            , "설정 폴더를 찾을 수 없습니다."
            , "The settings folder was not found."
            , "Nie znaleziono folderu ustawień."],
        ["settings.windowTitle"
            , "Outlook Template 설정"
            , "Outlook Template Settings"
            , "Ustawienia Outlook Template"],
        ["settings.openReadFailed"
            , "설정을 읽지 못해 설정 화면을 열 수 없습니다.`n`n{1}"
            , "The settings could not be read, so the settings window cannot be opened.`n`n{1}"
            , "Nie udało się wczytać ustawień, więc nie można otworzyć okna ustawień.`n`n{1}"],

        ; --- 탭 이름 (앞뒤 공백은 탭 폭을 위한 여백이다) ---
        ["settings.tabMenus"
            , "  메뉴 구성  "
            , "  Menu layout  "
            , "  Układ menu  "],
        ["settings.tabGroups"
            , "  수신자 그룹  "
            , "  Recipient groups  "
            , "  Grupy odbiorców  "],
        ["settings.tabBodies"
            , "  이메일 본문  "
            , "  Email bodies  "
            , "  Treści e-maili  "],
        ["settings.tabGeneral"
            , "  일반  "
            , "  General  "
            , "  Ogólne  "],

        ; --- 아래 줄 버튼 ---
        ["settings.btnExport"
            , "설정 내보내기…"
            , "Export settings…"
            , "Eksport ustawień…"],
        ["settings.btnImport"
            , "설정 가져오기…"
            , "Import settings…"
            , "Import ustawień…"],
        ["settings.btnValidate"
            , "검증"
            , "Validate"
            , "Sprawdź"],

        ; --- 탭 1: 메뉴 구성 ---
        ["settings.levelPicker"
            , "누름 횟수:"
            , "Key presses:"
            , "Liczba naciśnięć:"],
        ["settings.colNo"
            , "순서"
            , "No."
            , "Lp."],
        ["settings.colLevel1"
            , "1단 메뉴"
            , "Menu level 1"
            , "Menu poziom 1"],
        ["settings.colLevel2"
            , "2단 메뉴"
            , "Menu level 2"
            , "Menu poziom 2"],
        ["settings.colAction"
            , "동작"
            , "Action"
            , "Akcja"],
        ["settings.levelLabel"
            , "{1}번 누름 - {2}"
            , "Presses: {1} - {2}"
            , "Naciśnięcia: {1} - {2}"],
        ["settings.levelUnreg"
            , "{1}번 누름 - (단계가 등록되지 않았습니다)"
            , "Presses: {1} - (level not registered)"
            , "Naciśnięcia: {1} - (poziom niezarejestrowany)"],

        ; --- 탭 2: 수신자 그룹 ---
        ["settings.grpList"
            , "그룹"
            , "Groups"
            , "Grupy"],
        ["settings.grpMembers"
            , "이 그룹에 들어 있는 사람"
            , "People in this group"
            , "Osoby w tej grupie"],
        ["settings.colGroupId"
            , "그룹 ID"
            , "Group ID"
            , "ID grupy"],
        ["settings.colCount"
            , "인원"
            , "Count"
            , "Liczba"],
        ["settings.colUsed"
            , "쓰임"
            , "Uses"
            , "Użycia"],
        ["settings.colEmail"
            , "이메일"
            , "Email"
            , "E-mail"],
        ["settings.colName"
            , "이름"
            , "Name"
            , "Nazwa"],
        ["settings.colNote"
            , "비고"
            , "Note"
            , "Uwagi"],
        ["settings.colState"
            , "상태"
            , "State"
            , "Stan"],
        ["settings.groupsFooter"
            , "담당자가 바뀌면 메뉴는 그대로 두고 여기서 주소만 바꾸세요. 그 그룹을 쓰는 메뉴가 모두 따라옵니다. 칸을 두 번 누르거나 Enter 로 고칩니다.`n'{1}' 은 그 그룹을 쓰는 메뉴 줄 수입니다. 고친 것은 [{2}] 을 눌러야 쓰입니다 (메뉴에서 고친 것도 함께 적용됩니다)."
            , "When the person in charge changes, leave the menu alone and change only the address here: every menu that uses the group follows. Double-click a cell or press Enter to edit it.`n'{1}' is the number of menu rows that use the group. Edits take effect only after you click [{2}] (your menu edits are applied with them)."
            , "Gdy zmieni się osoba odpowiedzialna, nie zmieniaj menu - zmień tylko adres tutaj, a wszystkie menu z tą grupą zmienią się same. Kliknij komórkę dwukrotnie lub naciśnij Enter, aby ją edytować.`n'{1}' to liczba wierszy menu z tą grupą. Zmiany działają dopiero po kliknięciu [{2}] (razem ze zmianami w menu)."]
    ]

    static Part2 := [
        ; --- 탭 3: 이메일 본문 ---
        ["settings.colBodyId"
            , "본문 ID"
            , "Body ID"
            , "ID treści"],
        ["settings.colFile"
            , "HTML 파일"
            , "HTML file"
            , "Plik HTML"],
        ["settings.colFileState"
            , "파일"
            , "File"
            , "Plik"],
        ["settings.btnPreview"
            , "미리 보기 (브라우저)"
            , "Preview (browser)"
            , "Podgląd (przeglądarka)"],
        ["settings.previewWord"
            , "미리 보기"
            , "Preview"
            , "Podgląd"],
        ["settings.btnEditHtml"
            , "HTML 직접 수정"
            , "Edit HTML"
            , "Edytuj HTML"],
        ["settings.btnImportClip"
            , "★ 클립보드에서 본문 가져오기"
            , "★ Import body from clipboard"
            , "★ Importuj treść ze schowka"],
        ["settings.btnOpenFolder"
            , "설정 폴더 열기"
            , "Open settings folder"
            , "Otwórz folder ustawień"],
        ["settings.bodiesFooter"
            , "★ Outlook 에서 본문을 원하는 서식으로 꾸민 뒤 Ctrl+C 로 복사하고, 고른 본문을 선택한 채 이 버튼을 누르면 그 서식이 그대로 HTML 파일로 저장됩니다. 가장 쉬운 길입니다. 메모장 · 웹 · 엑셀 등 어디서든 복사한 글자만 있어도 됩니다 - 이때는 줄바꿈만 남고 서식은 없습니다.`n`n'{1}' 는 브라우저로 여는 것이라 Outlook 과 똑같이 보이지는 않습니다. 글자색 · 표 · 굵기 정도를 확인하는 용도입니다.`n'{2}' 이 1 이상인 본문은 지울 수 없습니다. 먼저 그 메뉴 줄의 본문을 바꿔주세요.`n본문 ID 는 짧고 바뀌지 않는 이름(BODY1 같은)으로 두는 것이 좋습니다. 보이는 이름만 바꿔도 메뉴 참조가 깨지지 않습니다."
            , "★ Format the body in Outlook the way you want, copy it with Ctrl+C, select the body here and click this button: the formatting is saved as an HTML file exactly as it is. This is the easiest way. Text copied from anywhere (Notepad, web, Excel) also works - then only line breaks are kept, with no formatting.`n`n'{1}' opens it in a browser, so it will not look exactly like Outlook. Use it to check text color, tables and bold.`nA body whose '{2}' is 1 or more cannot be deleted. Change the body on that menu line first.`nKeep the body ID short and stable (like BODY1). Renaming only the visible name does not break menu references."
            , "★ Sformatuj treść w Outlooku według własnych potrzeb, skopiuj ją klawiszami Ctrl+C, zaznacz tu treść i kliknij ten przycisk: formatowanie zostanie zapisane w pliku HTML bez zmian. To najłatwiejszy sposób. Można też skopiować sam tekst z dowolnego miejsca (Notatnik, strona WWW, Excel) - wtedy zostają tylko podziały wierszy, bez formatowania.`n`n'{1}' otwiera treść w przeglądarce, więc nie wygląda dokładnie jak w Outlooku. Służy do sprawdzenia koloru tekstu, tabel i pogrubień.`nTreści, których '{2}' wynosi 1 lub więcej, nie można usunąć. Najpierw zmień treść w tym wierszu menu.`nUstaw krótkie, stałe ID treści (np. BODY1). Zmiana samej widocznej nazwy nie psuje odwołań w menu."],
        ["settings.fileMissing"
            , "없음"
            , "Missing"
            , "Brak"],
        ["settings.fileEmpty"
            , "비어 있음"
            , "Empty"
            , "Pusty"],
        ["settings.previewNoFile"
            , "HTML 파일이 없습니다.`r`n[{1}] 로 만들 수 있습니다."
            , "The HTML file does not exist.`r`nYou can create it with [{1}]."
            , "Plik HTML nie istnieje.`r`nMożna go utworzyć przyciskiem [{1}]."],
        ["settings.previewNoText"
            , "(글자가 없습니다)"
            , "(no text)"
            , "(brak tekstu)"],
        ["settings.stampUnknown"
            , "(시간 모름)"
            , "(time unknown)"
            , "(czas nieznany)"],

        ; --- 탭 4: 일반 ---
        ["settings.sectionForward"
            , "전달 동작 (이 PC)"
            , "Forwarding (this PC)"
            , "Przekazywanie (ten komputer)"],
        ["settings.fallbackNote"
            , "이 PC 설정(settings.ini)을 읽지 못해 전달 동작은 여기서 고칠 수 없습니다. 아래 자동 백업은 그대로 쓸 수 있습니다."
            , "The settings of this PC (settings.ini) could not be read, so the forwarding behavior cannot be edited here. The automatic backup below still works."
            , "Nie udało się wczytać ustawień tego komputera (settings.ini), więc zachowania przekazywania nie można tu edytować. Kopia automatyczna poniżej działa normalnie."],
        ["settings.btnSaveSettings"
            , "설정 저장"
            , "Save settings"
            , "Zapisz ustawienia"],
        ["settings.btnReset"
            , "기본값으로"
            , "Reset to defaults"
            , "Przywróć domyślne"],
        ["settings.saveHint"
            , "이 PC 에만 적용됩니다 (settings.ini). 값을 바꾸면 [{1}] 이 파랗게 바뀝니다 - 눌러야 반영됩니다."
            , "Applies to this PC only (settings.ini). After a change, [{1}] turns blue - click it to apply."
            , "Tylko ten komputer (settings.ini). Po zmianie wartości [{1}] robi się niebieski - kliknij go."],
        ["settings.presetHint"
            , "Custom 일 때만 ⏱ 칸을 고칠 수 있습니다. 전달이 어긋나면 Safe 로 올려 보세요"
            , "The ⏱ boxes can be edited only when set to Custom. If forwarding goes out of step, raise it to Safe."
            , "Pola ⏱ można edytować tylko przy ustawieniu Custom. Jeśli przekazywanie się rozjeżdża, ustaw Safe."],
        ["settings.hdrStep"
            , "단계"
            , "Step"
            , "Krok"],
        ["settings.hdrKeyValue"
            , "누르는 키 · 값"
            , "Key pressed · value"
            , "Naciskany klawisz · wartość"],
        ["settings.hdrWait"
            , "⏱ 대기"
            , "⏱ Wait"
            , "⏱ Oczekiwanie"],
        ["settings.step1"
            , "전달 창 열기"
            , "Open forward window"
            , "Otwórz okno przekazania"],
        ["settings.step1Note"
            , "Outlook 의 전달 키"
            , "Outlook's forward key"
            , "Klawisz przekazania"],
        ["settings.step2"
            , "받는 사람"
            , "To recipients"
            , "Odbiorcy (Do)"],
        ["settings.stepPasteEnter"
            , "붙여넣기 → Enter (확정)"
            , "Paste → Enter (confirm)"
            , "Wklej → Enter (zatwierdź)"],
        ["settings.step3"
            , "참조 칸으로"
            , "Go to Cc field"
            , "Przejdź do pola DW"],
        ["settings.step4"
            , "참조"
            , "Cc"
            , "DW"],
        ["settings.step5"
            , "본문 칸으로"
            , "Go to body field"
            , "Przejdź do treści"],
        ["settings.step5Note"
            , "Bcc 칸을 펼쳐 두셨다면 하나 더"
            , "If the Bcc field is shown, add one"
            , "Jeśli widać pole UDW, dodaj jeden"],
        ["settings.step6"
            , "본문"
            , "Body"
            , "Treść"],
        ["settings.step6Note"
            , "붙여넣기"
            , "Paste"
            , "Wklej"],
        ["settings.step7"
            , "클립보드 되돌리기"
            , "Restore clipboard"
            , "Przywróć schowek"],
        ["settings.restoreClipCheck"
            , "작업이 끝나면 클립보드를 되돌린다"
            , "Restore the clipboard when done"
            , "Przywróć schowek po zakończeniu"],
        ["settings.stepFooter"
            , "본문이 다른 칸(제목 등)에 들어가면 ⑤의 Tab 횟수를 하나 늘리거나 줄이세요.`n받는 사람 · 참조 칸은 붙여넣기 전 · 붙여넣은 뒤 · Enter 뒤에 기다립니다 (붙여넣기 · Enter 뒤는 같은 값)."
            , "If the body lands in another field (such as the subject), increase or decrease the Tab count in ⑤ by one.`nFor the To and Cc fields it waits before pasting, after pasting and after Enter (the after-paste and after-Enter waits share one value)."
            , "Jeśli treść trafia do innego pola (np. tematu), zwiększ lub zmniejsz liczbę Tab w ⑤ o jeden.`nW polach Do i DW oczekiwanie następuje przed wklejeniem, po wklejeniu i po Enter (po wklejeniu i po Enter obowiązuje ta sama wartość)."]
    ]

    static Part3 := [
        ; --- 자동 백업 ---
        ["settings.backupTitle"
            , "메뉴 구성, 수신자 그룹, 이메일 본문 자동 백업"
            , "Automatic backup of menu layout, recipient groups and email bodies"
            , "Kopia automatyczna: układ menu, grupy odbiorców i treści e-maili"],
        ["settings.restoreLabel"
            , "이전 메뉴 구성, 수신자 그룹, 이메일 본문으로 되돌리기"
            , "Restore earlier menu layout, recipient groups and email bodies"
            , "Przywróć wcześniejszy układ menu, grupy odbiorców i treści e-maili"],
        ["settings.backupIntro"
            , "설정 표 네 장과 본문을 덮어쓰기 직전마다({1} · 본문 저장 · 되돌리기) 자동으로 한 벌씩 남깁니다. 최근 {2}벌을 보관합니다. 이 PC 설정(settings.ini)은 들어가지 않습니다.`n되돌리기는 누르는 즉시 실행되며, 되돌리기 직전의 설정도 한 벌 남깁니다."
            , "Just before the four settings tables and the bodies are overwritten ({1} · saving a body · restoring), one set is saved automatically. Sets kept: {2}. The settings of this PC (settings.ini) are not included.`nRestoring runs the moment you click it, and the settings from just before are saved as one set too."
            , "Tuż przed nadpisaniem czterech tabel ustawień i treści ({1} · zapis treści · przywracanie) automatycznie zapisywany jest jeden komplet. Liczba przechowywanych kompletów: {2}. Ustawienia tego komputera (settings.ini) nie są uwzględniane.`nPrzywracanie wykonuje się od razu po kliknięciu, a ustawienia sprzed niego też trafiają do jednego kompletu."],
        ["settings.btnOpenSnapshots"
            , "자동 백업 폴더 열기"
            , "Open backup folder"
            , "Otwórz folder kopii"],
        ["settings.backupNone"
            , "아직 자동으로 남긴 것이 없습니다.`n`n설정을 덮어쓸 때 이 폴더에 직전 상태를 한 벌씩 남깁니다.`n{1}"
            , "Nothing has been backed up automatically yet.`n`nWhen settings are overwritten, the previous state is saved in this folder as one set.`n{1}"
            , "Nic nie zostało jeszcze zapisane automatycznie.`n`nPrzy nadpisywaniu ustawień poprzedni stan jest zapisywany w tym folderze jako jeden komplet.`n{1}"],

        ; --- 상태 줄 ---
        ["settings.statusEmpty"
            , "비어 있는 본문 {1}개 — 본문 탭에서 채워 주세요"
            , "Empty bodies: {1} — fill them in on the Email bodies tab"
            , "Puste treści: {1} — uzupełnij je na karcie Treści e-maili"],
        ["settings.statusOk"
            , "문제 없습니다."
            , "No problems."
            , "Brak problemów."],
        ["settings.statusErrors"
            , "오류 {1}개 · 경고 {2}개 — [{3}] 을 눌러 보세요. 메뉴와 그룹 주소는 이 창에서 고칩니다.{4}"
            , "Errors: {1} · Warnings: {2} — click [{3}]. Fix menus and group addresses in this window.{4}"
            , "Błędy: {1} · Ostrzeżenia: {2} — kliknij [{3}]. Menu i adresy grup popraw w tym oknie.{4}"],
        ["settings.statusWarnings"
            , "경고 {1}개 — 동작은 합니다. [{2}] 으로 확인해 보세요.{3}"
            , "Warnings: {1} — it still works. Click [{2}] to check.{3}"
            , "Ostrzeżenia: {1} — działa nadal. Kliknij [{2}], aby sprawdzić.{3}"],
        ["settings.statusPending"
            , "경고 {1}개 — 주소가 필요한 그룹이 {2}개 있어 그 그룹을 쓰는 메뉴는 전달되지 않습니다. [{3}] 으로 확인해 보세요.{4}"
            , "Warnings: {1} — groups that need addresses: {2}. Menus that use them will not forward. Click [{3}] to check.{4}"
            , "Ostrzeżenia: {1} — grupy wymagające adresów: {2}. Menu, które ich używają, nie przekażą wiadomości. Kliknij [{3}], aby sprawdzić.{4}"],
        ["settings.statusPendingApply"
            , "끝나지 않은 설정 적용이 남아 있습니다 - 앱을 다시 켜면 이어서 마무리합니다."
            , "An earlier settings change was not finished - it will be completed when the app restarts."
            , "Poprzednia zmiana ustawień nie została dokończona - zostanie dokończona po ponownym uruchomieniu aplikacji."],
        ["settings.statusCheckError"
            , "검증 중 오류: {1}"
            , "Error during validation: {1}"
            , "Błąd podczas sprawdzania: {1}"],

        ; --- 고르기 · 알림 ---
        ["settings.needSelectTitle"
            , "먼저 고르세요"
            , "Select first"
            , "Najpierw wybierz"],
        ["settings.needBody"
            , "본문을 먼저 고르세요."
            , "Select a body first."
            , "Najpierw wybierz treść."],
        ["settings.fileNotFound"
            , "HTML 파일이 아직 없습니다:`n{1}`n`n[{2}] 로 만들 수 있습니다."
            , "The HTML file does not exist yet:`n{1}`n`nYou can create it with [{2}]."
            , "Plik HTML jeszcze nie istnieje:`n{1}`n`nMożna go utworzyć przyciskiem [{2}]."],
        ["settings.pendingBlocked"
            , "앞서 하던 설정 적용이 끝나지 않았습니다.`n`n그래서 {1}을(를) 하지 않았습니다. 지금 고치시면, 끝내지 못한 그 작업이 나중에 마무리되면서 방금 고치신 것을 덮어쓸 수 있습니다.`n`n앱을 다시 켜 주세요. 켜질 때 그 작업을 이어서 마무리합니다. 마무리하지 못하면 어떻게 하면 되는지 알려 드립니다.`n`n    {2}"
            , "The earlier settings update has not finished.`n`nSo this was not done: {1}. If you make changes now, the unfinished job may finish later and overwrite what you just changed.`n`nPlease restart the app. It will finish that job on startup. If it cannot, it will tell you what to do.`n`n    {2}"
            , "Wcześniejsze stosowanie ustawień nie zostało zakończone.`n`nDlatego nie wykonano czynności: {1}. Jeśli zmienisz coś teraz, niedokończone zadanie może się później zakończyć i nadpisać to, co właśnie zmieniono.`n`nUruchom aplikację ponownie. Przy starcie dokończy to zadanie. Jeśli się nie uda, podpowie, co zrobić.`n`n    {2}"],
        ["settings.argExport"
            , "내보내기"
            , "Export"
            , "Eksport"],
        ["settings.argRead"
            , "가져오기"
            , "Import"
            , "Import"],
        ["settings.argRestore"
            , "되돌리기"
            , "Restore"
            , "Przywracanie"],

        ; --- HTML 직접 수정 ---
        ["settings.editNeedBody"
            , "고칠 본문을 먼저 고르세요."
            , "Select the body to edit first."
            , "Najpierw wybierz treść do edycji."],
        ["settings.editReadFailed"
            , "파일을 읽지 못했습니다.`n`n{1}`n`n인코딩이 확실하지 않은 파일은 열지 않습니다. 덮어쓰면 글자가 깨지기 때문입니다."
            , "The file could not be read.`n`n{1}`n`nFiles whose encoding is uncertain are not opened, because saving over them would corrupt the text."
            , "Nie udało się odczytać pliku.`n`n{1}`n`nPliki o niepewnym kodowaniu nie są otwierane, ponieważ ich nadpisanie uszkodziłoby tekst."],
        ["settings.editWinTitle"
            , "HTML 직접 수정 - {1} ({2})"
            , "Edit HTML - {1} ({2})"
            , "Edycja HTML - {1} ({2})"],
        ["settings.editNewFile"
            , "{1}   (새로 만듭니다)"
            , "{1}   (will be created)"
            , "{1}   (zostanie utworzony)"],
        ["settings.editFooter"
            , "글자만 다룹니다.{1} 서식을 크게 바꾸실 거면 [{2}] 가 훨씬 쉽습니다."
            , "This edits text only.{1} To change the formatting a lot, [{2}] is much easier."
            , "Edytowany jest tylko tekst.{1} Aby mocno zmienić formatowanie, dużo łatwiej użyć [{2}]."],
        ["settings.editBackupNote"
            , " 저장하기 전에 지금 본문을 자동 백업으로 한 벌 남깁니다."
            , " Before saving, the current body is kept as an automatic backup."
            , " Przed zapisem bieżąca treść trafia do kopii automatycznej."],
        ["settings.btnSave"
            , "저장"
            , "Save"
            , "Zapisz"],
        ["settings.btnCancel"
            , "취소"
            , "Cancel"
            , "Anuluj"],
        ["settings.savedBody"
            , "저장했습니다: {1}`n`n[{2}] 로 확인해 보세요."
            , "Saved: {1}`n`nCheck it with [{2}]."
            , "Zapisano: {1}`n`nSprawdź przyciskiem [{2}]."],
        ["settings.emptyConfirm"
            , "본문이 비어 있습니다. 그대로 저장하면 붙여넣을 내용이 없어집니다.`n`n그래도 저장하겠습니까?"
            , "The body is empty. If you save it as is, there will be nothing to paste.`n`nSave anyway?"
            , "Treść jest pusta. Jeśli zapiszesz ją w tej postaci, nie będzie czego wkleić.`n`nZapisać mimo to?"],
        ["settings.snapFailed"
            , "직전 본문을 남겨 두지 못했습니다.`n`n  {1}`n`n지금 저장하면 옛 본문으로 되돌릴 자리가 없습니다.`n`n[예]  그래도 저장합니다`n[아니요]  저장하지 않습니다 (고친 글은 창에 그대로 있습니다)"
            , "The previous body could not be kept.`n`n  {1}`n`nIf you save now, there is no way back to the old body.`n`n[Yes]  Save anyway`n[No]  Do not save (your edits stay in the window)"
            , "Nie udało się zachować poprzedniej treści.`n`n  {1}`n`nJeśli zapiszesz teraz, nie będzie jak wrócić do starej treści.`n`n[Tak]  Zapisz mimo to`n[Nie]  Nie zapisuj (Twoje zmiany pozostają w oknie)"],
        ["settings.writeFailed"
            , "파일을 쓰지 못했습니다.`n`n{1}"
            , "The file could not be written.`n`n{1}"
            , "Nie udało się zapisać pliku.`n`n{1}"],
        ["settings.shellNone"
            , "이 창에서는 바깥 프로그램을 열 수 없습니다."
            , "External programs cannot be opened from this window."
            , "Z tego okna nie można otwierać programów zewnętrznych."],
        ["settings.shellFailed"
            , "열지 못했습니다.`n`n{1}"
            , "Could not open it.`n`n{1}"
            , "Nie udało się otworzyć.`n`n{1}"]
    ]

    static Part4 := [
        ; --- 클립보드에서 본문 가져오기 ---
        ["settings.importTitle"
            , "클립보드에서 본문 가져오기"
            , "Import body from clipboard"
            , "Importuj treść ze schowka"],
        ["settings.impHeadOverwrite"
            , "{1} ({2}) 의 본문을 덮어씁니다."
            , "The body of {1} ({2}) will be overwritten."
            , "Treść {1} ({2}) zostanie nadpisana."],
        ["settings.impHeadCreate"
            , "{1} ({2}) 의 본문을 새로 만듭니다."
            , "The body of {1} ({2}) will be created."
            , "Treść {1} ({2}) zostanie utworzona."],
        ["settings.impFile"
            , "`n파일: {1}"
            , "`nFile: {1}"
            , "`nPlik: {1}"],
        ["settings.impBackup"
            , "`n덮어쓰기 전에 지금 본문을 자동 백업으로 한 벌 남깁니다."
            , "`nBefore overwriting, the current body is kept as an automatic backup."
            , "`nPrzed nadpisaniem bieżąca treść trafia do kopii automatycznej."],
        ["settings.impTextOnly"
            , "`n★ 클립보드에 서식 없이 글자만 있어서 글자로 가져옵니다. 줄바꿈만 남고 굵기 · 색 같은 서식은 없습니다."
            , "`n★ The clipboard has plain text without formatting, so it is imported as text. Only line breaks are kept; there is no formatting such as bold or color."
            , "`n★ Schowek zawiera tylko tekst bez formatowania, więc zostanie zaimportowany jako tekst. Zostają tylko podziały wierszy, bez formatowania, np. pogrubienia czy koloru."],
        ["settings.impRemoved"
            , "`n걸러낸 것: {1}"
            , "`nFiltered out: {1}"
            , "`nOdfiltrowano: {1}"],
        ["settings.impRemovedNone"
            , "없음"
            , "none"
            , "brak"],
        ["settings.impRemovedSuffix"
            , " (서식은 그대로입니다)"
            , " (formatting is unchanged)"
            , " (formatowanie bez zmian)"],
        ["settings.impReadable"
            , "`n(HTML 의 줄바꿈은 읽기 쉽게 넣은 것입니다. 저장되는 내용은 ④ 그대로입니다)"
            , "`n(Line breaks in the HTML were added for readability. What is saved is exactly ④.)"
            , "`n(Podziały wierszy w HTML dodano dla czytelności. Zapisywana jest dokładnie treść ④.)"],
        ["settings.impNewFile"
            , "(새 파일입니다)"
            , "(new file)"
            , "(nowy plik)"],
        ["settings.impSec1"
            , "① 지금 본문 (글자만)"
            , "① Current body (text only)"
            , "① Bieżąca treść (tylko tekst)"],
        ["settings.impSec2"
            , "② 바뀔 본문 (글자만)"
            , "② New body (text only)"
            , "② Nowa treść (tylko tekst)"],
        ["settings.impSec3"
            , "③ 지금 HTML (파일 그대로)"
            , "③ Current HTML (file as is)"
            , "③ Bieżący HTML (plik bez zmian)"],
        ["settings.impSec4"
            , "④ 저장될 HTML (걸러낸 뒤)"
            , "④ HTML to be saved (after filtering)"
            , "④ HTML do zapisania (po odfiltrowaniu)"],
        ["settings.impCurUnreadable"
            , "(지금 파일을 읽지 못해 보여 드릴 수 없습니다: {1})"
            , "(The current file could not be read, so it cannot be shown: {1})"
            , "(Nie można pokazać bieżącego pliku, bo nie udało się go odczytać: {1})"],
        ["settings.impNeedBody"
            , "서식을 넣을 본문을 먼저 고르세요."
            , "Select the body to put the formatting into first."
            , "Najpierw wybierz treść, do której wstawić formatowanie."],
        ["settings.impNoClip"
            , "이 창에서는 클립보드를 읽을 수 없습니다."
            , "The clipboard cannot be read from this window."
            , "Z tego okna nie można odczytać schowka."],
        ["settings.impClipFailed"
            , "클립보드를 읽지 못했습니다.`n`n{1}"
            , "The clipboard could not be read.`n`n{1}"
            , "Nie udało się odczytać schowka.`n`n{1}"],
        ["settings.impClipEmpty"
            , "클립보드에 가져올 내용이 없습니다.`n`nOutlook 에서 본문을 고른 뒤 Ctrl+C 로 복사하거나, 어디서든 글자를 복사한 뒤 다시 눌러주세요."
            , "There is nothing to import on the clipboard.`n`nSelect the body in Outlook and copy it with Ctrl+C, or copy text from anywhere, then click again."
            , "W schowku nie ma nic do zaimportowania.`n`nZaznacz treść w Outlooku i skopiuj ją klawiszami Ctrl+C albo skopiuj tekst z dowolnego miejsca, a następnie kliknij ponownie."],

        ; --- 이 PC 설정 저장 ---
        ["settings.notEditable"
            , "이 창에서는 설정을 고칠 수 없습니다."
            , "Settings cannot be edited in this window."
            , "W tym oknie nie można edytować ustawień."],
        ["settings.saveRefused"
            , "고칠 수 없는 값이 있어 아무것도 저장하지 않았습니다.`n`n"
            , "Nothing was saved because some values cannot be accepted.`n`n"
            , "Nic nie zapisano, ponieważ niektórych wartości nie można przyjąć.`n`n"],
        ["settings.saveFailed"
            , "설정을 저장하지 못했습니다. 화면의 값은 그대로 두었습니다.`n`n{1}"
            , "The settings could not be saved. The values on screen were left as they are.`n`n{1}"
            , "Nie udało się zapisać ustawień. Wartości na ekranie pozostawiono bez zmian.`n`n{1}"],
        ["settings.savedSettings"
            , "이 PC 설정을 저장했습니다. 다음 전달부터 적용됩니다."
            , "The settings of this PC were saved. They apply from the next forward."
            , "Ustawienia tego komputera zapisano. Obowiązują od następnego przekazania."],
        ["settings.resetConfirm"
            , "이 탭의 값을 전부 기본값으로 되돌리겠습니까?`n`n아직 저장하지는 않습니다. [{1}] 을 눌러야 파일에 기록됩니다."
            , "Reset all values on this tab to their defaults?`n`nNothing is saved yet. Click [{1}] to write them to the file."
            , "Przywrócić wszystkie wartości na tej karcie do domyślnych?`n`nNic nie zostało jeszcze zapisane. Kliknij [{1}], aby zapisać je w pliku."],
        ["settings.resetDone"
            , "기본값을 넣었습니다. [{1}] 을 누르면 기록됩니다."
            , "Defaults were filled in. Click [{1}] to write them."
            , "Wstawiono wartości domyślne. Kliknij [{1}], aby je zapisać."],

        ; --- 자동 백업을 못 남긴 이유 ---
        ["settings.snapNoWriter"
            , "이 창에서는 자동 백업을 남길 수 없습니다."
            , "Automatic backups cannot be made from this window."
            , "Z tego okna nie można tworzyć kopii automatycznej."],
        ["settings.snapNoName"
            , "남길 폴더 이름을 만들지 못했습니다."
            , "A folder name for the backup could not be created."
            , "Nie udało się utworzyć nazwy folderu kopii."],
        ["settings.snapUnknown"
            , "자동 백업 결과를 알 수 없습니다."
            , "The result of the automatic backup is unknown."
            , "Wynik kopii automatycznej jest nieznany."],
        ["settings.snapNothing"
            , "설정 폴더에 남길 파일이 없습니다."
            , "There are no files in the settings folder to back up."
            , "W folderze ustawień nie ma plików do skopiowania."],
        ["settings.snapMore"
            , " (외 {1}건)"
            , " (and {1} more)"
            , " (i {1} więcej)"],
        ["settings.snapIncomplete"
            , "한 벌이 온전하지 않습니다 — {1}"
            , "The backup set is incomplete — {1}"
            , "Komplet kopii jest niekompletny — {1}"],
        ["settings.restoreStale"
            , "이 자동 백업은 이제 되돌릴 수 없습니다 (온전하지 않다고 표시됐거나 없어졌습니다). 목록을 다시 열어 다른 백업을 골라 주세요.`n`n    {1}"
            , "This automatic backup can no longer be restored (it was marked incomplete or is gone). Open the list again and pick another backup.`n`n    {1}"
            , "Tej kopii automatycznej nie można już przywrócić (oznaczono ją jako niekompletną albo zniknęła). Otwórz listę ponownie i wybierz inną kopię.`n`n    {1}"],
        ["settings.bodyAppeared"
            , "저장하는 사이에 같은 이름의 파일이 생겨서 쓰지 않았습니다. 그 파일은 그대로입니다.`n`n    {1}`n`n그 파일을 확인한 뒤 다시 저장해 주세요."
            , "A file with the same name appeared while saving, so nothing was written. That file is unchanged.`n`n    {1}`n`nCheck that file, then save again."
            , "W trakcie zapisu pojawił się plik o tej samej nazwie, więc nic nie zapisano. Ten plik pozostał bez zmian.`n`n    {1}`n`nSprawdź ten plik i zapisz ponownie."],
        ["settings.bodyMoved"
            , "창을 열어 둔 사이에 설정이 바뀌어 본문 '{1}' 의 파일이 달라졌습니다. 다른 본문을 덮어쓰지 않도록 저장하지 않았습니다.`n`n    {2}`n`n고친 글이 있으면 복사해 두고, 창을 닫은 뒤 다시 열어 주세요."
            , "The settings changed while this window was open, and body '{1}' now uses a different file. Nothing was saved, so that another body is not overwritten.`n`n    {2}`n`nIf you made changes, copy your text, then close this window and open it again."
            , "Ustawienia zmieniły się, gdy to okno było otwarte, i treść '{1}' używa teraz innego pliku. Niczego nie zapisano, aby nie nadpisać innej treści.`n`n    {2}`n`nJeśli wprowadzono zmiany, skopiuj tekst, a następnie zamknij to okno i otwórz je ponownie."],
        ["settings.snapExcludeFailed"
            , "방금 만든 빈 본문 파일을 백업에서 뺄 수 없었습니다. 그대로 두면 이 백업으로 되돌릴 때 채워 둔 본문이 빈 파일로 덮이므로 쓰지 않습니다 — {1}"
            , "The just-created empty body file could not be left out of the backup. Kept as is, restoring it would overwrite the body you filled in with an empty file, so it is not used — {1}"
            , "Nie udało się pominąć w kopii właśnie utworzonego pustego pliku treści. Gdyby go zostawić, przywrócenie kopii nadpisałoby uzupełnioną treść pustym plikiem, więc kopia nie jest używana — {1}"],

        ; --- 긴 확인 창 · 입력 창 ---
        ["settings.askYes"
            , "예, 반영한다"
            , "Yes, apply"
            , "Tak, zastosuj"],
        ["settings.askNo"
            , "아니오"
            , "No"
            , "Nie"],
        ["settings.btnOk"
            , "확인"
            , "OK"
            , "OK"],
        ["settings.btnClose"
            , "닫기"
            , "Close"
            , "Zamknij"],

        ; --- 검증 ---
        ["settings.valCrashed"
            , "검증 중 오류가 났습니다.`n`n{1}"
            , "An error occurred during validation.`n`n{1}"
            , "Wystąpił błąd podczas sprawdzania.`n`n{1}"],
        ["settings.valEmptyItem"
            , "본문 {1}"
            , "Body {1}"
            , "Treść {1}"],
        ["settings.valEmptyMsg"
            , "HTML 파일에 보이는 글자가 없습니다"
            , "The HTML file has no visible text"
            , "Plik HTML nie zawiera widocznego tekstu"],
        ["settings.valEmptyHint"
            , "본문 탭에서 채워 주세요"
            , "Fill it in on the Email bodies tab"
            , "Uzupełnij na karcie Treści e-maili"],
        ["settings.valOk"
            , "지금 쓰이고 있는 설정에 문제가 없습니다."
            , "There are no problems with the settings currently in use."
            , "Aktualnie używane ustawienia nie mają problemów."],
        ["settings.valErrorsHead"
            , "[고쳐야 저장됩니다]"
            , "[Must be fixed before it can be saved]"
            , "[Trzeba poprawić, aby można było zapisać]"],
        ["settings.valWarnHead"
            , "[알아두면 좋은 것 — 저장은 됩니다]"
            , "[Good to know — it can still be saved]"
            , "[Warto wiedzieć — zapis jest możliwy]"],
        ["settings.valTitle"
            , "검증 결과"
            , "Validation result"
            , "Wynik sprawdzania"]
    ]

    static Part5 := [
        ; --- 내보내기 · 가져오기 ---
        ["settings.exportAsk"
            , "어디에 쓰실 파일인가요?`n`n[{1}]  메뉴 · 그룹 주소 · 본문을 한 파일(.otset)에 담습니다. 받은 사람은 앱에서 [{3}] 로 그대로 씁니다.`n`n[{2}]  표 네 장을 엑셀 파일(.xlsx)로 만듭니다. 한꺼번에 많이 고칠 때 쓰세요. 본문 글은 들어가지 않습니다."
            , "What is the file for?`n`n[{1}]  Puts the menus, group addresses and bodies into one file (.otset). The other person loads it with [{3}] in the app.`n`n[{2}]  Writes the four tables to an Excel file (.xlsx). Use it to change many rows at once. The text of the bodies is not included."
            , "Do czego ma służyć plik?`n`n[{1}]  Zapisuje menu, adresy grup i treści w jednym pliku (.otset). Druga osoba wczyta go w aplikacji przyciskiem [{3}].`n`n[{2}]  Zapisuje cztery tabele w pliku Excela (.xlsx). Przydatne, gdy trzeba zmienić wiele wierszy naraz. Tekst treści nie jest dołączany."],
        ["settings.exportUnapplied"
            , "`n`n★ 아직 적용하지 않은 편집은 빠집니다. 넣으려면 먼저 [{1}] 을 누르세요."
            , "`n`n★ Edits that are not applied yet are left out. To include them, click [{1}] first."
            , "`n`n★ Niezastosowane jeszcze zmiany zostaną pominięte. Aby je dołączyć, najpierw kliknij [{1}]."],
        ["settings.btnExportShare"
            , "다른 사람에게 공유"
            , "Share with someone"
            , "Udostępnij komuś"],
        ["settings.btnExportExcel"
            , "엑셀에서 고치기"
            , "Edit in Excel"
            , "Edytuj w Excelu"],
        ["settings.fileTypeShare"
            , "공유 파일"
            , "Share file"
            , "Plik udostępniania"],
        ["settings.fileTypeExcel"
            , "엑셀 파일"
            , "Excel file"
            , "Plik Excela"],
        ["settings.fileTypeAny"
            , "설정 파일"
            , "Settings file"
            , "Plik ustawień"],
        ["settings.exportOverwrite"
            , "이미 있는 파일입니다. 덮어쓸까요?`n`n    {1}"
            , "This file already exists. Overwrite it?`n`n    {1}"
            , "Ten plik już istnieje. Zastąpić go?`n`n    {1}"],
        ["settings.exportDoneShare"
            , "공유 파일을 만들었습니다.`n`n    {1}`n`n이 파일을 전해 주세요. 받은 사람은 앱의 설정 창에서 [{2}] 를 눌러 고르면 됩니다.`n`n★ 메일 주소와 본문 글이 들어 있습니다. 봐도 되는 사람에게만 주세요."
            , "The share file was created.`n`n    {1}`n`nGive this file to the other person. They choose it with [{2}] in the settings window of the app.`n`n★ It contains e-mail addresses and the text of the bodies. Give it only to people who may see them."
            , "Utworzono plik udostępniania.`n`n    {1}`n`nPrzekaż ten plik drugiej osobie. Wybierze go przyciskiem [{2}] w oknie ustawień aplikacji.`n`n★ Zawiera adresy e-mail i tekst treści. Przekazuj go tylko osobom, które mogą je zobaczyć."],
        ["settings.exportDoneExcel"
            , "엑셀 파일을 만들었습니다. 이제 엽니다.`n`n    {1}`n`n고친 뒤 엑셀에서 저장하고 닫은 다음 [{2}] 를 눌러 이 파일을 고르세요. 그 전에는 설정이 바뀌지 않습니다."
            , "The Excel file was created and will open now.`n`n    {1}`n`nAfter editing, save and close it in Excel, then click [{2}] and choose this file. Until then the settings do not change."
            , "Utworzono plik Excela, zaraz się otworzy.`n`n    {1}`n`nPo edycji zapisz i zamknij go w Excelu, a potem kliknij [{2}] i wybierz ten plik. Do tego czasu ustawienia się nie zmienią."],
        ["settings.exportInside"
            , "앱이 본문과 자동 백업을 두는 폴더입니다. 바탕 화면이나 문서 폴더처럼 다른 자리에 저장해 주세요."
            , "The app keeps the email bodies and automatic backups in this folder. Save somewhere else, such as the desktop or Documents."
            , "W tym folderze aplikacja trzyma treści e-maili i kopie automatyczne. Zapisz gdzie indziej, np. na pulpicie lub w Dokumentach."],
        ["settings.exportRefused"
            , "지금 설정에 고칠 곳이 있어 공유 파일을 만들지 않았습니다. 받은 사람도 쓸 수 없는 파일이 됩니다.`n`n{1}"
            , "The current settings have a problem, so no share file was created. The other person could not use it either.`n`n{1}"
            , "Bieżące ustawienia zawierają błąd, więc nie utworzono pliku udostępniania. Druga osoba też nie mogłaby go użyć.`n`n{1}"],
        ["settings.importUnknownType"
            , "이 앱의 설정 파일이 아닙니다. 공유 파일(.otset)이나 엑셀 파일(.xlsx)을 고르세요."
            , "This is not a settings file of this app. Choose a share file (.otset) or an Excel file (.xlsx)."
            , "To nie jest plik ustawień tej aplikacji. Wybierz plik udostępniania (.otset) lub plik Excela (.xlsx)."],
        ["settings.importCommands"
            , "★ 프로그램을 실행하는 줄 {1}개는 꺼서 들여놓습니다. 믿을 수 있는 것만 [{3}] 탭에서 켜세요.`n{2}`n"
            , "★ Rows that run a program: {1}. They are imported turned off. Turn on only the ones you trust, on the [{3}] tab.`n{2}`n"
            , "★ Wiersze uruchamiające program: {1}. Zostaną zaimportowane jako wyłączone. Włącz na karcie [{3}] tylko te, którym ufasz.`n{2}`n"],
        ["settings.importLinks"
            , "★ 새로 여는 웹 주소 {1}개입니다. 아는 주소인지 보세요.`n{2}`n"
            , "★ New web addresses: {1}. Check that you know them.`n{2}`n"
            , "★ Nowe adresy internetowe: {1}. Sprawdź, czy je znasz.`n{2}`n"],
        ["settings.importNewBodies"
            , "새로 생기는 본문 파일: {1}`n"
            , "New body files: {1}`n"
            , "Nowe pliki treści: {1}`n"],
        ["settings.importChangedBodies"
            , "글이 바뀌는 본문 파일: {1}`n"
            , "Body files whose text changes: {1}`n"
            , "Pliki treści ze zmienionym tekstem: {1}`n"],
        ["settings.bodyFolderIsFile"
            , "본문 파일을 넣을 폴더 자리에 파일이 있습니다:`n{1}"
            , "A file is where the folder for the body file should be:`n{1}"
            , "W miejscu folderu na plik treści znajduje się plik:`n{1}"],
        ["settings.missingAsk"
            , "HTML 파일이 없는 본문이 {1}개 있습니다: {2}. 빈 본문 파일을 만들고 계속할까요?`n`n[예]  빈 파일을 만들고 가져오기를 이어갑니다 (만든 뒤 본문 탭에서 채우세요)`n[아니요]  아무것도 하지 않습니다"
            , "Bodies without an HTML file: {1} ({2}). Create empty body files and continue?`n`n[Yes]  Create empty files and continue importing (fill them in on the Email bodies tab afterwards)`n[No]  Do nothing"
            , "Treści bez pliku HTML: {1} ({2}). Utworzyć puste pliki treści i kontynuować?`n`n[Tak]  Utwórz puste pliki i kontynuuj import (uzupełnij je potem na karcie Treści e-maili)`n[Nie]  Nie rób nic"],
        ["settings.checkCrashed"
            , "설정을 검사하다 막혔습니다. 들여놓지 않았습니다. 설정은 그대로입니다.`n`n{1}"
            , "Checking the settings failed. Nothing was imported. The settings are unchanged.`n`n{1}"
            , "Sprawdzanie ustawień nie powiodło się. Nic nie zaimportowano. Ustawienia pozostały bez zmian.`n`n{1}"],
        ["settings.refused"
            , "이 파일의 설정을 쓸 수 없어 들여놓지 않았습니다. 설정은 그대로입니다.`n`n{1}"
            , "The settings in this file cannot be used, so nothing was imported. The settings are unchanged.`n`n{1}"
            , "Ustawień z tego pliku nie można użyć, więc nic nie zaimportowano. Ustawienia pozostały bez zmian.`n`n{1}"],
        ["settings.diffCrashed"
            , "무엇이 달라지는지 계산하다 막혔습니다. 들여놓지 않았습니다. 설정은 그대로입니다.`n`n{1}"
            , "Working out what would change failed. Nothing was imported. The settings are unchanged.`n`n{1}"
            , "Obliczanie zmian nie powiodło się. Nic nie zaimportowano. Ustawienia pozostały bez zmian.`n`n{1}"],
        ["settings.readOk"
            , "파일을 읽었습니다. 받아들이면 지금 설정이 이 파일의 내용으로 통째로 바뀝니다.`n`n    {1}`n`n"
            , "The file was read. If you accept, this file replaces all of the current settings.`n`n    {1}`n`n"
            , "Plik został wczytany. Po zaakceptowaniu zawartość tego pliku zastąpi wszystkie bieżące ustawienia.`n`n    {1}`n`n"],
        ["settings.sameCreated"
            , "표에는 바뀐 것이 없습니다. 빈 본문 파일 {1}개를 만들었습니다. 본문 탭에서 채워 주세요."
            , "No tables changed. Empty body files created: {1}. Fill them in on the Email bodies tab."
            , "Tabele bez zmian. Utworzone puste pliki treści: {1}. Uzupełnij je na karcie Treści e-maili."],
        ["settings.fileRetry"
            , "고르신 파일이 그 사이 바뀌어 적용을 멈췄습니다. 다시 읽어 차이를 보여 드립니다."
            , "The chosen file changed, so the import stopped. The app will read it again and show the new changes."
            , "Wybrany plik został zmieniony, więc przerwano import. Aplikacja wczyta go ponownie i pokaże nowe zmiany."],
        ["settings.changedMeanwhile"
            , "확인 창이 떠 있는 동안 설정이 바뀌었습니다. 아무것도 적용하지 않았습니다. 다시 눌러 새 내용을 확인해 주십시오."
            , "The settings changed while the confirmation window was open. Nothing was applied. Please try again and check the new details."
            , "Ustawienia zmieniły się, gdy okno potwierdzenia było otwarte. Niczego nie zastosowano. Spróbuj ponownie i sprawdź nowe informacje."],
        ["settings.busy"
            , "하던 일이 끝난 뒤에 다시 눌러 주십시오."
            , "Please try again when the current task has finished."
            , "Spróbuj ponownie, gdy bieżąca operacja się zakończy."],
        ["settings.same"
            , "이 파일은 지금 설정과 같습니다. 바꿀 것이 없습니다."
            , "This file is the same as the current settings. Nothing to change."
            , "Ten plik jest taki sam jak bieżące ustawienia. Nie ma nic do zmiany."],
        ["settings.suspicious"
            , "`n★ 실수로 보이는 것: {1}"
            , "`n★ Looks like a mistake: {1}"
            , "`n★ Wygląda na pomyłkę: {1}"],
        ["settings.acceptNote"
            , "`n`n받아들이면 표 네 장을 함께 기록하고, 직전 설정은 자동 백업으로 한 벌 남깁니다. 잘못 들어갔으면 [{2}] 탭의 [{1}] 로 돌아갈 수 있습니다."
            , "`n`nIf you accept, all four tables are written together and the previous settings are kept as one automatic backup. If something went wrong, you can go back with [{1}] on the [{2}] tab."
            , "`n`nPo zaakceptowaniu wszystkie cztery tabele zostaną zapisane razem, a poprzednie ustawienia trafią do kopii automatycznej. Jeśli coś poszło nie tak, można wrócić przyciskiem [{1}] na karcie [{2}]."],
        ["settings.bodyIsFolder"
            , "본문 파일을 만들 자리에 같은 이름의 폴더가 있습니다:`n{1}"
            , "A folder with the same name is where the body file should be created:`n{1}"
            , "W miejscu tworzenia pliku treści istnieje folder o tej samej nazwie:`n{1}"],

        ; --- 되돌리기 ---
        ["settings.restoreNone"
            , "되돌릴 수 있는 한 벌이 없습니다.`n`n자동 백업은 설정을 덮어쓰기 직전에 저절로 남습니다. 아직 한 번도 바꾸지 않으셨다면 없는 것이 정상입니다."
            , "There is no backup set to restore.`n`nAutomatic backups are made by themselves just before settings are overwritten. If you have not changed anything yet, having none is normal."
            , "Nie ma kompletu kopii do przywrócenia.`n`nKopie automatyczne powstają same tuż przed nadpisaniem ustawień. Jeśli jeszcze niczego nie zmieniano, brak kopii jest normalny."],
        ["settings.restorePick"
            , "어느 때로 되돌릴까요? (최근 것이 위에 있습니다)`n적용 · 가져오기 · 본문 저장 · 되돌리기 직전마다 자동으로 남긴 설정입니다."
            , "Which point do you want to restore? (The newest is at the top)`nThese settings were saved automatically before each apply, import, body save and restore."
            , "Do którego momentu przywrócić? (Najnowsze są na górze)`nTo ustawienia zapisywane automatycznie przed każdym zastosowaniem zmian, importem, zapisem treści i przywracaniem."],
        ["settings.restoreSame"
            , "그 한 벌은 지금 설정과 같습니다. 바꿀 것이 없습니다."
            , "That backup set is the same as the current settings. Nothing to change."
            , "Ten komplet jest taki sam jak bieżące ustawienia. Nie ma nic do zmiany."],
        ["settings.restoreConfirm"
            , "{1} 로 되돌립니다.`n`n{2}`n`n되돌리기 직전의 설정도 자동 백업으로 한 벌 남깁니다."
            , "Restoring to {1}.`n`n{2}`n`nThe settings from just before the restore are also kept as one automatic backup."
            , "Przywracanie do stanu z {1}.`n`n{2}`n`nUstawienia tuż sprzed przywrócenia również zostaną zapisane w kopii automatycznej."],
        ["settings.restoreFileMissing"
            , "되돌릴 파일이 없습니다: {1}"
            , "File to restore not found: {1}"
            , "Nie znaleziono pliku do przywrócenia: {1}"],

        ; --- 기록 결과 ---
        ["settings.publishTail"
            , "`n`n직전 설정은 presets\_snapshots\{1} 에 한 벌 남겼습니다."
            , "`n`nThe previous settings were saved as one set in presets\_snapshots\{1}."
            , "`n`nPoprzednie ustawienia zapisano jako komplet w presets\_snapshots\{1}."],
        ["settings.publishNotActive"
            , "파일 {1}개를 기록했습니다. 그런데 지금 돌고 있는 설정으로 갈아 끼우지 못했습니다.`n`n{2}`n`n디스크에는 새 설정이 들어갔지만 아직 쓰이지 않습니다. 트레이의 [설정 다시 읽기] 를 누르거나 앱을 다시 켜시면 적용됩니다. 그때도 같은 오류가 나면 [{4}] 으로 무엇이 잘못됐는지 보세요.{3}"
            , "Files written: {1}. But the settings now running could not be replaced.`n`n{2}`n`nThe new settings are on disk but not in use yet. They apply after you reload settings from the tray or restart the app. If the same error appears then, check what is wrong with [{4}].{3}"
            , "Zapisane pliki: {1}. Nie udało się jednak podmienić działających ustawień.`n`n{2}`n`nNowe ustawienia są na dysku, ale jeszcze nie są używane. Zostaną zastosowane po ponownym wczytaniu ustawień z zasobnika lub uruchomieniu aplikacji. Jeśli wtedy pojawi się ten sam błąd, sprawdź przyczynę przyciskiem [{4}].{3}"],
        ["settings.publishApplied"
            , "적용했습니다. 파일 {1}개를 기록했고 바로 적용됩니다.{2}"
            , "Applied. Files written: {1}. The changes apply immediately.{2}"
            , "Zastosowano. Zapisane pliki: {1}. Zmiany obowiązują od razu.{2}"],
        ["settings.firstSetupStatus"
            , "받는 사람 주소를 넣고 [{1}] 을 누르면 첫 전달 메뉴가 준비됩니다."
            , "Enter the recipient's address and press [{1}]. Your first forward menu is then ready."
            , "Wpisz adres odbiorcy i naciśnij [{1}]. Pierwsze menu przekazywania będzie gotowe."],
        ["settings.firstSetupDone"
            , "`n`n준비됐습니다. 새 Outlook 이나 Edge 로 연 웹 Outlook 에서 메일을 고르고 Win+Shift+Z → {1} › {2} 를 누르세요."
            , "`n`nYou are ready. Select a mail in the new Outlook or in Outlook on the web in Edge, then press Win+Shift+Z → {1} › {2}."
            , "`n`nGotowe. Zaznacz wiadomość w nowym Outlooku lub w Outlooku w sieci Web w Edge i naciśnij Win+Shift+Z → {1} › {2}."],
        ["settings.firstSetupDoneN"
            , "`n`n준비됐습니다. 새 Outlook 이나 Edge 로 연 웹 Outlook 에서 메일을 고르고 Win+Shift 를 누른 채 Z 를 {3}번 → {1} › {2} 를 누르세요."
            , "`n`nYou are ready. Select a mail in the new Outlook or in Outlook on the web in Edge, hold Win+Shift and press Z {3} times → {1} › {2}."
            , "`n`nGotowe. Zaznacz wiadomość w nowym Outlooku lub w Outlooku w sieci Web w Edge, przytrzymaj Win+Shift i naciśnij Z {3} razy → {1} › {2}."],
        ["settings.publishViewStale"
            , "`n`n이 화면은 새로 그리지 못했습니다. 설정 창을 닫았다가 다시 여십시오: {1}"
            , "`n`nThis window could not be refreshed. Close the settings window and open it again: {1}"
            , "`n`nNie udało się odświeżyć tego okna. Zamknij okno ustawień i otwórz je ponownie: {1}"],
        ["settings.publishSaved"
            , "적용했습니다. 파일 {1}개를 기록했습니다. 지금은 설정 화면만 켜져 있습니다 - 앱을 켜면 이 설정으로 전달합니다.{2}"
            , "Applied. Files written: {1}. Only the settings window is running now - the app will forward with these settings when you start it.{2}"
            , "Zastosowano. Zapisane pliki: {1}. Teraz działa tylko okno ustawień - aplikacja użyje tych ustawień po uruchomieniu.{2}"],

        ; --- 닫기 ---
        ["settings.closeUnsaved"
            , "저장하지 않은 전달 동작 설정이 있습니다.`n`n저장하고 닫을까요?"
            , "There are unsaved forwarding settings.`n`nSave and close?"
            , "Są niezapisane ustawienia przekazywania.`n`nZapisać i zamknąć?"],
        ["settings.closeTitle"
            , "설정"
            , "Settings"
            , "Ustawienia"],

        ; --- 화면 언어 ([일반] 탭). 언어 이름 자체(한국어 · English · Polski)는 I18n.NativeName 이다 ---
        ["settings.langLabel"
            , "화면 언어 (Language)"
            , "Language"
            , "Język (Language)"],
        ["settings.langAuto"
            , "자동 (Windows 언어)"
            , "Automatic (Windows)"
            , "Automatycznie (Windows)"],
        ["settings.langHint"
            , "[{1}] 를 누른 뒤 앱을 다시 시작하면 바뀝니다."
            , "Takes effect after [{1}] and an app restart."
            , "Zmiana działa po kliknięciu [{1}] i ponownym uruchomieniu aplikacji."],
        ["settings.langNextStart"
            , "화면 언어를 바꿔 저장했습니다. 다음에 앱을 켤 때 바뀝니다."
            , "The display language was saved. It changes the next time the app starts."
            , "Zapisano język interfejsu. Zmieni się przy następnym uruchomieniu aplikacji."],
        ["settings.langRestartAsk"
            , "화면 언어를 바꿔 저장했습니다.`n`n지금 앱을 다시 시작할까요? 다시 시작하지 않으면 다음에 켤 때 바뀝니다."
            , "The display language was saved.`n`nRestart the app now? Otherwise it changes the next time the app starts."
            , "Zapisano język interfejsu.`n`nUruchomić aplikację ponownie teraz? W przeciwnym razie zmiana nastąpi przy następnym uruchomieniu."],
        ["settings.btnYes"
            , "예"
            , "Yes"
            , "Tak"],
        ["settings.btnNo"
            , "아니요"
            , "No"
            , "Nie"],

        ; --- 동작 이름 (ActionRegistry.DisplayName 이 화면 언어로 쓴다. 저장되는 이름 forward 등은 그대로다) ---
        ["action.forward"
            , "전달"
            , "Forward"
            , "Przekaż"],
        ["action.pastesnippet"
            , "상용구 삽입"
            , "Insert snippet"
            , "Wstaw fragment"],
        ["action.openurl"
            , "URL 열기"
            , "Open URL"
            , "Otwórz URL"],
        ["action.runcommand"
            , "명령 실행"
            , "Run command"
            , "Uruchom polecenie"],

        ; --- [일반] 탭 칸 이름 (SettingsStore 스키마의 label/short 를 화면에서 바꿔 쓴다. 스키마는 언어를 모른다) ---
        ["settings.fieldTimingPreset"
            , "입력 속도"
            , "Input speed"
            , "Szybkość wprowadzania"],
        ["settings.fieldForwardOpenMs"
            , "창 열림"
            , "Window open"
            , "Otwarcie okna"],
        ["settings.fieldToPasteMs"
            , "붙여넣기 전"
            , "Before paste"
            , "Przed wklejeniem"],
        ["settings.fieldToCommitMs"
            , "붙여넣기 · Enter 뒤"
            , "After paste · Enter"
            , "Po wklejeniu · Enter"],
        ["settings.fieldCcTabMs"
            , "이동 후"
            , "After move"
            , "Po przejściu"],
        ["settings.fieldCcPasteMs"
            , "붙여넣기 전"
            , "Before paste"
            , "Przed wklejeniem"],
        ["settings.fieldCcCommitMs"
            , "붙여넣기 · Enter 뒤"
            , "After paste · Enter"
            , "Po wklejeniu · Enter"],
        ["settings.fieldBodyTabMs"
            , "Tab 한 번마다"
            , "Per Tab press"
            , "Na każdy Tab"],
        ["settings.fieldBodyReadyMs"
            , "본문 칸 준비"
            , "Body field ready"
            , "Gotowość pola treści"],
        ["settings.fieldBodyPasteMs"
            , "붙여넣기 전"
            , "Before paste"
            , "Przed wklejeniem"],
        ["settings.fieldClipboardRestoreMs"
            , "되돌리기 전"
            , "Before restore"
            , "Przed przywróceniem"]
    ]

    static Part6 := [
        ; --- 메뉴 구성 탭: 앱의 표 (1.6) ---
        ["settings.colToGroups", "받는 사람 그룹", "To groups", "Grupy Do"],
        ["settings.colToEmails", "받는 사람 주소", "To addresses", "Adresy Do"],
        ["settings.colCcGroups", "참조 그룹", "Cc groups", "Grupy DW"],
        ["settings.colCcEmails", "참조 주소", "Cc addresses", "Adresy DW"],
        ["settings.colRun", "입력/실행", "Body / URL", "Treść / URL"],
        ["settings.colEnabled", "사용", "On", "Wł."],
        ["settings.btnLevelRename", "이름 바꾸기", "Rename", "Zmień nazwę"],
        ["settings.btnLevelAdd", "누름 횟수 추가", "Add level", "Dodaj poziom"],
        ["settings.btnLevelDelete", "누름 횟수 삭제", "Delete level", "Usuń poziom"],
        ["settings.btnLevel1Rename", "1단 이름 바꾸기…", "Rename level 1 menu…", "Zmień nazwę menu poz. 1…"],
        ["settings.btnRowAdd", "추가", "Add", "Dodaj"],
        ["settings.btnRowDelete", "삭제", "Delete", "Usuń"],
        ["settings.rowAddMenu", "줄 추가", "Add row", "Dodaj wiersz"],
        ["settings.rowAddSep", "구분선 추가", "Add separator", "Dodaj separator"],
        ["settings.btnMenuApply", "적용", "Apply", "Zastosuj"],
        ["settings.btnMenuCancel", "편집 취소", "Discard edits", "Odrzuć zmiany"],
        ["settings.menuOrder", "1단 순서: {1}", "Level 1 order: {1}", "Kolejność poziomu 1: {1}"],
        ["settings.menuHint"
            , "칸을 두 번 누르거나 Enter 로 고칩니다. 순서 칸에 번호를 넣으면 그 자리로 옮깁니다 (Alt+↑↓ 는 한 칸). 사용 칸은 한 번 누르면 바뀝니다.`n고친 것은 [{1}] 을 눌러야 쓰입니다."
            , "Double-click a cell or press Enter to edit it. Type a number in the No. cell to move the row there (Alt+↑↓ moves one step). One click switches the On cell.`nYour edits take effect only after you click [{1}]."
            , "Kliknij komórkę dwukrotnie lub naciśnij Enter, aby ją edytować. Wpisz numer w Lp., aby przenieść wiersz (Alt+↑↓ o jeden). Kolumna Wł. zmienia się jednym kliknięciem.`nZmiany działają dopiero po kliknięciu [{1}]."],
        ["settings.menuCounts"
            , "적용 안 한 변경: 고친 칸 {1} · 새 줄 {2} · 지운 줄 {3} · 옮긴 줄 {4}"
            , "Not applied yet: cells {1} · new rows {2} · deleted rows {3} · moved rows {4}"
            , "Niezastosowane: komórki {1} · nowe wiersze {2} · usunięte {3} · przeniesione {4}"],
        ["settings.menuCountsMore", " · 누름 횟수 {1} · 본문 {2}", " · levels {1} · bodies {2}", " · poziomy {1} · treści {2}"],
        ["settings.menuCountsGroups", " · 그룹 주소 {1}", " · group addresses {1}", " · adresy w grupach {1}"],
        ["settings.menuErrors", "틀린 칸 {1}개 - {2}", "Wrong cells: {1} - {2}", "Błędne komórki: {1} - {2}"],
        ["settings.menuErrorAt", "{1}번 누름 {2}번 줄 '{3}': {4}", "Presses {1}, row {2}, '{3}': {4}", "Naciśnięcia {1}, wiersz {2}, '{3}': {4}"],
        ["settings.cellUnused", "이 줄의 동작은 '{1}' 칸을 쓰지 않습니다.", "This row's action does not use the '{1}' cell.", "Akcja tego wiersza nie używa komórki '{1}'."],
        ["settings.cellSeparator", "구분선 줄에서는 이 칸을 고칠 수 없습니다. 순서만 바꾸거나 지울 수 있습니다.", "This cell cannot be edited on a separator row. You can move or delete the row.", "Tej komórki nie można edytować w wierszu separatora. Wiersz można przenieść lub usunąć."],
        ["settings.cellLocked", "'명령 실행' 줄의 '{1}' 칸은 화면에서 고칠 수 없습니다.", "The '{1}' cell of a 'Run command' row cannot be edited here.", "Komórki '{1}' w wierszu polecenia nie można tu edytować."],
        ; --- 누름 횟수 · 1단 이름 ---
        ["settings.levelNamePrompt", "{1}번 누름의 이름:", "Name for {1} key press(es):", "Nazwa dla liczby naciśnięć {1}:"],
        ["settings.levelOnlyLast", "마지막 누름 횟수({1}번)만 지울 수 있습니다. 번호가 1부터 이어져야 하기 때문입니다.", "Only the last level ({1}) can be deleted, because the numbers must run from 1 without gaps.", "Można usunąć tylko ostatni poziom ({1}), ponieważ numery muszą iść kolejno od 1."],
        ["settings.levelDeleteAsk", "{1}번 누름 '{2}' 을(를) 지울까요?`n`n여기에 든 줄 {3}개도 함께 지웁니다. [{4}] 을 누르기 전에는 [{5}] 로 되살릴 수 있습니다.", "Delete level {1} '{2}'?`n`nIts rows ({3}) are deleted too. Until you click [{4}], you can bring them back with [{5}].", "Usunąć poziom {1} '{2}'?`n`nZostaną też usunięte jego wiersze ({3}). Do czasu kliknięcia [{4}] można je przywrócić przyciskiem [{5}]."],
        ["settings.r1Old", "바꿀 이름:", "Current name:", "Obecna nazwa:"],
        ["settings.r1New", "새 이름:", "New name:", "Nowa nazwa:"],
        ["settings.r1All", "모든 누름 횟수에서 바꾸기", "Change it on every level", "Zmień na wszystkich poziomach"],
        ["settings.r1Scope", "지금 누름 횟수 {1}줄 / 모든 누름 횟수 {2}줄", "Rows on this level: {1} / on every level: {2}", "Wiersze na tym poziomie: {1} / na wszystkich: {2}"],
        ["settings.r1Merge", "'{1}' 와(과) 합쳐집니다.", "It will be merged with '{1}'.", "Zostanie połączone z '{1}'."],
        ["settings.r1Dup", "2단이 겹치는 {1}줄은 빨간 칸이 됩니다.", "Rows whose level 2 clashes turn red: {1}.", "Wiersze z powtórzonym poziomem 2 zostaną oznaczone na czerwono: {1}."],
        ["settings.r1Ok", "바꾸기", "Rename", "Zmień"],
        ["settings.r1None", "이 누름 횟수에는 이름을 바꿀 1단 메뉴가 없습니다.", "This level has no level 1 menu to rename.", "Ten poziom nie ma menu poziomu 1 do zmiany nazwy."],
        ; --- 본문 추가 · 삭제 ---
        ["settings.btnBodyAdd", "본문 추가", "Add body", "Dodaj treść"],
        ["settings.btnBodyDelete", "본문 삭제", "Delete body", "Usuń treść"],
        ["settings.bodyIdLabel", "본문 ID (BODY3 처럼 짧게):", "Body ID (short, like BODY3):", "ID treści (krótkie, np. BODY3):"],
        ["settings.bodyNameLabel", "보이는 이름:", "Display name:", "Nazwa wyświetlana:"],
        ["settings.bodyUseFile", "이미 있는 파일입니다:`n{1}`n`n이 파일을 본문 {2} (으)로 쓸까요?`n[{3}] 을 고르면 본문을 더하지 않습니다. 다른 본문 ID 로 다시 더해 주세요.", "This file already exists:`n{1}`n`nUse it as body {2}?`nIf you choose [{3}], no body is added. Add it again with another body ID.", "Ten plik już istnieje:`n{1}`n`nUżyć go jako treści {2}?`nJeśli wybierzesz [{3}], treść nie zostanie dodana. Dodaj ją ponownie z innym ID."],
        ["settings.bodyUseMoved", "본문 {1} 의 HTML 파일이 그 사이 생기거나 바뀌었습니다:`n{2}`n`n지금 있는 이 파일을 본문 {1} (으)로 쓸까요?", "The HTML file for body {1} appeared or changed in the meantime:`n{2}`n`nUse this file as body {1}?", "Plik HTML treści {1} pojawił się lub zmienił w międzyczasie:`n{2}`n`nUżyć tego pliku jako treści {1}?"],
        ["settings.bodyCreateFile", "본문 {1} 에 쓰기로 한 파일이 없어졌습니다. 빈 파일을 새로 만들까요?", "The file chosen for body {1} is gone. Create a new empty file?", "Pliku wybranego dla treści {1} już nie ma. Utworzyć nowy pusty plik?"],
        ["settings.bodyWaits", "적용 전", "Not applied", "Niezastosowana"],
        ["settings.bodyApplyFirst", "본문 {1} 은(는) 아직 적용하지 않았습니다. [{2}] 탭에서 [{3}] 을 누른 뒤에 내용을 넣을 수 있습니다.", "Body {1} is not applied yet. Click [{3}] on the [{2}] tab first, then fill it in.", "Treść {1} nie została jeszcze zastosowana. Najpierw kliknij [{3}] na karcie [{2}], a potem ją uzupełnij."],
        ["settings.bodyDeleted", "본문 {1} 을(를) 목록에서 뺐습니다. HTML 파일은 지우지 않습니다. [{2}] 탭에서 [{3}] 을 눌러야 쓰입니다.", "Body {1} was removed from the list. Its HTML file is kept. The change takes effect after you click [{3}] on the [{2}] tab.", "Treść {1} usunięto z listy. Plik HTML pozostaje. Zmiana zadziała po kliknięciu [{3}] na karcie [{2}]."],
        ; --- 적용 · 버리기 ---
        ["settings.applyNothing", "적용할 변경이 없습니다.", "There is nothing to apply.", "Nie ma nic do zastosowania."],
        ["settings.applyErrors", "틀린 칸이 {1}개 있어 적용할 수 없습니다.`n`n{2}", "Cannot apply: wrong cells: {1}.`n`n{2}", "Nie można zastosować: błędne komórki: {1}.`n`n{2}"],
        ["settings.applyHead", "고친 것을 적용하면 이렇게 바뀝니다.`n`n", "Applying your edits changes the following.`n`n", "Zastosowanie zmian spowoduje następujące zmiany.`n`n"],
        ["settings.applyFiles", "새로 만드는 빈 본문 파일: {1}`n", "New empty body files: {1}`n", "Nowe puste pliki treści: {1}`n"],
        ["settings.applyRefused", "이대로는 쓸 수 없는 설정이라 적용하지 않았습니다. 편집하던 것은 그대로 있습니다.`n`n{1}", "These settings cannot be used, so nothing was applied. Your edits are still here.`n`n{1}", "Tych ustawień nie można użyć, więc nic nie zastosowano. Twoje zmiany pozostały.`n`n{1}"],
        ["settings.applyStale", "편집을 시작한 뒤에 설정 파일이 바뀌어 적용할 수 없습니다. 아무것도 바꾸지 않았습니다.`n`n트레이 메뉴에서 설정을 다시 읽은 뒤 다시 고쳐 주세요.", "The settings files changed after you started editing, so the edits cannot be applied. Nothing was changed.`n`nReload the settings from the tray menu and edit again.", "Pliki ustawień zmieniły się po rozpoczęciu edycji, więc nie można zastosować zmian. Niczego nie zmieniono.`n`nWczytaj ustawienia ponownie z menu w zasobniku i edytuj jeszcze raz."],
        ["settings.applyBodyMoved", "새 본문 {1} 의 HTML 파일 사정이 그 사이 바뀌었습니다. 다시 확인해 주세요.", "The HTML file for the new body {1} changed in the meantime. Please check it again.", "Plik HTML nowej treści {1} zmienił się w międzyczasie. Sprawdź go ponownie."],
        ["settings.discardAsk", "적용하지 않은 편집이 있습니다. 계속하면 사라집니다.`n{1}`n`n버리고 계속할까요?", "You have edits that are not applied. They will be lost if you continue.`n{1}`n`nDiscard them and continue?", "Masz niezastosowane zmiany. Jeśli będziesz kontynuować, zostaną utracone.`n{1}`n`nOdrzucić je i kontynuować?"],
        ["settings.discardOnRestart", "`n`n★ 적용하지 않은 편집이 있습니다. 다시 시작하면 사라집니다.", "`n`n★ You have edits that are not applied. They will be lost when the app restarts.", "`n`n★ Masz niezastosowane zmiany. Zostaną utracone po ponownym uruchomieniu."],
        ; --- 수신자 그룹 탭 ---
        ["settings.btnGroupAdd", "그룹 추가", "Add group", "Dodaj grupę"],
        ["settings.btnAddressAdd", "주소 추가", "Add address", "Dodaj adres"],
        ["settings.groupNamePrompt", "그룹 이름 (메뉴의 그룹 칸에 적을 이름):", "Group name (the name you type in the menu's group cells):", "Nazwa grupy (wpisywana w komórkach grup w menu):"],
        ["settings.grpCounts", "적용 안 한 변경: 그룹 주소 {1}", "Not applied yet: addresses {1}", "Niezastosowane: adresy {1}"],
        ["settings.grpCountsMenus", " · 메뉴 편집도 있음", " · menu edits too", " · także zmiany w menu"],
        ["settings.grpMenusOnly", "적용 안 한 메뉴 편집이 있음", "Menu edits not applied yet", "Niezastosowane zmiany w menu"],
        ["settings.grpErrorAt", "그룹 {1} 의 {2}번째 줄 '{3}': {4}", "Group {1}, row {2}, '{3}': {4}", "Grupa {1}, wiersz {2}, '{3}': {4}"],
        ["settings.grpNeedsAddress", "(주소 필요)", "(needs address)", "(brak adresu)"],
        ["settings.grpNeedsCount", "주소가 필요한 그룹 {1}개 - 왼쪽에서 그룹을 고르고 [{2}] 를 누르세요. 넣을 때까지 그 그룹을 쓰는 메뉴는 전달되지 않습니다.", "Groups that need addresses: {1} - pick the group on the left and click [{2}]. Until then, menus that use these groups do not forward.", "Grupy wymagające adresów: {1} - wybierz grupę po lewej i kliknij [{2}]. Do tego czasu menu z tymi grupami nie przekazują wiadomości."]
    ]

    ; 한 줄(선언)이 너무 길면 AutoHotkey 가 받지 않는다 ("Declaration too long").
    ; 그래서 몇 덩어리로 나누고, Rows 가 이어 붙여 한 번만 만든다.
    static _all := ""
    static Rows {
        get {
            if !IsObject(StringsSettings._all) {
                out := []
                for part in [StringsSettings.Part1, StringsSettings.Part2, StringsSettings.Part3, StringsSettings.Part4, StringsSettings.Part5, StringsSettings.Part6] {
                    for row in part
                        out.Push(row)
                }
                StringsSettings._all := out
            }
            return StringsSettings._all
        }
    }
}
