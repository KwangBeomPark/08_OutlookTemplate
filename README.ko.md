*다른 언어로 읽기: [English](README.md), [한국어](README.ko.md), [Polski](README.pl.md)*

# 📧 Outlook Template: 수신자·참조·본문을 채운 전달 초안을 단축키로

<p align="center">
  <img src="assets/outlook_template_infographic.svg" width="950" alt="Outlook Template: New Outlook 용 키보드 중심 전달 초안 도구">
</p>

> **자주 쓰는 수신자(To)·참조(CC) 사전 설정 · 본문 서식 자동 채움 · 메일 작성 실수 방지**

**Outlook Template** 은 반복되는 보고, 품의, 결재 메일을 쓸 때 수신자(To), 참조(CC), 본문(Body)을 미리 설정해 두고 빠르고 정확하게 작성하도록 돕는 Windows 도구입니다.

일상 업무에서 자주 보내는 메일마다 수신자와 참조자를 일일이 넣거나 본문 양식을 복사해 붙이다 보면 참조 누락이 생기기 쉽습니다. Outlook Template 은 자주 쓰는 메일 양식과 참조 라인을 미리 등록해 두고, 단축키(`Win + Shift + Z`) 한 번으로 **New Outlook** 에서 고른 메일의 전달 초안을 만들어 채워 넣습니다. **앱은 메일을 보내지 않습니다 — 초안을 확인하고 보내기는 직접 누르십니다.**

## ⚡ 주요 기능

1. **키보드 중심 결재 메뉴 (`Win + Shift + Z`)**:
   - `Win + Shift + Z` 1회 누름: 1단계 메뉴 호출
   - `Win + Shift` 를 누른 채 `Z` 를 더 누름: 다음 단계 메뉴로 넘어감 (정의한 단계만큼)
   - 키를 놓으면 팝업 메뉴가 나타나 방향키나 숫자키로 고릅니다
2. **New Outlook 전달 초안**:
   - 고른 메일에서 전달을 열고 To 수신자, CC 수신자(중복 자동 제거), 본문 서식(HTML)을 채워 넣습니다. 제목과 Bcc 는 건드리지 않고, 보내기 키는 누르지 않습니다.
   - Classic Outlook 은 지원하지 않습니다.
3. **엑셀 통합문서 하나로 설정 (`UserSetting\AppSetting.xlsx`)**:
   - 메뉴 · 수신자 그룹 · 본문 색인이 한 통합문서의 시트입니다. 설정 창에서 **[엑셀에서 편집하기]** 로 열어 고치고 저장한 뒤 엑셀을 닫고 **[엑셀에서 읽어오기]** 를 누르면 됩니다.
   - 전부 검증하고, **바뀌는 줄을 먼저 보여준 뒤에만** 들여놓습니다. 틀린 곳이 있으면 아무것도 바꾸지 않고 어느 시트 몇 행인지 알려 줍니다.
   - 칸을 텍스트 서식으로 만들어 두어 `1-2` 와 앞자리 0 이 살아남고, 더한 열은 보존되며, 수식은 거절합니다.
   - 표 네 장을 **함께** 갈아 끼웁니다. 중간에 끊기면 다음 시작 때 마저 끝낸 뒤에 설정을 씁니다.
   - **자동 백업 · 이전 메뉴 구성, 수신자 그룹, 이메일 본문으로 되돌리기**: 바꿀 때마다 직전 설정을 저절로 한 벌 남기고(최근 10벌), 설정 창 [일반] 탭에서 고르면 무엇이 되돌아가는지 먼저 보여 줍니다.
   - **본문 서식(HTML)** 은 앱에서 고칩니다: 내장 편집기, 브라우저 미리보기, 아웃룩에서 복사한 서식을 버튼 한 번으로 가져오기.
   - **전달 동작을 단계별로 조절**: 설정 창 [일반] 탭에 매크로가 도는 순서(전달 창 열기 → 받는 사람 → 참조 → 본문 → 클립보드)대로 한 줄씩, 단계마다 누르는 키와 기다리는 시간이 있습니다. 막힌 단계의 값만 고치면 됩니다.
4. **동작 종류**:
   - `forward`: 수신자와 본문을 채운 전달 초안
   - `pastesnippet`: 커서 자리에 서식 있는 HTML 붙여넣기
   - `openurl`: http/https 주소 열기
   - `runcommand`: 로컬 명령 실행 — 실행할 때마다 명령을 보여 주고 묻습니다
