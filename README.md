# Floater

Pin any window always-on-top, with a tiny floating mini-control docked to its top-right corner that draws over every other program.

## Requirements

- Windows 10 / 11
- AutoHotkey v2 (this script is deliberately written with static hotkeys + raw Win32 windows so it also runs on AutoHotkey builds with partially broken Gui/function APIs)

## Run

```
"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe" Floater.ahk
```

Or double-click `Floater.ahk` if `.ahk` files are associated with AutoHotkey v2. The script lives in the system tray.

## Widget Layout

```
+-------------------------------------+
|   _   |  v/^  |   drag handle   | X |
+-------------------------------------+
|            title (optional)         |
+-------------------------------------+
```

The second row only appears when the widget has been renamed (see below); untitled widgets are single-row.

- Rendered with standard `Segoe UI` text symbols (`_`, `O`, `v`, `^`, `X`) for native and consistent appearance.
- Operations use `SWP_NOACTIVATE` so interacting with the widget never steals focus from your active application.

## Usage

| Action | How |
|---|---|
| Pin / unpin focused window | `Ctrl+Alt+T` |
| Minimize / restore | `_` button on the widget (toggles to `O` when minimized, or when the window is topmost-off (`^`) and not in the foreground; clicking `O` brings it back to the front/foreground) |
| Toggle always-on-top | `v`/`^` button on the widget (`v` = window stays on top, `^` = window may go to background) |
| Reposition widget | Drag the blank center handle (maintains relative offset to window) |
| Widget color | Right-click the blank center handle and pick a preset color (applies to that widget only; resets on unpin) |
| Rename widget | Right-click the blank center handle (or the title row) → **Rename**, type a title and press Enter (Esc or clicking away cancels; an empty title removes the title row). The title is shown in small text underneath the controls, applies to that widget only, and resets on unpin |
| Unpin | `X` button on the widget, or `Ctrl+Alt+T` while the window is focused |

### Behavior Details

- **Follow & Offset Persistence:** The widget stays always-on-top and tracks the target window as it moves, resizes, or moves between monitors. Dragging the center blank area repositions the widget; this relative offset is remembered and preserved as the target window moves.
- **Minimized Parking:** When the target window is minimized, the widget parks in place on screen and switches its first button to `O`. Clicking `O` restores the window and rejoins the widget at its saved docked position. Dragging the parked widget updates that saved relative offset by the drag amount, so on restore the widget re-docks at the dragged position (relative to the restored window) instead of snapping back to the pre-minimize position.
- **Per-Window Always-On-Top Toggle:** New pins start always-on-top (`v`). Clicking `^` drops just that window out of the topmost band so it can go to the background, while its widget stays on top and keeps following it — while a `^` window is not in the foreground its first button switches from `_` to `O`; click `O` on the parked/floating widget to restore (when minimized) or raise/foreground it best-effort (when visible but backgrounded), and it stays non-topmost until you click `v` again. A `v` window keeps `_` even while backgrounded. Unpinning and re-pinning resets the toggle to on.
- **Multi-Window Pinning:** Multiple windows can be pinned at once; the most recently activated pinned window (and its widget) floats highest.
- **Auto Cleanup:** If a pinned window closes or crashes, its floating widget is destroyed automatically.
- **Protected Windows:** System shells such as the taskbar and desktop cannot be pinned.

## Configuration

Constants at the top of `Floater.ahk`:

| Constant | Default | Meaning |
|---|---|---|
| Hotkey | `^!t` | Pin/unpin hotkey — change the `^!t::` line near the top of `Floater.ahk` (and `HOTKEY_LABEL` for tray text) |
| `FOLLOW_INTERVAL_MS` | `50` | Widget follow / housekeeping tick in milliseconds |
| `WIDGET_W` / `WIDGET_H` | `140` / `30` | Widget width / controls-row height in pixels |
| `TITLE_H` | `14` | Title row height in pixels (only when the widget is renamed; total height becomes `WIDGET_H + TITLE_H`) |
| `WIDGET_GAP_X` / `WIDGET_GAP_Y` | `4` / `2` | Dock offset from the window's top-right edge |
| `INSIDE_INSET` | `150` | How far inside the right edge the widget docks when maximized (keeps native caption buttons accessible) |
| `UNPINNABLE_CLASSES` | shell classes | Window classes that can never be pinned |

## Autostart

Create a shortcut to the command above in `shell:startup` (`Win+R` → `shell:startup`).

## Known Limitations

- Exclusive-fullscreen games and DRM-protected windows may refuse topmost status or cover the widget.
- When a window is maximized, the widget docks inside the window near the right edge (`INSIDE_INSET`); exact caption-button width varies per application and DPI.
