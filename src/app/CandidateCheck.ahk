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
    static Refusal(dataDir, parts, willExist := "") {
        if !IsObject(parts)
            return "들여놓을 설정이 없습니다."

        ; 1) 도메인 규칙. 참조 검사보다 **먼저** 본다 - 이름 자체가 잘못됐으면
        ;    참조가 맞아도 쓸 수 없다.
        problem := CandidateCheck.NamingProblem(parts)
        if (problem != "")
            return problem

        ; 2) 표끼리 참조가 맞는가. menus 가 emailGroup 의 group_id 와 bodies 의
        ;    body_id 를 가리키므로, 한 장만 바뀌어도 끊어질 수 있다.
        res := ""
        try {
            cat := Catalog(parts.Levels, parts.Menus, parts.Groups, parts.Bodies)
            res := cat.Validate()
        } catch as err {
            ; ★ 검증이 **터지는 것**도 "쓸 수 없다" 다. 값이 그 칸에 맞지 않으면
            ;   (enabled 에 글자가 들어간 경우 ParseBool 이 던진다) 여기로 온다.
            ;   삼키면 쓸 수 없는 설정이 그대로 들어간다.
            return "설정을 검사하다 막혔습니다. 들여놓지 않았습니다." . "`n`n"
                . err.Message . "`n`n"
                . "값이 그 칸에 맞지 않을 때 이렇게 됩니다 - 예를 들어 enabled 칸에"
                . " 0/1 이 아닌 글자가 들어간 경우입니다."
        }
        if (!res.IsValid) {
            return "표끼리 참조가 맞지 않아 들여놓지 않았습니다." . "`n`n"
                . res.Report() . "`n"
                . "----" . "`n"
                . "메뉴가 가리키는 그룹과 본문이 다른 시트에 있어야 합니다."
        }

        ; 3) 본문 HTML 이 실제로 있는가. 이것을 안 보면 들여놓기까지 조용히 지나가고
        ;    단축키를 처음 누를 때 실패한다 (Wiring 이 그때 던진다).
        missing := CandidateCheck.MissingBodyFiles(dataDir, parts.Bodies, willExist)
        if (missing.Length > 0) {
            body := "본문 HTML 파일이 없어 들여놓지 않았습니다." . "`n`n"
            for m in missing
                body .= "    " . m.BodyId . "   ->   " . m.FileName . "`n"
            body .= "`n" . "----" . "`n"
                . "둘 중 하나를 하시면 됩니다." . "`n"
                . "    1. 그 HTML 파일을 설정 폴더의 bodies 안에 넣으세요." . "`n"
                . "    2. bodies 시트의 file_name 을 가지고 있는 HTML 이름으로 고치세요." . "`n`n"
                . "지금 들여놓으면 단축키를 누를 때 본문을 찾지 못해 실패합니다." . "`n`n"
                . "★ 새 본문을 더하시는 길은 이렇습니다 - 먼저 그 줄을 enabled 0 으로"
                . " 두고 읽어오신 뒤, 설정 창의 [HTML 직접 수정] 으로 글을 만들고,"
                . " 그다음 통합문서에서 1 로 바꿔 다시 읽어오세요."
            return body
        }

        return ""
    }

    ; ------------------------------------------------------------------------------
    ; 도메인 규칙 - 옛 EditSession 의 편집 메서드에만 있던 것들
    ; ------------------------------------------------------------------------------
    static NamingProblem(parts) {
        ; 그룹 ID
        if (parts.HasProp("Groups") && parts.Groups is Array) {
            for row in parts.Groups {
                gid := Trim(String(row.GroupId))
                if (gid = "")
                    continue
                p := CandidateCheck.GroupIdProblem(gid)
                if (p != "")
                    return "emailGroup 시트의 그룹 ID 를 쓸 수 없습니다: " . gid . "`n`n" . p
            }
        }
        ; 본문 ID
        if (parts.HasProp("Bodies") && parts.Bodies is Array) {
            for row in parts.Bodies {
                bid := Trim(String(row.BodyId))
                if (bid = "")
                    continue
                p := CandidateCheck.BodyIdProblem(bid)
                if (p != "")
                    return "bodies 시트의 본문 ID 를 쓸 수 없습니다: " . bid . "`n`n" . p
            }
        }
        return ""
    }

    ; ★ 세미콜론과 탭: `to_groups` 가 한 칸에 여러 값을 쌍반점으로 담으므로, ID 에
    ;   그 글자가 있으면 **나눌 때 두 개로 쪼개진다.**
    ; ★ 이메일 모양: 같은 칸에 그룹 이름과 실제 주소를 섞어 쓸 수 있으므로,
    ;   ID 가 주소 모양이면 **어느 쪽인지 구별할 수 없다.**
    static GroupIdProblem(id) {
        gid := Trim(String(id))
        if (InStr(gid, Chr(59)) || InStr(gid, "`t"))
            return "그룹 ID 에는 세미콜론과 탭을 쓸 수 없습니다."
                . " 받는 사람 칸이 그 글자로 여러 값을 나누기 때문입니다."
        if (InStr(gid, ","))
            return "그룹 ID 에는 쉼표를 쓸 수 없습니다."
                . " 받는 사람 칸이 그 글자로도 여러 값을 나눕니다."
        if ModelUtil.IsBareEmail(gid)
            return "그룹 ID 를 이메일 주소 모양으로 지을 수 없습니다."
                . " 받는 사람 칸에서 주소와 구별되지 않습니다."
        return ""
    }

    static BodyIdProblem(id) {
        bid := Trim(String(id))
        if (StrCompare(bid, "NONE", false) = 0)
            return "NONE 은 '본문 없음' 을 뜻하는 예약어입니다. 다른 ID 를 쓰세요."
        return ""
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
        planned.CaseSense := "Off"
        if (willExist is Array) {
            for rel in willExist
                planned[Trim(StrReplace(String(rel), "/", "\"), " `t\")] := true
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
                sub := Trim(SubStr(cand, StrLen(base) + 1), " `t\")
                if planned.Has(sub) {
                    found := true
                    break
                }
            }
            if !found
                out.Push({ BodyId: b.BodyId, FileName: rel })
        }
        return out
    }
}
