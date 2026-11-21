# ============================================================================
# screenshot.ps1 — 抓取指定窗口（默认 gmod.exe）的客户区为 PNG
# ============================================================================
# [为什么不用全屏截图]
#   TASK 文档 §5.4(d) 的方案 1（全屏截图）能用，但会把用户整个桌面拍进去，
#   而且 GMod 窗口一旦被别的窗口盖住就拍到别人。所以这里直接按窗口句柄抓：
#     * DwmGetWindowAttribute(DWMWA_EXTENDED_FRAME_BOUNDS) 拿无阴影的真实窗口矩形
#     * SetForegroundWindow + ShowWindow(SW_RESTORE) 把窗口提到前台
#     * PrintWindow(PW_RENDERFULLCONTENT) 抓窗口内容（不受遮挡影响）
#     * 失败时回落到 BitBlt 屏幕拷贝
#   PrintWindow 对 D3D 渲染的 GMod 经常能出图（含 Derma/VGUI 层）；
#   若只出黑屏，用 -Method screen 走屏幕拷贝（此时窗口必须可见）。
#
# [用法]
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File screenshot.ps1 `
#       -Out "D:\gmod-ai-test\shot.png" [-ProcessName gmod] [-Method auto|printwindow|screen]
#       [-ClientArea] [-Scale 1.0] [-TimeoutSec 30] [-MaxWidth 1280]
#
# [输出] 成功时 stdout 打印一行机器可读结果：
#   SHOT_OK path=<绝对路径> w=<宽> h=<高> method=<用的方法>
#   失败：SHOT_FAIL reason=<原因>；退出码非 0
# ============================================================================

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Out,
    [string]$ProcessName = "gmod",
    [ValidateSet("auto", "printwindow", "screen")][string]$Method = "auto",
    [switch]$ClientArea,
    [double]$Scale = 1.0,
    [int]$TimeoutSec = 30,
    [int]$MaxWidth = 1280,
    [switch]$KeepForeground
)

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

# ---------------------------------------------------------------------------
# Win32 互操作
# ---------------------------------------------------------------------------
if (-not ("Win32Shot" -as [type])) {
    Add-Type @"
using System;
using System.Runtime.InteropServices;

public class Win32Shot {
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hWnd, out RECT lpRect);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(
        IntPtr hwnd, int dwAttribute, out RECT pvAttribute, int cbAttribute);

    public const int SW_RESTORE = 9;
    public const int DWMWA_EXTENDED_FRAME_BOUNDS = 9;
    public const uint PW_RENDERFULLCONTENT = 0x00000002;
}
"@
}

function Write-Fail([string]$reason) {
    Write-Output "SHOT_FAIL reason=$reason"
    exit 1
}

# ---------------------------------------------------------------------------
# 1. 找窗口
# ---------------------------------------------------------------------------
$deadline = (Get-Date).AddSeconds($TimeoutSec)
$proc = $null
$hwnd = [IntPtr]::Zero

while ((Get-Date) -lt $deadline) {
    $candidates = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue |
        Where-Object { $_.MainWindowHandle -ne 0 } |
        Sort-Object StartTime

    foreach ($c in $candidates) {
        if ([Win32Shot]::IsWindowVisible($c.MainWindowHandle)) {
            $proc = $c
            $hwnd = $c.MainWindowHandle
            break
        }
    }

    if ($hwnd -ne [IntPtr]::Zero) { break }
    Start-Sleep -Milliseconds 500
}

if ($hwnd -eq [IntPtr]::Zero) {
    Write-Fail "no-visible-window-for-$ProcessName"
}

# ---------------------------------------------------------------------------
# 2. 窗口提到前台（恢复最小化）
# ---------------------------------------------------------------------------
if ([Win32Shot]::IsIconic($hwnd)) {
    [void][Win32Shot]::ShowWindow($hwnd, [Win32Shot]::SW_RESTORE)
    Start-Sleep -Milliseconds 600
}

$prevForeground = [Win32Shot]::GetForegroundWindow()
if ($prevForeground -ne $hwnd) {
    [void][Win32Shot]::SetForegroundWindow($hwnd)
    Start-Sleep -Milliseconds 500
}

# ---------------------------------------------------------------------------
# 3. 算抓取矩形
# ---------------------------------------------------------------------------
$rect = New-Object Win32Shot+RECT

if ($ClientArea) {
    $pt = New-Object System.Drawing.Point 0, 0
    [void][Win32Shot]::GetClientRect($hwnd, [ref]$rect)
    $w = $rect.Right - $rect.Left
    $h = $rect.Bottom - $rect.Top
    $originX = $rect.Left
    $originY = $rect.Top
    # ClientToScreen
    $c2s = @"
using System;
using System.Runtime.InteropServices;
public class Win32C2S {
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hWnd, ref POINT p);
}
"@
    if (-not ("Win32C2S" -as [type])) { Add-Type $c2s }
    $p = New-Object Win32C2S+POINT
    $p.X = 0; $p.Y = 0
    [void][Win32C2S]::ClientToScreen($hwnd, [ref]$p)
    $originX = $p.X
    $originY = $p.Y
} else {
    # 优先用 DWM 的扩展边框（不含投影阴影）
    $dwmOk = $false
    try {
        $rc = New-Object Win32Shot+RECT
        $hr = [Win32Shot]::DwmGetWindowAttribute(
            $hwnd, [Win32Shot]::DWMWA_EXTENDED_FRAME_BOUNDS, [ref]$rc, 16)
        if ($hr -eq 0) { $rect = $rc; $dwmOk = $true }
    } catch { }

    if (-not $dwmOk) {
        [void][Win32Shot]::GetWindowRect($hwnd, [ref]$rect)
    }

    $w = $rect.Right - $rect.Left
    $h = $rect.Bottom - $rect.Top
    $originX = $rect.Left
    $originY = $rect.Top
}

if ($w -le 0 -or $h -le 0) {
    Write-Fail "bad-window-rect-${w}x${h}"
}

# ---------------------------------------------------------------------------
# 4. 抓图
# ---------------------------------------------------------------------------
function Capture-PrintWindow([int]$cw, [int]$ch) {
    $bmp = New-Object System.Drawing.Bitmap $cw, $ch, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    $hdc = $gfx.GetHdc()
    $ok = $false
    try {
        $ok = [Win32Shot]::PrintWindow($hwnd, $hdc, [Win32Shot]::PW_RENDERFULLCONTENT)
        if (-not $ok) {
            $ok = [Win32Shot]::PrintWindow($hwnd, $hdc, 0)
        }
    } finally {
        $gfx.ReleaseHdc($hdc)
        $gfx.Dispose()
    }
    if (-not $ok) { $bmp.Dispose(); return $null }
    return $bmp
}

function Capture-Screen([int]$cw, [int]$ch, [int]$ox, [int]$oy) {
    $bmp = New-Object System.Drawing.Bitmap $cw, $ch, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $gfx.CopyFromScreen($ox, $oy, 0, 0, (New-Object System.Drawing.Size $cw, $ch))
    } finally {
        $gfx.Dispose()
    }
    return $bmp
}

function Test-Blank($bmp) {
    # 采样检查是否几乎全黑（PrintWindow 对 D3D 窗口的典型失败形态）
    $samples = @()
    $stepX = [Math]::Max(1, [int]($bmp.Width / 8))
    $stepY = [Math]::Max(1, [int]($bmp.Height / 8))
    for ($x = 0; $x -lt $bmp.Width; $x += $stepX) {
        for ($y = 0; $y -lt $bmp.Height; $y += $stepY) {
            $samples += $bmp.GetPixel($x, $y).ToArgb()
        }
    }
    $distinct = ($samples | Sort-Object -Unique).Count
    return ($distinct -le 1)
}

$usedMethod = $null
$bmp = $null

switch ($Method) {
    "printwindow" {
        $bmp = Capture-PrintWindow $w $h
        $usedMethod = "printwindow"
    }
    "screen" {
        $bmp = Capture-Screen $w $h $originX $originY
        $usedMethod = "screen"
    }
    default {
        $bmp = Capture-PrintWindow $w $h
        $usedMethod = "printwindow"
        if ($null -eq $bmp -or (Test-Blank $bmp)) {
            if ($null -ne $bmp) { $bmp.Dispose() }
            $bmp = Capture-Screen $w $h $originX $originY
            $usedMethod = "screen"
        }
    }
}

if ($null -eq $bmp) { Write-Fail "capture-returned-null" }

# ---------------------------------------------------------------------------
# 5. 缩放 + 保存
# ---------------------------------------------------------------------------
$finalBmp = $bmp
$outW = $bmp.Width
$outH = $bmp.Height

$needScale = ($Scale -ne 1.0) -or ($MaxWidth -gt 0 -and $bmp.Width -gt $MaxWidth)
if ($needScale) {
    $factor = $Scale
    if ($MaxWidth -gt 0 -and $bmp.Width -gt $MaxWidth) {
        $factor = [Math]::Min($factor, $MaxWidth / $bmp.Width)
    }
    $outW = [int][Math]::Round($bmp.Width * $factor)
    $outH = [int][Math]::Round($bmp.Height * $factor)

    $resized = New-Object System.Drawing.Bitmap $outW, $outH, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($resized)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.DrawImage($bmp, 0, 0, $outW, $outH)
    $g.Dispose()
    $bmp.Dispose()
    $finalBmp = $resized
}

$outDir = Split-Path -Parent $Out
if ($outDir -and -not (Test-Path $outDir)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
}

# PNG 保存（临时文件 + 改名，避免读到写了一半的图）
$tmp = "$Out.tmp.png"
$finalBmp.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
$finalBmp.Dispose()
Move-Item -Force $tmp $Out

# 还原焦点（除非要求保持前台）
if (-not $KeepForeground -and $prevForeground -ne [IntPtr]::Zero -and $prevForeground -ne $hwnd) {
    [void][Win32Shot]::SetForegroundWindow($prevForeground)
}

$size = (Get-Item $Out).Length
Write-Output "SHOT_OK path=$Out w=$outW h=$outH method=$usedMethod bytes=$size pid=$($proc.Id)"
exit 0
