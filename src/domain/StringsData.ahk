#Requires AutoHotkey v2.0

; ==============================================================================
; domain/StringsData.ahk - 화면 글자 표 (설정 폴더 · 표 읽기 · 발행 · 검사). 키 -> [ko, en, pl]
;
; 계층: L1 도메인. 순수 자료. 조회는 I18n 이 한다 (I18n.Sources 에 이 클래스가 있다).
;
; - 쓰는 곳: app\SettingsPublisher.ahk, app\CandidateCheck.ahk, app\Repository.ahk,
;   app\SettingsStore.ahk, infra\CsvStore.ahk, infra\AppPaths.ahk.
; - 키 이름: data.이름 만 쓴다.
; - EnglishDefault: 폴란드어 칸을 비워 둘 수 있다 - 비우면 영어가 보인다.
; - 한국어 글은 예전 코드의 글자와 **똑같이** 둔다 (시험이 한국어 조각을 찾는다).
; - csv* 열쇠의 {1} 은 "경로: " 머리말이거나 빈 글자다 (CsvStore.ReadTable 이 붙인다).
; - val* 열쇠의 {1} 은 설정 이름이다 ("ForwardKey: ..." 처럼 앞에 붙는다).
; ==============================================================================

class StringsData {
    static EnglishDefault := true

