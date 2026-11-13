# ARCHITECTURE.md — Outlook Template (App08) 목표 아키텍처와 이행 계획

- 최초 작성: 2026-11-06
- 짝 문서: [SPEC.md](SPEC.md)(무엇을 만드는가) · [CODE_MAP.md](CODE_MAP.md)(파일 지도)
- 방향: 전면 재작성이 아니라 점진적 전환. 경계를 하나씩 옮기며 매 단계 시험이 통과한 채로 간다.

---

## 0. 설계 목표: "다음 변경의 비용"

이 재설계의 최적화 대상은 **오늘의 결함 목록이 아니라 다음 변경의 비용**이다.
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

## 1. 현재 구조의 진단 (저장소에서 확인한 사실)

추정이 아니라 코드에서 확인한 것이다.

| 문제 | 근거 |
|---|---|
| **도메인 모델이 없다.** CSV 행이 `Map` 그대로 전 계층을 돌아다니고 `row.Has("To") ? row["To"] : ""` 식 방어적 접근이 **5개 파일에 47번** 나온다. 열 하나를 추가하면 어디를 고쳐야 하는지 알려주는 장치가 없다 | `ActionDispatcher` 8 · `Config` 15 · `ManagerGui` 14 · `MenuBuilder` 2 · `OutlookTemplate` 2 |
| **액션 종류가 두 곳에 하드코딩**돼 있다. 한쪽만 고쳐도 아무도 알려주지 않는다 | 실행: `src/ActionDispatcher.ahk:25-31` / 검증: `src/Config.ahk:395-415` |
| **필수 헤더 목록이 5개 호출 지점에 흩어져** 있다 | `src/Config.ahk:157, 189, 199, 236` |
| **`AppConfig`가 신 객체다.** 경로 결정 · CSV 파싱 · 도메인 상태 · 수신자 해석 · 검증 · 롤백 리로드 6가지를 한다. 게다가 `OnReload` 콜백으로 **전역 단축키 재등록과 트레이 메뉴 재구성까지 손을 뻗는다** | `src/Config.ahk` 전체, `OnReload` → `src/OutlookTemplate.ahk:82` |
| **의존 방향이 거꾸로다.** `MenuBuilder`가 `ManagerGui`를 include한다 — 팝업 하단에 "설정 열기" 항목 하나를 붙이려고 743줄 설정 창을 끌고 온다. `Config`는 본문 평문 변환 때문에 `HtmlClipboard`에 의존한다 | `src/MenuBuilder.ahk:2-4`, `src/Config.ahk:3` |
| **같은 일이 두세 번 구현**돼 있다. 메뉴/CSV 열거가 트레이 · 팝업 · 설정창 3곳, "클립보드 서식을 템플릿으로 저장"이 2곳 | `OutlookTemplate.ahk:270-314`, `MenuBuilder.ahk`, `ManagerGui.ahk` / `OutlookTemplate.ahk:345`, `ManagerGui.ahk:559` |
| **전부 전역 static 싱글톤**이고 협력자를 인자로 받지 않는다. 테스트가 실제 폴더와 실제 GUI를 상대로 앱 전체를 구동할 수밖에 없다 | 모든 `src/*.ahk` |
| **자동화가 90줄 단일 메서드**다. 키 순서가 인라인이고 두 Outlook 차이가 `if` 분기로 섞여 있다. 고정 대기 합계 **4,180ms**(Cc·본문 포함) / **3,530ms**(Cc 없음) | `src/OutlookForwarder.ahk:46-130` |
| **설정 저장소가 없다.** 타이밍 프리셋 같은 값이 살 곳이 없다 | — |
| **`ManagerGui` 743줄 단일 클래스**, 절대 좌표 배치, `OnResize` 본문이 비어 있음, 드롭다운 인덱스를 `Map` 순회 횟수로 계산 | `src/ManagerGui.ahk` |

**반대로 빌드·서명·릴리즈 파이프라인은 상태가 좋다.** 소스 격리 복사, 해시 영수증, 3파일 계약,
원격 다이제스트 검증까지 갖춰져 있다. **재설계 중에 건드리지 않는다.**

---

## 2. 목표 모듈 구조

**4계층 + 조립 루트, 13개 파일.** 파일을 30개로 쪼개지 않는다 — 응집도 높은 작은 클래스는
한 파일에 묶어야 한 사람 머릿속에 전체가 들어오고, AI에게 수정을 지시할 때 열어야 할 파일도 적다.

