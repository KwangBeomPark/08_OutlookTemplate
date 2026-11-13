#Requires AutoHotkey v2.0

; ==============================================================================
; src/domain/TabProbe.ahk
; L1 순수 도메인: "내 Outlook 에서 Tab 이 몇 칸 밀리는가" 를 사람이 확인하게 한다.
;
; 왜 이것이 필요한가 (F-1b)
; ---------------------------------------------------------------------------
; New Outlook 작성 창의 칸 순서는 받는 사람 -> 참조 -> (숨은 참조) -> 제목 -> 본문 이다.
; **숨은 참조(Bcc) 칸을 펼쳐 둔 환경에서는 칸이 하나 더 있어** Tab 이 한 칸 밀린다.
; 그러면 본문이 제목 칸에 들어가고, 제목에 본문이 들어간 초안이 만들어진다.
;
; 이건 설정값으로 보정할 수 있지만(BccVisibleExtraTab), 자기 환경이 몇 칸인지
; 사람이 알 방법이 없었다. 숫자를 직접 바꿔 보며 맞히게 하는 것은 설정이 아니라 도박이다.
;
; 그래서 **표식을 넣은 초안을 한 번 만들고, 어디에 들어갔는지 눈으로 보고 고르게** 한다.
; 고른 답에서 설정값이 나온다. 이 파일은 그 표식과 답 -> 설정값 변환만 담는다.
;
; 안전
;   - 표식 주소의 도메인은 `.invalid` 다. RFC 2606 이 영구 예약한 TLD 로, 실수로
;     보내더라도 도달할 수 있는 사람이 없다. 실무 주소를 쓰지 않는다
;   - 초안까지만 만든다. 발송 키는 WindowDriver 가 막는다 (INV-01)
;   - 이 파일은 키를 보내지 않는다. 초안 내용만 만들어 주고 실행은 L2 가 한다
;
; 계약: #Include 하지 않는다. 파일 · GUI · OS 를 부르지 않는다
; 쓰는 쪽: src/ui/SettingsWindow.ahk (설정 탭의 [Tab 이동 테스트])
; ==============================================================================

class TabProbe {
    ; 표식. 초안에서 눈으로 찾기 쉽고, 서로 혼동되지 않아야 한다.
    static ToMarker := "tab-test-TO@probe.invalid"
    static CcMarker := "tab-test-CC@probe.invalid"

    ; 본문 표식은 길어도 된다. 어디 들어갔는지가 이 테스트의 답이다.
    static BodyMarker := "[본문 표식] 이 글이 본문 칸에 있으면 Tab 횟수가 맞습니다."

    ; 설정값의 한계. SettingsStore 의 BccVisibleExtraTab 과 같아야 한다.
    static MinExtra := 0
    static MaxExtra := 2

    ; 사용자가 고르는 답. 순서가 화면의 버튼 순서다.
    ;
    ; ★★ Delta = **지금 설정에 더할 칸 수**다. 절댓값이 아니다.
    ;
    ;    표식 초안은 **지금 설정을 적용해서** 만들어졌다. 그러니 답은 "몇 칸이
    ;    맞는가" 가 아니라 "지금 설정이 몇 칸 모자랐는가" 다.
    ;
    ;    전에는 이 값이 절댓값이었다. 그래서 추가 Tab 을 1로 맞춰 둔 사람이
    ;    테스트를 다시 돌려 "본문 칸에 들어갔습니다 (정상)" 을 고르면, 맞게
    ;    맞춰 둔 1을 **0으로 되돌리자고 제안했다.** 그 제안을 받으면 다음부터
    ;    제목 칸에 본문이 들어간다. 확인하려고 돌린 테스트가 설정을 깨뜨렸다.
    ;
    ;    칸 순서는 받는 사람 -> 참조 -> (숨은 참조) -> 제목 -> 본문 이다.
    ;    본문에 들어갔으면 맞다 (+0). 제목에 들어갔으면 한 칸 모자랐다 (+1).
    ;    숨은 참조에 들어갔으면 두 칸 모자랐다 (+2).
    static Answers := [
        { Id: "body", Label: "본문 칸에 들어갔습니다 (정상)", Delta: 0 },
        { Id: "subject", Label: "제목 칸에 들어갔습니다", Delta: 1 },
        { Id: "bcc", Label: "숨은 참조(Bcc) 칸에 들어갔습니다", Delta: 2 }
    ]

