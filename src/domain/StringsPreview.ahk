#Requires AutoHotkey v2.0

; ==============================================================================
; domain/StringsPreview.ahk - 화면 글자 표 (Preview). 키 -> [ko, en, pl]
;
; 계층: L1 도메인. 순수 자료. 조회는 I18n 이 한다 (I18n.Sources 에 이 클래스가 있다).
;
; - 전달 미리보기 창(ui\PreviewWindow.ahk)이 직접 쓰는 글자만 둔다.
;   ActionRegistry 동작 이름 · Catalog 검증 메시지 · 초안 조립기 글자는 P2 (아직 한국어).
; - 키 이름: prev.이름. 열 머리글은 표와 CSV 가 같이 쓴다 (col*), CSV 에만 있는 것은 csv*.
; - 줄바꿈 · 구분 기호(" · ")는 코드가 붙인다. 글자 하나는 한 줄이다.
; - 폭이 고정된 버튼(검증 w220 · 새로고침 w100 · 내보내기 w150 · 닫기 w90)의 글자는 짧게 둔다.
;   검증 오류 · 경고 건수는 버튼이 아니라 요약 글(prev.validation)에 나온다.
; - 표시용 경고 기호는 이 표에 없다 (PreviewWindow.IssueMark: 행 색칠이 이 글자로 판정한다).
; ==============================================================================

