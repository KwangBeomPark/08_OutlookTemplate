#Requires AutoHotkey v2.0

; ==============================================================================
; infra/HttpClient.ahk - 이 앱이 네트워크로 나가는 **유일한** 자리
;
; 계층: L0 인프라. 다른 어떤 파일도 #Include 하지 않는다 (ARCHITECTURE.md §2.1).
;       무엇을 받아오는지 모른다. URL 과 헤더를 받아 바이트를 돌려줄 뿐이다.
;
; ★ 비공개 저장소의 자산을 받을 때 꼭 지켜야 하는 것 (SPEC §7.0):
;
;   GitHub 의 자산 API 는 objects.githubusercontent.com 으로 302 를 보낸다.
;   WinHttp 가 **자동으로 따라가면서 Authorization 헤더를 스토리지 서버까지
;   같이 들고 간다.** 스토리지 서버는 자체 서명 인증을 쿼리로 받기 때문에,
;   거기에 Bearer 토큰까지 붙으면 "인증이 둘" 이라며 거부한다.
;
;   그래서 자동 리다이렉트를 끄고(Option[6] := false), Location 을 꺼내
;   **Authorization 을 뺀 2단계 요청**으로 받는다. 이 파일이 그것을 한다.
;
; ★ 토큰은 여기를 지나가지만 **어디에도 남기지 않는다.** 오류 메시지에 헤더 값을
;   넣지 않는다 - 그 메시지는 사용자 화면과 로그로 간다.
;
; 타임아웃을 짧게 잡는다. 네트워크가 죽은 날에도 Win+Shift+Z 가 멈추면 안 된다.
; ==============================================================================

class HttpClient {
    ; WinHttpRequestOption_EnableRedirects
    static OptEnableRedirects := 6

    ; 되돌림을 뜻하는 상태 코드
    static RedirectCodes := [301, 302, 303, 307, 308]

    _userAgent := "OutlookTemplate-Updater"
    _connectMs := 3000      ; SPEC §7.0: 연결 3초
    _receiveMs := 5000      ;            수신 5초

    __New(userAgent := "", connectMs := 0, receiveMs := 0) {
        if (Trim(String(userAgent)) != "")
            this._userAgent := Trim(String(userAgent))
        if (connectMs > 0)
            this._connectMs := connectMs
        if (receiveMs > 0)
            this._receiveMs := receiveMs
    }

    ; https 만 나간다. http 로 받은 설치 파일은 중간에서 바꿔칠 수 있다.
    static AssertHttps(url) {
        u := Trim(String(url))
        if !RegExMatch(u, "i)^https://[^\s]+$")
            throw Error("https 주소만 받을 수 있습니다.")
        return u
    }

    ; 문자열 응답 (릴리즈 JSON · 매니페스트).
    ; headers: Map(이름 -> 값). 없으면 아무것도 붙이지 않는다.
    ;
    ; 자산으로 올라간 build-manifest.json 도 이 길로 온다. 자산은 **글자든 바이트든
    ; 똑같이 리다이렉트되므로**, 여기서도 2단계 요청을 거친다.
    GetText(url, headers := "") {
        req := this._Fetch(url, headers, false)
        return req.ResponseText
    }

    ; 파일로 받는다. 받은 바이트 수를 돌려준다.
    DownloadToFile(url, destPath, headers := "") {
        req := this._Fetch(url, headers, true)
        body := req.ResponseBody
        stream := ComObject("ADODB.Stream")
        try {
            stream.Type := 1                 ; adTypeBinary
            stream.Open()
            stream.Write(body)
            size := stream.Size
            stream.SaveToFile(destPath, 2)   ; adSaveCreateOverWrite
        } finally {
            try stream.Close()
        }
        return size
    }

    ; --------------------------------------------------------------------------
    ; 내부
    ; --------------------------------------------------------------------------

