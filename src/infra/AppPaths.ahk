#Requires AutoHotkey v2.0

; ==============================================================================
; infra/AppPaths.ahk - 설정 폴더가 어디인가, 첫 실행에 무엇을 채우는가
;
; 계층: L0 인프라. 다른 어떤 파일도 #Include 하지 않는다 (ARCHITECTURE.md §2.1).
;       설정의 *내용* 은 모른다. 폴더를 찾고 없는 파일을 복사하는 것까지만 한다.
;
; 왜 따로 있는가:
;   6단계에서 옛 AppConfig 를 지웠다. 그 안에 있던 것 중 새 엔진에도 필요한 것은
;   "설정 폴더가 어디인가" 하나뿐이었다. 그 한 가지만 떼어 여기 둔다.
;   나머지(CSV 해석 · 검증 · 수신자 해석)는 Repository / Catalog 가 이미 한다.
; ==============================================================================

class AppPaths {
    ; 설정 폴더가 "채워져 있다" 고 판단하는 표식.
    ; 형식은 .tsv 하나다 (1.1.5). 옛 .csv 는 더 이상 표식이 아니다.
    ;
    ; ★★ **네 장을 다 본다.** 한 장만 보면 반쯤 채워진 폴더가 "채워졌다" 로
    ;    통과하고, Repository 는 네 장을 요구하므로 열리지 않는다.
    ;    시드 폴더를 고를 때도 같은 기준이어야 한다 - 네 장이 없는 폴더는
    ;    시드로 써도 열리지 않는다.
    ;    (이름은 NewTables 하나가 정답이다. 여기 또 적으면 어긋난다)
    static Markers := ["menuLevel_current.tsv", "menus_current.tsv"
        , "emailGroup_current.tsv", "bodies_current.tsv"]

    ; 앱 루트. 컴파일본은 exe 가 있는 폴더, 소스 트리는 그 위
    ; (VERSION 이나 assets 가 거기 있으면 그 위가 루트다).
    static AppRoot() {
        if A_IsCompiled
            return A_ScriptDir
        if (FileExist(A_ScriptDir "\..\VERSION") || DirExist(A_ScriptDir "\..\assets"))
            return A_ScriptDir "\.."
        return A_ScriptDir
    }

    ; 실제 설정이 사는 곳. 경로만 돌려준다 - 폴더를 만들지 않는다.
    static UserSettingDir() {
        return this.AppRoot() "\UserSetting"
    }

    ; 시드 후보. 실무 data 가 있으면 그것을, 없으면 중립 템플릿을 쓴다.
    static SeedCandidates() {
        root := this.AppRoot()
        return [
            root "\data",
            A_ScriptDir "\data",
            root "\templates\default_data",
            A_ScriptDir "\..\templates\default_data"
        ]
    }

    static FindSeedDir() {
        for cand in this.SeedCandidates() {
            if (DirExist(cand) && this.LooksPopulated(cand))
                return cand
        }
        return ""
    }

