#Requires AutoHotkey v2.0

; ==============================================================================
; test_candidatecheck.ahk - app/CandidateCheck.ahk 검증
;
; ★★ 이 파일이 생긴 이유는 두 가지다.
;
;    1. 검사가 **설정 창 안**에 있어서, 그 창을 지나는 길만 검사를 받았다.
;       스냅샷 되돌리기는 지나지 않아 **망가진 표 네 장이 그대로 발행**될 수 있었다.
;       이제 두 길이 같은 검사를 지난다.
;
;    2. 도메인 규칙이 **아무도 부르지 않는 편집 메서드에만** 있었다.
;       `EditSession.RenameGroup` 이 그룹 ID 의 세미콜론·탭·이메일 모양을 막고,
;       `AddBody` 가 `NONE` 을 예약어로 막는데, 편집 기능이 사라지면서 그 메서드를
;       부르는 곳이 없어졌다. 통합문서 경로는 그 규칙을 지나치고 있었다.
;       시험 83개가 지키고 있었지만 **지키는 대상이 아무도 지나지 않는 입구**였다.
;
; 실행: AutoHotkey64.exe tests\test_candidatecheck.ahk
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\infra\CsvStore.ahk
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
#Include ..\src\app\CandidateCheck.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("CandidateCheck")

