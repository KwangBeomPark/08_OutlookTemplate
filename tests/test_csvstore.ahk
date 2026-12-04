#Requires AutoHotkey v2.0

; ==============================================================================
; test_csvstore.ahk - infra/CsvStore.ahk 검증
;
; 핵심 목적: 엑셀이 ANSI로 저장한 파일을 UTF-8로 단정해 되쓰는 손상 경로가
;            사라졌는지 확인한다 (F-4a).
;
; 실행: AutoHotkey64.exe tests\test_csvstore.ahk
;
; AHK v2 주의 (실제로 걸렸던 것):
;   1) 원본 소스에서 공백 바로 뒤의 ';' 는 문자열 안이라도 주석으로 잘린다.
;      문자열에 세미콜론을 넣을 때 앞에 공백을 두지 않는다.
;   2) 식(expression) 안에는 loop/for 블록을 넣을 수 없다.
;      제어 흐름이 필요한 사례는 이름 있는 함수로 만든다.
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk

global SchemaDir := A_ScriptDir . "\..\docs\schema-examples"

T.Init("CsvStore")

; ------------------------------------------------------------------------------
; 1. 인코딩 경계 — 손상 방지
; ------------------------------------------------------------------------------

CaseBomStripped() {
    path := T.TempFile(T.Utf8Bytes("group_id`temail`n승인자`ta@corp.example`n", true))
    text := CsvStore.ReadText(path)
    T.Equal(SubStr(text, 1, 1), "g", "BOM이 남아 있습니다")
    T.Contains(text, "승인자")
}
T.Case("BOM 있는 UTF-8은 BOM을 떼고 읽는다", "F-010", CaseBomStripped)

CaseNoBomUtf8() {
    path := T.TempFile(T.Utf8Bytes("name`n한글과 Polish ąłś`n", false))
    T.Contains(CsvStore.ReadText(path), "ąłś")
}
T.Case("BOM 없는 UTF-8도 정상 해석한다", "F-010", CaseNoBomUtf8)

CaseAsciiSafe() {
    path := T.TempFile(T.Utf8Bytes("a`tb`n1`t2`n", false))
    info := CsvStore.Inspect(path)
    T.True(info.IsSafeToRead)
    T.False(info.HasNonAscii)
    T.True(info.NeedsBomRepair, "BOM 보정 대상이어야 합니다")
}
T.Case("순수 ASCII는 BOM이 없어도 안전하다", "F-010", CaseAsciiSafe)

; ★ 아래 네 사례가 F-4a 회귀 방지의 핵심이다
CaseCp1250Invalid() {
    path := T.TempFile(T.AnsiBytes("nazwa`nMałgorzata Ćwiąkała`n", 1250))
    info := CsvStore.Inspect(path)
    T.False(info.HasBom)
    T.False(info.IsValidUtf8, "cp1250 바이트가 UTF-8로 통과해버렸습니다")
    T.False(info.IsSafeToRead)
    T.False(info.NeedsBomRepair, "깨진 파일을 BOM 보정 대상으로 잡으면 손상됩니다")
}
T.Case("cp1250 폴란드어는 UTF-8로 유효하지 않다", "F-011", CaseCp1250Invalid)

CaseCp949Invalid() {
    path := T.TempFile(T.AnsiBytes("이름`n김검토 승인자`n", 949))
    info := CsvStore.Inspect(path)
    T.False(info.IsValidUtf8, "cp949 바이트가 UTF-8로 통과해버렸습니다")
    T.False(info.IsSafeToRead)
}
T.Case("cp949 한국어는 UTF-8로 유효하지 않다", "F-011", CaseCp949Invalid)

CaseRefuseAmbiguous() {
    path := T.TempFile(T.AnsiBytes("ą ł ś ż ć`n", 1250))
    T.Throws(() => CsvStore.ReadText(path), "인코딩을 확정할 수 없어")
    cands := CsvStore.EncodingCandidates(path)
    T.True(cands.Length >= 2, "후보 인코딩을 제시해야 합니다")
}
T.Case("인코딩 불확실하면 읽기를 거부하고 후보를 제시한다", "F-011", CaseRefuseAmbiguous)

