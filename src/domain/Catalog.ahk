#Requires AutoHotkey v2.0

; ==============================================================================
; src/domain/Catalog.ahk
; L1 순수 도메인: 결재 단계, 메뉴, 수신자 그룹, 본문 템플릿의 불변 인메모리 스냅샷
; ==============================================================================

class Catalog {
    ; --- 비공개 필드 ---
    _allLevels := []
    _allMenuRows := []
    _allRecipients := []
    _allBodies := []

    _activeLevels := []
    _activeMenuRows := []
    _activeBodies := []
    _activeGroupIds := []
    _level1NamesBySeq := Map()     ; seq(문자열) -> 1단 메뉴 이름 배열

    _levelBySeqMap := Map()
    _groupEmailsMap := Map()
    _emailToNameMap := Map()
    _activeBodiesMap := Map()
    _allBodiesMap := Map()

    ; --------------------------------------------------------------------------
    ; 3.1 생성자: 색인 생성 및 캐싱 (검증은 수행하지 않음)
    ; --------------------------------------------------------------------------
    __New(inLevels, inMenuRows, inRecipients, inBodies) {
        ; 호출자 배열이 나중에 바뀌어도 스냅샷이 흔들리지 않도록 복사본을 보관한다
        this._allLevels := inLevels.Clone()
        this._allMenuRows := inMenuRows.Clone()
        this._allRecipients := inRecipients.Clone()
        this._allBodies := inBodies.Clone()

        ; Map 대소문자 무시 설정
        this._levelBySeqMap.CaseSense := "Off"
        this._groupEmailsMap.CaseSense := "Off"
        this._emailToNameMap.CaseSense := "Off"
        this._activeBodiesMap.CaseSense := "Off"
        this._allBodiesMap.CaseSense := "Off"

        ; 1. 결재 단계 처리 (활성 단계만 추출 후 SeqNumber 오름차순 정렬)
        activeLvls := []
        for lvl in this._allLevels {
            if (lvl.IsEnabled)
                activeLvls.Push(lvl)
        }

        ; 정렬 (SeqNumber 오름차순)
        if (activeLvls.Length > 1) {
            loop activeLvls.Length {
                i := A_Index
                loop activeLvls.Length - i {
                    j := A_Index
                    if (activeLvls[j].SeqNumber > activeLvls[j + 1].SeqNumber) {
                        tempLvl := activeLvls[j]
                        activeLvls[j] := activeLvls[j + 1]
                        activeLvls[j + 1] := tempLvl
                    }
                }
            }
        }
        this._activeLevels := activeLvls

        ; 유효한 seq(1 이상 정수)만, 같은 seq 는 먼저 나온 것이 이긴다 (불량·중복은 Validate 가 보고)
        for lvl in activeLvls {
            if (lvl.SeqNumber < 1)
                continue
            seqKey := String(lvl.SeqNumber)
            if (!this._levelBySeqMap.Has(seqKey))
                this._levelBySeqMap[seqKey] := lvl
        }

        ; 2. 수신자 그룹 처리 (활성 그룹 ID 순서 유지, 그룹별 활성 이메일 파일 순서 유지 및 중복 제거)
        seenGroups := Map()
        seenGroups.CaseSense := "Off"

        for rec in this._allRecipients {
            if (!rec.IsEnabled)
                continue

            gId := rec.GroupId
            if (gId != "") {
                if (!seenGroups.Has(gId)) {
                    seenGroups[gId] := true
                    this._activeGroupIds.Push(gId)
                    this._groupEmailsMap[gId] := []
                }

                if (rec.Email != "") {
                    emList := this._groupEmailsMap[gId]
                    alreadyInGroup := false
                    for existingEm in emList {
                        if (StrCompare(existingEm, rec.Email, false) = 0) {
                            alreadyInGroup := true
                            break
                        }
                    }
                    if (!alreadyInGroup)
                        emList.Push(rec.Email)
                }
            }

            if (rec.Email != "") {
                if (!this._emailToNameMap.Has(rec.Email) || this._emailToNameMap[rec.Email] == "") {
                    if (rec.PersonName != "")
                        this._emailToNameMap[rec.Email] := rec.PersonName
                    else if (!this._emailToNameMap.Has(rec.Email))
                        this._emailToNameMap[rec.Email] := ""
                }
            }
        }

        ; 3. 본문 템플릿 처리 (활성 템플릿 목록 및 ID 색인)
        for bodyItem in this._allBodies {
            if (bodyItem.BodyId != "") {
                if (!this._allBodiesMap.Has(bodyItem.BodyId))
                    this._allBodiesMap[bodyItem.BodyId] := bodyItem
            }
            if (bodyItem.IsEnabled) {
                this._activeBodies.Push(bodyItem)
                if (bodyItem.BodyId != "" && !this._activeBodiesMap.Has(bodyItem.BodyId))
                    this._activeBodiesMap[bodyItem.BodyId] := bodyItem
            }
        }

        ; 4. 메뉴 행 처리 (활성 메뉴 행 목록)
        for mRow in this._allMenuRows {
            if (mRow.IsEnabled)
                this._activeMenuRows.Push(mRow)
        }

        ; 5. 1단 메뉴 목록을 **누름 횟수(seq)별로** 만든다.
        ;    DEC-10 이후 메뉴는 단계마다 통째로 따로 있다. 1번 메뉴와 2번 메뉴가
        ;    같은 1단 이름을 쓸 이유도 없다 (팀원은 1번을 다른 용도로 쓴다).
        this._level1NamesBySeq := Map()
        seenPerSeq := Map()

        for mRow in this._activeMenuRows {
            seqKey := String(mRow.Seq)
            if (!this._level1NamesBySeq.Has(seqKey)) {
                this._level1NamesBySeq[seqKey] := []
                seenPerSeq[seqKey] := Map()
                seenPerSeq[seqKey].CaseSense := "Off"
            }

            l1 := mRow.Level1
            if (l1 == "" || StrCompare(l1, MenuRow.SeparatorToken, false) = 0)
                continue
            if (seenPerSeq[seqKey].Has(l1))
                continue

            ; 같은 seq 안에서 실행 가능한 하위 항목이 하나라도 있는지 확인
            hasActionable := false
            for checkRow in this._activeMenuRows {
                if (String(checkRow.Seq) != seqKey)
                    continue
                if (StrCompare(checkRow.Level1, l1, false) = 0 && checkRow.IsActionable) {
                    hasActionable := true
                    break
                }
            }

            if (hasActionable) {
                seenPerSeq[seqKey][l1] := true
                this._level1NamesBySeq[seqKey].Push(l1)
            }
        }
    }