    ; 한 번 보내고, 되돌림이면 **Authorization 을 떼고** 한 번 더 간다.
    ; 두 번까지만 따라간다 - 무한 되돌림에 갇히지 않기 위해서다.
    _Fetch(url, headers, binary) {
        req := this._Open(url, headers, binary)
        this._Send(req)
        status := req.Status
        if (status = 401 || status = 403)
            throw this._AuthError(status)

        if this._IsRedirect(status) {
            location := ""
            try location := req.GetResponseHeader("Location")
            if (Trim(String(location)) = "")
                throw Error("서버가 " . status . " 로 되돌렸지만 갈 곳을 알려주지 않았습니다.")

            ; ★ 2단계: 토큰을 **빼고** 간다. 스토리지 서버는 URL 안의 서명으로
            ;   인증하므로, Authorization 이 함께 가면 "인증이 둘" 이라며 거부된다.
            req := this._Open(location, this._WithoutAuthorization(headers), binary)
            this._Send(req)
            status := req.Status
            if (status = 401 || status = 403)
                throw this._AuthError(status)
            if this._IsRedirect(status)
                throw Error("서버가 계속 다른 곳으로 되돌립니다. 중단했습니다.")
        }

        if (status != 200) {
            ; 상태 번호를 달아 둔다. 404 의 뜻은 부르는 쪽이 안다
            ; (릴리즈가 아직 없다 / 비공개 저장소다).
            err := Error("서버가 HTTP " . status . " 를 돌려줬습니다.")
            err.Status := status
            throw err
        }
        return req
    }

    _Open(url, headers, binary) {
        safe := HttpClient.AssertHttps(url)
        req := ComObject("WinHttp.WinHttpRequest.5.1")
        ; 해석 · 연결 · 보내기 · 받기
        req.SetTimeouts(this._connectMs, this._connectMs, this._connectMs
            , binary ? (this._receiveMs * 12) : this._receiveMs)
        req.Open("GET", safe, false)

        ; ★★ 자동 리다이렉트를 끈다. 이 한 줄이 없으면 토큰이 스토리지 서버로 샌다.
        ;
        ;   예전에는 `try` 한 줄이었다. 그러면 옵션 설정이 실패해도 조용히 지나가고,
        ;   WinHttp 가 302 를 알아서 따라가면서 Authorization 헤더를 그대로 들고 간다.
        ;   **전형적인 fail-open** 이다 — 보호 장치가 꺼졌는데 아무도 모른다.
        ;
        ;   끄지 못할 거면 **보내지 않는다.** 못 받는 것은 고칠 수 있고,
        ;   새나간 토큰은 못 주워 담는다.
        try {
            req.Option[HttpClient.OptEnableRedirects] := false
        } catch as optErr {
            throw Error("안전하게 요청할 수 없어 중단했습니다."
                . "`n`n자동 리다이렉트를 끄지 못했습니다. 그대로 보내면 인증 토큰이"
                . " 다른 서버로 전달될 수 있습니다."
                . "`n`n" . optErr.Message)
        }

        req.SetRequestHeader("User-Agent", this._userAgent)
        if IsObject(headers) {
            for name, value in headers
                req.SetRequestHeader(name, value)
        }
        return req
    }

    _Send(req) {
        try {
            req.Send()
        } catch as err {
            ; 여기에는 헤더를 넣지 않는다. 토큰이 메시지에 섞이면 안 된다.
            throw Error("서버에 연결하지 못했습니다. 네트워크나 VPN 을 확인해 주세요.")
        }
    }

    _IsRedirect(status) {
        for code in HttpClient.RedirectCodes {
            if (status = code)
                return true
        }
        return false
    }

    _WithoutAuthorization(headers) {
        out := Map()
        if IsObject(headers) {
            for name, value in headers {
                if (StrCompare(name, "Authorization", false) = 0)
                    continue
                out[name] := value
            }
        }
        return out
    }

    ; 권한 문제는 따로 구분한다. "확인 실패" 로 뭉뚱그리면 토큰이 만료된 것을
    ; 모르고 네트워크 탓만 하게 된다 (SPEC §7.0-5).
    _AuthError(status) {
        err := Error("접근이 거부되었습니다 (HTTP " . status . ")."
            . "`n`n토큰이 만료되었거나 저장소 읽기 권한이 없습니다.")
        err.IsAuthFailure := true
        err.Status := status
        return err
    }
}
