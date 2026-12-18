#Requires AutoHotkey v2.0

; ==============================================================================
; domain/StringsDomain.ahk - 화면 글자 표 (규칙 · 검증 · 비교 · 업데이트 · OS 경계). 키 -> [ko, en, pl]
;
; 계층: L1 도메인. 순수 자료. 조회는 I18n 이 한다 (I18n.Sources 에 이 클래스가 있다).
;
; - 쓰는 곳: domain\MenuDraft · MenuTableView · TableDiff · Catalog · ActionRegistry · Models · HtmlTidy · UpdatePlan,
;   app\UpdateManager, infra\HttpClient · FileHasher · SignatureVerifier · ShellRunner ·
;   WindowDriver · HtmlClipboard · StartupManager.
; - 키 이름: dom.이름 만 쓴다.
; - EnglishDefault: 폴란드어 칸을 비워 둘 수 있다 - 비우면 영어가 보인다.
; - 줄이 길어 "Declaration too long" 이 나므로 Part 로 나눈다 (StringsSettings 와 같다).
; ==============================================================================

class StringsDomain {
    static EnglishDefault := true
    static Rows => StringsDomain._All()

    static _All() {
        out := []
        for part in [StringsDomain.PartDiff, StringsDomain.PartCatalog, StringsDomain.PartRecipients, StringsDomain.PartDraft, StringsDomain.PartInfra] {
            for row in part
                out.Push(row)
        }
        return out
    }

    ; --- TableDiff: 열 · 표 이름 · 줄 · 요약 · 경고 ---
    static PartDiff := [
        ["dom.colSeq", "누름 횟수", "Presses", "Liczba naciśnięć"],
        ["dom.colLevelName", "단계 이름", "Level name", "Nazwa poziomu"],
        ["dom.colLevel1", "1단 메뉴", "Level 1 menu", "Menu poziomu 1"],
        ["dom.colLevel2", "2단 메뉴", "Level 2 menu", "Menu poziomu 2"],
        ["dom.colToGroups", "받는 사람 그룹", "To groups", "Grupy Do"],
        ["dom.colToEmails", "받는 사람 주소", "To addresses", "Adresy Do"],
        ["dom.colCcGroups", "참조 그룹", "Cc groups", "Grupy DW"],
        ["dom.colCcEmails", "참조 주소", "Cc addresses", "Adresy DW"],
        ["dom.colBodyId", "본문", "Body", "Treść"],
        ["dom.colAction", "동작", "Action", "Akcja"],
        ["dom.colTarget", "대상", "Target", "Cel"],
        ["dom.colEnabled", "사용", "Enabled", "Włączone"],
        ["dom.colNote", "비고", "Note", "Uwagi"],
        ["dom.colGroupId", "그룹", "Group", "Grupa"],
        ["dom.colEmail", "이메일", "Email", "E-mail"],
        ["dom.colName", "이름", "Name", "Nazwa"],
        ["dom.colFileName", "파일", "File", "Plik"],
        ["dom.colDescription", "설명", "Description", "Opis"],
        ["dom.tblLevels", "단계", "Levels", "Poziomy"],
        ["dom.tblMenus", "메뉴", "Menus", "Menu"],
        ["dom.tblGroups", "수신자", "Recipients", "Odbiorcy"],
        ["dom.tblBodies", "본문", "Bodies", "Treści"],
        ["dom.descPress", "{1}번 누름", "{1} presses", "{1} naciśnięć"],
        ["dom.descSep", "구분선", "separator", "separator"],
        ["dom.sumAdd", "추가 {1}", "added {1}", "dodano {1}"],
        ["dom.sumDel", "삭제 {1}", "removed {1}", "usunięto {1}"],
        ["dom.sumMod", "수정 {1}", "changed {1}", "zmieniono {1}"],
        ["dom.sumMoved", "{1} 순서 바뀜", "{1} reordered", "{1}: zmieniona kolejność"],
        ["dom.sumNone", "달라진 것이 없습니다.", "Nothing has changed.", "Nic się nie zmieniło."],
        ["dom.hdrRemoved", "[없어지는 줄]", "[Rows that will be removed]", "[Wiersze do usunięcia]"],
        ["dom.hdrAdded", "[새로 생기는 줄]", "[Rows that will be added]", "[Wiersze do dodania]"],
        ["dom.hdrChanged", "[내용이 바뀌는 줄]", "[Rows whose content changes]", "[Wiersze ze zmienioną treścią]"],
        ["dom.hdrMoved", "[{1} 표의 줄 순서가 바뀌었습니다]", "[The row order of the {1} table has changed]", "[Kolejność wierszy w tabeli {1} się zmieniła]"],
        ["dom.moveNote", "메뉴에서는 줄 순서가 곧 화면에 보이는 순서입니다.", "In menus, the row order is the order shown on screen.", "W menu kolejność wierszy to kolejność widoczna na ekranie."],
        ["dom.hdrFlags", "[실수로 보이는 것]", "[Things that look like mistakes]", "[Rzeczy wyglądające na pomyłki]"],
        ["dom.showEmpty", "(빈 칸)", "(empty)", "(puste)"],
        ["dom.flagEmail", "이메일 형식이 아닙니다: {1} / {2}", "Not an email address: {1} / {2}", "To nie jest adres e-mail: {1} / {2}"],
        ["dom.flagExcelPrefix", "엑셀이 앞에 기호를 붙인 것 같습니다: {1}", "Excel seems to have added a symbol in front: {1}", "Excel chyba dodał znak na początku: {1}"],
        ["dom.flagFwdNoTo", "전달 줄인데 받는 사람이 비었습니다: {1}", "A forward row has no recipient: {1}", "Wiersz przekazania nie ma odbiorcy: {1}"],
        ["dom.flagNoFwdTo", "메일을 만들지 않는 줄에 받는 사람이나 참조가 적혀 있습니다: {1}", "A row that creates no mail has a recipient or Cc: {1}", "Wiersz nietworzący wiadomości ma odbiorcę lub DW: {1}"],
        ["dom.flagSeq", "누름 횟수가 숫자가 아닙니다: {1}", "The press count is not a number: {1}", "Liczba naciśnięć nie jest liczbą: {1}"],
        ["dom.flagFileEmpty", "파일 이름이 비었는데 본문 ID 로 이름을 만들 수 없습니다: {1}", "The file name is empty and cannot be built from the body ID: {1}", "Nazwa pliku jest pusta i nie można jej utworzyć z ID treści: {1}"],
        ["dom.flagFileOutside", "bodies 폴더 밖을 가리키는 파일 이름입니다: {1}", "The file name points outside the bodies folder: {1}", "Nazwa pliku wskazuje poza folder bodies: {1}"],
        ["dom.locLine", "{1}행", "line {1}", "wiersz {1}"],
        ["dom.repError", "오류: ", "Error: ", "Błąd: "],
        ["dom.repWarn", "경고: ", "Warning: ", "Ostrzeżenie: "],
        ["dom.tidyComments", "주석 {1}개", "{1} comments", "komentarze: {1}"],
        ["dom.tidyDataAttrs", "data- 속성 {1}개", "{1} data- attributes", "atrybuty data-: {1}"],
        ["dom.tidyStyles", "메일에 쓰이지 않는 스타일 {1}개", "{1} styles that mail does not use", "style nieużywane w poczcie: {1}"],
        ["dom.tidyTags", "메타 · 스크립트 태그 {1}개", "{1} meta / script tags", "znaczniki meta / script: {1}"]
    ]

