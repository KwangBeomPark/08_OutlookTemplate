*다른 언어로 읽기: [English](README.md), [한국어](README.ko.md), [Polski](README.pl.md)*

# 📧 Outlook Template: 수신자·참조·본문 자동 세팅 및 업무 메일 빠른 작성 도구

<p align="center">
  <img src="assets/outlook_template_infographic.svg" width="950" alt="Outlook Template 키보드 중심 이메일 결재 및 워크플로 엔진 아키텍처 인포그래픽">
</p>

> **자주 쓰는 수신자(To)·참조(CC) 사전 설정 · 본문 서식 자동 채움 · 메일 작성 실수 방지**

**Outlook Template**은 반복되는 보고, 품의, 회신 이메일을 작성할 때 수신자(To), 참조(CC), 메일 본문(Body)을 사전에 설정해 두고 빠르고 정확하게 발송할 수 있도록 돕는 실무 도구입니다.

일상 업무에서 자주 보내는 메일마다 수신자와 참조자를 일일이 검색해 넣거나 본문 양식을 복사해 붙여넣다 보면 참조 누락이나 오발송이 발생하기 쉽습니다. Outlook Template은 본인뿐만 아니라 팀원들도 자주 사용하는 메일 양식과 참조 라인을 미리 등록해 두고, 단축키(Win + Shift + Z)로 한 번에 불러와 간편하게 작성할 수 있도록 지원합니다.

## ⚡ 주요 기능

1. **키보드 중심 결재 메뉴 (`Win + Shift + Z`)**:
   - `Win + Shift + Z` 1회 누름: `MenuGroup1` 메뉴 즉시 호출
   - `Win + Shift`를 누른 채 `Z` 추가 누름: `MenuGroup2` 메뉴로 순환 전환
   - 키를 놓으면 마우스 커서 위치에 네이티브 팝업 메뉴가 나타나 방향키나 숫자키로 즉시 선택 가능
2. **원클릭 자동 전달 (New Outlook 최적화)**:
   - 선택된 항목에 정의된 To 수신자, CC 수신자(중복 자동 제거), 본문 서식(HTML)을 활성 Outlook 전달 메일에 자동으로 채워넣습니다.
3. **비숙련자 친화적 설정 관리자 (`ManagerWindow`)**:
   - 네 개의 탭(결재 메뉴 · 수신자 그룹 · 본문 서식 · 이 PC 설정)과 되돌리기. **[저장]을 누르기 전에는 파일이 한 바이트도 바뀌지 않고**, 검증에 실패하면 아무것도 쓰지 않습니다.
   - **안전한 엑셀 왕복**: 표를 엑셀에서 고치고 저장한 뒤 다시 불러오면, **바뀌는 줄을 먼저 보여준 뒤에만** 반영합니다. 순서만 바뀐 것, 손으로 추가한 열이 사라진 것, 엑셀이 앞에 붙인 아포스트로피까지 잡습니다.
   - **백업 되돌리기**: 이전 버전을 목록에서 고르면 **무엇이 되돌아가는지 먼저** 보여줍니다. 네 표 중 하나라도 빠진 슬롯은 반쯤 되돌리지 않고 거부합니다.
   - **본문 서식(HTML)**: 내장 편집기, 브라우저 미리보기, 그리고 아웃룩에서 복사한 서식을 버튼 한 번으로 가져오기.
   - **Tab 이동 테스트**: 표식을 넣은 초안을 하나 만들어, 내 환경에서 Tab을 몇 번 눌러야 하는지 **찍지 않고** 알아냅니다.
4. **유연한 액션 타입 지원**:
   - `Forward`: 이메일 전달 및 수신자 자동 완성
   - `PasteSnippet`: 서식 있는 HTML 클립보드 붙여넣기
   - `OpenUrl`: 사내 포털/웹사이트 원클릭 호출
   - `RunCommand`: 사용자 지정 로컬 명령어 실행
