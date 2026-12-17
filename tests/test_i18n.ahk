#Requires AutoHotkey v2.0

; ==============================================================================
; test_i18n.ahk - 화면 언어 기반 (P0): I18n · Lang · StringsCore · Language 설정
;
; 무엇을 못박는가:
;   1. 글자 표: 모든 키에 한국어 · 영어 · 폴란드어가 있다, {n} 자리 표시자 집합이 같다, 키가 겹치지 않는다,
;      표의 키는 쓰이고 쓰는 키는 표에 있다
;   2. 조회: 자리 표시자 채우기(순서 바꿈 포함), 영어 -> 한국어 대체, 없는 키는 [[키]]
;   3. 언어 정하기: 설정값 · OS 언어(LANGID) 매핑은 순수 함수, settings.ini 가 깨져도 시작은 막히지 않는다
;   4. 번역이 실제 화면에 들어간다: 트레이 메뉴 · 정보/업데이트 창 (ko 는 기존 글자 그대로)
;   5. 트레이 메뉴와 정보 · 업데이트 창 소스에 한글 문자열 리터럴이 없다 (주석은 괜찮다)
;      - 범위는 지금 이 두 곳(+ 그 글자를 만드는 UpdatePlan 의 상태 글자)뿐이다.
;        이후 단계에서 화면이 늘면 SCOPE 목록에 더한다
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\infra\WindowDriver.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\RecipientMigration.ahk
#Include ..\src\domain\ReleaseJson.ahk
#Include ..\src\domain\UpdatePlan.ahk
#Include ..\src\app\SettingsStore.ahk
#Include ..\src\ui\MenuPresenter.ahk
#Include ..\src\ui\AskDialog.ahk
#Include ..\src\ui\UpdateWindow.ahk

T.Init("I18n")

global SrcDir := A_ScriptDir . "\..\src"

