# ARCHITECTURE.md — Outlook Template (App08) 현재 구조

- 최초 작성: 2026-11-06 · 현재 코드 기준으로 고침: 2026-12-27 (1.6.9)
- 짝 문서: [SPEC.md](SPEC.md)(무엇을 만드는가) · [CODE_MAP.md](CODE_MAP.md)(파일 지도)
- 이 문서는 지금 코드의 계층과 파일을 적는다. 옛 설계와 이행 과정의 기록은 [CHANGELOG.md](../CHANGELOG.md) 에 있다.

---

## 0. 설계 목표: "다음 변경의 비용"

이 구조의 최적화 대상은 **오늘의 결함 목록이 아니라 다음 변경의 비용**이다.
처음 문제 제기가 정확히 그것이었다 — 기능 하나를 바꿀 때마다 여러 파일을 동시에 건드려야 하고,
그래서 매번 AI가 여러 번 붙어 더 복잡해진다.

합격 기준은 아래 각 항목이 **"한 곳만 고치면 된다"**가 되는 것이다.

- 메뉴 행에 새 열 추가 (예: `subject_prefix`)
- 새 액션 종류 추가
- 새 설정값 + 그 UI 컨트롤 추가
- 다른 메일 클라이언트 또는 다른 작성 화면 지원
- 특정 Outlook 변형의 키 입력·검증 전략만 변경

단, **"어떤 변경이든 한 파일"을 절대 기준으로 삼지는 않는다**(검토 지적, 채택).
새 설정이 새로운 동작을 만든다면 그 값을 쓰는 실행부와 독립적인 테스트도 바뀐다.
이를 억지로 한 파일에 합치면 다시 거대 파일이 된다. 실제 비용은 [SPEC.md §9](SPEC.md)에 정직하게 적는다.

---
## 1. 현재 구조

조립 루트 하나와 계층 네 개다. 계층은 폴더로 나뉘고, 의존 방향은 §2.1 이다.

```
OutlookTemplate.ahk              루트 래퍼 (6줄). 빌드·서명 스크립트가 이 파일을 쓴다
└─ src/OutlookTemplate.ahk       [L4] 조립 루트. 유일한 #Include, 뮤텍스, --self-test, 트레이·단축키 배선

src/infra/   [L0] OS 경계          src/domain/  [L1] 순수 도메인
src/app/     [L2] 응용 서비스       src/ui/      [L3] 화면
```