    ; --------------------------------------------------------------------------
    ; 3.2 조회 API (프로퍼티 및 메서드)
    ; --------------------------------------------------------------------------

    ; 결재 단계
    Levels => this._activeLevels.Clone()
    LevelCount => this._activeLevels.Length

    LevelBySeq(seq) {
        seqKey := String(seq)
        if (this._levelBySeqMap.Has(seqKey))
            return this._levelBySeqMap[seqKey]
        return ""
    }

    ; 수신자 그룹
    GroupIds => this._activeGroupIds.Clone()

    HasGroup(groupId) {
        if (groupId == "")
            return false
        return this._groupEmailsMap.Has(groupId)
    }

    GroupEmails(groupId) {
        if (groupId != "" && this._groupEmailsMap.Has(groupId))
            return this._groupEmailsMap[groupId].Clone()
        return []
    }

    NameForEmail(email) {
        if (email != "" && this._emailToNameMap.Has(email))
            return this._emailToNameMap[email]
        return ""
    }

    ; 본문
    Bodies => this._activeBodies.Clone()

    BodyById(bodyId) {
        if (bodyId != "" && this._activeBodiesMap.Has(bodyId))
            return this._activeBodiesMap[bodyId]
        return ""
    }

    ; 메뉴
    MenuRows => this._activeMenuRows.Clone()

    ; 그 누름 횟수의 메뉴에 속한 활성 행들 (순서 그대로)
    RowsForSeq(seq) {
        seqKey := String(seq)
        out := []
        for mRow in this._activeMenuRows {
            if (String(mRow.Seq) = seqKey)
                out.Push(mRow)
        }
        return out
    }

    ; 그 누름 횟수의 1단 메뉴 이름들 (처음 등장 순서). **구분선은 빼고** 준다.
    ; 검증·집계·설정 화면이 "그룹이 몇 개인가" 를 셀 때 쓰는 것이 이쪽이다.
    Level1Names(seq) {
        seqKey := String(seq)
        if (this._level1NamesBySeq.Has(seqKey))
            return this._level1NamesBySeq[seqKey].Clone()
        return []
    }

    ; 그 누름 횟수의 1단 메뉴를 **화면에 그릴 순서 그대로** 준다.
    ; Level1Names 와 달리 **구분선([sep])이 섞여 있다.**
    ;
    ; ★ 팝업은 이쪽을 써야 한다. 예전에는 팝업도 Level1Names 를 썼는데 그 목록에는
    ;   구분선이 없어서, MenuPresenter 의 구분선 처리 가지가 **한 번도 실행되지
    ;   않는 죽은 코드**였다. SPEC §5.2 는 1단 구분선을 `level1=[sep]` 로 규정하고,
    ;   설정 화면도 그렇게 만들어 주는데, 팝업에만 안 나왔다.
    ;
    ; 선두·말미의 구분선과 연달아 붙은 구분선은 뺀다 — 빈 줄만 생긴다.
    ; (2단은 ItemsInGroup 이 같은 정리를 한다)
    Level1Entries(seq) {
        seqKey := String(seq)
        names := this.Level1Names(seqKey)
        if (names.Length = 0)
            return []

        wanted := Map()
        wanted.CaseSense := "Off"
        for n in names
            wanted[n] := true

        seen := Map()
        seen.CaseSense := "Off"
        out := []
        for mRow in this._activeMenuRows {
            if (String(mRow.Seq) != seqKey)
                continue
            l1 := mRow.Level1
            if (StrCompare(l1, MenuRow.SeparatorToken, false) = 0) {
                if (out.Length > 0
                    && StrCompare(out[out.Length], MenuRow.SeparatorToken, false) != 0)
                    out.Push(MenuRow.SeparatorToken)
                continue
            }
            if (l1 = "" || !wanted.Has(l1) || seen.Has(l1))
                continue
            seen[l1] := true
            out.Push(l1)
        }
        while (out.Length > 0
            && StrCompare(out[out.Length], MenuRow.SeparatorToken, false) = 0)
            out.Pop()
        return out
    }

