#requires -version 5.1
<#
  千问开屏动画 QianwenBoot 0.2.0
  由系统自带、签名受信任的 Windows PowerShell 承载，不依赖未签名 exe。
  模式：默认（热启动直接唤起千问 / 冷启动播放动画）、-Watch（登录监听）、
        -StopWatching（停止监听）、-SelfTest（无窗口自检）、-Preview（千问运行时预览动画）。
#>
param(
    [switch]$Watch,
    [switch]$StopWatching,
    [switch]$SelfTest,
    [switch]$Preview
)
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:PreviewMode = $false

function Write-Log([string]$Name, [string]$Message) {
    try {
        $dir = Join-Path $Root 'logs'
        if (!(Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Add-Content -LiteralPath (Join-Path $dir $Name) -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $Message) -Encoding UTF8
    } catch {}
}

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
namespace QianwenBoot {
    [StructLayout(LayoutKind.Sequential)]
    public struct B { public int L, T, R, Bo; }
    public static class N {
        public delegate bool EnumProc(IntPtr h, IntPtr l);
        [StructLayout(LayoutKind.Sequential)] public struct P { public int X, Y; }
        [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
        [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
        [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
        [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
        [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out B r);
        [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref P p);
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
        [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder text, int size);
        public static bool IsChatWindow(IntPtr h) {
            var title = new StringBuilder(32);
            GetWindowText(h, title, title.Capacity);
            string name = title.ToString();
            return name == "千问" || name == "Qianwen" || name == "Qwen";
        }
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int w, int ht, uint f);
        [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint ms, out IntPtr r);
        [DllImport("kernel32.dll")] public static extern IntPtr OpenProcess(uint a, bool i, int pid);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern bool QueryFullProcessImageName(IntPtr h, uint f, StringBuilder s, ref int n);
        [DllImport("kernel32.dll")] public static extern bool GetProcessTimes(IntPtr h, out long c, out long e, out long k, out long u);
        [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
        [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int s);
        [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
        public static void HideConsole() { IntPtr h = GetConsoleWindow(); if (h != IntPtr.Zero) ShowWindow(h, 0); }
        [DllImport("user32.dll")] private static extern short GetAsyncKeyState(int key);
        public static bool ClientEscape(IntPtr h) {
            return h != IntPtr.Zero && GetForegroundWindow() == h && GetAsyncKeyState(0x1B) < 0;
        }
        // 让千问自己处理 WM_SYSCOMMAND / SC_MAXIMIZE，限制跨进程等待时间。
        public static void Maximize(IntPtr h) {
            IntPtr result;
            SendMessageTimeout(h, 0x0112, new IntPtr(0xF030), IntPtr.Zero, 2, 500, out result);
        }
        // SWP_NOACTIVATE | NOMOVE | NOSIZE | NOSENDCHANGING
        public static void KeepTopZ(IntPtr h) { if (h != IntPtr.Zero) SetWindowPos(h, new IntPtr(-1), 0, 0, 0, 0, 0x413); }
        [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out B r);
        public static B WinRect(IntPtr h) { B r; if (!GetWindowRect(h, out r)) return new B(); return r; }
        public static bool Cloaked(IntPtr h) { int v; return DwmGetWindowAttribute(h, 14, out v, 4) == 0 && v != 0; }
        public static bool Zoomed(IntPtr h) { return IsZoomed(h); }
        public static B ClientBounds(IntPtr h) {
            B r; P p = new P();
            if (!GetClientRect(h, out r) || !ClientToScreen(h, ref p)) return new B();
            B o; o.L = p.X; o.T = p.Y; o.R = p.X + (r.R - r.L); o.Bo = p.Y + (r.Bo - r.T); return o;
        }
        public static B Centered(int waL, int waT, int waW, int waH, int pw, int ph) {
            double scale = Math.Min(1.0, Math.Min((double)waW / pw, (double)waH / ph));
            int fw = Math.Max(1, (int)Math.Round(pw * scale)), fh = Math.Max(1, (int)Math.Round(ph * scale));
            B o; o.L = waL + (waW - fw) / 2; o.T = waT + (waH - fh) / 2; o.R = o.L + fw; o.Bo = o.T + fh; return o;
        }
        public static B FullScreen(int l, int t, int r, int bo) { B o; o.L = l; o.T = t; o.R = r; o.Bo = bo; return o; }
        public static bool Responsive(IntPtr h) {
            IntPtr r;
            return h != IntPtr.Zero && SendMessageTimeout(h, 0, IntPtr.Zero, IntPtr.Zero, 2, 80, out r) != IntPtr.Zero;
        }
        public static string ProcPath(int pid) {
            IntPtr h = OpenProcess(0x1000, false, pid);
            if (h == IntPtr.Zero) return null;
            try {
                StringBuilder sb = new StringBuilder(4096); int n = sb.Capacity;
                return QueryFullProcessImageName(h, 0, sb, ref n) ? sb.ToString() : null;
            } finally { CloseHandle(h); }
        }
        public static long ProcCreated(int pid) {
            IntPtr h = OpenProcess(0x1000, false, pid);
            if (h == IntPtr.Zero) return 0;
            try { long c, e, k, u; return GetProcessTimes(h, out c, out e, out k, out u) ? c : 0; }
            finally { CloseHandle(h); }
        }
        public static Dictionary<int, long> Desktop(string[] names, string contains, string[] exclude) {
            var d = new Dictionary<int, long>();
            foreach (string name in names) {
                System.Diagnostics.Process[] ps;
                try { ps = System.Diagnostics.Process.GetProcessesByName(name); } catch { continue; }
                foreach (var p in ps) {
                    try {
                        string path = ProcPath(p.Id);
                        if (path == null) continue;
                        if (path.IndexOf(contains, StringComparison.OrdinalIgnoreCase) < 0) continue;
                        if (!string.Equals(System.IO.Path.GetFileNameWithoutExtension(path), name, StringComparison.OrdinalIgnoreCase)) continue;
                        bool ex = false;
                        if (exclude != null) foreach (string s in exclude) if (!string.IsNullOrEmpty(s) && path.IndexOf(s, StringComparison.OrdinalIgnoreCase) >= 0) { ex = true; break; }
                        if (ex) continue;
                        long c = ProcCreated(p.Id);
                        if (c != 0) d[p.Id] = c;
                    } catch {} finally { p.Dispose(); }
                }
            }
            return d;
        }
        public static IntPtr FindApp(int pid, string[] names, string contains, string[] exclude, bool skipMin) {
            IntPtr found = IntPtr.Zero;
            EnumWindows(delegate(IntPtr h, IntPtr unused) {
                if (!IsWindowVisible(h) || (skipMin && IsIconic(h)) || GetWindow(h, 4) != IntPtr.Zero || (GetWindowLong(h, -20) & 0x80) != 0) return true;
                int cloaked;
                if (DwmGetWindowAttribute(h, 14, out cloaked, 4) == 0 && cloaked != 0) return true;
                B b = ClientBounds(h);
                int w = b.R - b.L, ht = b.Bo - b.T;
                if (w <= 0 || ht <= 0) return true;
                if (w < 450 || ht < 280) {
                    if ((GetWindowLong(h, -16) & 0x00C40000) == 0 && (GetWindowLong(h, -20) & 0x40000) == 0) return true;
                }
                uint wp;
                if (GetWindowThreadProcessId(h, out wp) == 0 || (pid != 0 && wp != pid)) return true;
                string path = ProcPath((int)wp);
                if (path == null || path.IndexOf(contains, StringComparison.OrdinalIgnoreCase) < 0) return true;
                bool nameOk = false;
                foreach (string n in names) if (string.Equals(System.IO.Path.GetFileNameWithoutExtension(path), n, StringComparison.OrdinalIgnoreCase)) { nameOk = true; break; }
                if (!nameOk) return true;
                if (exclude != null) foreach (string s in exclude) if (!string.IsNullOrEmpty(s) && path.IndexOf(s, StringComparison.OrdinalIgnoreCase) >= 0) return true;
                // 设置、浏览器和聊天主窗口属于同一进程，不能只取 Z 序最前的窗口。
                if (IsChatWindow(h)) { found = h; return false; }
                if (found == IntPtr.Zero) found = h;
                return true;
            }, IntPtr.Zero);
            return found;
        }
    }
}
'@

if ($MyInvocation.InvocationName -ne '.') { try { [QianwenBoot.N]::HideConsole() } catch {} }

$cfg = Get-Content -LiteralPath (Join-Path $Root 'launcher.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$names = @($cfg.ProcessNames)
$exclude = @($cfg.ExcludePathContains)
$contains = [string]$cfg.ProcessPathContains
Add-Type -AssemblyName System.Windows.Forms

function Get-Desktop { [QianwenBoot.N]::Desktop($names, $contains, $exclude) }
function Find-App([int]$AppPid = 0, [bool]$SkipMin = $true) { [QianwenBoot.N]::FindApp($AppPid, $names, $contains, $exclude, $SkipMin) }

# 等待千问窗口出现且客户区尺寸连续 1.0s 不变（跳过启动瞬间的默认尺寸），
# 返回稳定窗口句柄；超时或收到停止信号返回 Zero。用于冷启动"先满屏后缩窗"的消除。
function Wait-Client([double]$Timeout, [System.Threading.EventWaitHandle]$Stop = $null) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $last = [IntPtr]::Zero; $lb = $null; $since = 0.0
    while ($sw.Elapsed.TotalSeconds -lt $Timeout) {
        if ($null -ne $Stop -and $Stop.WaitOne(0)) { return [IntPtr]::Zero }
        $c = Find-App 0 $true
        $ok = $false
        if ($c -ne [IntPtr]::Zero -and [QianwenBoot.N]::Responsive($c)) {
            $b = [QianwenBoot.N]::ClientBounds($c)
            if ($null -ne $b -and ($b.R - $b.L) -gt 0 -and ($b.Bo - $b.T) -gt 0) {
                if ($c -eq $last -and $null -ne $lb -and $b.L -eq $lb.L -and $b.T -eq $lb.T -and $b.R -eq $lb.R -and $b.Bo -eq $lb.Bo) {
                    if (($sw.Elapsed.TotalSeconds - $since) -ge 1.0) { return $c }
                    $ok = $true
                } else { $last = $c; $lb = $b; $since = $sw.Elapsed.TotalSeconds; $ok = $true }
            }
        }
        if (-not $ok) { $last = [IntPtr]::Zero; $lb = $null }
        Start-Sleep -Milliseconds 120
    }
    return [IntPtr]::Zero
}

function Stop-WatcherSignal {
    $ev = $null
    if ([System.Threading.EventWaitHandle]::TryOpenExisting('Local\QianwenBoot.Watch.Stop', [ref]$ev)) {
        try { $ev.Set() } finally { $ev.Dispose() }
    }
}
function Test-WatcherRunning {
    $ev = $null
    if ([System.Threading.EventWaitHandle]::TryOpenExisting('Local\QianwenBoot.Watch.Stop', [ref]$ev)) {
        try { return -not $ev.WaitOne(0) } finally { $ev.Dispose() }
    }
    return $false
}

function Activate-Client {
    try {
        if ($cfg.AppLaunch -like 'shell:AppsFolder*') {
            Start-Process -FilePath 'explorer.exe' -ArgumentList $cfg.AppLaunch | Out-Null
        } else {
            $si = New-Object System.Diagnostics.ProcessStartInfo($cfg.AppLaunch)
            if ($cfg.AppArguments) { $si.Arguments = [string]$cfg.AppArguments }
            $si.UseShellExecute = $true
            [System.Diagnostics.Process]::Start($si) | Out-Null
        }
    } catch { Write-Log 'launcher.log' ('activate-failed: ' + $_.Exception.Message) }
}

# 记录上次可见主窗口的 Win32 最大化状态。缺失记录与明确的普通窗口要区分。
function Read-ClientZoomed {
    try {
        $p = Join-Path $Root '.integration\client-state.json'
        if (Test-Path -LiteralPath $p) {
            $o = Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($o.source -eq 'IsZoomed' -and $o.zoomed -is [bool]) { return $o.zoomed }
            # 旧记录可能只是几何铺满，不能独立作为恢复依据。
            if ($o.zoomed -eq $true -and $o.ts) {
                $age = ((Get-Date) - [datetime]::ParseExact([string]$o.ts, 'yyyy-MM-dd HH:mm:ss', $null)).TotalHours
                if ($age -ge 0 -and $age -le 6) { return $true }
            }
        }
    } catch {}
    return $null
}
function Write-ClientZoomed([bool]$z) {
    try {
        $dir = Join-Path $Root '.integration'
        if (!(Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        @{ source = 'IsZoomed'; zoomed = $z; ts = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $dir 'client-state.json') -Encoding UTF8
    } catch { Write-Log 'watcher.log' ('state-write-failed: ' + $_.Exception.Message) }
}
function Test-BoundsMatch($rect, $area) {
    return ([Math]::Abs($rect.L - $area.Left) -le 2) -and ([Math]::Abs($rect.T - $area.Top) -le 2) -and
           ([Math]::Abs($rect.R - $area.Right) -le 2) -and ([Math]::Abs($rect.Bo - $area.Bottom) -le 2)
}
# 只对冷启动稳定后的主窗口执行一次。普通窗口、无边框全屏和用户手动还原均不强制最大化。
function Restore-ClientMaximized([IntPtr]$h, $previous) {
    if ($script:PreviewMode -or $h -eq [IntPtr]::Zero -or $previous -eq $false -or -not [QianwenBoot.N]::IsChatWindow($h) -or
        -not [QianwenBoot.N]::IsWindowVisible($h) -or [QianwenBoot.N]::IsIconic($h) -or [QianwenBoot.N]::Zoomed($h)) { return }
    # WS_THICKFRAME + WS_MAXIMIZEBOX，且左右仍有普通窗口的可缩放边框。
    if (([QianwenBoot.N]::GetWindowLong($h, -16) -band 0x50000) -ne 0x50000) { return }
    $r = [QianwenBoot.N]::WinRect($h)
    $b = [QianwenBoot.N]::ClientBounds($h)
    if ($b.R -le $b.L -or $b.Bo -le $b.T -or $b.L -le $r.L -or $b.R -ge $r.R) { return }
    $screen = [System.Windows.Forms.Screen]::FromHandle($h)
    foreach ($area in @($screen.WorkingArea, $screen.Bounds)) {
        if (-not (Test-BoundsMatch $r $area)) { continue }
        # 没有历史记录时仅认千问 DPI 取整后向右、下溢出的形态，如 1921×1081。
        if ($null -eq $previous -and ($r.R -le $area.Right -or $r.Bo -le $area.Bottom)) { continue }
        [QianwenBoot.N]::Maximize($h)
        Write-Log 'launcher.log' ('cold-start-maximize hwnd=' + $h + ' zoomed=' + [QianwenBoot.N]::Zoomed($h))
        return
    }
}
# 画面铺满只决定播放器尺寸，不能代替千问的 IsZoomed。
function Test-ClientFull([IntPtr]$h) {
    if ($h -eq [IntPtr]::Zero) { return $false }
    if ([QianwenBoot.N]::Zoomed($h)) { return $true }
    $screen = [System.Windows.Forms.Screen]::FromHandle($h)
    $b = [QianwenBoot.N]::ClientBounds($h)
    return (Test-BoundsMatch $b $screen.Bounds) -or (Test-BoundsMatch $b $screen.WorkingArea)
}

# ---------- 播放窗口（WPF） ----------
function New-Player([IntPtr]$Attached) {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, System.Drawing
    $previous = Read-ClientZoomed
    Restore-ClientMaximized $Attached $previous
    $w = New-Object System.Windows.Window
    $w.Title = [string]$cfg.DisplayName
    $w.WindowStyle = 'None'; $w.ResizeMode = 'NoResize'; $w.ShowInTaskbar = $false
    $w.AllowsTransparency = $false; $w.Topmost = $true
    $w.ShowActivated = $script:PreviewMode
    $w.Background = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromRgb(255, 255, 255))
    $w.WindowStartupLocation = 'Manual'
    $grid = New-Object System.Windows.Controls.Grid
    $grid.ClipToBounds = $true
    $grid.Background = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromRgb(255, 255, 255))
    $media = New-Object System.Windows.Controls.MediaElement
    $media.LoadedBehavior = 'Manual'; $media.UnloadedBehavior = 'Manual'
    $media.Stretch = 'Uniform'; $media.ScrubbingEnabled = $true
    $media.Volume = [Math]::Max(0, [Math]::Min(1, [double]$cfg.Volume))
    # 氛围底层：同一解码器输出经 VisualBrush 放大铺满（UniformToFill）+ 高斯模糊，
    # 留边区域呈现视频边缘颜色的模糊延伸，随画面内容连续过渡；两路天然同步。
    $ambient = New-Object System.Windows.Shapes.Rectangle
    $ambBrush = New-Object System.Windows.Media.VisualBrush($media)
    $ambBrush.Stretch = 'UniformToFill'
    $ambient.Fill = $ambBrush
    $ambBlur = New-Object System.Windows.Media.Effects.BlurEffect
    $ambBlur.Radius = 60
    $ambBlur.KernelType = 'Gaussian'
    $ambient.Effect = $ambBlur
    $ambient.Margin = New-Object System.Windows.Thickness(-80)
    $ambient.Opacity = 0.9
    $grid.Children.Add($ambient) | Out-Null
    $grid.Children.Add($media) | Out-Null
    $status = New-Object System.Windows.Controls.TextBlock
    $status.HorizontalAlignment = 'Center'; $status.VerticalAlignment = 'Bottom'
    $status.Margin = New-Object System.Windows.Thickness(34, 20, 34, 36)
    $status.FontSize = 16; $status.Visibility = 'Collapsed'
    $status.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromRgb(245, 246, 250))
    $statusBg = New-Object System.Windows.Controls.Border
    $statusBg.HorizontalAlignment = 'Center'; $statusBg.VerticalAlignment = 'Bottom'
    $statusBg.Margin = New-Object System.Windows.Thickness(20, 20, 20, 30)
    $statusBg.Padding = New-Object System.Windows.Thickness(14, 6, 14, 6)
    $statusBg.CornerRadius = New-Object System.Windows.CornerRadius(14)
    $statusBg.Background = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(130, 18, 20, 28))
    $statusBg.Visibility = 'Collapsed'
    $grid.Children.Add($statusBg) | Out-Null
    $grid.Children.Add($status) | Out-Null
    $skip = New-Object System.Windows.Controls.Border
    $skip.HorizontalAlignment = 'Right'; $skip.VerticalAlignment = 'Top'
    $skip.Margin = New-Object System.Windows.Thickness(0, 16, 16, 0)
    $skip.Padding = New-Object System.Windows.Thickness(16, 7, 16, 7)
    $skip.CornerRadius = New-Object System.Windows.CornerRadius(17)
    $skip.Background = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(120, 18, 20, 28))
    $skip.BorderBrush = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(90, 255, 255, 255))
    $skip.BorderThickness = New-Object System.Windows.Thickness(1)
    $skip.Cursor = [System.Windows.Input.Cursors]::Hand
    $skip.Opacity = 0.65
    $skipText = New-Object System.Windows.Controls.TextBlock
    $skipText.Text = '跳过 Esc'; $skipText.FontSize = 13
    $skipText.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromRgb(245, 246, 250))
    $skip.Child = $skipText
    $grid.Children.Add($skip) | Out-Null
    $w.Content = $grid

    $script:st = @{
        Closing = $false; Fading = $false; Opened = $false; Holding = $false; Ready = $false
        Target = $Attached; Attached = $Attached; Stable = [IntPtr]::Zero; StableSince = 0.0; LastProbe = -1.0
        Bounds = $null; Wall = [System.Diagnostics.Stopwatch]::StartNew(); LastTop = -1.0; FgLogged = $false
        LastRectLog = -1.0; LastRescue = -10.0; FullLock = $false
        FullSince = -1.0; NonFullSince = -1.0
    }
    $script:playerWindow = $w
    $script:playerMedia = $media
    $script:playerTimer = $null
    $script:skipBorder = $skip
    $script:statusText = $status
    $script:statusBg = $statusBg

    $script:handoff = {
        param($reason)
        if ($script:st.Closing) { return }
        $script:st.Closing = $true
        if ($script:playerTimer) { $script:playerTimer.Stop() }
        $app = $script:st.Target
        if ($app -eq [IntPtr]::Zero) { $app = Find-App 0 $false }
        if ($app -ne [IntPtr]::Zero -and (-not [QianwenBoot.N]::IsWindowVisible($app) -or [QianwenBoot.N]::IsIconic($app))) { $app = [IntPtr]::Zero }
        if ($app -ne [IntPtr]::Zero) {
            $zoomed = [QianwenBoot.N]::Zoomed($app)
            if (-not $script:PreviewMode -and [QianwenBoot.N]::IsChatWindow($app)) { Write-ClientZoomed $zoomed }
            $script:playerWindow.Close()
            if ([QianwenBoot.N]::GetForegroundWindow() -ne $app) { [QianwenBoot.N]::SetForegroundWindow($app) | Out-Null }
            Write-Log 'launcher.log' ('handed-off reason=' + $reason + ' zoomed=' + $zoomed)
        } else {
            $script:playerWindow.Close()
            Write-Log 'launcher.log' ('closed-without-window reason=' + $reason)
            if (-not $script:PreviewMode -and $reason -ne 'client-gone') { Activate-Client }
        }
    }
    $script:startFade = {
        param($seconds, $reason)
        if ($script:st.Closing -or $script:st.Fading) { return }
        $script:st.Fading = $true
        if ($script:playerTimer) { $script:playerTimer.Stop() }
        $script:playerMedia.Pause()
        Write-Log 'launcher.log' ('fade-start reason=' + $reason)
        $fade = New-Object System.Windows.Media.Animation.DoubleAnimation(1, 0, (New-Object System.Windows.Duration ([TimeSpan]::FromSeconds([Math]::Max(0.05, $seconds)))))
        $ease = New-Object System.Windows.Media.Animation.QuadraticEase
        $ease.EasingMode = 'EaseIn'
        $fade.EasingFunction = $ease
        $script:st.FadeReason = $reason
        $fade.Add_Completed({ & $script:handoff $script:st.FadeReason })
        $script:playerWindow.BeginAnimation([System.Windows.Window]::OpacityProperty, $fade)
    }

    $skip.Add_MouseLeftButtonUp({ param($s, $e) $e.Handled = $true; & $script:startFade ([double]$cfg.SkipFadeSeconds) 'skipped' })
    $skip.Add_MouseEnter({ $script:skipBorder.Opacity = 1 })
    $skip.Add_MouseLeave({ $script:skipBorder.Opacity = 0.65 })
    $w.Add_PreviewKeyDown({ param($s, $e) if ($e.Key -eq [System.Windows.Input.Key]::Escape) { $e.Handled = $true; & $script:startFade ([double]$cfg.SkipFadeSeconds) 'skipped' } })
    $w.Add_PreviewMouseLeftButtonDown({ param($s, $e) if (-not $e.Handled) { $e.Handled = $true; & $script:startFade ([double]$cfg.SkipFadeSeconds) 'skipped' } })

    $w.Add_SourceInitialized({
        $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($script:playerWindow)).Handle
        $src = [System.Windows.Interop.HwndSource]::FromHwnd($hwnd)
        $src.AddHook([System.Windows.Interop.HwndSourceHook]{
            param($hwnd, $msg, $wParam, $lParam, [ref]$handled)
            if ($msg -eq 0x0021 -and -not $script:PreviewMode) { # WM_MOUSEACTIVATE: 点击跳过也不夺焦点
                $handled.Value = $true
                return [IntPtr]3  # MA_NOACTIVATE
            }
            # WINDOWPOS（x64）：hwnd 0 / hwndInsertAfter 8 / x 16 / y 20 / cx 24 / cy 28 / flags 32
            if ($msg -eq 0x0046 -and -not $script:st.Closing -and $lParam -ne [IntPtr]::Zero -and $script:st.Bounds) {
                $flags = [System.Runtime.InteropServices.Marshal]::ReadInt32($lParam, 32)
                if (($flags -band 0x80) -eq 0) {   # 非 SWP_HIDEWINDOW 才锁边界，避免窗口无法隐藏
                    $b = $script:st.Bounds
                    [System.Runtime.InteropServices.Marshal]::WriteInt32($lParam, 16, $b.L)
                    [System.Runtime.InteropServices.Marshal]::WriteInt32($lParam, 20, $b.T)
                    [System.Runtime.InteropServices.Marshal]::WriteInt32($lParam, 24, $b.R - $b.L)
                    [System.Runtime.InteropServices.Marshal]::WriteInt32($lParam, 28, $b.Bo - $b.T)
                    [System.Runtime.InteropServices.Marshal]::WriteInt32($lParam, 32, ($flags -band -bnot 3))
                    $handled.Value = $true
                }
            }
            return [IntPtr]::Zero
        })
        $b = $script:st.Bounds
        [QianwenBoot.N]::SetWindowPos($hwnd, [IntPtr](-1), $b.L, $b.T, $b.R - $b.L, $b.Bo - $b.T, 0x10) | Out-Null
    })

    $w.Add_Loaded({
        if ($script:st.Target -eq [IntPtr]::Zero -and -not $script:PreviewMode) { Activate-Client }
        $videoPath = [System.IO.Path]::GetFullPath((Join-Path $Root ([string]$cfg.Video)))
        $script:playerMedia.Source = New-Object System.Uri($videoPath)
        $script:playerMedia.Play()
        $script:playerTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:playerTimer.Interval = [TimeSpan]::FromMilliseconds(16)
        $script:playerTimer.Add_Tick({
            if ($script:st.Closing -or $script:st.Fading) { return }
            $t = $script:st.Target
            if ($t -ne [IntPtr]::Zero -and (-not [QianwenBoot.N]::IsWindowVisible($t) -or [QianwenBoot.N]::IsIconic($t))) { Write-Log 'launcher.log' ('client-gone hwnd=' + $t + ' visible=' + [QianwenBoot.N]::IsWindowVisible($t) + ' iconic=' + [QianwenBoot.N]::IsIconic($t)); & $script:handoff 'client-gone'; return }
            if ([QianwenBoot.N]::ClientEscape($t)) { & $script:startFade ([double]$cfg.SkipFadeSeconds) 'skipped'; return }
            $now = $script:st.Wall.Elapsed.TotalSeconds
            $ph = (New-Object System.Windows.Interop.WindowInteropHelper($script:playerWindow)).Handle
            if ($now - $script:st.LastTop -ge 0.3) {
                $script:st.LastTop = $now
                [QianwenBoot.N]::KeepTopZ($ph)
                if (-not $script:st.FgLogged) {
                    $script:st.FgLogged = $true
                    $fg = [QianwenBoot.N]::GetForegroundWindow()
                    $fp = [uint32]0; [QianwenBoot.N]::GetWindowThreadProcessId($fg, [ref]$fp) | Out-Null
                    Write-Log 'launcher.log' ('zorder player=' + $ph + ' foreground=' + $fg + ' fg-pid=' + $fp + ' bounds=' + $script:st.Bounds.L + ',' + $script:st.Bounds.T + ',' + $script:st.Bounds.R + ',' + $script:st.Bounds.Bo)
                }
            }
            if ($now - $script:st.LastRectLog -ge 1.0) {
                $script:st.LastRectLog = $now
                $wr = [QianwenBoot.N]::WinRect($ph)
                $vis = [QianwenBoot.N]::IsWindowVisible($ph)
                $clk = [QianwenBoot.N]::Cloaked($ph)
                Write-Log 'launcher.log' ('rect=' + $wr.L + ',' + $wr.T + ',' + $wr.R + ',' + $wr.Bo + ' visible=' + $vis + ' cloaked=' + $clk + ' opacity=' + [Math]::Round($script:playerWindow.Opacity, 2))
                # 离屏自愈：真实矩形与目标偏差过大或不可见时，强制拉回并显示
                $bb = $script:st.Bounds
                $off = ($wr.L -ne $bb.L -or $wr.T -ne $bb.T -or ($wr.R - $wr.L) -ne ($bb.R - $bb.L) -or ($wr.Bo - $wr.T) -ne ($bb.Bo - $bb.T))
                if (($off -or -not $vis -or $clk) -and ($now - $script:st.LastRescue) -ge 2.0) {
                    $script:st.LastRescue = $now
                    [QianwenBoot.N]::SetWindowPos($ph, [IntPtr](-1), $bb.L, $bb.T, $bb.R - $bb.L, $bb.Bo - $bb.T, 0x50) | Out-Null
                    Write-Log 'launcher.log' ('rescue-applied target=' + $bb.L + ',' + $bb.T + ',' + $bb.R + ',' + $bb.Bo)
                }
            }
            if ($now - $script:st.LastProbe -ge 0.25) {
                $script:st.LastProbe = $now
                $cand = if ($script:PreviewMode) { Find-App 0 $true } elseif ($script:st.Attached -ne [IntPtr]::Zero) { $script:st.Attached } else { Find-App 0 $true }
                if ($cand -eq [IntPtr]::Zero -or -not [QianwenBoot.N]::Responsive($cand)) {
                    $script:st.Ready = $false; $script:st.Stable = [IntPtr]::Zero
                } else {
                    if ($cand -ne $script:st.Stable) { $script:st.Stable = $cand; $script:st.StableSince = $now; $script:st.Ready = $false }
                    else { $script:st.Ready = ($now - $script:st.StableSince) -ge 0.6 }
                    $script:st.Target = $cand
                }
            }
            # 全屏锁定跟随客户端"稳定"状态：连续 1s 全屏才升级锁定；锁定后客户端连续 1s 非全屏则释放回跟随。
            # 不再依据记忆或起播瞬态强行全屏，客户端是小窗口就按小窗口播。
            if ($script:st.Target -ne [IntPtr]::Zero) {
                if (Test-ClientFull $script:st.Target) {
                    $script:st.NonFullSince = -1.0
                    if ($script:st.FullSince -lt 0) { $script:st.FullSince = $now }
                    if ($cfg.FollowClientWindow -and -not $script:st.FullLock -and ($now - $script:st.FullSince) -ge 1.0) {
                        $sc = [System.Windows.Forms.Screen]::FromHandle($script:st.Target)
                        $script:st.FullLock = $true
                        $script:st.Bounds = [QianwenBoot.N]::FullScreen($sc.Bounds.Left, $sc.Bounds.Top, $sc.Bounds.Right, $sc.Bounds.Bottom)
                        $h2 = (New-Object System.Windows.Interop.WindowInteropHelper($script:playerWindow)).Handle
                        [QianwenBoot.N]::SetWindowPos($h2, [IntPtr](-1), $script:st.Bounds.L, $script:st.Bounds.T, $script:st.Bounds.R - $script:st.Bounds.L, $script:st.Bounds.Bo - $script:st.Bounds.T, 0x14) | Out-Null
                        Write-Log 'launcher.log' 'fulllock-upgrade'
                    }
                } else {
                    $script:st.FullSince = -1.0
                    if ($script:st.FullLock) {
                        if ($script:st.NonFullSince -lt 0) { $script:st.NonFullSince = $now }
                        elseif (($now - $script:st.NonFullSince) -ge 1.0) {
                            $script:st.FullLock = $false; $script:st.NonFullSince = -1.0
                            Write-Log 'launcher.log' 'fulllock-release'
                        }
                    }
                }
            }
            if ($cfg.FollowClientWindow -and -not $script:st.FullLock -and $script:st.Target -ne [IntPtr]::Zero) {
                $nb = [QianwenBoot.N]::ClientBounds($script:st.Target)
                $ob = $script:st.Bounds
                if ($null -ne $nb -and ($nb.R - $nb.L) -gt 0 -and ($nb.Bo - $nb.T) -gt 0 -and ($nb.L -ne $ob.L -or $nb.T -ne $ob.T -or $nb.R -ne $ob.R -or $nb.Bo -ne $ob.Bo)) {
                    Write-Log 'launcher.log' ('follow-change from=' + $ob.L + ',' + $ob.T + ',' + $ob.R + ',' + $ob.Bo + ' to=' + $nb.L + ',' + $nb.T + ',' + $nb.R + ',' + $nb.Bo)
                    $script:st.Bounds = $nb
                    $h = (New-Object System.Windows.Interop.WindowInteropHelper($script:playerWindow)).Handle
                    [QianwenBoot.N]::SetWindowPos($h, [IntPtr](-1), $nb.L, $nb.T, $nb.R - $nb.L, $nb.Bo - $nb.T, 0x14) | Out-Null
                }
            }
            if ($script:st.Wall.Elapsed.TotalSeconds -gt ([double]$cfg.MaxWaitSeconds + 20)) { & $script:handoff 'timeout'; return }
            if (-not $script:st.Opened) {
                if ($script:st.Wall.Elapsed.TotalSeconds -gt 12) { & $script:handoff 'media-timeout' }
                return
            }
            $pos = $script:playerMedia.Position.TotalSeconds
            if (-not $script:st.Ready -and $pos -ge [double]$cfg.HoldAt) {
                if (-not $script:st.Holding) {
                    $script:playerMedia.Pause()
                    $script:playerMedia.Position = [TimeSpan]::FromSeconds([double]$cfg.HoldAt)
                    $script:st.Holding = $true
                    Write-Log 'launcher.log' 'waiting-for-window'
                }
                $script:statusText.Text = '千问正在启动…  Esc 跳过'
                $script:statusBg.Visibility = 'Visible'
                $script:statusText.Visibility = 'Visible'
                return
            }
            if ($script:st.Holding -and $script:st.Ready) {
                $script:st.Holding = $false
                $script:statusBg.Visibility = 'Collapsed'
                $script:statusText.Visibility = 'Collapsed'
                $script:playerMedia.Play()
                Write-Log 'launcher.log' 'window-available'
            }
        })
        $script:playerTimer.Start()
        Write-Log 'launcher.log' ('started player attached=' + ($Attached -ne [IntPtr]::Zero))
    })
    $media.Add_MediaOpened({
        $script:st.Opened = $true
        Write-Log 'launcher.log' 'media-opened'
        $h = (New-Object System.Windows.Interop.WindowInteropHelper($script:playerWindow)).Handle
        [QianwenBoot.N]::KeepTopZ($h) | Out-Null
    })
    $media.Add_MediaFailed({ param($s, $e) Write-Log 'launcher.log' ('media-failed: ' + $e.ErrorException.Message); & $script:handoff 'media-failed' })
    $media.Add_MediaEnded({ & $script:startFade ([double]$cfg.EndFadeSeconds) 'ended' })
    $w.Add_Closed({ if ($script:playerTimer) { $script:playerTimer.Stop() }; $script:playerMedia.Stop(); [System.Windows.Threading.Dispatcher]::ExitAllFrames() })

    # 初始位置：千问客户区；未出现时按工作区等比居中
    $target = $Attached
    if ($target -eq [IntPtr]::Zero) { $target = Find-App 0 $true }
    $script:st.Target = $target
    $screen = if ($target -ne [IntPtr]::Zero) { [System.Windows.Forms.Screen]::FromHandle($target) } else { [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position) }
    $wa = $screen.WorkingArea
    $init = $null
    if ($target -ne [IntPtr]::Zero) { $init = [QianwenBoot.N]::ClientBounds($target) }
    if ($null -eq $init -or ($init.R - $init.L) -le 0 -or ($init.Bo - $init.T) -le 0) {
        # 工作区等比居中兜底
        $init = [QianwenBoot.N]::Centered($wa.Left, $wa.Top, $wa.Width, $wa.Height, [int]$cfg.PlayerWidth, [int]$cfg.PlayerHeight)
    }
    $script:st.Bounds = $init
    if ($target -ne [IntPtr]::Zero) {
        $script:st.Attached = $target; $script:st.Stable = $target; $script:st.StableSince = 0.0
        if ($cfg.FollowClientWindow -and [QianwenBoot.N]::Zoomed($target)) {
            $script:st.FullLock = $true
            $script:st.Bounds = [QianwenBoot.N]::FullScreen($screen.Bounds.Left, $screen.Bounds.Top, $screen.Bounds.Right, $screen.Bounds.Bottom)
        }
    }
    $cwr = if ($target -ne [IntPtr]::Zero) { [QianwenBoot.N]::WinRect($target) } else { $null }
    Write-Log 'launcher.log' ('init-attached=' + $target + ' zoomed=' + ($target -ne [IntPtr]::Zero -and [QianwenBoot.N]::Zoomed($target)) + ' fullish=' + (Test-ClientFull $target) + ' fulllock=' + $script:st.FullLock + ' clientwin=' + $(if ($null -ne $cwr) { '' + $cwr.L + ',' + $cwr.T + ',' + $cwr.R + ',' + $cwr.Bo } else { 'none' }) + ' memory=' + $previous)
    return $w
}