CaseRefuseDoesNotMutate() {
    path := T.TempFile(T.AnsiBytes("Małgorzata`n", 1250))
    before := T.Join(T.ReadRawBytes(path))
    T.Throws(() => CsvStore.ReadText(path))
    T.Equal(T.Join(T.ReadRawBytes(path)), before, "거부하면서 파일을 건드렸습니다")
}
T.Case("깨진 파일을 읽어도 원본 바이트는 변하지 않는다", "F-011", CaseRefuseDoesNotMutate)

CaseTruncatedSequence() {
    full := T.Utf8Bytes("한", false)
    T.Equal(full.Length, 3, "한글 한 글자는 UTF-8 3바이트")
    cut := [full[1], full[2]]
    path := T.TempFile(cut)
    T.False(CsvStore.Inspect(path).IsValidUtf8, "잘린 시퀀스가 통과했습니다")
}
T.Case("잘린 멀티바이트 시퀀스를 거부한다", "F-011", CaseTruncatedSequence)

; ------------------------------------------------------------------------------
; 2. 쓰기 — 항상 탭 + UTF-8 BOM
; ------------------------------------------------------------------------------

CaseWriteBom() {
    path := T.TempDir() . "\out.tsv"
    CsvStore.WriteTable(path, ["a", "b"], [Map("a", "1", "b", "2")])
    bytes := T.ReadRawBytes(path)
    T.Equal(bytes[1], 239)
    T.Equal(bytes[2], 187)
    T.Equal(bytes[3], 191)
}
T.Case("쓰기는 항상 UTF-8 BOM으로 시작한다", "F-012", CaseWriteBom)

CaseWriteTab() {
    path := T.TempDir() . "\out.tsv"
    CsvStore.WriteTable(path, ["x", "y"], [Map("x", "1", "y", "2")])
    text := CsvStore.ReadText(path)
    T.Contains(text, "x`ty")
    T.Contains(text, "1`t2")
}
T.Case("쓰기는 항상 탭으로 구분한다", "F-012", CaseWriteTab)

CaseInCellSeparators() {
    path := T.TempDir() . "\out.tsv"
    cell := "Common_1;Team_A,Extra"
    CsvStore.WriteTable(path, ["cc_groups"], [Map("cc_groups", cell)])
    back := CsvStore.ReadTable(path)
    T.Equal(back.Rows[1]["cc_groups"], cell, "셀 안의 세미콜론과 쉼표가 깨졌습니다")
}
T.Case("세미콜론과 쉼표가 든 셀도 그대로 보존된다", "F-012", CaseInCellSeparators)

; ------------------------------------------------------------------------------
; 3. 왕복 동치성 — 한국어·폴란드어·특수문자
; ------------------------------------------------------------------------------

RoundTrip(headers, row) {
    path := T.TempDir() . "\rt.tsv"
    CsvStore.WriteTable(path, headers, [row])
    back := CsvStore.ReadTable(path)
    for h in headers
        T.Equal(back.Rows[1][h], row[h], "왕복 후 '" . h . "' 열이 달라졌습니다")
}

T.Case("왕복: 한국어", "F-013", (*) => RoundTrip(["level1", "level2"],
    Map("level1", "Request A 정산", "level2", "Approver 1 승인")))

T.Case("왕복: 폴란드어 특수문자", "F-013", (*) => RoundTrip(["person_name", "note"],
    Map("person_name", "Małgorzata Ćwiąkała", "note", "zażółć gęślą jaźń")))

T.Case("왕복: 따옴표와 쉼표", "F-013", (*) => RoundTrip(["note"],
    Map("note", 'He said "hello, world", then left')))

T.Case("왕복: 줄바꿈이 든 셀", "F-013", (*) => RoundTrip(["note"],
    Map("note", "첫 줄`n두 번째 줄")))

T.Case("왕복: 탭 문자가 든 셀은 따옴표로 보호된다", "F-013", (*) => RoundTrip(["note"],
    Map("note", "앞`t뒤")))

CaseRoundTripBlanks() {
    path := T.TempDir() . "\rt.tsv"
    CsvStore.WriteTable(path, ["a", "b", "c"], [Map("a", "x", "b", "", "c", "  y  ")])
    back := CsvStore.ReadTable(path)
    T.Equal(back.Rows[1]["b"], "")
    T.Equal(back.Rows[1]["c"], "y", "읽을 때 양끝 공백을 제거해야 합니다")
}
T.Case("왕복: 빈 값과 공백", "F-013", CaseRoundTripBlanks)