ReadSrc(rel) {
    return StrReplace(FileRead(SrcDir . "\" . rel, "UTF-8"), "`r`n", "`n")
}

; ------------------------------------------------------------------------------
; 도우미: 소스에서 한글 문자열 리터럴 찾기
; ------------------------------------------------------------------------------

; 주석 줄은 건너뛰고, 나머지 줄에서 큰따옴표 문자열만 본다 (줄 끝 주석은 따옴표 밖이라 걸리지 않는다).
HangulLiterals(src) {
    hits := []
    for line in StrSplit(src, "`n", "`r") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        pos := 1
        while RegExMatch(line, '"(?:[^"``]|``.)*"', &m, pos) {
            if RegExMatch(m[0], "[\x{1100}-\x{11FF}\x{3130}-\x{318F}\x{AC00}-\x{D7AF}]")
                hits.Push(m[0])
            pos := m.Pos + m.Len
        }
    }
    return hits
}

; startNeedle 부터 endNeedle 직전까지 (endNeedle 이 없으면 끝까지). 시작을 못 찾으면 "".
Between(src, startNeedle, endNeedle := "") {
    i := InStr(src, startNeedle)
    if !i
        return ""
    if (endNeedle = "")
        return SubStr(src, i)
    j := InStr(src, endNeedle, , i + StrLen(startNeedle))
    return j ? SubStr(src, i, j - i) : SubStr(src, i)
}

; 주석 줄을 뺀다 (주석에 적힌 키 이름은 쓰는 것이 아니다)
StripComments(src) {
    out := ""
    for line in StrSplit(src, "`n", "`r") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        out .= StripTrailingComment(line) . "`n"
    }
    return out
}

; 줄 끝 주석(공백 + 세미콜론)을 뗀다. 큰따옴표 문자열 안의 세미콜론은 건드리지 않는다.
StripTrailingComment(line) {
    quoted := false
    i := 1
    n := StrLen(line)
    while (i <= n) {
        ch := SubStr(line, i, 1)
        if (ch = "``") {
            i += 2
            continue
        }
        if (ch = "`"")
            quoted := !quoted
        else if (!quoted && ch = "`;" && i > 1 && InStr(" `t", SubStr(line, i - 1, 1)))
            return RTrim(SubStr(line, 1, i - 1))
        i += 1
    }
    return line
}

; 소스가 쓰는 키를 전부 모은다 (접두어 제한 없음, 주석 제외):
;   - .Tr("키" ...) 의 첫 인자
;   - 키 배열: UsageKeys := ["키", ...]
;   - UpdateManager.Fail("키", ...) - 화면이 MsgKey 로 옮기는 오류 키
KeysUsedIn(src) {
    code := StripComments(src)
    found := Map()
    pos := 1
    while RegExMatch(code, '\.Tr\(\s*"([^"]+)"', &m, pos) {
        found[m[1]] := true
        pos := m.Pos + m.Len
    }
    pos := 1
    while RegExMatch(code, '\bFail\(\s*"([^"]+)"|\bI18n\.Err\(\s*"([^"]+)"', &m, pos) {
        found[m[1] != "" ? m[1] : m[2]] := true
        pos := m.Pos + m.Len
    }
    ; P2: 던지는 오류(I18n.Err), 오류에 달아 두는 키(MsgKey := ...), 표 이름 · 열 이름 지도의 dom. 키, 인자로 넘기는 settings. 키
    for pat in ['\bI18n\.Err\(\s*"([^"]+)"', '\bMsgKey\s*:=\s*"([^"]+)"', '"(dom\.[A-Za-z0-9]+)"', '"(settings\.(?!ini")[A-Za-z0-9]+)"(?!\s*\.)'] {
        pos := 1
        while RegExMatch(code, pat, &m, pos) {
            found[m[1]] := true
            pos := m.Pos + m.Len
        }
    }
    if RegExMatch(code, 's)Keys\s*:=\s*\[(.*?)\]', &arr) {
        pos := 1
        while RegExMatch(arr[1], '"([^"]+)"', &m, pos) {
            found[m[1]] := true
            pos := m.Pos + m.Len
        }
    }
    return found
}

; P2 표(root. wb. data. dom.)의 키: I18n.Err("data.x") · 변수에 담아 넘기는 "data.x" 도 큰따옴표 글자 그대로 찾는다.
; (Tr · Fail · Keys 규칙은 P0/P1 화면 파일용이라, P2 파일은 이 함수로만 본다)
P2KeysUsedIn(src) {
    code := StripComments(src)
    found := Map()
    pos := 1
    while RegExMatch(code, '"((?:root|wb|data|dom)\.[A-Za-z0-9]+)"', &m, pos) {
        found[m[1]] := true
        pos := m.Pos + m.Len
    }
    return found
}

; ------------------------------------------------------------------------------
; 1. 글자 표
; ------------------------------------------------------------------------------

; ko · en 은 모든 표에서 반드시 있다. pl 은 EnglishDefault 표(P2 오류 글)에서만 비워 둘 수 있다 - 비우면 영어가 보인다.
CaseEveryKeyHasThreeLanguages() {
    rows := I18n.Rows()
    T.True(rows.Length > 0, "글자 표가 비어 있습니다")
    for src in I18n.Sources() {
        plOptional := I18n.AllowsEmptyPl(src)
        for row in src.Rows {
            T.Equal(row.Length, 4, "★ 행이 [키, ko, en, pl] 네 칸이 아닙니다: " . (row.Length ? row[1] : "(빈 행)"))
            if (row.Length != 4)
                continue
            T.True(Trim(row[1]) != "", "키가 비어 있습니다")
            T.True(RegExMatch(row[1], "^[a-z]+\.[A-Za-z0-9]+$") > 0, "키 모양이 영역.이름 이 아닙니다: " . row[1])
            for i, code in I18n.Codes {
                if (code = "pl" && plOptional)
                    continue
                T.True(Trim(row[i + 1]) != "", "★ " . row[1] . " 에 " . code . " 글자가 비어 있습니다")
            }
            ; ★ 영어 칸에 한글이 남으면 "영어가 기본" 이 깨진다 (폴란드 사용자에게 한국어가 보인다)
            T.False(RegExMatch(row[3], "[\x{AC00}-\x{D7A3}]") > 0, "★ " . row[1] . " 의 영어 글자에 한글이 있습니다")
            if (row[4] != "")
                T.False(RegExMatch(row[4], "[\x{AC00}-\x{D7A3}]") > 0, "★ " . row[1] . " 의 폴란드어 글자에 한글이 있습니다")
        }
    }
}
T.Case("★ 모든 키에 ko · en 이 있고, pl 은 영어 기본 표에서만 비울 수 있다", "F-231", CaseEveryKeyHasThreeLanguages)

; P1 표(설정 창 · 미리보기 · 트레이)는 영어 기본이 아니다 - 폴란드어를 반드시 채운다
CaseOnlyP2TablesAreEnglishDefault() {
    for src in [StringsCore, StringsSettings, StringsPreview]
        T.False(I18n.AllowsEmptyPl(src), "★ P1 표가 폴란드어를 비울 수 있게 열렸습니다")
    for src in [StringsRoot, StringsWorkbook, StringsData, StringsDomain]
        T.True(I18n.AllowsEmptyPl(src), "P2 표가 영어 기본이 아닙니다")
}
T.Case("영어 기본(pl 생략)은 P2 표에만 열려 있다", "F-236", CaseOnlyP2TablesAreEnglishDefault)

; 표마다 자기 영역 키만 쓴다 - 네 사람이 나눠 채워도 키가 겹치지 않는다
CaseP2TablesOwnTheirPrefix() {
    for pair in [[StringsRoot, "root."], [StringsWorkbook, "wb."], [StringsData, "data."], [StringsDomain, "dom."]] {
        for row in pair[1].Rows
            T.True(SubStr(row[1], 1, StrLen(pair[2])) == pair[2], "★ " . row[1] . " 이(가) " . pair[2] . " 영역이 아닙니다")
    }
}
T.Case("P2 표는 자기 영역 키(root. wb. data. dom.)만 쓴다", "F-236", CaseP2TablesOwnTheirPrefix)

; I18n.Err: Message 는 한국어 (예전 받는 쪽 그대로), 화면은 ErrText 로 그 사람의 언어
CaseErrCarriesKeyAndKoreanMessage() {
    e := I18n.Err("tray.exit")
    T.Equal(e.Message, Lang("ko").Tr("tray.exit"), "Message 가 한국어가 아닙니다")
    T.Equal(e.MsgKey, "tray.exit")
    T.Equal(Lang("pl").ErrText(e), Lang("pl").Tr("tray.exit"), "★ 화면 언어로 옮기지 않았습니다")
    T.Equal(Lang("en").ErrText(Error("raw text")), "raw text", "키 없는 오류는 원문 그대로입니다")
    T.Equal(Lang("en").ErrText("plain"), "plain")
    ; 인자는 글자에 채워지고, 화면 언어에서도 같은 인자다
    e2 := I18n.Err("settings.closeTitle", "x")
    T.Equal(e2.MsgArgs.Length, 1)
    T.Throws(ThrowLocalisedExit, Lang("ko").Tr("tray.exit"))
}
ThrowLocalisedExit() {
    throw I18n.Err("tray.exit")
}
T.Case("★ I18n.Err 는 한국어 Message 와 키를 함께 싣고, ErrText 가 옮긴다", "F-236", CaseErrCarriesKeyAndKoreanMessage)

CasePlaceholderSetsAgree() {
    for row in I18n.Rows() {
        if (row.Length != 4)
            continue
        ko := I18n.Placeholders(row[2])
        T.Equal(I18n.Placeholders(row[3]), ko, "★ " . row[1] . ": en 의 {n} 가 ko 와 다릅니다")
        if (row[4] != "")
            T.Equal(I18n.Placeholders(row[4]), ko, "★ " . row[1] . ": pl 의 {n} 가 ko 와 다릅니다")
    }
}
T.Case("★ {n} 자리 표시자 집합이 세 언어에서 같다", "F-231", CasePlaceholderSetsAgree)

; 이 앱의 창은 글자를 꾸미지 않는다 - 굵게 표시(**)를 적으면 별표가 그대로 보인다 (1.5.2 까지 그랬다).
CaseNoMarkdownInShownText() {
    for src in I18n.Sources() {
        for row in src.Rows {
            for i, text in row {
                T.False(InStr(text, "**") > 0, "★ " . row[1] . ": 별표가 화면에 그대로 보입니다")
                ; 1.6.0 에서 없앤 단추를 누르라고 하지 않는다
                for gone in ["엑셀에서 읽어오기", "엑셀에서 편집하기", "Import from Excel", "Importuj z Excela"]
                    T.False(InStr(text, gone) > 0, "★ " . row[1] . ": 없는 단추를 말합니다 - " . gone)
            }
        }
    }
}
T.Case("★ 화면 글자에 굵게 표시(**)가 없다", "F-231", CaseNoMarkdownInShownText)

CaseNoDuplicateKeys() {
    dupes := I18n.Duplicates()
    T.Equal(dupes.Length, 0, "★ 키가 겹칩니다: " . (dupes.Length ? dupes[1] : ""))
}
T.Case("★ 키가 겹치지 않는다", "F-231", CaseNoDuplicateKeys)

; 쓰는 키는 표에 있고, 표의 키는 어딘가에서 쓰인다. 오타와 죽은 글자를 같이 잡는다.
CaseKeysMatchUsage() {
    used := Map()
    for rel in ["ui\MenuPresenter.ahk", "ui\UpdateWindow.ahk", "domain\UpdatePlan.ahk", "app\UpdateManager.ahk", "ui\SettingsWindow.ahk", "ui\MenuTable.ahk", "ui\GroupTable.ahk", "ui\MenuDialogs.ahk", "domain\ActionRegistry.ahk", "OutlookTemplate.ahk", "ui\PreviewWindow.ahk"
        , "app\ComposeAdapter.ahk", "app\Wiring.ahk", "app\WorkbookService.ahk", "app\PackageService.ahk", "domain\WorkbookSchema.ahk", "infra\ExcelBridge.ahk", "app\SnapshotRestore.ahk", "app\SettingsSnapshots.ahk", "app\SettingsChanges.ahk"
        , "domain\Catalog.ahk", "domain\TableDiff.ahk", "domain\GroupDraft.ahk", "domain\MenuDraft.ahk", "domain\MenuTableView.ahk", "domain\Models.ahk", "domain\HtmlTidy.ahk", "domain\RecipientMigration.ahk"
        , "infra\HttpClient.ahk", "infra\ShellRunner.ahk", "infra\FileHasher.ahk", "infra\SignatureVerifier.ahk"
        , "infra\WindowDriver.ahk", "infra\HtmlClipboard.ahk"] {
        for key, _ in KeysUsedIn(ReadSrc(rel))
            used[key] := rel
    }
    for rel in ["app\SettingsPublisher.ahk", "app\SettingsStore.ahk", "infra\CsvStore.ahk", "app\CandidateCheck.ahk", "app\Repository.ahk", "infra\AppPaths.ahk", "domain\Models.ahk"] {
        for key, _ in P2KeysUsedIn(ReadSrc(rel))
            used[key] := rel
    }
    T.True(used.Count > 0, "소스에서 쓰는 키를 하나도 찾지 못했습니다")
    index := I18n.Index()
    for key, rel in used
        T.True(index.Has(key), "★ " . rel . " 이 표에 없는 키를 씁니다: " . key)
    for key, _ in index
        T.True(used.Has(key), "★ 어디서도 쓰지 않는 키입니다: " . key)
}
T.Case("★ 쓰는 키는 표에 있고 표의 키는 쓰인다", "F-231", CaseKeysMatchUsage)

; ------------------------------------------------------------------------------
; 2. 조회
; ------------------------------------------------------------------------------

CasePlaceholderFill() {
    T.Equal(I18n.Fill("a {1} b {2} c", ["X", "Y"]), "a X b Y c")
    ; 언어마다 순서를 바꿔도 된다
    T.Equal(I18n.Fill("{2} / {1}", ["first", "second"]), "second / first")
    ; 같은 자리를 두 번 써도 된다
    T.Equal(I18n.Fill("{1}{1}", ["ab"]), "abab")
    ; 모자란 인자는 자리 표시자를 그대로 둔다 (던지지 않는다)
    T.Equal(I18n.Fill("{1} {2}", ["only"]), "only {2}")
    ; ★ 인자 안의 {2} 는 다시 채우지 않는다 (한 번에 훑는다)
    T.Equal(I18n.Fill("{1} {2}", ["{2}", "z"]), "{2} z")
    ; 숫자 · 빈 글자
    T.Equal(I18n.Fill("n={1}", [3]), "n=3")
    T.Equal(I18n.Fill("[{1}]", [""]), "[]")
    T.Equal(I18n.Placeholders("{2} x {1} {2}"), "1,2")
    T.Equal(I18n.Placeholders("{10} {2}"), "2,10", "번호는 숫자 순서여야 합니다")
    T.Equal(I18n.Placeholders("없음"), "")

    ; 실제 표로
    T.Equal(Lang("ko").Tr("status.available", "1.2.3"), "새 버전이 있습니다: v1.2.3")
    T.Equal(Lang("en").Tr("status.available", "1.2.3"), "A new version is available: v1.2.3")
    T.Equal(Lang("pl").Tr("status.available", "1.2.3"), "Dostępna jest nowa wersja: v1.2.3")
}
T.Case("자리 표시자를 채운다 (순서 바꿈 · 모자란 인자 · 재채움 없음)", "F-231", CasePlaceholderFill)

CaseFallbackOrder() {
    idx := Map()
    idx["onlyKo"] := ["onlyKo", "한", "", ""]
    idx["onlyEn"] := ["onlyEn", "", "E", ""]
    idx["koEn"] := ["koEn", "한", "E", ""]
    idx["none"] := ["none", "", "", ""]
    idx["short"] := ["short", "한"]

    ; 폴란드어가 비면 영어, 영어도 비면 한국어
    T.Equal(I18n.Translate(idx, "pl", "koEn", []), "E", "pl 이 비면 en 이어야 합니다")
    T.Equal(I18n.Translate(idx, "pl", "onlyKo", []), "한", "pl · en 이 비면 ko 여야 합니다")
    T.Equal(I18n.Translate(idx, "pl", "onlyEn", []), "E")
    ; 한국어가 비면 영어
    T.Equal(I18n.Translate(idx, "ko", "onlyEn", []), "E", "ko 가 비면 en 이어야 합니다")
    T.Equal(I18n.Translate(idx, "en", "onlyKo", []), "한")
    ; 칸이 모자란 행도 던지지 않는다
    T.Equal(I18n.Translate(idx, "pl", "short", []), "한")
    ; 아무 글자도 없으면 키를 눈에 띄게
    T.Equal(I18n.Translate(idx, "pl", "none", []), "[[none]]")
}
T.Case("번역이 비면 영어 -> 한국어 순으로 대신한다", "F-231", CaseFallbackOrder)

CaseMissingKeyIsVisibleAndSafe() {
    T.Equal(Lang("pl").Tr("no.such.key"), "[[no.such.key]]", "없는 키는 [[키]] 로 보여야 합니다")
    T.Equal(Lang("ko").Tr(""), "[[]]")
    T.Equal(I18n.Tr("en", "no.such.key", 1, 2), "[[no.such.key]]")
    T.NoThrow(() => Lang("en").Tr("no.such.key", 1, 2, 3), "없는 키가 던집니다")
}
T.Case("★ 없는 키는 [[키]] 로 보이고 던지지 않는다", "F-231", CaseMissingKeyIsVisibleAndSafe)

; Lang 은 인스턴스다: 두 개가 서로 다른 언어로 동시에 산다 (바뀌는 전역 "지금 언어" 가 없다)
CaseLangInstancesAreIndependent() {
    pl := Lang("pl")
    ko := Lang("ko")
    T.Equal(pl.Tr("tray.exit"), "× Zakończ")
    T.Equal(ko.Tr("tray.exit"), "× 종료")
    T.Equal(pl.Tr("tray.exit"), "× Zakończ", "다른 Lang 을 만든 뒤 바뀌었습니다")
    T.Equal(Lang("PL ").Code, "pl", "대소문자 · 공백을 받아 주어야 합니다")
    T.Equal(Lang("xx").Code, "en", "모르는 코드는 영어로 봅니다")
    T.Equal(Lang().Code, "ko", "기본은 한국어입니다")
}
T.Case("Lang 은 인스턴스다 - 언어가 섞이지 않는다", "F-231", CaseLangInstancesAreIndependent)

; ------------------------------------------------------------------------------
; 3. 언어 정하기
; ------------------------------------------------------------------------------

CaseNormalizeSetting() {
    for pair in [["auto", "auto"], ["ko", "ko"], ["en", "en"], ["pl", "pl"]
        , ["PL", "pl"], ["  En  ", "en"], ["AUTO", "auto"]
        , ["", "auto"], ["Korean", "auto"], ["klingon", "auto"], ["ko-KR", "auto"], ["1", "auto"]]
        T.Equal(I18n.Normalize(pair[1]), pair[2], "Normalize(" . pair[1] . ")")
}
T.Case("설정값을 정규화한다 - 모르는 값은 auto", "F-232", CaseNormalizeSetting)

; 순수 함수다: OS 를 부르지 않고 LANGID 숫자만 본다
CaseLangIdMapping() {
    T.Equal(I18n.FromLangId(0x0412), "ko", "한국어(ko-KR)")
    T.Equal(I18n.FromLangId(0x0012), "ko", "주 언어만 있어도")
    T.Equal(I18n.FromLangId(0x0415), "pl", "폴란드어(pl-PL)")
    T.Equal(I18n.FromLangId(0x0409), "en", "영어(미국)")
    T.Equal(I18n.FromLangId(0x0809), "en", "영어(영국)")
    T.Equal(I18n.FromLangId(0x0407), "en", "독일어는 영어로")
    T.Equal(I18n.FromLangId(0x0411), "en", "일본어는 영어로")
    T.Equal(I18n.FromLangId(0), "en", "읽지 못한 0 은 영어로")
    T.Equal(I18n.FromLangId("abc"), "en", "숫자가 아니어도 던지지 않는다")
    T.Equal(I18n.FromLangId(""), "en")
    ; 아래 10비트만 본다 (부 언어가 달라도 같은 언어)
    T.Equal(I18n.FromLangId(0x0C15), "pl")
}
T.Case("★ OS 언어(LANGID) -> ko/pl/en 매핑", "F-232", CaseLangIdMapping)

CaseResolve() {
    T.Equal(I18n.Resolve("auto", 0x0412), "ko")
    T.Equal(I18n.Resolve("auto", 0x0415), "pl")
    T.Equal(I18n.Resolve("auto", 0x0409), "en")
    T.Equal(I18n.Resolve("en", 0x0412), "en", "고른 언어가 OS 언어보다 앞섭니다")
    T.Equal(I18n.Resolve("pl", 0x0409), "pl")
    T.Equal(I18n.Resolve("ko", 0x0415), "ko")
    T.Equal(I18n.Resolve("klingon", 0x0415), "pl", "모르는 값은 auto 라 OS 언어를 따릅니다")
    T.Equal(I18n.Resolve("", 0x0412), "ko")
}
T.Case("설정값 + OS 언어 -> 화면 언어", "F-232", CaseResolve)

; settings.ini 에서 Language 만 먼저 읽는다
PeekIni(text) {
    path := T.TempDir() . "\settings.ini"
    CsvStore.WriteTextAtomic(path, text)
    return SettingsStore.PeekLanguage(path)
}

CasePeekLanguage() {
    T.Equal(PeekIni("[General]`nLanguage=pl`n"), "pl")
    T.Equal(PeekIni("[General]`nLanguage=KO`n"), "ko", "대소문자를 가리지 않습니다")
    T.Equal(PeekIni("[General]`nLanguage=auto`n"), "auto")
    T.Equal(PeekIni("[General]`nLanguage=klingon`n"), "auto", "모르는 값은 auto")
    T.Equal(PeekIni("[General]`nLanguage=`n"), "auto", "빈 값은 auto")
    T.Equal(PeekIni("[Update]`nLanguage=pl`n"), "auto", "다른 섹션의 Language 는 읽지 않습니다")
    T.Equal(PeekIni("[General]`nUpdateAsked=1`n"), "auto", "Language 줄이 없으면 auto")
    T.Equal(PeekIni("`nthis is not an ini file at all`n==[[`n"), "auto", "ini 모양이 아니어도 던지지 않습니다")
    T.Equal(PeekIni(""), "auto", "빈 파일")

    ; 옛 파일: 1.3.x 가 남긴 줄이 있어도 시작이 막히지 않는다
    T.Equal(PeekIni("[General]`nEngine=Legacy`nLanguage=ko`n[Automation]`nOutlookProfile=NewOutlook`n"), "ko")

    ; 파일이 없다 -> auto, 그리고 만들지 않는다
    base := T.TempDir()
    missing := base . "\nope\settings.ini"
    T.Equal(SettingsStore.PeekLanguage(missing), "auto")
    T.False(FileExist(missing) != "", "읽기만 해야 하는데 파일을 만들었습니다")
    T.False(DirExist(base . "\nope") != "", "읽기만 해야 하는데 폴더를 만들었습니다")

    ; 읽을 수 없는 바이트
    bad := T.TempDir() . "\settings.ini"
    T.WriteRawBytes(bad, [0xFF, 0xFE, 0xFF, 0x00, 0xC3, 0x28, 0xFF, 0xFF, 0x80, 0x81, 0x00])
    T.Equal(SettingsStore.PeekLanguage(bad), "auto", "깨진 파일이 던집니다")
    ; 폴더를 파일 자리에 줘도 던지지 않는다
    T.Equal(SettingsStore.PeekLanguage(T.TempDir()), "auto")
}
T.Case("★ settings.ini 의 Language 만 먼저 읽는다 - 없거나 깨져도 auto", "F-232", CasePeekLanguage)

; ★ 설치 파일이 처음 설치 때 쓰는 그대로의 settings.ini (installer\setup.iss WriteFirstRunLanguage):
;   CRLF, BOM 없는 ASCII, [General] Language= 한 줄. 앱이 그 언어로 시작하고, 다른 값은 기본값이며,
;   [설정 저장] 한 번으로 나머지 키가 채워지고 Language 는 그대로다.
CaseInstallerWrittenSettingsIni() {
    iss := FileRead(A_ScriptDir . "\..\installer\setup.iss", "UTF-8")
    T.True(InStr(iss, "'[General]' + #13#10 + 'Language=' + AppLanguageCode + #13#10") > 0
        , "★ 설치 파일이 쓰는 settings.ini 모양이 바뀌었습니다 - 이 시험의 글도 같이 고치세요")
    for code in ["ko", "en", "pl"] {
        dir := T.TempDir()
        path := dir . "\settings.ini"
        T.WriteRawBytes(path, StrBufBytes("[General]`r`nLanguage=" . code . "`r`n"))
        T.Equal(SettingsStore.PeekLanguage(path), code, "★ 설치 파일이 쓴 언어를 읽지 못합니다: " . code)
        st := SettingsStore(path)
        st.Load()
        T.Equal(st.Get("Language"), code)
        T.Equal(st.Get("TimingPreset"), "Balanced", "다른 값이 기본값이 아닙니다")
        T.Equal(st.Warnings.Length, 0, "설치 파일이 쓴 파일에 경고가 납니다")
        st.Save()
        again := SettingsStore(path)
        again.Load()
        T.Equal(again.Get("Language"), code, "★ 저장 한 번에 설치 때 고른 언어가 사라졌습니다")
    }
    ; 설치 언어 이름 -> 앱 언어 코드 (setup.iss [Languages] 의 이름과 맞아야 한다)
    for name in ["korean", "english", "polish"]
        T.True(InStr(iss, 'Name: "' . name . '"') > 0, name . " 이 설치 언어에 없습니다")
    ; Windows 언어가 셋 중 하나가 아니면 Inno 는 첫 언어를 고른다 - 그게 앱 언어가 되므로 영어가 첫째다
    T.True(InStr(iss, 'Name: "english"') < InStr(iss, 'Name: "korean"')
        , "★ 설치 언어 목록의 첫째가 영어가 아닙니다 (독일어 Windows 등에서 한국어가 골라집니다)")
    T.True(InStr(iss, "ActiveLanguage = 'polish'") && InStr(iss, "ActiveLanguage = 'english'"), "설치 언어 -> 앱 언어 대응이 빠졌습니다")
    T.True(InStr(iss, "if WasInstalled or IsInAppUpdate then") && InStr(iss, "if FileExists(Path) then")
        , "★ 업그레이드 · 앱 안 업데이트 · 기존 settings.ini 를 덮어쓰지 않는 조건이 빠졌습니다")
}
StrBufBytes(text) {
    out := []
    loop parse text
        out.Push(Ord(A_LoopField))
    return out
}
T.Case("★ 설치 파일이 처음 설치 때 쓰는 settings.ini 로 그 언어로 시작한다", "I18N-P3", CaseInstallerWrittenSettingsIni)

CaseLanguageSchema() {
    spec := SettingsStore.SpecFor("Language")
    T.True(IsObject(spec), "스키마에 Language 가 없습니다")
    T.Equal(spec.section, "General")
    T.Equal(spec.default, "auto")
    T.ArrayEqual(spec.options, I18n.Settings, "허용 값의 정본은 I18n.Settings 하나입니다")

    path := T.TempDir() . "\settings.ini"
    st := SettingsStore(path)
    st.Load()
    T.Equal(st.Get("Language"), "auto", "기본값")
    st.Set("Language", "PL")
    T.Equal(st.Get("Language"), "pl")
    T.Throws(() => st.Set("Language", "klingon"), "", "모르는 언어를 받았습니다")
    T.Contains(st.ToIniText(), "Language=pl")

    ; 모르는 값을 가진 옛 파일: 던지지 않고 auto, 경고만
    old := T.TempDir() . "\settings.ini"
    CsvStore.WriteTextAtomic(old, "[General]`nLanguage=Korean`n")
    st2 := SettingsStore(old)
    st2.Load()
    T.Equal(st2.Get("Language"), "auto")
    T.True(st2.Warnings.Length >= 1, "모르는 값을 알리지 않았습니다")
}
T.Case("Language 설정은 스키마의 enum 이고 기본값은 auto 다", "F-232", CaseLanguageSchema)

; ------------------------------------------------------------------------------
; 4. 번역이 화면에 들어간다
; ------------------------------------------------------------------------------

class StubManager {
    _state := ""
    __New(status := "unknown", version := "", enabled := false) {
        this._state := { Status: status, LatestVersion: version
            , AssetName: (version != "" ? ("App08_OutlookTemplate-Setup_v" . version . ".exe") : "")
            , Sha256: "", Size: 1234567, AssetId: 0, ErrorMessage: "" }
        this.Enabled := enabled
    }
    CurrentVersion => "1.0.1"
    State => this._state
    IsEnabled => this.Enabled
}

MakeWindow(code, status := "unknown", version := "", errInfo := "") {
    mgr := StubManager(status, version)
    if IsObject(errInfo) {
        for name, val in errInfo.OwnProps()
            mgr._state.%name% := val
    }
    win := UpdateWindow({ Manager: mgr, Lang: Lang(code)
        , DataDir: "C:\Data", LevelNames: (*) => ["A", "B"] })
    win.Show(false)
    return win
}

CaseUpdateWindowPolish() {
    win := MakeWindow("pl", "available", "1.0.2")
    T.Equal(win._ctrls["check"].Text, "Sprawdź teraz", "폴란드어 버튼이 아닙니다")
    T.Equal(win._ctrls["install"].Text, "Pobierz i zainstaluj")
    T.Equal(win._ctrls["open"].Text, "Otwórz stronę wydań")
    T.Equal(win._ctrls["auto"].Text, "Sprawdzaj automatycznie raz dziennie")
    T.Contains(win._gui.Title, "Informacje", "창 제목이 폴란드어가 아닙니다")
    T.Contains(win.UsageShown, "Naciśnij Win + Shift + Z")
    T.Contains(win.GroupsShown, "Aktualne grupy menu")
    T.Contains(win.GroupsShown, "Z ×2 → B")
    T.Contains(win.StatusText, "Dostępna jest nowa wersja: v1.0.2")
    T.False(RegExMatch(win.StatusText . win.UsageShown . win.GroupsShown
        , "[\x{1100}-\x{11FF}\x{3130}-\x{318F}\x{AC00}-\x{D7AF}]") > 0, "폴란드어 창에 한글이 섞여 있습니다")
    win.Destroy()
}
T.Case("★ pl 로 만든 정보/업데이트 창은 폴란드어다", "F-233", CaseUpdateWindowPolish)

CaseUpdateWindowEnglish() {
    win := MakeWindow("en", "off")
    T.Equal(win._ctrls["check"].Text, "Check now")
    T.Equal(win._ctrls["install"].Text, "Download and install")
    T.Contains(win.StatusText, "Automatic checking is off")
    T.Contains(win.GroupsShown, "Z ×1 → A")
    win.Destroy()
}
T.Case("en 로 만든 정보/업데이트 창은 영어다", "F-233", CaseUpdateWindowEnglish)

; ko 는 기존 글자 그대로다 (기존 시험이 읽는 글자)
CaseUpdateWindowKoreanUnchanged() {
    win := MakeWindow("ko", "available", "1.0.2")
    T.Equal(win._ctrls["check"].Text, "지금 확인")
    T.Equal(win._ctrls["install"].Text, "내려받아 설치")
    T.Equal(win._ctrls["open"].Text, "릴리즈 페이지 열기")
    T.Equal(win._ctrls["auto"].Text, "하루에 한 번 자동으로 확인")
    T.Contains(win._gui.Title, "정보 · 업데이트")
    T.Contains(win.UsageShown, "Win + Shift + Z 를 누르면 메뉴가 열립니다.")
    T.Contains(win.GroupsShown, "Z 2번 → B")
    T.Contains(win.StatusText, "새 버전이 있습니다: v1.0.2")
    win.Destroy()

    ; Lang 을 안 주면 한국어다
    plain := UpdateWindow({ Manager: StubManager() })
    plain.Show(false)
    T.Equal(plain._ctrls["check"].Text, "지금 확인")
    plain.Destroy()
}
T.Case("★ ko(기본)는 기존 한국어 글자 그대로다", "F-233", CaseUpdateWindowKoreanUnchanged)

; 고정 폭 버튼에 가장 긴 글자가 들어가는지: 한 글자를 대략 7px(9pt Segoe UI 의 넉넉한 평균)로
; 잡고 버튼 안쪽 여유 16px 을 더해도 폭 안에 들어와야 한다. 정확한 측정은 아니다 -
; 사람이 눈으로 볼 때까지의 1차 안전망이다 (실제 화면 확인은 남는다).
CaseButtonLabelsFit() {
    for code in I18n.Codes {
        win := MakeWindow(code)
        for key in ["check", "install", "open"] {
            ctl := win._ctrls[key]
            x := 0, y := 0, w := 0, h := 0
            ctl.GetPos(&x, &y, &w, &h)
            T.True(StrLen(ctl.Text) * 7 + 16 <= w
                , code . " [" . ctl.Text . "] (" . StrLen(ctl.Text) . "자) 가 폭 " . w . " 에 안 들어갑니다")
        }
        win.Destroy()
    }
}
T.Case("버튼 글자가 고정 폭에 들어간다 (대략)", "F-233", CaseButtonLabelsFit)

CaseTrayMenuPolish() {
    pl := Lang("pl")
    p := MenuPresenter("", {}, pl)
    p._BuildTrayMenu()
    for key in ["tray.settings", "tray.openDataDir", "tray.reload", "tray.preview", "tray.exit", "tray.update"] {
        label := pl.Tr(key)
        T.NoThrow(() => A_TrayMenu.Uncheck(label), "트레이에 폴란드어 항목이 없습니다: " . label)
    }
    auto := Chr(0x3000) . " " . pl.Tr("tray.autostart")
    T.NoThrow(() => A_TrayMenu.Uncheck(auto), "트레이에 자동 실행 항목이 없습니다")
    T.Throws(() => A_TrayMenu.Uncheck("× 종료"), "", "★ pl 트레이에 한국어 항목이 남아 있습니다")

    ; 루트가 준 글자(업데이트 상태)도 폴란드어로 만들어진다
    T.Equal(UpdatePlan.TrayLabel({ Status: "available", LatestVersion: "1.4.5" }, pl)
        , "⬆ Zainstaluj nową wersję v1.4.5")
    T.Equal(UpdatePlan.TrayLabel({ Status: "available", LatestVersion: "1.4.5" }, Lang("ko"))
        , "⬆ 새 버전 v1.4.5 설치하기")
    T.Equal(UpdatePlan.TrayLabel("", pl), "ℹ Informacje · Aktualizacje")

    ; 다시 한국어로 그리면 한국어다 (인스턴스끼리 섞이지 않는다)
    q := MenuPresenter("", {}, Lang("ko"))
    q._BuildTrayMenu()
    T.NoThrow(() => A_TrayMenu.Uncheck("× 종료"))
}
T.Case("★ pl 로 만든 트레이 메뉴는 폴란드어다", "F-233", CaseTrayMenuPolish)

; 오류 설명은 사용자 언어로 나오고(한국어 원문이 섞이지 않는다), 길어도 잘리지 않는다
CaseUpdateErrorIsTranslatedAndNotCut() {
    err := { ErrorMessage: "원문 한국어 로그", ErrorKey: "err.rateLimit", ErrorArgs: [403] }
    short := MakeWindow("pl", "off")
    long := MakeWindow("pl", "error", "", err)
    T.Contains(long.StatusText, "GitHub odrzucił żądanie (HTTP 403)")
    T.False(InStr(long.StatusText, "원문") > 0, "★ 한국어 원문이 섞였습니다")
    T.False(RegExMatch(long.StatusText, "[\x{1100}-\x{11FF}\x{3130}-\x{318F}\x{AC00}-\x{D7AF}]") > 0
        , "★ pl 오류 글에 한글이 있습니다")

    x := 0, y := 0, w := 0, hShort := 0, hLong := 0, yShort := 0, yLong := 0
    short._statusTxt.GetPos(&x, &y, &w, &hShort)
    long._statusTxt.GetPos(&x, &y, &w, &hLong)
    short._ctrls["install"].GetPos(&x, &yShort, &w, &y)
    long._ctrls["install"].GetPos(&x, &yLong, &w, &y)
    T.True(hLong > hShort, "★ 긴 오류에 상태 칸이 늘지 않았습니다 (" . hShort . " -> " . hLong . ")")
    T.True(yLong - yShort = hLong - hShort, "★ 아래 컨트롤이 늘어난 만큼 내려가지 않았습니다")
    short.Destroy()
    long.Destroy()

    ; 키가 없는 오류(바닥 계층이 던진 것)는 원문을 그대로 붙인다
    raw := MakeWindow("en", "error", "", { ErrorMessage: "plain detail" })
    T.Contains(raw.StatusText, "Could not check: plain detail")
    raw.Destroy()

    ; 모든 오류 키가 세 언어로 상태 글이 된다
    for key in ["err.releaseNotFound", "err.rateLimit", "err.noUpdate", "err.noHash", "err.fileMissing"
        , "err.sizeMismatch", "err.hashMismatch", "err.installerMissing", "err.versionUnknown"
        , "err.badAssetId", "err.settingsUnavailable"] {
        for code in I18n.Codes
            T.True(InStr(UpdatePlan.StatusText({ Status: "error", ErrorKey: key, ErrorArgs: ["a", "b"] }, Lang(code)), "[[") = 0
                , "오류 키 " . key . " 가 " . code . " 로 안 옮겨집니다")
    }
}
T.Case("★ 업데이트 오류는 사용자 언어로 나오고 잘리지 않는다", "F-233", CaseUpdateErrorIsTranslatedAndNotCut)

; 표 · 옵션 배열은 공유되지 않는다: 받은 쪽이 고쳐도 다른 Lang · 표 · 설정 정의가 그대로다
CaseTablesAreNotShared() {
    a := Lang("pl")
    b := Lang("pl")
    a._index["tray.exit"][4] := "HACKED"
    T.Equal(b.Tr("tray.exit"), "× Zakończ", "★ 한 Lang 의 표를 고치자 다른 Lang 이 바뀝니다")

    idx := I18n.Index()
    idx["tray.exit"][4] := "HACKED"
    rows := I18n.Rows()
    rows[1][2] := "HACKED"
    T.Equal(Lang("pl").Tr("tray.exit"), "× Zakończ", "★ Index() 가 표 행을 그대로 내줍니다")
    T.Equal(Lang("ko").Tr(StringsCore.Rows[1][1]), StringsCore.Rows[1][2], "★ Rows() 가 표 행을 그대로 내줍니다")

    spec := SettingsStore.SpecFor("Language")
    spec.options.Push("zz")
    T.Equal(I18n.Settings.Length, 4, "★ 스키마 options 가 I18n.Settings 와 같은 배열입니다")
}
T.Case("★ 표 행과 옵션 배열을 공유하지 않는다", "F-231", CaseTablesAreNotShared)

; 닫히지 않은 머리글 뒤의 키는 앞 구역의 것이 아니다
CaseBrokenSectionHeader() {
    T.Equal(PeekIni("[Update`nLanguage=pl`n"), "auto", "★ 깨진 머리글 뒤의 Language 를 읽었습니다")
    T.Equal(PeekIni("[General]`nLanguage=pl`n[Update`nLanguage=ko`n"), "pl", "★ 깨진 머리글 뒤의 줄이 앞 구역 값을 덮었습니다")
    T.Equal(PeekIni("[General`nLanguage=pl`n"), "auto")
    ; 멀쩡한 파일은 그대로다
    T.Equal(PeekIni("[Update]`nChannel=Off`n[General]`nLanguage=pl`n"), "pl")
    T.Equal(PeekIni("; 메모`n`n[ General ]`nLanguage = en`n"), "en", "머리글 공백 · 값 공백")

    ; 깨진 줄은 저장해도 지우지 않는다
    path := T.TempDir() . "\settings.ini"
    CsvStore.WriteTextAtomic(path, "[General]`nLanguage=pl`n[Update`nfoo=1`n")
    st := SettingsStore(path)
    st.Load()
    T.Equal(st.Get("Language"), "pl")
    T.Contains(st.ToIniText(), "[Update", "깨진 머리글 줄을 지웠습니다")
    T.Contains(st.ToIniText(), "foo=1")
}
T.Case("★ 닫히지 않은 구역 머리글 뒤의 키는 구역 없음이다", "F-232", CaseBrokenSectionHeader)
; 줄 끝 주석 속 키는 쓰는 것이 아니다. 문자열 안의 ; 는 주석이 아니다.
CaseTrailingCommentsAreIgnored() {
    got := KeysUsedIn('x := a.Tr("tray.exit")  `; 옛 a.Tr("gone.key")')
    T.True(got.Has("tray.exit"), "쓰는 키를 놓쳤습니다")
    T.False(got.Has("gone.key"), "★ 줄 끝 주석 속 키를 셌습니다")
    got2 := KeysUsedIn('y := b.Tr("tray.reload") . "a `; b"  `; b.Tr("gone.two")')
    T.True(got2.Has("tray.reload"))
    T.False(got2.Has("gone.two"), "★ 문자열 뒤 줄 끝 주석 속 키를 셌습니다")
    T.Equal(StripTrailingComment('z := "a `; b"'), 'z := "a `; b"', "문자열 안의 세미콜론을 주석으로 읽었습니다")
    T.Equal(StripTrailingComment('z := 1 `; memo'), "z := 1")
    T.Equal(StripTrailingComment('z := "q``"" `; memo'), 'z := "q``""', "이스케이프한 따옴표 뒤")
}
T.Case("줄 끝 주석 속 키는 쓰는 키로 세지 않는다", "F-231", CaseTrailingCommentsAreIgnored)

; GUI 단위 <-> 픽셀 (150% / 200% 에서 단위가 섞이면 아래 컨트롤이 너무 내려간다)
CaseDpiUnitConversion() {
    T.Equal(UpdateWindow.ToPixels(480, 96), 480)
    T.Equal(UpdateWindow.ToPixels(480, 144), 720, "150% 에서 480 단위는 720 픽셀입니다")
    T.Equal(UpdateWindow.ToPixels(480, 192), 960)
    T.Equal(UpdateWindow.ToUnits(720, 144), 480)
    T.Equal(UpdateWindow.ToUnits(100, 144), 67, "올림이어야 마지막 줄이 안 잘립니다")
    T.Equal(UpdateWindow.ToUnits(100, 192), 50)
    T.Equal(UpdateWindow.ToUnits(100, 96), 100)
    ; 왕복해도 줄어들지 않는다
    for dpi in [96, 120, 144, 168, 192]
        T.True(UpdateWindow.ToPixels(UpdateWindow.ToUnits(37, dpi), dpi) >= 37, "왕복에서 줄었습니다: " . dpi)
}
T.Case("★ GUI 단위 <-> 픽셀 변환은 배율마다 일관된다", "F-233", CaseDpiUnitConversion)

; 저장해도 깨진 머리글 때문에 설정이 사라지지 않는다: 새 키는 앞 구역의 진짜 범위 안에 들어간다
CaseSaveKeepsValueAcrossBrokenHeader() {
    path := T.TempDir() . "\settings.ini"
    CsvStore.WriteTextAtomic(path, "[Update]`nfoo=0`n[Broken`nfoo=1`n")
    st := SettingsStore(path)
    st.Load()
    st.Set("Channel", "GitHub")
    st.Save()
    text := FileRead(path, "UTF-8")
    T.True(InStr(text, "Channel=GitHub") > 0 && InStr(text, "Channel=GitHub") < InStr(text, "[Broken")
        , "★ 새 키가 깨진 머리글 뒤에 들어갔습니다:`n" . text)
    again := SettingsStore(path)
    again.Load()
    T.Equal(again.Get("Channel"), "GitHub", "★ 저장한 설정이 다음 시작에 사라집니다")
    T.Contains(again.ToIniText(), "[Broken", "깨진 줄을 지웠습니다")

    ; 같은 일이 Language 에도: [General] 뒤 깨진 머리글
    path2 := T.TempDir() . "\settings.ini"
    CsvStore.WriteTextAtomic(path2, "[General]`nUpdateAsked=1`n[Broken`nx=1`n")
    st2 := SettingsStore(path2)
    st2.Load()
    st2.Set("Language", "pl")
    st2.Save()
    T.Equal(SettingsStore.PeekLanguage(path2), "pl", "★ 저장한 Language 가 다음 시작에 사라집니다")

    ; 멀쩡한 파일의 저장은 그대로다 (키는 자기 구역 끝에)
    path3 := T.TempDir() . "\settings.ini"
    CsvStore.WriteTextAtomic(path3, "[Update]`nfoo=0`n[Automation]`nCcToBodyTabs=2`n")
    st3 := SettingsStore(path3)
    st3.Load()
    st3.Set("Channel", "GitHub")
    st3.Save()
    t3 := FileRead(path3, "UTF-8")
    T.True(InStr(t3, "Channel=GitHub") > InStr(t3, "[Update]") && InStr(t3, "Channel=GitHub") < InStr(t3, "[Automation]")
        , "멀쩡한 파일에서 새 키가 자기 구역 밖으로 갔습니다")
}
T.Case("★ 깨진 머리글이 있어도 저장한 키가 다음 읽기에 남는다", "F-232", CaseSaveKeepsValueAcrossBrokenHeader)
; ------------------------------------------------------------------------------
; 5. 한글 문자열 리터럴 검사 (트레이 메뉴 · 정보/업데이트 창)
; ------------------------------------------------------------------------------

CaseHangulDetectorWorks() {
    ; 검사기 자신을 시험한다: 못 찾으면 아래 검사가 아무것도 못 본 채 통과한다
    T.Equal(HangulLiterals('x := "한글"').Length, 1, "한글 리터럴을 못 찾습니다")
    T.Equal(HangulLiterals('x := "abc" . "한" `; 메모').Length, 1)
    T.Equal(HangulLiterals('; "한글" 주석').Length, 0, "주석 줄을 세었습니다")
    T.Equal(HangulLiterals('x := "abc"  `; 한글 주석').Length, 0, "줄 끝 주석을 세었습니다")
    T.Equal(HangulLiterals('x := "a``"한"').Length, 1, "이스케이프한 따옴표 뒤의 한글")
    T.Equal(HangulLiterals('x := "ℹ ⚙ × Zakończ"').Length, 0, "기호는 한글이 아닙니다")
    T.True(StrLen(Between("aXbYc", "X", "Y")) = 2 && Between("aXbYc", "X", "Y") = "Xb")
    T.Equal(Between("abc", "Z"), "")
}
T.Case("한글 리터럴 검사기 자체가 동작한다", "F-234", CaseHangulDetectorWorks)

; ★ 이 목록이 검사 범위다. 이후 단계에서 화면을 옮길 때마다 늘린다.
HangulScopes() {
    return [
        { Name: "ui\UpdateWindow.ahk (파일 전체)"
            , Text: ReadSrc("ui\UpdateWindow.ahk") },
        { Name: "ui\MenuPresenter.ahk 트레이 메뉴 (_BuildTrayMenu ~ 보조 절)"
            , Text: Between(ReadSrc("ui\MenuPresenter.ahk"), "    _BuildTrayMenu() {", "; 5. 보조") },
        { Name: "domain\UpdatePlan.ahk 상태 · 트레이 글자 절"
            , Text: Between(ReadSrc("domain\UpdatePlan.ahk"), "6. 상태를 사람 말로") },
        { Name: "ui\SettingsWindow.ahk (파일 전체)"
            , Text: ReadSrc("ui\SettingsWindow.ahk") }
        , { Name: "ui\MenuTable.ahk (파일 전체)"
            , Text: ReadSrc("ui\MenuTable.ahk") }
        , { Name: "ui\GroupTable.ahk (파일 전체)"
            , Text: ReadSrc("ui\GroupTable.ahk") }
        , { Name: "ui\MenuDialogs.ahk (파일 전체)"
            , Text: ReadSrc("ui\MenuDialogs.ahk") }
        , { Name: "ui\PreviewWindow.ahk (파일 전체)"
            , Text: ReadSrc("ui\PreviewWindow.ahk") }
    ]
}

CaseNoHangulLiteralsInScope() {
    for scope in HangulScopes() {
        T.True(StrLen(scope.Text) > 200, "검사 범위를 찾지 못했습니다: " . scope.Name)
        hits := HangulLiterals(scope.Text)
        T.Equal(hits.Length, 0, "★ " . scope.Name . " 에 한글 문자열이 남아 있습니다: "
            . (hits.Length ? hits[1] : ""))
    }
}
T.Case("★ 트레이 메뉴 · 정보/업데이트 창 소스에 한글 문자열 리터럴이 없다", "F-234", CaseNoHangulLiteralsInScope)

ExitApp T.Summary()