    ItemsInGroup(seq, level1Name) {
        seqKey := String(seq)
        filtered := []
        for mRow in this._allMenuRows {
            if (!mRow.IsEnabled)
                continue
            if (String(mRow.Seq) != seqKey)
                continue
            if (StrCompare(mRow.Level1, level1Name, false) = 0)
                filtered.Push(mRow)
        }

        ; 연속 중복 구분선 및 선두 구분선 제거
        cleaned := []
        for mRow in filtered {
            if (mRow.IsSeparator) {
                if (cleaned.Length = 0)
                    continue
                if (cleaned[cleaned.Length].IsSeparator)
                    continue
                cleaned.Push(mRow)
            } else {
                cleaned.Push(mRow)
            }
        }

        ; 후미 구분선 제거
        while (cleaned.Length > 0 && cleaned[cleaned.Length].IsSeparator)
            cleaned.Pop()

        return cleaned
    }

    FindMenuRow(seq, level1Name, level2Name) {
        seqKey := String(seq)
        for mRow in this._activeMenuRows {
            if (!mRow.IsActionable)
                continue
            if (String(mRow.Seq) != seqKey)
                continue
            if (StrCompare(mRow.Level1, level1Name, false) = 0 && StrCompare(mRow.Level2, level2Name, false) = 0)
                return mRow
        }
        return ""
    }

    ; --------------------------------------------------------------------------
    ; 3.3 토큰 전개
    ; --------------------------------------------------------------------------
    ExpandTokens(cell) {
        emails := []
        unknownTokens := []

        seenEmail := Map()
        seenEmail.CaseSense := "Off"

        seenUnknown := Map()
        seenUnknown.CaseSense := "Off"

        tokens := this._SplitList(cell)
        for token in tokens {
            ; 그룹 확인을 이메일 확인보다 먼저 수행
            if (this.HasGroup(token)) {
                for em in this.GroupEmails(token) {
                    if (!seenEmail.Has(em)) {
                        seenEmail[em] := true
                        emails.Push(em)
                    }
                }
            } else if (ModelUtil.IsBareEmail(token)) {
                if (!seenEmail.Has(token)) {
                    seenEmail[token] := true
                    emails.Push(token)
                }
            } else {
                if (!seenUnknown.Has(token)) {
                    seenUnknown[token] := true
                    unknownTokens.Push(token)
                }
            }
        }

        return { Emails: emails, Unknown: unknownTokens }
    }

    ; --------------------------------------------------------------------------
    ; 3.4 핵심: BuildComposeDraft (순수 함수)
    ; --------------------------------------------------------------------------
    ; 한 메뉴 행이 무엇을 만드는가. 물려받는 것은 없다 (DEC-10).
    ; 행의 to_groups / cc_groups / body_id 를 주소와 파일 이름으로 펼치기만 한다.
    BuildComposeDraft(menuRow) {
        draft := ComposeDraft()
        draft.BodyFileName := ""
        draft.MissingBodyId := ""
        draft.UnknownTokens := []
        draft.UsedOverrides := []
        draft.MenuPath := menuRow.Level1 . " > " . menuRow.Level2

        lvlObj := this.LevelBySeq(menuRow.Seq)
        draft.LevelName := IsObject(lvlObj) ? lvlObj.Name : ""

        allUnknown := []
        seenUnknown := Map()
        seenUnknown.CaseSense := "Off"

        ; 1. To = 행의 to_groups 를 펼친 것
        toResult := this.ExpandTokens(menuRow.ToGroups)
        draft.To := toResult.Emails
        for u in toResult.Unknown {
            if (!seenUnknown.Has(u)) {
                seenUnknown[u] := true
                allUnknown.Push(u)
            }
        }

        ; 2. RawCc = 행의 cc_groups 를 펼친 것
        ccResult := this.ExpandTokens(menuRow.CcGroups)
        for u in ccResult.Unknown {
            if (!seenUnknown.Has(u)) {
                seenUnknown[u] := true
                allUnknown.Push(u)
            }
        }

        ; 3. FinalCc = RawCc - To (대소문자 무시)
        toMap := Map()
        toMap.CaseSense := "Off"
        for em in draft.To
            toMap[em] := true

        finalCc := []
        for em in ccResult.Emails {
            if (!toMap.Has(em))
                finalCc.Push(em)
        }
        draft.Cc := finalCc

        ; 4. 본문 = 행의 body_id. 빈 칸이나 NONE 이면 붙여넣지 않는다.
        finalBodyId := Trim(menuRow.BodyId)
        if (finalBodyId == "" || StrCompare(finalBodyId, "NONE", false) = 0) {
            draft.BodyId := finalBodyId
            draft.BodyFileName := ""
            draft.MissingBodyId := ""
        } else {
            bodyObj := this.BodyById(finalBodyId)
            if (bodyObj != "") {
                draft.BodyId := bodyObj.BodyId
                draft.BodyFileName := bodyObj.FileName
                draft.MissingBodyId := ""
            } else {
                draft.BodyId := finalBodyId
                draft.BodyFileName := ""
                draft.MissingBodyId := finalBodyId
            }
        }

        draft.UnknownTokens := allUnknown
        return draft
    }