```
OutlookTemplate.ahk              (루트 6줄 래퍼 — 빌드 스크립트 호환 유지)
└─ src/OutlookTemplate.ahk       [L4] 조립 루트

src/infra/                       [L0] OS 경계
  CsvStore.ahk                   TSV 파싱·직렬화, 원자적 쓰기, 휘지통 I/O
  ClipboardService.ahk           CF_HTML 읽기·쓰기, 스냅샷 복원, StripHtml
  WindowDriver.ahk               창·키보드·대기 래퍼. ★ 발송 키 차단 가드가 여기
  StartupManager.ahk             시작프로그램 등록

src/domain/                      [L1] 순수 도메인 (I/O·GUI·Win32 금지)
  Models.ahk                     값 객체 + 선언적 스키마 + RowMapper
  Catalog.ahk                    불변 스냅샷, 그룹 토큰 전개, BuildComposeDraft
  ActionRegistry.ahk             액션 정의 한 곳 (Validate/Prepare/Execute)

src/app/                         [L2] 응용 서비스
  Repository.ahk                 경로·시딩·로드·스냅샷 교체·외부 편집·클립보드→본문
  SettingsStore.ahk              settings.ini 스키마·로드·원자 저장·검증
  ComposeAdapter.ahk             ComposeDraft + 타이밍 → 키 입력 (클라이언트별 어댑터)
  Migration.ahk                  구버전 데이터 이관

src/ui/                          [L3] 화면
  MenuPresenter.ahk              팝업·트레이·Win+Shift+Z 상태 머신
  ManagerWindow.ahk              창 수명, 탭 호스트, 앵커 기반 리사이즈
  ManagerTabs.ahk                탭 3개 (메뉴/조망 · 수신자그룹 · 본문)
```

| 파일 | 상태 | 단일 책임 |
|---|---|---|
| `OutlookTemplate.ahk` (루트) | **유지** | 6줄 래퍼. 빌드·서명 스크립트 호환 100% 유지 |
| `src/OutlookTemplate.ahk` | **추출·슬림화** | CLI 인자, 뮤텍스, **모든 `#Include`**, 객체 생성과 배선, 종료 (~120줄) |
| `infra/CsvStore.ahk` | **추출** (`CsvReader`+`AtomicSettings`) | TSV/CSV 파싱·직렬화, `ReplaceFileW` 원자 쓰기, 5슬롯 순환 백업 |
| `infra/ClipboardService.ahk` | **추출** (`HtmlClipboard`) | `CF_HTML` 처리. `StripHtml`은 정적 헬퍼로 노출 |
| `infra/WindowDriver.ahk` | **신규** (~90줄) | `WinExist`/`WinActivate`/`Send`/`Sleep` 래퍼. **INV-01 발송 키 차단**, **INV-06 수정키 해제 대기**. 테스트에서 `FakeWindowDriver`로 교체 |
| `infra/StartupManager.ahk` | **유지** | 시작프로그램 |
| `domain/Models.ahk` | **신규** (~180줄) | `MenuRow`·`ApprovalLevel`·`RecipientEntry`·`BodyTemplate`·`ComposeDraft`·`ValidationResult` + `RowMapper` |
| `domain/Catalog.ahk` | **추출** (`AppConfig` 도메인 부분) | 불변 스냅샷. 그룹 전개, `BuildComposeDraft`, `ValidateAll`, UI용 정렬 조회 |
| `domain/ActionRegistry.ahk` | **추출** (두 `switch` 통합) | 액션 정의를 **단 한 곳**에 등록 |
| `app/Repository.ahk` | **추출** (`AppConfig` I/O 부분) | 경로·시딩·로드·원자적 스냅샷 교체·외부 편집 감시·클립보드→본문 저장 |
| `app/SettingsStore.ahk` | **신규** (~120줄) | `settings.ini` 스키마·기본값·검증·원자 저장·`OnChanged` |
| `app/ComposeAdapter.ahk` | **추출·재설계** (`OutlookForwarder`) | `NewOutlookAdapter` / `ClassicOutlookAdapter` |
| `app/Migration.ahk` | **유지·범위 제한** | 구버전 이관 (`Repository` 초기화 시 **시딩보다 먼저** 호출) |
| `ui/MenuPresenter.ahk` | **추출** (`MenuBuilder`+진입점 메뉴 로직) | 팝업·트레이·단축키 상태 머신. **`ManagerWindow`를 include하지 않고 콜백으로 호출** |
| `ui/ManagerWindow.ahk` | **추출** (`ManagerGui` 프레임) | 창·탭 컨테이너·툴바·상태바·`BindAnchor` 리사이즈 (~200줄) |
| `ui/ManagerTabs.ahk` | **추출** (`ManagerGui` 탭) | 탭 3개 클래스. **CSV를 다시 읽지 않고 `Catalog`에 바인딩** |

### 2.1 의존 규칙

```
L4 조립 루트 → 전부
L3 UI        → L2, L1
L2 응용      → L1, L0
L1 도메인    → (아무것도 참조하지 않음)
L0 인프라    → (아무것도 참조하지 않음)
```

- **도메인은 GUI · 창 · 키보드 · 클립보드 · 파일 I/O를 호출하지 않는다**
- **응용 계층은 UI의 존재를 모른다** (`MenuBuilder`→`ManagerGui`, `AppConfig`→단축키 재등록 전면 제거)
- UI는 CSV를 직접 읽거나 쓰지 않는다
- 객체 생성과 배선은 **조립 루트에서만** 한다

AHK v2는 이를 언어로 강제할 수 없다. 두 가지로 대신한다.

1. **모든 `#Include`를 조립 루트(와 테스트 러너)에 모은다.** L0 → L1 → L2 → L3 순서로 한 번에
   포함하고, 포함되는 파일에는 정의만 둔다
2. **10줄짜리 정적 검사로 빌드를 실패시킨다** — `src/domain/*.ahk`에 `Gui(`, `Menu(`, `Send`,
   `WinActivate`, `A_Clipboard`, `FileOpen`, `FileRead` 토큰이 등장하면 거부

