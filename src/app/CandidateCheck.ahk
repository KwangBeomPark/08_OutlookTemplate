#Requires AutoHotkey v2.0

; ==============================================================================
; app/CandidateCheck.ahk - 들여놓기 전에 "이 설정을 쓸 수 있는가" 를 본다
;
; 계층: L2 응용. 디스크는 **본문 파일이 있는지 보는 것**만 한다. 쓰지 않는다.
;
; ==============================================================================
; 왜 떼어냈나
; ==============================================================================
;
; 이 검사는 `SettingsWindow.PresetRefusal` 안에 있었다. 그래서 **설정 창을 지나는
; 길만** 검사를 받았다. 통합문서 읽어오기는 그 길을 타니 괜찮았는데,
; **스냅샷 되돌리기는 타지 않았다** - 표 네 장의 파일 이름만 보고 들여놓았다.
; 망가진 표 네 장이 그대로 발행될 수 있었다. 검토에서 짚은 자리다.
;
; 이제 두 길이 같은 검사를 지난다. 검사가 두 군데 있으면 반드시 어긋난다.
;
; ==============================================================================
; 그리고 **안 쓰는 메서드에만 있던 규칙**을 여기로 옮겼다
; ==============================================================================
;
; 옛 `EditSession.RenameGroup` 은 그룹 ID 에 세미콜론·탭을 막고 이메일 모양도 막았다.
; 옛 `EditSession.AddBody` 는 본문 ID `NONE` 을 예약어로 막았다.
;
; 그런데 설정 창의 편집 기능이 사라지면서 **그 메서드들을 아무도 부르지 않게 됐고, 지금은 지워졌다.**
; 통합문서 경로는 행을 하이드레이트하고 `Catalog.Validate()` 를 부를 뿐이고,
; 그 검증에는 이 규칙들이 없다. 즉 통합문서에 주소 모양의 글자를 그룹 ID 로 적거나
; `NONE` 을 본문 ID 로 적으면 **그대로 들어갔다.**
;
; 시험 83개가 그 규칙을 지키고 있었지만, 지키는 대상이 **아무도 지나지 않는 입구**
; 였다. 규칙이 사는 곳을 옮긴다.
; ==============================================================================

class CandidateCheck {
    ; 들여놓을 수 없으면 사람이 읽을 이유, 쓸 수 있으면 "".
    ;
    ; parts     : {Levels, Menus, Groups, Bodies}
    ; willExist : 이 작업이 끝나면 **생겨 있을** 설정 폴더 기준 상대 경로들.
    ;
    ; ★ 되돌리기가 이것을 쓴다. 스냅샷이 가져다 놓을 본문은 지금 폴더에 없을 수
    ;   있는데, 그것을 "없다" 로 읽으면 멀쩡한 복원을 막는다. 반대로 지금 폴더만
    ;   보고 통과시키면, 복원이 끝난 뒤의 모습이 아니라 **지금 모습**을 검사하는
    ;   꼴이 된다. 끝난 뒤의 모습으로 봐야 한다.
    ; useLang: 화면 언어(Lang). 안 주면 한국어다.
    ; liveParts: 쓰던 설정 ({Groups ...}) - 읽어오기는 지금 돌고 있는 설정, 되돌리기는 그 백업 자신. 주면 그 설정에 **이미 있는** 주소 모양 그룹 이름은
    ;   거절하지 않는다 (검증이 경고로 알린다). 안 주면 주소 모양 그룹 이름은 모두 거절한다.
    static Check(dataDir, parts, willExist := "", useLang := 0, liveParts := "") {
        refusal := this.Refusal(dataDir, parts, willExist, useLang, liveParts, &warnings)
        return { Refusal: refusal, Warnings: warnings }
    }

    static Refusal(dataDir, parts, willExist := "", useLang := 0, liveParts := "", &warnings := "") {
        warnings := []
        ui := IsObject(useLang) ? useLang : Lang("ko")
        if !IsObject(parts)
            return ui.Tr("data.candNone")

        ; 1) 도메인 규칙. 참조 검사보다 **먼저** 본다 - 이름 자체가 잘못됐으면
        ;    참조가 맞아도 쓸 수 없다.
        problem := CandidateCheck.NamingProblem(parts, ui, liveParts)
        if (problem != "")
            return problem