    ; --------------------------------------------------------------------------
    ; 3.5 전체 검증 (Validate)
    ; --------------------------------------------------------------------------
    ; useLang: 메시지 언어(Lang). 안 주면 한국어 (예전 부르는 곳 · 시험은 그대로 한국어를 받는다).
    Validate(useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        res := ValidationResult()

        ; [오류 1] 활성 결재 단계가 하나도 없음
        if (this._activeLevels.Length = 0) {
            res.AddError("menuLevel_current.tsv", ul.Tr("dom.catNoLevel"))
        }

        ; [오류 2 & 3] seq 정수성 및 중복 검사
        seenSeq := Map()
        maxSeq := 0
        for lvl in this._activeLevels {
            if (!ModelUtil.IsPositiveInteger(lvl.SeqNumber) && !ModelUtil.IsPositiveInteger(lvl.Seq)) {
                res.AddError(this._Loc(lvl, "menuLevel_current.tsv", ul), ul.Tr("dom.catSeqNotInt", lvl.Seq))
            } else {
                seqVal := Integer(lvl.SeqNumber != 0 ? lvl.SeqNumber : lvl.Seq)
                if (seqVal > maxSeq)
                    maxSeq := seqVal

                if (seenSeq.Has(seqVal)) {
                    res.AddError(this._Loc(lvl, "menuLevel_current.tsv", ul), ul.Tr("dom.catSeqDup", seqVal))
                } else {
                    seenSeq[seqVal] := lvl
                }
            }
        }

        ; [오류 4] seq 가 1부터 연속되지 않음 (누락 알림)
        ; maxSeq 까지 순회하지 않고, 정렬된 유효 seq 의 인접 간격만 검사한다 (입력 크기와 무관하게 유한)
        ; 나열은 최대 10건, 나머지는 "외 N건" 으로 요약한다.
        if (this._activeLevels.Length > 0 && maxSeq > 0) {
            sortedSeqs := []
            for seqKey, _ in seenSeq {
                pos := sortedSeqs.Length + 1
                while (pos > 1 && sortedSeqs[pos - 1] > seqKey)
                    pos--
                sortedSeqs.InsertAt(pos, seqKey)
            }

            maxReport := 10
            reported := 0
            hiddenCount := 0
            prevSeq := 0
            for curSeq in sortedSeqs {
                gapStart := prevSeq + 1
                gapEnd := curSeq - 1
                if (gapEnd >= gapStart) {
                    n := gapStart
                    while (n <= gapEnd && reported < maxReport) {
                        res.AddError("menuLevel_current.tsv", ul.Tr("dom.catSeqMissing", n))
                        reported++
                        n++
                    }
                    if (n <= gapEnd)
                        hiddenCount += gapEnd - n + 1
                }
                prevSeq := curSeq
            }
            if (hiddenCount > 0)
                res.AddError("menuLevel_current.tsv", ul.Tr("dom.catSeqMissingMore", hiddenCount))
        }

        ; [오류 5] 실행 가능한 메뉴 행이 하나도 없음
        actionableCount := 0
        for mRow in this._allMenuRows {
            if (mRow.IsEnabled && mRow.IsActionable)
                actionableCount++
        }
        if (actionableCount = 0) {
            res.AddError("menus_current.tsv", ul.Tr("dom.catNoAction"))
        }

        ; [오류 6] 같은 level1 안에 같은 level2 가 중복됨
        seenMenuItems := Map()
        seenMenuItems.CaseSense := "Off"
        for mRow in this._allMenuRows {
            if (!mRow.IsEnabled || mRow.IsSeparator || mRow.Level2 == "")
                continue
            ; 같은 이름이 다른 누름 횟수에 또 있는 것은 정상이다. seq 까지 묶어서 본다.
            menuKey := String(mRow.Seq) . "||" . mRow.Level1 . "||" . mRow.Level2
            if (seenMenuItems.Has(menuKey)) {
                res.AddError(this._Loc(mRow, "menus_current.tsv", ul), ul.Tr("dom.catDupItem", String(mRow.Seq), mRow.Level1, mRow.Level2))
            } else {
                seenMenuItems[menuKey] := mRow
            }
        }

        ; [오류 7] 토큰 유효성 검사 (그룹 또는 이메일 여부)
        for mRow in this._allMenuRows {
            if (!mRow.IsEnabled || mRow.IsSeparator)
                continue
            for t in this._SplitList(mRow.ToGroups)
                this._ValidateToken(t, mRow, "menus_current.tsv", res, ul)
            for t in this._SplitList(mRow.CcGroups)
                this._ValidateToken(t, mRow, "menus_current.tsv", res, ul)
        }

        ; [오류 8] body_id 가 "NONE" 이 아니고 bodies_current.tsv 에 없음
        for mRow in this._allMenuRows {
            if (!mRow.IsEnabled || mRow.IsSeparator)
                continue
            bId := Trim(mRow.BodyId)
            if (bId != "" && StrCompare(bId, "NONE", false) != 0) {
                if (this.BodyById(bId) == "") {
                    res.AddError(this._Loc(mRow, "menus_current.tsv", ul), ul.Tr("dom.catNoBody", bId))
                }
            }
        }

        ; [오류 9 & 13] bodies_current.tsv 파일 경로 안전성 및 body_id 중복 검사
        seenBodyIds := Map()
        seenBodyIds.CaseSense := "Off"
        for bItem in this._allBodies {
            ; ★ 경로 안전은 **비활성 행도** 본다. 꺼져 있어도 설정 화면에는 보이고,
            ;   거기서 [HTML 직접 수정]·[서식 가져오기] 로 그 경로에 파일을 쓴다.
            ;   예전에는 enabled=0 으로 두면 이 검사를 그냥 지나갔다.
            if (!bItem.IsSafeRelativePath) {
                if (Trim(bItem.FileName) = "")
                    res.AddError(this._Loc(bItem, "bodies_current.tsv", ul), ul.Tr("dom.catFileEmpty", bItem.BodyId),
                        ul.Tr("dom.catFileEmptyHint"))
                else
                    res.AddError(this._Loc(bItem, "bodies_current.tsv", ul), ul.Tr("dom.catUnsafePath", bItem.FileName))
            }
            if (!bItem.IsEnabled)
                continue
            if (bItem.BodyId != "") {
                if (seenBodyIds.Has(bItem.BodyId)) {
                    res.AddError(this._Loc(bItem, "bodies_current.tsv", ul), ul.Tr("dom.catDupBody", bItem.BodyId))
                } else {
                    seenBodyIds[bItem.BodyId] := bItem
                }
            }
        }

        ; [오류 10, 11 & 13] emailGroup_current.tsv 이메일 유효성 및 그룹 내 이메일 중복 검사
        seenGroupEmailPairs := Map()
        seenGroupEmailPairs.CaseSense := "Off"
        for rec in this._allRecipients {
            if (!rec.IsEnabled)
                continue
            if (!rec.IsValidEmail) {
                res.AddError(this._Loc(rec, "emailGroup_current.tsv", ul), ul.Tr("dom.catBadEmail", rec.Email))
            }
            if (rec.GroupId != "" && rec.Email != "") {
                pairKey := rec.GroupId . "||" . rec.Email
                if (seenGroupEmailPairs.Has(pairKey)) {
                    res.AddError(this._Loc(rec, "emailGroup_current.tsv", ul), ul.Tr("dom.catDupEmail", rec.GroupId, rec.Email))
                } else {
                    seenGroupEmailPairs[pairKey] := rec
                }
            }
        }

        ; [오류 12] 전달 행의 받는 사람이 비어 있는가.
        ;   전달이 아닌 행(상용구 삽입·URL 열기)은 수신자를 쓰지 않으므로 보지 않는다.
        for mRow in this._allMenuRows {
            if (!mRow.IsEnabled || !mRow.IsActionable)
                continue
            if (!mRow.IsForward)
                continue
            draft := this.BuildComposeDraft(mRow)
            if (draft.To.Length = 0) {
                res.AddError(this._Loc(mRow, "menus_current.tsv", ul),
                    ul.Tr("dom.catNoTo", mRow.Level1, mRow.Level2, String(mRow.Seq)))
            }
        }

        ; [오류 12a] 전달이 아닌 동작은 **그 동작의 검사기**에게 묻는다.
        ;
        ; ★★ ActionRegistry 는 머리글에서 자기를 "검증·준비·실행의 단일 진실
        ;    공급원" 이라고 밝혀 두었는데, **검증 쪽이 아무도 부르지 않는 죽은
        ;    코드였다.** ActionRegistry.Get(...).Validate 를 부르는 곳은 테스트
        ;    말고는 없었다. 그래서 이런 것들이 통째로 빠져나갔다:
        ;      - 상용구 삽입인데 body_id 가 비었다 (아래 [오류 8]은 빈 값을 건너뛴다)
        ;      - URL 열기인데 target 이 없거나 http:// 로 시작하지 않는다
        ;      - 명령 실행인데 target 이 없다
        ;    셋 다 "눌렀는데 아무 일도 안 일어난다" 로 나타난다. 그것이 설정 탓인지
        ;    프로그램 탓인지 사람이 알 방법이 없다.
        ;
        ; ★ 전달(forward)은 여기서 빼 둔다. _ValidateForward 가 보는 것 - 받는
        ;   사람이 비었나, 모르는 그룹이 있나, 본문이 없나 - 는 위의 [오류 7]
        ;   [오류 8] [오류 12] 가 이미 보고 있다. 둘 다 돌리면 같은 문제가 두 줄로
        ;   나오고, 그러면 사람은 문제가 두 개라고 읽는다.
        ;   (등록된 동작이 늘었을 때 여기 빼먹는 것을 막는 시험이 CAT-ACT-01 이다)
        for mRow in this._allMenuRows {
            if (!mRow.IsEnabled || !mRow.IsActionable)
                continue
            actName := ActionRegistry.ActionForRow(mRow)
            if (actName = "forward")
                continue
            if !ActionRegistry.Has(actName) {
                res.AddError(this._Loc(mRow, "menus_current.tsv", ul),
                    ul.Tr("dom.catUnknownAct", actName),
                    ul.Tr("dom.catUnknownActHint", ActionRegistry.NamesText()))
                continue
            }
            spec := ActionRegistry.Get(actName)
            Catalog.CallValidator(spec, mRow, this, res, this.LevelBySeq(mRow.Seq), ul)
        }

        ; [오류 12b] 메뉴 행의 seq 가 menuLevel_current.tsv 에 없다.
        ;   그 메뉴는 열 방법이 없으므로 조용히 묻히면 안 된다.
        for mRow in this._allMenuRows {
            if (!mRow.IsEnabled)
                continue
            if (this.LevelBySeq(mRow.Seq) == "") {
                res.AddError(this._Loc(mRow, "menus_current.tsv", ul),
                    ul.Tr("dom.catSeqNoLevel", String(mRow.Seq)))
            }
        }

        ; --- 경고 (차단하지 않음) ---

        ; [경고 14] 참조되지 않는 그룹 존재 여부
        usedGroupMap := Map()
        usedGroupMap.CaseSense := "Off"

        for mRow in this._allMenuRows {
            if (!mRow.IsEnabled || mRow.IsSeparator)
                continue
            for t in this._SplitList(mRow.ToGroups)
                usedGroupMap[t] := true
            for t in this._SplitList(mRow.CcGroups)
                usedGroupMap[t] := true
        }

        for gId in this._activeGroupIds {
            if (!usedGroupMap.Has(gId)) {
                res.AddWarning("emailGroup_current.tsv", ul.Tr("dom.catUnusedGroup", gId))
            }
        }

        ; [경고 14b] 예시 주소가 남아 있다. 처음 설치한 설정(시드)은 @corp.example 같은 예약된 예시
        ;   도메인을 쓴다 - 그대로 전달하면 아무에게도 가지 않는다. 막지는 않는다(시험할 때 쓴다).
        ;   위치는 주소가 있는 표다 - 수신자 그룹이면 emailGroup, 메뉴 행에 바로 적었으면 menus, 둘 다면 둘 다.
        examples := Catalog.ExampleAddresses(this._allRecipients, this._allMenuRows, this._SplitList.Bind(this))
        if (examples.Length > 0) {
            shown := ""
            files := Map()
            for i, one in examples {
                for f, _ in one.Files
                    files[f] := true
                if (i <= 3)
                    shown .= (shown = "" ? "" : ", ") . one.Addr
            }
            if (examples.Length > 3)
                shown .= ", ..."
            where := ""
            for f in ["emailGroup_current.tsv", "menus_current.tsv"] {
                if files.Has(f)
                    where .= (where = "" ? "" : ", ") . f
            }
            res.AddWarning(where, ul.Tr("dom.catExampleAddr", examples.Length, shown))
        }

        ; [경고 15] 참조되지 않는 본문 존재 여부
        usedBodyMap := Map()
        usedBodyMap.CaseSense := "Off"

        for mRow in this._allMenuRows {
            if (!mRow.IsEnabled || mRow.IsSeparator)
                continue
            bUsed := Trim(mRow.BodyId)
            if (bUsed != "" && StrCompare(bUsed, "NONE", false) != 0)
                usedBodyMap[bUsed] := true
        }

        for bItem in this._activeBodies {
            if (!usedBodyMap.Has(bItem.BodyId)) {
                res.AddWarning(this._Loc(bItem, "bodies_current.tsv", ul), ul.Tr("dom.catUnusedBody", bItem.BodyId))
            }
        }

        ; [경고 16] 비활성 행만 있는 level1 그룹 여부
        l1Map := Map()
        l1Map.CaseSense := "Off"
        for mRow in this._allMenuRows {
            if (mRow.Level1 == "" || mRow.IsGroupSeparator)
                continue
            if (!l1Map.Has(mRow.Level1))
                l1Map[mRow.Level1] := []
            l1Map[mRow.Level1].Push(mRow)
        }

        for l1Name, rowList in l1Map {
            hasActiveRow := false
            for r in rowList {
                if (r.IsEnabled) {
                    hasActiveRow := true
                    break
                }
            }
            if (!hasActiveRow) {
                res.AddWarning("menus_current.tsv", ul.Tr("dom.catDisabledL1", l1Name))
            }
        }

        ; [경고 17] 쓰이지 않는 결재 단계. menuLevel_current.tsv 에는 있는데 그 번호의 메뉴가 없다.
        ;   Z 를 그 횟수만큼 눌러도 빈 메뉴가 나오므로 알려준다.
        for lvl in this._activeLevels {
            if (this.Level1Names(lvl.Seq).Length = 0) {
                res.AddWarning(this._Loc(lvl, "menuLevel_current.tsv", ul),
                    ul.Tr("dom.catUnusedLevel", lvl.Name, String(lvl.Seq)))
            }
        }

        return res
    }