### 2.2 47개 `row.Has()`를 없애는 방법

`Models.ahk`에 타입마다 선언적 스키마를 두고, `RowMapper`가 **경계에서 한 번만** 적용한다.

```autohotkey
class MenuRow {
    static Schema := [
        { col: "row_no",        prop: "RowNo",      required: true,  default: "" },
        { col: "enabled",       prop: "Enabled",    required: false, default: "1" },
        { col: "level1",        prop: "Level1",     required: true,  default: "" },
        { col: "level2",        prop: "Level2",     required: false, default: "" },
        { col: "cc_groups",     prop: "CcGroups",   required: false, default: "" },
        { col: "to_override",   prop: "ToOverride", required: false, default: "" },
        { col: "cc_override",   prop: "CcOverride", required: false, default: "" },
        { col: "body_override", prop: "BodyOverride", required: false, default: "" }
    ]
    IsSeparator => (this.Level1 = "[sep]" || this.Level2 = "[sep]")
}
```

얻는 것:

1. **필수 헤더 목록이 자동 도출된다** — `RowMapper.RequiredColumns(MenuRow)`.
   `Config.ahk` 5곳의 하드코딩이 사라진다
2. 누락된 선택 열에 `default`와 `Trim()`이 **한 번만** 적용된다
3. 이후 모든 코드는 `row.CcGroups`를 쓴다. **프로퍼티 이름을 오타 내면 AHK v2가 빈 문자열로
   조용히 넘어가는 대신 즉시 `PropertyError`를 던진다** — 버그가 그 자리에서 잡힌다
4. **모르는 열은 `ExtraColumns`에 보존**해 다시 쓸 때 되돌려 놓는다. 손으로 추가한 메모 열이
   앱을 거치며 사라지지 않는다

`row.Has(...)` 방어는 **`CsvStore` → `RowMapper` 경계에서 끝난다.**

### 2.3 액션 정의를 한 곳으로

검증(`Config.ValidateAll`)과 실행(`ActionDispatcher.Dispatch`)의 두 `switch`를
**레지스트리 하나**로 합친다. 액션마다 세 동작을 **같이** 둔다.

```
액션 이름 → Validate(row, catalog) / Prepare(row, catalog, settings) / Execute(prepared, ctx)
```

- `Validate` — 필요한 필드와 참조 검사
- `Prepare` — **부작용 없이** `ComposeDraft` 생성
- `Execute` — 준비된 내용을 서비스에 전달

설정 검증도, 실제 디스패치도, **미리보기도** 이 레지스트리를 조회한다.
등록 시 세 함수의 존재를 검사하므로 "검증만 추가하고 실행을 빠뜨리는" 오류가 즉시 드러난다.

**`Prepare`가 핵심이다.** 미리보기와 실제 실행이 같은 `Prepare`를 쓰기 때문에
[SPEC.md §6.1](SPEC.md)의 전체 조망 표가 Outlook 없이 동작하고, **화면에 보이는 것이 실제로
들어가는 것**이 보장된다.

### 2.4 `AppConfig` 6가지 책임 분리

| 현재 | 이동할 곳 |
|---|---|
| 경로·시딩 | `Repository` (기준 경로는 조립 루트가 결정) |
| CSV 읽기·쓰기 | `Repository` → `CsvStore` |
| 현재 설정 상태 | `Repository`가 소유하는 불변 `Catalog` 스냅샷 |
| 수신자·본문 해석 | `Catalog` |
| 검증 | `Models` 스키마 + `ActionRegistry` |
| 리로드·적용 | `Repository` |
| **단축키 재등록 (`OnReload`)** | **`MenuPresenter`.** 설정 객체가 단축키를 부르는 구조는 없어진다 |

리로드 순서:

1. 후보 스냅샷을 **별도로** 읽는다
2. 데이터·참조·액션을 검증한다
3. 새 메뉴·단축키 적용 계획을 준비한다
4. 성공하면 현재 스냅샷을 **대입 한 줄로** 교체한다
5. UI를 새 스냅샷으로 갱신한다

실패하면 이전 실행 상태를 유지한다. **긴 로딩 전체를 `Critical`로 묶지 않고** 실제 교체 구간만
보호한다. 여러 파일을 하나의 트랜잭션인 것처럼 가장하지 않는다 — 외부 편집 후 적용이 실패했다면
**"파일은 변경됨, 실행에는 미적용"**이라고 표시한다.

### 2.5 작성 어댑터 경계

`ComposeAdapter`는 **무엇을 채울지**(`ComposeDraft`, 순수 데이터)와 **어떻게 입력할지**(어댑터)를 나눈다.

```
ComposeDraft { To[], Cc[], HtmlBody, PlainBody, Timing{...} }
```

어댑터는 추상 베이스 클래스나 상속 트리 없이 같은 메서드 관례만 따른다.

```
Matches(windowInfo)
SupportedFields()
CheckSupported(draft)
FillDraft(draft, windowDriver, timing)
```