    ; --- 받는 사람 칸 넷 (1.5.1): 칸 판정 · 주소 필요 그룹 · 옛 표 옮기기 · 받는 사람 변화 ---
    static PartRecipients := [
        ["dom.catEmailInGroupCell", "그룹 칸({3})의 '{1}' 은 주소입니다 - 주소는 같은 줄의 주소 칸({2})에 적으세요.", "'{1}' in the group cell ({3}) is an address - put addresses in the address cell ({2}) of the same row.", "'{1}' w komórce grupy ({3}) to adres - wpisz adresy w komórce adresów ({2}) tego samego wiersza."],
        ["dom.catBadAddrInGroupCell", "그룹 칸({3})의 '{1}' 은 그룹 이름도 온전한 주소도 아닙니다 - 주소라면 온전한 주소로 고치세요. 표에 {2} 열이 있으면 같은 줄의 그 칸에, 없으면 이 칸에 그대로 적습니다.", "'{1}' in the group cell ({3}) is neither a group name nor a complete address - if it is an address, complete it. If the table has a {2} column, put it in that cell of the same row; if not, keep it in this cell.", "'{1}' w komórce grupy ({3}) nie jest ani nazwą grupy, ani pełnym adresem - jeśli to adres, uzupełnij go. Jeśli tabela ma kolumnę {2}, wpisz go w tej komórce tego samego wiersza; jeśli nie, zostaw go w tej komórce."],
        ["dom.catHiddenChar", " 줄바꿈이나 눈에 보이지 않는 글자(⏎ · [U+200B] 같은 꼴로 표시)가 들어 있습니다 - 그 칸을 지우고 다시 적으세요. 여러 값은 세미콜론(;)으로 나눕니다.", " It contains a line break or an invisible character (shown as ⏎ or as a code such as [U+200B]) - clear the cell and type it again. Separate several values with a semicolon (;).", " Zawiera podział wiersza lub niewidoczny znak (pokazany jako ⏎ lub kod, np. [U+200B]) - wyczyść komórkę i wpisz wartość ponownie. Kilka wartości rozdziel średnikiem (;)."],
        ["dom.catNotEmail", "주소 칸({2})의 '{1}' 은 주소 모양이 아닙니다.", "'{1}' in the address cell ({2}) is not an email address.", "'{1}' w komórce adresów ({2}) nie jest adresem e-mail."],
        ["dom.catPendingItem", "{1} (메뉴 {2}줄)", "{1} ({2} menu rows)", "{1} (wiersze menu: {2})"],
        ["dom.catPendingGroups", "주소가 필요한 그룹이 {1}개 있습니다: {2}. 이 그룹을 쓰는 메뉴는 설정 창의 [수신자 그룹] 탭에서 주소를 넣을 때까지 전달되지 않습니다.", "{1} group(s) need addresses: {2}. Menus that use them will not forward until you add addresses on the Recipient groups tab of the settings window.", "Grupy wymagające adresów ({1}): {2}. Menu, które ich używają, nie przekażą wiadomości, dopóki nie dodasz adresów na karcie Grupy odbiorców w oknie ustawień."],
        ["dom.catGroupLooksEmail", "그룹 이름이 주소 모양입니다: {1} - 그룹으로 쓰이지만 이름만 보고는 주소와 구별할 수 없습니다. 이름을 바꾸는 것이 좋습니다.", "A group name looks like an address: {1} - it works as a group, but the name cannot be told apart from an address. Renaming it is recommended.", "Nazwa grupy wygląda jak adres: {1} - działa jako grupa, ale po nazwie nie da się jej odróżnić od adresu. Zalecana zmiana nazwy."],
        ["dom.arPendingGroup", "주소가 아직 없는 그룹입니다: {1}", "This group has no address yet: {1}", "Ta grupa nie ma jeszcze adresu: {1}"],
        ["dom.arPendingGroupHint", "설정 창의 [수신자 그룹] 탭에서 이 그룹의 주소를 넣으십시오.", "Add this group's addresses on the Recipient groups tab of the settings window.", "Dodaj adresy tej grupy na karcie Grupy odbiorców w oknie ustawień."],
        ["dom.migOneColumn", "메뉴 표에 {1} 열이 없습니다. to_emails 와 cc_emails 는 함께 있어야 합니다 - 빠진 열(1행 제목)을 더해 주세요. 한 열만 있는 채로 읽으면 그 칸의 주소가 조용히 빠집니다.", "The menu table has no {1} column. to_emails and cc_emails must both be present - add the missing column (title in row 1). Reading it with only one would silently drop those addresses.", "Tabela menu nie ma kolumny {1}. to_emails i cc_emails muszą występować razem - dodaj brakującą kolumnę (tytuł w wierszu 1). Odczyt z jedną kolumną po cichu pominąłby te adresy."],
        ["dom.migNotSame", "옛 모양 메뉴 표의 주소를 새 칸(to_emails · cc_emails)으로 옮기면 받는 사람이 달라지는 줄이 있어 표를 읽지 않았습니다: {1}. 그 줄의 받는 사람 칸을 확인해 주세요.", "The old-format menu table was not read: moving its addresses to the new cells (to_emails / cc_emails) would change the recipients of {1}. Check that row's recipient cells.", "Nie odczytano tabeli menu w starym formacie: przeniesienie adresów do nowych komórek (to_emails / cc_emails) zmieniłoby odbiorców: {1}. Sprawdź komórki odbiorców tego wiersza."],
        ["dom.rdHeader", "[받는 사람이 달라지는 메뉴]", "[Menus whose recipients change]", "[Menu ze zmienionymi odbiorcami]"],
        ["dom.rdNowSends", "이제 전달됩니다:", "Will now forward:", "Teraz przekaże:"],
        ["dom.rdChanged", "받는 사람이 바뀝니다:", "Recipients change:", "Zmiana odbiorców:"],
        ["dom.rdBlocked", "전달이 막힙니다:", "Forwarding will be blocked:", "Przekazanie zostanie zablokowane:"],
        ["dom.rdGone", "더 이상 전달하지 않는 메뉴:", "Menus that will no longer forward:", "Menu, które przestaną przekazywać:"],
        ["dom.rdTo", "받는 사람: {1}", "To: {1}", "Do: {1}"],
        ["dom.rdCc", "참조: {1}", "Cc: {1}", "DW: {1}"],
        ["dom.rdWhy", "막는 항목: {1}", "Blocked by: {1}", "Blokuje: {1}"],
        ["dom.rdStillBlocked", "(아직 막혀 있음 - 막는 항목: {1})", "(still blocked - blocked by: {1})", "(nadal zablokowane - blokuje: {1})"],
        ["dom.rdNoBody", "없는 본문 {1}", "missing body {1}", "brak treści {1}"],
        ["dom.rdNoBodyFile", "본문 파일 없음 {1}", "missing body file {1}", "brak pliku treści {1}"],
        ["dom.rdBadBodyFile", "본문 파일을 읽을 수 없음 {1}", "unreadable body file {1}", "nieczytelny plik treści {1}"],
        ["dom.rdUntilNow", "지금까지 받던 사람: {1}", "Received it until now: {1}", "Dotychczas otrzymywali: {1}"],
        ["dom.rdUntilNowCc", "지금까지 참조: {1}", "Cc until now: {1}", "Dotychczas DW: {1}"],
        ["dom.rdOnceFixed", "막힘이 풀리면 받는 사람: {1}", "To, once unblocked: {1}", "Do, po odblokowaniu: {1}"],
        ["dom.rdOnceFixedCc", "막힘이 풀리면 참조: {1}", "Cc, once unblocked: {1}", "DW, po odblokowaniu: {1}"],
        ["dom.rdStillBlockedWas", "(아직 막혀 있음 - 막는 항목: {1} → {2})", "(still blocked - blocked by: {1} → {2})", "(nadal zablokowane - blokuje: {1} → {2})"],
        ["dom.rdSideTo", "{1} (받는 사람)", "{1} (To)", "{1} (Do)"],
        ["dom.rdSideCc", "{1} (참조)", "{1} (Cc)", "{1} (DW)"],
        ["dom.rdMayGrow", "(지금 정해진 주소 기준 - 막는 그룹에 주소를 넣으면 달라질 수 있습니다)", "(addresses known so far - this can change when the blocking groups get addresses)", "(adresy znane teraz - może się zmienić, gdy grupy blokujące otrzymają adresy)"],
        ["dom.rdWasBlocked", "(이미 막혀 있던 메뉴 - 막는 항목: {1})", "(already blocked - blocked by: {1})", "(już zablokowane - blokuje: {1})"],
        ["dom.rdStopped", "설정 오류로 전달 기능이 꺼져 있음", "forwarding is off because of a settings error", "przekazywanie wyłączone z powodu błędu ustawień"],
        ["dom.rdStoppedNote", "★ 지금은 설정 오류로 전달 기능이 꺼져 있어 어느 메뉴도 전달되지 않습니다.", "★ Forwarding is off right now because of a settings error: no menu forwards.", "★ Przekazywanie jest teraz wyłączone z powodu błędu ustawień: żadne menu nie przekazuje."],
        ["dom.rdNone", "(없음)", "(none)", "(brak)"],
        ["dom.rdFailed", "받는 사람 변화를 계산하지 못했습니다: {1}", "Could not work out the recipient changes: {1}", "Nie udało się ustalić zmian odbiorców: {1}"]
    ]