; ------------------------------------------------------------------------------
; 4. 구분자 감지
; ------------------------------------------------------------------------------

T.Case("탭이 있으면 무조건 탭으로 읽는다", "F-014",
    (*) => T.Equal(CsvStore.DetectDelimiter("a`tb;c,d`n1`t2;3,4"), "`t"))

T.Case("세미콜론이 더 많으면 세미콜론 (폴란드어 엑셀 저장본)", "F-014",
    (*) => T.Equal(CsvStore.DetectDelimiter("group_id;email;note`nA;b@c.d;x"), ";"))

T.Case("쉼표가 더 많으면 쉼표 (기존 CSV 호환)", "F-014",
    (*) => T.Equal(CsvStore.DetectDelimiter("Group,Email,Name,Note`nA,b@c.d,n,x"), ","))

CaseReadSemicolonFile() {
    path := T.TempFile(T.Utf8Bytes("group_id;email`nEmailTo1;approver1@corp.example`n", true))
    back := CsvStore.ReadTable(path)
    T.Equal(back.Delimiter, ";")
    T.ArrayEqual(back.Headers, ["group_id", "email"])
    T.Equal(back.Rows[1]["email"], "approver1@corp.example")
}
T.Case("세미콜론 저장본을 읽어도 열이 맞는다", "F-014", CaseReadSemicolonFile)

; ------------------------------------------------------------------------------
; 5. 파싱 규칙
; ------------------------------------------------------------------------------

CaseQuotedFields() {
    text := 'a`tb`n"x`ty"`t"줄1`n줄2"'
    r := CsvStore.ParseTable(text, "`t")
    T.Equal(r.Rows[1]["a"], "x`ty")
    T.Equal(r.Rows[1]["b"], "줄1`n줄2")
}
T.Case("따옴표 안의 구분자와 줄바꿈을 보존한다", "F-015", CaseQuotedFields)

CaseDoubledQuotes() {
    r := CsvStore.ParseTable('note`n"그는 ""예""라고 했다"', "`t")
    T.Equal(r.Rows[1]["note"], '그는 "예"라고 했다')
}
T.Case("두 겹 따옴표는 한 겹으로 읽는다", "F-015", CaseDoubledQuotes)

T.Case("닫히지 않은 따옴표를 거부한다", "F-015",
    (*) => T.Throws(() => CsvStore.ParseTable('a`n"열린 채', "`t"), "닫히지 않은"))

T.Case("중복 헤더를 거부한다", "F-015",
    (*) => T.Throws(() => CsvStore.ParseTable("a`ta`n1`t2", "`t"), "중복된 열 이름"))

T.Case("빈 표를 거부한다", "F-015",
    (*) => T.Throws(() => CsvStore.ParseTable("   ", "`t"), "비어 있습니다"))

T.Case("완전히 빈 행은 건너뛴다", "F-015",
    (*) => T.Equal(CsvStore.ParseTable("a`tb`n1`t2`n`t`n3`t4", "`t").Rows.Length, 2))

CaseOverflowColumns() {
    r := CsvStore.ParseTable("a`tb`n1`t2`t3", "`t")
    T.True(r.Rows[1].Has("__overflow"), "넘치는 열을 알려야 합니다")
    T.Equal(r.Rows[1]["__overflow"], "3")
}
T.Case("헤더보다 열이 많으면 조용히 버리지 않는다", "F-015", CaseOverflowColumns)

CaseLineNumbers() {
    r := CsvStore.ParseTable("a`n1`n2", "`t")
    T.Equal(r.Rows[1]["__line"], 2)
    T.Equal(r.Rows[2]["__line"], 3)
}
T.Case("행 번호를 기록한다 (오류 메시지용)", "F-015", CaseLineNumbers)

