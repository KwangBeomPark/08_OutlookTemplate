#Requires AutoHotkey v2.0

; ==============================================================================
; domain/StringsRoot.ahk - 화면 글자 표 (조립 루트 · 메뉴 · 초안). 키 -> [ko, en, pl]
;
; 계층: L1 도메인. 순수 자료. 조회는 I18n 이 한다 (I18n.Sources 에 이 클래스가 있다).
;
; - 쓰는 곳: src\OutlookTemplate.ahk (시작 · 복구 · 옛 파일 정리 안내 등),
;   ui\MenuPresenter.ahk (트레이 밖의 글), app\ComposeAdapter.ahk, app\Wiring.ahk.
; - 키 이름: root.이름 만 쓴다 (다른 표와 겹치지 않게 영역을 나눴다).
; - EnglishDefault: 폴란드어 칸을 비워 둘 수 있다 - 비우면 영어가 보인다.
;   자주 보는 안내는 폴란드어까지 채운다. 한국어 · 영어는 반드시 채운다.
; ==============================================================================

class StringsRoot {
    static EnglishDefault := true

    ; UI Automation names supplied by web Outlook, independent of the app language.
    static EdgeFieldNames := Map(
        "to", "To", "받는 사람", "To", "do", "To", "to recipients", "To",
        "cc", "Cc", "참조", "Cc", "dw", "Cc", "cc recipients", "Cc",
        "message body", "Body", "email body", "Body", "메일 본문", "Body",
        "메시지 본문", "Body", "본문", "Body", "treść wiadomości", "Body")