    ; --- 설정 발행 (SettingsPublisher) ---
    static Part1 := [
        ["data.reloadRequired", "설정 적용이 완료되지 않았습니다. 적용이 끝난 뒤 트레이에서 [설정 다시 읽기]를 눌러 주세요."
            , "Settings have not finished loading. When the update finishes, reload settings from the tray."
            , "Po zakończeniu aktualizacji ponownie wczytaj ustawienia z menu zasobnika."],
        ["data.changedFile", "파일이 바뀌어 적용을 중단했습니다. 다시 읽어 확인해 주세요. {1}"
            , "A file changed. Reload and review it before applying. {1}"
            , "Plik został zmieniony. Wczytaj go ponownie i sprawdź przed zastosowaniem. {1}"],
        ["data.menuColumnsLost", "저장한 메뉴 표에서 to_emails와 cc_emails가 사라졌습니다. 두 열과 주소를 복원해 주세요."
            , "The saved menu table lost to_emails and cc_emails. Restore both columns and their addresses."
            , "Brakuje kolumn to_emails i cc_emails. Przywróć obie kolumny wraz z adresami."],
        ["data.writeBusy", "다른 작업이 설정을 저장 중입니다. 잠시 후 다시 시도해 주세요."
            , "Another operation is saving settings. Try again shortly."
            , "Trwa zapisywanie ustawień. Spróbuj ponownie za chwilę."],
        ["data.recEmpty"
            , "기록이 비어 있습니다: {1}"
            , "The record is empty: {1}"
            , ""],
        ["data.pubNoDir"
            , "설정 폴더를 찾을 수 없습니다."
            , "The settings folder was not found."
            , "Nie znaleziono folderu ustawień."],
        ["data.pubNoTables"
            , "갈아 끼울 표가 없습니다."
            , "There are no tables to replace."
            , ""],
        ["data.pubReadPending"
            , "하던 일의 기록을 읽을 수 없습니다.`n`n{1}"
            , "The record of the unfinished job cannot be read.`n`n{1}"
            , ""],
        ["data.pubStageFail"
            , "새 설정을 준비하지 못했습니다. 설정은 그대로입니다.`n`n{1}"
            , "The new settings could not be prepared. Your settings are unchanged.`n`n{1}"
            , "Nie udało się przygotować nowych ustawień. Ustawienia pozostały bez zmian.`n`n{1}"],
        ["data.pubStageMissing"
            , "준비한 설정에 {1} 이 없습니다. 설정은 그대로입니다."
            , "The prepared settings do not contain {1}. Your settings are unchanged."
            , ""],
        ["data.pubHashFail"
            , "{1} 의 지문을 구하지 못했습니다. 설정은 그대로입니다.`n`n{2}"
            , "Could not compute the fingerprint of {1}. Your settings are unchanged.`n`n{2}"
            , ""],
        ["data.pubSnapFail"
            , "직전 설정을 남기지 못해 멈췄습니다. 설정은 그대로입니다.`n`n{1}"
            , "Stopped because the previous settings could not be saved. Your settings are unchanged.`n`n{1}"
            , "Zatrzymano, bo nie udało się zachować poprzednich ustawień. Ustawienia pozostały bez zmian.`n`n{1}"],
        ["data.pubSnapNone"
            , "직전 설정을 남기지 못해 멈췄습니다. 되돌릴 자리가 없는 채로 덮어쓰지 않습니다. 설정은 그대로입니다."
            , "Stopped because the previous settings could not be saved. Nothing is overwritten without a place to go back to. Your settings are unchanged."
            , ""],
        ["data.pubPendingWriteFail"
            , "하던 일을 적어 두지 못해 멈췄습니다. 설정은 그대로입니다.`n`n{1}"
            , "Stopped because the job record could not be written. Your settings are unchanged.`n`n{1}"
            , ""],
        ["data.whyEmpty"
            , "기록이 비어 있습니다."
            , "The record is empty."
            , ""],
        ["data.whyNoName"
            , "기록에 이름 없는 표가 있습니다."
            , "The record has a table without a name."
            , ""],
        ["data.whyUnsafe"
            , "들여놓을 수 없는 이름입니다: {1}"
            , "This name cannot be installed: {1}"
            , ""],
        ["data.whyDup"
            , "기록에 같은 이름이 두 번 있습니다: {1}"
            , "The record lists the same name twice: {1}"
            , ""],
        ["data.whyNoStaged"
            , "준비해 둔 {1} 가 없습니다."
            , "The prepared {1} is missing."
            , ""],
        ["data.whyNoHash"
            , "{1} 의 지문이 기록에 없습니다."
            , "The record has no fingerprint for {1}."
            , ""],
        ["data.whyChanged"
            , "준비해 둔 {1} 가 그 사이에 바뀌었습니다. 아직 아무것도 들여놓지 않았습니다."
            , "The prepared {1} changed in the meantime. Nothing has been installed yet."
            , ""],
        ["data.whyMoveFail"
            , "{1} 을 들여놓지 못했습니다: {2}"
            , "Could not install {1}: {2}"
            , ""],
        ["data.whyMismatch"
            , "{1} 이 준비한 것과 다릅니다."
            , "{1} differs from what was prepared."
            , ""],
        ["data.whyAppliedFail"
            , "적용 기록을 쓰지 못했습니다: {1}"
            , "Could not write the applied record: {1}"
            , ""],
        ["data.pubPendingKept"
            , "설정은 다 들여놓았습니다. 그런데 하던 일의 기록을 지우지 못했습니다.`n`n    {1}`n`n준비해 둔 파일은 그대로 두었습니다. 앱을 다시 켜면 같은 내용으로 한 번 더 마무리하고 기록을 지웁니다 (여러 번 해도 결과는 같습니다). 계속 안 되면 그 파일을 손으로 지워 주세요."
            , "All settings were installed, but the record of the job could not be deleted.`n`n    {1}`n`nThe prepared files were left in place. When you restart the app it finishes once more with the same content and deletes the record (repeating is harmless). If it keeps failing, delete that file by hand."
            , ""],
        ["data.recoverBroken"
            , "하던 일의 기록이 깨져 있습니다. 설정을 건드리지 않았습니다.`n`n{1}`n`n{2}`n`npresets\_snapshots 에서 가장 최근 한 벌을 설정 폴더로 옮겨 되돌리신 뒤, 그 기록 파일을 지워 주세요."
            , "The record of the unfinished job is damaged. Your settings were not touched.`n`n{1}`n`n{2}`n`nMove the most recent set from presets\_snapshots back into the settings folder, then delete that record file."
            , ""],
        ["data.pendingMsg"
            , "앞서 하던 설정 적용이 끝나지 않았습니다.`n`n앱을 다시 켜면 이어서 마무리합니다. 그 전에는 새로 적용하지 않습니다.`n`n{1}"
            , "The previous settings update did not finish.`n`nRestarting the app finishes it. Until then no new update is applied.`n`n{1}"
            , "Poprzednia zmiana ustawień nie została dokończona.`n`nPonowne uruchomienie aplikacji dokończy ją. Do tego czasu nowa zmiana nie zostanie zastosowana.`n`n{1}"],
        ["data.stuckHead"
            , "설정을 바꾸는 중에 멈췄습니다.`n`n    {1}`n`n표 네 장이 섞여 있을 수 있으므로 **아무것도 더 건드리지 않았습니다.** 자동으로 되돌리지도 않았습니다 - 되돌리다 실패하면 수습할 자리가 없어지기 때문입니다.`n`n**앱을 다시 켜면 하던 일을 이어서 마무리합니다.** 먼저 그렇게 해 보십시오.`n`n그만두고 직전 설정으로 돌아가시려면:`n`n"
            , "Stopped while changing the settings.`n`n    {1}`n`nThe four tables may be mixed, so **nothing more was touched.** It was not rolled back automatically either - if a rollback failed there would be nothing left to recover from.`n`n**Restarting the app finishes the job.** Try that first.`n`nTo give up and return to the previous settings:`n`n"
            , ""],
        ["data.stuckStep1Snap"
            , "    1. 이 폴더의 파일을 설정 폴더로 옮기십시오.`n`n    {1}"
            , "    1. Move the files in this folder into the settings folder.`n`n    {1}"
            , ""],
        ["data.stuckStep1Generic"
            , "    1. presets\_snapshots 에서 가장 최근 한 벌을 설정 폴더로 옮기십시오."
            , "    1. Move the most recent set from presets\_snapshots into the settings folder."
            , ""],
        ["data.stuckStep2"
            , "    2. 그다음 이 파일을 지우십시오."
            , "    2. Then delete this file."
            , ""],
        ["data.stuckStateFile"
            , "    설정 폴더\{1}\{2}"
            , "    (settings folder)\{1}\{2}"
            , ""],
        ["data.stuckTail"
            , "★ 2번을 하지 않으면, 다시 켤 때 앱이 하던 일을 이어서 **방금 되돌리신 것을 다시 덮습니다.** 1번보다 먼저 지우지도 마십시오 - 그 사이에 멈추면 섞인 표를 붙잡아 줄 것이 없습니다."
            , "★ If you skip step 2, the app resumes the job on the next start and **overwrites what you just restored.** Do not delete the file before step 1 either - if something stops in between, nothing holds the mixed tables."
            , ""]
    ]

