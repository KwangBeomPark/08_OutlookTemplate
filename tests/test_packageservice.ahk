#Requires AutoHotkey v2.0

; ==============================================================================
; test_packageservice.ahk - app/PackageService.ahk 검증 (공유 파일 .otset)
;
; ★ 지키는 것
;    1. 왕복: 담은 설정과 꺼낸 설정이 같다 (표 네 장 + 본문 글). settings.ini 는 들어가지 않는다
;    2. 조금이라도 어긋난 파일은 통째로 거절한다 (잘림 · 바뀐 글자 · 줄 끝 · 모르는 이름 · 겹친 이름)
;    3. 읽기는 아무것도 쓰지 않는다
;
; 실행: AutoHotkey64.exe tests\test_packageservice.ahk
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
#Include ..\src\infra\FileHasher.ahk
#Include ..\src\infra\AppPaths.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\WorkbookSchema.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\RecipientMigration.ahk
#Include ..\src\domain\EditSession.ahk
#Include ..\src\domain\TableDiff.ahk
#Include ..\src\domain\HtmlTidy.ahk
#Include ..\src\infra\ExcelBridge.ahk
#Include ..\src\app\Repository.ahk
#Include ..\src\app\WorkbookService.ahk
#Include ..\src\app\PackageService.ahk
#Include ..\src\app\CandidateCheck.ahk
#Include ..\src\app\SettingsPublisher.ahk
#Include ..\src\app\SnapshotRestore.ahk
#Include ..\src\app\SettingsSnapshots.ahk
#Include ..\src\app\SettingsChanges.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("PackageService")

NewDir() {
    dir := T.TempDir()
    DirCopy(A_ScriptDir . "\fixtures\full_example", dir, true)
    return dir
}
PartsOf(dir) {
    repo := Repository(dir)
    repo.Load()
    return repo.Parts()
}
Pack(dir, parts := "") {
    path := T.TempDir() . "\share.otset"
    res := PackageService().Create(IsObject(parts) ? parts : PartsOf(dir), dir, path, Lang("ko"))
    T.True(res.Ok, res.Ok ? "" : res.Problem)
    return path
}
Read(path) => PackageService().ReadCandidate(path, Lang("ko"))
WriteRaw(path, files) => CsvStore.WriteBytesAtomic(path, PackageService.Encode(files))
Body(id, file, on := "1") => RowMapper.Hydrate(BodyTemplate, Map("body_id", id, "file_name", file, "enabled", on), BodyTemplate.TableName)