    ; --- 메뉴 편집 사본 (MenuDraft · MenuTableView): 빨간 칸의 까닭 · 할 수 없는 일의 까닭 ---
    ;   칸 옆에 바로 보이므로 짧게 쓴다 (어느 줄 · 어느 칸인지는 화면이 앞에 붙인다).
    static PartDraft := [
        ["dom.drNoLevel1", "1단 메뉴가 비어 있습니다.", "The level 1 menu is empty.", "Menu poziomu 1 jest puste."],
        ["dom.drNoLevel2", "2단 메뉴가 비어 있습니다.", "The level 2 menu is empty.", "Menu poziomu 2 jest puste."],
        ["dom.drNameLong", "메뉴 이름이 너무 깁니다 ({1}자까지, & 는 두 글자로 셉니다).", "The menu name is too long (up to {1} characters, & counts as two).", "Nazwa menu jest za długa (do {1} znaków, & liczy się jako dwa)."],
        ["dom.drNameSep", "[sep] 은 구분선 표시라서 메뉴 이름으로 쓸 수 없습니다. 구분선은 [구분선 추가] 로 넣으세요.", "[sep] marks a separator and cannot be a menu name. Use [Add separator] instead.", "[sep] oznacza separator i nie może być nazwą menu. Użyj polecenia [Dodaj separator]."],
        ["dom.drNameSame", "지금 이름과 같습니다.", "This is the current name.", "To jest obecna nazwa."],
        ["dom.drDupItem", "같은 1단 · 2단 메뉴가 {1}번 줄에 이미 있습니다.", "Row {1} already has the same level 1 and level 2 menu.", "Wiersz {1} ma już to samo menu poziomu 1 i 2."],
        ["dom.drEmailInGroup", "'{1}' - 주소는 옆의 주소 칸에 적으세요.", "'{1}' - put addresses in the address cell next to this one.", "'{1}' - adresy wpisz w komórce adresów obok."],
        ["dom.drBadGroup", "'{1}' 은(는) 그룹 이름으로 쓸 수 없습니다.", "'{1}' cannot be used as a group name.", "'{1}' nie może być nazwą grupy."],
        ["dom.drNotEmail", "'{1}' 은(는) 주소 모양이 아닙니다.", "'{1}' is not an email address.", "'{1}' nie jest adresem e-mail."],
        ["dom.drNoAddress", "이메일 주소를 적으세요. 쓰지 않는 줄이면 지우세요.", "Enter an email address, or delete the row if you do not need it.", "Wpisz adres e-mail albo usuń wiersz, jeśli nie jest potrzebny."],
        ["dom.drDupEmail", "이 그룹에 이미 있는 주소입니다.", "This address is already in the group.", "Ten adres jest już w grupie."],
        ["dom.drHiddenEmail", "'{1}' - 보이지 않는 글자가 들어 있습니다. 지우고 다시 적으세요.", "'{1}' contains an invisible character. Clear the cell and type the address again.", "'{1}' zawiera niewidoczny znak. Wyczyść komórkę i wpisz adres ponownie."],
        ["dom.drGroupName", "그룹 이름이 비어 있습니다.", "The group name is empty.", "Nazwa grupy jest pusta."],
        ["dom.drGroupDup", "같은 그룹이 이미 있습니다: {1}", "This group already exists: {1}", "Taka grupa już istnieje: {1}"],
        ["dom.drNoTo", "받는 사람이 비었습니다 - 그룹이나 주소 중 하나는 있어야 합니다.", "There is no recipient - enter a group or an address.", "Brak odbiorcy - wpisz grupę lub adres."],
        ["dom.drNoBody", "없는 본문입니다: {1}", "This body does not exist: {1}", "Ta treść nie istnieje: {1}"],
        ["dom.drHiddenBody", "이 동작이 쓰지 않는 본문 칸에 없는 본문 {1} 이(가) 남아 있습니다. 동작을 전달로 바꿔 본문을 NONE 으로 고른 뒤 되돌리세요.", "The body cell, which this action does not use, still names the missing body {1}. Change the action to Forward, choose NONE as the body, then change it back.", "Komórka treści, której ta akcja nie używa, wciąż wskazuje nieistniejącą treść {1}. Zmień akcję na przekazanie, wybierz NONE jako treść, a potem przywróć akcję."],
        ["dom.drLockedBody", "이 줄에 없는 본문 {1} 이(가) 남아 있습니다. 화면에서 고칠 수 없는 동작이니 이 줄을 끄거나 지우거나, 엑셀에서 본문 칸을 비우세요.", "This row still names the missing body {1}. This action cannot be edited here: turn the row off, delete it, or clear its body cell in Excel.", "Ten wiersz wciąż wskazuje nieistniejącą treść {1}. Tej akcji nie można tu edytować: wyłącz lub usuń wiersz albo wyczyść komórkę treści w Excelu."],
        ["dom.drNeedBody", "넣을 본문을 고르세요.", "Choose the body to insert.", "Wybierz treść do wstawienia."],
        ["dom.drNoUrl", "열 주소가 비어 있습니다.", "The URL to open is empty.", "Adres URL do otwarcia jest pusty."],
        ["dom.drBadUrl", "열 주소는 http:// 또는 https:// 로 시작해야 합니다.", "The URL must start with http:// or https://.", "Adres URL musi zaczynać się od http:// lub https://."],
        ["dom.drBadAction", "모르는 동작입니다: {1}", "Unknown action: {1}", "Nieznana akcja: {1}"],
        ["dom.drRunCommand", "{1} (화면에서 새로 만들 수 없음)", "{1} (cannot be created here)", "{1} (nie można utworzyć tutaj)"],
        ["dom.drLevelName", "누름 횟수의 이름이 비어 있습니다.", "The level name is empty.", "Nazwa poziomu jest pusta."],
        ["dom.drLevelOff", "누름 횟수 {1} 이(가) 꺼져 있거나 없어서 켠 줄을 쓸 수 없습니다. 이 줄을 끄거나 지우세요.", "Level {1} is off or missing, so an enabled row cannot be used there. Turn this row off or delete it.", "Poziom {1} jest wyłączony lub nie istnieje, więc nie można tam użyć włączonego wiersza. Wyłącz lub usuń ten wiersz."],
        ["dom.drAddLevelOff", "마지막 누름 횟수 {1} 이(가) 꺼져 있어서 그다음 번호를 더할 수 없습니다. 먼저 지우거나 엑셀에서 켜세요.", "The last level ({1}) is off, so the next number cannot be added. Delete it first or turn it on in Excel.", "Ostatni poziom ({1}) jest wyłączony, więc nie można dodać następnego numeru. Najpierw go usuń albo włącz w Excelu."],
        ["dom.drLastLevel", "지우면 켜진 누름 횟수가 하나도 남지 않습니다.", "Deleting it would leave no active level.", "Po usunięciu nie zostanie żaden aktywny poziom."],
        ["dom.drLastMenu", "지우면 실행할 메뉴가 하나도 남지 않습니다.", "Deleting it would leave no runnable menu.", "Po usunięciu nie zostanie żadne menu do uruchomienia."],
        ["dom.drBodyId", "본문 ID 로 쓸 수 없습니다: {1}", "This cannot be used as a body ID: {1}", "Nie można użyć jako ID treści: {1}"],
        ["dom.drBodyDup", "같은 본문 ID 가 이미 있습니다: {1}", "This body ID already exists: {1}", "Taki ID treści już istnieje: {1}"],
        ["dom.drBodyFile", "본문 파일 이름으로 쓸 수 없습니다: {1}", "This cannot be used as a body file name: {1}", "Nie można użyć jako nazwy pliku treści: {1}"],
        ["dom.drBodyFileTaken", "본문 {1} 이(가) 이미 같은 HTML 파일({2})을 씁니다. 다른 ID 를 쓰세요.", "Body {1} already uses the same HTML file ({2}). Use another ID.", "Treść {1} używa już tego samego pliku HTML ({2}). Użyj innego ID."],
        ["dom.drBodyUsed", "본문 {1} 을(를) 쓰는 메뉴가 {2}줄 있어서 지울 수 없습니다.", "Body {1} cannot be deleted: {2} menu row(s) use it.", "Nie można usunąć treści {1}: używają jej wiersze menu ({2})."]
    ]