    ; --------------------------------------------------------------------------
    ; 3.6 유사 이름 추천 (Levenshtein 기반 오타 추천)
    ; --------------------------------------------------------------------------
    SuggestGroup(token) {
        if (token == "")
            return ""
        maxDist := Max(2, Floor(StrLen(token) / 3))
        bestDist := maxDist + 1
        bestGroup := ""

        for gId in this._activeGroupIds {
            dist := this._Levenshtein(token, gId)
            if (dist < bestDist) {
                bestDist := dist
                bestGroup := gId
            }
        }
        if (bestDist <= maxDist)
            return bestGroup
        return ""
    }

    ; --------------------------------------------------------------------------
    ; 3.7 UI 상태바 통계
    ; --------------------------------------------------------------------------
    Stats() {
        actCount := 0
        for mRow in this._activeMenuRows {
            if (mRow.IsActionable)
                actCount++
        }

        emailMap := Map()
        emailMap.CaseSense := "Off"
        for gId in this._activeGroupIds {
            for em in this.GroupEmails(gId) {
                emailMap[em] := true
            }
        }

        ; 1단 메뉴 수는 누름 횟수마다 다를 수 있으므로 전부 더한다
        l1Total := 0
        for lvl in this._activeLevels
            l1Total += this.Level1Names(lvl.Seq).Length

        return {
            LevelCount: this._activeLevels.Length,
            Level1Count: l1Total,
            ActionableCount: actCount,
            GroupCount: this._activeGroupIds.Length,
            EmailCount: emailMap.Count,
            BodyCount: this._activeBodies.Length
        }
    }

