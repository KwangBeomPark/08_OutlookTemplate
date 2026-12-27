#Requires AutoHotkey v2.0
#SingleInstance Off
;@Ahk2Exe-SetVersion 1.6.9.0
; ==============================================================================
; OutlookTemplate (App08) - 결재 메일 전달 및 업무 액션 도크
;
; 이 파일이 **조립 루트**다. #Include 를 쓰는 유일한 파일이고, 계층 순서대로
; L0 -> L1 -> L2 -> L3 으로 포함한다 (docs/ARCHITECTURE.md §2.1).
;
; 6단계부터 엔진은 하나뿐이다. 옛 AppConfig/MenuBuilder/OutlookForwarder/
; ManagerGui 경로와 settings.ini 의 Engine 키는 사라졌다. 두 구현을 영구히
; 유지하지 않는다는 것이 1.0 재설계의 전제였다 (CHANGELOG).
; 예전 settings.ini 에 남아 있는 Engine= 줄은 모르는 키로 보존되고 무시된다.
; ==============================================================================

; --- L0 인프라 -----------------------------------------------------------------
#Include infra\AppPaths.ahk
#Include infra\CsvStore.ahk
#Include infra\ExcelBridge.ahk
#Include infra\HtmlClipboard.ahk
#Include infra\ClipboardService.ahk
#Include infra\WindowDriver.ahk
#Include infra\ShellRunner.ahk
#Include infra\StartupManager.ahk
#Include infra\HttpClient.ahk
#Include infra\FileHasher.ahk
#Include infra\SignatureVerifier.ahk
; --- L1 도메인 -----------------------------------------------------------------
#Include domain\I18n.ahk
#Include domain\StringsCore.ahk
#Include domain\StringsSettings.ahk
#Include domain\StringsPreview.ahk
#Include domain\StringsRoot.ahk
#Include domain\StringsWorkbook.ahk
#Include domain\StringsData.ahk
#Include domain\StringsDomain.ahk
#Include domain\Models.ahk
#Include domain\WorkbookSchema.ahk
#Include domain\Catalog.ahk
#Include domain\RecipientMigration.ahk
#Include domain\ActionRegistry.ahk
#Include domain\EditSession.ahk
#Include domain\TableDiff.ahk
#Include domain\FirstSetup.ahk
#Include domain\GroupDraft.ahk
#Include domain\MenuDraft.ahk
#Include domain\MenuTableView.ahk
#Include domain\HtmlTidy.ahk
#Include domain\ReleaseJson.ahk
#Include domain\UpdatePlan.ahk
; --- L2 응용 -------------------------------------------------------------------
#Include app\SettingsStore.ahk
#Include app\Repository.ahk
#Include app\CandidateCheck.ahk
#Include app\SettingsPublisher.ahk
#Include app\WorkbookService.ahk
#Include app\PackageService.ahk
#Include app\SnapshotRestore.ahk
#Include app\SettingsSnapshots.ahk
#Include app\SettingsChanges.ahk
#Include app\ComposeAdapter.ahk
#Include app\Wiring.ahk
#Include app\UpdateManager.ahk
; --- L3 화면 -------------------------------------------------------------------
#Include ui\MenuPresenter.ahk
#Include ui\ListDraw.ahk
#Include ui\MenuTable.ahk
#Include ui\GroupTable.ahk
#Include ui\PreviewWindow.ahk
#Include ui\AskDialog.ahk
#Include ui\MenuDialogs.ahk
#Include ui\SettingsWindow.ahk
#Include ui\UpdateWindow.ahk

global AppName := "Outlook Template"
global AppVersion := ReadAppVersion()
global IconPath := ResolveAppIcon()

; 설정에 저장소가 적혀 있지 않을 때 쓸 기본값. 이 앱이 사는 곳이다.
; 사내 정보가 아니다 - installer/setup.iss 의 MyAppURL 과 같은 주소다.
global DefaultRepository := "KwangBeomPark/08_OutlookTemplate"

global AppDataDir := ""      ; 설정 폴더 (UserSetting). 시작할 때 한 번 정해진다
global AppSettings := 0      ; SettingsStore (읽지 못하면 0 - 전부 기본값으로 간다)
global Engine := 0           ; 조립된 엔진. 설정 검증에 실패하면 0 으로 남는다
global RepairManager := 0    ; 시작에 실패했을 때 연 설정 화면 { Repo, Win }. 고쳐서 적용하면 엔진이 이것을 이어받는다
global PreviewWin := 0       ; 전달 미리보기 창 (처음 열 때 만든다)
global Updater := 0          ; UpdateManager. **엔진과 따로 산다** (아래 StartUpdater 참고)
global UpdateWin := 0        ; 업데이트 창 (처음 열 때 만든다)
global UpdateCheckPeriodMs := 3600000    ; 확인 일정의 주기. 네트워크 간격은 따로다 (RunUpdateCheck)
; 화면 언어. 시작하자마자 ResolveAppLang 이 settings.ini 와 Windows 화면 언어로 다시 정한다
; (복구 창이 뜨기 전). 그 전에 쓰이는 값이 한국어이고, --self-test 는 이 값 그대로 돈다 -
; 사용자 ini 와 무관하다.
global AppLang := Lang("ko")
global FirstSetupShown := false     ; 이 실행에서 첫 세팅 창을 열었다 (업데이트 확인은 다음 실행에 묻는다)
global LastUpdateTrayLabel := UpdatePlan.DefaultTrayLabel(AppLang)   ; 트레이에 지금 그려진 글자
; 설정 화면은 Engine.Manager 가 들고 있다. 전역을 따로 두지 않는다.

; ★ 설치본에는 VERSION 파일이 **없다.** installer/setup.iss 는 exe · data · assets
;   만 깐다. 그래서 설치해 쓰시는 분은 전부 설정 창 제목에서 "(v1.0.0)" 을 보셨고,
;   더 나쁘게는 갱신 판단(UpdatePlan.Classify)도 그 1.0.0 으로 했다 - 채널을 켜면
;   새 판을 깔아도 영원히 "새 판이 있습니다" 가 된다.
;
;   컴파일된 exe 는 자기 버전을 자원으로 들고 있고(`;@Ahk2Exe-SetVersion`), 그것이
;   VERSION 과 같은지는 static-check 가 본다. 그러니 **설치본에서는 그것이 유일하고
;   가장 믿을 만한 근거**다. 파일을 더 깔아 근거를 둘로 만들지 않는다 - 둘이 되면
;   어긋날 수 있다.
ReadAppVersion() {
    if (A_IsCompiled) {
        try {
            ver := UpdatePlan.VersionFromFileVersion(FileGetVersion(A_ScriptFullPath))
            if (ver != "")
                return ver
        }
    }
    ; 소스로 돌릴 때(개발 · 포터블 스크립트)는 저장소의 VERSION 이 사실이다.
    for vPath in [AppPaths.AppRoot() "\VERSION", A_ScriptDir "\VERSION"] {
        if FileExist(vPath) {
            try {
                ver := Trim(FileRead(vPath, "UTF-8"), " `t`r`n")
                if (ver != "")
                    return ver
            }
        }
    }
    return "1.0.0"
}

ResolveAppIcon() {
    for p in [AppPaths.AppRoot() "\assets\OutlookTemplate.ico", A_ScriptDir "\assets\OutlookTemplate.ico"] {
        if FileExist(p)
            return p
    }
    return ""
}