생성 시 필요한 메서드의 존재를 확인하면 충분하다. 어댑터 목록과 선택 규칙도 같은 파일에 둬서
새 클라이언트를 다른 곳에 등록할 필요가 없게 한다. **범용 키보드 워크플로 DSL은 만들지 않는다** —
짧은 일반 AHK 코드가 이해·검증 비용이 낮다.

타이밍은 처음부터 `OpenCompose`·`CommitRecipient`·`AfterPaste` 같은 **이름 있는 값**으로 받는다.
프리셋을 추가한다고 어댑터의 숫자를 고치지 않는다.

**중요:** 키보드와 클립보드만으로는 필드 포커스를 항상 증명할 수 없다. 그래서
"발송 가능성이 검증됨"으로 표현하지 않고, **자동 검증의 범위와 사용자가 초안을 검토해야 하는
경계를 구분해 표시한다.** 어떤 어댑터에도 발송 단계는 없다.

### 2.6 싱글톤 대신 인스턴스

상태를 가진 핵심 객체(`Catalog`, `Repository`, `SettingsStore`, `WindowDriver`,
`ClipboardService`, `ComposeAdapter`)는 **일반 인스턴스**로 바꾼다.
순수 CSV 처리나 작은 Win32 유틸리티는 정적 함수로 남긴다.

AHK v2에서 생성자에 인자 2~3개를 넘기는 비용은 0이고, 그 대가로
① 리로드 롤백이 **대입 한 줄**로 끝나고
② 테스트가 실제 Outlook·실제 클립보드·실제 `UserSetting/`을 건드리지 않고 격리된 인스턴스로 돈다.

**DI 컨테이너는 만들지 않는다.** 조립 루트에서 15줄 안에 직접 생성해 넘기면 끝이다.

### 2.7 테스트 하네스

각 테스트가 제각각 `Assert()`를 정의하고 앱 전체를 띄우는 구조를 벗어나,
**80줄짜리 공용 `tests/TestHarness.ahk`**를 둔다.

- `RunCase(name, featureId, callback)` — 공통 Assert, 사례별 PASS/FAIL, `--case`/`--feature` 선택 실행
- 실패 시 비정상 종료 (기존 `build.ps1` 게이트에 그대로 연결)
- **`FakeWindowDriver`** — `SentKeys[]` · `Sleeps[]` · `ActivatedWindows[]`에 호출 이력을 기록하고
  창 상태를 정해진 순서로 반환
- **`MemoryClipboard`** — Win32 클립보드를 건드리지 않음
- 파일 테스트는 전용 임시 폴더 사용

**별도 mocking framework는 필요 없다.**

이로써 Outlook이 실행되지 않은 환경에서도 *"1번 누름 + Approval Request - Team A 의 3번 항목(`MailTemplate03`)을 고르면 `^f` 후 To에 A를,
Cc에 B·C를 넣고, `Safe` 프리셋 지연을 기다린 뒤 HTML 본문을 붙여넣고, **발송 키는 절대 누르지
않는다**"*는 전체 시나리오를 밀리초 단위로 검증할 수 있다.

---

## 3. 이행 경로: 점진적 전환 (전면 재작성 아님)

**서로 모르게 진행한 두 검토가 둘 다 (B) 점진적 전환을 택했다.** 근거도 같다 —
이미 1.0 재작성에서 기능이 빠졌고(제목·Bcc·지연 프리셋·3번 수신자만·`Win+Shift+E`),
동작 계약이 기록돼 있지 않은 상태에서 같은 방식을 반복할 이유가 없다.

**임시 연결부를 영구히 남기지 않는다.** 실제 사용 경로를 전환한 뒤 옛 구현을 제거한다.

| 단계 | 작업 | 끝나면 검증 가능한 것 |
|---|---|---|
| **0** | [SPEC.md](SPEC.md) 확정 (§7 DEC-01~03 결정) + 현재 동작 기준선 기록 | 구현·계획·제외 범위가 구분됨. 50개 조합의 현재 To/Cc/본문이 비교 가능한 형태로 보존됨 |
| **1** | `TestHarness` + `CsvStore` + `Models`/`RowMapper` + `Migration` 순서 교정 | 인코딩·구분자·백업·이관의 기반. **무-BOM 파일을 UTF-8로 단정해 덮어쓰는 손상 경로 제거** |
| **2** | `Catalog` + `ActionRegistry` + `FakeWindowDriver` | **★ 사람이 Outlook을 조작하지 않아도 동작을 검증할 수 있게 되는 첫 관문.** 기존 실행 경로는 그대로 두고 새 `ComposeDraft`만 병행 생성해 기준선과 대조 |
| **3** | `WindowDriver` + `ComposeAdapter` + `MenuPresenter` | **★ 일상 업무가 검증 가능하게 동등 이상이 되는 분기점.** `Win+Shift+Z` 1/2/3번 복원, 팝아웃 창 바인딩, 발송 차단 가드, 클립보드 복원 지연 적용 |
| **4** | `EditSession` + `ManagerWindow` (메뉴 · 수신자그룹 · 본문 탭) | 엑셀을 열지 않고 설정을 고친다. 고치는 판단이 L1 로 내려가 **화면 없이 검증된다** |
| **5** | 설정 탭(타이밍 · Tab 이동 테스트 — 1.4.1 에 지움) + `TableDiff` 를 거치는 엑셀 왕복 · 백업 되돌리기 + 내장 HTML 편집 | 바깥에서 고친 것을 **받아들이기 전에 눈으로 보고** 판단한다 |
| **6** | 새 경로로 대체된 레거시 제거, `src/legacy/` 정리 | 두 구현을 영구 유지하지 않음. **엔진이 하나뿐이 되어 `Engine` 설정과 모든 분기가 사라짐** |
| **7** | `app/UpdateManager.ahk` — 공개 GitHub 저장소에서 받는다(1.4.0 까지는 사내 공유 폴더 채널 `LocalShare` 와 비공개 저장소용 토큰도 있었다), 설치 프로그램 방식 적용 | 실제 서명된 이전 버전에서 종단 업그레이드 검증 ([SPEC.md §7.0](SPEC.md)). **기본값 `Channel=Off`** — 켜지 않으면 네트워크로 나가지 않는다 |