; ------------------------------------------------------------------------------
; 6b. TableFromRecords - 엑셀 통합문서가 **같은 규칙**을 타는 입구
;
; ★ ParseTable 에서 떼어낸 함수다. 통합문서에서 읽은 셀을 레코드 모양으로 만들어
;   여기에 넣으므로, 위의 모든 규칙(빈 헤더 거부 · 중복 거부 · 빈 행 건너뛰기 ·
;   넘치는 칸 보고 · 줄 번호)이 통합문서에도 그대로 적용된다.
;   **규칙이 두 군데 있으면 어긋난다**는 것이 이 함수가 있는 이유다.
; ------------------------------------------------------------------------------
CaseRecordsTakeTheSameRules() {
    r := CsvStore.TableFromRecords([["a", "b"], ["1", "2"], ["", ""], ["3", ""]])
    T.Equal(r.Headers.Length, 2)
    T.Equal(r.Headers[1], "a")
    T.Equal(r.Rows.Length, 2, "완전히 빈 행을 건너뛰지 않았습니다")
    T.Equal(r.Rows[1]["b"], "2")
    T.Equal(r.Rows[2]["__line"], 4, "물리 행 번호가 아닙니다")
}
T.Case("레코드도 표와 같은 규칙으로 읽는다", "CSV-22", CaseRecordsTakeTheSameRules)

CaseRecordsRejectTheSameThings() {
    ; 가운데 빈 헤더 - 값이 한 칸씩 밀리는 그 사고
    T.Throws(() => CsvStore.TableFromRecords([["a", "", "c"], ["1", "2", "3"]])
        , "비어 있습니다", "가운데 빈 헤더를 통과시켰습니다")
    T.Throws(() => CsvStore.TableFromRecords([["a", "a"], ["1", "2"]])
        , "중복된 열 이름", "중복 헤더를 통과시켰습니다")
    T.Throws(() => CsvStore.TableFromRecords([]), "행이 없습니다"
        , "빈 레코드를 통과시켰습니다")
    T.Throws(() => CsvStore.TableFromRecords([["", ""], ["1", "2"]]), "열 이름이 없습니다"
        , "이름 없는 헤더 행을 통과시켰습니다")
}
T.Case("레코드도 같은 것들을 거부한다", "CSV-22", CaseRecordsRejectTheSameThings)

; ★★ '__' 로 시작하는 열 이름을 거부한다.
;
;    이 파일은 __line · __overflow 를 **내부 표시**로 쓴다. 사람이 엑셀에서 열
;    제목을 `__line` 이라고 적으면, row["__line"] 이 물리 줄 번호로 덮여 그 열의
;    값이 **오류도 경고도 없이 사라진다.** RowMapper.Hydrate 도 '__' 열은 보존하지
;    않으므로 저장할 때 한 번 더 사라진다.
;
;    통합문서는 사람이 열을 자유롭게 더하는 곳이라 이 이름이 실제로 들어올 수 있다.
CaseRejectsInternalColumnNames() {
    T.Throws(() => CsvStore.TableFromRecords([["a", "__line"], ["1", "2"]])
        , "'__' 로 시작할 수 없습니다", "★ 내부 표시 이름을 열 제목으로 받았습니다")
    T.Throws(() => CsvStore.ParseTable("a`t__overflow`n1`t2", "`t")
        , "'__' 로 시작할 수 없습니다", "★ 표에서도 막아야 합니다")

    ; 그리고 왜 막는지 말해 준다
    msg := ""
    try CsvStore.TableFromRecords([["a", "__x"], ["1", "2"]])
    catch as err
        msg := err.Message
    T.Contains(msg, "조용히 사라집니다", "무엇이 잘못되는지 말하지 않습니다")
}
T.Case("★ '__' 로 시작하는 열 이름을 거부한다", "CSV-22", CaseRejectsInternalColumnNames)

; ------------------------------------------------------------------------------
; 7. 원자적 쓰기
; ------------------------------------------------------------------------------

CaseNoTempLeftovers() {
    dir := T.TempDir()
    path := dir . "\data.tsv"
    CsvStore.WriteTable(path, ["a"], [Map("a", "1")])
    leftovers := 0
    loop files dir . "\*.tmp*"
        leftovers++
    T.Equal(leftovers, 0, "임시 파일이 남았습니다")
}
T.Case("쓰기 후 임시 파일이 남지 않는다", "F-017", CaseNoTempLeftovers)