    ; --- 조립 루트 · 트레이 팝업 힌트 ---
    static Part1 := [
        ["root.recoverTitle"
            , "{1} - 설정을 수습하지 못했습니다"
            , "{1} - The interrupted settings update could not be recovered"
            , "{1} - Nie udało się dokończyć przerwanej zmiany ustawień"],
        ["root.recoverFailed"
            , "끊긴 설정 적용을 수습하지 못해 시작하지 않았습니다."
            , "The app did not start because the interrupted settings update could not be recovered."
            , ""],
        ["root.recovered"
            , "앞서 끝나지 않았던 설정 적용을 마무리했습니다.`n`n표 {1}장을 들여놓았습니다."
            , "The settings update that had not finished earlier was completed.`n`n{1} tables were put in place."
            , "Dokończono wcześniej przerwaną zmianę ustawień.`n`nLiczba wprowadzonych tabel: {1}."],
        ["root.settingsReadFailed"
            , "개인 설정(settings.ini)을 읽지 못해 기본값으로 시작합니다.`n`n{1}`n`n설정 폴더의 settings.ini 를 고치거나 지운 뒤 앱을 다시 시작하세요. 지웠다면 설정 화면 [일반] 탭에서 [설정 저장] 을 누를 때 새로 만들어집니다."
            , "The personal settings (settings.ini) could not be read, so the app starts with the defaults.`n`n{1}`n`nFix or delete settings.ini in the settings folder, then restart the app. If you delete it, it is created again when you press [Save settings] on the [General] tab."
            , "Nie udało się wczytać ustawień osobistych (settings.ini), więc program startuje z wartościami domyślnymi.`n`n{1}`n`nPopraw lub usuń plik settings.ini w folderze ustawień i uruchom aplikację ponownie. Po usunięciu plik zostanie utworzony ponownie po kliknięciu [Zapisz ustawienia] na karcie [Ogólne]."],
        ["root.tidyAsk"
            , "설정 폴더에 이제 읽지 않는 옛 형식 파일이 남아 있습니다.`n`n{1}`n지금은 .tsv 네 장만 읽고 있어서 위 파일은 고쳐도 아무 일이 일어나지 않습니다.`n폴더가 헷갈리지 않게 치울까요?`n`n휴지통으로 옮깁니다. 지우는 것이 아니므로 언제든 꺼낼 수 있습니다.`n`n(이 질문은 다시 뜨지 않습니다)"
            , "The settings folder still holds old-format files that are no longer read.`n`n{1}`nOnly the four .tsv files are read now, so editing the files above changes nothing.`nMove them away so the folder is not confusing?`n`nThey go to the Recycle Bin. Nothing is deleted, so you can take them back at any time.`n`n(This question is not asked again)"
            , "W folderze ustawień zostały pliki w starym formacie, które nie są już odczytywane.`n`n{1}`nOdczytywane są teraz tylko cztery pliki .tsv, więc edycja powyższych plików niczego nie zmienia.`nPrzenieść je, żeby folder nie wprowadzał w błąd?`n`nTrafią do Kosza. Nic nie jest usuwane, więc w każdej chwili można je przywrócić.`n`n(To pytanie nie pojawi się ponownie)"],
        ["root.tidyDone"
            , "파일 {1}개를 휴지통으로 옮겼습니다.`n`n설정 폴더에는 .tsv 네 장과 본문 폴더만 남습니다."
            , "{1} files were moved to the Recycle Bin.`n`nOnly the four .tsv files and the bodies folder remain in the settings folder."
            , "Liczba plików przeniesionych do Kosza: {1}.`n`nW folderze ustawień zostają tylko cztery pliki .tsv i folder z treściami."],
        ["root.updateAsk"
            , "새 버전이 나왔는지 하루에 한 번 깃허브에서 확인할까요?`n`n새 버전이 있으면 트레이 메뉴의 글자만 바뀝니다. 창을 띄우지 않고, 설치는 언제나 직접 고르십니다.`n`n확인할 때 보내는 것은 '최신 버전이 무엇인가' 하는 요청뿐입니다. 설정 · 주소록 · 메일은 어디에도 보내지 않습니다.`n`n나중에 트레이의 [정보 · 업데이트] 에서 언제든 바꿀 수 있습니다.`n(이 질문은 다시 뜨지 않습니다)"
            , "Check GitHub once a day for a new version?`n`nIf there is one, only the text of the tray menu item changes. No window pops up, and you always choose yourself whether to install.`n`nThe only thing sent is the request 'what is the latest version?'. Your settings, address book and mail are never sent anywhere.`n`nYou can change this at any time later under [About and Updates] in the tray menu.`n(This question is not asked again)"
            , "Sprawdzać raz dziennie na GitHubie, czy jest nowa wersja?`n`nJeśli jest, zmieni się tylko tekst pozycji w menu zasobnika. Nie pojawi się żadne okno, a o instalacji zawsze decydujesz sam.`n`nWysyłane jest tylko zapytanie „jaka jest najnowsza wersja?”. Ustawienia, książka adresowa ani poczta nigdzie nie są wysyłane.`n`nMożna to w każdej chwili zmienić później w menu zasobnika w pozycji [Informacje i aktualizacje].`n(To pytanie nie pojawi się ponownie)"],
        ["root.validationFailed"
            , "설정 검증에 실패했습니다.`n`n{1}"
            , "Settings validation failed.`n`n{1}"
            , "Walidacja ustawień nie powiodła się.`n`n{1}"],
        ["root.startFailed"
            , "설정을 읽지 못해 전달 기능을 시작하지 못했습니다.`n`n{1}"
            , "The settings could not be read, so the forwarding feature did not start.`n`n{1}"
            , "Nie udało się wczytać ustawień, więc funkcja przekazywania nie została uruchomiona.`n`n{1}"],
        ["root.startFolderHint"
            , "`n`n설정 폴더: {1}`n`n이전 설정으로 되돌리려면 presets\_snapshots 안의 가장 최근 날짜 폴더에서 파일을 이 폴더로 복사해 덮어쓰십시오. 그 방법은 그 폴더의 README.txt 에 적혀 있습니다.`n`n백업이 없으면 이 폴더의 이름을 바꾸고 프로그램을 다시 켜세요. 예시 한 줄로 새로 시작합니다."
            , "`n`nSettings folder: {1}`n`nTo go back to the previous settings, copy the files from the most recent dated folder inside presets\_snapshots into this folder, overwriting. The steps are in the README.txt in that folder.`n`nIf there is no backup, rename this folder and start the program again. It starts fresh with one example menu."
            , "`n`nFolder ustawień: {1}`n`nAby wrócić do poprzednich ustawień, skopiuj pliki z najnowszego folderu z datą w presets\_snapshots do tego folderu z nadpisaniem. Opis jest w pliku README.txt w tamtym folderze.`n`nJeśli nie ma kopii, zmień nazwę tego folderu i uruchom program ponownie. Zacznie od nowa z jednym przykładowym menu."],
        ["root.startAskFix"
            , "`n`n설정 화면을 열어 고치시겠습니까?`n`n(설정 창에서 고쳐 적용하거나 자동 백업으로 되돌리면 전달이 바로 시작됩니다. 설정 파일을 직접 고쳤으면 프로그램을 다시 시작하세요)"
            , "`n`nOpen the settings window to fix this?`n`n(Fix it in the settings window and apply, or restore an automatic backup, and forwarding starts right away. If you edit the settings files yourself, restart the program)"
            , "`n`nOtworzyć okno ustawień, aby to naprawić?`n`n(Po poprawieniu i zastosowaniu w oknie ustawień lub przywróceniu automatycznej kopii przekazywanie zacznie działać od razu. Jeśli edytujesz pliki ustawień samodzielnie, uruchom program ponownie)"],
        ["root.settingsWinFailed"
            , "설정 화면도 열지 못했습니다.`n`n{1}`n`n설정 폴더를 직접 여세요: {2}"
            , "The settings window could not be opened either.`n`n{1}`n`nOpen the settings folder yourself: {2}"
            , "Nie udało się też otworzyć okna ustawień.`n`n{1}`n`nOtwórz folder ustawień samodzielnie: {2}"],
        ["root.managerFailed"
            , "설정 관리자 실행 실패:`n{1}"
            , "The settings manager failed to start:`n{1}"
            , "Nie udało się uruchomić menedżera ustawień:`n{1}"],
        ["root.stoppedAt"
            , "{1} 단계에서 멈췄습니다."
            , "Stopped at the step: {1}."
            , "Zatrzymano na etapie: {1}."],
        ["root.stepOpenCompose"
            , "전달 창 열기"
            , "opening the forward window"
            , "otwieranie okna przekazywania"],
        ["root.stepTo"
            , "받는 사람(To)"
            , "recipients (To)"
            , "odbiorcy (Do)"],
        ["root.stepCc"
            , "참조(Cc)"
            , "Cc"
            , "Kopia (DW)"],
        ["root.stepNavigateBody"
            , "본문 칸으로 이동"
            , "moving to the body field"
            , "przechodzenie do pola treści"],
        ["root.stepBody"
            , "본문 붙여넣기"
            , "pasting the body"
            , "wklejanie treści"],
        ["root.timingHint"
            , "이 단계의 대기 시간을 늘리거나 입력 속도를 Safe 로 두면 대개 해결됩니다. 입력 속도 설정을 열까요?"
            , "Raising the wait time of this step, or setting the input speed to Safe, usually helps. Open the input speed settings?"
            , "Zwiększenie czasu oczekiwania na tym etapie lub ustawienie szybkości wprowadzania na Safe zwykle pomaga. Otworzyć ustawienia szybkości wprowadzania?"],
        ["root.btnTimingSettings"
            , "입력 속도 설정"
            , "Input speed settings"
            , "Szybkość wprowadzania"],
        ["root.btnCopyTrace"
            , "진단 내용 복사"
            , "Copy diagnostics"
            , "Kopiuj diagnostykę"],
        ["root.traceCopied"
            , "진단 내용을 복사했습니다. 문제를 알릴 때 붙여 넣으세요.`n메일 주소, 제목, 본문은 들어 있지 않습니다. 복사한 내용은 아래와 같습니다."
            , "The diagnostics were copied. Paste them when you report the problem.`nThey contain no mail addresses, subject or body. This is what was copied:"
            , "Skopiowano diagnostykę. Wklej ją, zgłaszając problem.`nNie zawiera adresów e-mail, tematu ani treści. Skopiowano:"],
        ["root.traceCopyFailed"
            , "진단 내용을 클립보드에 복사하지 못했습니다. 아래 내용을 화면 사진으로 남겨 주세요.`n`n{1}"
            , "The diagnostics could not be copied to the clipboard. Take a screenshot of the text below instead.`n`n{1}"
            , "Nie udało się skopiować diagnostyki do schowka. Zrób zrzut ekranu poniższego tekstu.`n`n{1}"],
        ["root.noEngineSettings"
            , "설정을 읽지 못한 상태라 설정 화면을 열 수 없습니다.`n`n설정 폴더: {1}"
            , "The settings could not be read, so the settings window cannot be opened.`n`nSettings folder: {1}"
            , "Nie udało się wczytać ustawień, więc nie można otworzyć okna ustawień.`n`nFolder ustawień: {1}"],
        ["root.settingsWinOpenFailed"
            , "설정 화면을 열지 못했습니다.`n`n{1}"
            , "The settings window could not be opened.`n`n{1}"
            , "Nie udało się otworzyć okna ustawień.`n`n{1}"],
        ["root.previewFailed"
            , "미리보기를 열지 못했습니다.`n`n{1}"
            , "The preview could not be opened.`n`n{1}"
            , "Nie udało się otworzyć podglądu.`n`n{1}"],
        ["root.noEngineRestart"
            , "설정을 읽지 못한 상태입니다. 프로그램을 다시 시작해 주세요."
            , "The settings could not be read. Please restart the program."
            , "Nie udało się wczytać ustawień. Uruchom program ponownie."],
        ["root.pendingNoReload"
            , "앞서 하던 설정 적용이 끝나지 않아서 다시 읽지 않았습니다.`n`n표가 서로 어긋난 상태일 수 있어, 그대로 읽으면 메뉴가 엉뚱한 사람에게 갈 수 있습니다. 지금은 이전 설정을 그대로 씁니다.`n`n앱을 다시 켜 주세요. 켜질 때 그 작업을 이어서 마무리합니다."
            , "The settings update from before has not finished, so the settings were not reloaded.`n`nThe tables may be out of step, and reading them like this could send a menu to the wrong person. For now the previous settings stay in use.`n`nPlease restart the app. It finishes that job when it starts."
            , "Wcześniejsza zmiana ustawień nie została dokończona, więc nie wczytano ich ponownie.`n`nTabele mogą być niespójne, a wczytanie ich w takim stanie mogłoby skierować menu do niewłaściwej osoby. Na razie używane są poprzednie ustawienia.`n`nUruchom aplikację ponownie. Przy starcie dokończy tę operację."],
        ["root.reloaded"
            , "✔ 설정을 다시 읽었습니다."
            , "✔ The settings were reloaded."
            , "✔ Ustawienia wczytano ponownie."],
        ["root.reloadFailed"
            , "설정을 다시 읽지 못해 이전 설정을 그대로 씁니다.`n`n{1}"
            , "The settings could not be reloaded, so the previous settings stay in use.`n`n{1}"
            , "Nie udało się ponownie wczytać ustawień, więc używane są poprzednie.`n`n{1}"],
        ["root.reloadNotActive"
            , "설정은 다시 읽었지만 전달 기능에 적용하지 못했습니다. 옛 받는 사람에게 가지 않도록 전달을 멈췄습니다. 프로그램을 다시 켜세요.`n`n{1}"
            , "The settings were reloaded but could not be put into use. Forwarding is stopped so that nothing goes to the previous recipients. Restart the program.`n`n{1}"
            , "Ustawienia wczytano ponownie, ale nie udało się ich zastosować. Przekazywanie zostało zatrzymane, aby nic nie trafiło do poprzednich odbiorców. Uruchom program ponownie.`n`n{1}"],
        ["root.reloadStillStopped"
            , "설정을 다시 읽지 못했습니다. 전달은 아직 멈춰 있습니다. 아래 문제를 고친 뒤 [설정 다시 읽기] 를 다시 누르세요.`n`n{1}"
            , "The settings could not be reloaded, and forwarding is still stopped. Fix the problem below, then reload settings again.`n`n{1}"
            , "Nie udało się ponownie wczytać ustawień, a przekazywanie nadal jest zatrzymane. Usuń poniższy problem i ponownie wczytaj ustawienia.`n`n{1}"],
        ["root.firstAddress"
            , "받는 사람 주소가 아직 없습니다. 주소를 넣으면 이 메뉴로 전달할 수 있습니다."
            , "There is no recipient address yet. Add one and this menu can forward."
            , "Nie ma jeszcze adresu odbiorcy. Dodaj go, a to menu będzie przekazywać."],
        ["root.btnFirstAddress"
            , "받는 사람 주소 입력"
            , "Add the recipient"
            , "Dodaj odbiorcę"],
        ["root.btnOpenGroups"
            , "수신자 그룹 열기"
            , "Open recipient groups"
            , "Otwórz grupy odbiorców"],
        ["root.openDirFailed"
            , "설정 폴더를 열지 못했습니다.`n`n{1}`n`n경로: {2}"
            , "The settings folder could not be opened.`n`n{1}`n`nPath: {2}"
            , "Nie udało się otworzyć folderu ustawień.`n`n{1}`n`nŚcieżka: {2}"],
        ["root.confirmRun"
            , "다음 명령을 실행할까요?`n`n{1}`n`n설정 파일에 적힌 명령입니다. 의도한 것이 아니면 실행하지 마세요."
            , "Run the following command?`n`n{1}`n`nThis command is written in a settings file. If you did not intend it, do not run it."
            , "Uruchomić poniższe polecenie?`n`n{1}`n`nTo polecenie zapisano w pliku ustawień. Jeśli nie jest zamierzone, nie uruchamiaj go."],

        ; --- 트레이 밖의 메뉴 (Win+Shift+Z 팝업 · 힌트) ---
        ["root.levelHint"
            , "결재 단계 {1}/{2}: {3}"
            , "Approval step {1}/{2}: {3}"
            , "Etap zatwierdzania {1}/{2}: {3}"],
        ["root.popupLevel"
            , "{1}/{2} · {3}"
            , "{1}/{2} · {3}"
            , "{1}/{2} · {3}"],
        ["root.hintCycle"
            , "`nZ 를 다시 누르면 바뀜 (수정키를 놓으면 메뉴가 열림)"
            , "`nPress Z again to switch (release the modifier keys to open the menu)"
            , "`nNaciśnij Z ponownie, aby zmienić (puść klawisze modyfikujące, aby otworzyć menu)"],
        ["root.hintOnly"
            , "`n(수정키를 놓으면 메뉴가 열림)"
            , "`n(Release the modifier keys to open the menu)"
            , "`n(Puść klawisze modyfikujące, aby otworzyć menu)"],
        ["root.noLevels"
            , "활성화된 결재 단계가 없습니다."
            , "There are no enabled approval steps."
            , "Brak włączonych etapów zatwierdzania."],
        ["root.modsHeld"
            , "수정키가 계속 눌려 있어 메뉴를 열지 않았습니다."
            , "The modifier keys stayed pressed, so the menu was not opened."
            , "Klawisze modyfikujące były cały czas wciśnięte, więc menu nie zostało otwarte."],
        ["root.popupManager"
            , "⚙ 설정 관리자 열기"
            , "⚙ Open settings manager"
            , "⚙ Otwórz menedżera ustawień"],
        ["root.popupPreview"
            , "🔍 전달 미리보기"
            , "🔍 Forward preview"
            , "🔍 Podgląd przekazania"],
        ["root.popupReload"
            , "🔄 설정 새로고침"
            , "🔄 Reload settings"
            , "🔄 Wczytaj ustawienia ponownie"]
    ]