    ; --- 들여놓기 전 검사 · 설정 폴더 읽기 · 파일 이름 (CandidateCheck · Repository · AppPaths) ---
    static Part2 := [
        ["data.candNone"
            , "들여놓을 설정이 없습니다."
            , "There are no settings to install."
            , "Brak ustawień do zastosowania."],
        ["data.candCheckStuck"
            , "설정을 검사하다 막혔습니다. 들여놓지 않았습니다.`n`n{1}`n`n값이 그 칸에 맞지 않을 때 이렇게 됩니다 - 예를 들어 enabled 칸에 0/1 이 아닌 글자가 들어간 경우입니다."
            , "The check of the settings was interrupted. Nothing was installed.`n`n{1}`n`nThis happens when a value does not fit its column - for example text other than 0/1 in the enabled column."
            , "Sprawdzanie ustawień zostało przerwane. Nic nie zostało zastosowane.`n`n{1}`n`nTak się dzieje, gdy wartość nie pasuje do kolumny - na przykład tekst inny niż 0/1 w kolumnie enabled."],
        ["data.candRefs"
            , "표끼리 참조가 맞지 않아 들여놓지 않았습니다.`n`n{1}`n----`n메뉴가 가리키는 그룹은 수신자 그룹에, 본문은 이메일 본문에 있어야 합니다."
            , "Nothing was installed because the tables do not reference each other correctly.`n`n{1}`n----`nThe groups a menu points to must exist in the recipient groups, and its bodies in the email bodies."
            , "Nic nie zostało zastosowane, bo tabele nie odwołują się do siebie poprawnie.`n`n{1}`n----`nGrupy wskazane w menu muszą istnieć w grupach odbiorców, a treści w treściach e-maili."],
        ["data.candNoBody"
            , "본문 HTML 파일이 없어 들여놓지 않았습니다.`n`n"
            , "Nothing was installed because body HTML files are missing.`n`n"
            , "Nic nie zostało zastosowane, bo brakuje plików HTML treści.`n`n"],
        ["data.candNoBodyTail"
            , "`n----`n둘 중 하나를 하시면 됩니다.`n    1. 그 HTML 파일을 설정 폴더의 bodies 안에 넣으세요.`n    2. bodies 시트의 file_name 을 가지고 있는 HTML 이름으로 고치세요.`n`n지금 들여놓으면 단축키를 누를 때 본문을 찾지 못해 실패합니다.`n`n★ 새 본문을 더하시는 길은 이렇습니다 - 먼저 그 줄을 enabled 0 으로 두고 읽어오신 뒤, 설정 창의 [HTML 직접 수정] 으로 글을 만들고, 그다음 통합문서에서 1 로 바꿔 다시 읽어오세요."
            , "`n----`nDo one of the following.`n    1. Put that HTML file into the bodies folder inside the settings folder.`n    2. Change file_name on the bodies sheet to the name of an HTML file you have.`n`nIf you install now, the body will not be found when you press the shortcut and it will fail.`n`n★ To add a new body: first keep that row at enabled 0 and import, create the text with [Edit HTML] in the settings window, then set it to 1 in the workbook and import again."
            , "`n----`nWykonaj jedną z tych czynności.`n    1. Umieść ten plik HTML w folderze bodies w folderze ustawień.`n    2. Zmień file_name w arkuszu bodies na nazwę posiadanego pliku HTML.`n`nJeśli zastosujesz teraz, po naciśnięciu skrótu treść nie zostanie znaleziona i operacja się nie powiedzie.`n`n★ Aby dodać nową treść: najpierw zostaw ten wiersz z enabled 0 i zaimportuj, utwórz tekst przez [Edit HTML] w oknie ustawień, potem zmień na 1 w skoroszycie i zaimportuj ponownie."],
        ["data.candGroupBad"
            , "수신자 그룹(emailGroup)의 그룹 ID 를 쓸 수 없습니다: {1}`n`n{2}"
            , "This group ID in the recipient groups (emailGroup) cannot be used: {1}`n`n{2}"
            , "Tego identyfikatora grupy z grup odbiorców (emailGroup) nie można użyć: {1}`n`n{2}"],
        ["data.candBodyBad"
            , "bodies 시트의 본문 ID 를 쓸 수 없습니다: {1}`n`n{2}"
            , "The body ID on the bodies sheet cannot be used: {1}`n`n{2}"
            , "Identyfikatora treści z arkusza bodies nie można użyć: {1}`n`n{2}"],
        ["data.gidSemi"
            , "그룹 ID 에는 세미콜론과 탭을 쓸 수 없습니다. 받는 사람 칸이 그 글자로 여러 값을 나누기 때문입니다."
            , "A group ID cannot contain a semicolon or a tab, because the recipients column uses them to separate several values."
            , "Identyfikator grupy nie może zawierać średnika ani tabulatora, bo kolumna odbiorców używa ich do rozdzielania wartości."],
        ["data.gidComma"
            , "그룹 ID 에는 쉼표를 쓸 수 없습니다. 받는 사람 칸이 그 글자로도 여러 값을 나눕니다."
            , "A group ID cannot contain a comma, because the recipients column also separates values with it."
            , "Identyfikator grupy nie może zawierać przecinka, bo kolumna odbiorców rozdziela nim wartości."],
        ["data.gidEmail"
            , "그룹 ID 를 이메일 주소 모양으로 지을 수 없습니다. 받는 사람 칸에서 주소와 구별되지 않습니다."
            , "A group ID cannot look like an email address. It could not be told apart from an address in the recipients column."
            , "Identyfikator grupy nie może wyglądać jak adres e-mail. W kolumnie odbiorców nie dałoby się go odróżnić od adresu."],
        ["data.gidHidden"
            , "그룹 ID 에 줄바꿈이나 눈에 보이지 않는 글자가 들어 있습니다. 그 칸을 지우고 이름을 다시 적으세요."
            , "The group ID contains a line break or an invisible character. Clear the cell and type the name again."
            , "Identyfikator grupy zawiera podział wiersza lub niewidoczny znak. Wyczyść komórkę i wpisz nazwę ponownie."],
        ["data.candLostGroup"
            , "그룹 {1} 은(는) 메뉴 {2}줄이 쓰는데 주소가 모두 사라집니다. 주소를 넣거나, 그 메뉴를 끄거나 지우세요."
            , "Group {1} is used by {2} menu row(s) but would have no addresses left. Add an address, or turn off or delete those menus."
            , "Grupy {1} używają wiersze menu ({2}), a nie zostałby w niej żaden adres. Dodaj adres albo wyłącz lub usuń te menu."],
        ["data.candAddrHidden"
            , "{1}주소에 눈에 보이지 않는 글자([U+200B] 같은 꼴로 표시)가 들어 있습니다: {2}`n`n그 칸을 지우고 주소를 다시 적으세요."
            , "{1}An address contains an invisible character (shown as a code such as [U+200B]): {2}`n`nClear the cell and type the address again."
            , "{1}Adres zawiera niewidoczny znak (pokazany jako kod, np. [U+200B]): {2}`n`nWyczyść komórkę i wpisz adres ponownie."],
        ["data.bidNone"
            , "NONE 은 '본문 없음' 을 뜻하는 예약어입니다. 다른 ID 를 쓰세요."
            , "NONE is a reserved word meaning 'no body'. Use a different ID."
            , "NONE jest słowem zastrzeżonym oznaczającym 'brak treści'. Użyj innego ID."],
        ["data.repReloadInvalid"
            , "설정 검증에 실패해 기존 설정을 유지합니다.`n{1}"
            , "The settings failed validation, so the existing settings are kept.`n{1}"
            , "Ustawienia nie przeszły walidacji, więc zachowano dotychczasowe.`n{1}"],
        ["data.repTableMissing"
            , "{1}: 설정 폴더에 없습니다."
            , "{1}: not in the settings folder."
            , ""],
        ["data.repBodiesUnreadable"
            , "bodies 표를 읽을 수 없어 bodies\ 밖의 본문은 확인하지 못했습니다."
            , "The bodies table could not be read, so bodies outside bodies\ were not checked."
            , ""],
        ["data.repWriteBlocked"
            , "설정 파일을 쓰는 중에 막혔습니다.`n`n{1}`n{2}"
            , "Writing the settings file was blocked.`n`n{1}`n{2}"
            , ""],
        ["data.repNoSettings"
            , "설정 파일을 찾지 못했습니다.`n`n표 네 장이 다 있어야 합니다. 없는 것:{1}`n`n폴더: {2}`n`n옛 쉼표 형식(.csv)은 더 이상 읽지 않습니다. 탭으로 나눈 .tsv 로 바꿔 주세요.`n`n★ 폴더에 menus.tsv · emailGroup_default.tsv 처럼 **옛 이름**의 표가 보이면, 앱이 이름을 바꾸려다 막힌 것입니다. 엑셀에서 그 파일을 열어 두셨다면 닫고 앱을 다시 실행해 주세요. 그 파일이 지금 쓰시는 설정입니다 - **지우지 마십시오.**"
            , "The settings files were not found.`n`nAll four tables must be present. Missing:{1}`n`nFolder: {2}`n`nThe old comma format (.csv) is no longer read. Convert them to tab-separated .tsv files.`n`n★ If you see tables with **old names** in the folder, such as menus.tsv or emailGroup_default.tsv, the app was blocked while renaming them. If you have that file open in Excel, close it and restart the app. That file is the settings you are using now - **do not delete it.**"
            , "Nie znaleziono plików ustawień.`n`nWymagane są wszystkie cztery tabele. Brakuje:{1}`n`nFolder: {2}`n`nStary format z przecinkami (.csv) nie jest już odczytywany. Zamień je na pliki .tsv rozdzielane tabulatorami.`n`n★ Jeśli w folderze widać tabele ze **starymi nazwami**, np. menus.tsv lub emailGroup_default.tsv, aplikacja została zablokowana podczas zmiany nazw. Jeśli masz ten plik otwarty w Excelu, zamknij go i uruchom aplikację ponownie. Ten plik to ustawienia, których teraz używasz - **nie usuwaj go.**"],
        ["data.seedCopyFailed"
            , "설정 폴더에 처음 쓸 파일을 만들지 못했습니다.`n`n폴더: {1}`n`n{2}`n`n이 폴더에 쓸 수 있는지 확인한 뒤 프로그램을 다시 켜세요."
            , "The first settings files could not be created.`n`nFolder: {1}`n`n{2}`n`nCheck that this folder can be written to, then start the program again."
            , "Nie udało się utworzyć pierwszych plików ustawień.`n`nFolder: {1}`n`n{2}`n`nSprawdź, czy w tym folderze można zapisywać, i uruchom program ponownie."],
        ["data.repMissingRequired"
            , "필수 파일이 없습니다: {1}"
            , "A required file is missing: {1}"
            , "Brakuje wymaganego pliku: {1}"],
        ["data.repEmptyList"
            , "{1} 이(가) 없어 빈 목록으로 읽었습니다."
            , "{1} does not exist, so it was read as an empty list."
            , ""],
        ["data.repReadFail"
            , "{1} 을(를) 읽지 못했습니다:{2}"
            , "Could not read {1}:{2}"
            , "Nie udało się odczytać {1}:{2}"],
        ["data.nameEmpty"
            , "이름을 적어 주세요."
            , "Please enter a name."
            , "Wpisz nazwę."],
        ["data.nameLong"
            , "이름이 너무 깁니다. 40자 안으로 적어 주세요."
            , "The name is too long. Use at most 40 characters."
            , "Nazwa jest za długa. Użyj najwyżej 40 znaków."],
        ["data.nameChar"
            , "파일 이름에 쓸 수 없는 글자입니다: {1}"
            , "This character cannot be used in a file name: {1}"
            , "Tego znaku nie można użyć w nazwie pliku: {1}"],
        ["data.nameDot"
            , "이름 앞이나 뒤에 점을 둘 수 없습니다. 윈도우가 조용히 지웁니다."
            , "A name cannot start or end with a dot. Windows silently removes it."
            , "Nazwa nie może zaczynać się ani kończyć kropką. Windows po cichu ją usuwa."],
        ["data.nameReserved"
            , "그 이름은 앱이 씁니다. 다른 이름을 적어 주세요."
            , "The app uses that name. Please enter a different one."
            , "Ta nazwa jest używana przez aplikację. Wpisz inną."],
        ["data.seedMissing"
            , "처음 쓸 예시 파일이 없습니다. 프로그램을 다시 설치하세요.`n`n{1}"
            , "The files for a first start are missing. Reinstall the program.`n`n{1}"
            , "Brakuje plików potrzebnych do pierwszego uruchomienia. Zainstaluj program ponownie.`n`n{1}"]
    ]