CaseCreatesParentDir() {
    path := T.TempDir() . "\nested\deep\data.tsv"
    CsvStore.WriteTable(path, ["a"], [Map("a", "1")])
    T.True(FileExist(path) != "")
}
T.Case("상위 폴더가 없으면 만든다", "F-017", CaseCreatesParentDir)

; ------------------------------------------------------------------------------
; 8. 셀 안 목록
; ------------------------------------------------------------------------------

T.Case("셀 안 목록을 세미콜론으로 나눈다", "F-018",
    (*) => T.ArrayEqual(CsvStore.SplitList("Common_1;Team_A;EmailTo1"),
        ["Common_1", "Team_A", "EmailTo1"]))

T.Case("손으로 쓴 쉼표도 받아준다", "F-018",
    (*) => T.ArrayEqual(CsvStore.SplitList("A, B ,C"), ["A", "B", "C"]))

T.Case("빈 토큰과 공백은 버린다", "F-018",
    (*) => T.ArrayEqual(CsvStore.SplitList("A;;  " . ";B;"), ["A", "B"]))

T.Case("빈 셀은 빈 배열", "F-018",
    (*) => T.Equal(CsvStore.SplitList("   ").Length, 0))

T.Case("JoinList는 세미콜론으로 합친다", "F-018",
    (*) => T.Equal(CsvStore.JoinList(["A", "B", "C"]), "A;B;C"))

; ------------------------------------------------------------------------------
; 9. 통합 — 실제 스키마 예시 파일
; ------------------------------------------------------------------------------

; 표에 그 열이 있는가
HasHeader(table, col) {
    for h in table.Headers {
        if (StrLower(h) = StrLower(col))
            return true
    }
    return false
}

CaseSchemaLevels() {
    r := CsvStore.ReadTable(SchemaDir . "\menuLevel_current.tsv")
    T.Equal(r.Delimiter, "`t")
    T.Equal(r.Rows.Length, 3, "결재 단계는 3행이어야 합니다")
    T.Equal(r.Rows[2]["level_name"], "MenuGroup2")

    ; ★ DEC-10: 단계 표는 이름만 담는다. 규칙 열이 다시 생기면 상속이 돌아온다.
    for col in ["to_groups", "add_cc_groups", "body_id"] {
        T.False(HasHeader(r, col),
            "단계 표에 규칙 열이 다시 생겼습니다: " . col)
    }
}
T.Case("예시 menuLevel_current.tsv 를 읽는다", "F-019", CaseSchemaLevels)

CaseSchemaMenus() {
    r := CsvStore.ReadTable(SchemaDir . "\menus_current.tsv")
    T.Equal(r.Rows.Length, 90,
        "(담당자 25 + 구분선 1 + 도구 구분선 1 + 도구 3) x 3단계 = 90행")

    ; ★ DEC-10: 한 행이 자기 seq / 받는 사람 / 본문을 전부 적는다.
    for col in ["seq", "to_groups", "cc_groups", "body_id", "action"] {
        T.True(HasHeader(r, col), "menus_current.tsv 에 " . col . " 열이 없습니다")
    }

    ; DEC-02 (전체 통일): 2번 누름의 모든 전달 행이 Approver 1 을 참조한다.
    ; 1.0.1 의 10 대 15 사고는 이게 행마다 갈렸기 때문에 생겼다.
    seq2Forward := 0
    seq2WithTl := 0
    seq1WithApprover1InTo := 0
    for row in r.Rows {
        act := Trim(row["action"])
        isSep := (row["level1"] = "[sep]" || row["level2"] = "[sep]")
        if (!isSep && row["seq"] = "2" && (act = "" || act = "forward")) {
            seq2Forward++
            for g in CsvStore.SplitList(row["cc_groups"]) {
                if (g = "EmailTo1") {
                    seq2WithTl++
                    break
                }
            }
        }
        if (row["seq"] = "1" && row["to_groups"] = "EmailTo1")
            seq1WithApprover1InTo++
    }
    T.True(seq2Forward > 0, "2번 누름의 전달 행을 찾지 못했습니다")
    T.Equal(seq2WithTl, seq2Forward,
        "2번 누름의 전달 행 중 Approver 1 참조가 빠진 행이 있습니다 (DEC-02)")
    T.True(seq1WithApprover1InTo > 0, "1번 누름은 Approver 1 이 받는 사람이어야 합니다")
}
T.Case("예시 menus_current.tsv 를 읽는다", "F-019", CaseSchemaMenus)

