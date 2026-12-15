$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class W
{
    public delegate bool EnumProc(IntPtr h, IntPtr l);

    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint u);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] static extern uint GetWindowLongW_(IntPtr h, int i);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll")] static extern uint GetPixel(IntPtr dc, int x, int y);

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int L, T, R, B; }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);

    public static string ClassOf(IntPtr h)
    {
        var sb = new StringBuilder(256);
        GetClassNameW(h, sb, 256);
        return sb.ToString();
    }

    public static List<IntPtr> ByClass(string cls)
    {
        var outp = new List<IntPtr>();
        EnumWindows((h, l) => { if (ClassOf(h) == cls && IsWindowVisible(h)) outp.Add(h); return true; }, IntPtr.Zero);
        return outp;
    }

    public static List<IntPtr> ByPid(uint pid)
    {
        var outp = new List<IntPtr>();
        EnumWindows((h, l) =>
        {
            uint p; GetWindowThreadProcessId(h, out p);
            if (p == pid && IsWindowVisible(h) && GetWindow(h, 4) == IntPtr.Zero
                && (GetWindowLongW_(h, -16) & 0x10000000) != 0)
                outp.Add(h);
            return true;
        }, IntPtr.Zero);
        return outp;
    }

    public static uint Style(IntPtr h) { return GetWindowLongW_(h, -16); }
    public static bool IsTopmost(IntPtr h) { return (GetWindowLongW_(h, -20) & 8) != 0; }
    public static RECT Rect(IntPtr h) { RECT r; GetWindowRect(h, out r); return r; }

    public static List<IntPtr> AllVisible()
    {
        var list = new List<IntPtr>();
        EnumWindows((h, l) => { if (IsWindowVisible(h)) list.Add(h); return true; }, IntPtr.Zero);
        return list;
    }

    public static void KeyTap(byte vk)
    {
        keybd_event(vk, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(50);
        keybd_event(vk, 0, 2, UIntPtr.Zero);
    }

    public static void SendCtrlAltT()
    {
        keybd_event(0x11, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(50);
        keybd_event(0x12, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(50);
        keybd_event(0x54, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(50);
        keybd_event(0x54, 0, 2, UIntPtr.Zero);
        keybd_event(0x12, 0, 2, UIntPtr.Zero);
        keybd_event(0x11, 0, 2, UIntPtr.Zero);
    }

    public static void PostClick(IntPtr h, int x, int y)
    {
        IntPtr lp = new IntPtr((y << 16) | (x & 0xFFFF));
        PostMessageW(h, 0x0201, new IntPtr(1), lp);
        System.Threading.Thread.Sleep(200);
        PostMessageW(h, 0x0202, IntPtr.Zero, lp);
        System.Threading.Thread.Sleep(400);
    }

    public static void PostRightDown(IntPtr h, int x, int y)
    {
        IntPtr lp = new IntPtr((y << 16) | (x & 0xFFFF));
        PostMessageW(h, 0x0204, IntPtr.Zero, lp);
    }

    public static void LeftClickAt(int x, int y)
    {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(200);
        mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(80);
        mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
    }

    public static uint Pixel(IntPtr h, int x, int y)
    {
        IntPtr dc = GetDC(h);
        uint c = GetPixel(dc, x, y);
        ReleaseDC(h, dc);
        return c;
    }

    public static void Close(IntPtr h) { PostMessageW(h, 0x0010, IntPtr.Zero, IntPtr.Zero); }
}
'@

function Check([string]$Name, [bool]$Cond) {
    if ($Cond) { Write-Host "PASS $Name" } else { Write-Host "FAIL $Name"; throw "check failed: $Name" }
}

$windowScript = Join-Path $PSScriptRoot "floater_test_window.ps1"

$before = @([W]::ByClass("FloaterWidgetWnd") | ForEach-Object { $_.ToInt64() })
$proc = Start-Process pwsh -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $windowScript) -PassThru
try {
$target = [IntPtr]::Zero
for ($i = 0; $i -lt 50 -and $target -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 100
    $c = [W]::ByPid([uint32]$proc.Id)
    if ($c.Count -gt 0) { $target = $c[0] }
}
Check "test window found" ($target -ne [IntPtr]::Zero)

[W]::KeyTap(0x12) | Out-Null
[W]::SetForegroundWindow($target) | Out-Null
Start-Sleep -Milliseconds 300
Check "test window foreground" ([W]::GetForegroundWindow() -eq $target)

[W]::SendCtrlAltT()
Start-Sleep -Milliseconds 800
$newWidgets = @([W]::ByClass("FloaterWidgetWnd") | Where-Object { $_.ToInt64() -notin $before })
Check "widget created by pin" ($newWidgets.Count -eq 1)
$wid = $newWidgets[0]
$rc = [W]::Rect($wid)
Write-Host "widget rect w=$($rc.R-$rc.L) h=$($rc.B-$rc.T) at ($($rc.L),$($rc.T))"
Check "widget width 140" (($rc.R - $rc.L) -eq 140)
Check "target topmost after pin" ([W]::IsTopmost($target))

[W]::PostClick($wid, 52, 15)
Check "btn2 turns topmost OFF" (-not [W]::IsTopmost($target))
Check "widget survives toggle-off" ([W]::IsWindow($wid))

[W]::PostClick($wid, 52, 15)
Check "btn2 turns topmost ON" ([W]::IsTopmost($target))

[W]::PostClick($wid, 18, 15)
Check "btn1 minimizes" (([W]::Style($target) -band 0x20000000) -ne 0)

[W]::PostClick($wid, 18, 15)
Check "btn1 restores (topmost on)" (([W]::Style($target) -band 0x20000000) -eq 0)
Check "still topmost after restore-on" ([W]::IsTopmost($target))

[W]::PostClick($wid, 52, 15)
[W]::KeyTap(0x12) | Out-Null
[W]::SetForegroundWindow($target) | Out-Null
Start-Sleep -Milliseconds 300
Check "target foreground before minimize-while-off" ([W]::GetForegroundWindow() -eq $target)
[W]::PostClick($wid, 18, 15)
Check "minimized while off" (([W]::Style($target) -band 0x20000000) -ne 0)

[W]::PostClick($wid, 18, 15)
$fgIsTarget = [W]::GetForegroundWindow() -eq $target
Write-Host "restore-while-off: restored=$((([W]::Style($target) -band 0x20000000) -eq 0)) foreground_is_target=$fgIsTarget topmost=$([W]::IsTopmost($target))"
Check "restore while off restores window" (([W]::Style($target) -band 0x20000000) -eq 0)
Check "restore while off stays non-topmost" (-not [W]::IsTopmost($target))
Check "widget still visible after off-cycle" ([W]::IsWindow($wid))

# --- backgrounded phase: btn1 on a ^ window raises instead of minimizing ---
$bgProc = Start-Process pwsh -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $windowScript) -PassThru
$bg = [IntPtr]::Zero
for ($i = 0; $i -lt 50 -and $bg -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 100
    $cbg = [W]::ByPid([uint32]$bgProc.Id)
    if ($cbg.Count -gt 0) { $bg = $cbg[0] }
}
Check "background window found" ($bg -ne [IntPtr]::Zero)
[W]::KeyTap(0x12) | Out-Null
[W]::SetForegroundWindow($bg) | Out-Null
Start-Sleep -Milliseconds 400
Check "target backgrounded while ^" ([W]::GetForegroundWindow() -ne $target)
# Real mouse click, not PostClick: posted messages carry no input privileges, so
# AHK cannot foreground/raise above the active window from them (suite-verified);
# a physical click on the widget is the actual use case.
$wrc = [W]::Rect($wid)
[W]::LeftClickAt($wrc.L + 18, $wrc.T + 15)
Start-Sleep -Milliseconds 600
Check "btn1 on backgrounded ^ does not minimize" (([W]::Style($target) -band 0x20000000) -eq 0)
Check "btn1 on backgrounded ^ stays non-topmost" (-not [W]::IsTopmost($target))
$fgBgPhase = [W]::GetForegroundWindow() -eq $target
$zOrder = @([W]::AllVisible() | ForEach-Object { $_.ToInt64() })
$ti = [Array]::IndexOf($zOrder, $target.ToInt64())
$bi = [Array]::IndexOf($zOrder, $bg.ToInt64())
Write-Host "backgrounded-^ click: foreground_is_target=$fgBgPhase z_target=$ti z_bg=$bi"
Check "btn1 raises backgrounded ^ above covering window" ($ti -ge 0 -and $bi -ge 0 -and $ti -lt $bi)

[W]::PostClick($wid, 52, 15)
Check "backgrounded phase v setup topmost on" ([W]::IsTopmost($target))
[W]::KeyTap(0x12) | Out-Null
[W]::SetForegroundWindow($bg) | Out-Null
Start-Sleep -Milliseconds 400
Check "target backgrounded while v" ([W]::GetForegroundWindow() -ne $target)
[W]::PostClick($wid, 18, 15)
Check "btn1 on backgrounded v still minimizes" (([W]::Style($target) -band 0x20000000) -ne 0)
[W]::PostClick($wid, 18, 15)
Check "btn1 restores backgrounded v window" (([W]::Style($target) -band 0x20000000) -eq 0)
Check "restored v still topmost" ([W]::IsTopmost($target))
[W]::PostClick($wid, 52, 15)
Check "backgrounded phase ends ^ restored" ((-not [W]::IsTopmost($target)) -and (([W]::Style($target) -band 0x20000000) -eq 0))
Stop-Process -Id $bgProc.Id -Force -ErrorAction SilentlyContinue
$bgProc = $null

# --- color menu phase: right-click drag handle (x=86) picks preset colors ---
[W]::PostRightDown($wid, 18, 15)
Start-Sleep -Milliseconds 600
Check "right-click on button opens no menu" (([W]::ByClass("#32768").Count) -eq 0)

[W]::PostRightDown($wid, 86, 15)
$menu = [IntPtr]::Zero
for ($i = 0; $i -lt 30 -and $menu -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 100
    $menus = [W]::ByClass("#32768")
    if ($menus.Count -gt 0) { $menu = $menus[0] }
}
Check "color menu opens from drag handle" ($menu -ne [IntPtr]::Zero)
$mrc = [W]::Rect($menu)
# Menu now holds 9 clickable items (8 colors + Rename) plus a separator, so
# divide by 9 (the thin separator skews this slightly, still lands mid-item).
$itemH = ($mrc.B - $mrc.T) / 9
$clickX = $mrc.L + 30
$clickY = [int]($mrc.T + $itemH * 2 + $itemH / 2)
Write-Host "color menu rect ($($mrc.L),$($mrc.T)) $(($mrc.R-$mrc.L))x$(($mrc.B-$mrc.T)) clicking item3 at ($clickX,$clickY)"
[W]::LeftClickAt($clickX, $clickY)
Start-Sleep -Milliseconds 600
Check "color menu closed after pick" (([W]::ByClass("#32768").Count) -eq 0)
Check "Navy pick recolors widget" (([W]::Pixel($wid, 86, 15)) -eq [uint32]0x0064381F)

[W]::PostRightDown($wid, 86, 15)
$menu2 = [IntPtr]::Zero
for ($i = 0; $i -lt 30 -and $menu2 -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 100
    $menus2 = [W]::ByClass("#32768")
    if ($menus2.Count -gt 0) { $menu2 = $menus2[0] }
}
Check "color menu reopens" ($menu2 -ne [IntPtr]::Zero)
[W]::KeyTap(0x1B)
Start-Sleep -Milliseconds 600
Check "Esc closes color menu" (([W]::ByClass("#32768").Count) -eq 0)
Check "Esc leaves color unchanged" (([W]::Pixel($wid, 86, 15)) -eq [uint32]0x0064381F)

# --- multi-pin phase: second pin independent of the first (off) pin ---
$proc2 = Start-Process pwsh -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $windowScript) -PassThru
$target2 = [IntPtr]::Zero
for ($i = 0; $i -lt 50 -and $target2 -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 100
    $c2 = [W]::ByPid([uint32]$proc2.Id)
    if ($c2.Count -gt 0) { $target2 = $c2[0] }
}
Check "second test window found" ($target2 -ne [IntPtr]::Zero)
$widgetCountBefore2 = [W]::ByClass("FloaterWidgetWnd").Count
[W]::KeyTap(0x12) | Out-Null
[W]::SetForegroundWindow($target2) | Out-Null
Start-Sleep -Milliseconds 300
[W]::SendCtrlAltT()
Start-Sleep -Milliseconds 800
$allWidgets = [W]::ByClass("FloaterWidgetWnd")
Check "second widget created" ($allWidgets.Count -eq ($widgetCountBefore2 + 1))
$wid2 = @($allWidgets | Where-Object { $_ -ne $wid })[0]
Check "second target topmost" ([W]::IsTopmost($target2))
Check "first target still non-topmost (independent)" (-not [W]::IsTopmost($target))
[W]::PostClick($wid, 52, 15)
Check "first back on via its btn2" ([W]::IsTopmost($target))
Check "second unaffected by first toggle" ([W]::IsTopmost($target2))
[W]::PostClick($wid, 52, 15)
Check "first off again, second still on" ((-not [W]::IsTopmost($target)) -and [W]::IsTopmost($target2))
[W]::PostClick($wid2, 122, 15)
Start-Sleep -Milliseconds 300
Check "second unpinned via its X" (-not [W]::IsWindow($wid2))
Check "first widget survives second unpin" ([W]::IsWindow($wid))

[W]::PostClick($wid, 122, 15)
Start-Sleep -Milliseconds 300
Check "btn3 unpins (widget gone)" (-not [W]::IsWindow($wid))
Check "unpin removes topmost" (-not [W]::IsTopmost($target))

Write-Host "ALL CHECKS PASSED"
} finally {
    if ($bgProc) { Stop-Process -Id $bgProc.Id -Force -ErrorAction SilentlyContinue }
    if ($proc2) { Stop-Process -Id $proc2.Id -Force -ErrorAction SilentlyContinue }
    Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
}