    ; --- Catalog 검증 · ActionRegistry 검증 ---
    static PartCatalog := [
        ["dom.catNoLevel", "활성 결재 단계가 하나도 없습니다.", "There is no active approval level.", "Brak aktywnego poziomu zatwierdzania."],
        ["dom.catSeqNotInt", "결재 단계 seq가 1 이상의 정수가 아닙니다: {1}", "An approval level seq is not an integer of 1 or more: {1}", "Seq poziomu zatwierdzania nie jest liczbą całkowitą od 1: {1}"],
        ["dom.catSeqDup", "중복된 결재 단계 seq입니다: {1}", "Duplicate approval level seq: {1}", "Zduplikowany seq poziomu zatwierdzania: {1}"],
        ["dom.catSeqMissing", "결재 단계 seq {1}가 빠졌습니다.", "Approval level seq {1} is missing.", "Brakuje seq poziomu zatwierdzania {1}."],
        ["dom.catSeqMissingMore", "빠진 결재 단계 seq 가 외 {1}건 더 있습니다.", "{1} more approval level seq values are missing.", "Brakuje jeszcze {1} wartości seq poziomów zatwierdzania."],
        ["dom.catNoAction", "실행 가능한 메뉴 항목이 하나도 없습니다.", "There is no runnable menu item.", "Brak elementu menu, który można uruchomić."],
        ["dom.catDupItem", "{1}번 누름의 1단 메뉴({2}) 안에 중복된 2단 메뉴가 있습니다: {3}", "Duplicate level 2 menu inside level 1 menu ({2}) for {1} presses: {3}", "Zduplikowane menu poziomu 2 w menu poziomu 1 ({2}) dla {1} naciśnięć: {3}"],
        ["dom.catNoBody", "존재하지 않는 본문 ID입니다: {1}", "This body ID does not exist: {1}", "Taki ID treści nie istnieje: {1}"],
        ["dom.catFileEmpty", "file_name 이 비어 있는데 body_id 로 파일 이름을 만들 수 없습니다: {1}", "file_name is empty and a file name cannot be built from body_id: {1}", "file_name jest pusty, a nazwy pliku nie można utworzyć z body_id: {1}"],
        ["dom.catFileEmptyHint", "body_id 에 \ / : * ? `" < > | 같은 글자가 있으면 file_name 을 직접 적어 주세요", "If body_id contains characters such as \ / : * ? `" < > |, type file_name yourself", "Jeśli body_id zawiera znaki takie jak \ / : * ? `" < > |, wpisz file_name ręcznie"],
        ["dom.catUnsafePath", "안전하지 않은 본문 파일 경로입니다: {1}", "Unsafe body file path: {1}", "Niebezpieczna ścieżka pliku treści: {1}"],
        ["dom.catDupBody", "중복된 body_id입니다: {1}", "Duplicate body_id: {1}", "Zduplikowany body_id: {1}"],
        ["dom.catBadEmail", "유효하지 않은 이메일 주소입니다: {1}", "Invalid email address: {1}", "Nieprawidłowy adres e-mail: {1}"],
        ["dom.catDupEmail", "같은 그룹 안에 중복된 이메일이 있습니다: {1} / {2}", "Duplicate email within the same group: {1} / {2}", "Zduplikowany e-mail w tej samej grupie: {1} / {2}"],
        ["dom.catNameTooLong", "{1}번 누름의 메뉴 이름이 너무 깁니다 ({2}자까지, & 는 두 글자로 셉니다): {3}…", "A menu name for {1} presses is too long (up to {2} characters, & counts as two): {3}…", "Nazwa menu dla {1} naciśnięć jest za długa (do {2} znaków, & liczy się jako dwa): {3}…"],
        ["dom.catNoTo", "{1} > {2} ({3}번 누름) 의 받는 사람(To)이 비어 있습니다.", "{1} > {2} ({3} presses) has no recipient (To).", "{1} > {2} ({3} naciśnięć) nie ma odbiorcy (Do)."],
        ["dom.catUnknownAct", "모르는 동작입니다: {1}", "Unknown action: {1}", "Nieznana akcja: {1}"],
        ["dom.catUnknownActHint", "쓸 수 있는 동작: {1}", "Available actions: {1}", "Dostępne akcje: {1}"],
        ["dom.catSeqNoLevel", "menuLevel_current.tsv 에 없는 누름 횟수(seq={1})입니다. 이 메뉴는 열 수 없습니다.", "Press count (seq={1}) is not in menuLevel_current.tsv. This menu cannot be opened.", "Liczby naciśnięć (seq={1}) nie ma w menuLevel_current.tsv. Tego menu nie można otworzyć."],
        ["dom.catUnusedGroup", "참조되지 않는 그룹이 있습니다: {1}", "A group is not referenced: {1}", "Grupa nie jest używana: {1}"],
        ["dom.catExampleAddr", "예시용 주소가 {1}개 있습니다 ({2}). 이런 주소(example.com, .example 등)로는 메일이 가지 않습니다 - 실제 주소로 바꾸세요. 처음 설치한 설정의 예시 주소가 이렇습니다.", "{1} example address(es) found ({2}). Mail to such addresses (example.com, .example ...) goes nowhere - replace them with real addresses. The starter settings use addresses like these.", "Znaleziono przykładowe adresy: {1} ({2}). Poczta na takie adresy (example.com, .example ...) nigdzie nie dotrze - zastąp je prawdziwymi adresami. Takie adresy zawierają ustawienia początkowe."],
        ["dom.catHiddenNames", "그룹 이름이나 주소에 눈에 보이지 않는 글자가 든 것이 {1}개 있습니다 ({2}) - [U+200B] 같은 꼴로 표시했습니다. 그런 주소로는 메일이 가지 않을 수 있으니 그 칸을 지우고 다시 적으세요.", "{1} group name(s) or address(es) contain an invisible character ({2}), shown as a code such as [U+200B]. Mail to such an address may not arrive - clear the cell and type it again.", "Nazwy grup lub adresy z niewidocznym znakiem: {1} ({2}), pokazanym jako kod, np. [U+200B]. Poczta na taki adres może nie dotrzeć - wyczyść komórkę i wpisz wartość ponownie."],
        ["dom.catUnusedBody","참조되지 않는 본문 템플릿이 있습니다: {1}", "A body template is not referenced: {1}", "Szablon treści nie jest używany: {1}"],
        ["dom.catDisabledL1", "비활성 행만 있는 1단 메뉴 그룹이 있습니다: {1}", "A level 1 menu group has only disabled rows: {1}", "Grupa menu poziomu 1 ma tylko wyłączone wiersze: {1}"],
        ["dom.catUnusedLevel", "{1} (seq={2}) 에 해당하는 메뉴 행이 없습니다.", "No menu row matches {1} (seq={2}).", "Żaden wiersz menu nie pasuje do {1} (seq={2})."],
        ["dom.catUnknownToken", "그룹 칸({2})에 쓸 수 없는 이름입니다: '{1}'", "This name cannot be used in a group cell ({2}): '{1}'", "Tej nazwy nie można użyć w komórce grupy ({2}): '{1}'"],
        ["dom.catSuggest", " (추천: {1})", " (suggestion: {1})", " (propozycja: {1})"],
        ["dom.catSuggestHint", "'{1}' 그룹을 의도하셨나요?", "Did you mean the group '{1}'?", "Czy chodziło o grupę '{1}'?"],
        ["dom.arLocMenu", "메뉴", "Menu", "Menu"],
        ["dom.arDraftFail", "초안 작성 실패: {1}", "Could not build the draft: {1}", "Nie udało się utworzyć wersji roboczej: {1}"],
        ["dom.arNoDraft", "초안 객체를 생성할 수 없습니다.", "A draft object could not be created.", "Nie można utworzyć obiektu wersji roboczej."],
        ["dom.arNoTo", "받는 사람(to_groups · to_emails)이 비어 있습니다.", "The recipient (to_groups / to_emails) is empty.", "Odbiorca (to_groups / to_emails) jest pusty."],
        ["dom.arNoToHint", "이 행의 to_groups 칸에 수신자 그룹을, 또는 to_emails 칸에 주소를 적으십시오.", "Enter a recipient group in this row's to_groups cell, or an address in to_emails.", "Wpisz grupę odbiorców w komórce to_groups tego wiersza albo adres w to_emails."],
        ["dom.arSuggest", "혹시 '{1}' 그룹을 의도하셨습니까?", "Did you mean the group '{1}'?", "Czy chodziło o grupę '{1}'?"],
        ["dom.arCheckGroup", "emailGroup_current.tsv 에 등록된 그룹 ID 인지 확인하십시오.", "Check that it is a group ID registered in emailGroup_current.tsv.", "Sprawdź, czy to ID grupy zarejestrowanej w emailGroup_current.tsv."],
        ["dom.arUnknownGroup", "알 수 없는 수신 그룹입니다: {1}", "Unknown recipient group: {1}", "Nieznana grupa odbiorców: {1}"],
        ["dom.arNoBodyTpl", "본문 템플릿을 찾을 수 없습니다: {1}", "Body template not found: {1}", "Nie znaleziono szablonu treści: {1}"],
        ["dom.arCheckBody", "bodies_current.tsv 에 등록된 BodyId 인지 확인하십시오.", "Check that it is a BodyId registered in bodies_current.tsv.", "Sprawdź, czy to BodyId zarejestrowany w bodies_current.tsv."],
        ["dom.arNoBodyId", "본문(body_id)이 지정되지 않았습니다.", "No body (body_id) is specified.", "Nie podano treści (body_id)."],
        ["dom.arNoBodyIdHint", "이 행의 body_id 칸에 넣을 서식을 적으십시오.", "Enter the format to insert in this row's body_id cell.", "Wpisz format do wstawienia w komórce body_id tego wiersza."],
        ["dom.arNoUrl", "URL 대상(target)이 지정되지 않았습니다.", "No URL target is specified.", "Nie podano adresu URL (target)."],
        ["dom.arNoUrlHint", "menus_current.tsv 의 target 열에 http:// 또는 https:// 주소를 입력하십시오.", "Enter an http:// or https:// address in the target column of menus_current.tsv.", "Wpisz adres http:// lub https:// w kolumnie target pliku menus_current.tsv."],
        ["dom.arBadUrl", "올바른 HTTP/HTTPS URL 이 아닙니다: {1}", "Not a valid HTTP/HTTPS URL: {1}", "To nie jest prawidłowy adres HTTP/HTTPS: {1}"],
        ["dom.arBadUrlHint", "URL 은 http:// 또는 https:// 로 시작해야 합니다.", "The URL must start with http:// or https://.", "Adres URL musi zaczynać się od http:// lub https://."],
        ["dom.arNoCmd", "실행할 명령(target)이 지정되지 않았습니다.", "No command to run (target) is specified.", "Nie podano polecenia do uruchomienia (target)."],
        ["dom.arNoCmdHint", "menus_current.tsv 의 target 열에 명령줄을 입력하십시오.", "Enter a command line in the target column of menus_current.tsv.", "Wpisz wiersz polecenia w kolumnie target pliku menus_current.tsv."],
        ["dom.arRunWarn", "RunCommand 는 기본 비활성입니다. 설정에서 명시적으로 승인한 명령만 실행됩니다.", "RunCommand is disabled by default. Only commands explicitly approved in settings are run.", "RunCommand jest domyślnie wyłączone. Uruchamiane są tylko polecenia wyraźnie zatwierdzone w ustawieniach."],
        ["dom.mdBadBool", "참/거짓 값이 아닙니다: '{1}'", "Not a true/false value: '{1}'", "To nie jest wartość prawda/fałsz: '{1}'"],
        ["dom.mdColMissing", "{1}필수 열 '{2}' 가 없습니다.", "{1}Required column '{2}' is missing.", ""],
        ["dom.mdColEmpty", "{1}필수 열 '{2}' 가 비어 있습니다.", "{1}Required column '{2}' is empty.", ""],
        ["dom.mdColBad", "{1}열 '{2}' 값이 올바르지 않습니다: {3}", "{1}The value in column '{2}' is not valid: {3}", ""]
    ]