CaseSchemaGroupsNormalized() {
    r := CsvStore.ReadTable(SchemaDir . "\emailGroup_current.tsv")
    T.True(r.Rows.Length > 0)
    for row in r.Rows {
        T.Equal(CsvStore.SplitList(row["email"]).Length, 1,
            "한 셀에 이메일이 여러 개 있습니다: " . row["email"])
    }
}
T.Case("예시 emailGroup_current.tsv 는 1행 1이메일이다", "F-019", CaseSchemaGroupsNormalized)

CaseSchemaBodies() {
    r := CsvStore.ReadTable(SchemaDir . "\bodies_current.tsv")
    T.Equal(r.Rows.Length, 2)
    T.Equal(r.Rows[1]["body_id"], "BODY1")
}
T.Case("예시 bodies_current.tsv 를 읽는다", "F-019", CaseSchemaBodies)

; 설정 형식은 .tsv 하나지만, **구분자 자동 판별**은 여전히 필요하다.
; 엑셀이 저장해 준 파일을 다시 읽거나, 사람이 손으로 만든 표를 읽을 때 쓴다.
CaseCommaDelimiterIsStillDetected() {
    dir := T.TempDir()
    path := dir . "\comma.csv"
    CsvStore.WriteTextAtomic(path,
        "Group,Email,Name`r`nEmailTo1,approver1@corp.example,Team Lead`r`n")

    r := CsvStore.ReadTable(path)
    T.Equal(r.Delimiter, ",", "쉼표를 구분자로 알아보지 못했습니다")
    T.Equal(r.Rows.Length, 1)
    T.True(r.Rows[1].Has("Group"), "Group 열을 찾지 못했습니다")
    T.Equal(r.Rows[1]["Email"], "approver1@corp.example")
}
T.Case("쉼표로 나눈 표도 읽을 수 있다", "F-019", CaseCommaDelimiterIsStillDetected)

; ==============================================================================
; 헤더 가운데가 비면 막는다 (CSV-20)
;
; ★★ 검수에서 나온 조용한 손실이다. 아래 자료는 **열 번호로** 읽으므로
;    (headers[2] = fields[2]), 헤더 2번 칸만 비면 headers 가 [A, C] 가 되고
;    모든 줄의 2번 값이 C 열로 들어간다. 엑셀에서 열 제목 한 칸을 지우면
;    **수신자 그룹이 다른 그룹으로 조용히 바뀐다** - 오류도 경고도 없이.
;    전에는 빈 헤더 칸을 `continue` 로 넘겼다.
; ==============================================================================

CaseEmptyHeaderInTheMiddleIsRefused() {
    T.Throws(() => CsvStore.ParseTable("a`t`tc`r`n1`t2`t3`r`n"), "비어 있습니다",
        "★ 헤더 가운데가 비었는데 그냥 읽었습니다. 자료가 한 칸씩 밀립니다")
}
T.Case("★ 헤더 가운데가 비면 읽지 않는다", "CSV-20",
    CaseEmptyHeaderInTheMiddleIsRefused)

CaseEmptyHeaderMessageSaysWhatToDo() {
    msg := ""
    try CsvStore.ParseTable("a`t`tc`r`n1`t2`t3`r`n")
    catch as err
        msg := err.Message
    T.Contains(msg, "밀려", "무슨 일이 생기는지 말하지 않습니다")
    T.Contains(msg, "열 이름", "무엇을 해야 하는지 말하지 않습니다")
}
T.Case("빈 헤더 오류가 무엇을 해야 하는지 말한다", "CSV-20",
    CaseEmptyHeaderMessageSaysWhatToDo)

