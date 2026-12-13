# 사용자 설정 백업·검증·복원 (App08 Outlook Template)

앱의 표시 이름, 설치 식별자와 기존 단축키는 유지합니다. 설정 위치의 기준은 앱이 실제 사용하는 `UserSetting` 폴더입니다.

---

## 백업 범위

- 기본 설치: `%LOCALAPPDATA%/Programs/OutlookTemplate/UserSetting`
- 포터블 실행: `<실행파일폴더>/UserSetting` (설정은 언제나 exe 옆에 있습니다)
- 포함 파일 (v1.3.0 기준):

  ```
  UserSetting\
    AppSetting.xlsx           ★ 설정의 원본. 사용자가 고치는 곳 (1.3.0 에서는 설정.xlsx)
    menuLevel_current.tsv     결재 단계      ┐
    menus_current.tsv         메뉴 항목      │ 앱이 만들어 쓰는 파일.
    emailGroup_current.tsv    수신자 그룹    │ 사람이 고치지 않습니다
    bodies_current.tsv        본문 서식      ┘
    bodies\                   본문 HTML (통합문서에 들어가지 않습니다)
    settings.ini              이 PC 설정 (타이밍 · 프로필 · 갱신 채널)
    .ot-state\
      pending.tsv             하던 일. 있으면 끝나지 않은 것입니다
      applied.tsv             마지막으로 성공한 적용 기록
      staging\<작업id>\       검증까지 끝난 네 장
    presets\
      _asinstalled\           공장 상태 한 벌 (앱이 만듭니다)
      _snapshots\<날짜시각>\  덮어쓰기 직전에 앱이 남긴 한 벌 (최신 10벌)
  ```

### ★ v1.3.0 부터 원본은 통합문서입니다

`AppSetting.xlsx` 가 사용자가 고치는 **원본**이고, `*_current.tsv` 는 앱이 그것을 읽어
만들어 쓰는 파일입니다. **`.tsv` 를 손으로 고치지 마세요** — 다음 [엑셀에서
읽어오기] 때 통합문서 내용으로 덮입니다.

**통합문서가 백업에 꼭 들어가야 합니다.** 그래서 `UserSetting` 안에 두었고, 아래
백업 명령이 함께 담습니다. `.ot-state` 도 함께 담깁니다 — 끊긴 작업을 수습할 때
필요합니다.

★ **엑셀이 통합문서를 열어 둔 동안에는 백업하지 마세요.** 엑셀이 파일을 쥐고 있어서
빠질 수 있습니다. 엑셀을 닫고 하십시오. (`~$AppSetting.xlsx` 같은 잠금 표시 파일이 보이면
아직 열려 있는 것입니다)