class StringsPreview {
    static Rows := [
        ; --- 창 · 컨트롤 ---
        ["prev.winTitle"
            , "전달 미리보기 (Outlook 없이 확인)"
            , "Forward preview (check without Outlook)"
            , "Podgląd przekazywania (bez Outlooka)"],
        ["prev.btnIssues"
            , "검증 결과 보기"
            , "View validation"
            , "Pokaż walidację"],
        ["prev.btnRefresh"
            , "새로고침"
            , "Refresh"
            , "Odśwież"],
        ["prev.btnCsv"
            , "CSV 로 내보내기"
            , "Export CSV"
            , "Eksport CSV"],
        ["prev.btnClose"
            , "닫기"
            , "Close"
            , "Zamknij"],
        ["prev.hintPickRow"
            , "행을 고르면 전체 주소가 위 칸에 표시됩니다."
            , "Select a row to see all addresses in the box above."
            , "Wybierz wiersz, aby zobaczyć pełne adresy w polu powyżej."],

        ; --- 표 열 머리글 (CSV 머리글과 같은 글자) ---
        ["prev.colStage"
            , "단계"
            , "Level"
            , "Poziom"],
        ["prev.colLevel1"
            , "1단 메뉴"
            , "Menu 1"
            , "Menu 1"],
        ["prev.colLevel2"
            , "2단 메뉴"
            , "Menu 2"
            , "Menu 2"],
        ["prev.colAction"
            , "동작"
            , "Action"
            , "Akcja"],
        ["prev.colTo"
            , "받는 사람 (To)"
            , "Recipients (To)"
            , "Odbiorcy (To)"],
        ["prev.colCc"
            , "참조 (Cc)"
            , "Cc"
            , "Kopia (Cc)"],
        ["prev.colBody"
            , "본문"
            , "Body"
            , "Treść"],
        ["prev.colNote"
            , "비고"
            , "Notes"
            , "Uwagi"],

        ; --- 표 칸 안의 글자 ---
        ["prev.noBody"
            , "(본문 없음)"
            , "(no body)"
            , "(brak treści)"],
        ["prev.notUsed"
            , "(안 씀)"
            , "(not used)"
            , "(nieużywane)"],
        ["prev.emptyList"
            , "(없음)"
            , "(none)"
            , "(brak)"],
        ["prev.moreAddresses"
            , " 외 {1}명"
            , " +{1} more"
            , " +{1} więcej"],
        ["prev.missingBodyRef"
            , "(bodies 에 없음: {1})"
            , "(not in bodies: {1})"
            , "(brak w bodies: {1})"],
        ["prev.levelUnknown"
            , "seq={1} (menuLevel_current.tsv 에 없음)"
            , "seq={1} (not in menuLevel_current.tsv)"
            , "seq={1} (brak w menuLevel_current.tsv)"],

        ; --- 비고 ---
        ["prev.flagUnknownToken"
            , "모르는 토큰: {1}"
            , "Unknown token: {1}"
            , "Nieznany token: {1}"],
        ["prev.flagPendingGroup"
            , "주소 없는 그룹: {1}"
            , "Group with no address: {1}"
            , "Grupa bez adresu: {1}"],
        ["prev.flagNoRecipients"
            , "받는 사람 없음"
            , "No recipients"
            , "Brak odbiorców"],
        ["prev.flagMissingBody"
            , "없는 본문: {1}"
            , "Body not found: {1}"
            , "Brak treści: {1}"],
        ["prev.flagNotRecipientAction"
            , "받는 사람을 쓰지 않는 동작입니다"
            , "This action does not use recipients"
            , "Ta akcja nie używa odbiorców"],

        ; --- 요약 ---
        ["prev.noCatalog"
            , "카탈로그 없음"
            , "No catalog"
            , "Brak katalogu"],
        ["prev.counts"
            , "결재 단계 {1}개 · 1단 메뉴 {2}개 · 담당자 {3}명 · 수신자 그룹 {4}개 · 조합 {5}개"
            , "Approval levels: {1} · Level-1 menus: {2} · Contacts: {3} · Recipient groups: {4} · Combinations: {5}"
            , "Poziomy zatwierdzania: {1} · Menu 1. poziomu: {2} · Kontakty: {3} · Grupy odbiorców: {4} · Kombinacje: {5}"],
        ["prev.issues"
            , "확인 필요 {1}건"
            , "Needs review: {1}"
            , "Do sprawdzenia: {1}"],
        ["prev.noIssues"
            , "확인 필요한 조합 없음"
            , "No combinations need review"
            , "Brak kombinacji do sprawdzenia"],
        ["prev.validation"
            , "검증 오류 {1}건 · 경고 {2}건"
            , "Validation errors: {1} · Warnings: {2}"
            , "Błędy walidacji: {1} · Ostrzeżenia: {2}"],

        ; --- 아래 상세 칸 ---
        ["prev.detailInitial"
            , "행을 고르면 받는 사람·참조 전체와 비고가 여기에 표시됩니다."
            , "Select a row to see all To and Cc recipients and notes here."
            , "Wybierz wiersz, aby zobaczyć tu wszystkich odbiorców (To, Cc) i uwagi."],
        ["prev.detailAction"
            , "동작: {1}"
            , "Action: {1}"
            , "Akcja: {1}"],
        ["prev.detailTo"
            , "받는 사람 (To) {1}명"
            , "Recipients (To): {1}"
            , "Odbiorcy (To): {1}"],
        ["prev.detailCc"
            , "참조 (Cc) {1}명"
            , "Cc: {1}"
            , "Kopia (Cc): {1}"],
        ["prev.detailNotUsed"
            , "받는 사람·참조: 이 동작은 쓰지 않습니다 (메일을 만들지 않습니다)"
            , "Recipients and Cc: not used by this action (no email is created)"
            , "Odbiorcy i Cc: ta akcja ich nie używa (nie tworzy wiadomości)"],
        ["prev.detailBody"
            , "본문: {1}"
            , "Body: {1}"
            , "Treść: {1}"],
        ["prev.detailBodyId"
            , "본문: {1}  ({2})"
            , "Body: {1}  ({2})"
            , "Treść: {1}  ({2})"],
        ["prev.detailTarget"
            , "대상: {1}"
            , "Target: {1}"
            , "Cel: {1}"],
        ["prev.detailFlags"
            , "비고: {1}"
            , "Notes: {1}"
            , "Uwagi: {1}"],

        ; --- 검증 결과 창 ---
        ["prev.valTitle"
            , "검증 결과"
            , "Validation results"
            , "Wyniki walidacji"],
        ["prev.valNone"
            , "검증 오류와 경고가 없습니다."
            , "No validation errors or warnings."
            , "Brak błędów i ostrzeżeń walidacji."],
        ["prev.valError"
            , "오류: {1}"
            , "Error: {1}"
            , "Błąd: {1}"],
        ["prev.valWarning"
            , "경고: {1}"
            , "Warning: {1}"
            , "Ostrzeżenie: {1}"],
        ["prev.valMore"
            , "... 외 {1}건"
            , "... +{1} more"
            , "... +{1} więcej"],
        ["prev.valTitleCounts"
            , "검증 결과 (오류 {1} / 경고 {2})"
            , "Validation results (errors {1} / warnings {2})"
            , "Wyniki walidacji (błędy: {1} / ostrzeżenia: {2})"],

        ; --- CSV 내보내기 (파일에 쓰이는 글자: 머리글 · 예 · 기본 파일 이름) ---
        ["prev.csvLevelName"
            , "단계명"
            , "Level name"
            , "Nazwa poziomu"],
        ["prev.csvBodyId"
            , "본문 ID"
            , "Body ID"
            , "ID treści"],
        ["prev.csvTarget"
            , "대상"
            , "Target"
            , "Cel"],
        ["prev.csvIssue"
            , "확인 필요"
            , "Needs review"
            , "Do sprawdzenia"],
        ["prev.csvYes"
            , "예"
            , "Yes"
            , "Tak"],
        ["prev.csvTitle"
            , "CSV 로 내보내기"
            , "Export to CSV"
            , "Eksport do CSV"],
        ["prev.csvDefaultName"
            , "전달_미리보기.csv"
            , "forward_preview.csv"
            , "podglad_przekazywania.csv"],
        ["prev.csvNothing"
            , "내보낼 조합이 없습니다."
            , "There are no combinations to export."
            , "Brak kombinacji do wyeksportowania."],
        ["prev.csvSaved"
            , "저장했습니다."
            , "Saved."
            , "Zapisano."],
        ["prev.csvSaveFailed"
            , "저장하지 못했습니다."
            , "Could not save."
            , "Nie udało się zapisać."]
    ]
}
