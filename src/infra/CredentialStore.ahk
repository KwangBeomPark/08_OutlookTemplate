#Requires AutoHotkey v2.0

; ==============================================================================
; infra/CredentialStore.ahk - Windows 자격 증명 관리자 경계
;
; 계층: L0 인프라. 다른 어떤 파일도 #Include 하지 않는다 (ARCHITECTURE.md §2.1).
;
; 왜 있는가 (SPEC §7.0-4, DEC-09):
;   업데이트 토큰은 **소스에도, exe 에도, .ini 에도, 릴리즈 자산에도 들어가지 않는다.**
;   나중에 이 저장소를 복사해 공개할 때 "지워야 할 비밀" 목록에 토큰이 아예 오르지
;   않게 하는 것이 목적이다 - 지울 것이 없으면 실수로 남길 것도 없다.
;
;   Windows 자격 증명 관리자는 사용자 계정으로 암호화해 보관하고, 다른 사용자는
;   읽지 못한다. 토큰은 저장소 하나 읽기 전용(fine-grained)으로 발급한다.
;
; ★ 이 파일을 고칠 때 지킬 것:
;   - 비밀을 **오류 메시지에 넣지 않는다.** 그 메시지는 화면과 로그로 간다
;   - 읽고 난 버퍼는 0 으로 덮는다. 프로세스 메모리에 오래 남기지 않는다
;   - 토큰을 돌려주기만 하고, 그것으로 무엇을 하는지는 모른다
;
; 저장은 **사람이 한다.** 이 앱은 토큰을 받아 적을 뿐, 어디서 만들지도 모른다.
; ==============================================================================

class CredentialStore {
    static CRED_TYPE_GENERIC := 1
    static CRED_PERSIST_LOCAL_MACHINE := 2

    ; 자격 증명 이름. 다른 앱과 겹치지 않게 접두사를 붙인다.
    static TargetFor(name) {
        n := Trim(String(name))
        if (n = "")
            throw Error("자격 증명 이름이 비어 있습니다.")
        if !RegExMatch(n, "^[A-Za-z0-9._/-]{1,120}$")
            throw Error("자격 증명 이름에 쓸 수 없는 글자가 있습니다.")
        return "App08_OutlookTemplate:" . n
    }

    ; 있으면 비밀을, 없으면 빈 문자열을. 없는 것은 오류가 아니다
    ; (토큰을 아직 넣지 않은 PC 가 정상 상태다).
    static Read(name) {
        target := CredentialStore.TargetFor(name)
        pCred := 0
        ok := DllCall("advapi32\CredReadW", "Str", target
            , "UInt", CredentialStore.CRED_TYPE_GENERIC, "UInt", 0, "Ptr*", &pCred, "Int")
        if (!ok || !pCred)
            return ""

        secret := ""
        try {
            off := CredentialStore._Offsets()
            blobSize := NumGet(pCred + off.BlobSize, "UInt")
            pBlob := NumGet(pCred + off.Blob, "Ptr")
            if (blobSize > 0 && pBlob)
                secret := StrGet(pBlob, blobSize // 2, "UTF-16")
        } finally {
            DllCall("advapi32\CredFree", "Ptr", pCred)
        }
        return secret
    }

    static Has(name) {
        return (CredentialStore.Read(name) != "")
    }

    ; 비밀을 저장한다. 같은 이름이 있으면 덮어쓴다.
    static Write(name, secret) {
        target := CredentialStore.TargetFor(name)
        value := String(secret)
        if (Trim(value) = "")
            throw Error("빈 값은 저장하지 않습니다.")

        ; 끝의 NUL 은 blob 에 넣지 않는다 (길이로 읽기 때문에 필요 없다)
        blob := Buffer(StrPut(value, "UTF-16") - 2, 0)
        StrPut(value, blob, "UTF-16")

        tName := Buffer(StrPut(target, "UTF-16"), 0)
        StrPut(target, tName, "UTF-16")

        off := CredentialStore._Offsets()
        cred := Buffer(off.Size, 0)
        NumPut("UInt", 0, cred, off.Flags)
        NumPut("UInt", CredentialStore.CRED_TYPE_GENERIC, cred, off.Type)
        NumPut("Ptr", tName.Ptr, cred, off.TargetName)
        NumPut("UInt", blob.Size, cred, off.BlobSize)
        NumPut("Ptr", blob.Ptr, cred, off.Blob)
        NumPut("UInt", CredentialStore.CRED_PERSIST_LOCAL_MACHINE, cred, off.Persist)

        ok := DllCall("advapi32\CredWriteW", "Ptr", cred, "UInt", 0, "Int")
        lastError := A_LastError

        ; 쓴 뒤에는 우리 쪽 사본을 지운다
        DllCall("RtlZeroMemory", "Ptr", blob.Ptr, "UPtr", blob.Size)

        if !ok
            throw Error("자격 증명 관리자에 저장하지 못했습니다 (오류 " . lastError . ").")
        return true
    }

    ; 없으면 false. 지우는 것이 없다고 던지지 않는다.
    static Delete(name) {
        target := CredentialStore.TargetFor(name)
        return !!DllCall("advapi32\CredDeleteW", "Str", target
            , "UInt", CredentialStore.CRED_TYPE_GENERIC, "UInt", 0, "Int")
    }

    ; CREDENTIALW 구조체의 자리. 32비트와 64비트에서 다르므로 계산한다.
    static _Offsets() {
        p := A_PtrSize
        pad := (p = 8) ? 8 : 4           ; DWORD 뒤에 붙는 정렬 폭
        targetName := 8
        comment := targetName + p
        lastWritten := comment + p
        blobSize := lastWritten + 8      ; FILETIME
        blob := blobSize + pad
        persist := blob + p
        attrCount := persist + pad
        attributes := attrCount + pad
        targetAlias := attributes + p
        userName := targetAlias + p
        return { Flags: 0, Type: 4, TargetName: targetName, Comment: comment
            , LastWritten: lastWritten, BlobSize: blobSize, Blob: blob
            , Persist: persist, AttributeCount: attrCount, Attributes: attributes
            , TargetAlias: targetAlias, UserName: userName, Size: userName + p }
    }
}