; ==============================================================================
; 1. 커맨드라인 인자
; ==============================================================================
; ★★ `--manager` 는 **여기서 실행하지 않는다.** 뮤텍스 뒤로 미룬다.
;
;    전에는 이 자리에서 바로 띄우고 `return` 했다. 그래서 단독 설정 화면은 단일
;    인스턴스 검사를 **지나치지 않고 건너뛰었다.** 설정 화면이 네 표를 읽기만 할
;    때는 티가 안 났지만, 이제 [읽어오기] 가 네 장을 **덮어쓰는** 동작이 되므로
;    둘이 동시에 덮어쓸 수 있다. 섞인 설정이 생기는 길이 하나 더 있는 셈이다.
;
;    `--self-test` 는 그대로 둔다. 설정 폴더를 보지도 쓰지도 않으므로(시험이 그것을
;    못박고 있다) 돌고 있는 앱과 겹쳐도 안전하고, 빌드 중에 불려야 한다.
global WantStandaloneManager := false
for _, arg in A_Args {
    if (arg = "--self-test") {
        ExitApp RunSelfTest()
    } else if (arg = "--manager") {
        WantStandaloneManager := true
        break
    }
}

; ==============================================================================
; 2. 단일 인스턴스 뮤텍스
; ==============================================================================
; ★ 화면 언어는 **어떤 창보다 먼저** 정한다 - 아래 "이미 실행 중" 알림, 설정 복구 창
;   (EnsureDataDir), --manager 길이 모두 창을 띄울 수 있다. settings.ini 의 Language 만 읽는
;   읽기 전용 확인이라 단일 인스턴스 규칙과 부딪히지 않는다. (--self-test 는 이 앞에서 끝난다)
;   복구 · 시작 실패 창은 아직 한국어다 - 이후 단계에서 옮긴다.
;   이 값은 **임시**다: 설정을 읽은 뒤(LoadSettings)에 최종 설정으로 다시 정한다 -
;   첫 실행에서 시드가 복사되면 settings.ini 가 그때 생기기 때문이다.
AppLang := ResolveAppLang()
LastUpdateTrayLabel := UpdatePlan.DefaultTrayLabel(AppLang)

global AppMutex := DllCall("CreateMutexW", "Ptr", 0, "Int", 0, "Str", "Local\App08_OutlookTemplate", "Ptr")
if !AppMutex {
    throw OSError()
}
if (A_LastError = 183) { ; ERROR_ALREADY_EXISTS
    DllCall("CloseHandle", "Ptr", AppMutex)
    ; ★★ 단독 설정 화면을 열려던 길이면 **조용히 사라지지 않는다.**
    ;
    ;    전에는 `--manager` 가 뮤텍스보다 먼저 돌아서 언제나 열렸다. 이제 이 길도
    ;    단일 인스턴스 규칙을 따르는데(설정 폴더를 덮어쓰는 주인을 하나로 두려고),
    ;    그대로 두면 **눌렀는데 아무 일도 안 일어난다.** 그러면 사람은 같은 것을
    ;    또 누른다. 실제로 이 자리에서 그렇게 됐다.
    if WantStandaloneManager {
        ; ★ 메뉴 항목 이름을 적지 않는다: 이미 떠 있는 앱의 트레이는 다른 언어일 수 있다
        ;   (ini 를 바꾼 뒤 다시 실행한 경우). "트레이 메뉴에서 여십시오" 까지만 말한다.
        MsgBox(AppLang.Tr("root.alreadyRunning", AppName), AppName, "Iconi")
    }
    ExitApp 0
}

; 단축키를 등록하지 못한 경우에도 트레이와 설정 화면은 살아 있어야 한다.
; (단축키가 하나도 없으면 AHK 는 스크립트를 그냥 끝낸다)
Persistent(true)

; ★ 뮤텍스를 잡은 **뒤에** 단독 설정 화면을 띄운다. 이제 이 길도 단일 인스턴스
;   규칙을 따르므로, 설정 폴더를 덮어쓰는 주인이 언제나 하나다.
;   뮤텍스 핸들은 프로세스가 살아 있는 동안 그대로 들고 있는다.
if WantStandaloneManager {
    ShowStandaloneManager()
    return
}
InstallKeybdHook()

; ==============================================================================
; 3. 시작
; ==============================================================================
AppDataDir := EnsureDataDir()
AppSettings := LoadSettings(AppDataDir)
; 최종 설정으로 화면 언어를 다시 정한다 (위의 값은 복구 창용 임시값이다).
AppLang := ResolveAppLang(AppSettings, AppDataDir)
LastUpdateTrayLabel := UpdatePlan.DefaultTrayLabel(AppLang)
OfferLegacyTidy()
StartUpdater()
StartEngine()
ApplyAppIcon()
FirstSetupShown := OpenFirstSetup()
OfferUpdateCheck()
ScheduleUpdateChecks()

; ==============================================================================
; 4. 설정 폴더 준비
;
; ★ v0.5 INI 이관은 1.1.1 에서 **제거했다.** 다시 넣지 않는다.
;
;   그 변환기는 실제 v0.5 파일 형식을 잘못 읽었다. 진짜 파일은
;       [Menu.<메뉴>]        1=item1|<담당자>        ← "규칙 ID | 사람 이름"
;       [Rule.<메뉴>.item1]  ToGroups=... CcGroups=...  ← 진짜 수신자는 여기
;   인데, 변환기는 "item1|<담당자>" 를 "이메일|그룹" 으로 읽고 [Rule.*] 은
;   아예 보지 않았다. 그래서 존재하지 않는 토큰만 가득한 설정을 만들어 냈다.
;
;   아무도 부르지 않는 코드였기에 틀린 채로 2년을 버텼고, 6단계에서 배선하자마자
;   v0.5 INI 가 남아 있던 PC 의 첫 설치를 망가뜨렸다. 시드보다 먼저 돌기 때문에
;   멀쩡한 기본값이 쓰이지도 못했다.
;
;   고쳐 쓰지 않고 지운 이유: 맞게 고치려면 [Rule.*] 의 의미를 표본 하나로
;   역추적해야 하는데, 정작 그 경로를 필요로 하는 사람이 없다. 쓰던 사람은 이미 .csv 로
;   옮겨 왔고 팀원은 설치 프로그램이 기본값을 깔아 준다. 남겨 두면 득은 없고
;   첫 실행을 막는 위험만 있다.
; ==============================================================================
; ★★ `AppPaths.Resolve()` **보다 먼저** 끊긴 설정 적용을 수습한다.
;
;    Resolve 뒤에 보면 이미 늦다. Resolve 는 세 가지를 하는데 전부 끊긴 상태를
;    지워 버린다:
;      - MigrateTableNames 가 파일 **이름을 바꾼다**
;      - CopyMissingFiles 가 빠진 표를 **공장 기본값으로 메운다** (그러면 사용자
;        표 셋 + 공장 표 한 장이 섞인다 - 조용히)
;      - 실패 경로가 **시드 폴더**를 돌려줘서, 끊긴 설정 폴더가 아예 안 보인다
;
;    그래서 경로만 계산해 수습을 먼저 하고, 깨끗해진 뒤에 Resolve 를 부른다.
;    수습하지 못하면 **Resolve 를 부르지 않는다** - 시드가 섞는 것을 막는 것이
;    이 순서의 전부다.
EnsureDataDir() {
    ; 아직 폴더를 만들지 않는다. 자리만 계산한다.
    raw := ""
    try raw := AppPaths.UserSettingDir()

    if (raw != "" && DirExist(raw) && SettingsPublisher.HasPending(raw)) {
        res := SettingsPublisher({ AppVersion: AppVersion, Lang: AppLang }).Recover(raw)
        if !res.Ok {
            MsgBox(res.Problem, AppLang.Tr("root.recoverTitle", AppName), "Icon!")
            ; ★ 던진다. **여기서 Resolve 로 넘어가면 시드가 섞은 설정 위에 기본값을
            ;   얹는다.** 그것만은 막아야 한다.
            ;
            ; ★ 어디로 가는지 정확히 적어 둔다 (전에는 "고칠 화면으로 데려간다" 고
            ;   적혀 있었는데, 트레이로 시작한 경우에는 사실이 아니다):
            ;     --manager  -> ShowStandaloneManager 의 try 가 받아 메시지를 띄운다
            ;     트레이     -> 받는 곳이 없다. 위의 수습 안내를 띄운 **뒤에**
            ;                   AHK 기본 오류 창이 뜨고 앱이 선다.
            ;   어느 쪽이든 사용자는 **무엇을 하면 되는지 위에서 이미 읽었다.**
            ;   그 안내가 pending 파일 자리와 순서까지 말한다.
            ; 트레이 길에서는 이 오류를 AHK 기본 오류 창이 Message 그대로 보인다 - 그래서 Message 도
            ; 화면 언어로 둔다 (I18n.Err 의 Message 는 한국어다).
            stop := I18n.Err("root.recoverFailed")
            stop.Message := AppLang.Tr("root.recoverFailed")
            throw stop
        }
        if res.Recovered {
            MsgBox(AppLang.Tr("root.recovered", res.Written.Length),
                AppName, "Iconi")
        }
    }
    try
        return AppPaths.Resolve()
    catch as err {
        ; 설정 폴더를 만들지 못했다. 설치 폴더의 예시로 대신 돌지 않는다.
        MsgBox(AppLang.ErrText(err), AppName, "Icon!")
        ExitApp 1
    }
}