| 파일 | 책임 |
|---|---|
| **`infra/`** | |
| `AppPaths.ahk` | 설정 폴더 위치(설치본 · 포터블), 네 표가 하나도 없을 때만 시드 복사, 자동 백업 폴더 |
| `CsvStore.ahk` | 표 읽기 · 쓰기. 구분자 감지, UTF-8 · BOM 검사, 임시 파일 후 원자적 교체, 휴지통 이동 |
| `ExcelBridge.ahk` | 엑셀 COM 경계. 통합문서 만들기 · 읽기. 엑셀을 아는 유일한 곳 (시험은 가짜 엑셀로 돈다) |
| `HtmlClipboard.ahk` | Win32 CF_HTML 형식 읽기 · 쓰기 |
| `ClipboardService.ahk` | 클립보드 경계 (세션 · 복원 · 읽기) |
| `WindowDriver.ahk` | 창 · 키보드 · 대기 경계, Edge 의 메일 문서와 입력 칸 조회(UI Automation). **발송 키 차단 가드(INV-01)** 가 여기 있다 |
| `ShellRunner.ahk` | 외부 실행의 단일 경계. http(s) 주소와 설정 폴더 안의 파일만 열고, 명령 실행은 확인을 거친다 |
| `HttpClient.ahk` | 네트워크로 나가는 유일한 길. https 만 쓰고, 자동 리다이렉트를 끈다 |
| `FileHasher.ahk` | SHA-256 계산 (파일 · 메모리) |
| `SignatureVerifier.ahk` | 내려받은 설치 파일이 실행 중인 exe 와 **같은 게시자**로 서명됐는지 OS 에 묻는다. 지문을 적어 두지 않는다 |
| `StartupManager.ahk` | 윈도우 시작프로그램 바로가기 |
| **`domain/`** | |
| `Models.ahk` | 행 타입의 선언적 스키마와 `RowMapper`, 값 객체 (`MenuRow` · `ApprovalLevel` · `RecipientEntry` · `BodyTemplate` · `ComposeDraft` · `ValidationResult`) |
| `Catalog.ahk` | 불변 스냅샷(활성 항목만). 받는 사람 칸의 항목 판정(`ClassifyRecipientToken`)과 전개, 주소가 필요한 그룹, 검증, `BuildComposeDraft`, 단계 · 그룹 · 본문 조회 |
| `ActionRegistry.ahk` | 동작 이름 한 곳. 동작마다 `Validate` · `Prepare` · `Execute`, 수신자 · 본문을 쓰는지 규칙 |
| `EditSession.ahk` | 설정 네 표를 **읽는** 질의만 한다. 고치는 일은 `MenuDraft` 가 한다 |
| `GroupDraft.ahk` | 편집 사본의 **그룹 표**. `MenuDraft` 가 하나 들고 있다. 주소 칸 고치기, 그룹 · 주소 더하기와 지우기, 틀린 주소. [수신자 그룹] 탭이 쓴다 |
| `MenuDraft.ahk` | 메뉴 · 누름 횟수 · 본문 표의 **편집 사본**. 칸 고치기, 줄 더하기 · 옮기기 · 복사, 1단 이름 바꾸기, 기준과의 차이, 틀린 칸. 설정 창의 [메뉴 구성] 탭이 쓴다 (`docs/design/menu-editor.md`) |
| `MenuTableView.ahk` | 메뉴 표의 줄마다 무엇을 보일지(글자 · 쓰지 않는 칸 · 반복 1단 · 바뀐 칸 · 틀린 칸)와 칸 순서. 색과 넓이는 화면의 일이다 |
| `FirstSetup.ahk` | 설치한 예시 줄을 아직 아무도 고치지 않았는지 판정 |
| `WorkbookSchema.ahk` | 시트 ↔ 표 대응, 열 이름, 드롭다운 목록. 순수 자료 |
| `RecipientMigration.ahk` | 옛 모양(받는 사람 칸 둘) 메뉴 표의 주소를 주소 칸으로 옮기고, 받는 사람이 같은지 확인한다. `Repository` · `WorkbookService` · `SnapshotRestore` 가 부른다 |
| `TableDiff.ahk` | 들여놓기 전에 두 설정이 무엇이 다른지, 받는 사람이 누구에서 누구로 달라지는지(`RecipientDiff`) 사용자의 말로 보여준다 |
| `HtmlTidy.ahk` | 본문 HTML 정리(`Clean`), 글자만 뽑기(`ToText`), 표시용 줄바꿈(`Readable`), 앱이 만든 빈 본문과 그 판정(`EmptyDocument` · `IsEmptyDocument`) |
| `UpdatePlan.ahk` | 업데이트 판단 전부. 버전 비교, 채널 값(`Off` · `GitHub`)과 옛 이름 별칭, 자산 선택, 확인 주기 |
| `ReleaseJson.ahk` | 릴리즈 메타데이터용 엄격하고 크기가 정해진 JSON 읽기 (읽기만 한다) |
| **`app/`** | |
| `Repository.ahk` | 네 표를 읽어 `Catalog` 스냅샷을 만든다 (`DetectFormat` · `Load` · `Reload` · `Parts`). 표 쓰기는 `WriteParts` 하나이고 `SettingsPublisher` 가 부른다 |
| `SettingsStore.ahk` | `settings.ini` 스키마 · 읽기 · 쓰기 · 검증, 옛 키 이어받기, `OnChanged` |
| `SettingsChanges.ahk` | 설정 창이 **표와 본문**을 바꾸는 일: 내보내기, 가져오기 · 되돌리기의 계획(무엇이 달라지는지)과 적용, 본문 저장, 빈 본문 만들기. 창은 묻고 보여 주기만 한다. [일반] 탭의 `settings.ini` 저장은 여기를 지나지 않고 `SettingsStore.Save` 가 한다 |
| `SettingsSnapshots.ahk` | 덮어쓰기 전에 지금 설정 한 벌을 자동 백업으로 남긴다 |
| `SettingsPublisher.ahk` | 네 표와 본문을 **함께** 갈아 끼운다. 끊기면 `pending.tsv` 로 알아보고 앞으로 마친다 |
| `WorkbookService.ahk` | 엑셀 파일 만들기 · 가져올 후보 읽기. 경로는 부르는 쪽이 준다 |
| `PackageService.ahk` | 공유 파일(`.otset`) 만들기 · 가져올 후보 읽기. 네 표와 본문 HTML 을 한 파일에, 하나라도 안 맞으면 전체를 거절 |
| `CandidateCheck.ahk` | 들여놓기 전 검사. 메뉴 적용 · 가져오기 · 되돌리기가 같은 검사를 지난다 |
| `SnapshotRestore.ahk` | 자동 백업 한 벌을 되돌릴 계획과 요약 |
| `UpdateManager.ahk` | 업데이트 순서: 채널 선택 → 받기 → 검증 사슬(크기 → SHA-256 → Authenticode). 설정 파일은 건드리지 않는다 |
| `ComposeAdapter.ahk` | 새 Outlook 키 입력 순서 (`NewOutlookAdapter`), 칸을 확인하며 넣는 Edge 웹 Outlook (`EdgeOutlookAdapter`), 창을 보고 어댑터를 고르는 `ComposeService` |
| `Wiring.ahk` | `BodyLoader` (본문 파일 → 초안 HTML), `ComposerBridge` (레지스트리 계약 → `ComposeService`) |
| **`ui/`** | |
| `MenuPresenter.ahk` | `Win+Shift+Z` 상태 머신, 팝업, 트레이. 트레이의 유일한 주인이다 |
| `PreviewWindow.ahk` | 누름 단계별 미리보기. Outlook 없이 같은 초안 함수를 쓴다 |
| `ListDraw.ahk` | 목록을 직접 칠할 때(NM_CUSTOMDRAW) 쓰는 자리 계산. 메뉴 표와 미리보기가 함께 쓴다 |
| `MenuTable.ahk` | [메뉴 구성] 탭의 표. `MenuTableView` 를 칠하고 누른 것을 `MenuDraft` 에 넘긴다 |
| `GroupTable.ahk` | [수신자 그룹] 탭의 주소 표. `MenuTable` 에서 칸과 넓이만 다르다 |
| `MenuDialogs.ahk` | 메뉴 편집의 작은 창 둘 (글자 묻기 · 1단 이름 바꾸기) |
| `SettingsWindow.ahk` | 설정 창 (메뉴 구성 · 수신자 그룹 · 이메일 본문 · 일반 네 탭). 보여주고 누르는 일만 한다 |
| `AskDialog.ahk` | 묻는 창과 긴 글 창 (번역한 단추, Enter · Esc 규칙). 창들이 함께 쓴다 |
| `UpdateWindow.ahk` | 정보 · 업데이트 창 (사용법, 메뉴 그룹, 설정 폴더, 상태, 확인 · 설치 · 릴리즈 페이지) |