# ---------- 冷启动判定 ----------
function Test-NewProcess($prev, $cur) {
    if ($cur.Count -eq 0) { return $false }
    foreach ($k in $cur.Keys) {
        if ($prev.ContainsKey($k) -and $prev[$k] -eq $cur[$k]) { return $false }
    }
    return $true
}

# ---------- 模式分发 ----------
if ($MyInvocation.InvocationName -eq '.') { return } # 供窗口回归测试加载函数，不启动千问
if ($SelfTest) {
    $checks = @()
    $a = @{ 41 = [long]100 }
    $b = @{ 41 = [long]100; 42 = [long]110 }
    $c = @{ 42 = [long]110 }
    $d = @{ 41 = [long]200 }
    $checks += (-not (Test-NewProcess $a $a))          # 启动时已运行：不播
    $checks += (-not (Test-NewProcess $b $c))          # 渲染进程更替：不播
    $checks += (-not (Test-NewProcess $a $b))          # 运行中新增渲染进程：不播
    $checks += (Test-NewProcess $c $a)                 # 冷启动：播
    $checks += (Test-NewProcess $a $d)                 # 快速重启复用PID：播
    $checks += (Test-NewProcess @{} $a)                # 从无到有：播
    $checks += (-not (Test-NewProcess @{} @{}))        # 无进程：不播
    $ok = -not ($checks -contains $false)
    $qa = Join-Path $Root 'qa'
    if (!(Test-Path -LiteralPath $qa)) { New-Item -ItemType Directory -Path $qa -Force | Out-Null }
    @{ ok = $ok; checks = $checks; host = 'powershell-' + $PSVersionTable.PSVersion.ToString(); nativeUiTested = $false } |
        ConvertTo-Json | Set-Content -LiteralPath (Join-Path $qa 'self-test-ps.json') -Encoding UTF8
    if ($ok) { exit 0 } else { exit 1 }
}
if ($StopWatching) { Stop-WatcherSignal; exit 0 }