MakeDir() {
    d := T.TempDir() . "\UserSetting"
    DirCreate(d . "\bodies")
    ; 표준 픽스처가 쓰는 본문 파일을 만들어 둔다
    for name in ["body1.html", "body2.html"]
        FileAppend("<p>x</p>", d . "\bodies\" . name, "UTF-8")
    return d
}

; ==============================================================================
; 1. 멀쩡한 설정은 통과한다
; ==============================================================================

CaseGoodPartsPass() {
    T.Equal(CandidateCheck.Refusal(MakeDir(), Fx.StandardParts()), ""
        , "멀쩡한 설정을 막았습니다")
}
T.Case("멀쩡한 설정은 통과한다", "CC-01", CaseGoodPartsPass)

CaseNoPartsIsRefused() {
    T.True(CandidateCheck.Refusal(MakeDir(), "") != "", "빈 설정을 통과시켰습니다")
}
T.Case("설정이 없으면 거절한다", "CC-01", CaseNoPartsIsRefused)

; ==============================================================================
; 2. ★★ 도메인 규칙 - 옛 편집 메서드에만 있던 것
; ==============================================================================

; ★ 받는 사람 칸은 한 칸에 여러 값을 쌍반점으로 담는다. 그룹 ID 에 그 글자가
;   있으면 **나눌 때 두 개로 쪼개진다.**
CaseGroupIdCannotHoldSeparators() {
    T.True(CandidateCheck.GroupIdProblem("a;b") != "", "★ 세미콜론이 든 그룹 ID 를 받았습니다")
    T.True(CandidateCheck.GroupIdProblem("a,b") != "", "★ 쉼표가 든 그룹 ID 를 받았습니다")
    T.True(CandidateCheck.GroupIdProblem("a`tb") != "", "★ 탭이 든 그룹 ID 를 받았습니다")
    T.Equal(CandidateCheck.GroupIdProblem("EmailTo1"), "", "멀쩡한 ID 를 막았습니다")
    T.Contains(CandidateCheck.GroupIdProblem("a;b"), "여러 값을 나누", "왜 막는지 말하지 않습니다")
}
T.Case("★ 그룹 ID 에 구분자를 쓸 수 없다", "CC-02", CaseGroupIdCannotHoldSeparators)

; ★ 같은 칸에 그룹 이름과 실제 주소를 섞어 쓸 수 있으므로, ID 가 주소 모양이면
;   **어느 쪽인지 구별할 수 없다.**
CaseGroupIdCannotLookLikeEmail() {
    T.True(CandidateCheck.GroupIdProblem("a@corp.example") != ""
        , "★ 이메일 모양의 그룹 ID 를 받았습니다. 받는 사람 칸에서 주소와 구별되지 않습니다")
    T.Contains(CandidateCheck.GroupIdProblem("a@corp.example"), "구별")
}
T.Case("★ 그룹 ID 를 주소 모양으로 지을 수 없다", "CC-02", CaseGroupIdCannotLookLikeEmail)

CaseBodyIdNoneIsReserved() {
    T.True(CandidateCheck.BodyIdProblem("NONE") != "", "★ 예약어 NONE 을 본문 ID 로 받았습니다")
    T.True(CandidateCheck.BodyIdProblem("none") != "", "소문자도 같은 예약어입니다")
    T.Equal(CandidateCheck.BodyIdProblem("BODY1"), "", "멀쩡한 ID 를 막았습니다")
    T.Contains(CandidateCheck.BodyIdProblem("NONE"), "예약어", "왜 막는지 말하지 않습니다")
}
T.Case("★ 본문 ID NONE 은 예약어다", "CC-02", CaseBodyIdNoneIsReserved)

; ★★ 그리고 그 규칙이 **실제 검사 경로에서** 걸려야 한다. 규칙만 있고 아무도
;    부르지 않으면 없는 것과 같다 - 그게 이 파일이 생긴 이유다.
CaseNamingRulesAreWiredIntoRefusal() {
    d := MakeDir()

    p := Fx.StandardParts()
    p.Groups.Push(RowMapper.Hydrate(RecipientEntry, Map("group_id", "bad;id"
        , "email", "x@corp.example", "person_name", "", "note", "", "enabled", "1")
        , "emailGroup_current.tsv"))
    why := CandidateCheck.Refusal(d, p)
    T.True(why != "", "★★ 검사 경로가 그룹 ID 규칙을 지나치지 않습니다")
    T.Contains(why, "bad;id", "어느 ID 가 문제인지 말하지 않습니다")
    T.Contains(why, "emailGroup", "어느 시트인지 말하지 않습니다")

    p2 := Fx.StandardParts()
    p2.Bodies.Push(RowMapper.Hydrate(BodyTemplate, Map("body_id", "NONE"
        , "body_name", "x", "file_name", "body1.html", "description", "", "enabled", "1")
        , "bodies_current.tsv"))
    why2 := CandidateCheck.Refusal(d, p2)
    T.True(why2 != "", "★★ 검사 경로가 본문 ID 예약어를 지나치지 않습니다")
    T.Contains(why2, "bodies", "어느 시트인지 말하지 않습니다")
}
T.Case("★★ 이름 규칙이 실제 검사 경로에 걸려 있다", "CC-02", CaseNamingRulesAreWiredIntoRefusal)

; ==============================================================================
; 3. 참조와 본문 파일
; ==============================================================================

CaseBrokenReferenceIsRefused() {
    d := MakeDir()
    p := Fx.StandardParts()
    p.Menus.Push(Fx.Item("1", "Request A", "Item Z", "NoSuchGroup"))
    why := CandidateCheck.Refusal(d, p)
    T.True(why != "", "★ 참조가 끊어졌는데 통과시켰습니다")
    T.Contains(why, "NoSuchGroup", "어느 그룹이 없는지 말하지 않습니다")
}
T.Case("★ 끊어진 참조를 거절한다", "CC-03", CaseBrokenReferenceIsRefused)

CaseMissingBodyHtmlIsRefused() {
    d := MakeDir()
    FileDelete(d . "\bodies\body1.html")
    why := CandidateCheck.Refusal(d, Fx.StandardParts())
    T.True(why != "", "★ 본문 파일이 없는데 통과시켰습니다")
    T.Contains(why, "body1.html", "어느 파일이 없는지 말하지 않습니다")
    ; ★ 새 본문을 더하는 길을 알려 줘야 한다 - 막기만 하면 사람은 갇힌다
    T.Contains(why, "enabled 0", "새 본문을 더하는 길을 알려주지 않습니다")
}
T.Case("★ 없는 본문 HTML 을 거절하고 길을 알려준다", "CC-03", CaseMissingBodyHtmlIsRefused)

; ★★ 되돌리기는 **끝난 뒤의 모습**으로 봐야 한다.
;
;    스냅샷이 가져다 놓을 본문은 지금 폴더에 없을 수 있다. 그것을 "없다" 로 읽으면
;    멀쩡한 복원을 막는다.
CaseFilesThatWillExistCount() {
    d := MakeDir()
    FileDelete(d . "\bodies\body1.html")

    ; 지금은 없다 -> 막힌다
    T.True(CandidateCheck.Refusal(d, Fx.StandardParts()) != "", "전제가 깨졌습니다")

    ; 이 작업이 가져다 놓을 것이라고 알려 주면 -> 통과해야 한다
    T.Equal(CandidateCheck.Refusal(d, Fx.StandardParts(), ["bodies\body1.html"]), ""
        , "★★ 되돌리기가 가져다 놓을 본문을 '없다' 로 읽어 멀쩡한 복원을 막습니다")
}
T.Case("★★ 끝난 뒤 생길 파일을 셈에 넣는다", "CC-03", CaseFilesThatWillExistCount)

CaseDisabledBodiesAreNotRequired() {
    d := MakeDir()
    FileDelete(d . "\bodies\body1.html")
    p := Fx.StandardParts()
    for b in p.Bodies
        b.Enabled := "0"
    ; 꺼 둔 본문은 쓰이지 않으므로 막을 이유가 없다 (메뉴 참조는 따로 본다)
    T.Equal(CandidateCheck.MissingBodyFiles(d, p.Bodies).Length, 0
        , "꺼 둔 본문의 파일까지 요구합니다")
}
T.Case("꺼 둔 본문은 파일을 요구하지 않는다", "CC-03", CaseDisabledBodiesAreNotRequired)

; ==============================================================================
; 4. ★★ 검사가 터지는 것도 "쓸 수 없다" 다
; ==============================================================================

CaseValidationThrowIsARefusal() {
    d := MakeDir()
    p := Fx.StandardParts()
    ; enabled 칸에 참/거짓이 아닌 글자. 하이드레이트는 통과하고(글자니까)
    ; Catalog 를 지을 때 ParseBool 이 던진다.
    p.Menus[1].Enabled := "banana"

    why := ""
    try {
        why := CandidateCheck.Refusal(d, p)
    } catch as err {
        T.True(false, "★★ 검사가 던졌습니다. 잡아서 거절로 바꿔야 합니다: " . err.Message)
        return
    }
    T.True(why != ""
        , "★★ 검사가 터졌는데 '문제 없음' 으로 돌려줬습니다. 쓸 수 없는 설정이 들어갑니다")
    T.Contains(why, "enabled", "무엇이 문제인지 짚어 주지 않습니다")
}
T.Case("★★ 검사가 터지면 거절로 바꾼다", "CC-04", CaseValidationThrowIsARefusal)

ExitApp T.Summary()