; 화면 언어: settings.ini 의 Language(auto|ko|en|pl)만 먼저 본다. 파일이 없거나 깨졌거나
; 못 읽으면 auto 다. auto 는 Windows 화면 언어(LANGID)를 따른다 - 판단은 L1(I18n.Resolve)이 한다.
; 읽기만 한다: 폴더도 파일도 만들지 않으므로 복구 순서(EnsureDataDir)는 그대로다.
ResolveAppLang(settings := 0, dataDir := "") {
    setting := I18n.DefaultSetting
    if IsObject(settings) {
        ; 최종 설정(LoadSettings 의 결과)
        try setting := settings.Get("Language")
    } else {
        ; 아직 설정을 읽기 전이거나 읽지 못했다: 파일에서 Language 만 본다
        try setting := SettingsStore.PeekLanguage((dataDir != "" ? dataDir : AppPaths.UserSettingDir()) . "\settings.ini")
    }
    langId := 0
    try langId := DllCall("GetUserDefaultUILanguage", "UShort")
    return Lang(I18n.Resolve(setting, langId))
}

; settings.ini 를 읽는다. 없는 것은 정상이고, 그때는 전부 기본값이다.
; 인코딩이 불확실하면 SettingsStore 가 던진다 - 읽지 못한 파일을 기본값으로
; 덮어쓰는 사고를 막기 위해서다. 그 경우에도 앱은 기본값으로 뜬다.
LoadSettings(dataDir) {
    try {
        store := SettingsStore(dataDir . "\settings.ini")
        store.Load()
        return store
    } catch as err {
        MsgBox(AppLang.Tr("root.settingsReadFailed", AppLang.ErrText(err)),
            AppName, "Icon!")
        return 0
    }
}

; ==============================================================================
; 4.5 업데이터
;
; ★ 엔진과 **따로** 만든다. 설정이 깨져 엔진이 뜨지 못한 상태에서도 업데이트는
;   되어야 한다 - 고칠 내용이 새 버전에 들어 있을 수 있기 때문이다. 그래서
;   카탈로그도 전달 경로도 보지 않는다.
;
; 기본 채널은 Off 다 (SettingsStore.Schema). 켜지 않으면 네트워크로 한 번도
; 나가지 않는다.
; ==============================================================================
; 이관이 끝나 아무도 읽지 않는 옛 .csv 가 남아 있으면 한 번 묻고 치운다.
;
; 왜 시작할 때인가: 사용자가 설정 폴더를 열어 보는 순간 파일이 아홉 개여서
; 어느 게 진짜인지 알 수 없다. 그 혼동은 앱이 먼저 치워 주는 것이 맞다.
;
; ★ 매번 묻지 않는다. 한 번 물어본 뒤에는 답과 상관없이 다시 묻지 않는다 -
;   매 시작마다 뜬는 창은 고친다기보다 꺼버리게 만드는 종류의 방해다.
; ★ 치우는 것은 휴지통이다. 지우지 않는다.
OfferLegacyTidy() {
    global AppSettings, AppDataDir
    try {
        leftovers := AppPaths.LeftoverLegacyFiles(AppDataDir)
        if (leftovers.Length = 0)
            return
        if (AppSettings != 0 && AppSettings.Get("LegacyTidyAsked"))
            return

        names := ""
        for p in leftovers {
            n := ""
            SplitPath(p, &n)
            names .= "  · " . n . "`n"
        }
        ; 질문은 번역한 단추 창으로 묻는다 (MsgBox 단추는 Windows 언어를 따른다)
        ans := AskDialog.YesNo(AppLang, AppLang.Tr("root.tidyAsk", names), AppName) ? "Yes" : "No"

        if (AppSettings != 0) {
            try AppSettings.Set("LegacyTidyAsked", true)
            try AppSettings.Save()
        }
        if (ans != "Yes")
            return

        moved := CsvStore.RecycleFiles(leftovers)
        if (moved.Length > 0)
            MsgBox(AppLang.Tr("root.tidyDone", moved.Length),
                AppName, "Iconi")
    } catch {
        ; 정리는 편의 기능이다. 실패해도 앱을 세우지 않는다.
    }
}

StartUpdater() {
    global Updater
    try {
        Updater := UpdateManager({
            Settings: AppSettings,
            CurrentVersion: AppVersion,
            ExePath: A_ScriptFullPath,
            DefaultRepository: DefaultRepository
        })
    } catch as err {
        ; 업데이터가 없다고 앱이 멈추지 않는다. 트레이 항목만 비활성화된다.
        Updater := 0
    }
}

; 새로 설치했으면 설정 창을 열어 받는 사람 주소부터 받는다 (docs/design/menu-editor.md §2.8). 열었으면 true.
OpenFirstSetup() {
    global Engine
    try {
        if (Engine = 0 || !Engine.Manager.NeedsFirstSetup)
            return false
        Engine.Manager.ShowFirstSetup()
        return Engine.Manager.IsOpen
    } catch {
        return false          ; 안내 창을 열지 못해도 앱은 돈다
    }
}

