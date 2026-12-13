#Requires AutoHotkey v2.0

; ==============================================================================
; src/domain/EditSession.ahk
; L1 순수 도메인: 설정 네 표를 **읽는** 질의. 파일 · GUI · OS 를 부르지 않는다.
;
; 1.4.x 까지는 이 클래스가 줄 추가 · 이름 바꾸기 · 되돌리기 같은 고치는 동작도 들고
; 있었다. 지금은 표를 고치는 곳이 통합문서(엑셀) 하나이고 설정 창은 읽기만 하므로
; 그 동작들을 모두 걷어냈다. 남은 것은 설정 창이 화면을 그릴 때 묻는 질의다
; (어느 누름 횟수에 어떤 줄이 있나, 이 그룹 · 본문을 어디서 쓰나 등).
;
; 계약 (ARCHITECTURE.md §2.1)
;   - #Include 하지 않는다. Models.ahk / Catalog.ahk 와 같은 계층이다
;   - 넘겨받은 배열은 사본으로 들고, 돌려줄 때도 사본을 준다
;
; 쓰는 쪽: src/app/Repository.ahk (OpenDraft), src/ui/SettingsWindow.ahk
;
; ★ 이름 충돌 주의 (ARCHITECTURE.md §5 의 2번)
;   AHK v2 는 변수명과 클래스명이 같은 이름공간이고 대소문자를 구분하지 않는다.
;   이 파일은 Catalog 같은 클래스를 직접 부르므로, 지역변수와 매개변수에 그 이름을
;   절대 쓰지 않는다. 그래서 아래에서 mrow / lvl / rcpt / bod 를 쓴다.
; ==============================================================================

class EditSession {
    _levels := []
    _menus := []
    _groups := []
    _bodies := []

    ; 네 배열은 전부 사본으로 들고 온다. 호출자가 나중에 원본을 바꿔도 흔들리지 않는다.
    __New(inLevels, inMenus, inGroups, inBodies) {
        this._levels := (inLevels is Array) ? inLevels.Clone() : []
        this._menus := (inMenus is Array) ? inMenus.Clone() : []
        this._groups := (inGroups is Array) ? inGroups.Clone() : []
        this._bodies := (inBodies is Array) ? inBodies.Clone() : []
    }

    ; --------------------------------------------------------------------------
    ; 읽기
    ; --------------------------------------------------------------------------
    Levels => this._levels.Clone()

    MenuRows => this._menus.Clone()

    Groups => this._groups.Clone()

    Bodies => this._bodies.Clone()

    ; 네 표를 한 덩이로. TableDiff 가 비교할 때 쓰는 모양이다 (Repository.Parts 와 같다).
    Parts() {
        return {
            Levels: this._levels.Clone(),
            Menus: this._menus.Clone(),
            Groups: this._groups.Clone(),
            Bodies: this._bodies.Clone()
        }
    }

    ; 저장 직전 검증에 쓰는 읽기 전용 스냅샷
    Snapshot() {
        return Catalog(this._levels, this._menus, this._groups, this._bodies)
    }

    Validate(useLang := "") {
        return this.Snapshot().Validate(useLang)
    }

    LevelIndexBySeq(seq) {
        want := String(Trim(seq))
        for idx, lvl in this._levels {
            if (String(lvl.Seq) = want)
                return idx
        }
        return 0
    }

    ; [{Index, Row}] - Index 는 전체 배열에서의 위치다. 화면이 걸러서 보여줘도
    ; 고칠 때 쓰는 번호는 이것 하나뿐이다.
    RowsForSeq(seq) {
        want := String(Trim(seq))
        out := []
        for idx, mrow in this._menus {
            if (String(mrow.Seq) = want)
                out.Push({ Index: idx, Row: mrow })
        }
        return out
    }

    SeqList() {
        out := []
        seen := Map()
        for lvl in this._levels {
            n := lvl.SeqNumber
            if (n > 0 && !seen.Has(n)) {
                seen[n] := true
                out.Push(n)
            }
        }
        ; 메뉴에만 있는 번호도 보여준다. 숨기면 고칠 수가 없다.
        for mrow in this._menus {
            n := mrow.SeqNumber
            if (n > 0 && !seen.Has(n)) {
                seen[n] := true
                out.Push(n)
            }
        }
        ; 삽입 정렬 (번호 몇 개뿐이다)
        loop out.Length {
            i := A_Index
            v := out[i]
            j := i - 1
            while (j >= 1 && out[j] > v) {
                out[j + 1] := out[j]
                j--
            }
            out[j + 1] := v
        }
        return out
    }

    ; 처음 나온 순서대로. 엑셀에서 정렬을 바꿔도 화면이 흔들리지 않는다.
    GroupIdList() {
        out := []
        seen := Map()
        seen.CaseSense := "Off"
        for rcpt in this._groups {
            gid := Trim(rcpt.GroupId)
            if (gid = "" || seen.Has(gid))
                continue
            seen[gid] := true
            out.Push(gid)
        }
        return out
    }

    GroupMembers(groupId) {
        want := Trim(groupId)
        out := []
        for idx, rcpt in this._groups {
            if (StrCompare(Trim(rcpt.GroupId), want, false) = 0)
                out.Push({ Index: idx, Row: rcpt })
        }
        return out
    }

    ; 그룹이 쓰이는 곳. 이름 바꾸기·삭제가 안전한지 판단하는 근거다.
    ; ★ **메뉴 줄 하나에 하나**다. 한 줄이 받는 사람과 참조에 같은 그룹을 써도 1 로 센다
    ;   ("쓰임 2" 가 "메뉴 두 개" 로 읽히기 때문이다). 어느 칸인지는 Columns 에 다 있다.
    GroupUsage(groupId) {
        want := Trim(groupId)
        out := []
        for idx, mrow in this._menus {
            ; ★ 1단 · 2단 구분선 모두 뺀다 - 구분선의 받는 사람 칸은 아무 데도 쓰이지 않는다 (엔진 검사와 같다)
            if mrow.IsSeparator
                continue
            cols := []
            if this._HasToken(mrow.ToGroups, want)
                cols.Push("to_groups")
            if this._HasToken(mrow.CcGroups, want)
                cols.Push("cc_groups")
            if (cols.Length > 0)
                out.Push({ Index: idx, Row: mrow, Column: cols[1], Columns: cols })
        }
        return out
    }

    BodyIndexById(bodyId) {
        want := Trim(bodyId)
        for idx, bod in this._bodies {
            if (StrCompare(Trim(bod.BodyId), want, false) = 0)
                return idx
        }
        return 0
    }

    BodyUsage(bodyId) {
        want := Trim(bodyId)
        out := []
        for idx, mrow in this._menus {
            if (StrCompare(Trim(mrow.BodyId), want, false) = 0)
                out.Push({ Index: idx, Row: mrow, Column: "body_id" })
        }
        return out
    }

    _HasToken(cell, token) {
        want := Trim(token)
        if (want = "")
            return false
        for t in ModelUtil.SplitTokens(cell) {
            if (StrCompare(t, want, false) = 0)
                return true
        }
        return false
    }
}