7단계를 마지막에 두는 이유는 **업데이트가 고장나면 고치는 수단까지 같이 잃기 때문**이다.
앞 단계가 안정된 뒤에 붙인다. 다만 설계는 이미 확정되어 있고([SPEC.md §7.0](SPEC.md)),
새 릴리즈 자산도 파이프라인 수정도 필요 없다는 것이 코드로 확인되어 있다.

**2단계가 왜 중요한가:** 이 관문을 넘으면 이후 모든 변경이 싸진다. 그 전까지는 모든 확인이
사람이 Outlook을 직접 조작하는 수동 검증이다.

### 3.0 지금까지 (0~7단계 완료, 2026-11-08)

0~7단계가 코드와 테스트로 끝났다. 21개 테스트 파일, 643개 케이스가 `scripts/build.ps1`에서
돌고 전부 통과한다 (경고 0).

**7단계(자동 업데이트)는 기본으로 꺼져 있다.** `settings.ini`의 `[Update] Channel`이
`Off`이면 네트워크로 한 번도 나가지 않는다. 업데이트는 고장나면 **고치는 수단까지 같이
잃는** 기능이라, 새 엔진을 `Legacy`로 두었던 것과 같은 이유로 켜겠다고 해야 켜진다.
판단은 `domain/UpdatePlan.ahk`에 전부 모여 있어 네트워크·서명 없이 검증된다.

1.1.4 ~ 1.3.x 에는 트레이가 릴리즈 페이지만 열어서 업데이트 창이 **아무도 부르지 않는
코드**였다(§3.1 의 그 위험). 공개 저장소로 옮긴 1.4.0 에 다시 배선했고, 기본값은 그대로
`Off` 이되 **처음 한 번 묻는다** — 켜는 길이 창 하나뿐이면 사실상 아무도 켜지 않는다.
켜는 것은 확인뿐이고 설치는 언제나 사용자가 고른다 ([SPEC.md §7.0](SPEC.md)).

**엔진은 하나뿐이다.** 6단계에서 옛 구현(`Config` · `MenuBuilder` · `OutlookForwarder` ·
`ActionDispatcher` · `ManagerGui` · `CsvReader` · `AtomicSettings`)과 `src/legacy/`의 v0.5
원본을 지웠고, 그와 함께 `settings.ini`의 `Engine` 키와 모든 분기가 사라졌다. 쓰던 PC의
`settings.ini`에 남아 있는 `Engine=` 줄은 **모르는 키로 보존되고 무시된다** — 사용자가 쓴
줄을 말없이 지우지는 않는다. v0.5 원본이 필요하면 git 기록에 그대로 있다.

`ui/MenuPresenter`가 `Win+Shift+Z`와 트레이를 통째로 가진다. `Repository`가 `.tsv`를
읽거나(없으면) 옛 `.csv`를 메모리에서 변환해 읽고(디스크는 건드리지 않는다),
`ActionRegistry` → `ComposerBridge` → `ComposeAdapter`가 초안을 만든다.

**옛 트레이에 있던 것 중 새 화면이 대신하지 않는 것은 그대로 옮겼다** — 설정 폴더 열기,
윈도우 시작 시 자동 실행, 정보. 1.0 재작성에서 기능이 조용히 빠진 전례가 있어서
(§3 서두), 트레이 콜백 열 개가 배선돼 있는지를 `test_entrypoint`와 `test_menupresenter`가
양쪽에서 못 박는다. 본문 서식을 클립보드에서 가져오는 기능은 설정 화면 본문 탭에 이미
있으므로 트레이에 복제하지 않고 **그 탭을 여는 항목**으로 뒀다.

고치는 경로는 `ManagerWindow`(클릭) → `EditSession`(판단) → `Repository.SaveDraft`(검증 후
원자적 기록) → 루트의 `ApplyManagerChanges`(스냅샷 교체)이고, **검증을 통과하기 전에는
아무것도 쓰지 않는다.** 창을 열고 닫기만 하면 파일이 한 바이트도 바뀌지 않는다.

