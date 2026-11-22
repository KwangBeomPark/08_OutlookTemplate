#Requires AutoHotkey v2.0

; ==============================================================================
; domain/StringsData.ahk - 화면 글자 표 (설정 폴더 · 표 읽기 · 발행 · 검사). 키 -> [ko, en, pl]
;
; 계층: L1 도메인. 순수 자료. 조회는 I18n 이 한다 (I18n.Sources 에 이 클래스가 있다).
;
; - 쓰는 곳: app\SettingsPublisher.ahk, app\CandidateCheck.ahk, app\Repository.ahk,
;   app\SettingsStore.ahk, infra\CsvStore.ahk, infra\AppPaths.ahk.
; - 키 이름: data.이름 만 쓴다.
; - EnglishDefault: 폴란드어 칸을 비워 둘 수 있다 - 비우면 영어가 보인다.
; ==============================================================================

class StringsData {
    static EnglishDefault := true
    static Rows := [
    ]
}