; 처음 한 번만 묻는다: "새 버전을 확인할까요?" (1.4.0)
;
; ★ 기본값은 그대로 Off 다. 묻기 전에는 네트워크로 한 번도 나가지 않는다.
;   그런데 Off 를 켜는 길이 [정보 · 업데이트] 창 하나뿐이면 사실상 아무도 켜지 않는다 -
;   설치해 쓰시는 분은 새 판이 나온 줄도 모르고 옛 판을 쓴다. 그래서 한 번 묻는다.
; ★ 한 번 물은 뒤에는 답과 상관없이 다시 묻지 않는다 (OfferLegacyTidy 와 같은 규칙).
; ★ 이미 켜 둔 PC 에는 묻지 않는다. 고른 것을 바꾸지 않는다.
; ★ 소스로 돌릴 때는 묻지 않는다. 설치 파일로 바꿔 끼울 exe 가 없다.
; 설치는 여기서도 언제나 사용자가 고른다 - 켜는 것은 **확인**뿐이다.
OfferUpdateCheck() {
    global Updater, AppSettings, FirstSetupShown
    try {
        if (Updater = 0 || AppSettings = 0 || !A_IsCompiled)
            return
        if FirstSetupShown           ; 주소부터 넣는 중이다. 세팅을 마친 다음 실행에서 묻는다
            return
        if Updater.IsEnabled
            return
        if AppSettings.Get("UpdateAsked")
            return

        ans := AskDialog.YesNo(AppLang, AppLang.Tr("root.updateAsk"), AppName) ? "Yes" : "No"

        try AppSettings.Set("UpdateAsked", true)
        if (ans = "Yes")
            try AppSettings.Set("Channel", "GitHub")
        try AppSettings.Save()
    } catch {
        ; 묻는 것은 편의 기능이다. 실패해도 앱을 세우지 않는다.
    }
}

; 확인 일정 (SPEC §7.0: 확인과 설치를 분리한다).
;
; 시작 5초 뒤에 처음 보고, 그 뒤로는 **한 시간마다** 다시 본다. 앱은 로그온부터
; 하루 종일 떠 있으므로 시작할 때 한 번만 보면 며칠씩 새 판을 모른다.
; 한 시간마다 네트워크로 나가는 것은 **아니다** - CheckNow(false) 가 확인 간격
; (UpdatePlan.CheckIntervalHours, 24시간)을 보고, 간격이 안 지났으면 기록만 읽는다.
;
; ★ 꺼져 있어도 일정은 건다. 업데이트 창에서 켠 뒤에 앱을 다시 켜지 않아도
;   돌게 하려는 것이다. 꺼져 있으면 RunUpdateCheck 가 아무것도 하지 않는다.
; (주기 UpdateCheckPeriodMs 는 맨 위 전역에 있다 - 아래에 두면 시작 질문 창이
;  떠 있는 동안 타이머가 먼저 돌아 값이 아직 없다)
ScheduleUpdateChecks() {
    global Updater
    if (Updater = 0)
        return
    SetTimer(RunUpdateCheck, -5000)
}

; 시작하자마자 네트워크를 건드리면 로그온 직후 느린 구간과 겹친다.
; CheckNow 는 던지지 않고 결과를 상태에 적으므로, 실패해도 조용히 지나간다.
RunUpdateCheck() {
    global Updater, UpdateWin, UpdateCheckPeriodMs
    ; 다음 차례를 먼저 건다. 아래에서 무슨 일이 생겨도 일정이 끊기지 않는다.
    SetTimer(RunUpdateCheck, UpdateCheckPeriodMs)
    if (Updater = 0 || !Updater.IsEnabled)
        return
    ; 사람이 업데이트 창을 보고 있으면 끼어들지 않는다 - 창이 상태를 직접 다룬다.
    if (UpdateWin != 0 && UpdateWin.IsOpen)
        return
    Updater.CheckNow(false)
    ; 새 버전이 있으면 트레이 글자가 바뀐다. 알림 창은 띄우지 않는다 -
    ; 일하는 중에 끼어드는 창이 가장 싫은 종류의 방해다.
    RefreshUpdateTray()
}

; 트레이의 업데이트 항목 글자. 판단은 L1(UpdatePlan.TrayLabel)이 한다.
UpdateTrayLabel() {
    global Updater, AppLang
    if (Updater = 0)
        return UpdatePlan.DefaultTrayLabel(AppLang)
    return UpdatePlan.TrayLabel(Updater.State, AppLang)
}

; 글자가 달라졌을 때만 트레이를 다시 그린다. 한 시간마다 메뉴를 새로 짓다가
; 사람이 그 메뉴를 열고 있는 순간과 겹칠 까닭이 없다.
RefreshUpdateTray() {
    global Engine, LastUpdateTrayLabel
    label := UpdateTrayLabel()
    if (label == LastUpdateTrayLabel)
        return
    LastUpdateTrayLabel := label
    if (Engine != 0)
        try Engine.Presenter.RefreshTray()
}

; ==============================================================================
; 5. 엔진 조립
;
; 6단계 이전에는 설정이 깨지면 옛 엔진으로 내려갔다. 이제 내려갈 곳이 없으므로,
; 대신 **고칠 수 있는 자리로 데려간다** - 무엇이 잘못됐는지 보여주고 설정 화면을
; 연다. 단축키는 검증을 통과할 때까지 등록하지 않는다. 깨진 설정으로 Outlook 에
; 키를 보내는 것보다 아무 일도 하지 않는 편이 낫다.
; ==============================================================================
StartEngine() {
    global Engine
    try {
        Engine := BuildEngine()
    } catch as err {
        Engine := 0
        ShowStartupFailure(err)
        return
    }
    Engine.Presenter.Install()
}

; repair: 시작에 실패한 뒤 설정 화면에서 고쳤을 때 { Repo, Win }. 그 저장소와 창을 그대로 쓴다 - 저장소가 둘이면
;   그 창에서 다음에 적용한 것이 엔진에 닿지 않는다.
BuildEngine(repair := 0) {
    if IsObject(repair) {
        repo := repair.Repo
        cat := repo.Current              ; 적용이 끝난 설정이다 (SettingsChanges.Publish 가 다시 읽었다)
    } else {
        repo := Repository(AppDataDir, "", AppLang)
        cat := repo.Load()
    }

    res := cat.Validate(AppLang)
    if !res.IsValid {
        failure := I18n.Err("root.validationFailed", res.Report(AppLang))
        failure.Repo := repo          ; 고칠 수 있도록 설정 화면에 넘긴다
        throw failure
    }

    driver := WindowDriver()
    clip := ClipboardService()
    composer := ComposerBridge(ComposeService(driver, clip, AppSettings, "", AppLang), driver, clip, AppSettings, AppLang)
    shell := ShellRunner(ConfirmRunCommand)

    eng := {
        Repo: repo,
        Catalog: cat,
        Running: repo.Parts(),           ; 전달 기능이 쓰는 설정 - Catalog 와 언제나 함께 바꾼다
        Driver: driver,
        Clip: clip,
        Composer: composer,
        Shell: shell
    }

    eng.Presenter := MenuPresenter(cat, {
        OnSelect: EngineSelect,
        OnOpenManager: (*) => ShowSettingsWindow(),
        OnPreview: (*) => ShowPreviewWindow(),
        OnReload: (*) => ReloadEngine(),
        OnOpenDataDir: (*) => OpenDataDir(),
        OnToggleAutoStart: (*) => ToggleAutoStart(),
        IsAutoStart: (*) => StartupManager.IsEnabled(),
        OnUpdate: (*) => ShowUpdateWindow(),
        UpdateLabel: (*) => UpdateTrayLabel(),
        OnExit: (*) => QuitApp()
    }, AppLang)

    if IsObject(repair) {
        eng.Manager := repair.Win
        return eng
    }

    ; 설정 화면. 창을 만들어 두기만 하고, 열어도 [저장] 을 누를 때까지는
    ; 돌고 있는 설정을 건드리지 않는다 (Repository.OpenDraft 가 사본을 준다).
    eng.Manager := SettingsWindow({
        Repo: repo,
        DataDir: AppDataDir,
        Clip: clip,
        Shell: shell,
        Settings: AppSettings,
        OnApplied: ApplyManagerChanges,
        Running: RunningParts,
        OnRestart: (*) => RestartApp(),
        Version: AppVersion,
        Lang: AppLang
    })
    return eng
}