**되돌아갈 옛 엔진이 없어졌으므로 실패 경로를 바꿨다.** 시작할 때 설정 검증에 실패하면
(1) 무엇이 잘못됐는지 보여주고 (2) 고칠 설정 화면을 열어 주고 (3) 설정 폴더와 스냅샷 폴더를
알려주고 (4) **단축키를 등록하지 않는다.** 깨진 설정으로 Outlook에 키를 보내는 것보다
아무 일도 하지 않는 편이 낫다. 단축키가 하나도 없으면 AHK가 스크립트를 끝내 버리므로
`Persistent(true)`를 먼저 건다 — 안 그러면 고칠 화면까지 같이 사라진다.

**아직 남은 것은 실제 Outlook 검증 하나다.** `FakeWindowDriver`로 키 순서·발송 차단·클립보드
복원까지 검증했지만, New Outlook(WebView2)의 실제 Tab 순서와 타이밍은 사람이 한 번 봐야 한다.
검증 전에는 `templates/default_data`의 `.csv`를 `.tsv`로 이관하지 않는다(DEC-06).

처음 두 단계는 Outlook을 아예
건드리지 않는다 — 미리보기 창으로 **54줄(1번 누름 27 + 2번 누름 27)** 의 수신자·본문을 먼저
대조하고, 설정 화면이 같은 자료를 같게 보여주는지 확인한다. 미리보기와 실제 전달은 같은
`BuildComposeDraft`에서 나오므로, 미리보기가 맞으면 실제 전달도 맞다.
같은 54줄을 `--self-test`가 릴리즈마다 중립 시드로 다시 만들어 본다.

이관(DEC-06)에 쓸 동치성 근거는 `tests/test_repository.ahk` §3에 있다 — DEC-10 이후 변환은
**1:1 복사**이고(옛 행 하나 → 새 행 하나), **모든 행에서 수신자와 본문이 원래와 같다**는 것을
실제 데이터로 확인한다. 기준값은 새 엔진을 쓰지 않고 옛 규칙으로 따로 계산하므로
"둘 다 똑같이 틀린" 경우가 걸러진다. 합치는 변환에 있던 판단(가장 흔한 값 뽑기, 예외 해소,
되검산)은 DEC-10 과 함께 313줄째로 사라졌다 — 판단이 없으면 틀릴 자리도 없다.

설정 화면이 안전한 근거는 같은 파일 §7(`F-138`~`F-146`)과 `tests/test_editsession.ahk`에 있다 —
검증에 실패하면 파일이 한 바이트도 바뀌지 않고, 꺼둔 행과 손으로 추가한 열이 저장을 거쳐도
살아 남고, 그룹 이름 변경이 `menus_current.tsv` 참조를 **토큰 단위로** 함께 고친다.

바깥에서 고친 것을 들여올 때(엑셀 저장본)는 `tests/test_tablediff.ahk`가 근거다 —
순서만 바뀐 것과 내용이 바뀐 것을 구별하고, 구분선 하나를 지운 것이 전부의 변경으로 번지지
않으며, 사라진 추가 열을 잡는다. 들여온 것은 **되돌리기 한 번으로 취소되고**, 파일에는
`[저장]`을 눌러야 들어간다.

**경고는 창이 아니라 테스트 출력으로 나온다.** `tests/TestHarness.ahk`가 `#Warn All, StdOut`을
걸고, `scripts/build.ps1`이 출력에서 `==> Warning:`을 찾아 빌드를 실패시킨다. 테스트가 어떤
클래스를 `#Include` 하지 않은 채 참조하면 AHK v2는 기본적으로 **모달 창**을 띄우는데, 그러면
빌드가 사람이 누를 때까지 멈추고 사용자 화면을 막는다(실제로 세 번 겪었다). `LocalSameAsGlobal`
하나만 끈다 — 하네스의 `T`와 fixture의 `Fx`가 전역 이름을 차지해 지역변수 `t`·`fx`가 전부
걸리는데, 그것까지 켜두면 진짜 신호가 묻힌다.

### 3.1 알려진 결함은 언제 고치는가

알려진 결함들은 **해당 경계를 옮기는 단계에 흡수한다.**
먼저 전부 고친 뒤 같은 코드를 다시 옮기는 것도, 구조 변경이 끝날 때까지 전부 미루는 것도 피한다.