    ; 네 장이 **다** 있어야 채워진 것이다. 하나라도 없으면 false.
    static LooksPopulated(dir) {
        if (Trim(String(dir)) = "")
            return false
        for name in this.Markers {
            if !FileExist(dir "\" name)
                return false
        }
        return true
    }

    ; ==========================================================================
    ; 프리셋 (변형 모음)
    ;
    ;   UserSetting\presets\menus\        menus_sales.tsv
    ;                      \emailGroup\   emailGroup_company.tsv
    ;                      \bodies\       bodies_formal.tsv
    ;                      \menuLevel\    menuLevel_onestep.tsv
    ;
    ; 폴더 이름 = 표 이름에서 "_" 앞부분. 파일을 어디에 둘지 외울 것이 없다.
    ; ★ 어느 것을 쓸지는 **사람이 고른다.** 날짜로 자동 선택하지 않는다 - 복사만
    ;   했는데 설정이 바뀌는 일이 없어야 한다.
    ; ==========================================================================

    static PresetsFolderName := "presets"

    ; "emailGroup_default.tsv" -> "emailGroup".  "_" 가 없으면 확장자만 뗀다.
    static PresetKindFor(tableName) {
        name := Trim(String(tableName))
        if (name = "")
            return ""
        SplitPath(name, , , , &bare)
        if (bare = "")
            bare := name
        pos := InStr(bare, "_")
        return (pos > 1) ? SubStr(bare, 1, pos - 1) : bare
    }

    static PresetDirFor(dataDir, tableName) {
        base := RTrim(String(dataDir), " `t\/")
        kind := this.PresetKindFor(tableName)
        if (base = "" || kind = "")
            return ""
        return base . "\" . this.PresetsFolderName . "\" . kind
    }

    ; 그 표의 프리셋 파일들. {Name, Path} 배열을 이름순으로 돌려준다.
    ; 폴더가 없으면 빈 배열 - 프리셋은 없어도 되는 기능이다.
    static PresetFiles(dataDir, tableName) {
        out := []
        dir := this.PresetDirFor(dataDir, tableName)
        if (dir = "" || !DirExist(dir))
            return out
        loop files dir . "\*.tsv" {
            SplitPath(A_LoopFileFullPath, , , , &bare)
            out.Push({ Name: bare, Path: A_LoopFileFullPath })
        }
        ; 보이는 차례를 안정시킨다. 폴더 순서는 OS 가 정하므로 믿지 않는다.
        loop out.Length - 1 {
            i := A_Index
            loop out.Length - i {
                j := A_Index
                if (StrCompare(out[j].Name, out[j + 1].Name, false) > 0) {
                    tmp := out[j]
                    out[j] := out[j + 1]
                    out[j + 1] := tmp
                }
            }
        }
        return out
    }


    ; ==========================================================================
    ; 프리셋 이름 규칙과 자동 스냅샷
    ;
    ;   사람이 고르는 것   presets\<표>\<표>_<내가 지은 이름>.tsv
    ;   앱이 관리하는 것   presets\_asinstalled\            공장 상태 한 벌
    ;                      presets\_snapshots\<날짜시각>\   덮어쓰기 직전 한 벌
    ;
    ; ★ "_" 로 시작하는 두 폴더는 PresetFiles 가 **보지 않는다.** PresetFiles 는
    ;   presets\<표>\ 만 훑기 때문이다. 그래서 고르는 목록이 자동 스냅샷 수십 개로
    ;   묻히지 않는다 - 아무것도 안 해도 그렇게 된다.
    ;
    ; ★ 스냅샷은 **한 벌**로 둔다. 표 하나만 떠 두면 "화요일 메뉴 + 금요일 그룹"
    ;   같은 섞인 복구가 가능해지고, 그것이 참조 끊어짐의 원인이 된다.
    ; ==========================================================================

    static SnapshotsFolderName := "_snapshots"
    static AsInstalledFolderName := "_asinstalled"

    ; 앱이 직접 쓰는 이름. 사람이 이것으로 프리셋 이름을 지으면 나중에 덮어쓰인다.
    static ReservedPresetNames := ["current", "default", "asinstalled", "snapshots"]

    ; 윈도우가 파일 이름에 못 쓰는 글자.
    static BadNameChars := '\/:*?"<>|'

    ; 사람이 지은 이름을 파일 이름으로 쓸 수 있는가.
    ; 괜찮으면 "", 아니면 **무엇이 문제인지**를 돌려준다.
    ;
    ; ★ 참/거짓이 아니라 이유를 돌려준다. "쓸 수 없는 이름입니다" 만 보여주면
    ;   사용자는 무엇을 고쳐야 할지 모른 채 같은 이름을 다시 적는다.
    ; useLang: 화면 언어(Lang). 안 주면 한국어다.
    static PresetNameProblem(name, useLang := 0) {
        ui := IsObject(useLang) ? useLang : Lang("ko")
        n := Trim(String(name), " `t")
        if (n = "")
            return ui.Tr("data.nameEmpty")
        if (StrLen(n) > 40)
            return ui.Tr("data.nameLong")
        loop parse this.BadNameChars {
            if InStr(n, A_LoopField)
                return ui.Tr("data.nameChar", A_LoopField)
        }
        if (SubStr(n, 1, 1) = "." || SubStr(n, StrLen(n)) = ".")
            return ui.Tr("data.nameDot")
        for word in this.ReservedPresetNames {
            if (StrCompare(n, word, false) = 0)
                return ui.Tr("data.nameReserved")
        }
        return ""
    }

    ; 사람이 지은 이름 -> 프리셋 파일 이름. 쓸 수 없으면 "".
    ;
    ; ★ 접두어는 **한 번만** 붙는다. 사용자가 "emailGroup_mine" 이라고 적어도
    ;   emailGroup_emailGroup_mine.tsv 가 되지 않는다. 폴더 이름과 접두어가
    ;   어긋나 보이면 사람은 자기가 뭘 잘못했다고 생각한다.
    static PresetFileName(tableName, userName) {
        kind := this.PresetKindFor(tableName)
        n := Trim(String(userName), " `t")
        if (kind = "" || n = "")
            return ""
        pre := kind . "_"
        if (StrLen(n) >= StrLen(pre) && StrCompare(SubStr(n, 1, StrLen(pre)), pre, false) = 0)
            n := Trim(SubStr(n, StrLen(pre) + 1), " `t")
        if (n = "")
            return ""
        return kind . "_" . n . ".tsv"
    }

    ; 자동 스냅샷 폴더 이름.
    ;
    ; ★ **같은 이름이 겹칠 수 있다.** 초까지만 넣으므로 한 초 안에 두 번 뜨면 (저장
    ;   바로 뒤에 [HTML 직접 수정] 같은 경우) 같은 이름이 나온다. 전에는 이 주석이
    ;   "겹치지 않는다" 라고 말했고, 그 믿음대로 쓰면 먼저 뜬 한 벌을 덮어쓴다.
    ;   비어 있는 이름을 찾는 일은 폴더를 보는 쪽(SettingsSnapshots.FreeDir)이 한다.
    static NewSnapshotStamp() {
        return FormatTime(A_Now, "yyyyMMdd-HHmmss")
    }

    static PresetsRoot(dataDir) {
        base := RTrim(String(dataDir), " `t\/")
        if (base = "")
            return ""
        return base . "\" . this.PresetsFolderName
    }

    static SnapshotsDir(dataDir) {
        root := this.PresetsRoot(dataDir)
        return (root = "") ? "" : root . "\" . this.SnapshotsFolderName
    }

    static SnapshotDir(dataDir, stamp) {
        root := this.SnapshotsDir(dataDir)
        s := Trim(String(stamp), " `t\/")
        return (root = "" || s = "") ? "" : root . "\" . s
    }

    static AsInstalledDir(dataDir) {
        root := this.PresetsRoot(dataDir)
        return (root = "") ? "" : root . "\" . this.AsInstalledFolderName
    }

    ; 쌓인 스냅샷 한 벌들. {Stamp, Path} 를 **최신이 먼저** 오도록 돌려준다.
    ; 폴더 이름이 yyyyMMdd-HHmmss 이므로 글자 순서가 그대로 시간 순서다.
    ; ★★ 실패한 백업(온전하지 않은 한 벌)은 되돌릴 후보가 아니다. 이름으로 가린다:
    ;    - 한 벌의 이름은 SnapshotNamePattern (yyyyMMdd-HHmmss, 같은 초 충돌이면 -2 ..) 뿐이다.
    ;      실패한 벌은 SettingsSnapshots 가 먼저 IncompletePrefix 로 시작하는 이름으로 **바꾼다** -
    ;      그 이름은 목록 · 보존 개수 · 되돌리기가 받지 않는다.
    ;    - 이름조차 못 바꾼 마지막 경우에만 폴더 안에 IncompleteFlag 를 둔다. 본문 · 표 파일 이름이 될 수 없는
    ;      이름이다 (~ 와 .flag). 있으면 그 한 벌은 후보가 아니다.
    static IncompletePrefix := "_incomplete-"
    static IncompleteFlag := "~snapshot-incomplete~.flag"
    static SnapshotNamePattern := "^\d{8}-\d{6}(-\d{1,3})?$"

    static IsSnapshotName(name) {
        return RegExMatch(String(name), AppPaths.SnapshotNamePattern) > 0
    }

    ; 이 폴더가 되돌릴 수 있는 온전한 한 벌 후보인가: 폴더가 있고, 이름이 맞고, 실패 표시가 없다.
    static IsRestorable(snapshotDir) {
        p := RTrim(String(snapshotDir), " `t\/")
        if (p = "" || !DirExist(p))
            return false
        leaf := ""
        SplitPath(p, &leaf)
        return AppPaths.IsSnapshotName(leaf)
            && (FileExist(p . "\" . AppPaths.IncompleteFlag) = "")
    }

    static SnapshotSets(dataDir) {
        out := []
        root := this.SnapshotsDir(dataDir)
        if (root = "" || !DirExist(root))
            return out
        loop files root . "\*", "D" {
            if !AppPaths.IsRestorable(A_LoopFileFullPath)
                continue
            out.Push({ Stamp: A_LoopFileName, Path: A_LoopFileFullPath })
        }
        loop out.Length - 1 {
            i := A_Index
            loop out.Length - i {
                j := A_Index
                if (StrCompare(out[j].Stamp, out[j + 1].Stamp, false) < 0) {
                    tmp := out[j]
                    out[j] := out[j + 1]
                    out[j + 1] := tmp
                }
            }
        }
        return out
    }
    ; ★ 이 표들의 이름은 세 번 바뀌었다. 옛 이름 전부를 **한 번에** 최종 이름으로
    ;   보낸다. 연쇄하지 않는다 - 1.1.5 를 건너뛰고 올라오는 사람도 한 홉으로
    ;   끝나야 한다. 홉이 늘어날수록 남의 설정을 잃을 기회가 늘어난다.
    ;
    ; ★★ **순서가 중요하다.** 두 세대가 동시에 있을 수 있다 (옛 백업을 손으로
    ;    되살린 경우 등). 그때 **새 세대를 먼저** 옮긴다. 전에는 Map 을 순회했는데,
    ;    AHK 의 Map 순회 순서는 보장되지 않으므로 어느 파일이 라이브가 되는지가
    ;    뒤바뀔 수 있었다. 뒤바뀌면 사용자는 **더 오래된 설정으로 조용히 돌아간다** -
    ;    오류도 안 나고 알림도 없다. 배열로 순서를 못 박는다.
    static RenameOrder := [
        ; 1.1.5 의 _default 이름 (새 쪽) — 먼저
        ["menuLevel_default.tsv", "menuLevel_current.tsv"],
        ["menus_default.tsv", "menus_current.tsv"],
        ["emailGroup_default.tsv", "emailGroup_current.tsv"],
        ["bodies_default.tsv", "bodies_current.tsv"],
        ; v1.1.4 이전 이름 (옛 쪽) — 나중
        ["levels.tsv", "menuLevel_current.tsv"],
        ["menus.tsv", "menus_current.tsv"],
        ["groups.tsv", "emailGroup_current.tsv"],
        ["bodies.tsv", "bodies_current.tsv"]]

    ; 옛 이름들만. 찌꺼기 고르기가 쓴다. RenameOrder 하나가 정답이다.
    static OldTableNames() {
        out := []
        for pair in this.RenameOrder
            out.Push(pair[1])
        return out
    }

    ; 옛 이름으로 된 표가 있으면 새 이름으로 옮긴다. 옮긴 개수를 돌려준다.
    ;
    ; ★ 새 이름이 이미 있으면 건드리지 않는다. 덮어쓰면 설정이 사라진다.
    ; ★ 조용히 한다. 사용자가 한 일이 아니라 우리가 이름을 바꾼 것이므로,
    ;   사용자에게 물을 것이 없다.
    ;
    ; ★★ **실패를 삼키지 않는다.** 엑셀이 menus.tsv 를 열고 있으면 FileMove 가
    ;    던진다. 전에는 catch 조차 없는 try 가 그것을 먹었고, 그 뒤가 더 나빴다:
    ;    Resolve 가 "비어 있다" 고 보고 시드(영문 공장 기본값)를 깔아 라이브로
    ;    올려놓고, 다음 실행에는 새 이름이 있으니 이관을 건너뛰고, 찌꺼기 쓸이가
    ;    사용자의 **원본을** 휴지통으로 권했다. 오류 한 번 없이.
    ;    왜 옮기지 못했는지는 failures 에 담아 내보낸다 (생략해도 된다).
    ; ★★ **한 목적지는 한 원본만 받는다.** RenameOrder 는 새 세대를 먼저 두므로,
    ;    새 세대를 옮기려다 **실패했을 때** 그 다음 후보(더 오래된 세대)가 그 자리를
    ;    차지하면 사용자는 **더 오래된 설정으로 조용히 돌아간다.** 그러고 나면
    ;    목적지가 존재하므로 다음 실행부터 최신 원본을 영영 건너뛰고, 그 최신
    ;    원본은 찌꺼기 정리 대상으로까지 잡힌다. 그래서 **먼저 온 원본이 그 자리를
    ;    맡는다** - 실패해도 다음 후보에게 넘기지 않는다.
    ;    (e13f4e8 "어느 옛 설정이 이기는지가 동전 던지기였다" 와 같은 종류의 결함이다)
    static MigrateTableNames(dir, &failures?) {
        failures := []
        base := RTrim(String(dir), " `t\/")
        if (base = "" || !DirExist(base))
            return 0
        moved := 0
        claimed := Map()
        claimed.CaseSense := "Off"
        for pair in this.RenameOrder {
            old := pair[1]
            fresh := pair[2]
            src := base . "\" . old
            dst := base . "\" . fresh
            if (!FileExist(src) || FileExist(dst))
                continue
            if claimed.Has(fresh) {
                failures.Push(old . " -> " . fresh . ": the newer "
                    . claimed[fresh] . " could not be moved, so this file was left alone.")
                continue
            }
            claimed[fresh] := old
            try {
                FileMove(src, dst, false)
                if FileExist(dst)
                    moved += 1
                else
                    failures.Push(old . " -> " . fresh . ": the move reported success but the file with the new name is missing.")
            } catch as err {
                failures.Push(old . " -> " . fresh . ": " . err.Message)
            }
        }
        return moved
    }

    ; 이관이 **막힌** 표들. 옛 이름의 파일이 아직 있고 그 목적지(새 이름)가 없는 것만.
    ;
    ; ★ LegacyTablesPresent 와 다르다. 그쪽은 "옛 이름 파일이 있다" 는 사실만 본다.
    ;   새 이름이 이미 있는 옛 파일은 아무도 읽지 않는 찌꺼기일 뿐이고, 그것 때문에
    ;   멀쩡한 설치를 막아서는 안 된다. 여기서 보는 것은 **아직 라이브가 되지 못한
    ;   사용자 설정**이다.
    static MigrationBlocked(dir) {
        out := []
        base := RTrim(String(dir), " `t\/")
        if (base = "" || !DirExist(base))
            return out
        for pair in this.RenameOrder {
            src := base . "\" . pair[1]
            dst := base . "\" . pair[2]
            if (FileExist(src) && !InStr(FileExist(src), "D") && !FileExist(dst))
                out.Push(pair[1] . " -> " . pair[2])
        }
        return out
    }

    ; 아직 옛 이름으로 남아 있는 표들. 이관이 막혔다는 **눈에 보이는 증거**다.
    ;
    ; ★ 삼켜진 예외에 기대지 않고 디스크를 본다. 다른 프로그램이 파일을 열고
    ;   있었거나, 권한이 없었거나, 앱이 그 사이에 죽었거나 - 이유가 무엇이든
    ;   "옛 이름의 표가 아직 있다" 는 사실 하나로 판단할 수 있다.
    ; ★ LooksPopulated 와 **일부러 다른 함수**다. LooksPopulated 는 시드 폴더를
    ;   고르는 데도 쓰이므로, 거기서 옛 이름을 받아 주면 읽히지 않는 폴더가
    ;   시드로 뽑힌다.
    static LegacyTablesPresent(dir) {
        out := []
        base := RTrim(String(dir), " `t\/")
        if (base = "" || !DirExist(base))
            return out
        for old in this.OldTableNames() {
            path := base . "\" . old
            if (FileExist(path) && !InStr(FileExist(path), "D"))
                out.Push(path)
        }
        return out
    }

    ; 새 형식 네 장의 이름. 이 네 개가 다 있으면 앱은 .tsv 만 읽는다.
    ; ★ 여기 한 곳이 정답이다. L0 라 Models 를 모르므로 이름을 직접 적는다 —
    ;   Models 의 TableName 과 어긋나면 테스트(APP-05)가 잡는다.
    static NewTables := ["menuLevel_current.tsv", "menus_current.tsv", "emailGroup_current.tsv", "bodies_current.tsv"]

    ; 이관이 끝나 **아무도 읽지 않는** 옛 .csv 들. 치울 대상이다.
    ;
    ; 네 장이 다 있을 때만 돌려준다. 하나라도 없으면 아직 옛 파일이 진짜 설정일 수
    ; 있으므로 **빈 배열**이다 — 읽히는 파일을 치우면 설정이 통째로 사라진다.
    ;
    ; 설정 폴더 바로 아래만 본다. templates\ 안의 본문 HTML 은 .csv 가 아니기도
    ; 하고, 하위 폴더까지 쓸어 버리면 본문이 날아간다.
    static LeftoverLegacyFiles(dir) {
        base := RTrim(String(dir), " `t\/")
        if (base = "" || !DirExist(base))
            return []
        for name in this.NewTables {
            if !FileExist(base . "\" . name)
                return []
        }
        out := []
        loop files base . "\*.csv"
            out.Push(A_LoopFileFullPath)

        ; ★ 옛 이름의 .tsv 도 읽는 이는 없다. MigrateTableNames 는 새 이름이 이미 있으면
        ;   옮기지 않고 옛 파일을 그대로 두므로, 둘 다 있던 사람에게 옛 파일이 남는다.
        ;   그것을 고쳐도 아무 일도 안 일어나는 것 - 엑셀로 고친 것이 사라지던 사고와
        ;   같은 증상이다. 그래서 **알려진 옛 이름만** 고른다. 사람이 둔 notes.tsv 같은
        ;   다른 .tsv 는 건드리지 않는다 - 이 목록은 삭제로 이어진다.
        ; ★ 같은 규칙이 두 군데 있으면 어긋난다. LegacyTablesPresent 하나가 정답이다.
        for path in this.LegacyTablesPresent(base)
            out.Push(path)
        return out
    }

    ; 설정 폴더를 보장하고 그 경로를 돌려준다.
    ;
    ; 네 표가 **하나도 없을 때만** 시드에서 채운다.
    ;
    ; ★ 1 ~ 3장만 없으면 채우지 않는다 (1.6.0). 쓰던 설정에서 한 장이 사라진 것인데, 시드로 메우면 사용자의
    ;   표와 예시 표가 섞인 채 조용히 뜬다 - 수신자 표가 빠졌으면 그룹이 모두 비고, 메뉴 표가 빠졌으면 예시
    ;   한 줄이 된다. 그대로 돌려주면 Repository 가 빠진 파일 이름을 대고 멈춘다.
    ; ★ 복사하지 못하면 **던진다** (1.6.0). 전에는 시드 폴더를 설정 폴더로 돌려주어, 설치 폴더의 예시를 고쳐
    ;   쓰면서 자기 설정인 줄 알았다.
    static Resolve() => this.Prepare(this.UserSettingDir(), this.FindSeedDir())

    static Prepare(target, seed) {
        ; ★ 표 이름이 바뀌기 전의 설정을 먼저 옮긴다. 이것보다 뒤에 두면 "비어 있다"
        ;   고 판단해 시드를 덮어 깔고, 쓰던 설정이 묻힌다.
        this.MigrateTableNames(target)

        ; ★★ **이 검사가 LooksPopulated 보다 먼저여야 한다.** 옛 이름의 표가 아직
        ;    라이브가 되지 못한 채 남아 있으면 이 폴더는 비어 있는 것도, 정상인
        ;    것도 아니다 - 이관이 막힌 것이다 (엑셀이 그 파일을 열고 있는 경우가
        ;    대표적이다).
        ;
        ;    순서를 뒤로 두면 **반쯤 옮겨진 폴더가 정상으로 통과한다.** LooksPopulated
        ;    는 menus_current.tsv 한 장만 보므로, 메뉴는 옮겨지고 emailGroup 만
        ;    잠겨 있어도 "채워졌다" 가 된다. 그러면 수신자 표 없이 열리고, 저장
        ;    한 번이 빈 emailGroup_current.tsv 를 만들어 **원본이 영영 옮겨지지
        ;    못하게** 한다.
        ;
        ;    그래서 **아무것도 깔지 않고 그대로 돌려준다.** Repository 가 네 장을
        ;    요구하며 "설정 파일을 찾지 못했습니다" 로 막히는 쪽이 낫다 - 눈에 보이는
        ;    실패는 고칠 수 있지만, 조용히 바뀐 설정은 고칠 수 없다.
        if (this.MigrationBlocked(target).Length > 0)
            return target

        if this.LooksPopulated(target) {
            this.EnsurePresetScaffold(target, seed)
            return target
        }
        for name in this.Markers {
            if FileExist(target . "\" . name)
                return target
        }
        if (seed = "")
            throw I18n.Err("data.seedMissing", A_ScriptDir . "\data")
        try {
            this.CopyMissingFiles(seed, target)
        } catch as err {
            ; 방금 만든 표만 도로 지운다 (위에서 네 장이 하나도 없는 것을 봤다). 남겨 두면 다음 실행이 이것을
            ;   "쓰던 설정에서 일부가 사라졌다" 로 보고 멈춰, 까닭을 풀어도 다시 시작하지 못한다.
            for name in this.Markers {
                try FileSetAttrib("-R", target . "\" . name)      ; 읽기 전용인 예시를 베꼈으면 그대로는 지워지지 않는다
                try FileDelete(target . "\" . name)
            }
            throw I18n.Err("data.seedCopyFailed", target, err.Message)
        }
        this.EnsurePresetScaffold(target, seed)
        return target
    }

    ; 프리셋 뼈대를 만든다. 없는 것만 만들고, 있는 것은 건드리지 않는다.
    ;
    ;   presets\<표 종류>\          사람이 파일을 넣는 빈 폴더 (표마다 하나)
    ;   presets\_asinstalled\       공장 상태 네 장 - **시드에서** 복사한다
    ;   presets\_snapshots\README.txt
    ;
    ; ★ 종류 이름은 NewTables 에서 뽑는다. 표 이름이 두 번 바뀌었으므로 여기 박지 않는다.
    ; ★ seed 는 호출하는 쪽이 정한다 (비어 있으면 _asinstalled 는 건너뛴다).
    ; ★ _asinstalled 는 시드에서 복사한다. 설정 폴더의 파일은 이 시점에 이미 사용자가
    ;   고쳤을 수 있어 "공장 상태" 가 아니다.
    ; ★ 어느 단계가 실패해도 앱은 뜬다. 프리셋은 없어도 되는 기능이고, 매일 쓰는 도구가
    ;   폴더 하나를 못 만들었다고 시작하지 못하면 안 된다. 단계마다 따로 감싸서 한 곳이
    ;   막혀도 나머지는 진행한다. 다음 실행에 다시 시도한다.
    static EnsurePresetScaffold(dir, seed) {
        for name in this.NewTables {
            try {
                kindDir := this.PresetDirFor(dir, name)
                if (kindDir != "" && !DirExist(kindDir))
                    DirCreate(kindDir)
            }
        }

        try {
            asDir := this.AsInstalledDir(dir)
            if (seed != "" && asDir != "") {
                for name in this.NewTables {
                    try {
                        src := seed . "\" . name
                        dst := asDir . "\" . name
                        if (!FileExist(src) || FileExist(dst))
                            continue
                        if !DirExist(asDir)
                            DirCreate(asDir)
                        FileCopy(src, dst, false)
                    }
                }
            }
        }

        ; ★★ 이미 있는 README 도 **옛 내용이면 다시 쓴다.** 전에는 있으면 그냥
        ;    건너뛰었고, 그래서 1.1.5 에서 올라온 사람은 옛 표 이름(_default.tsv)으로
        ;    안내하고 bodies\ 를 빼먹은 문서를 **되돌려야 하는 날에** 읽었다.
        ;    문서만 고치고 파일을 안 고치면 아무도 그 고침을 보지 못한다.
        ;
        ; ★ 사람이 적어 둔 글은 건드리지 않는다. 앱이 쓴 옛 문서인지는 **옛 표
        ;   이름이 적혀 있는지**로 가린다 - 그 이름은 앱 말고는 쓸 이유가 없다.
        try {
            snapDir := this.SnapshotsDir(dir)
            if (snapDir != "") {
                readme := snapDir . "\README.txt"
                if (!FileExist(readme) || this.ReadmeIsStale(readme)) {
                    if !DirExist(snapDir)
                        DirCreate(snapDir)
                    if FileExist(readme)
                        FileDelete(readme)
                    ; BOM 을 직접 붙이므로 "UTF-8-RAW" 다. "UTF-8" 이면 BOM 이 두 번 들어간다
                    ; (ARCHITECTURE.md §5 의 5번). AppPaths 는 L0 라 CsvStore 를 쓸 수 없다.
                    FileAppend(Chr(0xFEFF) . this.SnapshotsReadmeText(), readme, "UTF-8-RAW")
                }
            }
        }
    }

    ; 이 README 가 **앱이 쓴 옛 문서**인가. 사람이 적은 글이면 false.
    ;
    ; ★★ 전에는 "옛 표 이름이 적혀 있는가" 하나로만 가렸다. 그래서 1.1.5 의 문서만
    ;    다시 썼고, **1.2.0 의 문서(사라진 [저장] 으로 안내한다)와 1.3.0 의 문서
    ;    (설정.xlsx 라고 한다)는 그대로 남았다** - 옛 표 이름이 없기 때문이다. 1.3.1 에서
    ;    통합문서 이름을 바꾸다 찾았다. 1.3.0 에서 README 를 고쳤을 때도 이미 그랬다.
    ;
    ; ★ 이제 기준은 **앱이 쓴 문서인가 · 지금 글과 다른가** 둘이다. 앱이 쓴 문서는
    ;   처음부터(aaf994e) 언제나 같은 첫 줄로 시작한다. 사람이 그 줄을 그대로 적을 일은
    ;   없다. 그 줄이 없으면 사람의 글로 보고 건드리지 않는다.
    static ReadmeSignature := "이 폴더는 앱이 자동으로 남기는 것입니다"  ; i18n-keep

    static ReadmeIsStale(path) {
        text := ""
        try text := FileRead(path, "UTF-8")
        if (text = "")
            return false
        for old in this.OldTableNames() {
            if InStr(text, old)
                return true
        }
        if !InStr(text, AppPaths.ReadmeSignature)
            return false
        norm := (t) => Trim(StrReplace(StrReplace(t, "`r`n", "`n"), Chr(0xFEFF), ""), " `t`r`n")
        return (norm(text) != norm(this.SnapshotsReadmeText()))
    }

    ; _snapshots\README.txt 의 내용. 줄바꿈은 `n 이다.
    ; ★ 이 글은 판별 표식으로 비교된다 - 번역하지 않고, 글 안에 주석 표시도 넣지 않는다.
    ; i18n-keep-begin
    static SnapshotsReadmeText() {
        text := "
(
이 폴더는 앱이 자동으로 남기는 것입니다
=======================================

설정을 바꾸는 모든 자리에서 - [엑셀에서 읽어오기] · [이전 메뉴 구성, 수신자 그룹, 이메일 본문으로 되돌리기] ·
본문 HTML 덮어쓰기 - 앱이 **그 직전에 디스크에 있던 파일을 그대로**
날짜·시각 폴더에 복사해 둡니다 (자동 백업). 최근 10벌을 남깁니다.

    20261111-063045\     <- 2026년 11월 11일 06시 30분 45초
        menuLevel_current.tsv
        menus_current.tsv
        emailGroup_current.tsv
        bodies_current.tsv
        bodies\              <- 본문 HTML 도 같이 들어갑니다
            approval.html

같은 초에 두 번 남으면 뒤의 것에 -2, -3 이 붙습니다 (20261111-063045-2).
이름이 _incomplete 로 시작하는 폴더는 실패한 백업입니다. 되돌릴 때 복사하지 마십시오.


되돌리는 방법
-------------

★ 설정 창 [일반] 탭의 **[이전 메뉴 구성, 수신자 그룹, 이메일 본문으로 되돌리기]** 를 쓰시는 것이 가장 안전합니다. 날짜를
  고르면 무엇이 달라지는지 보여주고, 본문까지 한 묶음으로 되돌리고, 되돌리기
  직전 상태도 한 벌 남깁니다. 아래는 손으로 하실 때의 방법입니다.

1. 되돌리고 싶은 날짜·시각 폴더를 엽니다.
2. 안에 있는 것을 **전부** 복사합니다 (.tsv 네 장과 bodies 폴더).
3. 설정 폴더(이 폴더의 두 단계 위)에 붙여넣어 덮어씁니다.
4. 앱을 **다시 켭니다.**

파일 이름은 설정 폴더에 있는 것과 **똑같습니다.** 이름을 바꿀 필요가 없습니다.

★★ 설정 폴더에 `.ot-state\pending.tsv` 가 있으면 **먼저 앱을 다시 켜십시오.**
   끝나지 않은 설정 적용이 있다는 뜻이고, 그대로 손으로 덮어쓰면 앱이 나중에
   그 작업을 마무리하면서 방금 되돌리신 것을 다시 덮어씁니다.

★ 되돌려도 `AppSetting.xlsx` 는 그대로입니다. 되돌린 상태를 유지하시려면 그 파일의
  이름을 바꿔 두시고 [엑셀에서 편집하기] 로 새로 만드십시오. 그러지 않으면
  다음 [엑셀에서 읽어오기] 때 되돌리기 전 내용이 다시 들어갑니다.

★ 네 장을 다 복사하세요. 한 장만 바꾸면 표끼리 참조가 어긋나
  (메뉴가 없는 그룹을 가리키는 식으로) 앱이 설정을 거부할 수 있습니다.

★ bodies 폴더도 같이 되돌리세요. 표만 되돌리면 표가 가리키는 본문 파일이
  없거나 다른 내용일 수 있습니다.


지워도 되나요
-------------

네. 날짜·시각 폴더를 통째로 지우면 됩니다. 앱은 이 폴더를 읽지 않습니다 -
쓰기만 합니다. 오래된 것부터 지우시면 됩니다.

단, [이전 메뉴 구성, 수신자 그룹, 이메일 본문으로 되돌리기] 에서 고를 수 있는 것이 이 폴더들입니다. 지우면
그 날짜로는 되돌릴 수 없습니다.

★ presets 아래의 표 이름 폴더(menus, emailGroup ...)는 **이 판에서 쓰지 않습니다.**
  설정을 고치는 곳이 통합문서 하나가 되면서, "표 하나만 바꿔 받기" 는 통합문서에서
  시트를 복사해 붙이는 일이 됐습니다. 전에 만들어 두신 파일은 지우지 않았습니다.


_asinstalled 폴더는 무엇인가요
------------------------------

설치할 때 깔린 **공장 상태** 한 벌입니다. 바뀌지 않습니다.
처음 상태로 돌아가고 싶을 때 위와 같은 방법으로 복사해 쓰시면 됩니다.
)"
        return text . "`n"
    }
    ; i18n-keep-end

    ; sourceDir 아래 전부를 destDir 로 복사한다. **이미 있는 파일은 건드리지 않는다.**
    ; 복사한 개수를 돌려준다.
    static CopyMissingFiles(sourceDir, destDir) {
        ; ★ 먼저 정규화한다. loop files 가 주는 A_LoopFileFullPath 는 "..\" 가 이미
        ;   풀린 경로다. 정규화하지 않은 sourceDir 의 길이로 잘라내면 그 차이만큼
        ;   파일 이름 앞이 잘린다. 소스 트리에서 시드 경로가
        ;   "...\src\..\templates\default_data" 였을 때 딱 7글자(`src\..\`)가 밀려
        ;   menus.csv 가 "sv" 로, templates\ 가 "es\" 로 복사됐다.
        ;   실제 UserSetting 폴더에 csv · sv · nts.csv · es\ 가 그렇게 남아 있었다.
        root := this.Canon(sourceDir)
        if (root = "" || !DirExist(root))
            throw I18n.Err("data.seedMissing", sourceDir)
        root := RTrim(root, "\")

        if !DirExist(destDir)
            DirCreate(destDir)

        copied := 0
        loop files root "\*.*", "R" {
            rel := SubStr(A_LoopFileFullPath, StrLen(root) + 2)
            if (rel = "")
                continue
            targetFile := destDir "\" rel
            SplitPath(targetFile, , &targetSubDir)
            if (targetSubDir != "" && !DirExist(targetSubDir))
                DirCreate(targetSubDir)
            if !FileExist(targetFile) {
                FileCopy(A_LoopFileFullPath, targetFile, false)
                copied += 1
            }
        }
        return copied
    }

    ; GetFullPathNameW. 문자열만 다룬다 - 디스크를 보지 않으므로 없는 경로에도 쓸 수 있다.
    static Canon(p) {
        if (Trim(p) = "")
            return ""
        need := DllCall("GetFullPathNameW", "Str", p, "UInt", 0, "Ptr", 0, "Ptr", 0, "UInt")
        if (need = 0)
            return ""
        buf := Buffer(need * 2, 0)
        len := DllCall("GetFullPathNameW", "Str", p, "UInt", need, "Ptr", buf, "Ptr", 0, "UInt")
        if (len = 0)
            return ""
        return StrGet(buf, "UTF-16")
    }
}
