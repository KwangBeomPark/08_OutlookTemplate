#Requires AutoHotkey v2.0

; ==============================================================================
; domain/UpdatePlan.ahk - 업데이트에 대한 모든 판단
;
; 계층: L1 순수 도메인. #Include 금지, 파일 I/O 금지, 네트워크 금지, GUI 금지.
;       ReleaseJson 과 같은 계층이다 (조립 루트가 먼저 포함한다).
;
; 왜 따로 있는가:
;   업데이트는 **네트워크가 있어야 시험할 수 있는 기능**처럼 보이지만, 틀릴 수 있는
;   자리는 대부분 판단이다 - 어떤 버전이 더 새것인가, 이 매니페스트를 믿어도 되는가,
;   어느 자산이 우리 설치 파일인가, 지금 확인할 때가 됐는가. 그 판단을 전부 여기
;   끌어내려서 가짜 응답 문자열만으로 검증한다.
;
; ★ 여기 들어오는 문자열은 전부 **네트워크에서 온 것**이다. 믿지 않는다:
;   - 버전은 x.y.z 형태만 받는다. 태그를 경로나 URL 에 그대로 붙이지 않는다
;   - 자산 이름은 승인된 이름과 **정확히** 같아야 한다 (대소문자까지)
;   - 크기는 범위 밖이면 거부한다
;   - 매니페스트는 application · version · signed 가 전부 맞아야 받는다
;
; 해시는 **파일이 그 파일인지** 확인할 뿐 출처를 인증하지 않는다. 출처 인증은
; Authenticode 서명이 하고, 그건 L2 가 OS 에 물어본다 (SPEC §7.0).
;
; 상태 · 트레이 글자는 같은 L1 의 I18n(Lang) 표에서 온다. Lang 은 루트가 만들어 넘긴다 (여기서 만들지 않는다).
; ==============================================================================

class UpdatePlan {
    ; settings.ini [Update] Channel 이 받는 값. GitHub 면 자동 확인이 켜져 있다.
    ;
    ; ★ 옛 이름은 **별칭으로 받는다** - 목록 밖이라고 경고를 올리면 사용자는 자기가
    ;   무엇을 잘못했는지 모른다. 다음 저장 때 새 이름으로 쓰인다.
    ;   - "GitHubPrivate" (1.4.0 전) -> GitHub. 받던 PC 가 조용히 멈추면 안 된다
    ;   - "LocalShare" (1.4.0 까지의 사내 공유 폴더 채널, 1.4.1 에서 지웠다) -> Off.
    ;     가져올 곳이 없어졌으므로 켜진 척하지 않는다. 창의 체크박스로 다시 켤 수 있다
    static Channels := ["Off", "GitHub"]
    static ChannelAliases := Map("githubprivate", "GitHub", "localshare", "Off")

    ; 자동 확인의 간격(시간). 설정으로 두지 않는다 - 하루 한 번이면 충분하고,
    ; 인증 없는 확인의 횟수 제한(IP 당 시간당 60회)에도 닿지 않는다.
    static CheckIntervalHours := 24

    ; 릴리즈 자산에 들어 있는 우리 설치 파일 이름 (scripts/ReleaseSafety.ps1
    ; Get-SuiteArtifactNames 가 만드는 그것). 밑줄 변형도 받는다 - 스위트의 다른 앱이
    ; 두 표기를 모두 내보낸 적이 있어서, 이름 한 글자로 업데이트가 멈추지 않게 한다.
    static ApprovedInstallerNames(version) {
        v := UpdatePlan.NormalizeVersion(version)
        return ["App08_OutlookTemplate-Setup_v" . v . ".exe"
              , "App08_OutlookTemplate_Setup_v" . v . ".exe"]
    }

    static ManifestAssetName := "build-manifest.json"

    ; 설치 파일 크기의 허용 범위. 밖이면 받지 않는다 - 0바이트 자산이나
    ; 엉뚱하게 큰 파일을 내려받느라 시간과 디스크를 쓰지 않기 위해서다.
    static MinInstallerBytes := 300000
    static MaxInstallerBytes := 200000000

    ; ==========================================================================
    ; 1. 버전
    ; ==========================================================================

    ; "v1.0.1" 도 "1.0.1" 도 받고 "1.0.1" 로 돌려준다. 다른 모양이면 던진다.
    static NormalizeVersion(tagName) {
        t := Trim(String(tagName))
        if !RegExMatch(t, "^v?([0-9]+\.[0-9]+\.[0-9]+)$", &m)
            throw Error("지원하지 않는 버전 표기입니다: " . t)
        return m[1]
    }

    static IsVersion(tagName) {
        try {
            UpdatePlan.NormalizeVersion(tagName)
            return true
        } catch {
            return false
        }
    }

