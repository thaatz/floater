# Floater

Single-file AutoHotkey **v2** script (`Floater.ahk`) that pins windows always-on-top with a floating Win32 mini-widget. No build, no tests, no package manager, no CI.

## Critical constraint

The script deliberately uses **only static hotkeys + raw Win32 via `DllCall`** (own window class `FloaterWidgetWnd`, `CallbackCreate` wndproc, manual `WM_PAINT`). The local AutoHotkey build has partially broken Gui/function APIs — do **not** "modernize" this to `Gui`, `GuiControl`, `OnMessage`, or `Hotkey()`-based dynamic hotkeys. They may crash or silently fail on this machine.

## Verify changes

No test suite. Verify by launching:
`"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe" Floater.ahk`
`#SingleInstance Force` means re-running replaces the live instance. Test: `Ctrl+Alt+T` pins/unpins focused window, widget drag, `_`/`O` minimize toggle, `X` unpin, taskbar/desktop refused.

## Code layout notes

- State lives in module-level maps: `PinOf` (target hwnd → widget hwnd), `WidgetOf` (widget hwnd → state Map), `PinList` (z-order, bottom→top). Everything keys off raw hwnds.
- Widget position is driven by `TrackTick` (`SetTimer`, `FOLLOW_INTERVAL_MS`); the timer is created on first pin and killed on last unpin.
- Z-order is managed only in `RestackPins()` — each widget sits directly above its target; called on pin/unpin/activation changes only, not per tick.
- Button hit-testing is duplicated in `WM_SETCURSOR`, `WM_LBUTTONDOWN`, and `WM_LBUTTONUP` using `BTN_X1`/`BTN_X3`/`BTN_W`; all three must stay in sync when changing widget geometry (`WIDGET_W`/`WIDGET_H`).
- Widget is `WS_EX_NOACTIVATE`: clicks must never activate it; target is reached via `st["target"]`, not foreground window.
- Coordinate parsing from `lParam` uses `(lParam << 48) >> 48` sign extension — keep on `Ptr`-signed math.
- Target geometry uses `DwmGetWindowAttribute` (extended frame) with `GetWindowRect` fallback.

## Config sync gotcha

Changing the hotkey requires editing **both** the `^!t::` line and `HOTKEY_LABEL` (tray text). Docking behavior knobs are the constants at the top of `Floater.ahk` (see README table).