CaseTrailingEmptyHeadersAreFine() {
    ; ★ 맨 뒤의 빈 칸은 막지 않는다. 엑셀이 줄 끝에 탭을 붙여 저장하는 일이
    ;   흔하고, 뒤쪽 빈 칸은 자료를 밀지 않는다. 여기서 막으면 평범한
    ;   엑셀 저장본을 전부 거부한다.
    res := CsvStore.ParseTable("a`tb`t`t`r`n1`t2`r`n")
    T.ArrayEqual(res.Headers, ["a", "b"], "뒤쪽 빈 칸을 열로 셌습니다")
    T.Equal(res.Rows.Length, 1)
    T.Equal(res.Rows[1]["a"], "1")
    T.Equal(res.Rows[1]["b"], "2")
}
T.Case("줄 끝의 빈 칸은 그냥 넘어간다", "CSV-20", CaseTrailingEmptyHeadersAreFine)

; ------------------------------------------------------------------------------
; CSV-21. 인코딩 거부 문구가 **할 수 있는 일만** 시킨다
;
; ★ 전에는 마지막 줄이 "설정 화면에서 인코딩을 명시적으로 선택해 가져오세요" 였다.
;   그런 화면이 없다. EncodingCandidates 로 후보를 보여주고 읽기를 멈추는 것까지만
;   구현돼 있어서, 이 글을 읽은 사람은 없는 기능을 찾아 설정 화면을 뒤지게 된다.
;   그리고 이 글이 뜨는 날은 주소록을 못 읽는 날이다 - 가장 헤매면 안 되는 날이다.
;
; ★ 문구를 순수 함수로 꺼낸 이유가 이것이다. 파일을 만들지 않고 글 자체를 본다.
; ------------------------------------------------------------------------------

CaseRefusalDoesNotSendPeopleToAScreenThatDoesNotExist() {
    msg := CsvStore.EncodingRefusalText("C:\설정\emailGroup_current.tsv")
    T.False(InStr(msg, "설정 화면") > 0,
        "★ 없는 화면으로 보냅니다. 인코딩을 고르는 UI 는 구현돼 있지 않습니다")
    T.False(InStr(msg, "선택해 가져오") > 0,
        "★ 없는 기능(인코딩 골라 가져오기)을 시킵니다")
}
T.Case("인코딩 거부가 없는 화면으로 보내지 않는다", "CSV-21",
    CaseRefusalDoesNotSendPeopleToAScreenThatDoesNotExist)

CaseRefusalNamesTwoThingsYouCanActuallyDo() {
    msg := CsvStore.EncodingRefusalText("C:\설정\emailGroup_current.tsv")
    T.Contains(msg, "CSV UTF-8", "엑셀에서 다시 저장하는 길을 말하지 않습니다")
    T.Contains(msg, "presets\_snapshots", "되돌릴 자리를 말하지 않습니다")
    T.Contains(msg, "emailGroup_current.tsv", "어느 파일인지 말하지 않습니다")
    T.Contains(msg, "그대로입니다", "아무것도 바꾸지 않았다는 사실을 말하지 않습니다")
}
T.Case("인코딩 거부가 실제로 할 수 있는 두 가지를 적는다", "CSV-21",
    CaseRefusalNamesTwoThingsYouCanActuallyDo)

; ★★ 1번 길에는 **함정이 하나 더** 있다. 엑셀의 [CSV UTF-8] 은 이름 끝을 .csv 로
;    바꿔 저장한다. 그런데 설정 폴더의 .csv 는 이 판에서 읽는 이가 없고(표식은
;    *_current.tsv 네 장이다), 네 장이 다 있으면 AppPaths.LeftoverLegacyFiles 가
;    그 .csv 를 **치울 파일로** 집어 온다.
;
;    즉 이 글을 그대로 따른 사람은 "고쳤는데 아무 일도 안 일어나고, 앱이 그 파일을
;    지우겠다고 묻는" 자리에 간다. 가장 헤매면 안 되는 날에. 그래서 **이름을 되돌리라는
;    말이 이 글에 반드시 있어야 한다.**
CaseRefusalWarnsAboutTheExtensionExcelChanges() {
    msg := CsvStore.EncodingRefusalText("C:\설정\emailGroup_current.tsv")
    T.Contains(msg, ".tsv 로 바꿔",
        "★ 엑셀이 .csv 로 바꾼 이름을 되돌리라고 말하지 않습니다")
    T.Contains(msg, ".csv 는 앱이 읽지 않습니다",
        "★ .csv 로 두면 고쳐도 아무 일도 안 일어난다는 것을 말하지 않습니다")
}
T.Case("★ 인코딩 거부가 확장자 함정을 말한다", "CSV-21",
    CaseRefusalWarnsAboutTheExtensionExcelChanges)