    ; --- Outlook 작성 창 입력 (ComposeAdapter) · 본문 파일 (Wiring) ---
    static Part2 := [
        ["root.noTo"
            , "받는 사람(To)이 비어 있어 전달을 실행하지 않습니다"
            , "The To field is empty, so the forward is not carried out"
            , "Pole Do jest puste, więc przekazanie nie zostanie wykonane"],
        ["root.fieldRecipients"
            , "수신자"
            , "Recipients"
            , "Odbiorcy"],
        ["root.unknownTokens"
            , "해석할 수 없는 수신자 토큰이 있습니다: {1}"
            , "There are recipient tokens that cannot be resolved: {1}"
            , "Są tokeny odbiorców, których nie można rozpoznać: {1}"],
        ["root.pendingGroups"
            , "주소가 아직 없는 그룹: {1} - 설정 창의 [수신자 그룹] 탭에서 주소를 넣으세요"
            , "Groups with no address yet: {1} - add their addresses on the Recipient groups tab of the settings window"
            , "Grupy bez adresu: {1} - dodaj ich adresy na karcie Grupy odbiorców w oknie ustawień"],
        ["root.fieldBody"
            , "본문"
            , "Body"
            , "Treść"],
        ["root.missingBodyId"
            , "본문 목록에 없는 본문 ID 를 참조합니다: {1}"
            , "It refers to a body ID that is not in the body list: {1}"
            , "Odwołuje się do identyfikatora treści, którego nie ma na liście treści: {1}"],
        ["root.fieldActiveWindow"
            , "활성 창"
            , "Active window"
            , "Aktywne okno"],
        ["root.cfgUnreadable"
            , "설정값을 읽을 수 없습니다: {1}"
            , "The setting values cannot be read: {1}"
            , ""],
        ["root.noForwardKey"
            , "전달 단축키(ForwardKey)가 비어 있습니다"
            , "The forward shortcut (ForwardKey) is empty"
            , ""],
        ["root.negTabs"
            , "본문까지의 Tab 횟수가 음수입니다: {1}"
            , "The number of Tab presses to the body is negative: {1}"
            , ""],
        ["root.modifiersDown"
            , "[SafetyError] INV-06 위반: 수정키(Ctrl/Alt/Shift/Win)가 눌려 있어 전달 키를 보내지 않았습니다"
            , "[SafetyError] INV-06 violation: modifier keys (Ctrl/Alt/Shift/Win) were held down, so the forward key was not sent"
            , ""],
        ["root.noWindowAfter"
            , "[FocusLostError] 전달 후 활성 창이 없어 입력을 중단했습니다"
            , "[FocusLostError] There was no active window after forwarding, so typing was stopped"
            , ""],
        ["root.unsupportedAfter"
            , "[FocusLostError] 전달 후 활성 창이 {1} 입니다. {1} 은(는) 지원하지 않아 입력을 중단했습니다"
            , "[FocusLostError] After forwarding, the active window is {1}. {1} is not supported, so typing was stopped"
            , ""],
        ["root.notOutlookAfter"
            , "[FocusLostError] 전달 후 활성 창이 Outlook 이 아니어서 입력을 중단했습니다 (클래스: {1})"
            , "[FocusLostError] After forwarding, the active window is not Outlook, so typing was stopped (class: {1})"
            , ""],
        ["root.bodyEmptyFile"
            , "본문 파일이 비어 있어 본문을 넣지 않았습니다. 초안을 확인하고 필요하면 직접 적으세요. (본문 파일: {1})"
            , "The body file is empty, so no body was entered. Check the draft and type the body yourself if you need one. (body file: {1})"
            , "Plik treści jest pusty, więc nie wprowadzono treści. Sprawdź szkic i w razie potrzeby wpisz treść samodzielnie. (plik treści: {1})"],
        ["root.restoreFailed"
            , "전에 복사해 두신 내용을 클립보드에 되돌리지 못했습니다. 필요하면 다시 복사하세요. ({1})"
            , "What you had copied before could not be put back on the clipboard. Copy it again if you need it. ({1})"
            , "Nie udało się przywrócić wcześniejszej zawartości schowka. W razie potrzeby skopiuj ją ponownie. ({1})"],
        ["root.doneWithNotice"
            , "작업을 마쳤습니다. 다만 확인하실 것이 있습니다.`n`n{1}"
            , "Finished, but please note:`n`n{1}"
            , "Zakończono, ale zwróć uwagę:`n`n{1}"],
        ["root.draftDone"
            , "초안 입력을 마쳤습니다. 수신자와 본문을 확인한 뒤 발송하세요. 입력 위치는 자동으로 확인되지 않았으므로 사람이 직접 봐야 합니다."
            , "The draft has been filled in. Check the recipients and the body, then send it. The input position is not verified automatically, so a person has to look."
            , "Szkic został wypełniony. Sprawdź odbiorców i treść, a następnie wyślij. Miejsce wpisania nie jest sprawdzane automatycznie, więc musi je obejrzeć człowiek."],
        ["root.draftMayRemain"
            , " 작성 중인 초안이 Outlook 에 남아 있을 수 있습니다. 직접 확인하고 필요하면 닫으세요."
            , " The draft that was being written may still be open in Outlook. Check it yourself and close it if needed."
            , " Tworzony szkic może nadal być otwarty w Outlooku. Sprawdź go samodzielnie i w razie potrzeby zamknij."],
        ["root.noActiveWindow"
            , "활성 창이 없습니다. Outlook 창을 선택한 뒤 다시 시도하세요"
            , "There is no active window. Select the Outlook window and try again"
            , "Brak aktywnego okna. Wybierz okno Outlooka i spróbuj ponownie"],
        ["root.unsupportedClient"
            , "{1} 은(는) 지원하지 않습니다. 새 Outlook 이나 Edge 로 연 웹 Outlook 에서 사용하세요"
            , "{1} is not supported. Use the new Outlook or Outlook on the web in Edge"
            , "{1} nie jest obsługiwany. Użyj nowego Outlooka lub Outlooka w sieci Web w Edge"],
        ["root.edgeSelectMessage"
            , "Edge의 웹 Outlook 메일 탭에서 전달할 메시지를 선택하고 다시 시도하세요."
            , "Select the message to forward in the Outlook on the web mail tab in Edge, then try again."
            , "Wybierz wiadomość do przekazania na karcie poczty Outlook w Edge i spróbuj ponownie."],
        ["root.edgeForwardNotReady"
            , "웹 Outlook에서 전달 초안의 받는 사람 칸을 확인하지 못했습니다. 초안이 열려 있으면 받는 사람을 직접 입력하세요. 초안이 열리지 않았다면 웹 Outlook의 단축키 방식이 Outlook인지 확인하세요."
            , "The To field in the Outlook on the web forward draft could not be confirmed. If the draft is open, enter the recipients manually. If it did not open, check that the keyboard shortcut style is set to Outlook."
            , "Nie można potwierdzić pola Do w szkicu przekazania w Outlooku w sieci Web. Jeśli szkic jest otwarty, wpisz odbiorców ręcznie. Jeśli szkic się nie otworzył, sprawdź, czy styl skrótów klawiaturowych ustawiono na Outlook."],
        ["root.edgeForwardFocusUnconfirmed"
            , "웹 Outlook에서 전달 초안의 받는 사람 칸을 찾았지만 입력 초점을 확인하지 못했습니다. 초안에서 받는 사람을 직접 입력하세요."
            , "The To field in the Outlook on the web forward draft was found, but keyboard focus could not be verified. Enter the recipients directly in the draft."
            , "Znaleziono pole Do w szkicu przekazania w Outlooku w sieci Web, ale nie udało się potwierdzić fokusu klawiatury. Wpisz odbiorców bezpośrednio w szkicu."],
        ["root.edgeForwardWaitBudget"
            , "초안 확인에 적용된 대기값은 {1}ms입니다."
            , "The wait setting applied to the draft check was {1} ms."
            , "W sprawdzaniu szkicu zastosowano czas oczekiwania {1} ms."],
        ["root.edgeFocusChanged"
            , "Edge에서 웹 Outlook 메일 탭이나 초점이 바뀌어 입력을 멈췄습니다."
            , "Input stopped because the Outlook mail tab or focus changed in Edge."
            , "Wprowadzanie przerwano, ponieważ w Edge zmieniła się karta poczty Outlook lub fokus."],
        ["root.edgeDraftChanged"
            , "웹 Outlook에서 같은 전달 초안의 입력 위치를 확인하지 못해 멈췄습니다."
            , "Input stopped because the field could not be verified in the same Outlook forward draft."
            , "Wprowadzanie przerwano, ponieważ nie można potwierdzić pola w tym samym szkicu przekazania."],
        ["root.edgeCcMissing"
            , "웹 Outlook에서 참조(Cc) 칸을 확인하지 못했습니다. 초안에서 참조 칸을 표시하고 주소를 확인하세요."
            , "The Cc field could not be confirmed. Show Cc in the web Outlook draft and check the addresses."
            , "Nie można potwierdzić pola DW. Pokaż pole DW w szkicu w Outlooku w sieci Web i sprawdź adresy."],
        ["root.edgeFieldMissing"
            , "웹 Outlook에서 입력 칸({1})을 확인하지 못했습니다."
            , "The web Outlook input field ({1}) could not be confirmed."
            , "Nie można potwierdzić pola ({1}) w Outlooku w sieci Web."],
        ["root.notNewOutlook"
            , "활성 창이 New Outlook 이 아닙니다 (클래스: {1})"
            , "The active window is not New Outlook (class: {1})"
            , "Aktywne okno nie jest New Outlook (klasa: {1})"],
        ["root.notSupportedOutlook"
            , "활성 창이 지원하는 Outlook 이 아닙니다. 새 Outlook 이나 Edge 로 연 웹 Outlook 에서 메일을 고른 뒤 다시 시도하세요. (클래스: {1})"
            , "The active window is not a supported Outlook. Select a mail in the new Outlook or in Outlook on the web in Edge, then try again. (class: {1})"
            , "Aktywne okno nie jest obsługiwanym Outlookiem. Zaznacz wiadomość w nowym Outlooku lub w Outlooku w sieci Web w Edge i spróbuj ponownie. (klasa: {1})"],
        ["root.bodyFileNotFound"
            , "본문 파일을 찾을 수 없습니다: {1}`n{2} 또는 {2}\bodies 안에 있어야 합니다."
            , "The body file was not found: {1}`nIt must be in {2} or {2}\bodies."
            , "Nie znaleziono pliku treści: {1}`nMusi być w {2} lub {2}\bodies."],
        ["root.bodyNameEmpty"
            , "본문 파일 이름이 비어 있습니다."
            , "The body file name is empty."
            , "Nazwa pliku treści jest pusta."],
        ["root.bodyNoParent"
            , "본문 파일 경로에 상위 폴더(..)를 쓸 수 없습니다: {1}"
            , "The body file path cannot use a parent folder (..): {1}"
            , "Ścieżka pliku treści nie może zawierać folderu nadrzędnego (..): {1}"],
        ["root.bodyNoDrive"
            , "본문 파일 경로에 드라이브를 지정할 수 없습니다: {1}"
            , "The body file path cannot specify a drive: {1}"
            , "Ścieżka pliku treści nie może wskazywać dysku: {1}"],
        ["root.bodyNotRelative"
            , "본문 파일 경로는 data 폴더 기준 상대 경로여야 합니다: {1}"
            , "The body file path must be relative to the data folder: {1}"
            , "Ścieżka pliku treści musi być względna wobec folderu data: {1}"],
        ["root.pasteNoWindow"
            , "활성 창이 없습니다. 붙여넣을 입력칸을 먼저 선택하세요."
            , "There is no active window. Select the field to paste into first."
            , "Brak aktywnego okna. Najpierw wybierz pole, do którego wkleić."],
        ["root.pasteEmpty"
            , "붙여넣을 본문이 비어 있습니다. 본문 파일이 비었거나 읽히지 않았습니다."
            , "The body to paste is empty. The body file is empty or could not be read."
            , "Treść do wklejenia jest pusta. Plik treści jest pusty lub nie udało się go odczytać."],
        ["root.pasted"
            , "본문을 붙여넣었습니다."
            , "The body was pasted."
            , "Wklejono treść."]
    ]

    static _all := ""
    static Rows {
        get {
            if !IsObject(StringsRoot._all) {
                out := []
                for part in [StringsRoot.Part1, StringsRoot.Part2] {
                    for row in part
                        out.Push(row)
                }
                StringsRoot._all := out
            }
            return StringsRoot._all
        }
    }
}
