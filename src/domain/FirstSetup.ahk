#Requires AutoHotkey v2.0

; ==============================================================================
; src/domain/FirstSetup.ahk
; L1 순수 도메인: "아직 세팅하지 않음" 판정. 설계: docs/design/menu-editor.md §3.11 (D18 · D19)
;
; 새로 설치한 설정은 예시 한 줄로 시작한다 - 받는 사람이 주소 없는 그룹 하나라 앱은 서고 전달은 막힌다.
; 그 줄을 아직 아무도 고치지 않았는지를 여기서 답한다. 첫 세팅 창을 여는 조건 · 출처 기록을 지우는 조건 ·
; 주소를 넣으면 자리 표시 그룹을 함께 빼는 줄(MenuDraft.MarkSeedRow)이 모두 이 **하나의 비교**를 쓴다.
;
; 파일을 보지 않는다. 출처 기록(.ot-state\first-setup.tsv)과 본문 파일 상태는 부르는 쪽(L2)이 읽어 넘긴다.
; ==============================================================================

class FirstSetup {
    ; 예시 줄의 자리 표시 그룹. 그룹 표에는 없다 (그래서 "주소가 필요한 그룹" 이다).
    static GroupId := "FirstRecipient"

    ; parts    : { Levels, Menus, Groups, Bodies } - 꺼진 줄까지 든 저장소의 표 (Repository.Parts)
    ; badFiles : HTML 을 읽을 수 없는 본문 (CandidateCheck.BodyFileProblems)
    ; origin   : 앱이 예시로 채운 줄 { Seq, Level1, Level2 }. 없으면 "" - 옛 판에서 올라온 설정 · 팀 설정이다
    static Needed(parts, badFiles, origin) => IsObject(FirstSetup.Target(parts, badFiles, origin))

    ; 첫 세팅을 할 줄 { Seq, Level1, Level2, Index } (Index = parts.Menus 의 위치). 첫 세팅이 아니면 "".
    static Target(parts, badFiles, origin) {
        if !IsObject(origin)
            return ""
        ; 구분선이 아닌 켜진 줄이 예시 하나뿐이어야 한다. 동작은 가리지 않는다 - URL 열기 메뉴만 만든 사람도 세팅을
        ; 한 것이다. 2단이 비어 실행되지 않는 줄도 센다 - 만들다 만 것이지 손대지 않은 것이 아니다.
        at := 0
        for i, mrow in parts.Menus {
            if (!mrow.IsEnabled || mrow.IsSeparator)
                continue
            if at
                return ""
            at := i
        }
        if !at
            return ""
        mrow := parts.Menus[at]
        if (StrCompare(String(mrow.Seq), String(origin.Seq), false) != 0
            || StrCompare(Trim(mrow.Level1), Trim(origin.Level1), Catalog.MenuNameSense) != 0
            || StrCompare(Trim(mrow.Level2), Trim(origin.Level2), Catalog.MenuNameSense) != 0)
            return ""
        if (!mrow.IsForward || mrow.HasBody || Trim(mrow.ToEmails . mrow.CcGroups . mrow.CcEmails) != "")
            return ""
        groups := ModelUtil.SplitTokens(mrow.ToGroups)
        if (groups.Length != 1 || StrCompare(groups[1], FirstSetup.GroupId, false) != 0)
            return ""
        ; 켜진 누름 횟수의 줄이고, 전달이 막혀 있다 (그 그룹에 주소가 없다) - 전달 조건은 TableDiff 한 곳의 것
        sends := TableDiff.SendRows(parts, badFiles)
        if (sends.Length != 1 || sends[1].Sendable)
            return ""
        return { Seq: String(mrow.Seq), Level1: mrow.Level1, Level2: mrow.Level2, Index: at }
    }
}