    static AnswerIds() {
        out := []
        for a in TabProbe.Answers
            out.Push(a.Id)
        return out
    }

    static AnswerLabels() {
        out := []
        for a in TabProbe.Answers
            out.Push(a.Label)
        return out
    }

    static Answer(id) {
        want := Trim(id)
        for a in TabProbe.Answers {
            if (StrCompare(a.Id, want, false) = 0)
                return a
        }
        return ""
    }

    ; 답 -> 지금 설정에 더할 칸 수. 모르는 답이면 -1.
    static DeltaFor(id) {
        a := TabProbe.Answer(id)
        return IsObject(a) ? a.Delta : -1
    }

    ; 답 + 지금 설정 -> 새 BccVisibleExtraTab 값. 모르는 답이면 -1
    ; (호출자가 아무것도 바꾸지 않는다).
    ;
    ; ★ 설정값의 한계를 넘지 않게 자른다. 설정 범위를 넘겨 쓰면 SettingsStore 가
    ;   거부하고 사람은 영문을 모른다.
    ;
    ; ★★ **자른 것을 "맞다" 고 말해서는 안 된다.** 추가 Tab 이 이미 2인데
    ;    "제목 칸에 들어갔습니다" 가 나오면 필요한 값은 3이지만 한도가 2다.
    ;    자르면 지금 값과 같아지고, 그러면 전에는 "추가 Tab 2칸이 맞습니다.
    ;    바꿀 것이 없습니다" 라고 말하고 끝냈다 - 아직 틀려 있는데 맞다고 한 것이다.
    ;    그것은 Bcc 때문이 아니라 CcToBodyTabs 자체가 틀린 것이므로, 그렇게 말해야
    ;    한다. 한도를 넘었는지는 OverLimit() 가 답한다.
    static NewExtraTabs(id, currentExtra) {
        d := TabProbe.DeltaFor(id)
        if (d < 0)
            return -1
        want := TabProbe.CurrentOf(currentExtra) + d
        if (want > TabProbe.MaxExtra)
            want := TabProbe.MaxExtra
        if (want < TabProbe.MinExtra)
            want := TabProbe.MinExtra
        return want
    }

    ; 이 설정만으로는 보정할 수 없는가. (필요한 값이 한도를 넘었나)
    static OverLimit(id, currentExtra) {
        d := TabProbe.DeltaFor(id)
        if (d <= 0)
            return false
        return (TabProbe.CurrentOf(currentExtra) + d) > TabProbe.MaxExtra
    }

    ; 지금 설정값을 숫자로. 못 읽으면 0 - 이 테스트가 설정 읽기에서 멈추면 안 된다.
    static CurrentOf(currentExtra) {
        cur := 0
        try cur := Integer(currentExtra)
        if (cur < TabProbe.MinExtra)
            cur := TabProbe.MinExtra
        return cur
    }