    ; --------------------------------------------------------------------------
    ; 비공개 도우미 메서드
    ; --------------------------------------------------------------------------

    ; 셀 토큰 분리: 세미콜론과 콤마 기준 분리, Trim, 빈 토큰 제거
    _SplitList(cell) {
        tokens := []
        if (cell == "")
            return tokens
        delimList := [Chr(59), ","]
        rawItems := StrSplit(cell, delimList)
        for item in rawItems {
            norm := ModelUtil.NormalizeToken(item)
            if (norm != "")
                tokens.Push(norm)
        }
        return tokens
    }

    ; 토큰 단일 검증 및 오타 추천 바인딩
    _ValidateToken(token, sourceObj, fallbackFile, res, ul := "") {
        if (token == "")
            return
        if (this.HasGroup(token) || ModelUtil.IsBareEmail(token))
            return
        if !IsObject(ul)
            ul := Lang("ko")

        suggestion := this.SuggestGroup(token)
        msg := ul.Tr("dom.catUnknownToken", token)
        hintMsg := ""
        if (suggestion != "") {
            msg .= ul.Tr("dom.catSuggest", suggestion)
            hintMsg := ul.Tr("dom.catSuggestHint", suggestion)
        }
        res.AddError(this._Loc(sourceObj, fallbackFile, ul), msg, hintMsg)
    }