; 시작하지 못했을 때. 무엇이 잘못됐는지 말하고, 고칠 화면을 열어 준다.
ShowStartupFailure(err) {
    global RepairManager
    msg := AppLang.Tr("root.startFailed", AppLang.ErrText(err))

    repo := (HasProp(err, "Repo") && IsObject(err.Repo)) ? err.Repo : 0
    if (repo = 0) {
        MsgBox(msg . AppLang.Tr("root.startFolderHint", AppDataDir),
            AppName, "Icon!")
        LeaveWithoutEngine()
        return
    }

    if !AskDialog.YesNo(AppLang, msg . AppLang.Tr("root.startAskFix"), AppName) {
        LeaveWithoutEngine()
        return
    }

    try {
        win := SettingsWindow({ Repo: repo, DataDir: AppDataDir, Settings: AppSettings
            , Shell: ShellRunner(ConfirmRunCommand), Clip: ClipboardService()
            , OnApplied: StartRepairedEngine
            , Running: RunningParts
            , OnClosed: LeaveWithoutEngine
            , OnRestart: (*) => RestartApp()
            , Version: AppVersion, Lang: AppLang })
        RepairManager := { Repo: repo, Win: win }
        win.Show()
    } catch as inner {
        MsgBox(AppLang.Tr("root.settingsWinFailed", AppLang.ErrText(inner), AppDataDir), AppName, "Icon!")
        LeaveWithoutEngine()
    }
}

; 전달 기능도 창도 없이 남지 않는다.
; ★ 그런 프로세스는 할 수 있는 일이 없는데 단일 실행 잠금은 쥐고 있다. 사용자가 설정을 고치고 앱을 다시 켜면 새 앱이
;   "이미 실행 중" 으로 보고 **아무 말 없이 꺼진다** (13라운드). 전달 기능이 돌고 있으면 아무것도 하지 않는다.
LeaveWithoutEngine() {
    global Engine
    if (Engine = 0)
        QuitApp()
}

; 시작에 실패한 뒤 설정 화면에서 고쳐 적용했다 -> 전달 기능을 지금 시작한다.
; ★ 전에는 이 길에 OnApplied 가 없었다. 창은 "바로 적용됩니다" 라고 하는데 단축키는 앱을 다시 켤 때까지 죽어 있었다
;   (1.5.0 까지, 2묶음 솔 12라운드). 시작하지 못하면 던진다 - 창이 "적용하지 못했습니다" 로 말한다.
StartRepairedEngine() {
    global Engine, RepairManager
    if (Engine != 0) {                   ; 이미 시작했다 - 같은 창에서 또 적용한 것이다
        ApplyManagerChanges()
        return
    }
    eng := BuildEngine(RepairManager)
    Engine := eng                        ; 트레이를 그리는 쪽이 Engine 을 본다
    try {
        eng.Presenter.Install()
    } catch as err {
        Engine := 0
        throw err
    }
}

; --manager: 설정 화면만 띄운다. 단축키도 트레이도 잡지 않는다.
ShowStandaloneManager() {
    global AppLang
    try {
        dataDir := EnsureDataDir()
        settings := LoadSettings(dataDir)
        AppLang := ResolveAppLang(settings, dataDir)
        repo := Repository(dataDir, "", AppLang)
        repo.Load()
        ; ★ 단독 설정 창(--manager)에는 OnRestart 를 주지 않는다: Reload 는 명령줄 인자를 넘기지
        ;   않아서 --manager 없이(트레이 · 단축키가 있는 일반 모드로) 다시 뜬다. 언어는 다음 실행 때 바뀐다.
        SettingsWindow({ Repo: repo, DataDir: dataDir, Settings: settings
            , Shell: ShellRunner(ConfirmRunCommand), Clip: ClipboardService()
            , OnClosed: LeaveWithoutEngine      ; 창이 닫히면 앱도 끝난다 - 남으면 다음에 켜는 앱을 막는다
            , Version: AppVersion, Lang: AppLang }).Show()
    } catch as err {
        MsgBox(AppLang.Tr("root.managerFailed", AppLang.ErrText(err)), AppName, "Icon!")
        ExitApp 1
    }
}

; ==============================================================================
; 6. 트레이에서 들어오는 동작
; ==============================================================================

; 메뉴 항목을 골랐을 때. 해석 -> 준비 -> 실행을 레지스트리에 맡긴다.
; 프레젠터는 전달이 무엇인지 모르고, 레지스트리는 OS 를 모른다.
EngineSelect(level, menuRow) {
    global Engine
    if (Engine = 0)
        return
    try {
        spec := ActionRegistry.Get(ActionRegistry.ActionForRow(menuRow))
        ; 표는 메모리에, 본문은 디스크에 있다. 같은 설정에서 둘을 함께 가져온다.
        was := A_IsCritical
        Critical "On"
        try {
            if (Engine.Manager.IsApplying || Engine.Manager.ActivationRequired)
                throw I18n.Err("data.reloadRequired")
            if SettingsPublisher.HasPending(AppDataDir)
                throw Error(SettingsPublisher.PendingMessage(AppDataDir, AppLang))
            current := Engine.Catalog.FindMenuRow(menuRow.Seq, menuRow.Level1, menuRow.Level2)
            if (current != menuRow)
                throw I18n.Err("settings.changedMeanwhile")
            prepared := spec.Prepare(menuRow, level, Engine.Catalog)
            waiting := ActionRegistry.UsesRecipients(menuRow.ActionName) ? prepared.Draft.PendingGroups : []
            if !waiting.Length
                BodyLoader.Fill(prepared, AppDataDir)
        } finally {
            Critical was
        }
        if waiting.Length {
            ShowWaitingGroups(waiting)
            return
        }
        notice := ComposeNoticeView(spec.Execute(prepared, { Composer: Engine.Composer, Shell: Engine.Shell }), AppLang)
        if (notice != "")
            MsgBox(notice, AppName, "Icon!")
    } catch as err {
        ShowActionFailure(err)
    }
}

; 주소가 아직 없는 그룹 때문에 전달하지 않았다. 고칠 자리를 여는 단추를 함께 보인다.
ShowWaitingGroups(groups) {
    global Engine
    first := Engine.Manager.NeedsFirstSetup
    names := ""
    for one in groups
        names .= (names = "" ? "" : ", ") . one
    text := first ? AppLang.Tr("root.firstAddress") : AppLang.Tr("root.pendingGroups", names)
    labels := [first ? AppLang.Tr("root.btnFirstAddress") : AppLang.Tr("root.btnOpenGroups"), AppLang.Tr("settings.btnClose")]
    if (AskDialog.Show(text, AppName, labels, 1, 2) != 1)
        return
    if !(first && Engine.Manager.NeedsFirstSetup) {
        ShowSettingsWindow(first ? 0 : SettingsWindow.TabGroups)
        return
    }
    try Engine.Manager.ShowFirstSetup()
    catch as err
        MsgBox(AppLang.Tr("root.settingsWinOpenFailed", AppLang.ErrText(err)), AppName, "Icon!")
}