    ; 컴파일된 exe 의 **네 자리** 파일 버전("1.2.0.0")을 x.y.z 로 줄인다.
    ;
    ; ★ 던지지 않고 "" 를 돌려준다. 부르는 쪽은 앱이 **뜨는 중**이고, 버전 한 줄을
    ;   못 읽은 것으로 앱이 못 뜨면 안 된다. 못 읽었다는 것은 "" 로 알린다.
    static VersionFromFileVersion(raw) {
        t := Trim(String(raw))
        ; Ahk2Exe 가 박는 모양. ;@Ahk2Exe-SetVersion 은 항상 네 자리다
        if RegExMatch(t, "^([0-9]+\.[0-9]+\.[0-9]+)\.[0-9]+$", &m)
            return m[1]
        ; 이미 세 자리면 그대로 쓴다
        if RegExMatch(t, "^[0-9]+\.[0-9]+\.[0-9]+$")
            return t
        return ""
    }

    ; "available" | "up_to_date" | "local_newer"
    ; local_newer 는 오류가 아니다. 개발 중인 빌드를 돌리고 있으면 정상이다.
    static Classify(latestVersion, currentVersion) {
        latest := UpdatePlan.NormalizeVersion(latestVersion)
        current := UpdatePlan.NormalizeVersion(currentVersion)
        cmp := VerCompare(latest, current)
        if (cmp > 0)
            return "available"
        if (cmp < 0)
            return "local_newer"
        return "up_to_date"
    }

    ; ==========================================================================
    ; 2. 채널
    ; ==========================================================================

    static IsChannel(name) {
        for one in UpdatePlan.Channels {
            if (StrCompare(one, Trim(String(name)), false) = 0)
                return true
        }
        return UpdatePlan.ChannelAliases.Has(StrLower(Trim(String(name))))
    }

    ; 설정에 적힌 채널 이름을 스키마 표기로 되돌린다. 모르는 값은 Off 다 -
    ; 알 수 없는 채널을 "아마 이거겠지" 로 고르면 안 된다.
    static NormalizeChannel(name) {
        for one in UpdatePlan.Channels {
            if (StrCompare(one, Trim(String(name)), false) = 0)
                return one
        }
        low := StrLower(Trim(String(name)))
        if UpdatePlan.ChannelAliases.Has(low)
            return UpdatePlan.ChannelAliases[low]
        return "Off"
    }

    ; 저장소 이름 "소유자/이름". 모양이 맞는 것만 주소에 들어간다.
    static ValidateRepository(spec) {
        s := Trim(String(spec))
        if !RegExMatch(s, "^([A-Za-z0-9](?:[A-Za-z0-9-]{0,38})?)/([A-Za-z0-9._-]{1,100})$", &m)
            throw Error("저장소는 소유자/이름 형태여야 합니다: " . s)
        return { Owner: m[1], Name: m[2] }
    }

    ; "소유자/이름" -> 릴리즈 페이지 주소. 모양이 틀리면 "" 를 돌려준다 (던지지 않는다).
    ;
    ; ★ 업데이트 창의 [릴리즈 페이지 열기] 와, 업데이터가 못 떴을 때 트레이가 쓴다.
    ;   주소를 글자로 이어 붙이는 일이
    ;   L1 에 있는 이유는, 설정에서 온 값이 그대로 Run 으로 가지 않게 하려는 것이다.
    ;   여기서 모양을 통과한 것만 https://github.com/<소유자>/<이름>/releases 가 된다.
    static ReleasesUrl(repository) {
        repo := Trim(String(repository))
        if (repo = "")
            return ""
        try {
            parts := this.ValidateRepository(repo)
        } catch {
            return ""
        }
        return "https://github.com/" . parts.Owner . "/" . parts.Name . "/releases"
    }

    ; ==========================================================================
    ; 3. 언제 확인하는가
    ; ==========================================================================

    ; lastStamp 가 비었거나 모양이 틀렸으면 "확인할 때" 다. 기록이 깨졌다고
    ; 영영 확인하지 않는 쪽이 더 나쁘다.
    ; 미래 시각(시계를 되돌린 PC)도 확인한다.
    static ShouldCheck(lastStamp, nowStamp, intervalHours := 24) {
        if (intervalHours <= 0)
            return true
        last := Trim(String(lastStamp))
        now := Trim(String(nowStamp))
        if !RegExMatch(last, "^[0-9]{14}$") || !RegExMatch(now, "^[0-9]{14}$")
            return true
        try {
            elapsed := DateDiff(now, last, "Hours")
        } catch {
            return true
        }
        return (elapsed < 0 || elapsed >= intervalHours)
    }