---

## 2. 계층 규칙과 설계 방식

### 2.1 의존 규칙

```
L4 조립 루트 → 전부
L3 UI        → L2, L1
L2 응용      → L1, L0
L1 도메인    → (아무것도 참조하지 않음)
L0 인프라    → (I18n 만)
```

- L0 는 사용자에게 보일 오류를 글자 표의 키로 던지려고 `I18n.Err` · `Lang` 만 쓴다. 그 밖의 도메인은 모른다

- **도메인은 GUI · 창 · 키보드 · 클립보드 · 파일 I/O 를 호출하지 않는다**
- **응용 계층은 UI 를 모른다.** 설정 창은 `OnApplied` 콜백으로만 루트에 알린다
- UI 는 표 파일을 직접 읽고 쓰지 않는다. 설정 창의 쓰기도 `Repository.WriteParts` 를 거쳐 `SettingsPublisher` 가 한다
- 객체 생성과 배선은 **조립 루트에서만** 한다

AHK v2 는 이를 언어로 강제할 수 없어서 두 가지로 대신한다.

1. **모든 `#Include` 를 조립 루트(와 테스트 러너)에 모은다.** `tests/test_wiring.ahk` §7 이 계층 폴더를 훑어 그 밖의 `#Include` 를 막는다
2. **외부 경계는 전부 주입 가능한 객체 뒤에 있다.** 창 · 키보드 · 클립보드 · 파일 · 네트워크가 그 뒤에 있어서, 테스트가 가짜로 바꿔 끼운다

### 2.2 행 스키마와 `RowMapper`

`Models.ahk` 는 행 타입마다 선언적 스키마(`MenuRow.Schema` 등)를 두고, `RowMapper` 가 **경계에서 한 번만** 적용한다.

- 필수 열 확인, 기본값, `Trim()` 이 한 곳에서 적용된다
- 이후 코드는 `row.CcGroups` 처럼 프로퍼티로 읽는다. 없는 이름을 읽으면 `PropertyError` 가 나서 오타가 그 자리에서 드러난다 (§5 7)
- 모르는 열은 `ExtraColumns` 에 보존되어 다시 쓸 때 되돌아간다. 손으로 추가한 메모 열이 앱을 거치며 사라지지 않는다

`row.Has(...)` 방어 코드는 `CsvStore` → `RowMapper` 경계에서 끝난다.

### 2.3 동작 정의를 한 곳으로

`ActionRegistry.Register` 는 동작 이름마다 `Validate` · `Prepare` · `Execute` 세 함수를 **같이** 받는다. 셋 중 하나가 없으면 등록이 거절되므로, 검증만 있고 실행이 없는 동작은 생기지 않는다.

- `Validate` — 필요한 필드와 참조를 검사해 결과에 적는다 (설정 검증과 미리보기가 쓴다)
- `Prepare` — 부작용 없이 `ComposeDraft` 를 만든다
- `Execute` — 준비된 것을 `ctx` 의 Composer · Shell 에 넘긴다

