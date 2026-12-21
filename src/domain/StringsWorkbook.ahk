#Requires AutoHotkey v2.0

; ==============================================================================
; domain/StringsWorkbook.ahk - 화면 글자 표 (엑셀 통합문서 · 되돌리기). 키 -> [ko, en, pl]
;
; 계층: L1 도메인. 순수 자료. 조회는 I18n 이 한다 (I18n.Sources 에 이 클래스가 있다).
;
; - 쓰는 곳: app\WorkbookService.ahk, domain\WorkbookSchema.ahk, infra\ExcelBridge.ahk,
;   app\SnapshotRestore.ahk.
; - ★ 시트 이름 · 열 이름 · 백업 안내문(판별 표식)은 **번역하지 않는다** - 이 표에 넣지 않는다.
; - 키 이름: wb.이름 만 쓴다.
; - EnglishDefault: 폴란드어 칸을 비워 둘 수 있다 - 비우면 영어가 보인다.
; ==============================================================================

class StringsWorkbook {
    static EnglishDefault := true
    static _all := ""

    ; --- ExcelBridge (던지는 오류) · WorkbookService · WorkbookSchema ---
    static Part1 := [
        ["wb.noWorkbook"
            , "통합문서가 없습니다: {1}"
            , "The workbook does not exist: {1}"
            , "Skoroszyt nie istnieje: {1}"],
        ["wb.openInExcel"
            , "통합문서가 지금 엑셀에서 열려 있습니다.`n`n    {1}`n`n엑셀에서 저장하고 닫은 뒤 다시 눌러 주세요. 저장하지 않은 수정은 파일에 들어 있지 않으므로, 닫지 않고 읽으면 고치신 것이 빠집니다."
            , "The workbook is open in Excel right now.`n`n    {1}`n`nSave and close it in Excel, then try again. Edits that were not saved are not in the file, so reading it without closing would miss your changes."
            , "Skoroszyt jest teraz otwarty w programie Excel.`n`n    {1}`n`nZapisz go i zamknij w programie Excel, a potem spróbuj ponownie. Niezapisane zmiany nie są w pliku, więc odczyt bez zamknięcia pominąłby Twoje poprawki."],
        ["wb.openInExcelShort"
            , "통합문서가 지금 엑셀에서 열려 있습니다. 저장하고 닫아 주세요."
            , "The workbook is open in Excel right now. Please save and close it."
            , ""],
        ["wb.noCreatePath"
            , "통합문서를 만들 경로가 없습니다."
            , "There is no path to create the workbook at."
            , ""],
        ["wb.createOpenInExcel"
            , "그 통합문서가 지금 엑셀에서 열려 있습니다.`n`n    {1}`n`n엑셀에서 닫은 뒤 다시 눌러 주세요."
            , "That workbook is open in Excel right now.`n`n    {1}`n`nClose it in Excel, then try again."
            , "Ten skoroszyt jest teraz otwarty w programie Excel.`n`n    {1}`n`nZamknij go w programie Excel i spróbuj ponownie."],
        ["wb.createFailed"
            , "통합문서를 만들지 못했습니다.`n`n    {1}`n`n원래 오류: {2}"
            , "Could not create the workbook.`n`n    {1}`n`nOriginal error: {2}"
            , ""],
        ["wb.createFailedTemp"
            , "통합문서를 만들지 못했습니다.`n`n    {1}`n`n원래 오류: {2}`n`n만들다 만 임시 파일을 지우지 못했습니다. 직접 지워 주세요:`n    {3}"
            , "Could not create the workbook.`n`n    {1}`n`nOriginal error: {2}`n`nThe temporary file could not be removed. Please delete it yourself:`n    {3}"
            , "Nie udało się utworzyć skoroszytu.`n`n    {1}`n`nPierwotny błąd: {2}`n`nNie udało się usunąć pliku tymczasowego. Usuń go ręcznie:`n    {3}"],
        ["wb.createTargetExistsTemp"
            , "통합문서를 만드는 사이에 같은 이름의 파일이 생겼습니다. 덮어쓰지 않았습니다.`n`n    {1}`n`n만들어 둔 임시 파일은 지우지 못했습니다. 직접 지워 주세요:`n    {2}"
            , "A file with the same name appeared while the workbook was being created. It was not overwritten.`n`n    {1}`n`nThe temporary file could not be removed. Please delete it yourself:`n    {2}"
            , "W trakcie tworzenia skoroszytu pojawił się plik o tej samej nazwie. Nie został nadpisany.`n`n    {1}`n`nNie udało się usunąć pliku tymczasowego. Usuń go ręcznie:`n    {2}"],
        ["wb.exportTargetChanged"
            , "내보내는 사이에 대상 파일이 바뀌었습니다. 파일을 확인한 뒤 다시 내보내 주세요.`n    {1}"
            , "The destination file changed during export. Check the file, then export again.`n    {1}"
            , "Plik docelowy zmienił się podczas eksportu. Sprawdź plik i ponów eksport.`n    {1}"],
        ["wb.createTargetExists"
            , "통합문서를 만드는 사이에 같은 이름의 파일이 생겼습니다. 덮어쓰지 않았습니다.`n`n    {1}`n`n그 파일이 맞는지 확인하고, 아니면 옮긴 뒤 다시 눌러 주세요."
            , "A file with the same name appeared while the workbook was being created. It was not overwritten.`n`n    {1}`n`nCheck that it is the right file; if not, move it away and try again."
            , "W trakcie tworzenia skoroszytu pojawił się plik o tej samej nazwie. Nie został nadpisany.`n`n    {1}`n`nSprawdź, czy to właściwy plik; jeśli nie, przenieś go i spróbuj ponownie."],
        ["wb.excelStartFailed"
            , "엑셀을 시작할 수 없습니다.`n`n엑셀이 설치되어 있는지, 그리고 다른 프로그램이 엑셀을 자동으로 여는 것을 회사 정책이 막고 있지 않은지 확인해 주세요.`n`n원래 오류: {1}"
            , "Excel could not be started.`n`nCheck that Excel is installed and that company policy does not block other programs from starting Excel automatically.`n`nOriginal error: {1}"
            , "Nie można uruchomić programu Excel.`n`nSprawdź, czy Excel jest zainstalowany i czy zasady firmy nie blokują automatycznego uruchamiania programu Excel.`n`nOryginalny błąd: {1}"],
        ["wb.excelNoResponse"
            , "엑셀을 시작할 수 없습니다. 엑셀이 응답하지 않았습니다."
            , "Excel could not be started. Excel did not respond."
            , ""],
        ["wb.openFailed"
            , "통합문서를 열지 못했습니다.`n`n    {1}`n`n암호가 걸렸거나, 파일이 손상됐거나, 엑셀이 [보호된 보기] 로 열려고 하는 경우입니다.`n`n원래 오류: {2}"
            , "Could not open the workbook.`n`n    {1}`n`nThis happens when it is password-protected, the file is damaged, or Excel is trying to open it in [Protected View].`n`nOriginal error: {2}"
            , "Nie można otworzyć skoroszytu.`n`n    {1}`n`nTak bywa, gdy jest chroniony hasłem, plik jest uszkodzony lub Excel próbuje otworzyć go w [Widoku chronionym].`n`nOryginalny błąd: {2}"],
        ["wb.openFailedShort"
            , "통합문서를 열지 못했습니다: {1}"
            , "Could not open the workbook: {1}"
            , ""],
        ["wb.tooManyRows"
            , "{1} 시트에 자료가 너무 많습니다 ({2}행). {3}행까지 읽습니다.`n아래쪽에 실수로 들어간 값이 없는지 보세요 - 한 칸만 있어도 거기까지가 자료 범위가 됩니다."
            , "Sheet {1} has too much data (row {2}). Only up to row {3} is read.`nCheck for a stray value further down - even one cell makes the data range reach that far."
            , ""],
        ["wb.strayColumn"
            , "{1} 시트의 {2}열에 제목 없이 값만 있습니다.`n`n1행에 열 제목을 적어 주시거나, 그 열의 값을 지워 주세요.`n제목이 없으면 그 열을 읽지 않으므로, 그대로 두면 적어 두신 값이 조용히 사라집니다."
            , "Column {2} of sheet {1} has values but no header.`n`nEnter a column title in row 1, or clear the values in that column.`nWithout a title the column is not read, so the values you entered would silently disappear."
            , "W kolumnie {2} arkusza {1} są wartości bez nagłówka.`n`nWpisz nagłówek kolumny w wierszu 1 albo usuń wartości z tej kolumny.`nBez nagłówka kolumna nie jest odczytywana, więc wpisane wartości zniknęłyby po cichu."],
        ["wb.rangeFailed"
            , "{1} 시트의 범위를 잡지 못했습니다: {2}"
            , "Could not select the range of sheet {1}: {2}"
            , ""],
        ["wb.hasFormula"
            , "{1} 시트에 수식이 있습니다.`n`n설정은 적어 둔 글자여야 합니다. 수식은 열 때마다 값이 달라질 수 있어서 그대로 받지 않습니다.`n`n그 칸을 복사해 [값 붙여넣기] 로 바꾼 뒤 다시 저장해 주세요."
            , "Sheet {1} contains formulas.`n`nSettings must be plain typed text. A formula can give a different value each time the file is opened, so it is not accepted as is.`n`nCopy those cells and replace them with [Paste Values], then save again."
            , "Arkusz {1} zawiera formuły.`n`nUstawienia muszą być zwykłym tekstem. Formuła może dawać inną wartość przy każdym otwarciu pliku, więc nie jest przyjmowana.`n`nSkopiuj te komórki i zastąp je poleceniem [Wklej wartości], a potem zapisz ponownie."],
        ["wb.readSheetFailed"
            , "{1} 시트를 읽지 못했습니다: {2}"
            , "Could not read sheet {1}: {2}"
            , ""],
        ["wb.tooManyCols"
            , "머리글이 {1}열까지 있습니다. {2}열까지만 읽습니다.`n오른쪽 끝에 실수로 들어간 값이 없는지 보세요 - 한 칸만 있어도 거기까지가 머리글 범위가 됩니다."
            , "The header row extends to column {1}. Only up to column {2} is read.`nCheck for a stray value at the far right - even one cell makes the header range reach that far."
            , ""],
        ; --- PackageService (공유 파일) ---
        ["wb.pkgCreateFailed"
            , "공유 파일을 만들지 못했습니다.`n`n{1}"
            , "Could not create the share file.`n`n{1}"
            , "Nie udało się utworzyć pliku udostępniania.`n`n{1}"],
        ["wb.pkgNoBody"
            , "본문 {1} 의 HTML 파일이 없습니다: {2}"
            , "The HTML file of body {1} is missing: {2}"
            , "Brak pliku HTML treści {1}: {2}"],
        ["wb.pkgNotHtml"
            , "본문 {1} 의 파일은 HTML(.htm · .html)이 아니어서 공유 파일에 담을 수 없습니다: {2}"
            , "The file of body {1} is not HTML (.htm / .html), so it cannot go into a share file: {2}"
            , "Plik treści {1} nie jest plikiem HTML (.htm / .html), więc nie można go udostępnić: {2}"],
        ["wb.pkgSameName"
            , "이름이 같은 본문 파일 둘의 글이 서로 다릅니다: {1}`n`n이메일 본문 탭에서 한쪽을 지우고, 다른 본문 ID 로 새로 추가해 주세요."
            , "Two body files with the same name have different text: {1}`n`nDelete one of them on the Email bodies tab and add it again with a different body ID."
            , "Dwa pliki treści o tej samej nazwie mają różny tekst: {1}`n`nUsuń jedną z nich na karcie Treści e-maili i dodaj ponownie z innym ID treści."],
        ["wb.pkgMissing"
            , "파일이 없습니다.`n`n    {1}"
            , "The file does not exist.`n`n    {1}"
            , "Plik nie istnieje.`n`n    {1}"],
        ["wb.pkgNotOurs"
            , "이 앱이 만든 공유 파일이 아닙니다."
            , "This is not a share file created by this app."
            , "To nie jest plik udostępniania utworzony przez tę aplikację."],
        ["wb.pkgNewer"
            , "더 새로운 판의 앱이 만든 공유 파일입니다. 이 앱을 먼저 업데이트해 주세요."
            , "This share file was created by a newer version of the app. Please update this app first."
            , "Ten plik udostępniania utworzyła nowsza wersja aplikacji. Najpierw zaktualizuj tę aplikację."],
        ["wb.pkgTooBig"
            , "공유 파일은 {1} MB 까지 됩니다. 본문에 든 큰 그림을 줄여 주세요."
            , "A share file can be up to {1} MB. Make the large pictures in the email bodies smaller."
            , "Plik udostępniania może mieć do {1} MB. Zmniejsz duże obrazy w treściach e-maili."],
        ["wb.pkgDamaged"
            , "공유 파일이 손상되었거나 내용이 바뀌었습니다. 설정은 그대로입니다. 보낸 사람에게 다시 받아 주세요."
            , "The share file is damaged or was altered. Your settings are unchanged. Ask the sender for the file again."
            , "Plik udostępniania jest uszkodzony lub zmieniony. Ustawienia pozostały bez zmian. Poproś nadawcę o ponowne przesłanie pliku."],
        ["wb.pkgTableBad"
            , "공유 파일의 표 {1} 을(를) 읽을 수 없습니다. 설정은 그대로입니다.{2}"
            , "Table {1} in the share file cannot be read. Your settings are unchanged.{2}"
            , "Nie można odczytać tabeli {1} w pliku udostępniania. Ustawienia pozostały bez zmian.{2}"],
        ["wb.noPath"
            , "통합문서 경로가 없습니다."
            , "There is no workbook path."
            , ""],
        ["wb.missingWorkbook"
            , "엑셀 파일이 없습니다.`n`n    {1}"
            , "The Excel file does not exist.`n`n    {1}"
            , "Plik Excela nie istnieje.`n`n    {1}"],
        ["wb.missingSheets"
            , "통합문서에 시트가 없습니다: {1}`n`n시트 이름을 바꾸거나 지우셨는지 보세요. 이름은 그대로 두셔야 합니다. 따로 만드신 시트는 그냥 두어도 됩니다 - 읽지 않습니다."
            , "The workbook is missing sheets: {1}`n`nCheck whether you renamed or deleted them. The names must stay as they are. Sheets you added yourself can stay - they are not read."
            , "W skoroszycie brakuje arkuszy: {1}`n`nSprawdź, czy nie zmieniono ich nazw ani ich nie usunięto. Nazwy muszą pozostać bez zmian. Dodane przez Ciebie arkusze mogą zostać - nie są odczytywane."],
        ["wb.fingerprintFailedWhy"
            , "통합문서의 지문을 구하지 못해 멈췄습니다. 설정은 그대로입니다.`n`n{1}"
            , "Stopped because the workbook fingerprint could not be computed. Your settings are unchanged.`n`n{1}"
            , ""],
        ["wb.fingerprintFailed"
            , "통합문서의 지문을 구하지 못해 멈췄습니다. 설정은 그대로입니다."
            , "Stopped because the workbook fingerprint could not be computed. Your settings are unchanged."
            , ""],
        ["wb.changedWhileReading"
            , "읽는 사이에 통합문서가 바뀌었습니다 (엑셀이나 동기화 프로그램이 저장했을 수 있습니다). 설정은 그대로입니다. 잠시 뒤 다시 시도하세요."
            , "The workbook changed while it was being read (Excel or a sync tool may have saved it). Your settings are unchanged. Try again in a moment."
            , "Skoroszyt zmienił się w trakcie odczytu (mógł go zapisać Excel lub narzędzie synchronizacji). Ustawienia pozostały bez zmian. Spróbuj ponownie za chwilę."],
        ["wb.sheetUnreadable"
            , "{1} 시트({2})를 읽지 못했습니다.`n`n{3}"
            , "Could not read sheet {1} ({2}).`n`n{3}"
            , ""],
        ["wb.sheetHasErrors"
            , "{1} 시트({2})에 고칠 줄이 있습니다:"
            , "Sheet {1} ({2}) has rows to fix:"
            , "Arkusz {1} ({2}) zawiera wiersze do poprawy:"],
        ["wb.headerOnly"
            , "값이 같은 상태에서 빈 열의 제목만 바꾼 내용은 반영되지 않았습니다."
            , "Changes to empty column headers alone were not applied."
            , "Zmiany samych nagłówków pustych kolumn nie zostały zastosowane."],
        ["wb.cellValueError"
            , "{1} 시트 {2} 셀에 엑셀 오류 값이 있습니다. 값을 고친 뒤 저장하고 닫아 주세요."
            , "Cell {2} on sheet {1} contains an Excel error value. Correct it, then save and close the workbook."
            , "Komórka {2} w arkuszu {1} zawiera wartość błędu Excela. Popraw ją, zapisz i zamknij skoroszyt."],
        ["wb.exportRangeTooLarge"
            , "{1} 시트의 {2}행·{3}열은 내보낼 수 없습니다. 머리글을 포함해 최대 {4}행·{5}열까지 지원합니다."
            , "Sheet {1} cannot be exported with {2} rows and {3} columns. The limit, including headers, is {4} rows and {5} columns."
            , "Arkusza {1} z {2} wierszami i {3} kolumnami nie można wyeksportować. Limit wraz z nagłówkami wynosi {4} wierszy i {5} kolumn."],
        ["wb.cellTooLong"
            , "{1} 시트 {2} 셀의 값이 너무 깁니다. 엑셀에 기록할 때 {3}자를 넘는 값은 내보낼 수 없습니다."
            , "Cell {2} on sheet {1} is too long. Values that exceed {3} characters when written to Excel cannot be exported."
            , "Wartość w komórce {2} arkusza {1} jest za długa. Przy zapisie do Excela nie może przekraczać {3} znaków."],
        ["wb.warnExtraHeaderLost"
            , "{1} 시트에 줄이 없어서 '{2}' 열 제목이 사라집니다. 그 시트에 줄을 한 줄이라도 두시면 제목이 남습니다."
            , "Sheet {1} has no rows, so the column title '{2}' will be lost. Keep at least one row in that sheet and the title is kept."
            , "Arkusz {1} nie ma wierszy, więc nagłówek kolumny '{2}' zniknie. Zostaw w arkuszu choć jeden wiersz, a nagłówek zostanie."],
        ["wb.warnOverflow"
            , "{1} 시트 {2}행: 머리글보다 칸이 많습니다 ({3}). 그 칸은 읽지 않았습니다."
            , "Sheet {1}, row {2}: more cells than headers ({3}). Those cells were not read."
            , "Arkusz {1}, wiersz {2}: komórek jest więcej niż nagłówków ({3}). Te komórki nie zostały odczytane."],
        ["wb.unknownSheet"
            , "모르는 시트입니다: {1}"
            , "Unknown sheet: {1}"
            , ""],
        ["wb.headersUnreadable"
            , "{1} 시트의 머리글을 읽지 못했습니다."
            , "Could not read the headers of sheet {1}."
            , ""],
        ["wb.missingColumns"
            , "{1} 시트({2})에 꼭 있어야 하는 열이 없습니다: {3}`n1행의 열 제목을 지우거나 바꾸셨는지 보세요. 제목은 그대로 두셔야 합니다."
            , "Sheet {1} ({2}) is missing required columns: {3}`nCheck whether you deleted or renamed a column title in row 1. The titles must stay as they are."
            , "W arkuszu {1} ({2}) brakuje wymaganych kolumn: {3}`nSprawdź, czy nie usunięto lub nie zmieniono nagłówka kolumny w wierszu 1. Nagłówki muszą pozostać bez zmian."]
    ]