$script:playerMutex = $null
function Acquire-Player {
    $created = $false
    $script:playerMutex = New-Object System.Threading.Mutex($false, 'Local\QianwenBoot.Player', [ref]$created)
    if (-not $script:playerMutex.WaitOne(0)) { $script:playerMutex.Dispose(); $script:playerMutex = $null; return $false }
    return $true
}
function Test-PlayerRunning {
    $mutex = $null
    if (-not [System.Threading.Mutex]::TryOpenExisting('Local\QianwenBoot.Player', [ref]$mutex)) { return $false }
    $mutex.Dispose()
    return $true
}

if ($Preview) {
    $script:PreviewMode = $true
    if (-not (Acquire-Player)) { exit 0 }
    try {
        $player = New-Player ([IntPtr]::Zero)
        $player.Show() | Out-Null
        [System.Windows.Threading.Dispatcher]::Run()
    } catch { Write-Log 'launcher.log' ('preview-failed: ' + $_.Exception.ToString()) }
    finally { if ($script:playerMutex) { $script:playerMutex.ReleaseMutex(); $script:playerMutex.Dispose() } }
    exit 0
}

if ($Watch) {
    $first = $false
    $stop = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::ManualReset, 'Local\QianwenBoot.Watch.Stop', [ref]$first)
    if (-not $first) { exit 0 }
    try {
        $prev = Get-Desktop
        $lastZoomed = $null
        $script:goneLogged = $false
        $script:healDone = $false
        Write-Log 'watcher.log' ('watcher-started existing-desktop-processes=' + $prev.Count)
        while (-not $stop.WaitOne(650)) {
          try {
            $cur = Get-Desktop
            if ($cur.Count -eq 0) {
                if (-not $script:goneLogged -and $prev.Count -gt 0) { $script:goneLogged = $true; Write-Log 'watcher.log' 'qianwen-processes-gone' }
                $prev = $cur; continue
            }
            $script:goneLogged = $false
            # 先识别冷启动。快捷方式在启动千问之前就已持有播放互斥体，
            # 不能用新窗口的临时状态覆盖上次退出前的记录，也不能重复播放。
            $allNew = Test-NewProcess $prev $cur
            $prev = $cur
            if ($allNew) {
                $lastZoomed = $null
                Write-Log 'watcher.log' 'cold-start-detected'
                if (Test-PlayerRunning) { continue }
                $w = Wait-Client 8 $stop
                $re = Get-Desktop
                if (Test-NewProcess $prev $re) { continue }  # 等待期间再次重启，下轮重新识别
                $prev = $re
                if ($w -eq [IntPtr]::Zero) { continue }
                $wp = [uint32]0
                [QianwenBoot.N]::GetWindowThreadProcessId($w, [ref]$wp) | Out-Null
                $wpId = [int]$wp
                if (-not $re.ContainsKey($wpId) -or $re[$wpId] -ne [QianwenBoot.N]::ProcCreated($wpId)) { continue }
                if (-not (Acquire-Player)) { continue }
                try {
                    $player = New-Player $w
                    $player.Show() | Out-Null
                    Write-Log 'watcher.log' ('cold-start client=' + $wpId + ' in-process player')
                    [System.Windows.Threading.Dispatcher]::Run()
                } catch { Write-Log 'watcher.log' ('player-show-failed: ' + $_.Exception.Message) }
                finally { $script:playerMutex.ReleaseMutex(); $script:playerMutex.Dispose(); $script:playerMutex = $null }
                continue
            }
            $aw = Find-App 0 $true
            if ($aw -ne [IntPtr]::Zero -and [QianwenBoot.N]::IsChatWindow($aw) -and -not (Test-PlayerRunning)) {
                $z = [QianwenBoot.N]::Zoomed($aw)
                if ($null -eq $lastZoomed -or $z -ne $lastZoomed) {
                    $lastZoomed = $z
                    Write-ClientZoomed $z
                    Write-Log 'watcher.log' ('client-zoomed=' + $z + ' hwnd=' + $aw)
                }
                # 自愈：入口快捷方式被千问更新/清理还原成官方目标时，重新接管并补装登录监听，
                # 保证下次冷启动仍走启动器；本次已由官方入口拉起的冷启动由动画检测兜底。
                if (-not $script:healDone) {
                    $script:healDone = $true
                    try {
                        & (Join-Path $Root 'scripts\integrate-entrypoints2.ps1') -Action Install | Out-Null
                        & (Join-Path $Root 'scripts\install-watcher2.ps1') -Action Install | Out-Null
                        Write-Log 'watcher.log' 'entrypoints-self-heal'
                    } catch { Write-Log 'watcher.log' ('self-heal-failed: ' + $_.Exception.Message) }
                }
            }
          } catch { Write-Log 'watcher.log' ('watcher-loop-error: ' + $_.Exception.Message) }
        }
        Write-Log 'watcher.log' 'watcher-stopped'
    } catch { Write-Log 'watcher.log' ('watcher-crashed: ' + $_.Exception.Message) } finally { $stop.Dispose() }
    exit 0
}

