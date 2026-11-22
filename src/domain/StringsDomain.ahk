#Requires AutoHotkey v2.0

; ==============================================================================
; domain/StringsDomain.ahk - 화면 글자 표 (규칙 · 검증 · 비교 · 업데이트 · OS 경계). 키 -> [ko, en, pl]
;
; 계층: L1 도메인. 순수 자료. 조회는 I18n 이 한다 (I18n.Sources 에 이 클래스가 있다).
;
; - 쓰는 곳: domain\TableDiff · Catalog · ActionRegistry · Models · HtmlTidy · UpdatePlan,
;   app\UpdateManager, infra\HttpClient · FileHasher · SignatureVerifier · ShellRunner ·
;   WindowDriver · HtmlClipboard · StartupManager.
; - 키 이름: dom.이름 만 쓴다.
; - EnglishDefault: 폴란드어 칸을 비워 둘 수 있다 - 비우면 영어가 보인다.
; ==============================================================================

class StringsDomain {
    static EnglishDefault := true
    static Rows := [
    ]
}
