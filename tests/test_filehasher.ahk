#Requires AutoHotkey v2.0

; ==============================================================================
; test_filehasher.ahk - infra/FileHasher.ahk 검증
;
; 핵심 목적: **파일 전체**의 SHA-256 을 돌려주는지 본다. 특히 UTF-8 BOM 이 붙은
;            파일에서 앞 3바이트를 빠뜨리지 않는지.
;
; ★ 왜 이 파일이 생겼나
;
;   AHK 는 텍스트 모드("r")로 열 때 BOM 을 알아보고 **그 뒤에서** Pos 를 시작한다.
;   FileHasher 는 Pos 를 되돌리지 않고 RawRead 를 불렀으므로, BOM 이 붙은 파일의
;   해시가 **그 파일의 해시가 아니었다.**
;
;   드러나지 않은 이유는 쓰는 곳이 내려받은 설치 파일(.exe, BOM 없음) 하나였기
;   때문이다. 설정 표(.tsv)는 전부 UTF-8 BOM 이라(CsvStore 가 언제나 붙인다),
;   통합문서 왕복을 해시로 봉인하려는 순간부터 조용히 틀린다. 그래서 그 설계를
;   쓰기 **전에** 여기서 못박는다.
;
;   UpdateManager 의 FakeHasher 로는 절대 잡히지 않는다 - 가짜는 실제 바이트를
;   읽지 않기 때문이다. 이 시험은 **진짜 FileHasher** 를 본다.
;
; ★ 기대값은 전부 **바깥에서 구한 상수**다. 코드가 내놓은 값을 베껴 적으면 시험이
;   아니라 메아리가 된다.
;
; 실행: AutoHotkey64.exe tests\test_filehasher.ahk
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
#Include ..\src\infra\FileHasher.ahk

T.Init("FileHasher")

; 바이트를 그대로 쓴다.
; ★ FileAppend 의 "UTF-8" 은 BOM 을 알아서 붙이고 "UTF-8-RAW" 는 안 붙인다.
;   여기서는 바이트를 내가 정해야 하므로 RAW 로 쓰고 BOM 도 직접 넣는다.
WriteBytes(path, bytes) {
    f := FileOpen(path, "w", "UTF-8-RAW")
    if !f
        throw Error("시험 파일을 만들지 못했습니다: " . path)
    try {
        for b in bytes
            f.WriteUChar(b)
    } finally {
        f.Close()
    }
    return path
}

; ------------------------------------------------------------------------------
; 1. 알려진 상수
; ------------------------------------------------------------------------------
CaseKnownDigests() {
    dir := T.TempDir()
    T.Equal(FileHasher.Sha256(WriteBytes(dir . "\empty.bin", []))
        , "E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855"
        , "빈 파일의 SHA-256 이 알려진 값과 다릅니다")
    T.Equal(FileHasher.Sha256(WriteBytes(dir . "\abc.bin", [0x61, 0x62, 0x63]))
        , "BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD"
        , "'abc' 의 SHA-256 이 알려진 값과 다릅니다")
}
T.Case("알려진 파일이 알려진 해시를 낸다", "F-214", CaseKnownDigests)

; ------------------------------------------------------------------------------
; 2. ★★ 본론 - BOM 도 파일의 일부다
;
;   "a<TAB>b" 를 BOM 있이 / 없이 두 번 쓴다. 두 해시가 **서로 달라야** 하고,
;   둘 다 바깥에서 구한 상수와 맞아야 한다. BOM 을 건너뛰고 읽으면 두 값이
;   같아지고, BOM 없는 쪽 상수와 같아진다 - 그게 고치기 전의 모습이었다.
; ------------------------------------------------------------------------------
CaseBomIsPartOfTheFile() {
    dir := T.TempDir()
    noBom := WriteBytes(dir . "\no_bom.tsv", [0x61, 0x09, 0x62])
    withBom := WriteBytes(dir . "\with_bom.tsv", [0xEF, 0xBB, 0xBF, 0x61, 0x09, 0x62])

    hNone := FileHasher.Sha256(noBom)
    hWith := FileHasher.Sha256(withBom)

    T.Equal(hNone, "894891F8B78A9945B0AA07E70D5F71F10B1F1990AF127DE561CC0AC36024C188"
        , "BOM 없는 파일의 해시가 알려진 값과 다릅니다")

    T.False(hWith = hNone
        , "★ BOM 이 붙은 파일과 안 붙은 파일의 해시가 같습니다."
        . " BOM 3바이트를 빠뜨리고 읽고 있습니다 (file.Pos := 0 이 빠졌습니다)")

    T.Equal(hWith, "C587F6398F9ED688EB392090277F031D946C8D2CE65B98CFB95634D8CFDC5AA2"
        , "★ BOM 이 붙은 파일의 해시가 **파일 전체**의 해시와 다릅니다")
}
T.Case("★ BOM 이 해시에 들어간다", "F-214", CaseBomIsPartOfTheFile)

; ------------------------------------------------------------------------------
; 3. 맨 앞 바이트를 바꾸면 해시가 바뀐다
;
;   2번과 다른 각도다. 2번은 알려진 상수를 보고, 이건 **앞을 읽고 있다는 사실**을
;   본다. 청크 경계(64 KiB)보다 긴 파일로도 확인한다.
; ------------------------------------------------------------------------------
CaseFirstByteCountsAndChunksJoinUp() {
    path := T.TempDir() . "\full.bin"
    bytes := []
    loop 70000                       ; ChunkBytes(65536) 보다 길게 - 이어 붙이기 확인
        bytes.Push(Mod(A_Index, 251))

    WriteBytes(path, bytes)
    first := FileHasher.Sha256(path)
    T.Equal(StrLen(first), 64, "해시가 16진수 64글자가 아닙니다")

    bytes[1] := Mod(bytes[1] + 1, 251)
    WriteBytes(path, bytes)
    T.False(FileHasher.Sha256(path) = first
        , "★ 파일 맨 앞 바이트를 바꿨는데 해시가 그대로입니다. 앞을 건너뛰고 읽습니다")
}
T.Case("맨 앞 바이트까지 들어가고 청크가 이어진다", "F-214", CaseFirstByteCountsAndChunksJoinUp)

; ------------------------------------------------------------------------------
; 4. 없는 파일
; ------------------------------------------------------------------------------
CaseMissingFileThrows() {
    T.Throws(() => FileHasher.Sha256(T.TempDir() . "\nope.bin"), "파일이 없습니다"
        , "없는 파일을 조용히 통과시켰습니다")
}
T.Case("없는 파일은 던진다", "F-214", CaseMissingFileThrows)

ExitApp T.Summary()
