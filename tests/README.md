# Floater tests

Live Win32 smoke tests for `Floater.ahk`. There is no unit-test framework —
Floater is a single script driving real windows (`DllCall` + a custom widget
window class), so these tests launch the real thing and assert on real window
state (styles, rectangles, foreground) from PowerShell via `user32.dll`.

## Files

| File | Purpose |
|---|---|
| `floater_test_toggle.ps1` | Main suite: spawns throwaway test windows, pins them with `Ctrl+Alt+T`, button-clicks the widget (`WM_LBUTTONDOWN`/`WM_LBUTTONUP` at known button offsets), and asserts the target window's topmost/minimized/foreground state after each step. |
| `floater_test_window.ps1` | The disposable pinnable window under test (a bare WinForms form). Spawned as a child `pwsh` process by the suite; found by PID. Not Notepad/etc., so your own windows are never touched. |

## Prerequisites

- Windows 10/11, PowerShell 7 (`pwsh`), .NET Framework WinForms (inbox).
- An **interactive desktop session** — the suite sends real keyboard input
  (`Ctrl+Alt+T`) and relies on foreground-window behavior. It will not work
  locked, headless, or over RDP-disconnected sessions. The color-menu phase
  also moves the real mouse cursor and clicks the popup menu, so don't use
  the mouse while it runs (a few seconds).
- **Floater itself must already be running** (the suite pins windows through
  the live instance; it does not start `Floater.ahk` for you):

  ```powershell
  & "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe" Floater.ahk
  ```

  Remember `#SingleInstance Force`: (re)launching replaces any live instance,
  and any pins from the previous instance are lost.

## Run

From the repo root:

```powershell
pwsh -ExecutionPolicy Bypass -File .\tests\floater_test_toggle.ps1
```

Expect 45 `PASS` lines ending in `ALL CHECKS PASSED` (exit code 0). The first
failure prints `FAIL <name>`, throws, and exits non-zero; the spawned test
windows are killed in a `finally` block either way, and the suite unpins its
widgets before finishing, so a passing run leaves your desktop as it found it
(Floater keeps running).

## What is covered

- Pin creates a 140×30 widget and makes the target topmost (`v` state).
- Toggle button (`v`/`^`, click at x=52) flips the target's `WS_EX_TOPMOST`
  off/on; the widget itself stays alive/visible while its target is off.
- Minimize/restore (`_`/`O`, x=18) in both states, including the off-state
  restore foregrounding the window while keeping it non-topmost.
- Backgrounded pins: btn1 on a visible-but-backgrounded `^` window raises it
  above the covering window without minimizing — this step uses a real mouse
  click (`LeftClickAt`), because posted messages carry no input privileges and
  the widget then cannot foreground/raise above the active window; btn1 on a
  backgrounded `v` window still minimizes. Glyph `_`→`O` rendering itself is
  not pixel-asserted (manual).
- Multi-pin independence: a second pinned window's topmost state is
  unaffected by toggling/unpinning the first pin.
- `X` (x=122) unpins, destroys the widget, and removes topmost.
- Color menu (right-click at drag handle x=86): right-clicking a button opens
  no menu; right-clicking the handle opens `#32768` popup; clicking the Navy
  item recolors the widget (pixel at x=86 equals COLORREF `0x0064381F`) and
  closes the menu; reopening and pressing Esc closes it with no color change.
  The menu also ends with a separator and a `Rename` item (renaming itself is
  manual-only: synthetic `Ctrl+V` input from the test process steals focus to
  AHK's ListVars window and cancels the editor, while real keyboard input
  works fine).

## What is NOT covered (manual checks)

- Glyph rendering/legibility of `_`, `O`, `v`, `^`, `X` (pixels, not state).
- Renaming a widget via the menu `Rename` item (title row appearance, Esc
  cancel, empty-clears) — requires real keyboard input; see color-menu note.
- Dragging the widget handle and offset persistence across minimize/restore.
- Maximized-window docking (`INSIDE_INSET`) and multi-monitor clamping.
- Exact z-order *visual* stacking among mixed topmost/non-topmost pins
  (state independence is asserted; paint order is not).
- Taskbar/desktop refusal and cleanup when a pinned window is closed.

Button click coordinates assume the current layout (`BTN_X1=2`, `BTN_X2=36`,
`BTN_X3=106`, `BTN_W=32`, `WIDGET_H=30`). If widget geometry changes, update
the `PostClick` x/y values (52/18/122, y=15) in `floater_test_toggle.ps1` —
and the `widget width 140` check — to match.