동작 이름의 정규화(`NormalizeName`), 표시 이름, 수신자와 본문을 쓰는지(`UsesRecipients` · `UsesBody`) 도 여기 한 곳에만 있다.

**`Prepare` 가 핵심이다.** 미리보기와 실제 전달이 같은 `Catalog.BuildComposeDraft` 를 거치므로, 화면에 보이는 것이 실제로 들어갈 것이 보장된다 ([SPEC.md §6.1](SPEC.md)).

### 2.4 상태를 누가 가지나

- `Repository` 가 네 표를 읽어 불변 `Catalog` 스냅샷을 만든다. `Load` · `Reload` 는 디스크를 읽기만 하고, 검증을 통과한 뒤에야 `_Commit` 으로 한 번에 교체한다. 실패하면 이전 스냅샷이 그대로 남는다
- 메뉴 · 누름 횟수 · 그룹 주소 · 본문 목록의 편집은 `MenuDraft` **사본** 하나에만 쌓이고 `[적용]` 이 네 표를 함께 기록한다. `EditSession` 은 질의만 하고 고치지 않는다. 표를 바꾸는 길은 `[적용]` · `[설정 가져오기…]` · 자동 백업 되돌리기 셋이고, 모두 `SettingsPublisher` 를 지난다 (§3.1)
- `Catalog` 는 활성 항목만 보인다. 비활성 행까지 보여야 하는 설정 화면은 `Repository.Parts()` 의 전체 행을 쓴다

### 2.5 작성 어댑터 경계

`ComposeService`가 현재 창의 클래스와 브라우저 프로세스를 보고 어댑터를 고른다 (`ResolveAdapter`).

```
Matches(winClass)          이 창이 내 것인가
UnsupportedName(winClass)  지원하지 않는 창이면 그 이름 (예: Classic Outlook)
CheckSupported(draft)      이 초안을 이 어댑터로 넣을 수 있는가
FillDraft(draft)           받는 사람 · 참조 · 본문을 키 입력으로 채운다. 발송 키는 없다
```

`NewOutlookAdapter`는 New Outlook 앱을 처리한다. `EdgeOutlookAdapter`는 같은 초안 흐름을 사용하고 Edge의 메일 문서와 입력 칸을 추가로 확인한다 ([SPEC.md §4.2.1](SPEC.md)). 두 어댑터는 `SettingsStore.TimingProfile()`의 대기 값을 사용한다.

**중요:** 키보드와 클립보드만으로는 필드 포커스를 항상 증명할 수 없다. 그래서 자동화는 초안까지만 만들고, 사용자가 초안을 검토한 뒤 직접 보낸다. 어떤 어댑터에도 발송 단계는 없다.

### 2.6 싱글톤 대신 인스턴스

상태를 가진 객체(`Catalog`, `Repository`, `SettingsStore`, `WindowDriver`, `ClipboardService`, `ComposeService`, `MenuPresenter`, `SettingsWindow` 등)는 **일반 인스턴스**다. 순수 CSV · CF_HTML · 해시 같은 유틸리티는 정적 함수로 둔다.

인스턴스로 두어서 ① 설정 교체가 `Engine.Catalog := ...` 한 줄로 끝나고 ② 테스트가 실제 Outlook · 클립보드 · `UserSetting\` 대신 격리된 인스턴스로 돈다.

조립은 루트의 `BuildEngine` 한 곳에서 한다. DI 컨테이너는 없다 (§4).

### 2.7 테스트 하네스

- `tests/TestHarness.ahk` — `T.Case(이름, 기능ID, 함수)` 로 사례를 등록하고 `T.True` · `T.False` · `T.Equal` · `T.Contains` · `T.Throws` · `T.NoThrow` 로 검사한다. 실패는 `[FAIL]` 로 나오고 종료 코드도 실패가 된다 (§5.1)
- `tests/fixtures/` — `FakeWindowDriver` (키 · 대기 · 활성화 이력을 기록하고 창 상태를 정해진 순서로 돌려준다), `MemoryClipboard` (Win32 클립보드 대신 쓴다), `CatalogFixture`
- 파일 테스트는 전용 임시 폴더를 쓴다. 별도 mocking 프레임워크는 없다
- `scripts/build.ps1` 은 `tests/test_*.ahk` 를 **찾아서** 돌린다. 파일을 추가하면 빌드에 포함된다. `==> Warning:` 이 나오면 빌드가 실패한다 (`#Warn All, StdOut`)
- 설정 창은 `Show(false)` 로 만들어 모든 컨트롤을 채우기까지만 검증한다 (`tests/test_settings_window.ahk`). 사람이 눌러야 하는 부분은 남는다

---

## 3. 주요 흐름

### 3.1 설정 표를 고치는 길

