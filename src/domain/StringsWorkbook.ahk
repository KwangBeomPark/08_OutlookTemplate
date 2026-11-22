#Requires AutoHotkey v2.0

; ==============================================================================
; domain/StringsWorkbook.ahk - 화면 글자 표 (엑셀 통합문서 · 되돌리기). 키 -> [ko, en, pl]
;
; 계층: L1 도메인. 순수 자료. 조회는 I18n 이 한다 (I18n.Sources 에 이 클래스가 있다).
;
; - 쓰는 곳: app\WorkbookService.ahk, domain\WorkbookSchema.ahk, infra\ExcelBridge.ahk,
;   app\SnapshotRestore.ahk.
; - ★ 시트 이름 · 열 이름 · 백업 안내문(판별 표식)은 **번역하지 않는다** - 이 표에 넣지 않는다.
; - 키 이름: wb.이름 만 쓴다.
; - EnglishDefault: 폴란드어 칸을 비워 둘 수 있다 - 비우면 영어가 보인다.
; ==============================================================================

class StringsWorkbook {
    static EnglishDefault := true
    static Rows := [
    ]
}