5. **사용자 데이터 보존 (`UserSetting`)**:
   - 설정은 `%LOCALAPPDATA%\Programs\OutlookTemplate\UserSetting` 에 있습니다: 통합문서, 앱이 읽는 표 네 장(`*_current.tsv`), 본문 HTML, `settings.ini`.
   - 업그레이드나 제거 때 지워지지 않습니다 (`uninsneveruninstall`).
6. **안전한 쓰기**:
   - 임시 파일 + `FlushFileBuffers` + 원자적 Windows API 교체로 반쯤 쓰인 파일이 생기지 않게 합니다.
   - 빈 설정 폴더는 패키지 기본값으로 채워집니다. 예시 주소(`@corp.example`)로 돼 있으니 쓰시기 전에 자기 주소로 바꾸십시오.
7. **자동 업데이트 (기본은 꺼짐)**:
   - 이 저장소의 GitHub 릴리즈에서 받습니다. 공개 저장소라 토큰도 설정도 필요 없습니다. 받은 설치 파일은 크기 → SHA-256 → 서명 순서로 확인하고, 하나라도 맞지 않으면 설치하지 않습니다.
   - 내려받은 설치 파일은 **지금 돌고 있는 프로그램과 같은 서명자**여야 합니다. 앱은 인증서 지문을 따로 적어 두지 않으며, 서명자가 바뀌면 자동 업데이트가 멈추고 한 번은 직접 설치해야 합니다.
   - 확인은 조용히 미뤄서 하고, **설치는 언제나 사용자가 고릅니다.** 업데이트는 `UserSetting` 에 한 글자도 쓰지 않습니다.
   - 트레이 메뉴의 **[ℹ 정보 · 업데이트]** 창 위쪽에는 버전 · 사용법 · 지금 설정된 메뉴 그룹(Z 몇 번에 어떤 그룹인지) · 설정 폴더가, 아래쪽에는 업데이트 상태 · **[지금 확인]** · **[내려받아 설치]** · **[릴리즈 페이지 열기]** 와 **"하루에 한 번 자동으로 확인"** 체크박스가 있습니다. 자동 확인을 꺼 두어도 [지금 확인] 은 언제나 됩니다.
   - 처음 실행할 때 한 번 "새 버전을 확인할까요?" 를 묻습니다 (답과 상관없이 다시 묻지 않습니다). 새 버전이 있으면 트레이 글자만 바뀌고 창은 뜨지 않습니다.
   - 설치를 고르면 프로그램이 닫히고 설치가 진행 막대만 보이며 진행된 뒤, **저절로 다시 켜집니다.** 설정 화면이 열려 있으면 먼저 닫아 달라고 합니다. 업데이트는 자동 실행 설정을 바꾸지 않습니다.

---

## 🚀 설치 및 배포

**Outlook Template** 은 일반 사용자 권한으로 설치하는 **표준 Per-User Windows 설치 프로그램(`App08_OutlookTemplate-Setup_vX.Y.Z.exe`)** 으로 배포됩니다 (관리자 권한 UAC 불필요).

- **공식 설치 프로그램**: `App08_OutlookTemplate-Setup_v<version>.exe` — [Releases](https://github.com/KwangBeomPark/08_OutlookTemplate/releases) 탭에서 `build-manifest.json` · `SHA256SUMS.txt` 와 함께 받습니다. 설치 프로그램과 앱은 코드 서명돼 있습니다.
- **무권한 간편 설치**: `%LOCALAPPDATA%\Programs\OutlookTemplate` 에 설치되며 바탕화면 및 시작 메뉴 바로가기를 만듭니다.
- **데이터 보존**: 업데이트해도 설정 · 통합문서 · 본문이 그대로 남습니다.

---

## 🛠️ 빌드 및 검증

```powershell
# 1. 정적 구문 및 계약 무결성 검증
powershell -NoProfile -File scripts/static-check.ps1

# 2. 격리된 사본에서 시험 전부 실행 + 서명 전 빌드
powershell -NoProfile -File scripts/build.ps1

# 3. 서명 · 서명된 앱 자기검사 · 설치 프로그램 만들기 (배포자의 코드 서명 인증서 필요)
powershell -NoProfile -File scripts/release.ps1

# 4. 검증된 draft 릴리즈를 GitHub 에 올리기 (push 는 하지 않음, -Publish 로 공개)
powershell -NoProfile -File scripts/publish.ps1

# 사용자 데이터 백업 및 복원 검증
powershell -NoProfile -File scripts/test_user_data_backup.ps1
```

---

## 📄 라이선스

본 프로젝트는 [MIT License](LICENSE)에 따라 배포됩니다.