; 실패를 사람 말로 보여준다. 어느 단계에서 멈췄는지와 초안이 남았을 수 있다는 것은
; 어댑터의 메시지에 이미 들어 있다 (ComposeFailureView 가 정한다 - 여기서는 보이기만 한다).
ShowActionFailure(err) {
    result := ""
    try {
        if (HasProp(err, "Result") && IsObject(err.Result))
            result := err.Result
    }
    if !IsObject(result) {
        MsgBox(AppLang.ErrText(err), AppName, "Icon!")
        return
    }
    cause := ""
    try cause := HasProp(err, "Cause") ? err.Cause : ""
    view := ComposeFailureView(result, cause, AppLang)
    trace := (view.OfferTrace && HasProp(err, "Trace")) ? err.Trace : ""
    if (!view.OfferTiming && trace = "") {
        MsgBox(view.Text, AppName, "Icon!")
        return
    }
    labels := [], picks := []
    if view.OfferTiming
        labels.Push(AppLang.Tr("root.btnTimingSettings")), picks.Push("timing")
    if (trace != "")
        labels.Push(AppLang.Tr("root.btnCopyTrace")), picks.Push("trace")
    labels.Push(AppLang.Tr("settings.btnClose")), picks.Push("close")
    switch picks[AskDialog.Show(view.Text, AppName, labels, labels.Length, labels.Length)] {
        case "timing": ShowSettingsWindow(SettingsWindow.TabSettings)
        case "trace": CopyFailureTrace(trace)
    }
}

; 진단 글을 클립보드에 담고, 무엇을 담았는지 그대로 보여 준다. 파일로 쓰거나 보내지 않는다.
CopyFailureTrace(trace) {
    global Engine
    text := AppName . " " . AppVersion . " | " . AppLang.Code . " | Windows " . A_OSVersion . "`n" . trace
    try {
        clip := (Engine != 0) ? Engine.Clip : ClipboardService()
        clip.CopyText(text)
    } catch {
        AskDialog.Show(AppLang.Tr("root.traceCopyFailed", text), AppName, [AppLang.Tr("settings.btnClose")], 1, 1)
        return
    }
    AskDialog.Show(AppLang.Tr("root.traceCopied") . "`n`n" . text, AppName, [AppLang.Tr("settings.btnClose")], 1, 1)
}

ShowSettingsWindow(tabIndex := 0) {
    global Engine
    if (Engine = 0) {
        MsgBox(AppLang.Tr("root.noEngineSettings", AppDataDir), AppName, "Icon!")
        return
    }
    try {
        Engine.Manager.Show(true, tabIndex)
    } catch as err {
        MsgBox(AppLang.Tr("root.settingsWinOpenFailed", AppLang.ErrText(err)), AppName, "Icon!")
    }
}

; 설정 화면에서 [저장] 이 성공했을 때 들어온다.
; Repository 가 이미 검증하고 새 스냅샷을 Current 로 바꿔 두었으므로,
; 여기서는 그것을 보는 쪽들만 갈아 끼운다. 파일을 다시 읽지는 않는다.
ApplyManagerChanges() {
    global Engine, PreviewWin
    if (Engine = 0)
        return
    UseRepoSettings()
}

; 저장소가 읽어 둔 설정으로 전달 기능을 갈아 끼운다.
; ★ 미리보기 창을 새로 그리지 못한 것은 적용 실패가 아니다 - 전달 기능은 이미 새 설정을 쓴다. 옛 내용을 보여 주지
;   않도록 그 창을 닫는다.
UseRepoSettings() {
    global Engine, PreviewWin
    ; ★ 저장소에서 꺼내 전달 기능에 얹기까지 끊기지 않는다. 사이에 트레이의 [다시 읽기] 가 끼어들면 그쪽이 얹은 새 설정을
    ;   먼저 꺼내 둔 옛것으로 되돌린다 (21라운드). 부른 쪽이 이미 켜 두었으면(ReloadEngine) 그대로 둔다.
    was := A_IsCritical
    Critical "On"
    try {
        cat := Engine.Repo.Current
        running := Engine.Repo.Parts()
        Engine.Presenter.UpdateCatalog(cat)
        Engine.Catalog := cat
        Engine.Running := running
        Engine.Manager.ActivationRequired := false
        ; ★ 미리보기도 같은 끊기지 않는 구간에서 바꾼다. 밖에서 하면 적용 쪽이 여기서 끊긴 사이 다시 읽기가 새 설정을
        ;   그리고, 이어서 적용 쪽이 그보다 옛 설정을 미리보기에 얹는다 (21라운드, 솔).
        if (PreviewWin != 0) {
            try PreviewWin.UpdateCatalog(cat)
            catch
                try PreviewWin.Close()
        }
    } finally {
        Critical was
    }
}

; 전달 기능이 지금 쓰는 설정 (시작되지 않았으면 0). 설정 화면의 승인 창이 이것과 비교한다.
RunningParts() {
    global Engine
    return (Engine != 0) ? Engine.Running : 0
}

; 읽기만 한다. Outlook 도 디스크도 건드리지 않는다.
ShowPreviewWindow() {
    global PreviewWin, Engine, AppSettings, AppLang
    ; ★ 돌고 있는 설정을 읽는 것부터 창에 얹기까지 끊기지 않는다. 읽은 뒤 끊겨 다시 읽기가 새 설정을 얹으면, 이어서
    ;   읽어 둔 옛 설정을 도로 얹는다 (21라운드, 솔). 오류 창은 이 구간 밖(catch)에서 띄운다.
    was := A_IsCritical
    try {
        Critical "On"
        try {
            cat := (Engine != 0) ? Engine.Catalog : Repository(AppDataDir).Load()
            if (PreviewWin = 0)
                PreviewWin := PreviewWindow(cat, AppSettings, AppLang)
            else
                PreviewWin.UpdateCatalog(cat)
            PreviewWin.Show()
        } finally {
            Critical was
        }
    } catch as err {
        MsgBox(AppLang.Tr("root.previewFailed", AppLang.ErrText(err)), AppName, "Icon!")
    }
}