    ; 예약된 예시 도메인인가 (RFC 2606 / 6761): example · example.com/net/org 와 그 아래,
    ;   최상위 .example · .test · .invalid · .localhost. 그런 주소로는 메일이 가지 않는다.
    static IsExampleAddress(addr) {
        at := InStr(addr, "@", , -1)
        if !at
            return false
        dom := RTrim(StrLower(Trim(SubStr(addr, at + 1))), ".")      ; "example.com." (끝의 점) 도 같은 이름이다
        for base in ["example.com", "example.net", "example.org"] {
            if (dom = base || SubStr(dom, -(StrLen(base) + 1)) = "." . base)
                return true
        }
        for tld in ["example", "test", "invalid", "localhost"] {
            if (dom = tld || SubStr(dom, -(StrLen(tld) + 1)) = "." . tld)
                return true
        }
        return false
    }

    ; 켜진 수신자 그룹 주소와 켜진 메뉴 행의 To · Cc 에 바로 적은 주소 중 예시 주소
    ;   [{ Addr, Files: Map(표 이름) }] - 주소는 한 번만, 그 주소가 있는 표는 모두 (같은 주소가 그룹과
    ;   메뉴 둘 다에 있으면 둘 다 고쳐야 한다).
    ; ★ 메뉴 칸의 글자가 **켜진** 그룹의 ID 이면 주소가 아니다 - 받는 사람은 그 그룹의 주소다. 줄이 모두
    ;   꺼진 그룹의 ID 는 그룹으로 풀리지 않고 그 글자 그대로 주소가 되므로 센다.
    static ExampleAddresses(recipients, menuRows, splitter) {
        byAddr := Map()
        byAddr.CaseSense := "Off"
        groupIds := Map()
        groupIds.CaseSense := "Off"
        out := []
        add(addr, file) {
            if !byAddr.Has(addr) {
                one := { Addr: addr, Files: Map() }
                byAddr[addr] := one
                out.Push(one)
            }
            byAddr[addr].Files[file] := true
        }
        for r in recipients {
            if (HasProp(r, "IsEnabled") && !r.IsEnabled)
                continue
            groupIds[Trim(r.GroupId)] := true
            addr := Trim(r.Email)
            if (addr != "" && Catalog.IsExampleAddress(addr))
                add(addr, "emailGroup_current.tsv")
        }
        for m in menuRows {
            if (!m.IsEnabled || m.IsSeparator)
                continue
            for t in splitter.Call(m.ToGroups . ";" . m.CcGroups) {
                if groupIds.Has(t)
                    continue
                if (InStr(t, "@") && Catalog.IsExampleAddress(t))
                    add(t, "menus_current.tsv")
            }
        }
        return out
    }