> 이름 붙인 프리셋(`presets\<표>\`)은 v1.3.0 에서 **쓰지 않습니다.** "표 하나만
> 바꿔 받기" 는 통합문서에서 시트를 복사해 붙이는 일이 됐습니다. 전에 만들어 두신
> 파일은 지우지 않으니 그대로 남아 있습니다.

> 옛 쉼표 형식(`menus.csv` 등)은 **v1.2.0 부터** 읽지 않습니다. 설정 폴더에 남아
> 있으면 앱이 시작할 때 한 번 물어보고 휴지통으로 치워 줍니다.

### 백업과 스냅샷은 범위가 다릅니다

둘을 섞으면 "되돌렸는데 왜 그대로지" 가 됩니다.

| | 담는 것 | 담지 않는 것 |
| :--- | :--- | :--- |
| **이 문서의 백업** (`Manage-UserData.ps1`) | `UserSetting` **전체** — `AppSetting.xlsx` · 표 · `bodies\` · `settings.ini` · `.ot-state\` · `presets\` 까지 | — |
| **앱의 자동 스냅샷** (`presets\_snapshots\`) | 표 네 장 · `bodies\` · 설정 폴더 기준으로 적어 둔 본문 | **`settings.ini` 와 `AppSetting.xlsx` 는 들어가지 않습니다** |

★ 스냅샷으로 되돌리면 **표와 본문은 돌아오지만 통합문서는 그대로**입니다. 그 뒤에
[엑셀에서 읽어오기] 를 누르면 통합문서 내용으로 다시 덮이므로, 되돌린 상태를
유지하시려면 [엑셀에서 편집하기] 로 통합문서를 다시 만드십시오.

즉 `Tab` 횟수나 Outlook 프로필 같은 **이 PC 설정은 스냅샷으로 되돌아오지 않습니다.**
그것까지 지키려면 이 문서의 백업을 쓰십시오.

`_asinstalled\` 는 앱이 다시 만들 수 있으므로 꼭 보관하지 않아도 됩니다.
`_snapshots\` 는 용량의 대부분을 차지하지만, **되돌려야 하는 날에 쓰는 것이
그것**입니다.

### 받는 사람 칸이 넷으로 나뉩니다 (v1.5.1)

메뉴 표의 받는 사람 칸이 `to_groups` · `to_emails` · `cc_groups` · `cc_emails` 넷이 됐습니다. 전에 그룹 칸에 섞어
적은 주소는 **읽을 때 저절로** 주소 칸으로 옮겨지고, 옮기기 전과 받는 사람이 같은지 앱이 확인합니다. 하실 일은
없습니다. v1.5.0 때 만든 통합문서와 자동 백업도 그대로 읽습니다.

- ★ **v1.5.1 로 저장한 뒤 v1.5.0 이하로 내리면 주소 칸의 사람이 빠집니다.** 옛 판은 `to_emails` · `cc_emails` 를
  모르는 열로 봅니다. 그래서 둘 중 하나가 됩니다.
  - 받는 사람이 **주소 칸에만** 있는 전달 메뉴가 하나라도 있으면, 받는 사람이 비었다는 오류로 **전달 기능 전체가 시작되지 않습니다.**
    주소를 아직 넣지 않은 그룹("주소가 필요한 그룹")이 메뉴에 있어도 마찬가지입니다 - 옛 판은 모르는 이름으로 봅니다.
  - 모든 전달 메뉴에 받는 사람 그룹이 있고 그 그룹들에 주소가 다 있으면 **그룹으로 적은 사람에게만** 초안이 만들어지고,
    빠졌다는 말은 나오지 않습니다.

  판을 내리실 때는 올리기 전에 해 둔 백업을 함께 되돌리십시오.
- **판을 내리기 전에 설정 창 상태 줄에서 끝나지 않은 적용이 있는지 확인하세요.**
  `.ot-state\pending.tsv`가 남아 있거나 충돌 안내가 뜨면 옛 판을 실행하지 마세요.
  v1.5.0 이하의 복구 기능은 적용 직전의 파일 지문을 확인하지 않아 직접 수정한 파일을 덮어쓸 수 있습니다.
  현재 설정 폴더 전체를 다른 곳에 복사해 두고, 충돌한 파일과 안내에 나온 자동 백업을 먼저 확인하세요.
  v1.5.1에서 충돌을 해결하고 적용이 끝났는지 확인한 뒤 판을 내리세요.
- `.ot-state\write.lock`은 앱이 저장할 때만 잠급니다. 파일이 남아 있어도 정상입니다.
  `applied.tsv`의 `source.sha256`은 적용 당시 엑셀 원본의 지문입니다. 이후 표가 같은 엑셀을 확인하면
  `checked.sha256`에 따로 적습니다.
- 전에 메모용으로 `to_emails` 나 `cc_emails` 라는 이름의 열을 **직접 만들어 쓰셨다면** 새 판을 켜기 전에 그 열
  이름을 바꾸십시오. 두 열이 다 있으면 거기 적힌 주소가 받는 사람이 되고, 하나만 있으면 표를 읽지 않습니다.

### 판을 올리기 전에

★ **새 판을 처음 켜기 전에 백업하십시오.** 설정 파일 이름을 바꾸는 일은 **앱이
켜지는 중에** 일어나고, 자동 스냅샷은 **처음 저장할 때** 처음 생깁니다. 그래서
처음 켜는 그 순간에는 아직 그물이 없습니다.

★ **판을 내리실 때는 그 판의 릴리즈 노트에 적힌 되돌리는 법을 따르십시오.** 설정
파일의 이름이 판마다 다를 수 있습니다. 이름을 맞추지 않고 옛 판을 설치하면 그 판은
설정 폴더를 비어 있는 것으로 보고 공장 기본값을 깔아 놓습니다.

---

## 관리 도구 사용법

`scripts/Manage-UserData.ps1`을 사용하여 안전하게 사용자 데이터를 백업, 무결성 검증, 복원할 수 있습니다:

```powershell
# 1. 사용자 데이터 백업
powershell -NoProfile -File scripts/Manage-UserData.ps1 -Action Backup -Archive "$env:USERPROFILE/Downloads/App08_OutlookTemplate-userdata.zip"

# 2. 백업 파일 무결성 검증
powershell -NoProfile -File scripts/Manage-UserData.ps1 -Action Verify -Archive "$env:USERPROFILE/Downloads/App08_OutlookTemplate-userdata.zip"

# 3. 새로운 대상 폴더로 안전 복원 (기존 설정 덮어쓰기 방지)
powershell -NoProfile -File scripts/Manage-UserData.ps1 -Action Restore -Archive "$env:USERPROFILE/Downloads/App08_OutlookTemplate-userdata.zip" -Destination "$env:USERPROFILE/Downloads/App08_OutlookTemplate-restored"
```

> **주의 사항**:
> - 복원 대상 폴더는 **아직 존재하지 않는 새로운 경로**여야 합니다 (기존 운영 데이터를 덮어쓰지 않음).
> - 실제 사용자 환경에 복원된 데이터를 적용할 때는 기존 활성 `UserSetting`을 백업한 후 안전하게 이동/교체하십시오.
> - `UserSetting` 안에 **정션·심볼릭 링크가 있으면 거부합니다**
>   (`Linked paths are not supported`). 링크를 따라가면 백업 범위가 조용히
>   폴더 밖으로 넘어가고, 복원할 때 그 밖의 파일을 덮어쓸 수 있기 때문입니다.
>   `bodies\` 를 다른 드라이브에 링크해 두셨다면 그 폴더를 실제 파일로 옮긴 뒤
>   백업하십시오.