; Repository.Reload 가 검증을 통과할 때만 바꾼다. 실패하면 돌던 설정을 그대로 쓴다.
ReloadEngine() {
    global Engine, PreviewWin, AppDataDir
    if (Engine = 0) {
        MsgBox(AppLang.Tr("root.noEngineRestart"), AppName, "Icon!")
        return
    }

    ; ★ 다시 읽으면 설정 창의 메뉴 편집 사본이 사라진다. 창이 다른 일을 하는 중이면 받지 않고, 적용하지 않은 편집이 있으면
    ;   **읽기 전에** 묻는다 (아래의 끊기지 않는 구간에서는 창을 띄울 수 없다).
    if Engine.Manager.IsBusy {
        Engine.Manager.ShowBusy()
        return
    }
    if !Engine.Manager.ConfirmDiscard(AppLang.Tr("tray.reload"))
        return

    ; ★ 아래 두 가지를 **보는 것부터** 전달 기능을 바꾸기까지 끊기지 않는다. 보고 나서 끊기면, 그 사이 설정 창의 적용이
    ;   표 한두 장만 바꾸고 멈췄을 때 이어진 다시 읽기가 섞인 표를 얹는다 (19라운드). 파일을 읽어 놓고 끊겨도, 새로
    ;   적용된 설정 위에 읽어 둔 옛 내용을 도로 얹는다 (파일은 새것, 전달은 옛 사람).
    Critical "On"

    ; ★ 설정 창이 승인받은 것을 적용하는 중이면 받지 않는다. 끼어들면 승인 글과 견준 설정이 바뀌어, 승인하지 않은 받는
    ;   사람 변화가 들어간다 (2묶음 솔 18라운드). 적용이 끝나면 어차피 새 설정을 읽는다.
    ;   묻고 답을 받은 뒤에 창이 다른 일을 시작했거나 또 고쳤어도 받지 않는다 - 묻지 않은 편집이 사라진다.
    if (Engine.Manager.IsApplying || Engine.Manager.IsBusy || !Engine.Manager.LetGoStands) {
        Critical "Off"
        ToolTip(AppLang.Tr("settings.busy"))
        SetTimer(() => ToolTip(), -1800)
        return
    }

    ; ★★ 끝나지 않은 설정 적용이 있으면 **다시 읽지 않는다.**
    ;
    ;    네 장 중 둘만 갈린 채 발행이 막히면 파일 이름은 네 개가 다 있다. 그 상태로
    ;    다시 읽으면 검증도 통과한다 - 그룹 이름이 **있긴** 하기 때문이다. 다만
    ;    주소가 옛것이어서, 새로 들어온 메뉴가 **엉뚱한 사람에게 간다.**
    ;    섞인 설정이 돌기 시작하는 길이고, 검토에서 짚은 자리다.
    ;
    ;    시작할 때는 EnsureDataDir 이 수습하지만, 켜 둔 채로 다시 읽는 이 길에는
    ;    그 관문이 없었다.
    if (AppDataDir != "" && SettingsPublisher.HasPending(AppDataDir)) {
        Critical "Off"
        MsgBox(AppLang.Tr("root.pendingNoReload"), AppName, "Icon!")
        return
    }
    wasRead := false
    try {
        Engine.Repo.Reload()
        ; ★ 먼저 막고, 새 설정을 얹은 뒤에 푼다 (UseRepoSettings). 얹다 실패하면 화면은 새 설정인데 전달 기능은
        ;   옛 설정을 쥐고 있다 - 막지 않으면 메일이 옛 사람에게 간다 (1.5.2 까지).
        wasRead := true
        Engine.Manager.ActivationRequired := true
        UseRepoSettings()
        Critical "Off"
        try Engine.Manager.ShowReloaded()
        ToolTip(AppLang.Tr("root.reloaded"))
        SetTimer(() => ToolTip(), -1800)
    } catch as err {
        Critical "Off"
        why := AppLang.ErrText(err)
        if (!wasRead && Engine.Manager.ActivationRequired) {      ; 전부터 전달이 멈춰 있었다. 이전 설정으로 돈다고 하면 거짓이다
            MsgBox(AppLang.Tr("root.reloadStillStopped", err.HasProp("Validation") ? err.Validation.Report(AppLang) : why)
                , AppName, "Icon!")
            return
        }
        MsgBox(wasRead ? AppLang.Tr("root.reloadNotActive", why) : AppLang.Tr("root.reloadFailed", why),
            AppName, "Icon!")
    }
}

; 설정 폴더 열기. ShellRunner 를 거친다 - 이 앱에서 Run 을 부르는 자리는 거기 하나다.
OpenDataDir() {
    global Engine
    try {
        shell := (Engine != 0) ? Engine.Shell : ShellRunner(ConfirmRunCommand)
        shell.OpenPath(AppDataDir, AppDataDir)
    } catch as err {
        MsgBox(AppLang.Tr("root.openDirFailed", AppLang.ErrText(err), AppDataDir), AppName, "Icon!")
    }
}

; 깃허브 릴리즈 페이지를 브라우저로 연다. **업데이터가 뜨지 못했을 때** 트레이의
; [정보 · 업데이트] 가 여기로 온다 - 고칠 내용이 새 버전에 있을 수 있으니 길을 끊지 않는다.
;
; 이 앱이 사는 곳(DefaultRepository)의 릴리즈 페이지다. 업데이터가 확인하는 곳과 같다.
; 주소를 만드는 일은 L1(UpdatePlan.ReleasesUrl)이 한다 - 설정에서 온 글자가
; 모양 검사도 없이 Run 으로 가면 안 된다.
;
; ★ 권한이 있는지 미리 확인하지 않는다. 설정의 저장소가 비공개라면 브라우저에
;   로그인돼 있어야 열린다 - 그것은 열기 전에 한 줄로 알려 주고 맡긴다.
OpenReleasesPage() {
    url := UpdatePlan.ReleasesUrl(DefaultRepository)
    if (url = "") {
        MsgBox(AppLang.Tr("root.noReleaseUrl"), AppName, "Icon!")
        return
    }

    try {
        shell := (Engine != 0) ? Engine.Shell : ShellRunner(ConfirmRunCommand)
        shell.OpenUrl(url)
    } catch as err {
        MsgBox(AppLang.Tr("root.openPageFailed", AppLang.ErrText(err), url),
            AppName, "Icon!")
    }
}

; 정보 · 업데이트 창. 트레이의 [ℹ 정보 · 업데이트] 가 연다 (1.4.1 에 옛 [ℹ 정보] MsgBox 를
; 이 창으로 합쳤다 - 앱 이름 · 버전 · 사용법 · 지금 메뉴 그룹 · 설정 폴더가 위에 있다).
;
; 1.1.4 ~ 1.3.x 에는 아무도 이 함수를 부르지 않았다 (트레이는 릴리즈 페이지만 열었다).
; 비공개 저장소라 받을 곳이 마땅치 않아 얼려 두었고, 공개 저장소로 옮긴 1.4.0 에
; 다시 배선했다 (CODE_MAP.md). ★ 그동안 실제 릴리즈로 돌려 본 적이 없으므로
; **검증된 코드가 아니라 검증할 코드**로 다룬다 - 설치 검수에서 종단으로 확인한다.
;
; 업데이터가 뜨지 못했으면 릴리즈 페이지로 보낸다. 막다른 창을 띄우지 않는다.
ShowUpdateWindow() {
    global Updater, UpdateWin
    if (Updater = 0) {
        OpenReleasesPage()
        return
    }
    try {
        if (UpdateWin = 0) {
            UpdateWin := UpdateWindow({
                Manager: Updater,
                Lang: AppLang,
                AppName: AppName,
                DataDir: AppDataDir,
                LevelNames: (*) => CurrentLevelNames(),
                Shell: ShellRunner(ConfirmRunCommand),
                BeforeInstall: (*) => InstallBlocker(),
                OnChanged: (*) => RefreshUpdateTray(),
                OnInstall: (*) => FinishForInstall()
            })
        }
        UpdateWin.Show()
    } catch as err {
        MsgBox(AppLang.Tr("root.updateWinFailed", AppLang.ErrText(err)), AppName, "Icon!")
    }
}

; 지금 돌고 있는 설정의 메뉴 그룹 이름 (Z 누름 횟수 순서). 엔진이 없으면 "" 다.
; ★ 이름은 사용자의 설정(menuLevel_current.tsv)에서 온다. 앱은 그 뜻을 모른다 (INV-08).
CurrentLevelNames() {
    global Engine
    if (Engine = 0)
        return ""
    names := []
    for lvl in Engine.Catalog.Levels
        names.Push(lvl.Name)
    return names
}

