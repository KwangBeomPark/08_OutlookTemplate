#Requires AutoHotkey v2.0

; ==============================================================================
; infra/FileHasher.ahk - 파일의 SHA-256
;
; 계층: L0 인프라. 다른 어떤 파일도 #Include 하지 않는다 (ARCHITECTURE.md §2.1).
;
; 출처: 02_SwiftDeck 의 같은 코드. 스위트가 같은 매니페스트를 읽으므로 해시도 같은
;       방식으로 구한다.
;
; ★ 해시는 **파일이 그 파일인지** 확인할 뿐이다. 출처를 인증하지 않는다.
;   매니페스트와 설치 파일을 같은 곳에서 받았다면, 둘 다 바꿔치기한 공격자는
;   해시도 맞춰 놓는다. 출처 인증은 Authenticode 서명이 하고, 그건
;   UpdateManager 가 OS 에 물어본다 (SPEC §7.0-2).
;
; 통째로 읽지 않고 64 KiB 씩 흘려 넣는다. 설치 파일이 수십 MB 라 메모리에
; 다 올릴 이유가 없다.
; ==============================================================================

class FileHasher {
    static ChunkBytes := 65536

    ; 대문자 16진수 64글자를 돌려준다.
    static Sha256(filePath) {
        if (FileExist(filePath) = "")
            throw I18n.Err("dom.fhNoFile", filePath)
        file := FileOpen(filePath, "r")
        if !file
            throw I18n.Err("dom.fhOpenFail", filePath)
        try {
            ; ★★ **BOM 을 빠뜨리고 해시하고 있었다.**
            ;
            ;    AHK 는 텍스트 모드("r")로 열 때 BOM 을 알아보고 **그 뒤에서**
            ;    Pos 를 시작한다. 그래서 RawRead 를 바로 부르면 UTF-8 BOM 이 붙은
            ;    파일의 앞 3바이트가 해시에 들어가지 않는다. 즉 이 함수가 돌려준
            ;    값은 **그 파일의 SHA-256 이 아니었다.**
            ;
            ;    지금까지 드러나지 않은 이유: 쓰는 곳이 내려받은 설치 파일(.exe)
            ;    검증 하나뿐이고 exe 에는 BOM 이 없다. 그런데 설정 표(.tsv)는
            ;    **전부 UTF-8 BOM** 이다 (CsvStore.WriteTextAtomic 이 언제나 붙인다).
            ;    그것을 봉인하려는 순간부터 조용히 틀린 값이 된다.
            ;
            ;    같은 함정을 CsvStore.ReadBytes 가 이미 겪고 주석까지 달아 두었다.
            ;    그 쪽은 Pos 를 되돌려 피했는데 이 쪽은 안 하고 있었다.
            file.Pos := 0
            chunk := Buffer(FileHasher.ChunkBytes, 0)
            return this._Digest(() => file.RawRead(chunk, chunk.Size), chunk)
        } finally {
            file.Close()
        }
    }

    ; 메모리에 있는 바이트의 SHA-256. 같은 내용의 파일과 같은 값이다.
    static Sha256Of(buf) {
        left := buf.Size
        return this._Digest(() => (size := left, left := 0, size), buf)
    }

    ; read 를 부를 때마다 chunk 에 채운 바이트 수를 받는다. 0 이면 끝이다.
    static _Digest(read, chunk) {
        hAlgorithm := 0
        hHash := 0
        status := DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &hAlgorithm
            , "WStr", "SHA256", "Ptr", 0, "UInt", 0, "UInt")
        if (status != 0)
            throw Error("Could not open SHA-256 (" . status . ").")

        try {
            objectLen := Buffer(4, 0)
            digestLen := Buffer(4, 0)
            got := 0
            status := DllCall("bcrypt\BCryptGetProperty", "Ptr", hAlgorithm, "WStr", "ObjectLength"
                , "Ptr", objectLen.Ptr, "UInt", objectLen.Size, "UInt*", &got, "UInt", 0, "UInt")
            if (status != 0)
                throw Error("Could not read the SHA-256 object size (" . status . ").")
            status := DllCall("bcrypt\BCryptGetProperty", "Ptr", hAlgorithm, "WStr", "HashDigestLength"
                , "Ptr", digestLen.Ptr, "UInt", digestLen.Size, "UInt*", &got, "UInt", 0, "UInt")
            if (status != 0)
                throw Error("Could not read the SHA-256 digest size (" . status . ").")

            hashObject := Buffer(NumGet(objectLen, 0, "UInt"), 0)
            digest := Buffer(NumGet(digestLen, 0, "UInt"), 0)
            status := DllCall("bcrypt\BCryptCreateHash", "Ptr", hAlgorithm, "Ptr*", &hHash
                , "Ptr", hashObject.Ptr, "UInt", hashObject.Size, "Ptr", 0, "UInt", 0, "UInt", 0, "UInt")
            if (status != 0)
                throw Error("Could not start SHA-256 (" . status . ").")

            while (size := read.Call()) {
                status := DllCall("bcrypt\BCryptHashData", "Ptr", hHash, "Ptr", chunk.Ptr
                    , "UInt", size, "UInt", 0, "UInt")
                if (status != 0)
                    throw Error("SHA-256 computation failed (" . status . ").")
            }

            status := DllCall("bcrypt\BCryptFinishHash", "Ptr", hHash, "Ptr", digest.Ptr
                , "UInt", digest.Size, "UInt", 0, "UInt")
            if (status != 0)
                throw Error("Could not finish SHA-256 (" . status . ").")

            out := ""
            loop digest.Size
                out .= Format("{:02X}", NumGet(digest, A_Index - 1, "UChar"))
            return out
        } finally {
            if hHash
                DllCall("bcrypt\BCryptDestroyHash", "Ptr", hHash)
            if hAlgorithm
                DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", hAlgorithm, "UInt", 0)
        }
    }

    ; 시간이 일정한 비교. 해시 비교에서 빠져나오는 시점으로 정보가 새지 않게 한다.
    ; (여기서는 실익이 크지 않지만, 비밀 비교의 습관을 깨지 않는다)
    static Equal(left, right) {
        a := StrUpper(Trim(String(left)))
        b := StrUpper(Trim(String(right)))
        if (StrLen(a) != StrLen(b))
            return false
        diff := 0
        loop StrLen(a)
            diff |= (Ord(SubStr(a, A_Index, 1)) ^ Ord(SubStr(b, A_Index, 1)))
        return (diff = 0)
    }
}