```
[설정 내보내기…]      SettingsChanges.Export → PackageService.Create (.otset) / WorkbookService.Create (.xlsx). 표는 바꾸지 않는다
[설정 가져오기…]      PackageService / WorkbookService.ReadCandidate → SettingsChanges.PlanImport (명령 끄기 · CandidateCheck · TableDiff)
                      → [예, 반영한다] → ApplyImport → PublishParts
[메뉴 적용]           MenuDraft → SettingsChanges.PlanMenuEdit (지문 · 적용 번호 · 검증 · 차이) → [예, 반영한다] → ApplyMenuEdit
[자동 백업 되돌리기]  SettingsChanges.PlanRestore (= SnapshotRestore.Plan) → Summary → [예, 반영한다] → SettingsChanges.Restore
```

`SettingsChanges.Publish` (위 길들이 함께 지나는 하나) 는 **덮어쓸 파일 전부**를 자동 백업(`SettingsSnapshots.Live`)한 뒤 `SettingsPublisher.Publish` 를 부른다. `SettingsPublisher` 는 네 표를 스테이징에 쓰고, 의도를 `pending.tsv` 에 먼저 적은 다음 파일을 하나씩 옮긴다. 해시를 확인하고 `applied.tsv` 를 남긴 뒤 `pending.tsv` 를 지운다.

중간에 끊기면 다음 시작 때 같은 자리에서 **앞으로** 마친다. 자동으로 되돌리지 않는다. 스테이징의 네 장은 이미 검증되고 승인된 것이어서, 뒤로 돌리면 그 승인을 버리는 것이다. 스테이징이 깨졌을 때만 멈추고 어느 백업을 쓸지 알려준다.

`SettingsChanges` 는 화면을 모른다(`MsgBox` · `Gui` · `ToolTip` 없음). 기록과 저장소 다시 읽기까지 하고 `{Ok, Written, SnapshotName, Session, Activated, ActivateProblem}` 를 돌려준다 — 디스크에는 들어갔는데 다시 읽지 못하면 `Ok` 이되 `Activated=false` 다. 창은 그 결과를 받아 화면을 새로 고치고 사람에게 말한다.

적용되면 `SettingsWindow` 의 `OnApplied` 콜백이 루트의 `ApplyManagerChanges` 를 부른다. 그 함수가 `Engine.Catalog` 를 새 스냅샷으로 바꾸고 메뉴와 미리보기를 갱신한다.

검증을 통과하기 전에는 아무것도 쓰지 않는다. 창을 열고 닫기만 하면 파일이 한 바이트도 바뀌지 않는다. 적용하지 않은 편집이 있으면 사본이 사라지는 모든 길(닫기 · 편집 취소 · 트레이의 다시 읽기와 종료 · 가져오기 · 되돌리기 · 언어를 바꾼 다시 시작)에서 먼저 묻는다 (`SettingsWindow.ConfirmDiscard` 하나).

### 3.2 전달 경로 (`Win+Shift+Z`)

```
MenuPresenter            단축키 · 팝업. 고른 행을 루트 콜백으로 넘긴다
  → Catalog.BuildComposeDraft(행)     ← 미리보기도 같은 함수
  → ActionRegistry 의 Prepare · Execute
  → ComposerBridge → ComposeService → NewOutlookAdapter / EdgeOutlookAdapter 의 FillDraft
  → 결과의 알릴 것(건너뛴 빈 본문 · 되돌리지 못한 클립보드)을 ComposeNoticeView 가 글로 바꾸고, 있을 때만 루트가 창 하나로 보인다
  → 멈추면 ComposeError 에 ComposeTrace 가 만든 진단 글이 실린다. 루트의 ShowActionFailure 가 [진단 내용 복사] 를 누를 때만 복사한다
```

멈추는 자리마다 `StopError` 로 다른 이름을 붙인다. 안내 글이 같은 자리도 진단 글로 구분하기 위해서다 (`tests/test_composeadapter.ahk` 가 이름이 빠지거나 겹치는 것을 막는다).

### 3.3 시작할 때 설정이 깨진 경우

