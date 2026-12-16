#Requires AutoHotkey v2.0

; ==============================================================================
; src/ui/ListDraw.ahk - 목록의 NM_CUSTOMDRAW 알림을 읽는 도움 함수 (L3)
; 메뉴 표(MenuTable)와 전달 미리보기(PreviewWindow)가 함께 쓴다.
; NMLVCUSTOMDRAW 의 자리는 포인터 크기(32/64비트)에 맞춰 계산한다.
; ==============================================================================

class ListDraw {
    static PrePaint := 0x1, ItemPrePaint := 0x10001, ItemPostPaint := 0x10002, CellPrePaint := 0x30001
    static WantItems := 0x20, WantItemPost := 0x10, NewFont := 0x2

    static Stage(lp) => NumGet(lp, 3 * A_PtrSize, "UInt")
    static Canvas(lp) => NumGet(lp, 4 * A_PtrSize, "Ptr")
    static Item(lp) => NumGet(lp, 5 * A_PtrSize + 16, "UPtr") + 1         ; 1부터
    static ForgetSelection(lp) {                                          ; uItemState 의 CDIS_SELECTED · CDIS_FOCUS
        at := 6 * A_PtrSize + 16
        NumPut("UInt", NumGet(lp, at, "UInt") & ~0x11, lp, at)
    }
    static Cell(lp) => NumGet(lp, 8 * A_PtrSize + 24, "Int") + 1          ; 1부터
    static SetColors(lp, ink, paper) {                                    ; BGR
        NumPut("UInt", ink, "UInt", paper, lp, 8 * A_PtrSize + 16)
    }
}
