#Requires AutoHotkey v2.0

; ==============================================================================
; test_snapshotrestore.ahk - app/SnapshotRestore.ahk 검증
;
; ★★ 세 가지가 중심이다. 전부 검토에서 짚은 자리다.
;
;    1. **표가 같고 HTML 만 달라도 되돌린다.** 반영 길(_AdoptParts)은 표가 같으면
;       일찍 빠지므로, 그걸 재사용하면 HTML 복원이 아무 일도 안 한다
;    2. **`bodies\` 를 통째로 갈지 않는다.** 스냅샷에 없는 파일(아직 참조 안 된 새
;       본문)이 말없이 사라지면 안 된다
;    3. **가려짐을 알아본다.** 설정 폴더 뿌리의 같은 이름이 `bodies\` 의 복원본을
;       가려서, 되돌렸다고 말하면서 옛 글이 계속 읽히는 일
;
; 진짜 파일로 시험한다.
;
; 실행: AutoHotkey64.exe tests\test_snapshotrestore.ahk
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
#Include ..\src\infra\FileHasher.ahk
#Include ..\src\infra\AppPaths.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\WorkbookSchema.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\RecipientMigration.ahk
#Include ..\src\domain\TableDiff.ahk
#Include ..\src\app\CandidateCheck.ahk
#Include ..\src\app\SnapshotRestore.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("SnapshotRestore")

PutText(path, text) {
    dir := ""
    SplitPath(path, , &dir)
    if (dir != "" && !DirExist(dir))
        DirCreate(dir)
    try FileDelete(path)
    FileAppend(text, path, "UTF-8")
    return path
}

; ★★ 픽스처는 **진짜 설정 표**여야 한다.
;
;    처음에 네 이름으로 `key/value` 파일을 써 두고 시험했다. 그때는 Plan 이 파일
;    이름만 봤으므로 통과했는데, **그 통과가 아무것도 증명하지 않았다.** 검토가
;    "픽스처가 이것을 가리고 있다" 고 짚었고, Plan 이 실제로 표를 읽게 되자 전부
;    깨졌다. 그게 맞는 결과였다.
;
;    이제 공장 시드(templates\default_data)를 베껴 쓴다. 진짜 표이고 bodies\ 까지
;    들어 있어서, 참조 검사와 본문 존재 검사가 실제로 돈다.
SeedDir() {
    return A_ScriptDir . "\..\templates\default_data"
}

CopySeed(dest) {
    DirCreate(dest)
    DirCopy(SeedDir(), dest, true)
}

; menuLevel 의 첫 줄 note 에 표시를 남긴다. 표는 멀쩡한 채로 내용만 달라진다.
TagTable(dir, tag) {
    path := dir . "\menuLevel_current.tsv"
    t := CsvStore.ReadTable(path)
    rows := []
    for r in t.Rows {
        m := Map()
        m.CaseSense := "Off"
        for h in t.Headers
            m[h] := r.Has(h) ? r[h] : ""
        rows.Push(m)
    }
    if (rows.Length > 0)
        rows[1]["note"] := tag
    CsvStore.WriteTable(path, t.Headers, rows)
}

ReadTag(dir) {
    path := dir . "\menuLevel_current.tsv"
    if (FileExist(path) = "")
        return "(없음)"
    t := CsvStore.ReadTable(path)
    if (t.Rows.Length = 0)
        return "(빈표)"
    return t.Rows[1].Has("note") ? t.Rows[1]["note"] : ""
}

; 설정 폴더와 스냅샷 한 벌을 만든다. 두 tag 가 같으면 내용이 같다.
MakePair(liveTag, snapTag) {
    root := T.TempDir()
    live := root . "\UserSetting"
    snap := live . "\presets\_snapshots\20261112-000000"
    CopySeed(live)
    CopySeed(snap)
    TagTable(live, liveTag)
    TagTable(snap, snapTag)
    return { Live: live, Snap: snap }
}

Restorer() {
    return SnapshotRestore()
}

; ==============================================================================
; 1. 온전하지 않은 한 벌은 거절한다
; ==============================================================================

CaseIncompleteSnapshotIsRefused() {
    p := MakePair("old", "new")
    FileDelete(p.Snap . "\" . AppPaths.NewTables[3])

    plan := Restorer().Plan(p.Live, p.Snap)
    T.False(plan.Ok, "★ 모자란 한 벌로 되돌리려 했습니다. 설정이 섞입니다")
    T.Contains(plan.Problem, AppPaths.NewTables[3], "어느 표가 없는지 말하지 않습니다")
    T.Contains(plan.Problem, "섞입니다", "왜 막는지 말하지 않습니다")
}
T.Case("★ 표가 모자란 한 벌을 거절한다", "SR-01", CaseIncompleteSnapshotIsRefused)

CaseMissingSnapshotDirIsRefused() {
    p := MakePair("old", "new")
    plan := Restorer().Plan(p.Live, p.Live . "\없는폴더")
    T.False(plan.Ok)
    T.Contains(plan.Problem, "찾을 수 없습니다")
}
T.Case("없는 한 벌을 거절한다", "SR-01", CaseMissingSnapshotDirIsRefused)

; ==============================================================================
; 2. 표
; ==============================================================================

CaseAllFourTablesGoTogether() {
    p := MakePair("old", "new")
    plan := Restorer().Plan(p.Live, p.Snap)
    T.True(plan.Ok, plan.HasProp("Problem") ? plan.Problem : "")

    ; ★ 네 장이 **다** 목록에 있어야 한다. 달라진 것만 넣으면 한 묶음이 아니다.
    count := 0
    for f in plan.Files {
        for name in AppPaths.NewTables {
            if (f = name)
                count += 1
        }
    }
    T.Equal(count, 4, "★ 네 장을 함께 들여놓지 않습니다")
    T.True(plan.HasChanges, "달라진 것이 있는데 없다고 합니다")
}
T.Case("★ 표 네 장을 함께 들여놓는다", "SR-02", CaseAllFourTablesGoTogether)

CaseIdenticalTablesAreStillCarried() {
    p := MakePair("same", "same")
    plan := Restorer().Plan(p.Live, p.Snap)
    T.True(plan.Ok)
    ; ★ 반복 변수를 `t` 라고 쓰면 안 된다. AHK 변수 이름은 대소문자를 가리지 않아서
    ;   시험 하네스 `T` 를 가려 버린다 (실제로 여기서 터졌다).
    for one in plan.Tables
        T.False(one.Changed, "같은 표를 다르다고 합니다")
    ; 그래도 네 장은 목록에 있다
    T.True(plan.Files.Length >= 4, "같을 때 표를 빼 버렸습니다")
    T.False(plan.HasChanges, "달라지는 것이 없는데 있다고 합니다")
}
T.Case("같은 표도 묶음에 담는다", "SR-02", CaseIdenticalTablesAreStillCarried)

; ==============================================================================
; 3. ★★ 표는 같고 HTML 만 다를 때
;
;    반영 길을 재사용하면 여기서 **아무 일도 안 한다.** 그게 이 파일이 있는 이유다.
; ==============================================================================

CaseHtmlOnlyChangeIsStillAChange() {
    p := MakePair("same", "same")
    PutText(p.Live . "\bodies\approval.html", "<p>고쳐 쓴 글</p>")
    PutText(p.Snap . "\bodies\approval.html", "<p>그 전 글</p>")

    plan := Restorer().Plan(p.Live, p.Snap)
    T.True(plan.Ok, plan.HasProp("Problem") ? plan.Problem : "")
    T.True(plan.HasChanges
        , "★★ 표가 같고 HTML 만 다른데 '달라지는 것 없음' 이라고 합니다."
        . " 되돌리기가 아무 일도 하지 않게 됩니다")
    T.Equal(plan.Html.Changed.Length, 1, "바뀐 본문을 세지 않습니다")
    T.Equal(plan.Html.Changed[1], "bodies\approval.html")

    found := false
    for f in plan.Files {
        if (f = "bodies\approval.html")
            found := true
    }
    T.True(found, "★★ 되돌릴 목록에 그 본문이 없습니다")
}
T.Case("★★ 표가 같고 HTML 만 달라도 되돌린다", "SR-03", CaseHtmlOnlyChangeIsStillAChange)

CaseHtmlMissingLiveIsAdded() {
    p := MakePair("same", "same")
    PutText(p.Snap . "\bodies\gone.html", "<p>지워진 본문</p>")

    plan := Restorer().Plan(p.Live, p.Snap)
    T.True(plan.Ok)
    T.Equal(plan.Html.Added.Length, 1, "지금 없는 본문을 '새로 놓는 것' 으로 세지 않습니다")
    T.True(plan.HasChanges)
}
T.Case("지금 없는 본문은 새로 놓는다", "SR-03", CaseHtmlMissingLiveIsAdded)

; ==============================================================================
; 4. ★★ `bodies\` 를 통째로 갈지 않는다
; ==============================================================================

CaseFilesOnlyInLiveAreKept() {
    p := MakePair("same", "same")
    ; 양쪽에 있는 것
    PutText(p.Live . "\bodies\a.html", "<p>A 지금</p>")
    PutText(p.Snap . "\bodies\a.html", "<p>A 그때</p>")
    ; ★ 지금 폴더에만 있는 것 - 아직 표가 참조하지 않는 새 본문
    PutText(p.Live . "\bodies\새로만든.html", "<p>아직 안 쓰는 본문</p>")

    plan := Restorer().Plan(p.Live, p.Snap)
    T.True(plan.Ok)

    ; 되돌릴 목록에 들어가면 안 된다 (들어가면 스냅샷에 없으니 덮이거나 지워진다)
    for f in plan.Files {
        T.False(f = "bodies\새로만든.html"
            , "★★ 그 한 벌에 없는 본문을 건드리려 합니다. 참조되지 않는 새 본문이"
            . " 말없이 사라집니다")
    }
    ; 그리고 그대로 둔다고 **사람에게 보여 줘야** 한다
    T.Equal(plan.Html.Kept.Length, 1, "그대로 두는 본문을 세지 않습니다")
    T.Equal(plan.Html.Kept[1], "bodies\새로만든.html")
    T.Contains(SnapshotRestore.Summary(plan), "그대로 둡니다"
        , "그대로 둔다는 것을 요약에서 말하지 않습니다")
}
T.Case("★★ 그 한 벌에 없는 본문은 그대로 둔다", "SR-04", CaseFilesOnlyInLiveAreKept)

; ★★ `bodies\` **밖**의 본문도 되돌린다.
;
;    CopyLiveSet 은 그런 본문도 뜬다 - 옛 bodies.csv 의 File 열이 설정 폴더 기준
;    이어서 `templates\emailBody01.html` 같은 이름이 아직 남아 있기 때문이다.
;    전에는 뿌리의 *.htm* 만 훑어서 그런 한 벌이 **되돌려도 빠졌다.**
CaseBodiesOutsideTheBodiesFolderAreCarried() {
    p := MakePair("same", "same")
    PutText(p.Snap . "\templates\emailBody01.html", "<p>그때 글</p>")
    PutText(p.Live . "\templates\emailBody01.html", "<p>지금 글</p>")

    plan := Restorer().Plan(p.Live, p.Snap)
    T.True(plan.Ok, plan.HasProp("Problem") ? plan.Problem : "")

    found := false
    for f in plan.Files {
        if (f = "templates\emailBody01.html")
            found := true
    }
    T.True(found, "★★ bodies\ 밖의 본문을 빠뜨립니다. 되돌려도 그 글은 그대로입니다")
    T.True(plan.HasChanges, "달라지는데 없다고 합니다")
}
T.Case("★★ bodies 밖의 본문도 되돌린다", "SR-04", CaseBodiesOutsideTheBodiesFolderAreCarried)

CaseNestedBodiesAreCarried() {
    p := MakePair("same", "same")
    PutText(p.Snap . "\bodies\팀A\x.html", "<p>하위 폴더 본문</p>")
    plan := Restorer().Plan(p.Live, p.Snap)
    T.True(plan.Ok)
    found := false
    for f in plan.Files {
        if (f = "bodies\팀A\x.html")
            found := true
    }
    T.True(found, "하위 폴더의 본문을 빠뜨립니다")
}
T.Case("하위 폴더의 본문도 담는다", "SR-04", CaseNestedBodiesAreCarried)

; ==============================================================================
; 5. ★★ 가려짐 - 되돌려도 읽히지 않는 자리
;
;    BodyTemplate.PathCandidates 가 `UserSetting\<파일>` 을
;    `UserSetting\bodies\<파일>` **보다 먼저** 본다.
; ==============================================================================

; 먼저 전제를 확인한다. 이 순서가 바뀌면 아래 검사는 뜻이 없다.
CasePremiseRootShadowsBodies() {
    cands := BodyTemplate.PathCandidates("C:\설정", "x.html")
    T.Equal(cands.Length, 2, "후보가 둘이 아닙니다")
    T.Equal(cands[1], "C:\설정\x.html"
        , "전제가 바뀌었습니다. 뿌리를 먼저 보지 않으면 가려짐이 생기지 않습니다")
    T.Equal(cands[2], "C:\설정\bodies\x.html")
}
T.Case("전제: 뿌리가 bodies 보다 먼저다", "SR-05", CasePremiseRootShadowsBodies)

CaseShadowedRestoreIsRefused() {
    p := MakePair("same", "same")
    PutText(p.Snap . "\bodies\approval.html", "<p>되돌리려는 글</p>")
    ; ★ 뿌리에 같은 이름이 있다 - 되돌려 놓아도 이쪽이 읽힌다
    PutText(p.Live . "\approval.html", "<p>뿌리에 있는 글</p>")

    plan := Restorer().Plan(p.Live, p.Snap)
    T.False(plan.Ok
        , "★★ 되돌려도 읽히지 않는 상태로 복원했습니다. 복원했다고 말하면서 옛 글이"
        . " 계속 쓰입니다")
    T.Contains(plan.Problem, "approval.html", "어느 파일인지 말하지 않습니다")
    T.Contains(plan.Problem, "가립니다", "무슨 일이 벌어지는지 말하지 않습니다")
    T.Contains(plan.Problem, "먼저", "왜 그런지 말하지 않습니다")
    T.Contains(plan.Problem, "아무것도 바꾸지 않았습니다", "안 바꿨다고 말하지 않습니다")
}
T.Case("★★ 가려지는 복원을 거절한다", "SR-05", CaseShadowedRestoreIsRefused)

; ★★ 하위 폴더도 가려진다.
;
;    전에 `bare` 에 `\` 가 있으면 건너뛰었다 - "하위 폴더는 뿌리에 같은 이름이 생길
;    수 없다" 는 생각이었는데 틀렸다. file_name 이 `team\a.html` 이면 후보가
;    `UserSetting\team\a.html` 과 `UserSetting\bodies\team\a.html` 이고 앞쪽이 이긴다.
CaseNestedShadowIsCaught() {
    p := MakePair("same", "same")
    PutText(p.Snap . "\bodies\team\a.html", "<p>되돌리려는 글</p>")
    ; 뿌리에 team\a.html 이 있다 - 되돌려도 이쪽이 읽힌다
    PutText(p.Live . "\team\a.html", "<p>뿌리에 있는 글</p>")

    plan := Restorer().Plan(p.Live, p.Snap)
    T.False(plan.Ok
        , "★★ 하위 폴더의 가려짐을 놓쳤습니다. 되돌렸다고 말하면서 옛 글이 계속 쓰입니다")
    T.Contains(plan.Problem, "team\a.html", "어느 파일인지 말하지 않습니다")
}
T.Case("★★ 하위 폴더의 가려짐도 잡는다", "SR-05", CaseNestedShadowIsCaught)

; 뿌리에 같은 이름이 없으면 막지 않는다 (과하게 막는지 확인)
CaseNoShadowNoRefusal() {
    p := MakePair("same", "same")
    PutText(p.Snap . "\bodies\approval.html", "<p>되돌리려는 글</p>")
    PutText(p.Live . "\다른이름.html", "<p>상관없는 파일</p>")

    plan := Restorer().Plan(p.Live, p.Snap)
    T.True(plan.Ok, "가리지 않는데 막았습니다: " . (plan.HasProp("Problem") ? plan.Problem : ""))
}
T.Case("가리지 않으면 막지 않는다", "SR-05", CaseNoShadowNoRefusal)

; 뿌리에 body 이름의 **폴더**만 있으면 본문 파일이 아니므로 가리지 않는다.
CaseDirectoryIsNotAShadow() {
    p := MakePair("same", "same")
    PutText(p.Snap . "\bodies\approval.html", "<p>되돌리려는 글</p>")
    DirCreate(p.Live . "\approval.html")

    plan := Restorer().Plan(p.Live, p.Snap)
    T.True(plan.Ok, "★ 폴더를 본문 파일로 보고 막았습니다: " . (plan.HasProp("Problem") ? plan.Problem : ""))
}
T.Case("★ 같은 이름의 폴더는 가림으로 세지 않는다", "SR-05", CaseDirectoryIsNotAShadow)

; ==============================================================================
; 6. 요약
; ==============================================================================

CaseSummarySaysBothSides() {
    p := MakePair("old", "new")
    PutText(p.Live . "\bodies\a.html", "<p>지금</p>")
    PutText(p.Snap . "\bodies\a.html", "<p>그때</p>")
    PutText(p.Live . "\bodies\남길것.html", "<p>안 건드림</p>")

    text := SnapshotRestore.Summary(Restorer().Plan(p.Live, p.Snap))
    T.Contains(text, "표", "표가 몇 장 달라지는지 말하지 않습니다")
    T.Contains(text, "본문", "본문을 몇 개 되돌리는지 말하지 않습니다")
    T.Contains(text, "그대로 둡니다", "건드리지 않는 것을 말하지 않습니다")
}
T.Case("요약이 바뀌는 것과 그대로 두는 것을 다 말한다", "SR-06", CaseSummarySaysBothSides)

CaseSummarySaysNothingChanges() {
    p := MakePair("same", "same")
    text := SnapshotRestore.Summary(Restorer().Plan(p.Live, p.Snap))
    T.Contains(text, "달라지는 것이 없습니다", "달라질 게 없다는 것을 말하지 않습니다")
}
T.Case("달라질 것이 없으면 그렇게 말한다", "SR-06", CaseSummarySaysNothingChanges)

; ==============================================================================
; 7. 받는 사람 칸 넷 (1.5.1) - 옛 모양 백업도 되돌릴 수 있고, 받는 사람 변화를 사람 단위로 보인다
; ==============================================================================

; 백업의 menus 표를 옛 모양(받는 사람 칸 둘)으로 바꿔 쓴다
WriteOldMenus(dir, rowsText) {
    PutText(dir . "\menus_current.tsv", "seq`tlevel1`tlevel2`tto_groups`tcc_groups`tbody_id`taction`ttarget`tenabled`tnote`n" . rowsText)
}

LiveParts(dir) {
    p := { Levels: [], Menus: [], Groups: [], Bodies: [] }
    for spec in [["Levels", ApprovalLevel], ["Menus", MenuRow], ["Groups", RecipientEntry], ["Bodies", BodyTemplate]] {
        t := CsvStore.ReadTable(dir . "\" . spec[2].TableName)
        for r in t.Rows
            p.%spec[1]%.Push(RowMapper.Hydrate(spec[2], r, spec[2].TableName))
    }
    return p
}

CaseOldFormatSnapshotIsMigrated() {
    p := MakePair("x", "x")
    WriteOldMenus(p.Snap, "1`tLv1 - A`tLv2 - 01`teRole1;direct@corp.example`tgrpA`tBODY1`tforward`t`t1`t`n")
    plan := Restorer().Plan(p.Live, p.Snap, "", LiveParts(p.Live))
    T.True(plan.Ok, "★ 옛 모양 백업을 되돌리지 못합니다: " . (plan.HasProp("Problem") ? plan.Problem : ""))
    row := plan.Parts.Menus[1]
    T.Equal(row.ToGroups, "eRole1")
    T.Equal(row.ToEmails, "direct@corp.example", "★ 옛 모양 백업의 주소를 주소 칸으로 옮기지 않았습니다")
    T.True(IsObject(plan.Recipients), "받는 사람 변화를 계산하지 않았습니다")
    text := SnapshotRestore.Summary(plan)
    T.Contains(text, "받는 사람이 달라지는 메뉴", "★ 되돌리기 요약에 받는 사람 변화가 없습니다")
    T.Contains(text, "더 이상 전달하지 않는 메뉴", "백업에 없는 줄은 더 이상 전달하지 않습니다")
}
T.Case("★ 옛 모양 백업을 읽어 옮기고 받는 사람 변화를 보인다", "SR-07", CaseOldFormatSnapshotIsMigrated)

CaseSnapshotWithOneEmailColumnIsRefused() {
    p := MakePair("x", "x")
    PutText(p.Snap . "\menus_current.tsv", "seq`tlevel1`tlevel2`tto_groups`tto_emails`tcc_groups`tbody_id`n1`tG`tI`teRole1`t`t`tBODY1`n")
    plan := Restorer().Plan(p.Live, p.Snap)
    T.False(plan.Ok, "★ 한 열만 있는 백업을 되돌리려 했습니다")
    T.Contains(plan.Problem, "cc_emails")
}
T.Case("to_emails · cc_emails 중 하나만 있는 백업은 거절한다", "SR-07", CaseSnapshotWithOneEmailColumnIsRefused)

; ★ 지금 본문 HTML 이 없어 실패하던 메뉴는 백업이 그 파일을 되돌리면 다시 전달된다 - 요약이 누구에게 가는지 보인다
CaseRestoredBodyFileShowsWhoReceives() {
    p := MakePair("x", "x")
    FileDelete(p.Live . "\bodies\body1.html")
    plan := Restorer().Plan(p.Live, p.Snap, "", LiveParts(p.Live))
    T.True(plan.Ok, plan.HasProp("Problem") ? plan.Problem : "")
    T.True(plan.Recipients.NowSends.Length > 0, "★ 본문 파일이 돌아와 다시 전달되는 메뉴가 보이지 않습니다")
    T.Contains(SnapshotRestore.Summary(plan), "이제 전달됩니다")
}
T.Case("★ 본문 파일만 되돌려도 다시 전달되는 메뉴를 보인다", "SR-07", CaseRestoredBodyFileShowsWhoReceives)

; 1.5.0 에서 쓰던 이름(NBSP · 주소 모양)을 바로잡은 뒤에도 그 전의 백업을 되돌릴 수 있어야 한다
CaseBackupWithOldOddGroupNamesRestores() {
    for odd in ["팀" . Chr(0xA0) . "A", "team@corp.example"] {
        p := MakePair("x", "x")
        g := CsvStore.ReadText(p.Snap . "\emailGroup_current.tsv")
        PutText(p.Snap . "\emailGroup_current.tsv", RTrim(g, "`r`n") . "`n" . odd . "`tx@corp.example`t`t`t1`n")
        plan := Restorer().Plan(p.Live, p.Snap, "", LiveParts(p.Live))
        T.True(plan.Ok, "★ 예전 이름 때문에 백업을 되돌리지 못합니다: " . (plan.HasProp("Problem") ? plan.Problem : ""))
        T.Equal(plan.Parts.Groups[plan.Parts.Groups.Length].GroupId, odd, "시험의 전제: 그 그룹이 백업에 있습니다")
    }
}
T.Case("★ 예전에 쓰던 그룹 이름이 든 백업도 되돌린다", "SR-07", CaseBackupWithOldOddGroupNamesRestores)

; ★ 지금 설정에 검증 오류가 있으면 앱은 전달을 시작하지 않는다 - 되돌리기 요약이 다시 전달되는 메뉴를 보여야 한다
CaseRestoreFromStoppedEngineShowsWhoReceives() {
    p := MakePair("x", "x")
    live := LiveParts(p.Live)
    T.False(CandidateCheck.EngineStopped(live), "시험의 전제: 멀쩡한 설정")
    live.Menus.Push(Fx.ItemExtra("1", "Broken", "Link", Map("action", "openurl", "target", "")))
    T.True(CandidateCheck.EngineStopped(live), "시험의 전제: 주소 없는 URL 메뉴는 검증 오류입니다")
    plan := Restorer().Plan(p.Live, p.Snap, "", live)
    T.True(plan.Ok, plan.HasProp("Problem") ? plan.Problem : "")
    T.True(plan.Recipients.NowSends.Length > 0, "★ 다시 전달되는 메뉴를 보이지 않습니다")
    T.Contains(SnapshotRestore.Summary(plan), "전달 기능이 꺼져 있어")
}
T.Case("★ 전달 기능이 꺼진 설정에서 되돌리면 다시 전달되는 메뉴를 보인다", "SR-07", CaseRestoreFromStoppedEngineShowsWhoReceives)

ExitApp T.Summary()