    ; --- SnapshotRestore ---
    static Part2 := [
        ["wb.snapNoDataDir"
            , "설정 폴더를 찾을 수 없습니다."
            , "The settings folder could not be found."
            , ""],
        ["wb.snapNotFound"
            , "되돌릴 한 벌을 찾을 수 없습니다.`n`n    {1}"
            , "The backup set to restore could not be found.`n`n    {1}"
            , "Nie znaleziono zestawu kopii do przywrócenia.`n`n    {1}"],
        ["wb.snapIncomplete"
            , "그 한 벌은 온전하지 않습니다. 표가 없습니다: {1}`n`n    {2}`n`n다른 한 벌을 고르시거나, 그 폴더에 네 장이 다 있는지 보세요. 모자란 한 벌로 되돌리면 설정이 섞입니다."
            , "That backup set is incomplete. Missing tables: {1}`n`n    {2}`n`nPick another set, or check that all four tables are in that folder. Restoring an incomplete set would mix settings."
            , "Ten zestaw kopii jest niekompletny. Brakujące tabele: {1}`n`n    {2}`n`nWybierz inny zestaw lub sprawdź, czy w folderze są wszystkie cztery tabele. Przywrócenie niekompletnego zestawu pomieszałoby ustawienia."],
        ["wb.snapCheckFailed"
            , "그 한 벌을 검사하다 막혔습니다. 아무것도 바꾸지 않았습니다.`n`n{1}"
            , "Checking that backup set failed. Nothing was changed.`n`n{1}"
            , ""],
        ["wb.snapUnusable"
            , "그 한 벌은 지금 쓸 수 없습니다. 아무것도 바꾸지 않았습니다.`n`n{1}"
            , "That backup set cannot be used right now. Nothing was changed.`n`n{1}"
            , "Tego zestawu kopii nie można teraz użyć. Nic nie zostało zmienione.`n`n{1}"],
        ["wb.snapShadowLine"
            , "    {1}  가  {2}  을 가립니다"
            , "    {1} hides {2}"
            , ""],
        ["wb.snapShadowed"
            , "되돌려도 읽히지 않는 본문이 있어 멈췄습니다.`n`n{1}`n이 앱은 설정 폴더 뿌리의 파일을 `"bodies`" 안의 같은 이름보다 먼저 씁니다. 그래서 되돌려 놓아도 뿌리의 파일이 계속 읽힙니다.`n`n뿌리에 있는 그 파일들을 다른 이름으로 바꾸거나 다른 폴더로 옮기신 뒤 다시 눌러 주세요. 지금은 아무것도 바꾸지 않았습니다."
            , "Stopped because some bodies would not be read even after restoring.`n`n{1}`nThis app uses a file in the root of the settings folder before a file of the same name inside `"bodies`". So after restoring, the root file would still be read.`n`nRename those root files or move them to another folder, then try again. Nothing was changed."
            , ""],
        ["wb.snapTableUnreadable"
            , "그 한 벌의 {1} 를 읽지 못했습니다. 아무것도 바꾸지 않았습니다.`n`n{2}"
            , "Could not read {1} in that backup set. Nothing was changed.`n`n{2}"
            , ""],
        ["wb.snapTableErrors"
            , "그 한 벌의 {1} 에 고칠 줄이 있습니다. 아무것도 바꾸지 않았습니다:"
            , "{1} in that backup set has rows to fix. Nothing was changed:"
            , ""],
        ["wb.sumTables"
            , "표 {1}장이 달라집니다 (네 장을 함께 들여놓습니다)."
            , "{1} table(s) will change (all four tables are restored together)."
            , "Zmieni się tabel: {1} (wszystkie cztery tabele są przywracane razem)."],
        ["wb.sumBodies"
            , "본문 {1}개를 되돌립니다"
            , "{1} body file(s) will be restored"
            , "Zostanie przywróconych treści: {1}"],
        ["wb.sumBodiesAdded"
            , "({1}개는 지금 없어서 새로 놓입니다)"
            , "({1} of them do not exist now and will be created)"
            , "({1} z nich obecnie nie istnieje i zostanie utworzonych)"],
        ["wb.sumNoBodies"
            , "본문은 달라지는 것이 없습니다."
            , "No body files will change."
            , "Żadna treść się nie zmieni."],
        ["wb.sumKept"
            , "★ 그 한 벌에 없는 본문 {1}개는 그대로 둡니다 (지우지 않습니다)."
            , "* {1} body file(s) that are not in that set are left as they are (not deleted)."
            , "* Treści niewystępujące w tym zestawie ({1}) pozostają bez zmian (nie są usuwane)."],
        ["wb.filesDiffer"
            , "★ 저장된 설정 파일과 전달 기능이 지금 쓰는 설정이 서로 다릅니다. 받아들이면 둘 다 새 내용으로 맞춥니다 (파일을 직접 고치셨다면 그 내용은 자동 백업에만 남습니다)."
            , "★ The saved settings files and the settings forwarding is using now are different. If you accept, both are set to the new content (if you edited the files yourself, your edits remain only in the automatic backup)."
            , "★ Zapisane pliki ustawień różnią się od ustawień używanych teraz przez przekazywanie. Po zaakceptowaniu oba będą miały nową treść (jeśli pliki były zmieniane ręcznie, te zmiany zostaną tylko w automatycznej kopii)."],
        ["wb.filesAhead"
            , "★ 저장된 설정 파일에는 이미 이 내용이 들어 있지만, 전달 기능은 아직 다른 설정을 쓰고 있습니다. 받아들이면 전달 기능도 이 내용을 씁니다."
            , "★ The saved settings files already have this content, but forwarding is still using different settings. If you accept, forwarding uses this content too."
            , "★ Zapisane pliki ustawień mają już tę treść, ale przekazywanie używa jeszcze innych ustawień. Po zaakceptowaniu przekazywanie też będzie używać tej treści."],
        ["wb.retryStart"
            , "★ 저장된 설정은 이 내용과 같지만 전달 기능이 시작되지 않았습니다. 받아들이면 전달 기능을 다시 시작해 봅니다."
            , "★ The saved settings are the same as this content, but forwarding has not started. If you accept, the app tries to start forwarding again."
            , "★ Zapisane ustawienia są takie same, ale przekazywanie nie zostało uruchomione. Po zaakceptowaniu aplikacja spróbuje uruchomić je ponownie."],
        ["wb.sumNoChange"
            , "달라지는 것이 없습니다."
            , "Nothing will change."
            , "Nic się nie zmieni."]
    ]

    static Rows {
        get {
            if !IsObject(StringsWorkbook._all) {
                out := []
                for part in [StringsWorkbook.Part1, StringsWorkbook.Part2] {
                    for row in part
                        out.Push(row)
                }
                StringsWorkbook._all := out
            }
            return StringsWorkbook._all
        }
    }
}
