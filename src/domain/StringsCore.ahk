#Requires AutoHotkey v2.0

; ==============================================================================
; src/domain/StringsCore.ahk
; L1 도메인: 화면 글자 표 - 트레이 메뉴 · 정보/업데이트 창 (P0)
;
; - 한 줄이 한 글자다: [키, 한국어, 영어, 폴란드어]. 열 순서는 I18n.Codes 와 같다.
; - 조회 · 채우기는 I18n 이 한다. 이 파일은 **자료만** 든다 (전역 상태 없음).
; - {1} {2} 는 자리 표시자다. 언어마다 순서를 바꿔도 된다. 세 언어의 자리 표시자 집합은
;   같아야 한다 (tests/test_i18n.ahk 가 본다).
; - 영어 · 폴란드어가 비어 있으면 영어 -> 한국어 순으로 대신 보여 준다.
; - 폴란드어는 복수형을 피한다: 숫자는 콜론 뒤에 둔다.
; - 이 표에 넣지 않는 것: 사용자 자료(메뉴 그룹 이름 등), 통합문서 시트 · 열 이름,
;   스냅샷 README 글 (AppPaths.SnapshotsReadmeText - 표식으로 쓰인다).
; - 설정 · 미리보기 · 오류 글은 이후 단계에서 StringsSettings 처럼 파일을 나눠 더한다
;   (I18n.Sources 에 한 줄 더하면 된다).
; - 키 이름: 영역.이름 (tray.* 트레이, win.* 정보 창, usage.* 사용법, groups.* 메뉴 그룹,
;   status.* 업데이트 상태, btn.* 버튼, busy.* 진행 중, msg.* 알림 창, root.* 루트가 띄우는 알림)
; ==============================================================================