    ; ==========================================================================
    ; 4. 릴리즈 응답 읽기 (GitHub)
    ;
    ; 자산은 **API 자산 URL** 로 받는다 - 비공개 저장소는 browser_download_url 로
    ; 받을 수 없고, 공개 저장소도 같은 주소로 받으면 길이 하나다. 그래서 **자산 id**
    ; 가 필요하다 (SPEC §7.0). 이름만이 아니라 id 까지 꺼낸다.
    ; ==========================================================================

    static ParseRelease(jsonText) {
        doc := ReleaseJson.Parse(jsonText)
        if !(doc is Map)
            throw Error("릴리즈 응답의 모양이 맞지 않습니다.")
        if (!doc.Has("tag_name") || Type(doc["tag_name"]) != "String")
            throw Error("릴리즈 응답에 tag_name 이 없습니다.")

        version := UpdatePlan.NormalizeVersion(doc["tag_name"])

        assets := []
        seen := Map()
        seen.CaseSense := "On"
        if doc.Has("assets") {
            if !(doc["assets"] is Array)
                throw Error("릴리즈 응답의 assets 가 목록이 아닙니다.")
            for entry in doc["assets"] {
                if !(entry is Map) || !entry.Has("name") || Type(entry["name"]) != "String"
                    || !entry.Has("id") || Type(entry["id"]) != "Integer"
                    throw Error("릴리즈 자산의 모양이 맞지 않습니다.")
                name := entry["name"]
                if seen.Has(name)
                    throw Error("릴리즈에 같은 이름의 자산이 둘 있습니다: " . name)
                seen[name] := true
                assets.Push({ Id: entry["id"], Name: name
                    , Size: (entry.Has("size") && Type(entry["size"]) = "Integer") ? entry["size"] : 0 })
            }
        }

        return { Version: version, Assets: assets }
    }

    ; 이름이 정확히 같은 자산 하나. 없거나 둘이면 던진다.
    static FindAsset(assets, wantedName) {
        found := ""
        for one in assets {
            if (one.Name !== wantedName)        ; 대소문자까지 같아야 한다
                continue
            if IsObject(found)
                throw Error("같은 이름의 자산이 둘입니다: " . wantedName)
            found := one
        }
        if !IsObject(found)
            throw Error("릴리즈에 " . wantedName . " 이(가) 없습니다.")
        return found
    }

    ; 승인된 이름 중 **하나만** 들어 있어야 한다. 둘 다 있으면 어느 것이 진짜인지
    ; 알 수 없으므로 거부한다.
    static FindInstallerAsset(assets, version) {
        found := ""
        for wanted in UpdatePlan.ApprovedInstallerNames(version) {
            for one in assets {
                if (one.Name !== wanted)
                    continue
                if IsObject(found)
                    throw Error("설치 파일로 보이는 자산이 둘입니다.")
                found := one
            }
        }
        if !IsObject(found)
            throw Error("릴리즈에 승인된 설치 파일이 없습니다 (v" . version . ").")
        return found
    }

    ; ==========================================================================
    ; 5. build-manifest.json 읽기
    ;
    ; 릴리즈 파이프라인이 이미 이 파일을 자산으로 게시한다. 새 자산을 만들지 않는다
    ; (SPEC §7.0: 3개 파일 계약을 건드리지 않는다).
    ; ==========================================================================