5. **사용자 데이터 완전 영속화 (`UserSetting`)**:
   - 모든 메뉴, 주소록, 서식 파일은 `%LOCALAPPDATA%\Programs\OutlookTemplate\UserSetting`에 격리 보관됩니다.
   - 프로그램 업그레이드나 언인스톨 시에도 사용자 데이터가 절대 손실되지 않습니다 (`uninsneveruninstall`).
6. **원자적 저장**:
   - 임시 파일 + `FlushFileBuffers` + 원자적 Windows API 교체로 파일 손상 원천 방지.
   - 빈 설정 폴더는 **언제나 패키지 기본값으로** 채워집니다. 그 외에는 아무것도 설정 폴더를 쓰지 않습니다 — 1.1.0 에 잠깐 들어 있던 v0.5 INI 이관은 시드보다 먼저 돌면서 옛 형식을 잘못 읽어 **첫 실행이 막히는 설정**을 만들었고, 1.1.1 에서 제거했습니다.
7. **자동 업데이트 (기본은 꺼짐)**:
   - 길은 둘, 업데이터는 하나: GitHub 릴리즈(`GitHub`, 공개 저장소는 토큰 불필요) 또는 사내 공유 폴더(`LocalShare`). 켜기 전에는 확인하지 않습니다. 받은 뒤의 검사 — 크기 → SHA-256 → 서명 — 는 **두 길이 완전히 같습니다.**
   - 내려받은 설치 파일은 **지금 돌고 있는 프로그램과 같은 서명자**여야 합니다. 인증서 지문을 소스에 적어 두지 않으며, 서명자가 바뀌면 자동 업데이트가 멈추고 한 번은 직접 설치해야 합니다.
   - 읽기 전용 토큰은 **비공개 저장소에서 받을 때만** 필요합니다. 토큰은 Windows 자격 증명 관리자에만 보관됩니다 — 소스 · exe · 설정 파일 · 릴리즈 자산 어디에도 들어가지 않습니다.
   - 확인은 조용히 미뤄서 하고, **설치는 언제나 사용자가 고릅니다.** 업데이트는 `UserSetting` 에 한 글자도 쓰지 않습니다.

---

## 🚀 설치 및 배포

**Outlook Template**은 일반 사용자 권한으로 설치 가능한 **표준 Per-User Windows 인스톨러(`App08_OutlookTemplate_Setup_vX.Y.Z.exe`)**로 공식 배포됩니다 (관리자 권한 UAC 불필요).

- **공식 설치 프로그램**: `App08_OutlookTemplate_Setup_v<version>.exe` ([Releases](https://github.com/KwangBeomPark/08_OutlookTemplate/releases) 탭에서 매니페스트 및 체크섬과 함께 다운로드)
- **무권한 간편 설치**: `%LOCALAPPDATA%\Programs\OutlookTemplate`에 설치되며 바탕화면 및 시작 메뉴 바로가기 자동 생성.
- **데이터 보존**: 업데이트 시 기존 결재선 CSV 및 템플릿 파일 완벽 보존.

---

## 🛠️ 빌드 및 검증

```powershell
# 1. 정적 구문 및 계약 무결성 검증
powershell -NoProfile -File scripts/static-check.ps1

# 2. 바이너리 컴파일 및 인스톨러 빌드
powershell -NoProfile -File scripts/build.ps1

# 3. Authenticode 디지털 서명 및 공식 스테이징 (SimplySign 세션 필요)
powershell -NoProfile -File scripts/sign.ps1

# 4. 원클릭 릴리즈 자동화
powershell -NoProfile -File scripts/release.ps1

# 5. 사용자 데이터 백업 및 복원 검증
powershell -NoProfile -File scripts/test_user_data_backup.ps1
```

---

## 📄 라이선스

본 프로젝트는 [MIT License](LICENSE)에 따라 배포됩니다.