    ; --- 업데이트 · 네트워크 · OS 경계 (기술적인 글: 폴란드어는 대부분 영어로 둔다) ---
    static PartInfra := [
        ["dom.upBadVersion", "지원하지 않는 버전 표기입니다: {1}", "Unsupported version format: {1}", ""],
        ["dom.upBadRepo", "저장소는 소유자/이름 형태여야 합니다: {1}", "The repository must be in owner/name form: {1}", ""],
        ["dom.upRelShape", "릴리즈 응답의 모양이 맞지 않습니다.", "The release response has an unexpected shape.", ""],
        ["dom.upRelNoTag", "릴리즈 응답에 tag_name 이 없습니다.", "The release response has no tag_name.", ""],
        ["dom.upRelAssetsNotList", "릴리즈 응답의 assets 가 목록이 아닙니다.", "The assets in the release response are not a list.", ""],
        ["dom.upRelAssetShape", "릴리즈 자산의 모양이 맞지 않습니다.", "A release asset has an unexpected shape.", ""],
        ["dom.upRelAssetDup", "릴리즈에 같은 이름의 자산이 둘 있습니다: {1}", "The release has two assets with the same name: {1}", ""],
        ["dom.upAssetDup", "같은 이름의 자산이 둘입니다: {1}", "There are two assets with the same name: {1}", ""],
        ["dom.upAssetMissing", "릴리즈에 {1} 이(가) 없습니다.", "The release has no {1}.", ""],
        ["dom.upInstallerTwo", "설치 파일로 보이는 자산이 둘입니다.", "Two assets look like the installer.", ""],
        ["dom.upInstallerNone", "릴리즈에 승인된 설치 파일이 없습니다 (v{1}).", "The release has no approved installer (v{1}).", ""],
        ["dom.upManShape", "build-manifest.json 의 모양이 맞지 않습니다.", "build-manifest.json has an unexpected shape.", ""],
        ["dom.upManForeign", "이 매니페스트는 다른 프로그램의 것입니다.", "This manifest belongs to a different program.", ""],
        ["dom.upManNoVersion", "build-manifest.json 에 version 이 없습니다.", "build-manifest.json has no version.", ""],
        ["dom.upManTagMismatch", "릴리즈 태그(v{1})와 매니페스트 버전(v{2})이 다릅니다.", "The release tag (v{1}) and the manifest version (v{2}) differ.", ""],
        ["dom.upUnsigned", "서명되지 않은 릴리즈입니다. 자동으로 설치하지 않습니다.", "This release is not signed. It will not be installed automatically.", "To wydanie nie jest podpisane. Nie zostanie zainstalowane automatycznie."],
        ["dom.upManNoArtifacts", "build-manifest.json 에 artifacts 가 없습니다.", "build-manifest.json has no artifacts.", ""],
        ["dom.upManArtifactShape", "build-manifest.json 의 artifact 모양이 맞지 않습니다.", "An artifact in build-manifest.json has an unexpected shape.", ""],
        ["dom.upManArtifactDup", "build-manifest.json 에 같은 자산이 둘 있습니다: {1}", "build-manifest.json lists the same asset twice: {1}", ""],
        ["dom.upManInstallerTwo", "build-manifest.json 에 설치 파일이 둘입니다.", "build-manifest.json lists two installers.", ""],
        ["dom.upManInstallerNone", "build-manifest.json 에 승인된 설치 파일이 없습니다 (v{1}).", "build-manifest.json has no approved installer (v{1}).", ""],
        ["dom.upBadHash", "설치 파일의 SHA-256 이 없거나 모양이 틀렸습니다.", "The installer's SHA-256 is missing or malformed.", ""],
        ["dom.upNoSize", "설치 파일의 크기가 없습니다.", "The installer's size is missing.", ""],
        ["dom.upSizeRange", "설치 파일 크기가 허용 범위를 벗어났습니다: {1} 바이트", "The installer size is out of the allowed range: {1} bytes", ""],
        ["dom.httpHttpsOnly", "https 주소만 받을 수 있습니다.", "Only https addresses are accepted.", ""],
        ["dom.httpNoLocation", "서버가 {1} 로 되돌렸지만 갈 곳을 알려주지 않았습니다.", "The server redirected with {1} but gave no destination.", ""],
        ["dom.httpLoop", "서버가 계속 다른 곳으로 되돌립니다. 중단했습니다.", "The server keeps redirecting. Stopped.", ""],
        ["dom.httpStatus", "서버가 HTTP {1} 를 돌려줬습니다.", "The server returned HTTP {1}.", ""],
        ["dom.httpNoSafeSend", "안전하게 요청할 수 없어 중단했습니다.`n`n자동 리다이렉트를 끄지 못했습니다. 그대로 보내면 인증 토큰이 다른 서버로 전달될 수 있습니다.`n`n{1}", "Stopped because the request cannot be sent safely.`n`nAutomatic redirects could not be turned off. Sending anyway could pass the authentication token to another server.`n`n{1}", ""],
        ["dom.httpConnect", "서버에 연결하지 못했습니다. 네트워크나 VPN 을 확인해 주세요.", "Could not connect to the server. Please check your network or VPN.", "Nie udało się połączyć z serwerem. Sprawdź sieć lub VPN."],
        ["dom.httpDenied", "서버가 요청을 거절했습니다 (HTTP {1}).", "The server refused the request (HTTP {1}).", ""],
        ["dom.shUrlEmpty", "열 주소가 비어 있습니다.", "The address to open is empty.", ""],
        ["dom.shUrlHttp", "http 또는 https 주소만 열 수 있습니다: {1}", "Only http or https addresses can be opened: {1}", ""],
        ["dom.shCmdEmpty", "실행할 명령이 비어 있습니다.", "The command to run is empty.", ""],
        ["dom.shCmdNoConfirm", "명령 실행은 확인 절차가 있을 때만 됩니다. 이 설정으로는 실행하지 않았습니다: {1}", "Commands run only when a confirmation step exists. Not run with this setup: {1}", ""],
        ["dom.shCmdCancelled", "사용자가 명령 실행을 취소했습니다.", "The user cancelled running the command.", ""],
        ["dom.shFileEmpty", "열 파일 경로가 비어 있습니다.", "The file path to open is empty.", ""],
        ["dom.shPathEmpty", "열 경로가 비어 있습니다.", "The path to open is empty.", ""],
        ["dom.shPathBad", "경로를 확인할 수 없습니다: {1}", "The path cannot be resolved: {1}", ""],
        ["dom.shOutside", "설정 폴더 밖은 열지 않습니다: {1}", "Paths outside the settings folder are not opened: {1}", ""],
        ["dom.shNotFound", "그 경로에 파일이나 폴더가 없습니다: {1}", "No file or folder exists at that path: {1}", ""],
        ["dom.sigNeedsSigned", "자동 설치는 서명된 정식 빌드에서만 됩니다.`n`n소스로 실행 중일 때는 확인만 할 수 있습니다.", "Automatic installation works only in a signed release build.`n`nWhen running from source you can only check for updates.", "Automatyczna instalacja działa tylko w podpisanej wersji wydanej.`n`nPrzy uruchomieniu ze źródeł można tylko sprawdzać aktualizacje."],
        ["dom.sigNoFile", "검증할 파일을 찾지 못했습니다.", "The file to verify was not found.", ""],
        ["dom.sigNoPs", "Windows PowerShell 을 찾지 못해 서명을 확인할 수 없습니다.", "Windows PowerShell was not found, so the signature cannot be verified.", ""],
        ["dom.sigVerifyFailed", "설치 파일의 서명이나 게시자를 확인하지 못했습니다.`n`n프로그램을 바꾸지 않았습니다. 인증서가 바뀐 경우라면 직접 받은 설치 파일로 한 번 설치해 주세요.", "Could not verify the installer's signature or publisher.`n`nThe program was not changed. If the certificate has changed, install once with an installer you downloaded yourself.", "Nie udało się zweryfikować podpisu ani wydawcy instalatora.`n`nProgram nie został zmieniony. Jeśli certyfikat się zmienił, zainstaluj raz ręcznie pobranym instalatorem."],
        ["dom.fhNoFile", "해시를 구할 파일이 없습니다: {1}", "There is no file to hash: {1}", ""],
        ["dom.fhOpenFail", "해시를 구하려고 파일을 열지 못했습니다: {1}", "Could not open the file to hash it: {1}", ""],
        ["dom.clipOpen", "클립보드를 열 수 없습니다 (Timeout/사용 중).", "Could not open the clipboard (timeout / in use).", "Nie można otworzyć schowka (przekroczono czas / jest używany)."],
        ["dom.clipChanged", "클립보드 스냅샷을 캡처하는 동안 내용이 변경되었습니다.", "The clipboard changed while it was being captured.", "Schowek zmienił się podczas przechwytywania."],
        ["dom.clipChangedDuringDraft", "입력 도중 클립보드가 바뀌어 붙여넣기를 멈췄습니다.", "Pasting stopped because the clipboard changed while preparing the draft.", "Wklejanie przerwano, ponieważ schowek zmienił się podczas przygotowywania szkicu."],
        ["dom.wdFocusLostSend", "대상 창이 활성이 아니어서 입력을 중단했습니다(재활성화하지 않음) - hwnd {1}", "Input stopped because the target window is not active (it is not re-activated) - hwnd {1}", ""],
        ["dom.wdFocusLostWait", "대기 중 대상 창이 활성에서 벗어났습니다 - hwnd {1}", "The target window lost focus while waiting - hwnd {1}", ""],
        ["dom.wdCancelled", "대기 중 Esc 로 취소되었습니다", "Cancelled with Esc while waiting", "Anulowano klawiszem Esc podczas oczekiwania"],
        ; 사용자가 Ctrl 등을 누르고 있으면 생긴다 - 개발자 전용이 아니다 (INV-06)
        ["dom.wdModifierHeld", "INV-06 위반: 수정키(Ctrl/Alt/Shift/Win)가 눌려 있어 Enter 를 보내지 않았습니다"
            , "A modifier key (Ctrl/Alt/Shift/Win) was held down, so Enter was not sent (INV-06)"
            , "Przytrzymano klawisz modyfikujący (Ctrl/Alt/Shift/Win), więc nie wysłano Enter (INV-06)"]
    ]
}