        ; 2) 표끼리 참조가 맞는가. menus 가 emailGroup 의 group_id 와 bodies 의
        ;    body_id 를 가리키므로, 한 장만 바뀌어도 끊어질 수 있다.
        res := ""
        try {
            cat := Catalog(parts.Levels, parts.Menus, parts.Groups, parts.Bodies)
            res := cat.Validate(ui)
            warnings := res.Warnings
        } catch as err {
            ; ★ 검증이 **터지는 것**도 "쓸 수 없다" 다. 값이 그 칸에 맞지 않으면
            ;   (enabled 에 글자가 들어간 경우 ParseBool 이 던진다) 여기로 온다.
            ;   삼키면 쓸 수 없는 설정이 그대로 들어간다.
            return ui.Tr("data.candCheckStuck", ui.ErrText(err))
        }
        if (!res.IsValid)
            return ui.Tr("data.candRefs", res.Report(ui))

        ; 3) 본문 HTML 이 실제로 있는가. 이것을 안 보면 들여놓기까지 조용히 지나가고
        ;    단축키를 처음 누를 때 실패한다 (Wiring 이 그때 던진다).
        missing := CandidateCheck.MissingBodyFiles(dataDir, parts.Bodies, willExist)
        if (missing.Length > 0) {
            body := ui.Tr("data.candNoBody")
            for m in missing
                body .= "    " . m.BodyId . "   ->   " . m.FileName . "`n"
            body .= ui.Tr("data.candNoBodyTail")
            return body
        }

        return ""
    }

    ; ------------------------------------------------------------------------------
    ; 도메인 규칙 - 옛 EditSession 의 편집 메서드에만 있던 것들
    ; ------------------------------------------------------------------------------
    ; ★ 주소 모양 그룹 이름 (`team@corp.example`): 돌고 있는 설정에 **이미 있는** 이름이면 거절하지 않는다.
    ;   손으로 고친 tsv 에만 있을 수 있는데, 그것을 막으면 그 그룹과 상관없는 읽어오기 · 그 백업 되돌리기가
    ;   모두 막힌다. 받는 사람 판정은 그룹 이름을 먼저 보므로(Catalog.ClassifyRecipientToken) 그 그룹으로
    ;   쓰인다 - 검증이 "이름을 바꾸는 것이 좋습니다" 경고를 낸다. **새로 생기는** 이름만 거절한다.
    ;   보이지 않는 글자가 든 이름도 1.5.0 은 받았으므로 같다 (이미 있으면 그대로, 새로 생기면 거절).
    static NamingProblem(parts, useLang := 0, liveParts := "") {
        ui := IsObject(useLang) ? useLang : Lang("ko")
        known := Map()
        known.CaseSense := "Off"
        if (IsObject(liveParts) && liveParts.HasProp("Groups") && liveParts.Groups is Array) {
            for row in liveParts.Groups
                known[Trim(String(row.GroupId))] := true
        }
        ; 그룹 ID
        if (parts.HasProp("Groups") && parts.Groups is Array) {
            for row in parts.Groups {
                gid := Trim(String(row.GroupId))
                if (gid = "")
                    continue
                ; 봐주는 것은 이 두 가지뿐이다. 세미콜론 · 쉼표 · 탭은 칸에서 이름이 쪼개지므로 쓰던 이름이어도 거절한다.
                code := ModelUtil.GroupIdProblemCode(gid)
                if (known.Has(gid) && (code = "data.gidEmail" || code = "data.gidHidden"))
                    continue
                p := ModelUtil.GroupIdProblem(gid, ui)
                if (p != "")
                    return ui.Tr("data.candGroupBad", ModelUtil.ShowHidden(gid), p)
            }
        }
        ; 본문 ID
        if (parts.HasProp("Bodies") && parts.Bodies is Array) {
            for row in parts.Bodies {
                bid := Trim(String(row.BodyId))
                if (bid = "")
                    continue
                p := CandidateCheck.BodyIdProblem(bid, ui)
                if (p != "")
                    return ui.Tr("data.candBodyBad", bid, p)
            }
        }
        return ""
    }

    ; 보이지 않는 글자가 든 주소가 **새로** 들어오면 사람이 읽을 이유, 아니면 "". 웹 · 메신저에서 복사한 주소에 붙어
    ; 오는데, 눈으로는 멀쩡한 주소와 구별되지 않는다 (2묶음 솔 9라운드).
    ; ★ 지금 설정에 이미 있는 주소는 막지 않는다 (검증이 경고한다) - 상관없는 읽어오기까지 막힌다.
    ; ★ **엑셀 읽어오기만** 부른다. 백업 되돌리기는 쓰던 설정으로 돌아가는 길이라 막지 않는다 (되돌린 뒤 경고가 나온다).
    static NewHiddenAddressProblem(parts, useLang := 0, liveParts := "") {
        ui := IsObject(useLang) ? useLang : Lang("ko")
        known := Map()
        known.CaseSense := "Off"
        for one in CandidateCheck._HiddenAddresses(liveParts)
            known[one.Addr] := true
        for one in CandidateCheck._HiddenAddresses(parts) {
            if !known.Has(one.Addr)
                return ui.Tr("data.candAddrHidden", RowMapper.Where(one.Row, ui), ModelUtil.ShowHidden(one.Addr))
        }
        return ""
    }

    ; 켜진 전달 줄이 쓰는 그룹이 고치기 전 설정(before)에는 주소가 있었는데 후보에서 하나도 안 남으면 사람이 읽을 이유, 아니면 "".
    ;   처음부터 주소가 없던 그룹은 막지 않는다 (메뉴를 먼저 짜고 주소는 나중에 넣는 흐름).
    ; ★ 앱에서 고쳐 적용할 때와 파일을 가져올 때 부른다. 백업 되돌리기는 쓰던 설정으로 돌아가는 길이라 확인 창이 "전달이 막힌다" 고만 말한다.
    static LostGroupProblem(parts, useLang := 0, before := "") {
        if (!IsObject(before) || !before.HasProp("Groups"))
            return ""
        ui := IsObject(useLang) ? useLang : Lang("ko")
        was := Catalog([], [], before.Groups, [])
        for one in Catalog(parts.Levels, parts.Menus, parts.Groups, parts.Bodies).PendingGroups() {
            if was.HasGroup(one.GroupId)
                return ui.Tr("data.candLostGroup", ModelUtil.ShowHidden(one.GroupId), one.Uses)
        }
        return ""
    }

    ; 쓰이는 주소: 켜진 그룹 줄의 주소 · 실행되는 전달 줄의 주소 칸 둘. 쓰이지 않는 줄(꺼짐 · 다른 동작)에 남은 값은
    ; 검사하지 않는다 (SPEC §5.4). 나중에 켜거나 전달로 바꾸면 그때 "새로 들어온 주소" 로 걸린다.
    static _HiddenAddresses(parts) {
        out := []
        if !IsObject(parts)
            return out
        add(text, row) {
            for t in ModelUtil.SplitTokens(text) {
                if (ModelUtil.HasHidden(t) && ModelUtil.IsBareEmail(t))
                    out.Push({ Addr: t, Row: row })
            }
        }
        if (parts.HasProp("Groups") && parts.Groups is Array) {
            for row in parts.Groups {
                if row.IsEnabled
                    add(row.Email, row)
            }
        }
        if (parts.HasProp("Menus") && parts.Menus is Array) {
            for row in parts.Menus {
                if !Catalog.SendsMail(row)
                    continue
                add(row.ToEmails, row)
                add(row.CcEmails, row)
            }
        }
        return out
    }

    ; 그룹 이름 규칙은 L1 ModelUtil.GroupIdProblem 한 곳에 있다 (칸 판정도 같은 규칙을 쓴다).

    static BodyIdProblem(id, useLang := 0) {
        ui := IsObject(useLang) ? useLang : Lang("ko")
        bid := Trim(String(id))
        if (StrCompare(bid, "NONE", false) = 0)
            return ui.Tr("data.bidNone")
        return ""
    }

    ; 이 설정으로는 전달 기능이 시작되지 않는가 (앱은 검증 오류가 하나라도 있으면 단축키를 걸지 않는다 - StartEngine).
    ; 확인 창은 이것을 알아야 "지금 전달되는 메뉴" 를 틀리지 않게 말한다.
    static EngineStopped(parts) {
        if !IsObject(parts)
            return true
        try return !Catalog(parts.Levels, parts.Menus, parts.Groups, parts.Bodies).Validate().IsValid
        return true
    }

    ; ------------------------------------------------------------------------------
    ; 쓰이게 될 본문 중 HTML 파일이 없는 것. {BodyId, FileName} 배열.
    ;
    ; 꺼 둔 줄은 보지 않는다 - 쓰이지 않으므로 막을 이유가 없다.
    ; 자리 목록은 BodyTemplate 이 정한다. 규칙을 여기 또 적으면 어긋난다.
    ; ------------------------------------------------------------------------------
    static MissingBodyFiles(dataDir, bodies, willExist := "") {
        out := []
        base := RTrim(String(dataDir), " `t\/")
        if (base = "" || !IsObject(bodies))
            return out

        ; 이 작업이 끝나면 생겨 있을 것들. 대소문자를 가리지 않는다.
        planned := Map()
        if (willExist is Array) {
            for rel in willExist
                planned[BodyTemplate.PathKey(rel)] := true
        }

        for b in bodies {
            if !b.IsEnabled
                continue
            rel := Trim(String(b.FileName))
            if (rel = "")
                continue
            found := false
            for cand in BodyTemplate.PathCandidates(base, rel) {
                if CsvStore.IsRegularFile(cand) {      ; 폴더는 본문 파일이 아니다
                    found := true
                    break
                }
                ; 지금은 없지만 이 작업이 가져다 놓을 자리인가
                if planned.Has(BodyTemplate.PathKey(SubStr(cand, StrLen(base) + 2))) {
                    found := true
                    break
                }
            }
            if !found
                out.Push({ BodyId: b.BodyId, FileName: rel })
        }
        return out
    }

    ; 전달할 때 실제로 쓸 수 없는 본문: HTML 파일이 없거나(Unreadable: false) 있어도 읽을 수 없다(true).
    ; 배열 [{BodyId, FileName, Unreadable}].
    ;   overlay : 이 작업이 가져다 놓을 파일들. 설정 폴더 기준 상대 경로 -> 읽어 볼 파일의 절대 경로
    ;             ("" 면 새로 만들 빈 파일 - 읽을 수 있다). 지금 파일보다 먼저 본다 (덮어쓰므로).
    ; ★ BodyLoader 와 같은 자리 · 같은 읽기(CsvStore.ReadText)로 본다. "파일이 있다" 만 보면, 인코딩 때문에
    ;   읽기를 거절당할 본문을 쓰는 메뉴를 "이제 전달됩니다" 라고 알린다 (2묶음 솔 6라운드).
    static BodyFileProblems(dataDir, bodies, overlay := "") {
        out := []
        base := RTrim(String(dataDir), " `t\/")
        if (base = "" || !IsObject(bodies))
            return out
        put := Map()
        if (overlay is Map) {
            for rel, src in overlay
                put[BodyTemplate.PathKey(rel)] := src
        }
        for b in bodies {
            if !b.IsEnabled
                continue
            rel := Trim(String(b.FileName))
            if (rel = "")
                continue
            found := false, src := ""
            for cand in BodyTemplate.PathCandidates(base, rel) {
                sub := BodyTemplate.PathKey(SubStr(cand, StrLen(base) + 2))
                if put.Has(sub) {
                    found := true, src := put[sub]
                    break
                }
                if CsvStore.IsRegularFile(cand) {
                    found := true, src := cand
                    break
                }
            }
            if !found {
                out.Push({ BodyId: b.BodyId, FileName: rel, Unreadable: false })
                continue
            }
            if (src = "")
                continue
            try
                CsvStore.ReadText(src)
            catch
                out.Push({ BodyId: b.BodyId, FileName: rel, Unreadable: true })
        }
        return out
    }
}