설정 검증에 실패하면 (1) 무엇이 잘못됐는지 보여주고 (2) 고칠 설정 화면을 열어 주고 (3) 설정 폴더와 `presets\_snapshots\` 를 알려주고 (4) **단축키를 등록하지 않는다** (`ShowStartupFailure`). 깨진 설정으로 Outlook 에 키를 보내는 것보다 아무 일도 하지 않는 편이 낫다. 단축키가 하나도 없으면 AHK 가 스크립트를 끝내 버리므로 `Persistent(true)` 를 먼저 건다. 안 그러면 고칠 창까지 같이 사라진다.

---
## 4. 과잉 설계 방지 (하지 않을 것)

사용자 1명이 쓰는 AHK v2 앱 규모에서 도입하면 독이 되는 것들이다.
**두 검토의 목록이 거의 완전히 겹쳤다.**

1. **DI 컨테이너 · 서비스 로케이터** — 조립 루트의 생성자 호출 15줄로 충분하다
2. **이벤트 버스 / PubSub** — 문자열 토픽으로는 누가 발행하고 누가 받는지 추적이 안 된다.
   `Repository`·`SettingsStore`에 `OnChanged(callback)` 배열 하나만 두고 조립 루트에서 명시적으로 연결한다
3. **인터페이스 · 추상 베이스 클래스 보일러플레이트** — AHK v2에 `interface`가 없다.
   모든 메서드가 `throw Error("Not Implemented")`인 부모 클래스를 만들지 않는다.
   같은 메서드 관례를 가진 클래스를 쓰고 생성 시 존재를 검사한다
4. **플러그인 체계** — 액션과 어댑터는 명시적으로 등록한다
5. **범용 워크플로 · 키보드 DSL** — 짧은 AHK 코드보다 이해·검증 비용이 크다
6. **범용 CRUD · 폼 프레임워크 · 레이아웃 엔진** — 그 코드만 500줄이 넘고 새 버그의 온상이 된다.
   창 크기를 바꿀 수 있는 미리보기는 짧은 함수 하나(`PreviewWindow._OnResize`)로 끝낸다
7. **DB · ORM · SQLite · JSON** — 사람이 파일을 열어 읽고 비교할 수 없게 된다.
   앱이 읽는 표는 TSV, 한꺼번에 고칠 때 내보내는 것은 `.xlsx`(SPEC §6.5), 본문은 HTML,
   환경설정은 INI 가 이 규모의 최적 조합이다
8. **"1 클래스 = 1 파일" 교조주의** — 파일 수를 늘려도 AI에게 수정을 지시할 때 열어야 할
   파일만 늘어난다. 책임 경계가 섞이지 않는 것을 기준으로 나눈다
9. **전체 OS 래퍼** — 테스트에 필요한 입력·창·대기 경계만 감싼다
10. **메뉴 2~3단계를 승인 규칙 엔진으로 추상화하지 않는다.** 이 앱은 금액을 판단하지 않는다(INV-02).
    본문 템플릿 2~3개를 위한 템플릿 언어도 만들지 않는다
11. **기존 유틸리티와 배포 체계 일괄 재작성** — 변경 비용을 낮추는 데 직접 기여하지 않는다

### 4.1 가장 후회할 가능성이 큰 부분 (자기 비판)

**설정 스키마 기반 UI 자동 생성이 프레임워크로 자라는 것.** 두 검토가 **독립적으로 같은
지점을 지목했다.**

처음엔 드롭다운 몇 개를 스키마 루프로 자동 배치하는 게 마법처럼 편하다. 하지만
*"타이밍 프리셋 드롭다운 오른쪽에 [테스트] 버튼을 붙여달라"* 거나 *"이 체크박스를 켜면 하위
입력칸 2개가 활성화되게 해달라"* 는 요구가 오는 순간, 자동 생성 루프에
`if key == "TimingPreset"` 예외 분기가 덕지덕지 붙어 스파게티가 된다.

**짧은 고삐:** `SettingsStore`는 **파일 로드·저장·기본값·검증**만 제공한다. 화면과의 값 연결은
설정 창(`SettingsWindow`)이 손으로 한다. **레이아웃은 절대 책임지지 않는다.**
컨트롤을 어디에 둘지는 탭 메서드에서 평범한 `gui.Add(...)`로 명시적으로 적는다.

두 번째 위험은 **명세-코드 동기화 검사가 까다로워지는 것**이다. 함수 이름이나 줄 번호까지
검사하면 조금만 고쳐도 형식적 오류가 나서 결국 검사를 꺼버린다. 그래서 기능 ID 를 대조하는 검사는
두지 않고(SPEC §10), 데이터 계약만 본다 — 시험이 `docs/schema-examples` 의 표를 `Models.ahk` 의 `Schema` 로 읽는다.

---
## 5. AHK v2 함정 — 코드 쓰기 전에 읽을 것

이 프로젝트에서 **실제로 버그를 만들었거나 파일이 파싱조차 되지 않게 만든** 것들이다.
추측이 아니라 전부 겪은 것이다.

1. **원본 소스에서 공백 바로 뒤의 `;` 는 문자열 안이라도 주석으로 잘린다.**
   `x := "A ; B"` → `Missing "` 오류. 문자열에 세미콜론을 넣을 때 **앞에 공백을 두지 않는다**
   (`"A;B"` 는 안전). 공백이 꼭 필요하면 `Chr(59)` 를 쓴다.
   이스케이프된 `` `t `` 뒤의 `;` 는 원본에서 공백이 아니므로 안전하다.
2. **★ 변수·매개변수·함수·클래스가 모두 같은 이름공간이고 대소문자를 구분하지 않는다.**
   **이 프로젝트에서 가장 자주 터진 함정이다.** 지금까지 다섯 번 걸렸다.

   | 걸린 형태 | 증상 |
   |---|---|
   | 지역 변수 `row` + 헬퍼 함수 `Row()` | `This local variable has not been assigned a value` |
   | 지역 변수 `log` + 내장 함수 `Log()` | `This Func cannot be used as an output variable` |
   | 지역 변수 `t` + 테스트 클래스 `T` | `This value of type "Object" has no method named "Equal"` |
   | **매개변수 `csvStore` + 클래스 `CsvStore`** | 매개변수가 클래스를 가려서 `IsObject(x) ? x : CsvStore` 가 **클래스 대신 빈 매개변수**를 집는다. 오류는 한참 뒤에 `has no method named "ReadTable"` 로 나타난다 |
   | 지역 변수 `lam` + 함수 `Lam()` | `This Func cannot be used as an output variable`. 대소문자가 달라도 같은 이름이라, 소문자 지역 변수가 대문자 함수를 가린다 |

   `csvStore` 경우가 제일 찾기 어렵다. **선언 자리에서는 아무 오류도 안 나고**, 그 값을 쓰는
   엉뚱한 곳에서 터지기 때문이다. 나머지는 선언하는 순간 바로 드러난다.

   **규칙**: 어떤 타입의 인스턴스를 담는 변수·매개변수에 **그 타입 이름을 쓰지 않는다.**
   `cat := Catalog(...)` 는 괜찮지만 `catalog := Catalog(...)` 는 깨진다.
   주입용 매개변수는 `storeImpl`, `driver`, `clipboard` 처럼 **역할 이름**으로 짓는다.
   한 글자 변수(`t`, `d`)도 클래스와 부딪힐 수 있으니 피한다.
3. **식(expression) 안에 `loop` / `for` 블록을 넣을 수 없다.**
   `(*) => ( loop 3 { ... } )` 는 `Invalid option` 오류다. 제어 흐름이 필요한 테스트 사례는
   이름 있는 함수로 만들어 넘긴다.
4. **`FileOpen(path, "r")` 은 BOM을 건너뛴다.** `Pos` 가 3바이트 뒤에서 시작하므로
   바이트를 그대로 검사하려면 **반드시 `f.Pos := 0`** 으로 되돌린다.
   이것 때문에 `EnsureUtf8Bom` 의 옛 테스트가 **BOM을 두 번 쓰는 버그를 통과시키고 있었다.**
5. **`FileAppend(text, path, "UTF-8")` 은 새 파일에 BOM을 자동으로 붙인다.**
   `Chr(0xFEFF)` 를 직접 붙이면서 `"UTF-8"` 을 쓰면 BOM이 두 번 들어간다.
   직접 붙일 때는 `"UTF-8-RAW"` 를 쓴다.
6. **조회용 `Map` 은 `m.CaseSense := "Off"` 를 명시한다.** 기본값은 `"On"` 이다.
7. **없는 프로퍼티를 읽으면 `PropertyError` 가 난다.** 이건 **의도된 안전장치**다
   (§2.2 참조). `__Get` 같은 catch-all 로 무력화하지 않는다.
8. **★ 프로퍼티에 담은 함수를 어떻게 부르느냐에 따라 인자가 밀린다.**
   `ActionRegistry` 가 액션 핸들러를 `spec.Validate` 처럼 프로퍼티에 담는데, 같은 호출
   형태가 **담긴 것이 정적 메서드냐 평범한 함수냐에 따라 다르게 동작한다.**
   아래는 2026-11-11 에 실제로 돌려 측정한 결과다.

   | 호출 형태 | `static` 메서드를 담았을 때 | 평범한 함수 · 화살표를 담았을 때 |
   |---|---|---|
   | `spec.H("X","Y")` | `a='X' b='Y'` — 맞다. `this` 가 메서드의 암시 첫 매개변수에 흡수된다 | `a=<spec> b='X'` — **전부 오른쪽으로 밀린다** |
   | `fn := spec.H` 뒤 `fn("X","Y")` | `a='Y'` — 왼쪽으로 밀린다 | 맞다 |
   | `spec.H.Call("X","Y")` | `a='Y'` — 왼쪽으로 밀린다 | 맞다 |

   **안전해 보이는 `.Call(...)` 이 오히려 틀린다.** 정적 메서드를 담은 자리에서 쓰면
   첫 인자가 `this` 로 먹히고 전부 한 칸씩 밀린다.

   `MinParams` / `MaxParams` 로는 **두 종류를 구분할 수 없다.** 같은 매개변수를 가진
   평범한 함수가 `0/3`, 정적 메서드가 `1/4` 로 보고되는데, 그 차이는 `this` 가 세어진
   것일 뿐이어서 평범한 함수가 필수 매개변수를 하나 가지면 똑같아진다.
   그래서 **런타임 자동 감지는 불가능하다.**

   **규칙**: 핸들러를 프로퍼티에 담을 때 **등록하는 자리에서 한 종류로 맞춘다.**
   정적 메서드는 `.Bind(TheClass)` 로 받는 쪽을 미리 묶고, 그 결과를
   `(self, args*) => fn(args*)` 로 감싼다. 그러면 담긴 것이 전부 같은 종류가 되어,
   부르는 쪽은 메서드 문법 하나만 쓰면 된다. 감싼 뒤에도 `HasMethod` 는 그대로 참이다.

### 5.1 테스트와 빌드를 돌리는 방법

- **AHK 를 Git Bash 에서 실행하지 않는다.** MSYS 경로 변환이 `/ErrorStdOut=UTF-8` 을
  `C:/Program Files/Git/ErrorStdOut` 으로 바꿔버려서, AHK 가 그걸 스크립트 파일로 찾다가
  **모달 오류 대화상자**를 띄우고 멈춘다. 헤드리스 환경에서는 아무도 그 창을 닫을 수 없다.
- **PowerShell 로 실행하고, 출력을 파이프로 받는다.**
  `AutoHotkey64.exe` 는 GUI 서브시스템 앱이라 `& $ahk ...` 만으로는 종료를 기다리지 않는다.
  `scripts/Common.ps1` 의 `Invoke-Native` 가 `& $exe @args 2>&1 | ForEach-Object {...}` 로
  파이프를 걸어 대기시킨다. 수동 실행도 같은 방식을 쓴다.

  ```powershell
  $ahk = "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"
  & $ahk "/ErrorStdOut=UTF-8" "tests\test_catalog.ahk" 2>&1 | ForEach-Object { $_ }
  $LASTEXITCODE
  ```
- **★ `Start-Process -PassThru` 뒤에 `WaitForExit(ms)` 를 쓰면 `ExitCode` 가 사라진다.**
  `-RedirectStandardOutput` 과 함께 쓰면 `$p.ExitCode` 가 `$null` 로 온다. 그러면
  `if ($p.ExitCode -ne 0)` 가 **언제나 참**이 되어 멀쩡한 파일이 전부 실패로 보인다.
  거꾸로 `-ne 0` 대신 `-eq 0` 으로 판정하는 코드를 썼다면 **실패를 전부 놓친다.**

  멈춤(hang)까지 보려면 `WaitForExit(ms)` 가 필요하므로, 두 가지를 같이 쓴다:

  ```powershell
  # 종료 코드가 필요하면 -Wait
  $p = Start-Process $ahk -ArgumentList $args -NoNewWindow -Wait -PassThru -RedirectStandardOutput $o
  $p.ExitCode      # 읽힌다

  # 멈춤을 잡아야 하면 WaitForExit - 대신 ExitCode 를 믿지 말고 출력의 [FAIL] 로 센다
  $p = Start-Process $ahk -ArgumentList $args -NoNewWindow -PassThru -RedirectStandardOutput $o
  if (-not $p.WaitForExit(200000)) { "HUNG"; Stop-Process -Id $p.Id -Force }
  ```

  **판정은 두 채널로 한다** - 종료 코드와 출력의 `[FAIL]` 글자. 이 저장소는 "실패를
  알릴 수 없는 테스트" 로 이미 한 번 데였다 (여섯 파일이 언제나 0을 돌려줬고 네 건이
  실패 중이었다). 채널 하나가 조용히 망가지는 일이 실제로 일어난다.

## 6. 유지하는 것

- **빌드 → 서명 → 릴리즈 → 발행 파이프라인과 3개 자산 계약**
  (`App08_OutlookTemplate-Setup_v<ver>.exe` · `build-manifest.json` · `SHA256SUMS.txt`).
  새 테스트를 기존 게이트에 연결하는 것 외에 배포 구조를 재설계할 이유가 없다
- 루트 `OutlookTemplate.ahk` 6줄 래퍼 (빌드 스크립트 호환)
- `installer/setup.iss`의 per-user 설치 · `UserSetting` 보존(`uninsneveruninstall`) ·
  업그레이드 잠금 검사
- `CsvStore`의 파싱과 `ReplaceFileW` 원자 쓰기 · `HtmlClipboard`의 `CF_HTML` 처리 · `StartupManager`

---

## 7. 변경 내력

이행 단계와 릴리즈별 변경의 기록은 [CHANGELOG.md](../CHANGELOG.md) 에 있다. 이 문서는 지금 코드의 모습만 적는다.