| 결함 | 흡수 단계 |
|---|---|
| 무-BOM 파일 UTF-8 단정 손상 (F-4a) · pl-PL `;` 충돌 (F-4b) | **1단계** |
| 마이그레이션 배선·순서 (F-5) | **1.1.1 — 기능을 제거해 닫았다.** 6단계에서 배선했더니 **첫 설치를 망가뜨렸다.** 그 변환기는 실제 v0.5 형식을 잘못 읽었다 — 진짜 파일의 메뉴 항목은 `1=item1\|reviewer2`(규칙 ID \| 사람 이름)이고 수신자는 `[Rule.메뉴.item1]` 의 `ToGroups`/`CcGroups` 에 있는데, 변환기는 그것을 "이메일\|그룹"으로 읽고 `[Rule.*]` 은 보지도 않았다. 결과는 존재하지 않는 토큰만 가득한 설정이고, **시드보다 먼저 돌기 때문에** 멀쩡한 기본값이 쓰이지도 못한다. 표본 하나로 `[Rule.*]` 의미를 역추적해 고치기보다 지우는 쪽을 골랐다 — 그 경로를 필요로 하는 사람이 없고(쓰던 사람은 이미 `.csv`, 새로 쓰는 사람은 설치 프로그램이 기본값을 깐다), 남겨 두면 득 없이 첫 실행만 막는다. `tests/test_apppaths.ahk` §5 와 `test_entrypoint` 가 다시 붙지 못하게 지킨다 |
| **쓰이지 않는 코드가 조용히 썩는다** | **1.1.1 — 교훈.** 위 변환기는 **아무도 부르지 않아서** 틀린 채로 2년을 버텼다. 테스트는 있었지만 그 테스트도 상상한 형식으로 쓰여 있어 함께 틀렸다. 죽은 코드를 "나중에 쓸지 모르니" 남겨 두면, 켜는 날이 곧 사고 나는 날이다. 지우거나, 실제 입력으로 검증하거나, 둘 중 하나다 |
| **`MsgBox` 가 길을 막아 테스트가 못 들어간다** | **1.1.3 — 교훈이자 수단.** `[엑셀에서 열기]` 는 "먼저 \[저장\] 을 누르세요" 라고 안내했지만 그 `[저장]` 은 고친 것이 없으면 거부했다 — **안내문이 시키는 대로 해도 아무 일도 일어나지 않는 막다른 길.** 통과시켜 본 적이 없어서 드러나지 않았고, 통과시킬 수 없었던 이유는 저장 경로가 `MsgBox` 와 한 덩어리였기 때문이다(부르면 테스트가 멈춘다). 고치는 방법은 둘: **성공 경로에서 창을 띄우지 않기**(알맹이를 `_SaveNow()` 로 떼어 결과만 돌려준다), 그리고 **알림에 주입 자리 내기**(`Notify`). 1.1.1 · 1.1.2 와 묶어 보면 세 번 연속 "돌려본 적 없는 코드" 다. GUI 분기를 짤 때는 **그 분기를 테스트가 어떻게 통과할지**를 먼저 정한다 |
| **같은 규칙을 두 곳에 적어 두면 어긋난다** | **1.1.4 — 재발.** 본문 HTML 파일을 어디서 찾을지가 엔진(`BodyLoader`)과 설정 창(`ManagerWindow`) 양쪽에 따로 적혀 있었다. 엔진은 설정 폴더 기준과 `bodies` 기준 **두 자리를 다** 봤고, 설정 창은 `bodies` 한 자리만 봤다. 옛 `bodies.csv` 에서 온 `templates/emailBody01.html` 같은 이름이면 설정 창은 영영 없는 파일을 가리킨다 — 본문 탭의 네 기능이 전부 막혔다. 메일은 멀쩡히 나갔으므로 오래 드러나지 않았다. **§3.1 맨 위의 "액션 종류가 두 곳에 하드코딩" 과 같은 병이다.** 자리 계산을 `BodyTemplate.PathCandidates` 하나로 모았고, 두 쪽이 같은 파일을 고르는지 대조하는 테스트(MGR-20)가 지킨다. 교훈: 엔진 쪽만 테스트하면 **UI 가 같은 질문에 다르게 답하는 것**은 잡히지 않는다 |
| **"던지지 않는다" 는 아무것도 보장하지 않는다** | **1.1.4 — 재발.** 1단 구분선(`level1=[sep]`)이 팝업에 하나도 안 그려지고 있었다. SPEC 이 규정하고, 설정 화면이 만들어 주고, `MenuPresenter` 에 그리는 가지까지 있었는데 — `Catalog.Level1Names` 가 구분선을 빼고 주어서 **그 가지는 한 번도 실행된 적이 없었다.** 팝업 테스트는 `T.NoThrow(() => p.BuildPopup(1))` 뿐이었고, 아무것도 안 그려져도 통과한다. GUI 는 결과를 들여다보기 어려우니 **무엇을 받아 그리는지**(입력 목록)를 대신 검증한다. §3.1 의 "for 루프 변수가 클로저로 안 넘어가 테스트 6개가 아무것도 검증하지 않던" 건과 같은 병 — **통과가 무엇을 뜻하는지**를 따져야 한다 |
| 첫 실행 시드 파일 이름 잘림 | **6단계 — 해결됨.** 옛 `AppConfig.CopyDirectoryContents`는 시드 경로에 `..\`가 있으면 그 길이 차이만큼 파일 이름 앞을 잘라서 복사했다(`menus.csv` → `sv`, `templates\` → `es\`). 실제 `UserSetting`에 `csv` · `sv` · `nts.csv` · `es\` 가 그렇게 남아 있었다. `AppPaths.CopyMissingFiles`가 시드 경로를 **먼저 정규화**한다. 재현 테스트는 `tests/test_apppaths.ahk` |
| 데이터 해석·액션 규칙·필수 헤더 분산 | **2단계** |
| 팝아웃 창 `hwnd` 불일치 (F-1a) · 고정 Bcc Tab 밀림 (F-1b) · WebView2 클립보드 레이스 (F-1c) · 지연 프리셋 (F-1d) | **3단계** |
| 저장·리로드·단축키 일관성 (F-7) | 3단계 (`MenuPresenter` 이동 시) |
| 빈 `OnResize` (U-4) · 드롭다운 인덱스 (U-4) · `Shell.Explorer` IE 모드 (U-5) | **4단계 — 해결됨.** 새 창은 크기 고정이라 `OnResize`가 아예 없고, 드롭다운·표의 모든 선택은 데이터 위치를 따로 들고 있으며(화면 줄 번호와 섞지 않는다), 미리보기를 창에 끼워 넣지 않고 기본 브라우저로 띄우므로 IE7 모드 자체가 없다. 저장하는 HTML 머리에 `IE=edge`·`charset=utf-8`을 넣는다 |
| `RunWait` 외부 편집 (U-1) | **4단계 — 해결됨.** `ShellRunner`가 `Run`만 쓴다(기다리지 않는다). 편집기를 닫을 때까지 앱이 멈추지 않는다 |
| 인앱 HTML 편집 (U-1) · 백업 이력·Diff (F-7) | **5단계 — 해결됨.** 짧은 수정용 내장 편집기를 넣었고(쓰기 실패 시 창을 닫지 않는다), 백업은 슬롯 목록에서 고르면 `TableDiff`로 무엇이 달라지는지 보여준 뒤에만 반영한다 |
| 초안 준비 이력 (F-3) · `RunCommand` 경계 (F-6) | 5단계. 다만 설정 화면에서는 `runcommand` 줄을 **만들 수 없게** 해 두었다 (동작 선택 목록에 없다, NG-05) |

일상 사용을 막는 긴급 수정만 별도로 먼저 처리한다.

### 3.2 `src/legacy/` 처리 — **6단계에서 끝남**

`OutlookTemplate_v0.5.ahk`(3,889줄) · `TM_approval_html_clipboard.ahk` ·
`TM_approval_i18n.ahk` 총 4,549줄이 트리에 남아 있었다. 계획대로 처리했다.

- **0단계에서**: v0.5의 동작 계약을 [SPEC.md](SPEC.md)와 테스트로 옮겼다
  (`Win+Shift+Z` 1/2/3번 의미, `ResolveRule`에 `action` 인자 없음,
  `result["Subject"] := ""`, `[Automation]` 섹션 전체)
- **이관 규칙**: `app/LegacyImport.ahk`로 옮겼고, 6단계에서 **처음으로 배선됐다**
- **6단계에서**: 트리에서 **삭제했다.** 원문은 Git 이력에 그대로 있다 —
  이 문단을 쓴 커밋의 부모를 보면 된다.
  참조 가능한 소스처럼 남겨두면 다음 수정자가 다시 가져다 쓴다

같은 이유로 옛 엔진 7개 파일(`Config` · `CsvReader` · `AtomicSettings` · `MenuBuilder` ·
`OutlookForwarder` · `ActionDispatcher` · `ManagerGui`)도 함께 지웠다. 그중 새 쪽에도
필요한 것 — 설정 폴더를 찾고 첫 실행에 채우는 일, CF_HTML 클립보드, 윈도우 시작 등록 —
만 각자의 계층으로 옮겼다(`infra/AppPaths` · `infra/HtmlClipboard` · `infra/StartupManager`).
`src/` 바로 아래에는 조립 루트 하나만 남았고, `test_entrypoint`가 그것을 검사한다.

---

## 4. 과잉 설계 방지 (하지 않을 것)

사용자 1명 · 2,809줄 AHK v2 규모에서 도입하면 독이 되는 것들이다.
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
   리사이즈는 **30줄짜리 `BindAnchor(ctrl, "wh")` 헬퍼**로 끝낸다
7. **DB · ORM · SQLite · JSON** — 사람이 엑셀로 보고 고치는 워크플로를 파괴한다.
   앱이 읽는 표는 TSV, 사람이 고치는 원본은 `.xlsx` 통합문서(1.3.0~, SPEC §6), 본문은 HTML,
   환경설정은 INI 가 이 규모의 최적 조합이다
8. **"1 클래스 = 1 파일" 교조주의** — 파일을 30개로 늘리면 AI에게 수정을 지시할 때 열어야 할
   파일만 늘어난다. 13개 내외를 유지한다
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

**짧은 고삐:** `SettingsStore`는 **파일 로드·저장·기본값·검증**과 **단일 컨트롤 값 바인딩
헬퍼**(`BindControl(guiCtrl, "TimingPreset")`)만 제공한다. **레이아웃은 절대 책임지지 않는다.**
컨트롤을 어디에 둘지는 탭 클래스에서 평범한 `gui.Add(...)`로 명시적으로 적는다.

두 번째 위험은 **명세-코드 동기화 검사가 까다로워지는 것**이다. 함수 이름이나 줄 번호까지
검사하면 조금만 고쳐도 형식적 오류가 나서 결국 검사를 꺼버린다. 검사는 딱 두 가지만
느슨하게 한다 — ① `SPEC.md`의 활성 기능 ID가 `src/`·`tests/` 주석에 존재하는지,
② 데이터 계약의 열 이름이 `Models.ahk`의 `Schema`와 일치하는지.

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
- `CsvReader`의 파싱 핵심 · `HtmlClipboard`의 `CF_HTML` 처리 핵심 · `AtomicSettings`의
  `ReplaceFileW` 쓰기 · `StartupManager`