    ; 동작 검증기를 부른다. P2 에서 다섯째 인자(화면 언어)가 생겼지만, 그 전에 ActionRegistry.Register 로
    ; 네 인자 (row, catalog, result, level) 검증기를 등록한 쪽이 있을 수 있다 - 그런 검증기에 다섯을
    ; 넘기면 "Too many parameters" 로 검증 전체가 멈춘다. 그래서 다섯으로 부른 뒤 그 오류일 때만
    ; 넷으로 다시 부른다 (인자 수 오류는 본문이 돌기 전에 나므로 두 번 기록되지 않는다).
    ; ★ 예전처럼 spec.Validate(...) **메서드로** 부른다 - 함수를 꺼내 .Call 하지 않는다
    ;   (spec 이 숨은 this 로 들어가야 하고, 꺼내 부르기는 F-072 시험이 막는다).
    ;   ★ 다시 부르는 것은 첫 호출이 **아무것도 남기지 않았을 때만**이다. 검증기 안쪽의 다른 함수가
    ;     같은 오류를 냈다면 본문이 이미 돌아 오류 · 경고를 더했을 수 있다 - 그때 다시 부르면 두 번
    ;     기록된다 (P2 2라운드 리뷰). 그런 오류는 그대로 던진다.
    static CallValidator(spec, row, cat, res, level, ul) {
        before := Catalog._ResultCount(res)
        try {
            return spec.Validate(row, cat, res, level, ul)
        } catch Error as err {
            if (!InStr(err.Message, "Too many parameters") || Catalog._ResultCount(res) != before)
                throw err
        }
        return spec.Validate(row, cat, res, level)
    }

    static _ResultCount(res) {
        n := 0
        try n += res.Errors.Length
        try n += res.Warnings.Length
        return n
    }

    ; 오류/경고 위치 포맷 도우미 ("[파일명 N행]")
    _Loc(obj, fallbackFile := "", ul := "") {
        if !IsObject(ul)
            ul := Lang("ko")
        if (IsObject(obj)) {
            srcFile := HasProp(obj, "SourceFile") ? obj.SourceFile : ""
            srcLine := HasProp(obj, "SourceLine") ? obj.SourceLine : ""
            if (srcFile != "") {
                slashPos := Max(InStr(srcFile, "\", false, -1), InStr(srcFile, "/", false, -1))
                fileName := (slashPos > 0) ? SubStr(srcFile, slashPos + 1) : srcFile
                if (srcLine)
                    return fileName . " " . ul.Tr("dom.locLine", srcLine)
                return fileName
            }
            if (srcLine) {
                filePart := (fallbackFile != "") ? fallbackFile . " " : ""
                return filePart . ul.Tr("dom.locLine", srcLine)
            }
        }
        return fallbackFile
    }

    ; 순수 레벤슈타인 거리 계산 (대소문자 무시)
    _Levenshtein(s1, s2) {
        a := StrLower(s1)
        b := StrLower(s2)
        lenA := StrLen(a)
        lenB := StrLen(b)
        if (lenA = 0)
            return lenB
        if (lenB = 0)
            return lenA

        prev := []
        loop lenB + 1
            prev.Push(A_Index - 1)

        loop lenA {
            i := A_Index
            charA := SubStr(a, i, 1)
            curr := [i]
            loop lenB {
                j := A_Index
                charB := SubStr(b, j, 1)
                cost := (charA == charB) ? 0 : 1
                delCost := prev[j + 1] + 1
                insCost := curr[j] + 1
                subCost := prev[j] + cost
                mVal := delCost < insCost ? delCost : insCost
                curr.Push(mVal < subCost ? mVal : subCost)
            }
            prev := curr
        }
        return prev[lenB + 1]
    }
}
