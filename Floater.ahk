#Requires AutoHotkey v2.0
#SingleInstance Force

; Floater - pin a window always-on-top with a floating mini-control.
; Implemented with static hotkeys + raw Win32 windows (DllCall) so it runs on
; this machine's AutoHotkey build, which is missing parts of the Gui/Func APIs.

; ============================ Configuration ============================
HOTKEY_LABEL       := "Ctrl+Alt+T" ; keep in sync with the ^!t hotkey defined below
FOLLOW_INTERVAL_MS := 50           ; widget follow / housekeeping tick
WIDGET_W           := 140          ; widget width (px)
WIDGET_H           := 30           ; controls row height (px); total height is WIDGET_H + TITLE_H when titled
TITLE_H            := 14           ; title row height (px), only present when the widget has a title
WIDGET_GAP_X       := 4            ; horizontal dock offset at the right edge
WIDGET_GAP_Y       := 2            ; gap above the window's top edge
INSIDE_INSET       := 150          ; dock this far in from the right edge when maximized or when there is no room above (clears the caption buttons)
UNPINNABLE_CLASSES := ["Shell_TrayWnd", "Shell_SecondaryTrayWnd", "WorkerW", "Progman", "NotifyIconOverflowWindow"]
; Widget color presets, shown by right-clicking the drag handle. Colors are
; stored as Win32 COLORREF (0x00BBGGRR), NOT web #RRGGBB -- red/blue bytes
; are swapped relative to hex notation (e.g. Navy #1F3864 -> 0x0064381F).
; Keep presets dark so the near-white button text stays readable.
WIDGET_COLORS := [
    { name: "Default", ref: 0x002B2B2B }, ; #2B2B2B
    { name: "Black",   ref: 0x00111111 }, ; #111111
    { name: "Navy",    ref: 0x0064381F }, ; #1F3864
    { name: "Blue",    ref: 0x009E5A00 }, ; #005A9E
    { name: "Crimson", ref: 0x002D1E8B }, ; #8B1E2D
    { name: "Forest",  ref: 0x0031561E }, ; #1E5631
    { name: "Purple",  ref: 0x00832E4B }, ; #4B2E83
    { name: "Slate",   ref: 0x005A5A5A }  ; #5A5A5A
]
COLOR_MENU_ID0 := 1000 ; menu command id for palette entry i is COLOR_MENU_ID0 + i
RENAME_MENU_ID := 2000 ; menu command id for the Rename item (kept clear of the color range)

; ============================ Win32 constants ============================
WS_MAXIMIZE      := 0x01000000
WS_MINIMIZE      := 0x20000000
WS_MAXIMIZEBOX   := 0x00010000
WS_THICKFRAME    := 0x00040000
WS_POPUP         := 0x80000000
WS_EX_TOPMOST    := 0x00000008
WS_EX_TOOLWINDOW := 0x00000080
WS_EX_CLIENTEDGE := 0x00000200
WS_EX_NOACTIVATE := 0x08000000
WS_CHILD         := 0x40000000
WS_VISIBLE       := 0x10000000
ES_AUTOHSCROLL   := 0x0080
SW_SHOW          := 5
SW_SHOWNOACTIVATE := 4
SW_MAXIMIZE      := 3
SW_MINIMIZE      := 6
SW_RESTORE       := 9
SWP_NOSIZE       := 0x1
SWP_NOMOVE       := 0x2
SWP_NOZORDER     := 0x4
SWP_NOACTIVATE   := 0x10
HWND_TOPMOST     := -1
HWND_NOTOPMOST   := -2
WM_SETCURSOR      := 0x0020
WM_MOUSEMOVE      := 0x0200
WM_LBUTTONDOWN    := 0x0201
WM_LBUTTONUP      := 0x0202
WM_RBUTTONDOWN    := 0x0204
WM_NULL           := 0x0000
WM_CAPTURECHANGED := 0x0215
WM_CLOSE          := 0x0010
WM_ACTIVATE       := 0x0006
WM_KEYDOWN        := 0x0100
WM_KILLFOCUS      := 0x0008
VK_RETURN         := 0x0D
VK_ESCAPE         := 0x1B
EM_SETSEL         := 0x00B1
EM_SETLIMITTEXT   := 0x00C5
WM_SETFONT        := 0x0030
MF_STRING         := 0x00000000
MF_SEPARATOR      := 0x00000800
MF_CHECKED        := 0x00000008
TPM_RETURNCMD     := 0x0100
TPM_RIGHTBUTTON   := 0x0002
WM_PAINT          := 0x000F
WM_DESTROY        := 0x0002
WM_NCDESTROY      := 0x0082
DT_CENTER        := 0x00000001
DT_VCENTER       := 0x00000004
DT_SINGLELINE    := 0x00000008
DT_END_ELLIPSIS  := 0x00008000

; ============================ Module state ============================
PinOf      := Map()   ; target hwnd -> widget hwnd
WidgetOf   := Map()   ; widget hwnd -> Map of state
PinList    := []      ; pinned target hwnds, ordered bottom -> top
LastActive := 0
NextId     := 1

; button columns (x start, width) inside the widget: minimize/restore | topmost-toggle | [drag area] | unpin
BTN_X1 := 2, BTN_X2 := 36, BTN_W := 32
BTN_X3 := 106

BTN_TXT_MIN     := "_"
BTN_TXT_RESTORE := "O"
BTN_TXT_TOP_ON  := "v"
BTN_TXT_TOP_OFF := "^"
BTN_TXT_CLOSE   := "X"

H_INST         := DllCall("GetModuleHandle", "Ptr", 0, "Ptr")
H_BRUSH        := DllCall("CreateSolidBrush", "UInt", 0x2B2B2B, "Ptr")
; One brush per preset, created once for the script's lifetime (index = colorIdx).
COLOR_BRUSHES  := []
for c in WIDGET_COLORS
    COLOR_BRUSHES.Push(DllCall("CreateSolidBrush", "UInt", c.ref, "Ptr"))
H_FONT         := DllCall("CreateFontW", "Int", -15, "Int", 0, "Int", 0, "Int", 0, "Int", 700,
    "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 0,
    "Str", "Segoe UI", "Ptr")
H_FONT_TITLE   := DllCall("CreateFontW", "Int", -9, "Int", 0, "Int", 0, "Int", 0, "Int", 400,
    "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 0, "UInt", 0,
    "Str", "Segoe UI", "Ptr")
H_CURSOR_HAND  := DllCall("LoadCursorW", "Ptr", 0, "Ptr", 32649, "Ptr") ; IDC_HAND
H_CURSOR_MOVE  := DllCall("LoadCursorW", "Ptr", 0, "Ptr", 32646, "Ptr") ; IDC_SIZEALL

global WIDGET_CLASS := "FloaterWidgetWnd"
global WNDPROC_CB := 0
global RENAME_CLASS := "FloaterRenameWnd"
global RENAME_WNDPROC_CB := 0
global RENAME_EDITPROC_CB := 0
global RENAME_EDIT_ORIG := 0
RenameState := "" ; Map while the rename editor is open: {st, widget, popup, edit, prevFg, commit}

A_IconTip := "Floater - " HOTKEY_LABEL " pins/unpins the active window"

^!t:: TogglePin()

InitWidgetClass()
InitRenameClass()

; ============================ Core logic ============================
TogglePin() {
    global LastActive
    active := DllCall("GetForegroundWindow", "Ptr")
    if !active
        return
    if WidgetOf.Has(active)
        active := WidgetOf[active]["target"]
    if PinOf.Has(active) {
        UnpinTarget(active)
        return
    }
    if !IsPinnable(active)
        return
    if !CreateWidget(active)
        return
    DllCall("SetWindowPos", "Ptr", active, "Ptr", HWND_TOPMOST, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE)
    PinList.Push(active)
    LastActive := active
    SetTimer TrackTick, FOLLOW_INTERVAL_MS
    RestackPins()
}

UnpinTarget(target) {
    global RenameState
    if !PinOf.Has(target)
        return
    if RenameState && RenameState["widget"] = PinOf[target]
        AbortRenameEditor()
    if DllCall("IsWindow", "Ptr", target, "UInt")
        DllCall("SetWindowPos", "Ptr", target, "Ptr", HWND_NOTOPMOST, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE)
    wid := WidgetOf.Has(PinOf[target]) ? WidgetOf[PinOf[target]] : ""
    if wid
        WidgetOf.Delete(PinOf[target])
    PinOf.Delete(target)
    for i, t in PinList {
        if t == target {
            PinList.RemoveAt(i)
            break
        }
    }
    if wid
        DllCall("DestroyWindow", "Ptr", wid["hwnd"])
    if PinList.Length = 0
        SetTimer TrackTick, 0
    else
        RestackPins()
}

CreateWidget(target) {
    global
    id := NextId++
    hwnd := DllCall("CreateWindowExW", "UInt", WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
        "Str", WIDGET_CLASS, "Str", "Floater", "UInt", WS_POPUP,
        "Int", 0, "Int", 0, "Int", WIDGET_W, "Int", WIDGET_H,
        "Ptr", 0, "Ptr", 0, "Ptr", H_INST, "Ptr", 0, "Ptr")
    if !hwnd
        return 0
    st := Map()
    st["id"] := id
    st["hwnd"] := hwnd
    st["target"] := target
    st["lastX"] := ""
    st["lastY"] := ""
    st["offsetX"] := 0
    st["offsetY"] := 0
    st["dragging"] := false
    st["downBtn"] := 0
    st["topmost"] := true
    st["foreground"] := true ; target was GetForegroundWindow() in TogglePin; TrackTick poll corrects races
    st["colorIdx"] := 1 ; index into WIDGET_COLORS (1 = Default)
    st["title"] := "" ; optional second-row title (see WidgetHeight)
    st["dragStartCurX"] := 0
    st["dragStartCurY"] := 0
    st["dragStartWinX"] := 0
    st["dragStartWinY"] := 0
    st["dragStartOffsetX"] := 0
    st["dragStartOffsetY"] := 0
    style := DllCall("GetWindowLongW", "Ptr", target, "Int", -16, "UInt")
    st["stateFlags"] := style & WS_MINIMIZE
    WidgetOf[hwnd] := st
    PinOf[target] := hwnd
    PositionWidget(st, true)
    DllCall("ShowWindow", "Ptr", hwnd, "Int", SW_SHOWNOACTIVATE)
    return hwnd
}

; Total widget height: controls row only, or controls + title row when titled.
WidgetHeight(st) {
    return (st["title"] != "") ? WIDGET_H + TITLE_H : WIDGET_H
}

GetBaseWidgetPos(target, height := WIDGET_H) {
    rc := GetFrameRect(target)
    if rc.r <= rc.l || rc.b <= rc.t
        return ""
    wa := GetWorkArea((rc.l + rc.r) // 2, (rc.t + rc.b) // 2)
    style := DllCall("GetWindowLongW", "Ptr", target, "Int", -16, "UInt")
    if style & WS_MAXIMIZE {
        x := rc.r - WIDGET_W - INSIDE_INSET
        y := rc.t + 4
    } else {
        x := rc.r - WIDGET_W + WIDGET_GAP_X
        y := rc.t - height - WIDGET_GAP_Y
        if y < wa.t {
            y := rc.t + 4
            x := rc.r - WIDGET_W - INSIDE_INSET
        }
    }
    return { x: x, y: y, wa: wa }
}

PositionWidget(st, force := false) {
    if st["dragging"]
        return
    target := st["target"]
    h := WidgetHeight(st)
    base := GetBaseWidgetPos(target, h)
    if !base
        return
    wa := base.wa
    x := base.x + st["offsetX"]
    y := base.y + st["offsetY"]
    x := Min(Max(x, wa.l), Max(wa.r - WIDGET_W, wa.l))
    y := Min(Max(y, wa.t), Max(wa.b - h, wa.t))
    if force || x != st["lastX"] || y != st["lastY"] {
        st["lastX"] := x
        st["lastY"] := y
        DllCall("SetWindowPos", "Ptr", st["hwnd"], "Ptr", 0, "Int", x, "Int", y, "Int", 0, "Int", 0, "UInt", SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE)
    }
}

TrackTick() {
    global LastActive
    cur := DllCall("GetForegroundWindow", "Ptr")
    for t in PinList.Clone() {
        if !DllCall("IsWindow", "Ptr", t, "UInt") {
            UnpinTarget(t)
            continue
        }
        st := WidgetOf.Has(PinOf[t]) ? WidgetOf[PinOf[t]] : ""
        if !st {
            UnpinTarget(t)
            continue
        }
        style := DllCall("GetWindowLongW", "Ptr", t, "Int", -16, "UInt")
        flags := style & WS_MINIMIZE
        if !st.Has("stateFlags") || flags != st["stateFlags"] {
            st["stateFlags"] := flags
            DllCall("InvalidateRect", "Ptr", st["hwnd"], "Ptr", 0, "Int", 1)
        }
        liveTop := !!(DllCall("GetWindowLongW", "Ptr", t, "Int", -20, "UInt") & WS_EX_TOPMOST)
        if liveTop != st["topmost"] {
            st["topmost"] := liveTop
            DllCall("InvalidateRect", "Ptr", st["hwnd"], "Ptr", 0, "Int", 1)
            RestackPins()
        }
        liveFg := (cur == t)
        if !st.Has("foreground") || liveFg != st["foreground"] {
            st["foreground"] := liveFg
            DllCall("InvalidateRect", "Ptr", st["hwnd"], "Ptr", 0, "Int", 1)
        }
        if (style & WS_MINIMIZE) || !DllCall("IsWindowVisible", "Ptr", t, "UInt")
            continue  ; parked: the widget stays at its last position
        PositionWidget(st)
    }
    if cur != LastActive {
        LastActive := cur
        if cur && PinOf.Has(cur) && PinList[PinList.Length] != cur {
            for i, t in PinList {
                if t == cur {
                    PinList.RemoveAt(i)
                    break
                }
            }
            PinList.Push(cur)
            RestackPins()
        }
    }
}

; Restack pins top -> bottom. Widgets always sit in the topmost band; a topmost
; target sits directly below its widget, a non-topmost target is chained at the
; top of the normal band instead. Only called when the order changes.
RestackPins() {
    prevTop := HWND_TOPMOST
    prevNorm := 0 ; HWND_TOP (top of the normal band)
    loop PinList.Length {
        t := PinList[PinList.Length - A_Index + 1]
        if !PinOf.Has(t) || !WidgetOf.Has(PinOf[t])
            continue
        wid := WidgetOf[PinOf[t]]
        DllCall("SetWindowPos", "Ptr", wid["hwnd"], "Ptr", prevTop, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE)
        style := DllCall("GetWindowLongW", "Ptr", t, "Int", -16, "UInt")
        if wid["topmost"] {
            if !(style & WS_MINIMIZE) {
                DllCall("SetWindowPos", "Ptr", t, "Ptr", wid["hwnd"], "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE)
                prevTop := t
            } else {
                prevTop := wid["hwnd"]
            }
        } else {
            prevTop := wid["hwnd"]
            if !(style & WS_MINIMIZE) {
                DllCall("SetWindowPos", "Ptr", t, "Ptr", prevNorm, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE)
                prevNorm := t
            }
        }
    }
}

IsPinnable(hwnd) {
    if !DllCall("IsWindow", "Ptr", hwnd, "UInt")
        return false
    if DllCall("GetWindowLongW", "Ptr", hwnd, "Int", -16, "UInt") & WS_MINIMIZE
        return false
    buf := Buffer(256 * 2, 0)
    DllCall("GetClassNameW", "Ptr", hwnd, "Ptr", buf, "Int", 256, "Int")
    cls := StrGet(buf)
    for bad in UNPINNABLE_CLASSES {
        if cls = bad
            return false
    }
    return true
}

GetFrameRect(hwnd) {
    rc := Buffer(16)
    if DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 9, "Ptr", rc, "UInt", 16) != 0
        DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", rc)
    return { l: NumGet(rc, 0, "Int"), t: NumGet(rc, 4, "Int"), r: NumGet(rc, 8, "Int"), b: NumGet(rc, 12, "Int") }
}

GetWorkArea(cx, cy) {
    hmon := DllCall("MonitorFromPoint", "Int64", (cy << 32) | (cx & 0xFFFFFFFF), "UInt", 2, "Ptr")
    mi := Buffer(40)
    NumPut("UInt", 40, mi, 0)
    DllCall("GetMonitorInfoW", "Ptr", hmon, "Ptr", mi)
    return { l: NumGet(mi, 20, "Int"), t: NumGet(mi, 24, "Int"), r: NumGet(mi, 28, "Int"), b: NumGet(mi, 32, "Int") }
}

; ============================ Widget window ============================
InitWidgetClass() {
    global
    WNDPROC_CB := CallbackCreate(WidgetWndProc, , 4)
    wc := Buffer(80, 0)
    NumPut("UInt", 80, wc, 0)            ; cbSize
    NumPut("UInt", 0x00020000, wc, 4)    ; CS_DROPSHADOW
    NumPut("Ptr", WNDPROC_CB, wc, 8)     ; lpfnWndProc
    NumPut("Ptr", H_INST, wc, 24)        ; hInstance
    NumPut("Ptr", H_CURSOR_MOVE, wc, 40) ; hCursor
    NumPut("Ptr", H_BRUSH, wc, 48)       ; hbrBackground
    NumPut("Ptr", StrPtr(WIDGET_CLASS), wc, 64) ; lpszClassName
    if !DllCall("RegisterClassExW", "Ptr", wc, "UShort")
        throw Error("failed to register Floater widget window class")
}

InitRenameClass() {
    global
    RENAME_WNDPROC_CB := CallbackCreate(RenameWndProc, , 4)
    wc := Buffer(80, 0)
    NumPut("UInt", 80, wc, 0)            ; cbSize
    NumPut("UInt", 0x00020000, wc, 4)    ; CS_DROPSHADOW
    NumPut("Ptr", RENAME_WNDPROC_CB, wc, 8) ; lpfnWndProc
    NumPut("Ptr", H_INST, wc, 24)        ; hInstance
    NumPut("Ptr", H_BRUSH, wc, 48)       ; hbrBackground
    NumPut("Ptr", StrPtr(RENAME_CLASS), wc, 64) ; lpszClassName
    if !DllCall("RegisterClassExW", "Ptr", wc, "UShort")
        throw Error("failed to register Floater rename window class")
    RENAME_EDITPROC_CB := CallbackCreate(RenameEditProc, , 4)
}

WidgetWndProc(hwnd, msg, wParam, lParam) {
    if msg = WM_PAINT {
        PaintWidget(hwnd)
        return 0
    }
    if msg = WM_SETCURSOR {
        hitTest := lParam & 0xFFFF
        if hitTest = 1 { ; HTCLIENT
            st := WidgetOf.Has(hwnd) ? WidgetOf[hwnd] : ""
            if st && st["dragging"] {
                DllCall("SetCursor", "Ptr", H_CURSOR_MOVE)
                return 1
            }
            pt := Buffer(8, 0)
            DllCall("GetCursorPos", "Ptr", pt)
            DllCall("ScreenToClient", "Ptr", hwnd, "Ptr", pt)
            cx := NumGet(pt, 0, "Int")
            cy := NumGet(pt, 4, "Int")
            if cy < WIDGET_H && ((cx >= BTN_X1 && cx < BTN_X1 + BTN_W) || (cx >= BTN_X2 && cx < BTN_X2 + BTN_W) || (cx >= BTN_X3 && cx < BTN_X3 + BTN_W))
                DllCall("SetCursor", "Ptr", H_CURSOR_HAND)
            else
                DllCall("SetCursor", "Ptr", H_CURSOR_MOVE)
            return 1
        }
    }
    if msg = WM_LBUTTONDOWN {
        st := WidgetOf.Has(hwnd) ? WidgetOf[hwnd] : ""
        if !st
            return 0
        x := (lParam << 48) >> 48
        y := (lParam << 32) >> 48
        if y < WIDGET_H && x >= BTN_X1 && x < BTN_X1 + BTN_W {
            st["downBtn"] := 1
        } else if y < WIDGET_H && x >= BTN_X2 && x < BTN_X2 + BTN_W {
            st["downBtn"] := 2
        } else if y < WIDGET_H && x >= BTN_X3 && x < BTN_X3 + BTN_W {
            st["downBtn"] := 3
        } else {
            st["downBtn"] := 0
            pt := Buffer(8, 0)
            DllCall("GetCursorPos", "Ptr", pt)
            st["dragStartCurX"] := NumGet(pt, 0, "Int")
            st["dragStartCurY"] := NumGet(pt, 4, "Int")
            rc := Buffer(16, 0)
            DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", rc)
            st["dragStartWinX"] := NumGet(rc, 0, "Int")
            st["dragStartWinY"] := NumGet(rc, 4, "Int")
            st["dragStartOffsetX"] := st["offsetX"]
            st["dragStartOffsetY"] := st["offsetY"]
            st["dragging"] := true
            DllCall("SetCapture", "Ptr", hwnd)
        }
        return 0
    }
    if msg = WM_MOUSEMOVE {
        st := WidgetOf.Has(hwnd) ? WidgetOf[hwnd] : ""
        if st && st["dragging"] {
            pt := Buffer(8, 0)
            DllCall("GetCursorPos", "Ptr", pt)
            curX := NumGet(pt, 0, "Int")
            curY := NumGet(pt, 4, "Int")
            deltaX := curX - st["dragStartCurX"]
            deltaY := curY - st["dragStartCurY"]
            newX := st["dragStartWinX"] + deltaX
            newY := st["dragStartWinY"] + deltaY

            wa := GetWorkArea(curX, curY)
            newX := Min(Max(newX, wa.l), Max(wa.r - WIDGET_W, wa.l))
            newY := Min(Max(newY, wa.t), Max(wa.b - WidgetHeight(st), wa.t))

            if newX != st["lastX"] || newY != st["lastY"] {
                st["lastX"] := newX
                st["lastY"] := newY
                DllCall("SetWindowPos", "Ptr", hwnd, "Ptr", 0, "Int", newX, "Int", newY, "Int", 0, "Int", 0, "UInt", SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE)
            }

            target := st["target"]
            if DllCall("IsWindow", "Ptr", target, "UInt") {
                style := DllCall("GetWindowLongW", "Ptr", target, "Int", -16, "UInt")
                if DllCall("IsWindowVisible", "Ptr", target, "UInt") && !(style & WS_MINIMIZE) {
                    base := GetBaseWidgetPos(target, WidgetHeight(st))
                    if base {
                        st["offsetX"] := newX - base.x
                        st["offsetY"] := newY - base.y
                    }
                } else {
                    ; Parked (minimized or invisible): the target frame rect is
                    ; meaningless, so carry the drag as a delta from the offset
                    ; captured at drag start. Absolute-from-drag-start using the
                    ; clamped newX/newY, so repeated moves never double-count.
                    st["offsetX"] := st["dragStartOffsetX"] + (newX - st["dragStartWinX"])
                    st["offsetY"] := st["dragStartOffsetY"] + (newY - st["dragStartWinY"])
                }
            }
            return 0
        }
    }
    if msg = WM_LBUTTONUP {
        st := WidgetOf.Has(hwnd) ? WidgetOf[hwnd] : ""
        if !st
            return 0
        if st["dragging"] {
            st["dragging"] := false
            DllCall("ReleaseCapture")
            return 0
        }
        downBtn := st["downBtn"]
        st["downBtn"] := 0

        x := (lParam << 48) >> 48
        y := (lParam << 32) >> 48
        btn := 0
        if y < WIDGET_H && x >= BTN_X1 && x < BTN_X1 + BTN_W
            btn := 1
        else if y < WIDGET_H && x >= BTN_X2 && x < BTN_X2 + BTN_W
            btn := 2
        else if y < WIDGET_H && x >= BTN_X3 && x < BTN_X3 + BTN_W
            btn := 3

        if downBtn = btn && btn != 0 {
            target := st["target"]
            if !DllCall("IsWindow", "Ptr", target, "UInt") {
                UnpinTarget(target)
                return 0
            }
            if btn = 1 {
                style := DllCall("GetWindowLongW", "Ptr", target, "Int", -16, "UInt")
                if style & WS_MINIMIZE {
                    DllCall("ShowWindow", "Ptr", target, "Int", SW_RESTORE)
                    if !st["topmost"] {
                        DllCall("BringWindowToTop", "Ptr", target)
                        DllCall("SetForegroundWindow", "Ptr", target)
                    }
                } else if !st["topmost"] && DllCall("IsWindowVisible", "Ptr", target, "UInt") && DllCall("GetForegroundWindow", "Ptr") != target {
                    ; Raise + foreground best-effort: suite-verified that none of these take
                    ; effect above the active window from posted (input-less) clicks, but a
                    ; real widget click foregrounds and raises reliably. SW_RESTORE is
                    ; skipped when maximized (restore would un-maximize the window).
                    if !(style & WS_MAXIMIZE)
                        DllCall("ShowWindow", "Ptr", target, "Int", SW_RESTORE)
                    DllCall("BringWindowToTop", "Ptr", target)
                    DllCall("SetWindowPos", "Ptr", target, "Ptr", 0, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE)
                    DllCall("SetForegroundWindow", "Ptr", target)
                } else
                    DllCall("ShowWindow", "Ptr", target, "Int", SW_MINIMIZE)
                DllCall("InvalidateRect", "Ptr", hwnd, "Ptr", 0, "Int", 1)
            } else if btn = 2 {
                st["topmost"] := !st["topmost"]
                DllCall("SetWindowPos", "Ptr", target, "Ptr", st["topmost"] ? HWND_TOPMOST : HWND_NOTOPMOST, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE)
                DllCall("InvalidateRect", "Ptr", hwnd, "Ptr", 0, "Int", 1)
                RestackPins()
            } else if btn = 3 {
                UnpinTarget(target)
            }
        }
        return 0
    }
    if msg = WM_RBUTTONDOWN {
        st := WidgetOf.Has(hwnd) ? WidgetOf[hwnd] : ""
        if !st || st["dragging"]
            return 0
        x := (lParam << 48) >> 48
        y := (lParam << 32) >> 48
        if y >= WIDGET_H || (x >= BTN_X2 + BTN_W && x < BTN_X3)
            ShowColorMenu(st)
        return 0
    }
    if msg = WM_CAPTURECHANGED {
        st := WidgetOf.Has(hwnd) ? WidgetOf[hwnd] : ""
        if st
            st["dragging"] := false
        return 0
    }
    if msg = WM_DESTROY {
        if WidgetOf.Has(hwnd)
            WidgetOf.Delete(hwnd)
    }
    return DllCall("DefWindowProcW", "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")
}

ShowColorMenu(st) {
    global
    hwnd := st["hwnd"]
    hmenu := DllCall("CreatePopupMenu", "Ptr")
    if !hmenu
        return
    curIdx := st.Has("colorIdx") ? st["colorIdx"] : 1
    for i, c in WIDGET_COLORS {
        flags := MF_STRING | (i = curIdx ? MF_CHECKED : 0)
        DllCall("AppendMenuW", "Ptr", hmenu, "UInt", flags, "Ptr", COLOR_MENU_ID0 + i, "Str", c.name)
    }
    DllCall("AppendMenuW", "Ptr", hmenu, "UInt", MF_SEPARATOR, "Ptr", 0, "Str", "")
    DllCall("AppendMenuW", "Ptr", hmenu, "UInt", MF_STRING, "Ptr", RENAME_MENU_ID, "Str", "Rename")
    pt := Buffer(8, 0)
    DllCall("GetCursorPos", "Ptr", pt)
    curX := NumGet(pt, 0, "Int")
    curY := NumGet(pt, 4, "Int")
    prevFg := DllCall("GetForegroundWindow", "Ptr")
    DllCall("SetForegroundWindow", "Ptr", hwnd)
    DllCall("PostMessageW", "Ptr", hwnd, "UInt", WM_NULL, "Ptr", 0, "Ptr", 0)
    cmd := DllCall("TrackPopupMenuEx", "Ptr", hmenu, "UInt", TPM_RETURNCMD | TPM_RIGHTBUTTON, "Int", curX, "Int", curY, "Ptr", hwnd, "Ptr", 0, "UInt")
    DllCall("DestroyMenu", "Ptr", hmenu)
    if cmd = RENAME_MENU_ID {
        ; The editor captures prevFg itself and restores it (plus RestackPins)
        ; when it closes; restoring here first would fight the editor for focus.
        ShowRenameEditor(st, prevFg)
        return
    }
    if prevFg && prevFg != hwnd {
        DllCall("SetForegroundWindow", "Ptr", prevFg)
        ; Activating prevFg raises it above this NOACTIVATE widget; put the
        ; widget back on top (TrackTick skips restacking when the restored
        ; window is already at the top of PinList).
        RestackPins()
    }
    if cmd > COLOR_MENU_ID0 && cmd <= COLOR_MENU_ID0 + WIDGET_COLORS.Length {
        st["colorIdx"] := cmd - COLOR_MENU_ID0
        DllCall("InvalidateRect", "Ptr", hwnd, "Ptr", 0, "Int", 1)
    }
}

; ============================ Rename editor ============================
; Raw Win32 popup+EDIT (Gui/InputBox are broken on this build). Enter commits,
; Esc / focus loss cancels, empty text clears the title. Single instance: a
; second open first aborts the previous editor.
ShowRenameEditor(st, prevFg) {
    global RenameState, RENAME_EDITPROC_CB, RENAME_EDIT_ORIG
    if RenameState
        AbortRenameEditor()
    widget := st["hwnd"]
    rc := Buffer(16, 0)
    DllCall("GetWindowRect", "Ptr", widget, "Ptr", rc)
    wl := NumGet(rc, 0, "Int"), wt := NumGet(rc, 4, "Int")
    wr := NumGet(rc, 8, "Int"), wb := NumGet(rc, 12, "Int")
    wa := GetWorkArea((wl + wr) // 2, (wt + wb) // 2)
    ew := 220, eh := 28
    ex := Min(Max(wl, wa.l), Max(wa.r - ew, wa.l))
    ey := wb + 2
    if ey + eh > wa.b
        ey := wt - eh - 2
    ey := Min(Max(ey, wa.t), Max(wa.b - eh, wa.t))
    popup := DllCall("CreateWindowExW", "UInt", WS_EX_TOPMOST | WS_EX_TOOLWINDOW,
        "Str", RENAME_CLASS, "Str", "", "UInt", WS_POPUP,
        "Int", ex, "Int", ey, "Int", ew, "Int", eh,
        "Ptr", 0, "Ptr", 0, "Ptr", H_INST, "Ptr", 0, "Ptr")
    if !popup
        return
    edit := DllCall("CreateWindowExW", "UInt", WS_EX_CLIENTEDGE,
        "Str", "EDIT", "Str", st["title"], "UInt", WS_CHILD | WS_VISIBLE | ES_AUTOHSCROLL,
        "Int", 0, "Int", 0, "Int", ew, "Int", eh,
        "Ptr", popup, "Ptr", 0, "Ptr", H_INST, "Ptr", 0, "Ptr")
    if !edit {
        DllCall("DestroyWindow", "Ptr", popup)
        return
    }
    DllCall("SendMessageW", "Ptr", edit, "UInt", WM_SETFONT, "Ptr", H_FONT, "Ptr", 1, "Ptr")
    DllCall("SendMessageW", "Ptr", edit, "UInt", EM_SETLIMITTEXT, "Ptr", 64, "Ptr", 0, "Ptr")
    RenameState := Map("st", st, "widget", widget, "popup", popup, "edit", edit, "prevFg", prevFg, "commit", false)
    RENAME_EDIT_ORIG := DllCall("SetWindowLongPtrW", "Ptr", edit, "Int", -4, "Ptr", RENAME_EDITPROC_CB, "Ptr")
    DllCall("ShowWindow", "Ptr", popup, "Int", SW_SHOW)
    DllCall("SetForegroundWindow", "Ptr", popup)
    DllCall("SetFocus", "Ptr", edit)
    DllCall("SendMessageW", "Ptr", edit, "UInt", EM_SETSEL, "Ptr", 0, "Ptr", -1, "Ptr")
}

RenameWndProc(hwnd, msg, wParam, lParam) {
    global RenameState
    if msg = WM_CLOSE {
        CloseRenameEditor()
        return 0
    }
    if msg = WM_ACTIVATE && wParam = 0 { ; WA_INACTIVE: focus went elsewhere -> cancel
        if RenameState && RenameState["popup"] = hwnd {
            RenameState["commit"] := false
            DllCall("PostMessageW", "Ptr", hwnd, "UInt", WM_CLOSE, "Ptr", 0, "Ptr", 0, "Int")
        }
        return 0
    }
    return DllCall("DefWindowProcW", "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")
}

RenameEditProc(hwnd, msg, wParam, lParam) {
    global RenameState, RENAME_EDIT_ORIG
    if msg = WM_KEYDOWN && (wParam = VK_RETURN || wParam = VK_ESCAPE) {
        if RenameState {
            RenameState["commit"] := (wParam = VK_RETURN)
            DllCall("PostMessageW", "Ptr", RenameState["popup"], "UInt", WM_CLOSE, "Ptr", 0, "Ptr", 0, "Int")
        }
        return 0
    }
    if msg = WM_KILLFOCUS && RenameState
        DllCall("PostMessageW", "Ptr", RenameState["popup"], "UInt", WM_CLOSE, "Ptr", 0, "Ptr", 0, "Int")
    if RENAME_EDIT_ORIG
        return DllCall("CallWindowProcW", "Ptr", RENAME_EDIT_ORIG, "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")
    return DllCall("DefWindowProcW", "Ptr", hwnd, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr")
}

CloseRenameEditor() {
    global RenameState
    if !RenameState
        return
    st := RenameState["st"]
    popup := RenameState["popup"]
    edit := RenameState["edit"]
    prevFg := RenameState["prevFg"]
    commit := RenameState["commit"]
    RenameState := "" ; clear first so re-entrant close attempts (killfocus during destroy) no-op
    if commit && DllCall("IsWindow", "Ptr", st["target"], "UInt") {
        len := DllCall("GetWindowTextLengthW", "Ptr", edit, "Int")
        buf := Buffer((len + 1) * 2, 0)
        DllCall("GetWindowTextW", "Ptr", edit, "Ptr", buf, "Int", len + 1, "Int")
        ApplyTitle(st, Trim(StrGet(buf)))
    }
    if popup && DllCall("IsWindow", "Ptr", popup, "UInt")
        DllCall("DestroyWindow", "Ptr", popup)
    if prevFg && prevFg != popup && DllCall("IsWindow", "Ptr", prevFg, "UInt") {
        DllCall("SetForegroundWindow", "Ptr", prevFg)
        ; Activating prevFg raises it above the NOACTIVATE widget (see ShowColorMenu).
        RestackPins()
    }
}

AbortRenameEditor() {
    global RenameState
    if RenameState {
        RenameState["commit"] := false
        CloseRenameEditor()
    }
}

ApplyTitle(st, newTitle) {
    oldH := WidgetHeight(st)
    st["title"] := newTitle
    newH := WidgetHeight(st)
    if newH != oldH {
        DllCall("SetWindowPos", "Ptr", st["hwnd"], "Ptr", 0, "Int", 0, "Int", 0, "Int", WIDGET_W, "Int", newH, "UInt", SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE)
        target := st["target"]
        ; Only re-dock a live, visible target; a parked (minimized) widget must
        ; stay put rather than jump to its minimized-frame rect.
        if DllCall("IsWindow", "Ptr", target, "UInt") && DllCall("IsWindowVisible", "Ptr", target, "UInt") {
            style := DllCall("GetWindowLongW", "Ptr", target, "Int", -16, "UInt")
            if !(style & WS_MINIMIZE)
                PositionWidget(st, true)
        }
    }
    DllCall("InvalidateRect", "Ptr", st["hwnd"], "Ptr", 0, "Int", 1)
}

PaintWidget(hwnd) {
    global
    static ps := Buffer(72, 0)
    st := WidgetOf.Has(hwnd) ? WidgetOf[hwnd] : ""
    hdc := DllCall("BeginPaint", "Ptr", hwnd, "Ptr", ps, "Ptr")
    if !hdc
        return
    rc := Buffer(16, 0)
    DllCall("GetClientRect", "Ptr", hwnd, "Ptr", rc)
    brush := H_BRUSH
    if st && st.Has("colorIdx") && st["colorIdx"] >= 1 && st["colorIdx"] <= COLOR_BRUSHES.Length
        brush := COLOR_BRUSHES[st["colorIdx"]]
    DllCall("FillRect", "Ptr", hdc, "Ptr", rc, "Ptr", brush)
    DllCall("SetBkMode", "Ptr", hdc, "Int", 1) ; TRANSPARENT
    DllCall("SetTextColor", "Ptr", hdc, "UInt", 0xF0F0F0)
    oldFont := DllCall("SelectObject", "Ptr", hdc, "Ptr", H_FONT, "Ptr")
    btn1Text := BTN_TXT_MIN
    if st {
        target := st["target"]
        if DllCall("IsWindow", "Ptr", target, "UInt") {
            style := DllCall("GetWindowLongW", "Ptr", target, "Int", -16, "UInt")
            if style & WS_MINIMIZE
                btn1Text := BTN_TXT_RESTORE
            else if !st["topmost"] && st.Has("foreground") && !st["foreground"] && DllCall("IsWindowVisible", "Ptr", target, "UInt")
                btn1Text := BTN_TXT_RESTORE
        }
    }
    DrawButtonText(hdc, BTN_X1, btn1Text)
    DrawButtonText(hdc, BTN_X2, st && st["topmost"] ? BTN_TXT_TOP_ON : BTN_TXT_TOP_OFF)
    DrawButtonText(hdc, BTN_X3, BTN_TXT_CLOSE)
    if st && st["title"] != "" {
        ; Second row: small dim title centered under the controls, ellipsized
        ; when it is wider than the widget.
        DllCall("SelectObject", "Ptr", hdc, "Ptr", H_FONT_TITLE, "Ptr")
        DllCall("SetTextColor", "Ptr", hdc, "UInt", 0xC8C8C8)
        rcT := Buffer(16)
        NumPut("Int", 0, rcT, 0)
        NumPut("Int", WIDGET_H, rcT, 4)
        NumPut("Int", WIDGET_W, rcT, 8)
        NumPut("Int", WidgetHeight(st), rcT, 12)
        title := st["title"]
        DllCall("DrawTextW", "Ptr", hdc, "Str", title, "Int", StrLen(title), "Ptr", rcT, "UInt", DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS)
    }
    if oldFont
        DllCall("SelectObject", "Ptr", hdc, "Ptr", oldFont, "Ptr")
    DllCall("EndPaint", "Ptr", hwnd, "Ptr", ps)
}

DrawButtonText(hdc, x, txt) {
    rc := Buffer(16)
    NumPut("Int", x, rc, 0)
    NumPut("Int", 0, rc, 4)
    NumPut("Int", x + BTN_W, rc, 8)
    NumPut("Int", WIDGET_H, rc, 12)
    DllCall("DrawTextW", "Ptr", hdc, "Str", txt, "Int", StrLen(txt), "Ptr", rc, "UInt", DT_CENTER | DT_VCENTER | DT_SINGLELINE)
}