class StringsCore {
    static Rows := [
        ; --- 트레이 메뉴 ---
        ["tray.settings"
            , "⚙ 설정 고치기 (관리자 화면)"
            , "⚙ Edit settings (manager)"
            , "⚙ Edytuj ustawienia (menedżer)"],
        ["tray.openDataDir"
            , "📂 설정 파일 폴더 열기"
            , "📂 Open settings folder"
            , "📂 Otwórz folder ustawień"],
        ["tray.reload"
            , "🔄 설정 다시 읽기"
            , "🔄 Reload settings"
            , "🔄 Wczytaj ustawienia ponownie"],
        ["tray.preview"
            , "🔍 전달 미리보기 (Outlook 없이 확인)"
            , "🔍 Forward preview (no Outlook needed)"
            , "🔍 Podgląd przekazania (bez Outlooka)"],
        ["tray.autostart"
            , "윈도우 시작 시 자동 실행"
            , "Start with Windows"
            , "Uruchamiaj z Windows"],
        ["tray.exit"
            , "× 종료"
            , "× Exit"
            , "× Zakończ"],
        ["tray.update"
            , "ℹ 정보 · 업데이트"
            , "ℹ About · Updates"
            , "ℹ Informacje · Aktualizacje"],
        ["tray.updateAvail"
            , "⬆ 새 버전 v{1} 설치하기"
            , "⬆ Install new version v{1}"
            , "⬆ Zainstaluj nową wersję v{1}"],
        ["tray.updateAvailNoVer"
            , "⬆ 새 버전 설치하기"
            , "⬆ Install new version"
            , "⬆ Zainstaluj nową wersję"],

        ; --- 정보 · 업데이트 창: 제목 · 사용법 ---
        ["win.title"
            , "{1} - 정보 · 업데이트"
            , "{1} - About · Updates"
            , "{1} - Informacje · Aktualizacje"],
        ["usage.heading"
            , "사용법"
            , "Usage"
            , "Użycie"],
        ["usage.1"
            , "Win + Shift + Z 를 누르면 메뉴가 열립니다."
            , "Press Win + Shift + Z to open the menu."
            , "Naciśnij Win + Shift + Z, aby otworzyć menu."],
        ["usage.2"
            , "누른 채로 Z 를 한 번 더 누를 때마다 다음 메뉴 그룹으로 바뀌고,"
            , "Keep holding and press Z again to switch to the next menu group,"
            , "Trzymając klawisze, naciśnij Z ponownie, aby przejść do następnej grupy menu,"],
        ["usage.3"
            , "손을 떼면 그 그룹의 메뉴가 열립니다."
            , "then release the keys to open that group's menu."
            , "a po puszczeniu klawiszy otworzy się menu tej grupy."],
        ["usage.4"
            , "고른 줄에 적힌 받는 사람 · 참조 · 본문으로 전달 초안을 만듭니다."
            , "Your pick builds a forward draft from the To, Cc and body on that row."
            , "Wybrana pozycja tworzy wersję roboczą przekazania z adresatami, DW i treścią z tego wiersza."],
        ["usage.5"
            , "보내는 것은 직접 하십니다. 이 앱은 메일을 보내지 않습니다."
            , "You send the message yourself. This app never sends mail."
            , "Wiadomość wysyłasz samodzielnie. Ta aplikacja nigdy nie wysyła poczty."],

        ; --- 정보 · 업데이트 창: 지금 설정된 메뉴 그룹 · 설정 폴더 ---
        ["groups.head"
            , "지금 설정된 메뉴 그룹"
            , "Current menu groups"
            , "Aktualne grupy menu"],
        ["groups.line"
            , "  Z {1}번 → {2}"
            , "  Z ×{1} → {2}"
            , "  Z ×{1} → {2}"],
        ["groups.unreadable"
            , "설정을 읽지 못해 메뉴 그룹을 보여 드릴 수 없습니다."
            , "The settings could not be read, so the menu groups cannot be shown."
            , "Nie udało się wczytać ustawień, więc nie można pokazać grup menu."],
        ["groups.none"
            , "메뉴 그룹이 하나도 없습니다."
            , "There are no menu groups."
            , "Brak grup menu."],
        ["win.dir"
            , "설정 폴더: {1}"
            , "Settings folder: {1}"
            , "Folder ustawień: {1}"],

        ; --- 정보 · 업데이트 창: 버튼 · 체크박스 ---
        ["btn.check"
            , "지금 확인"
            , "Check now"
            , "Sprawdź teraz"],
        ["btn.install"
            , "내려받아 설치"
            , "Download and install"
            , "Pobierz i zainstaluj"],
        ["btn.openRelease"
            , "릴리즈 페이지 열기"
            , "Open releases page"
            , "Otwórz stronę wydań"],
        ["win.auto"
            , "하루에 한 번 자동으로 확인"
            , "Check automatically once a day"
            , "Sprawdzaj automatycznie raz dziennie"],
        ["win.hint"
            , "새 버전이 있으면 트레이 글자만 바뀝니다. 설치는 언제나 직접 고르십니다."
            , "When a new version exists, only the tray label changes. You always choose whether to install."
            , "Gdy jest nowa wersja, zmienia się tylko napis w zasobniku. O instalacji zawsze decydujesz Ty."],

        ; --- 업데이트 상태 (UpdatePlan.StatusText) ---
        ["status.unchecked"
            , "아직 확인하지 않았습니다."
            , "Not checked yet."
            , "Jeszcze nie sprawdzono."],
        ["status.off"
            , "자동 확인이 꺼져 있습니다."
            , "Automatic checking is off."
            , "Automatyczne sprawdzanie jest wyłączone."],
        ["status.available"
            , "새 버전이 있습니다: v{1}"
            , "A new version is available: v{1}"
            , "Dostępna jest nowa wersja: v{1}"],
        ["status.upToDate"
            , "최신입니다 (v{1})."
            , "You are up to date (v{1})."
            , "Masz najnowszą wersję (v{1})."],
        ["status.localNewer"
            , "이 PC 가 더 새 버전입니다 (배포본 v{1})."
            , "This PC has a newer version (released: v{1})."
            , "Ten komputer ma nowszą wersję (wydana: v{1})."],
        ["status.error"
            , "확인하지 못했습니다."
            , "Could not check."
            , "Nie udało się sprawdzić."],
        ["status.errorDetail"
            , "확인하지 못했습니다: {1}"
            , "Could not check: {1}"
            , "Nie udało się sprawdzić: {1}"],
        ["status.asset"
            , "{1} ({2})"
            , "{1} ({2})"
            , "{1} ({2})"],
        ["status.sizeUnknown"
            , "크기 모름"
            , "size unknown"
            , "rozmiar nieznany"],
        ["busy.checking"
            , "확인하는 중..."
            , "Checking..."
            , "Sprawdzanie..."],
        ["busy.downloading"
            , "내려받는 중..."
            , "Downloading..."
            , "Pobieranie..."],

        ; --- 알림 창 ---
        ["msg.title"
            , "업데이트"
            , "Update"
            , "Aktualizacja"],
        ["msg.installTitle"
            , "업데이트 설치"
            , "Install update"
            , "Instalacja aktualizacji"],
        ["msg.saveFailed"
            , "설정을 저장하지 못했습니다.`n`n{1}"
            , "The setting could not be saved.`n`n{1}"
            , "Nie udało się zapisać ustawienia.`n`n{1}"],
        ["msg.blockerUnknown"
            , "설치해도 되는지 확인하지 못했습니다.`n`n{1}"
            , "Could not check whether it is safe to install.`n`n{1}"
            , "Nie udało się sprawdzić, czy można instalować.`n`n{1}"],
        ["msg.noUpdate"
            , "설치할 새 버전이 없습니다."
            , "There is no new version to install."
            , "Brak nowej wersji do zainstalowania."],
        ["msg.confirmInstall"
            , "v{1} 를 내려받아 설치할까요?`n`n받은 뒤 크기 · SHA-256 · 서명(게시자)을 확인하고, 하나라도 맞지 않으면 설치하지 않습니다.`n`n설치하는 동안 이 프로그램은 닫혔다가, 끝나면 저절로 다시 켜집니다. 설정 폴더(UserSetting)는 그대로 보존됩니다."
            , "Download and install v{1}?`n`nAfter the download, the size, SHA-256 and signature (publisher) are verified. If any one does not match, nothing is installed.`n`nThe program closes during the installation and starts again by itself when it finishes. Your settings folder (UserSetting) is kept as it is."
            , "Pobrać i zainstalować v{1}?`n`nPo pobraniu sprawdzany jest rozmiar, SHA-256 i podpis (wydawca). Jeśli cokolwiek się nie zgadza, nic nie zostanie zainstalowane.`n`nPodczas instalacji program zostanie zamknięty, a po jej zakończeniu uruchomi się ponownie. Folder ustawień (UserSetting) zostaje bez zmian."],
        ["msg.prepareFailed"
            , "설치를 준비하지 못했습니다.`n`n{1}"
            , "The installation could not be prepared.`n`n{1}"
            , "Nie udało się przygotować instalacji.`n`n{1}"],
        ["msg.handoffFailed"
            , "설치 프로그램을 띄우지 못했습니다.`n`n{1}`n`n받아 둔 파일: {2}"
            , "The installer could not be started.`n`n{1}`n`nDownloaded file: {2}"
            , "Nie udało się uruchomić instalatora.`n`n{1}`n`nPobrany plik: {2}"],
        ["msg.repoBad"
            , "저장소 이름이 소유자/이름 모양이 아닙니다."
            , "The repository name is not in owner/name form."
            , "Nazwa repozytorium nie ma postaci właściciel/nazwa."],
        ["msg.noBrowser"
            , "브라우저를 열 수 없습니다."
            , "The browser cannot be opened."
            , "Nie można otworzyć przeglądarki."],
        ["msg.openReleaseFailed"
            , "릴리즈 페이지를 열지 못했습니다.`n`n{1}"
            , "The releases page could not be opened.`n`n{1}"
            , "Nie udało się otworzyć strony wydań.`n`n{1}"],

        ; --- 업데이트 오류 (UpdateManager.Fail 의 키). 메시지 원문(한국어)은 로그용으로 남는다 ---
        ["err.releaseNotFound"
            , "릴리즈를 찾지 못했습니다 ({1}).`n`n아직 공개된 릴리즈가 없을 수 있습니다."
            , "The release was not found ({1}).`n`nNo release may have been published yet."
            , "Nie znaleziono wydania ({1}).`n`nByć może nie opublikowano jeszcze żadnego wydania."],
        ["err.rateLimit"
            , "깃허브가 요청을 거절했습니다 (HTTP {1}).`n`n시간당 확인 횟수 제한에 걸렸을 수 있습니다. 잠시 뒤 다시 확인해 주세요."
            , "GitHub refused the request (HTTP {1}).`n`nThe hourly limit on checks may have been reached. Please try again in a little while."
            , "GitHub odrzucił żądanie (HTTP {1}).`n`nMógł zostać osiągnięty godzinowy limit sprawdzeń. Spróbuj ponownie za chwilę."],
        ["err.noUpdate"
            , "설치할 새 버전이 없습니다. 먼저 확인해 주세요."
            , "There is no new version to install. Please check first."
            , "Brak nowej wersji do zainstalowania. Najpierw sprawdź aktualizacje."],
        ["err.noHash"
            , "설치 파일의 검증값을 얻지 못했습니다. 설치하지 않았습니다."
            , "The installer's checksum could not be obtained. Nothing was installed."
            , "Nie udało się uzyskać sumy kontrolnej instalatora. Nic nie zainstalowano."],
        ["err.fileMissing"
            , "받은 설치 파일이 없습니다: {1}"
            , "The downloaded installer is missing: {1}"
            , "Brak pobranego instalatora: {1}"],
        ["err.sizeMismatch"
            , "설치 파일 크기가 다릅니다. 받은 {1} 바이트, 기대한 {2} 바이트."
            , "The installer size does not match. Received {1} bytes, expected {2} bytes."
            , "Rozmiar instalatora się nie zgadza. Pobrano (bajty): {1}, oczekiwano (bajty): {2}."],
        ["err.hashMismatch"
            , "설치 파일의 SHA-256 이 매니페스트와 다릅니다. 설치하지 않았습니다."
            , "The installer's SHA-256 does not match the manifest. Nothing was installed."
            , "Suma SHA-256 instalatora nie zgadza się z manifestem. Nic nie zainstalowano."],
        ["err.installerMissing"
            , "설치 파일이 없습니다: {1}"
            , "The installer file is missing: {1}"
            , "Brak pliku instalatora: {1}"],
        ["err.versionUnknown"
            , "이 빌드의 버전을 알 수 없어 비교할 수 없습니다."
            , "The version of this build is unknown, so it cannot be compared."
            , "Wersja tej kompilacji jest nieznana, więc nie można jej porównać."],
        ["err.badAssetId"
            , "자산 번호가 올바르지 않습니다."
            , "The asset number is not valid."
            , "Numer zasobu jest nieprawidłowy."],
        ["err.settingsUnavailable"
            , "설정을 읽지 못해 바꿀 수 없습니다."
            , "The settings could not be read, so this cannot be changed."
            , "Nie udało się wczytać ustawień, więc nie można tego zmienić."],

        ; --- 루트(조립 루트)가 띄우는 트레이 관련 알림 ---
        ["root.alreadyRunning"
            , "{1} 이(가) 이미 실행 중입니다.`n`n설정 창은 트레이 아이콘의 메뉴에서 여십시오.`n`n설정 폴더를 덮어쓰는 주인을 하나로 두기 위해, 두 번째 설정 창은 열지 않습니다."
            , "{1} is already running.`n`nOpen the settings window from the tray icon's menu.`n`nTo keep a single owner of the settings folder, a second settings window is not opened."
            , "Aplikacja {1} jest już uruchomiona.`n`nOtwórz okno ustawień z menu ikony w zasobniku.`n`nAby tylko jedna instancja zarządzała folderem ustawień, drugie okno ustawień nie zostanie otwarte."],
        ["root.settingsOpen"
            , "설정 화면이 열려 있습니다.`n`n설치하는 동안 프로그램이 닫히므로, 고치던 것이 있으면 저장하고 설정 화면을 닫은 뒤 다시 [내려받아 설치] 를 눌러 주세요."
            , "The settings window is open.`n`nThe program closes during the installation, so save anything you were editing, close the settings window and press [Download and install] again."
            , "Okno ustawień jest otwarte.`n`nPodczas instalacji program zostanie zamknięty. Zapisz zmiany, zamknij okno ustawień i ponownie naciśnij [Pobierz i zainstaluj]."],
        ["root.updateWinFailed"
            , "정보 · 업데이트 창을 열지 못했습니다.`n`n{1}"
            , "The About and Updates window could not be opened.`n`n{1}"
            , "Nie udało się otworzyć okna informacji i aktualizacji.`n`n{1}"],
        ["root.noReleaseUrl"
            , "릴리즈 주소를 만들지 못했습니다."
            , "The releases address could not be built."
            , "Nie udało się utworzyć adresu strony wydań."],
        ["root.openPageFailed"
            , "페이지를 열지 못했습니다.`n`n{1}`n`n{2}"
            , "The page could not be opened.`n`n{1}`n`n{2}"
            , "Nie udało się otworzyć strony.`n`n{1}`n`n{2}"],
        ["root.autostartOn"
            , "✔ 윈도우 시작 시 자동 실행이 등록되었습니다."
            , "✔ Start with Windows is turned on."
            , "✔ Uruchamianie z Windows zostało włączone."],
        ["root.autostartOff"
            , "✔ 윈도우 시작 시 자동 실행이 해제되었습니다."
            , "✔ Start with Windows is turned off."
            , "✔ Uruchamianie z Windows zostało wyłączone."],
        ["root.autostartFailed"
            , "자동 실행 설정을 바꾸지 못했습니다.`n`n{1}"
            , "The Start with Windows setting could not be changed.`n`n{1}"
            , "Nie udało się zmienić ustawienia uruchamiania z Windows.`n`n{1}"]
    ]
}