    ; 고친 결과를 사람 말로. 바뀌는 것이 없으면 그렇다고 말한다.
    static Explain(id, currentExtra) {
        want := TabProbe.NewExtraTabs(id, currentExtra)
        if (want < 0)
            return "답을 알아듣지 못했습니다. 아무것도 바꾸지 않았습니다."
        cur := TabProbe.CurrentOf(currentExtra)

        ; 한도를 넘은 경우를 **먼저** 말한다. 자른 값이 지금 값과 같아져서
        ; "맞습니다" 로 끝나는 길을 막는다.
        if TabProbe.OverLimit(id, currentExtra) {
            need := cur + TabProbe.DeltaFor(id)
            msg := "추가 Tab 이 " . need . "칸 필요한데 이 설정은 "
                . TabProbe.MaxExtra . "칸까지만 받습니다." . "`n`n"
                . "이것은 Bcc 칸 때문이 아니라 [Cc에서 본문까지 Tab 횟수]"
                . "(CcToBodyTabs) 가 이 Outlook 과 맞지 않다는 뜻입니다."
                . " 그 값을 " . (need - TabProbe.MaxExtra) . "칸 늘리고 다시 시험해 보세요."
            return (want = cur)
                ? msg . "`n`n추가 Tab 은 그대로 둡니다."
                : msg . "`n`n우선 추가 Tab 을 " . cur . "칸에서 " . want . "칸으로 바꿉니다."
        }

        if (want = cur) {
            return (cur = 0)
                ? "지금 설정이 맞습니다. 바꿀 것이 없습니다."
                : "추가 Tab " . cur . "칸이 맞습니다. 바꿀 것이 없습니다."
        }
        return "추가 Tab 을 " . cur . "칸에서 " . want . "칸으로 바꿉니다."
    }

    ; --------------------------------------------------------------------------
    ; 표식 초안. 실행 경로가 쓰는 것과 **같은 ComposeDraft** 다.
    ; 그래서 이 테스트가 통과하면 실제 전달도 같은 칸에 들어간다.
    ;
    ; 본문은 HTML 과 평문을 모두 채운다. 환경에 따라 어느 쪽이 쓰일지 모르고,
    ; 둘 중 하나만 채우면 "본문이 비었다" 로 보일 수 있다.
    ; --------------------------------------------------------------------------
    static Draft() {
        d := ComposeDraft()
        d.To := [TabProbe.ToMarker]
        d.Cc := [TabProbe.CcMarker]
        d.HtmlBody := "<p>" . TabProbe.BodyMarker . "</p>"
        d.PlainBody := TabProbe.BodyMarker
        d.BodyId := ""
        d.BodyFileName := ""
        d.LevelName := "Tab 이동 테스트"
        d.MenuPath := "설정 > Tab 이동 테스트"
        return d
    }

    ; 버튼을 누르기 전에 보여줄 안내. 무엇이 일어나는지 먼저 말한다.
    static BeforeText() {
        return "지금 열려 있는 Outlook 메일에서 전달 초안을 하나 만들고,"
            . " 각 칸에 찾기 쉬운 표식을 넣습니다.`n`n"
            . "  받는 사람  " . TabProbe.ToMarker . "`n"
            . "  참조        " . TabProbe.CcMarker . "`n"
            . "  본문        " . TabProbe.BodyMarker . "`n`n"
            . "표식 주소의 도메인(.invalid)은 영구 예약된 것이라 실수로 보내도 받는 사람이 없습니다."
            . " 이 프로그램은 메일을 보내지 않습니다 — 초안까지만 만듭니다.`n`n"
            . "준비할 것`n"
            . "  1. Outlook 에서 전달할 메일 하나를 **선택**해 두세요 (아무 메일이어도 됩니다)`n"
            . "  2. 확인을 누르면 3초 뒤에 시작합니다. 그 사이에 Outlook 창을 클릭하세요`n"
            . "  3. 초안이 만들어지면 **표식이 어느 칸에 들어갔는지** 보고 알려주세요`n`n"
            . "끝나면 그 초안은 저장하지 않고 닫으시면 됩니다."
    }

    ; 초안을 만든 뒤 물어볼 질문.
    static QuestionText() {
        return "초안을 만들었습니다. Outlook 창을 보세요.`n`n"
            . "`"" . TabProbe.BodyMarker . "`"`n`n"
            . "이 글이 **어느 칸에** 들어갔습니까?`n`n"
            . "(받는 사람과 참조는 맞게 들어갔다고 보고 묻는 질문입니다."
            . " 그 둘부터 어긋났으면 [취소] 를 누르고 알려주세요)"
    }
}