; 설치하면 앱이 닫힌다. 닫혀서 잃는 것이 있으면 그 까닭을 돌려준다 ("" 이면 괜찮다).
;
; ★ 설정 화면이 열려 있으면 막는다. 그 창에서는 본문 글과 이 PC 설정을 고치는데,
;   CloseAllWindows 는 묻지 않고 닫는다 - 고치던 것이 말없이 사라진다.
;   "저장하지 않은 변경이 있는가" 를 따로 세지 않고 **창이 열려 있는가**로 본다.
;   닫는 것은 사람이 한 번 누르면 되고, 세는 쪽은 틀릴 수 있다.
;   (SPEC §7.0-3: 저장되지 않은 설정 편집이 있으면 보류한다)
InstallBlocker() {
    global Engine
    if (Engine != 0 && Engine.Manager.IsOpen)
        return AppLang.Tr("root.settingsOpen")
    return ""
}

; 설치 프로그램을 띄운 직후에 들어온다.
; ★ 곧바로 비켜선다. 우리가 exe 를 쥐고 있으면 설치 프로그램이 교체하지 못한다.
;   단축키를 내리고 창을 닫은 뒤 끝낸다. 뮤텍스는 프로세스가 끝나면서 풀린다.
;   설치가 끝나면 설치 프로그램의 [Run] 항목이 앱을 다시 띄운다 (setup.iss 의
;   /UPDATE=1 항목. UpdateManager.InstallerArgs 가 그 인자를 준다).
FinishForInstall() {
    CloseAllWindows()
    ExitApp(0)
}

; 트레이의 [종료]. 창을 다 닫고 끝낸다. 설정 창이 일하는 중(적용 · 읽어오기 · HTML 고치기)이면 받지 않고,
;   적용하지 않은 메뉴 편집이 있으면 먼저 묻는다.
QuitApp() {
    global Engine, RepairManager
    win := (Engine != 0) ? Engine.Manager : IsObject(RepairManager) ? RepairManager.Win : 0
    if (IsObject(win) && win.IsOpen) {
        if (win.IsBusy || win.IsApplying) {
            win.ShowBusy()
            return
        }
        if !win.ConfirmDiscard()
            return
        ; 답을 받은 뒤에 적용을 시작했거나 또 고쳤으면 끝내지 않는다 (ReloadEngine 과 같다)
        Critical "On"
        if (win.IsBusy || win.IsApplying || !win.LetGoStands) {
            Critical "Off"
            win.ShowBusy()
            return
        }
    }
    CloseAllWindows()
    ExitApp(0)
}

; 다시 시작 (화면 언어를 바꿔 저장한 뒤). 같은 인자로 새로 띄우고 이쪽은 끝난다.
; ★ 단일 인스턴스 뮤텍스를 **먼저 놓는다.** 쥔 채로 Reload 하면 새 인스턴스가
;   "이미 실행 중" 으로 보고 꺼진다 - 다시 시작이 그냥 종료가 된다.
RestartApp() {
    global AppMutex
    CloseAllWindows()
    if AppMutex {
        DllCall("CloseHandle", "Ptr", AppMutex)
        AppMutex := 0
    }
    Reload()
}

; 살아 있는 창을 닫고 단잭키를 내린다.
; ★ **끝나는 모든 길이 여기를 지나게 한다.**
;
;   AHK 는 살아 있는 Gui 를 여러 개 남긴 상태로 ExitApp 하면 간호적으로
;   0xC0000005 로 죽는다. 이것을 테스트에서 실제로 겚어서 테스트 송에는
;   정리를 넣었다(test_manager_window.CloseOpenWindows). 그런데 설지로 넘어가는
;   길에만 정리가 있었고, 정작 **트레이의 [종료]** — 사용자가 매일 주름
;   닫는 길 — 은 맨 ExitApp() 이었다. 고친 쓪은 테스트이고 안 고친 쓪이 실제였다.
;
; 하나가 실패해도 나머지를 계속 닫는다. 정리하다 던지면 정리가 끝나지 않은 상황으로
; 끝나버리는다 — 여기에서 막으려는 것이 정확히 그것이다.
CloseAllWindows() {
    global Engine, PreviewWin, UpdateWin, RepairManager
    try {
        if IsObject(RepairManager)           ; 시작에 실패했을 때 연 설정 화면 (엔진이 없어도 살아 있다)
            RepairManager.Win.Destroy()
    }
    try {
        if (Engine != 0)
            Engine.Presenter.Uninstall()
    }
    try {
        if (Engine != 0)
            Engine.Manager.Destroy()
    }
    try {
        if (PreviewWin != 0)
            PreviewWin.Close()
    }
    try {
        if (UpdateWin != 0)
            UpdateWin.Destroy()
    }
}

ToggleAutoStart() {
    global Engine
    try {
        nowOn := StartupManager.Toggle()
        if (Engine != 0)
            Engine.Presenter.RefreshTray()    ; 체크 표시를 실제 상태로 다시 그린다
        ToolTip(nowOn ? AppLang.Tr("root.autostartOn") : AppLang.Tr("root.autostartOff"))
        SetTimer(() => ToolTip(), -2000)
    } catch as err {
        MsgBox(AppLang.Tr("root.autostartFailed", AppLang.ErrText(err)), AppName, "Icon!")
    }
}

; runcommand 액션의 확인 절차. 이 콜백이 없으면 ShellRunner 는 실행을 거부한다.
; 설정 파일만 고쳐서 임의 명령이 조용히 돌아가는 일이 없어야 한다 (SPEC NG-05).
ConfirmRunCommand(cmd) {
    ; 기본 단추는 [아니요] - Enter 한 번에 명령이 돌면 안 된다
    return AskDialog.YesNo(AppLang, AppLang.Tr("root.confirmRun", cmd), AppName, true)
}

ApplyAppIcon() {
    global IconPath
    if (IconPath != "" && FileExist(IconPath)) {
        try TraySetIcon(IconPath)
    }
}

; ==============================================================================
; 7. Self-Test (--self-test)
;
; 릴리즈 검사용. **중립 시드만** 본다 - 실제 UserSetting 은 열지도 쓰지도 않는다.
; Outlook 도 건드리지 않는다: 초안을 만들어 보기만 하고 키는 한 번도 보내지 않는다.
; ==============================================================================
RunSelfTest() {
    try {
        seedDir := A_IsCompiled ? A_ScriptDir "\data" : A_ScriptDir "\..\templates\default_data"
        if !AppPaths.LooksPopulated(seedDir)
            throw Error("Neutral self-test data is missing: " . seedDir)

        cat := Repository(seedDir).Load()

        res := cat.Validate()
        if !res.IsValid {
            try FileAppend "Validation Failed:`n" . res.Report() . "`n", "*", "UTF-8"
            return 1
        }

        ; 모든 메뉴 줄로 초안을 만들어 본다. 수신자 해석과 본문 참조가 여기서 걸린다.
        drafts := 0
        for mRow in cat.MenuRows {
            if mRow.IsSeparator
                continue
            cat.BuildComposeDraft(mRow)
            drafts += 1
        }

        ; 단계마다 팝업 메뉴를 실제로 지어 본다. 창은 띄우지 않는다.
        presenter := MenuPresenter(cat, {})
        for lvl in cat.Levels {
            if !IsObject(presenter.BuildPopup(lvl))
                throw Error("Popup menu build failed: " . lvl.Name)
        }

        try FileAppend "Self-test passed. levels=" . cat.Levels.Length
            . " drafts=" . drafts . " bodies=" . cat.Bodies.Length . "`n", "*", "UTF-8"
        return 0
    } catch as err {
        try FileAppend "Self-test exception: " . err.Message . "`n", "*", "UTF-8"
        return 2
    }
}
