#Requires AutoHotkey v2.0

; ==============================================================================
; domain/StringsRoot.ahk - 화면 글자 표 (조립 루트 · 메뉴 · 초안). 키 -> [ko, en, pl]
;
; 계층: L1 도메인. 순수 자료. 조회는 I18n 이 한다 (I18n.Sources 에 이 클래스가 있다).
;
; - 쓰는 곳: src\OutlookTemplate.ahk (시작 · 복구 · 옛 파일 정리 안내 등),
;   ui\MenuPresenter.ahk (트레이 밖의 글), app\ComposeAdapter.ahk, app\Wiring.ahk.
; - 키 이름: root.이름 만 쓴다 (다른 표와 겹치지 않게 영역을 나눴다).
; - EnglishDefault: 폴란드어 칸을 비워 둘 수 있다 - 비우면 영어가 보인다.
;   자주 보는 안내는 폴란드어까지 채운다. 한국어 · 영어는 반드시 채운다.
; ==============================================================================

class StringsRoot {
    static EnglishDefault := true
    static Rows := [
    ]
}