CaseRefusalShowsTheCandidatePreviews() {
    msg := CsvStore.EncodingRefusalText("x.tsv",
        [{ CodePage: 1250, Preview: "zażółć" }, { CodePage: 949, Preview: "가나다" }])
    T.Contains(msg, "CP1250", "후보 코드페이지를 보여주지 않습니다")
    T.Contains(msg, "zażółć", "후보로 읽은 미리보기를 보여주지 않습니다")
    T.Contains(msg, "CP949")
    T.Contains(msg, "가나다")
}
T.Case("인코딩 거부가 후보 미리보기를 보여준다", "CSV-21",
    CaseRefusalShowsTheCandidatePreviews)

CaseReadTextActuallyUsesThatText() {
    ; ★ 문구만 고치고 ReadText 가 옛 글을 들고 있으면 아무 소용이 없다.
    ;   실제로 읽기를 막는 경로를 타고 와서 같은 글이 나오는지 본다.
    path := T.TempDir() . "\broken.tsv"
    ; BOM 없이 cp1250 바이트를 직접 쓴다. 0xB9 는 UTF-8 선두가 될 수 없는 바이트다.
    f := FileOpen(path, "w", "UTF-8-RAW")
    for b in [0x67, 0x72, 0x75, 0x70, 0x61, 0x09, 0xB9, 0xEC, 0x0D, 0x0A]
        f.WriteUChar(b)
    f.Close()

    msg := ""
    try CsvStore.ReadText(path)
    catch as err
        msg := err.Message
    T.Contains(msg, "CSV UTF-8", "★ ReadText 가 옛 문구를 들고 있습니다")
    T.False(InStr(msg, "설정 화면") > 0, "★ ReadText 가 없는 화면으로 보냅니다")
    T.Contains(msg, "broken.tsv", "어느 파일인지 말하지 않습니다")
}
T.Case("읽기를 막는 경로가 그 문구를 쓴다", "CSV-21", CaseReadTextActuallyUsesThatText)

; ★★ 덮어쓰지 않는 이동: 목적지에 같은 이름의 파일이든 **폴더**든 있으면 실패하고 아무것도 바꾸지 않는다.
;   (AutoHotkey 의 FileMove 는 폴더가 있으면 그 안으로 옮기고 성공이라고 한다.)
CaseMoveNoReplaceRefusesFilesAndFolders() {
    d := T.TempDir()
    src := d . "\src.txt"
    FileAppend("fresh", src)
    ; 같은 이름의 폴더
    DirCreate(d . "\dst")
    T.False(CsvStore.MoveNoReplace(src, d . "\dst"), "★★ 같은 이름의 폴더가 있는데 옮겼습니다")
    T.True(FileExist(src) != "", "실패했는데 원본이 사라졌습니다")
    T.Equal(FileExist(d . "\dst\src.txt"), "", "★★ 폴더 안으로 옮겼습니다")
    ; 같은 이름의 파일
    FileAppend("old", d . "\file.txt")
    T.False(CsvStore.MoveNoReplace(src, d . "\file.txt"))
    T.Equal(FileRead(d . "\file.txt"), "old", "★★ 있던 파일을 덮어썼습니다")
    ; 없으면 옮긴다
    T.True(CsvStore.MoveNoReplace(src, d . "\free.txt"))
    T.Equal(FileRead(d . "\free.txt"), "fresh")
    T.Equal(FileExist(src), "")
    ; CreateTextIfAbsent 도 같은 이름의 폴더가 있으면 만들지 않고 false (임시 파일을 남기지 않는다)
    T.False(CsvStore.CreateTextIfAbsent(d . "\dst", "text"))
    T.True(DirExist(d . "\dst") != "")
    n := 0
    loop files d . "\*.tmp*", "FR"
        n++
    T.Equal(n, 0, "임시 파일이 남았습니다")
}
T.Case("★★ 덮어쓰지 않는 이동은 같은 이름의 파일 · 폴더가 있으면 실패한다", "CSV-22", CaseMoveNoReplaceRefusesFilesAndFolders)

ExitApp T.Summary()