    ; --- 표 읽기 (CsvStore) · 설정 값 검사 (SettingsStore) ---
    static Part3 := [
        ["data.csvNoFile"
            , "파일이 없습니다: {1}"
            , "The file does not exist: {1}"
            , "Plik nie istnieje: {1}"],
        ["data.csvCantOpen"
            , "파일을 열 수 없습니다: {1}"
            , "The file cannot be opened: {1}"
            , "Nie można otworzyć pliku: {1}"],
        ["data.csvReadShort"
            , "파일을 끝까지 읽지 못했습니다: {1}"
            , "The file could not be read to the end: {1}"
            , ""],
        ["data.csvReplaceFail"
            , "파일 교체에 실패했습니다 (ReplaceFile={1}, MoveFileEx={2}): {3}"
            , "Replacing the file failed (ReplaceFile={1}, MoveFileEx={2}): {3}"
            , "Nie udało się zastąpić pliku (ReplaceFile={1}, MoveFileEx={2}): {3}"],
        ["data.csvMoveFail"
            , "파일 이동에 실패했습니다 ({1}): {2}"
            , "Moving the file failed ({1}): {2}"
            , "Nie udało się przenieść pliku ({1}): {2}"],
        ["data.csvTableEmpty"
            , "{1}표가 비어 있습니다."
            , "{1}The table is empty."
            , "{1}Tabela jest pusta."],
        ["data.csvNoRows"
            , "{1}표에 행이 없습니다."
            , "{1}The table has no rows."
            , "{1}Tabela nie ma wierszy."],
        ["data.csvNoHeaderNames"
            , "{1}헤더 행에 열 이름이 없습니다."
            , "{1}The header row has no column names."
            , "{1}Wiersz nagłówka nie ma nazw kolumn."],
        ["data.csvHeaderBlank"
            , "{1}헤더의 {2}번째 칸이 비어 있습니다. 열 이름이 빠지면 그 뒤의 자료가 한 칸씩 밀려 다른 열로 읽힙니다.`n그 칸에 열 이름을 적거나, 그 열을 통째로 지워 주세요."
            , "{1}Header cell {2} is empty. Without a column name, the data after it shifts by one cell and is read as another column.`nEnter a column name in that cell, or delete the whole column."
            , "{1}Komórka nagłówka {2} jest pusta. Bez nazwy kolumny dane za nią przesuwają się o jedną komórkę i są odczytywane jako inna kolumna.`nWpisz nazwę kolumny w tej komórce albo usuń całą kolumnę."],
        ["data.csvHeaderDup"
            , "{1}헤더에 중복된 열 이름이 있습니다: '{2}'"
            , "{1}The header has a duplicate column name: '{2}'"
            , "{1}Nagłówek zawiera zduplikowaną nazwę kolumny: '{2}'"],
        ["data.csvHeaderUnderscore"
            , "{1}열 이름을 '__' 로 시작할 수 없습니다: '{2}'`n이 이름은 프로그램이 내부 표시로 쓰므로, 그대로 두면 그 열의 값이 조용히 사라집니다. 다른 이름으로 바꿔 주세요."
            , "{1}A column name cannot start with '__': '{2}'`nThe program uses such names as internal marks, so the values of that column would silently disappear. Please rename it."
            , "{1}Nazwa kolumny nie może zaczynać się od '__': '{2}'`nProgram używa takich nazw jako znaczników wewnętrznych, więc wartości tej kolumny po cichu by zniknęły. Zmień nazwę."],
        ["data.csvOpenQuote"
            , "{1}닫히지 않은 따옴표가 있습니다."
            , "{1}There is a quotation mark that is never closed."
            , "{1}Jest cudzysłów, który nie został zamknięty."],
        ["data.encRefusal"
            , "인코딩을 확정할 수 없어 읽기를 중단했습니다.`n`n    {1}`n`nBOM 이 없고 UTF-8 로도 유효하지 않습니다. 엑셀이 ANSI(cp1250 · cp949)로 저장한 것 같습니다. 추측해서 바꾸면 내용이 깨진 채 영구 저장되므로 아무것도 바꾸지 않았습니다. 설정 파일은 그대로입니다.`n`n----`n둘 중 하나를 하시면 됩니다.`n`n    1. 그 파일을 엑셀에서 열어 [다른 이름으로 저장] 에서 형식을 CSV UTF-8 로 골라 저장하세요.`n       ★ 그러면 엑셀이 이름 끝을 .csv 로 바꿉니다. 저장한 뒤 **이름을 다시 .tsv 로 바꿔 주세요.**`n          설정 폴더의 .csv 는 앱이 읽지 않습니다. 고쳐도 아무 일도 일어나지 않고, 나중에 치울 파일로 보여 드립니다.`n       쉼표로 저장돼도 앱이 알아서 읽고, 다음 [엑셀에서 읽어오기] 때 탭으로 다시 씁니다.`n    2. 또는 설정 폴더의 presets\_snapshots 에서 가장 최근 한 벌을 설정 폴더로 옮겨 되돌리세요."
            , "Reading was stopped because the encoding cannot be determined.`n`n    {1}`n`nThe file has no BOM and is not valid UTF-8. Excel probably saved it as ANSI (cp1250 / cp949). Guessing would save garbled content permanently, so nothing was changed. Your settings file is untouched.`n`n----`nDo one of the following.`n`n    1. Open that file in Excel, choose [Save As], pick the CSV UTF-8 format and save.`n       ★ Excel then changes the name to end in .csv. After saving, **rename it back to .tsv.**`n          The app does not read .csv files in the settings folder. Editing them has no effect, and they are later offered as files to clean up.`n       Even if it is saved with commas, the app reads it, and the next [Import from Excel] writes it back with tabs.`n    2. Or move the most recent set from presets\_snapshots in the settings folder back into the settings folder."
            , "Odczyt przerwano, bo nie można ustalić kodowania.`n`n    {1}`n`nPlik nie ma BOM i nie jest poprawnym UTF-8. Excel prawdopodobnie zapisał go jako ANSI (cp1250 / cp949). Zgadywanie zapisałoby uszkodzoną treść na stałe, więc nic nie zmieniono. Plik ustawień pozostał bez zmian.`n`n----`nWykonaj jedną z tych czynności.`n`n    1. Otwórz ten plik w Excelu, wybierz [Zapisz jako], format CSV UTF-8 i zapisz.`n       ★ Excel zmieni wtedy końcówkę nazwy na .csv. Po zapisaniu **zmień nazwę z powrotem na .tsv.**`n          Aplikacja nie odczytuje plików .csv w folderze ustawień. Ich edycja nic nie zmienia, a później są proponowane do posprzątania.`n       Nawet zapisany z przecinkami plik zostanie odczytany, a następny [Importuj z Excela] zapisze go z tabulatorami.`n    2. Albo przenieś najnowszy zestaw z presets\_snapshots do folderu ustawień."],
        ["data.encRefusalCands"
            , "인코딩을 확정할 수 없어 읽기를 중단했습니다.`n`n    {1}`n`nBOM 이 없고 UTF-8 로도 유효하지 않습니다. 엑셀이 ANSI(cp1250 · cp949)로 저장한 것 같습니다. 추측해서 바꾸면 내용이 깨진 채 영구 저장되므로 아무것도 바꾸지 않았습니다. 설정 파일은 그대로입니다.`n`n이렇게 읽으면 이런 글이 됩니다. 어느 것이 맞는지 보세요.`n`n{2}`n----`n둘 중 하나를 하시면 됩니다.`n`n    1. 그 파일을 엑셀에서 열어 [다른 이름으로 저장] 에서 형식을 CSV UTF-8 로 골라 저장하세요.`n       ★ 그러면 엑셀이 이름 끝을 .csv 로 바꿉니다. 저장한 뒤 **이름을 다시 .tsv 로 바꿔 주세요.**`n          설정 폴더의 .csv 는 앱이 읽지 않습니다. 고쳐도 아무 일도 일어나지 않고, 나중에 치울 파일로 보여 드립니다.`n       쉼표로 저장돼도 앱이 알아서 읽고, 다음 [엑셀에서 읽어오기] 때 탭으로 다시 씁니다.`n    2. 또는 설정 폴더의 presets\_snapshots 에서 가장 최근 한 벌을 설정 폴더로 옮겨 되돌리세요."
            , "Reading was stopped because the encoding cannot be determined.`n`n    {1}`n`nThe file has no BOM and is not valid UTF-8. Excel probably saved it as ANSI (cp1250 / cp949). Guessing would save garbled content permanently, so nothing was changed. Your settings file is untouched.`n`nThis is how it looks when read that way. Check which one is right.`n`n{2}`n----`nDo one of the following.`n`n    1. Open that file in Excel, choose [Save As], pick the CSV UTF-8 format and save.`n       ★ Excel then changes the name to end in .csv. After saving, **rename it back to .tsv.**`n          The app does not read .csv files in the settings folder. Editing them has no effect, and they are later offered as files to clean up.`n       Even if it is saved with commas, the app reads it, and the next [Import from Excel] writes it back with tabs.`n    2. Or move the most recent set from presets\_snapshots in the settings folder back into the settings folder."
            , "Odczyt przerwano, bo nie można ustalić kodowania.`n`n    {1}`n`nPlik nie ma BOM i nie jest poprawnym UTF-8. Excel prawdopodobnie zapisał go jako ANSI (cp1250 / cp949). Zgadywanie zapisałoby uszkodzoną treść na stałe, więc nic nie zmieniono. Plik ustawień pozostał bez zmian.`n`nTak wygląda treść odczytana w ten sposób. Sprawdź, która jest właściwa.`n`n{2}`n----`nWykonaj jedną z tych czynności.`n`n    1. Otwórz ten plik w Excelu, wybierz [Zapisz jako], format CSV UTF-8 i zapisz.`n       ★ Excel zmieni wtedy końcówkę nazwy na .csv. Po zapisaniu **zmień nazwę z powrotem na .tsv.**`n          Aplikacja nie odczytuje plików .csv w folderze ustawień. Ich edycja nic nie zmienia, a później są proponowane do posprzątania.`n       Nawet zapisany z przecinkami plik zostanie odczytany, a następny [Importuj z Excela] zapisze go z tabulatorami.`n    2. Albo przenieś najnowszy zestaw z presets\_snapshots do folderu ustawień."],
        ["data.valNotNumber"
            , "{1}: 숫자가 아닌 값 '{2}'"
            , "{1}: not a number: '{2}'"
            , "{1}: to nie jest liczba: '{2}'"],
        ["data.valRange"
            , "{1}: 범위({2}~{3})를 벗어난 값 '{4}'"
            , "{1}: value '{4}' is outside the range ({2}~{3})"
            , "{1}: wartość '{4}' jest poza zakresem ({2}~{3})"],
        ["data.valNotBool"
            , "{1}: true/false 로 읽을 수 없는 값 '{2}'"
            , "{1}: cannot be read as true/false: '{2}'"
            , "{1}: nie można odczytać jako true/false: '{2}'"],
        ["data.valNotInList"
            , "{1}: 허용 목록에 없는 값 '{2}'"
            , "{1}: not in the list of allowed values: '{2}'"
            , "{1}: wartość spoza listy dozwolonych: '{2}'"],
        ["data.valSendKey"
            , "{1}: 발송 키로 해석되는 값 '{2}' (거부)"
            , "{1}: '{2}' is read as a send key (rejected)"
            , "{1}: '{2}' jest odczytywane jako klawisz wysyłania (odrzucono)"],
        ["data.valKeyNotAllowed"
            , "{1}: 허용되지 않는 키 '{2}'"
            , "{1}: key not allowed: '{2}'"
            , "{1}: niedozwolony klawisz: '{2}'"],
        ["data.valNewline"
            , "{1}: 줄바꿈이 들어 있는 값"
            , "{1}: the value contains a line break"
            , "{1}: wartość zawiera znak nowej linii"],
        ["data.valDefaulted"
            , " - 기본값 '{1}' 사용"
            , " - using default '{1}'"
            , ""],
        ["data.valClamped"
            , " - {1} 로 조정"
            , " - adjusted to {1}"
            , ""]
    ]

    ; 한 줄(선언)이 너무 길면 AutoHotkey 가 받지 않는다 ("Declaration too long").
    ; 그래서 덩어리로 나누고, Rows 가 이어 붙여 한 번만 만든다.
    static _all := ""
    static Rows {
        get {
            if !IsObject(StringsData._all) {
                out := []
                for part in [StringsData.Part1, StringsData.Part2, StringsData.Part3] {
                    for row in part
                        out.Push(row)
                }
                StringsData._all := out
            }
            return StringsData._all
        }
    }
}