# 默认模式：热启动直接唤起；冷启动本进程播放
try {
    if ((Get-Desktop).Count -ne 0) { Activate-Client; exit 0 }
    $videoPath = [System.IO.Path]::GetFullPath((Join-Path $Root ([string]$cfg.Video)))
    if (!(Test-Path -LiteralPath $videoPath)) { Write-Log 'launcher.log' 'video-missing fallback-to-client'; Activate-Client; exit 0 }
    if (-not (Acquire-Player)) { Activate-Client; exit 0 }
    try {
        # 冷启动：先拉起客户端，等其窗口出现且尺寸稳定后再按客户区起播，
        # 避免旧版"工作区居中兜底≈满屏 → 窗口出现后缩窗"的闪变。
        Activate-Client
        $cw = Wait-Client ([double]$cfg.MaxWaitSeconds)
        if ($cw -eq [IntPtr]::Zero) { Write-Log 'launcher.log' 'client-window-timeout skip-animation'; exit 0 }
        $player = New-Player $cw
        $player.Show() | Out-Null
        [System.Windows.Threading.Dispatcher]::Run()
    } catch {
        Write-Log 'launcher.log' ('player-failed: ' + $_.Exception.ToString())
        Activate-Client
    } finally { if ($script:playerMutex) { $script:playerMutex.ReleaseMutex(); $script:playerMutex.Dispose() } }
    exit 0
} catch {
    Write-Log 'launcher.log' ('fatal: ' + $_.Exception.Message)
    Activate-Client
    exit 0
}