    ; expectedVersion 이 비어 있으면 매니페스트가 말하는 버전을 쓴다.
    ; 주어지면(릴리즈 태그) 둘이 같아야 한다.
    static ParseManifest(manifestText, expectedVersion := "") {
        doc := ReleaseJson.Parse(manifestText)
        if !(doc is Map)
            throw Error("build-manifest.json 의 모양이 맞지 않습니다.")

        if (!doc.Has("application") || Type(doc["application"]) != "String"
            || doc["application"] !== "OutlookTemplate")
            throw Error("이 매니페스트는 다른 프로그램의 것입니다.")

        if (!doc.Has("version") || Type(doc["version"]) != "String")
            throw Error("build-manifest.json 에 version 이 없습니다.")
        version := UpdatePlan.NormalizeVersion(doc["version"])

        if (expectedVersion != "") {
            want := UpdatePlan.NormalizeVersion(expectedVersion)
            if (version !== want)
                throw Error("릴리즈 태그(v" . want . ")와 매니페스트 버전(v" . version . ")이 다릅니다.")
        }

        ; ★ 서명되지 않은 빌드는 받지 않는다. 개발 중 빌드가 실수로 올라가도
        ;   자동으로 설치되지 않게 하는 마지막 문이다.
        if (!doc.Has("signed") || doc["signed"] !== 1)
            throw Error("서명되지 않은 릴리즈입니다. 자동으로 설치하지 않습니다.")

        if (!doc.Has("artifacts") || !(doc["artifacts"] is Array))
            throw Error("build-manifest.json 에 artifacts 가 없습니다.")

        approved := UpdatePlan.ApprovedInstallerNames(version)
        selected := ""
        seen := Map()
        seen.CaseSense := "On"
        for entry in doc["artifacts"] {
            if !(entry is Map) || !entry.Has("name") || Type(entry["name"]) != "String"
                throw Error("build-manifest.json 의 artifact 모양이 맞지 않습니다.")
            name := entry["name"]
            if seen.Has(name)
                throw Error("build-manifest.json 에 같은 자산이 둘 있습니다: " . name)
            seen[name] := true

            isApproved := false
            for one in approved {
                if (name == one)
                    isApproved := true
            }
            if !isApproved
                continue
            if IsObject(selected)
                throw Error("build-manifest.json 에 설치 파일이 둘입니다.")
            selected := entry
        }

        if !IsObject(selected)
            throw Error("build-manifest.json 에 승인된 설치 파일이 없습니다 (v" . version . ").")
        if (!selected.Has("sha256") || Type(selected["sha256"]) != "String"
            || !RegExMatch(selected["sha256"], "^[0-9a-fA-F]{64}$"))
            throw Error("설치 파일의 SHA-256 이 없거나 모양이 틀렸습니다.")
        if (!selected.Has("bytes") || Type(selected["bytes"]) != "Integer")
            throw Error("설치 파일의 크기가 없습니다.")

        size := selected["bytes"]
        if (size < UpdatePlan.MinInstallerBytes || size > UpdatePlan.MaxInstallerBytes)
            throw Error("설치 파일 크기가 허용 범위를 벗어났습니다: " . size . " 바이트")

        return {
            Version: version,
            AssetName: selected["name"],
            Sha256: StrUpper(selected["sha256"]),
            Size: size
        }
    }

    ; ==========================================================================
    ; 6. 상태를 사람 말로
    ; ==========================================================================

    ; 글자는 화면 언어 표(StringsCore)에서 온다. tr 은 루트가 만든 Lang 이다 (여기서 만들지 않는다).
    ; 오류는 ErrorKey + ErrorArgs 가 있으면 그 언어로 옮기고, 없으면 ErrorMessage 를 그대로 붙인다.
    static StatusText(state, tr) {
        if !IsObject(state)
            return tr.Tr("status.unchecked")
        status := state.HasProp("Status") ? state.Status : ""
        latest := state.HasProp("LatestVersion") ? state.LatestVersion : ""
        err := state.HasProp("ErrorMessage") ? Trim(String(state.ErrorMessage)) : ""
        errKey := state.HasProp("ErrorKey") ? String(state.ErrorKey) : ""
        if (errKey != "") {
            args := (state.HasProp("ErrorArgs") && IsObject(state.ErrorArgs)) ? state.ErrorArgs : []
            err := tr.Tr(errKey, args*)
        }

        switch status {
            case "off":
                return tr.Tr("status.off")
            case "available":
                return tr.Tr("status.available", latest)
            case "up_to_date":
                return tr.Tr("status.upToDate", latest)
            case "local_newer":
                return tr.Tr("status.localNewer", latest)
            case "error":
                return (err = "") ? tr.Tr("status.error") : tr.Tr("status.errorDetail", err)
        }
        return tr.Tr("status.unchecked")
    }

    ; 확인 결과에 사람이 할 일이 있는가 (트레이에 표시를 붙일지 결정한다)
    static NeedsAttention(state) {
        if !IsObject(state) || !state.HasProp("Status")
            return false
        return (state.Status = "available")
    }

    ; 트레이 업데이트 항목의 글자. 할 일이 있을 때만 말이 달라진다.
    ;
    ; ★ 모르는 것은 말하지 않는다. 확인하지 않았거나 실패했으면 "새 버전 없음" 이 아니라
    ;   그냥 [정보 · 업데이트] 다. 상태를 말하는 글자가 틀리면 없느니만 못하다 (1.1.4 교훈).
    static TrayLabel(state, tr) {
        if UpdatePlan.NeedsAttention(state) {
            latest := state.HasProp("LatestVersion") ? Trim(String(state.LatestVersion)) : ""
            return (latest != "") ? tr.Tr("tray.updateAvail", latest) : tr.Tr("tray.updateAvailNoVer")
        }
        return UpdatePlan.DefaultTrayLabel(tr)
    }
    ; 평소 글자. 이 항목은 앱 정보와 업데이트를 함께 여는 창이다 (1.4.1).
    static DefaultTrayLabel(tr) {
        return tr.Tr("tray.update")
    }
}