CaseRoundTrip() {
    dir := NewDir()
    FileAppend("[App]`nProfile=SECRET-PROFILE`n", dir . "\settings.ini", "UTF-8")
    CsvStore.WriteTextAtomic(dir . "\bodies\body1.html", "<p>안녕 za" . Chr(0x17C) . " " . Chr(0x1F600) . "</p>`r`n둘째 줄")
    parts := PartsOf(dir)
    path := Pack(dir, parts)
    got := Read(path)
    T.True(got.Ok, got.Ok ? "" : got.Problem)
    diff := TableDiff.Compare(parts, got.Parts, Lang("ko"))
    T.False(diff.HasChanges, "★ 왕복했더니 표가 달라졌습니다: " . diff.Summary)
    T.Equal(got.Fingerprint, FileHasher.Sha256(path))
    T.True(got.Html.Length > 0)
    for one in got.Html
        T.Equal(one.Text, CsvStore.ReadText(dir . "\bodies\" . one.FileName), "★ 본문 글이 달라졌습니다: " . one.FileName)
    T.False(InStr(FileRead(path, "UTF-8"), "SECRET-PROFILE") > 0, "★★ 이 PC 설정이 공유 파일에 들어갔습니다")
}
T.Case("★★ 왕복: 표와 본문이 그대로이고 이 PC 설정은 담지 않는다", "PKG-01", CaseRoundTrip)

CaseUnusedHtmlStaysHome() {
    dir := NewDir()
    CsvStore.WriteTextAtomic(dir . "\bodies\draft.html", "ONLY-FOR-ME")
    T.False(InStr(FileRead(Pack(dir), "UTF-8"), "ONLY-FOR-ME") > 0, "★ 쓰지 않는 HTML 이 들어갔습니다")
}
T.Case("★ 본문 목록에 없는 HTML 은 담지 않는다", "PKG-01", CaseUnusedHtmlStaysHome)

CaseAnyDamageIsRefused() {
    path := Pack(NewDir())
    whole := CsvStore.ReadBytes(path)
    bad := T.TempDir() . "\bad.otset"
    Refused(buf, what) {
        CsvStore.WriteBytesAtomic(bad, buf)
        got := Read(bad)
        T.False(got.Ok, "★★ 손상된 파일을 받았습니다: " . what)
        T.True(StrLen(got.HasProp("Problem") ? got.Problem : "") > 10, what)
    }
    step := Max(1, whole.Size // 60)
    n := 0, at := 0
    while (at < whole.Size) {
        cut := Buffer(at)
        if at
            DllCall("RtlMoveMemory", "Ptr", cut, "Ptr", whole, "UPtr", at)
        Refused(cut, "앞 " . at . "바이트만")
        flip := Buffer(whole.Size)
        DllCall("RtlMoveMemory", "Ptr", flip, "Ptr", whole, "UPtr", whole.Size)
        NumPut("UChar", NumGet(flip, at, "UChar") ^ 1, flip, at)
        Refused(flip, at . "번째 바이트가 바뀜")
        at += step, n++
    }
    T.True(n > 50, "시험 준비: 바꿔 본 자리가 너무 적습니다")
    more := Buffer(whole.Size + 1, 10)
    DllCall("RtlMoveMemory", "Ptr", more, "Ptr", whole, "UPtr", whole.Size)
    Refused(more, "끝에 한 글자가 더 붙음")
    text := StrGet(whole, whole.Size, "UTF-8")
    Refused(PackageService._Bytes(StrReplace(StrReplace(text, "`r`n", "`n"), "`n", "`r`n")), "줄 끝이 바뀜")
}
T.Case("★★ 잘리거나 한 글자라도 바뀐 파일은 통째로 거절한다", "PKG-02", CaseAnyDamageIsRefused)

CaseOnlyTheExpectedFilesAreAccepted() {
    path := Pack(NewDir())
    files := PackageService.Decode(CsvStore.ReadBytes(path))
    bad := T.TempDir() . "\bad.otset"
    WriteRaw(bad, files)
    T.True(Read(bad).Ok, "시험 준비: 손대지 않은 것은 읽혀야 합니다")
    for extra in ["..\evil.html", "C:\evil.html", "settings.ini", "bodies\none.html", "bodies\..\x.html", "presets\a.html", files[1].Rel] {
        list := files.Clone()
        list.Push({ Rel: extra, Text: "x" })
        WriteRaw(bad, list)
        T.False(Read(bad).Ok, "★★ 담기로 한 것이 아닌 파일을 받았습니다: " . extra)
    }
    for i, one in files {
        list := files.Clone()
        list.RemoveAt(i)
        WriteRaw(bad, list)
        T.False(Read(bad).Ok, "★★ 빠진 파일이 있는데 받았습니다: " . one.Rel)
    }
}
T.Case("★★ 모르는 이름 · 겹친 이름 · 빠진 파일은 거절한다", "PKG-02", CaseOnlyTheExpectedFilesAreAccepted)

; 이름을 다듬으면 같아지는 것도, 지문은 맞는데 글이 아닌 것도 받지 않는다 (8묶음 네온 1라운드)
CaseNamesAndTextAreTakenLiterally() {
    path := Pack(NewDir()), bad := T.TempDir() . "\bad.otset"
    files := PackageService.Decode(CsvStore.ReadBytes(path))
    for i, one in files {
        for name in ["..\" . one.Rel, ".\" . one.Rel, StrReplace(one.Rel, "\", "/") . "."] {
            list := files.Clone(), list[i] := { Rel: name, Text: one.Text }
            WriteRaw(bad, list)
            T.False(Read(bad).Ok, "★★ " . name)
        }
    }
    Raw(bytes) {
        whole := Buffer(bytes.Length)
        for i, b in bytes
            NumPut("UChar", b, whole, i - 1)
        head := PackageService.Magic . "`t1`nfile`tmenus_current.tsv`t" . whole.Size . "`t" . FileHasher.Sha256Of(whole) . "`n"
        first := PackageService._Bytes(head), last := PackageService._Bytes("`nend`t1`n")
        out := Buffer(first.Size + whole.Size + last.Size), at := 0
        for part in [first, whole, last] {
            DllCall("RtlMoveMemory", "Ptr", out.Ptr + at, "Ptr", part, "UPtr", part.Size)
            at += part.Size
        }
        return PackageService.Decode(out)
    }
    T.Equal(Raw([0x61, 0x62])[1].Text, "ab", "시험 준비")
    ; 머리 줄에 숨긴 것도 같다
    whole := CsvStore.ReadBytes(path), at := StrLen(PackageService.Magic) + 2
    for junk in [0, 0xFF] {
        more := Buffer(whole.Size + 1)
        DllCall("RtlMoveMemory", "Ptr", more, "Ptr", whole, "UPtr", at)
        NumPut("UChar", junk, more, at)
        DllCall("RtlMoveMemory", "Ptr", more.Ptr + at + 1, "Ptr", whole.Ptr + at, "UPtr", whole.Size - at)
        CsvStore.WriteBytesAtomic(bad, more)
        T.False(Read(bad).Ok, "★ 첫 줄 끝에 숨은 바이트가 있는데 받았습니다: " . junk)
    }
    T.Throws(() => Raw([0x61, 0xB3, 0x62]), , "★ UTF-8 이 아닌 글을 받았습니다")
    T.Throws(() => Raw([0x61, 0xF0, 0x9F, 0x98]), , "★ 끝이 잘린 글자를 다른 글자로 바꿔 받았습니다")    ; 바꿔도 길이가 같다
    T.Throws(() => Raw([0x61, 0, 0x62]), , "★ 가운데서 잘리는 글을 받았습니다")
}
T.Case("★★ 이름은 적힌 그대로 보고, 글이 아닌 내용은 거절한다", "PKG-02", CaseNamesAndTextAreTakenLiterally)

; 꺼 둔 본문의 글이 통째로 빠져도 파일 수가 안 맞아 알아챈다
CaseTheCountIsChecked() {
    text := StrGet(CsvStore.ReadBytes(Pack(NewDir())), "UTF-8")
    bad := T.TempDir() . "\bad.otset"
    n := PackageService.Decode(PackageService._Bytes(text)).Length
    CsvStore.WriteBytesAtomic(bad, PackageService._Bytes(StrReplace(text, "`nend`t" . n . "`n", "`nend`t" . (n + 1) . "`n")))
    T.False(Read(bad).Ok, "★ 파일 수가 다른데 받았습니다")
}
T.Case("★ 끝에 적힌 파일 수가 다르면 거절한다", "PKG-02", CaseTheCountIsChecked)

; 첫 줄만 맞는 아주 큰 파일은 읽지 않고, 만들 때도 같은 한계를 지킨다
CaseTooBigIsRefusedBothWays() {
    was := PackageService.MaxBytes, dir := NewDir(), path := Pack(dir), old := FileGetSize(path)
    try {
        PackageService.MaxBytes := old - 1
        T.Equal(Read(path).Problem, Lang("ko").Tr("wb.pkgTooBig", (old - 1) // 1048576))
        T.False(PackageService().Create(PartsOf(dir), dir, path, Lang("ko")).Ok, "★ 앱이 못 읽을 파일을 만들었습니다")
        PackageService.MaxBytes := old
        T.True(Read(path).Ok)
    } finally {
        PackageService.MaxBytes := was
    }
}
T.Case("★ 한계를 넘는 파일은 읽지도 만들지도 않는다", "PKG-03", CaseTooBigIsRefusedBothWays)

CaseHeadTellsWhatIsWrong() {
    path := T.TempDir() . "\x.otset", ko := Lang("ko")
    for head, key in Map("<html>", "wb.pkgNotOurs", "", "wb.pkgNotOurs", "PK" . Chr(3) . Chr(4), "wb.pkgNotOurs"
        , PackageService.Magic . "`t2", "wb.pkgNewer", PackageService.Magic . "`t2`tmore", "wb.pkgNewer"
        , PackageService.Magic . "`t0", "wb.pkgDamaged", PackageService.Magic . "`t1`tmore", "wb.pkgDamaged", PackageService.Magic . "`tx", "wb.pkgDamaged") {
        CsvStore.WriteBytesAtomic(path, PackageService._Bytes(head . "`nend`t0`n"))
        T.Equal(Read(path).Problem, ko.Tr(key), head)
    }
    CsvStore.WriteBytesAtomic(path, Buffer(0))
    T.Equal(Read(path).Problem, ko.Tr("wb.pkgNotOurs"), "빈 파일")
    T.Contains(Read(path . ".none").Problem, ".none")
}
T.Case("다른 파일 · 새 판의 파일은 그렇게 말한다", "PKG-03", CaseHeadTellsWhatIsWrong)

CaseBodiesThatCannotGoIn() {
    dir := NewDir(), path := T.TempDir() . "\x.otset"
    CsvStore.WriteBytesAtomic(path, PackageService._Bytes("old"))
    Try_(id, file, on := "1") {
        parts := PartsOf(dir), parts.Bodies.Push(Body(id, file, on))
        return PackageService().Create(parts, dir, path, Lang("ko"))
    }
    res := Try_("GONE", "gone.html")
    T.False(res.Ok, "★ 켜 둔 본문의 HTML 이 없는데 만들었습니다")
    T.Contains(res.Problem, "GONE")
    CsvStore.WriteTextAtomic(dir . "\bodies\memo.txt", "x")
    T.False(Try_("MEMO", "memo.txt").Ok)
    T.Equal(FileRead(path, "UTF-8"), "old", "★ 실패했는데 있던 파일을 바꿨습니다")
    ; 꺼 둔 본문은 파일이 없어도 된다 - 받는 쪽도 그대로 읽는다
    T.True(Try_("GONE", "gone.html", "0").Ok)
    got := Read(path)
    T.True(got.Ok, got.Ok ? "" : got.Problem)
}
T.Case("★ 켜 둔 본문의 글이 없으면 만들지 않고, 있던 파일은 그대로다", "PKG-04", CaseBodiesThatCannotGoIn)

CaseSameNameInTwoPlaces() {
    ; a.html 과 bodies\a.html 은 이 PC 에서 다른 파일일 수 있다. 엔진은 설정 폴더 바로 아래를 먼저 읽는다
    dir := NewDir(), path := T.TempDir() . "\x.otset"
    CsvStore.WriteTextAtomic(dir . "\two.html", "위")
    CsvStore.WriteTextAtomic(dir . "\bodies\two.html", "아래")
    parts := PartsOf(dir), parts.Bodies.Push(Body("A", "two.html"))
    T.True(PackageService().Create(parts, dir, path, Lang("ko")).Ok)
    for one in Read(path).Html {
        if (one.BodyId = "A")
            T.Equal(one.Text, "위", "★★ 전달할 때 읽는 글이 아닌 것을 담았습니다")
    }
    parts.Bodies.Push(Body("B", "bodies\two.html"))
    res := PackageService().Create(parts, dir, path, Lang("ko"))
    T.False(res.Ok, "★★ 다른 글 하나를 조용히 버렸습니다")
    T.Contains(res.Problem, "bodies\two.html")
}
T.Case("★★ 전달할 때 읽는 그 글을 담고, 이름이 겹치면 멈춘다", "PKG-04", CaseSameNameInTwoPlaces)

CaseHashOfBufferMatchesFile() {
    path := T.TempDir() . "\h.bin"
    for size in [0, 1, 65536, 65537, 200001] {
        buf := Buffer(size, 0xEF)
        CsvStore.WriteBytesAtomic(path, buf)
        T.Equal(FileGetSize(path), size, "바이트를 그대로 쓰지 않았습니다")
        T.Equal(FileHasher.Sha256Of(buf), FileHasher.Sha256(path), size . "바이트")
    }
}
T.Case("메모리와 파일의 지문이 같다", "PKG-05", CaseHashOfBufferMatchesFile)

ExitApp T.Summary()
