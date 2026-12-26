# RazAV1 - setup and updates [portable pack, SVT-AV1 builds, VapourSynth]
# Dot-sourced by av1_helper.ps1, which holds the script parameters every part reads.

# ---------------------------------------------------------------------------------------------
# v6: portable pack builder and SVT-AV1 updates [moved here from the shared part in 1.2.0]
# ---------------------------------------------------------------------------------------------
# Starts a program in its own visible window and keeps this window responsive until it ends
function Run-AndWait([string]$file, [string]$argLine, [string]$cwd) {
    if ($cwd -eq '') { $cwd = $env:TEMP }
    if ($argLine -eq '') { $p = Start-Process -FilePath $file -WorkingDirectory $cwd -PassThru }
    else { $p = Start-Process -FilePath $file -ArgumentList $argLine -WorkingDirectory $cwd -PassThru }
    while (-not $p.HasExited) { Pump-Ui; Start-Sleep -Milliseconds 200 }
    $p.WaitForExit()
    return $p.ExitCode
}

function Get-PackStatus([string]$dir) {
    $b = Get-Bundle $dir
    $parts = @()
    $bin = @()
    if ($b.Ffmpeg -ne '') { $bin += 'ffmpeg' }
    if ($b.Ffprobe -ne '') { $bin += 'ffprobe' }
    if ($b.Svt -ne '') {
        $v = Get-SvtVersion $b.Svt
        if ($v -ne '') { $bin += ('SVT-AV1 ' + $v) } else { $bin += 'SVT-AV1' }
    }
    if ($bin.Count -gt 0) { $parts += ('bin: ' + ($bin -join ', ')) } else { $parts += 'bin: empty' }
    $parts += ('tables: {0} grain tables' -f $b.TableCount)
    if ($b.Vspipe -ne '') { $parts += 'vs: portable VapourSynth' } else { $parts += 'vs: not built' }
    return ($parts -join '   |   ')
}

function Copy-TreeFiles([string]$src, [string]$dst, [string]$filter) {
    $n = 0
    $root = (Resolve-Path -LiteralPath $src).Path.TrimEnd('\')
    foreach ($f in @(Get-ChildItem -LiteralPath $root -Recurse -Filter $filter -File -ErrorAction SilentlyContinue)) {
        $rel = $f.FullName.Substring($root.Length).TrimStart('\')
        $to = Join-Path $dst $rel
        $toDir = Split-Path -Parent $to
        if (-not (Test-Path -LiteralPath $toDir)) { New-Item -ItemType Directory -Force -Path $toDir | Out-Null }
        if (-not (Test-Path -LiteralPath $to)) { Copy-Item -LiteralPath $f.FullName -Destination $to; $n++ }
    }
    return $n
}


# Gathers everything this PC already uses into bin, tables and vs next to the program.
# Afterwards the whole folder can be zipped and run on another PC with nothing to install.
function Build-PortablePack {
    $here = $G.Here
    $raw = Get-Config $here
    $log = New-Object System.Collections.Generic.List[string]
    $b = Get-Bundle $here
    New-Item -ItemType Directory -Force -Path $b.Bin | Out-Null

    # 1. ffmpeg and ffprobe [plus their dlls when it is a shared build]
    foreach ($t in @('ffmpeg', 'ffprobe')) {
        $dst = Join-Path $b.Bin ($t + '.exe')
        if (Test-Path -LiteralPath $dst) { $log.Add(('{0}: already in bin' -f $t)); continue }
        $c = Get-Command $t -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -eq $c) { $log.Add(('{0}: not found, copy {0}.exe into bin yourself' -f $t)); continue }
        Copy-Item -LiteralPath $c.Source -Destination $dst
        foreach ($d in @(Get-ChildItem -LiteralPath (Split-Path -Parent $c.Source) -Filter '*.dll' -ErrorAction SilentlyContinue)) {
            $dd = Join-Path $b.Bin $d.Name
            if (-not (Test-Path -LiteralPath $dd)) { Copy-Item -LiteralPath $d.FullName -Destination $dd }
        }
        $log.Add(('{0}: copied from {1}' -f $t, $c.Source))
    }

    # 2. SVT-AV1 [exe and the dlls next to it]
    $svtDst = Join-Path $b.Bin 'SvtAv1EncApp.exe'
    if (Test-Path -LiteralPath $svtDst) { $log.Add('SVT-AV1: already in bin') }
    elseif (Test-Path -LiteralPath $raw['SVT_EXE']) {
        Copy-Item -LiteralPath $raw['SVT_EXE'] -Destination $svtDst
        foreach ($d in @(Get-ChildItem -LiteralPath (Split-Path -Parent $raw['SVT_EXE']) -Filter '*.dll' -ErrorAction SilentlyContinue)) {
            Copy-Item -LiteralPath $d.FullName -Destination (Join-Path $b.Bin $d.Name) -Force
        }
        $log.Add('SVT-AV1: copied from ' + $raw['SVT_EXE'])
    }
    else { $log.Add('SVT-AV1: not found at ' + $raw['SVT_EXE'] + ', copy SvtAv1EncApp.exe into bin yourself') }

    # 3. grain tables
    New-Item -ItemType Directory -Force -Path $b.Tables | Out-Null
    if ($b.TableCount -gt 0) { $log.Add(('tables: already {0} in tables' -f $b.TableCount)) }
    elseif (Test-Path -LiteralPath $raw['DIR_TABLES']) {
        $n = Copy-TreeFiles $raw['DIR_TABLES'] $b.Tables '*.tbl'
        $log.Add(('tables: copied {0} grain tables from {1}' -f $n, $raw['DIR_TABLES']))
    }
    else { $log.Add('tables: put your .tbl files into the tables folder') }

    # 4. portable VapourSynth, assembled by setup.cmd [see Setup and updates]
    if ($b.Vspipe -eq '') {
        try { Install-VapourSynth; $log.Add('vs: portable VapourSynth ready') }
        catch { $log.Add('vs: ' + $_.Exception.Message) }
    }
    else { $log.Add('vs: already there') }
    return ($log -join "`n")
}

# ---- SVT-AV1 ----
function Get-SvtVersion([string]$exe) {
    if ($exe -eq '' -or -not (Test-Path -LiteralPath $exe)) { return '' }
    try {
        $r = Invoke-Native $exe @('--version')
        $m = [regex]::Match(($r.Out + ' ' + $r.Err), 'v?(\d+\.\d+\.\d+)')
        if ($m.Success) { return $m.Groups[1].Value }
    }
    catch { }
    return ''
}


function Test-Newer([string]$a, [string]$b) {
    try { return ([version]$b -gt [version]$a) } catch { return $false }
}

# The app's own version. Test builds carry a suffix [1.1.0-rc1]: 1.1.0 counts as newer than 1.1.0-rc1.
function Test-AppNewer([string]$a, [string]$b) {
    try {
        $ma = [regex]::Match($a, '^(\d+\.\d+\.\d+)(-\S+)?')
        $mb = [regex]::Match($b, '^(\d+\.\d+\.\d+)(-\S+)?')
        if (-not $ma.Success -or -not $mb.Success) { return $false }
        $va = [version]$ma.Groups[1].Value; $vb = [version]$mb.Groups[1].Value
        if ($vb -gt $va) { return $true }
        if ($vb -eq $va -and $ma.Groups[2].Success -and -not $mb.Groups[2].Success) { return $true }
        return $false
    }
    catch { return $false }
}

# A two second encode through the given SVT-AV1 build: proves the exe and its dlls work before it is used
function Test-SvtExe([string]$exe) {
    $ff = Get-Tool 'ffmpeg'
    $out = Join-Path $env:TEMP ('svt_test_' + $PID + '.ivf')
    Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
    $cmd = '"' + $ff + '" -v error -f lavfi -i testsrc2=s=640x360:d=2 -pix_fmt yuv420p10le -strict -1 -f yuv4mpegpipe - | "' + $exe + '" -i stdin --preset 12 --crf 40 -b "' + $out + '"'
    $p = Start-Process -FilePath $env:ComSpec -ArgumentList ('/c "' + $cmd + '"') -WindowStyle Hidden -PassThru
    while (-not $p.HasExited) { Pump-Ui; Start-Sleep -Milliseconds 100 }
    $p.WaitForExit()
    $ok = ($p.ExitCode -eq 0) -and (Test-Path -LiteralPath $out) -and ((Get-Item -LiteralPath $out).Length -gt 0)
    Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
    return $ok
}

function Install-SvtBuild {
    $d = New-Object Microsoft.Win32.OpenFileDialog
    $d.Title = 'Pick the new SvtAv1EncApp.exe, or a zip that contains it'
    $d.Filter = 'SVT-AV1 build|SvtAv1EncApp*.exe;*.zip'
    if ($d.ShowDialog() -ne $true) { return 'Nothing installed.' }
    $exe = $d.FileName
    if ($exe -match '\.zip$') {
        $tmp = New-WorkDir 'svtzip'
        Expand-Zip $exe (Join-Path $tmp 'x')
        $found = @(Get-ChildItem -LiteralPath (Join-Path $tmp 'x') -Recurse -Filter 'SvtAv1EncApp.exe' | Select-Object -First 1)
        if ($found.Count -eq 0) { return 'The zip has no SvtAv1EncApp.exe inside.' }
        $exe = $found[0].FullName
    }
    try { $v = Install-SvtExe $exe 'installed by hand' }
    catch { return $_.Exception.Message }
    return ('SVT-AV1 ' + $v + ' installed in bin and tested. The previous one is kept for Roll back.')
}

function Restore-SvtBackup { return (Restore-Backup 'svt') }

# ---------------------------------------------------------------------------------------------
# v6.1: setup and updates. Everything goes into bin, vs [and tables, by hand] next to the program.
#   ffmpeg      BtbN automatic Windows builds on GitHub [newest release branch, GPL, static]
#   VapourSynth assembled by setup.cmd: VapourSynth portable [+ Python embeddable], KNLMeansCL, L-SMASH Works
#   SVT-AV1     compiled here from the official source [GitHub, GitLab as fallback] [Visual Studio Build Tools via winget; Clang on VS 2022 and newer]
# Every new piece is tested before it replaces the old one, and the old one is kept for rollback.
# ---------------------------------------------------------------------------------------------
function Write-LogFile([string]$name, [string]$m) {
    try {
        $dir = Join-Path $G.Here 'logs'
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
        [System.IO.File]::AppendAllText((Join-Path $dir $name), ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $m + "`r`n"))
    }
    catch { }
}

function Setup-Log([string]$m) {
    Write-LogFile 'setup.log' $m
    if ($null -ne $G.U_tbLog) {
        $G.U_tbLog.AppendText((Get-Date -Format 'HH:mm:ss') + '  ' + $m + "`r`n")
        $G.U_tbLog.ScrollToEnd()
    }
    Pump-Ui
}


# Downloads without freezing the window, showing megabytes as they arrive

$BgSource = @'
using System;
using System.IO;
using System.Threading.Tasks;
public static class Av1Bg
{
    public static Task Unzip(string zip, string dest)
    {
        return Task.Run(() => System.IO.Compression.ZipFile.ExtractToDirectory(zip, dest));
    }

    // Any crash on any thread leaves its reason in a file next to the program
    static string crashFile = "";
    public static void InstallCrashLog(string path)
    {
        crashFile = path;
        AppDomain.CurrentDomain.UnhandledException += (s, e) =>
        {
            try { File.AppendAllText(crashFile, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  CRASH  " + e.ExceptionObject.ToString() + Environment.NewLine); } catch { }
        };
    }
}
'@

# v7: runs the engine with its output captured for the window. Standard input is NOT redirected: the engine
# shares the window's hidden console, so choice and timeout keep working. Lines ending in a lone CR are
# progress updates [SVT-AV1, ffmpeg -stats] and come out as "P" items, the rest as "L" items.
$ProcSource = @'
using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Threading;
public class Av1Proc
{
    public Process P;
    public ConcurrentQueue<string> Q = new ConcurrentQueue<string>();
    StreamWriter log;
    readonly object logLock = new object();
    int open = 0;

    public static Av1Proc Start(string file, string args, string logPath)
    {
        Av1Proc r = new Av1Proc();
        ProcessStartInfo psi = new ProcessStartInfo(file, args);
        psi.UseShellExecute = false;
        psi.RedirectStandardOutput = true;
        psi.RedirectStandardError = true;
        psi.RedirectStandardInput = false;
        psi.CreateNoWindow = false;
        psi.StandardOutputEncoding = new UTF8Encoding(false);
        psi.StandardErrorEncoding = new UTF8Encoding(false);
        if (logPath != null && logPath.Length > 0)
        {
            try { r.log = new StreamWriter(logPath, true, new UTF8Encoding(false)); r.log.AutoFlush = true; } catch { r.log = null; }
        }
        r.P = Process.Start(psi);
        r.open = 2;
        r.Pump(r.P.StandardOutput.BaseStream);
        r.Pump(r.P.StandardError.BaseStream);
        return r;
    }

    public bool Done { get { try { return P.HasExited && open <= 0; } catch { return true; } } }
    public bool Exited { get { try { return P.HasExited; } catch { return true; } } }
    public int Code { get { try { return P.ExitCode; } catch { return -1; } } }

    void Emit(string kind, string text)
    {
        Q.Enqueue(kind + text);
        if (kind == "L" && log != null)
        {
            lock (logLock) { try { log.WriteLine(DateTime.Now.ToString("HH:mm:ss") + "  " + text); } catch { } }
        }
    }

    void Pump(Stream s)
    {
        Thread th = new Thread(() =>
        {
            Decoder dec = new UTF8Encoding(false).GetDecoder();
            byte[] buf = new byte[8192];
            char[] cb = new char[8192 + 8];
            StringBuilder cur = new StringBuilder();
            bool cr = false;
            int esc = 0;
            string lastP = "";
            DateTime lastPartial = DateTime.MinValue;
            try
            {
                while (true)
                {
                    int n = s.Read(buf, 0, buf.Length);
                    if (n <= 0) { break; }
                    int m = dec.GetChars(buf, 0, n, cb, 0);
                    for (int i = 0; i < m; i++)
                    {
                        char c = cb[i];
                        // colour codes [ESC [ ... letter], as SVT-AV1 4.x prints them, are dropped
                        if (esc == 1) { esc = (c == '[') ? 2 : 0; continue; }
                        if (esc == 2) { if (c >= '@' && c <= '~') { esc = 0; } continue; }
                        if (c == '\x1b') { esc = 1; continue; }
                        if (c == '\n')
                        {
                            Emit("L", cur.ToString());
                            cur.Clear();
                            cr = false;
                            lastP = "";
                        }
                        else if (c == '\r')
                        {
                            cr = true;
                        }
                        else
                        {
                            if (cr)
                            {
                                // a lone CR: the text before it was a progress line that is now overwritten
                                string t = cur.ToString();
                                if (t.Length > 0 && t != lastP) { Emit("P", t); lastP = t; }
                                cur.Clear();
                                cr = false;
                            }
                            if (c == '\f' || c == '\b' || c == '\a') { continue; }
                            cur.Append(c);
                        }
                    }
                    // Progress lines [and prompts without a line end] show up without waiting for the next character
                    if (cur.Length > 0 && (cr || (DateTime.Now - lastPartial).TotalMilliseconds > 500))
                    {
                        string t = cur.ToString();
                        if (t != lastP) { Emit("P", t); lastP = t; lastPartial = DateTime.Now; }
                    }
                }
                if (cur.Length > 0) { Emit("L", cur.ToString()); }
            }
            catch { }
            Interlocked.Decrement(ref open);
        });
        th.IsBackground = true;
        th.Start();
    }

    // Stops the engine and everything it started [ffmpeg, vspipe, SVT-AV1, the audio worker]
    public void Kill()
    {
        try
        {
            ProcessStartInfo k = new ProcessStartInfo("taskkill.exe", "/T /F /PID " + P.Id);
            k.UseShellExecute = false;
            k.CreateNoWindow = true;
            Process.Start(k).WaitForExit(15000);
        }
        catch { }
        try { if (!P.HasExited) { P.Kill(); } } catch { }
    }

    public void CloseLog()
    {
        lock (logLock) { try { if (log != null) { log.Dispose(); log = null; } } catch { } }
    }
}
'@

function Ensure-Proc {
    Add-CachedType 'Av1Proc' $ProcSource
}

function Ensure-Bg {
    if (-not ('Av1Bg' -as [type])) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        Add-CachedType 'Av1Bg' $BgSource @('System.IO.Compression', 'System.IO.Compression.FileSystem')
    }
}


function Set-ConfigValue([string]$key, [string]$value) {
    $raw = Get-Config $G.Here
    $raw[$key] = $value
    Save-Config $G.Here $raw
}

function New-WorkDir([string]$name) {
    $d = Join-Path $env:TEMP ('av1me_' + $name + '_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    return $d
}

# Moves the current files into bin\backup\<what>_<version>_<time> so Roll back can bring them back
function Backup-Files([string]$what, [string]$version, [string[]]$files) {
    $have = @($files | Where-Object { Test-Path -LiteralPath $_ })
    if ($have.Count -eq 0) { return }
    if ($version -eq '') { $version = 'unknown' }
    $bk = Join-Path $G.Here ('bin\backup\' + $what + '_' + ($version -replace '[^\w\.\-]', '_') + '_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
    New-Item -ItemType Directory -Force -Path $bk | Out-Null
    foreach ($f in $have) { Copy-Item -LiteralPath $f -Destination $bk -Force }
}

# ---- ffmpeg ----


# ---- VapourSynth ----



# ---- SVT-AV1: build tools, source, Clang build ----
# ---------------------------------------------------------------------------------------------
# v6.1.3: version lookups read small JSON files through curl.exe; downloads happen in setup.cmd.
function Get-WebJson([string]$url) {
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    if (-not (Test-Path -LiteralPath $curl)) { throw 'curl.exe is missing [Windows 10 1803 or newer has it].' }
    $r = Invoke-Native $curl @('-sL', '--max-time', '60', '-A', 'RazAV1', $url)
    if ($r.Code -ne 0 -or $r.Out.Trim() -eq '') { throw ('Could not read ' + $url) }
    return ($r.Out | ConvertFrom-Json)
}



# Uses a matching file that is already in Downloads, or opens the link in the browser and waits for it

# Unpacks with tar.exe, which is built into Windows, into a fresh folder. Falls back to .NET for zips.
function Expand-Zip([string]$zip, [string]$dest) {
    if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    if ($null -ne $G -and $null -ne $G.U_txtBusy) { $G.U_txtBusy.Text = (T 'Unpacking') + ' ' + [System.IO.Path]::GetFileName($zip) + ' ...' }
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    if (Test-Path -LiteralPath $tar) {
        $p = Start-Process -FilePath $tar -ArgumentList ('-xf "' + $zip + '" -C "' + $dest + '"') -WindowStyle Hidden -PassThru
        while (-not $p.HasExited) { Pump-Ui; Start-Sleep -Milliseconds 100 }
        $p.WaitForExit()
        if ($p.ExitCode -eq 0 -and @(Get-ChildItem -LiteralPath $dest -Force).Count -gt 0) { return }
    }
    if ($zip -notmatch '\.(zip|whl)$') { throw ('Could not unpack ' + [System.IO.Path]::GetFileName($zip) + '. Unpack it with Explorer or 7-Zip into a folder next to it, then try again.') }
    Ensure-Bg
    Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue
    $task = [Av1Bg]::Unzip($zip, $dest)
    while (-not $task.IsCompleted) { Pump-Ui; Start-Sleep -Milliseconds 100 }
    if ($task.IsFaulted) { throw ('Unpacking failed: ' + $task.Exception.InnerException.Message) }
}

# ---- version lookups ----
function Get-LatestSvt {
    # SVT-AV1 moved its home back to GitHub in November 2026 (4.3.1 and newer are only there);
    # the old GitLab project is archived at 4.3.0 and is only asked when GitHub cannot be reached.
    try {
        $rel = Get-WebJson 'https://api.github.com/repos/AOMediaCodec/SVT-AV1/releases/latest'
        $m = [regex]::Match([string]$rel.tag_name, '(\d+\.\d+\.\d+)')
        if ($m.Success) {
            $date = ''
            if ($rel.published_at) { $date = ([string]$rel.published_at).Substring(0, 10) }
            return (New-Object PSObject -Property @{ Version = $m.Groups[1].Value; Date = $date; Url = 'https://github.com/AOMediaCodec/SVT-AV1/releases' })
        }
    }
    catch { }
    $r = Get-WebJson 'https://gitlab.com/api/v4/projects/AOMediaCodec%2FSVT-AV1/releases?per_page=1'
    $rel = @($r)[0]
    $m = [regex]::Match([string]$rel.tag_name, '(\d+\.\d+\.\d+)')
    $date = ''
    if ($rel.released_at) { $date = ([string]$rel.released_at).Substring(0, 10) }
    return (New-Object PSObject -Property @{ Version = $m.Groups[1].Value; Date = $date; Url = 'https://gitlab.com/AOMediaCodec/SVT-AV1/-/releases' })
}

# Newest release tag of an encoder, from its GitHub tags. Returns Version and Tag.
function Get-LatestEncoder([string]$id) {
    $d = Get-EncoderDef $id
    if ($d.Id -eq 'mainline') {
        $r = Get-LatestSvt
        return (New-Object PSObject -Property @{ Version = $r.Version; Tag = ('v' + $r.Version); Url = $r.Url })
    }
    $tags = @(Get-WebJson ('https://api.github.com/repos/' + $d.Repo + '/tags?per_page=100'))
    $best = $null
    $bestV = $null
    foreach ($t in $tags) {
        $m = [regex]::Match([string]$t.name, $d.TagRx)
        if (-not $m.Success) { continue }
        $v = [version]$m.Groups[1].Value
        if ($null -eq $bestV -or $v -gt $bestV) { $bestV = $v; $best = [string]$t.name }
    }
    if ($null -eq $best) { throw ('No release tag found for ' + $d.Name + '.') }
    return (New-Object PSObject -Property @{ Version = $bestV.ToString(); Tag = $best; Url = ('https://github.com/' + $d.Repo) })
}

# The fork's own Windows build, used only if compiling it fails on this PC. Returns @(url, ext) or $null.
function Get-EncoderBinary([string]$id, [string]$tag) {
    try {
        if ($id -eq 'essential') {
            $rel = Get-WebJson ('https://api.github.com/repos/nekotrix/SVT-AV1-Essential/releases/tags/' + $tag)
            foreach ($a in @($rel.assets)) { if ([string]$a.name -match 'Windows_Generic\.zip$') { return @([string]$a.browser_download_url, 'zip') } }
        }
        elseif ($id -eq 'hdr') {
            $rel = Get-WebJson 'https://api.github.com/repos/juliobbv-p/svt-av1-hdr/releases/latest'
            foreach ($a in @($rel.assets)) { if ([string]$a.name -match '^Windows_x86-64_x86-64-v3.*\.tar\.xz$') { return @([string]$a.browser_download_url, 'tar.xz') } }
        }
    }
    catch { }
    return $null
}

function Get-EncoderExe([string]$id) {
    $d = Get-EncoderDef $id
    if ($d.Id -eq 'mainline') {
        $p = Join-Path $G.Here 'bin\SvtAv1EncApp.exe'
        if (Test-Path -LiteralPath $p) { return $p }
        if (Test-Path -LiteralPath ([string]$G.Cfg['SVT_EXE'])) { return [string]$G.Cfg['SVT_EXE'] }
        return ''
    }
    $p = Join-Path (Join-Path $G.Here $d.Dir) 'SvtAv1EncApp.exe'
    if (Test-Path -LiteralPath $p) { return $p }
    return ''
}

function Get-LatestFfmpeg {
    $r = Get-WebJson 'https://api.github.com/repos/BtbN/FFmpeg-Builds/releases/tags/latest'
    $best = $null
    $bestVer = [version]'0.0'
    foreach ($a in @($r.assets)) {
        if ([string]$a.name -match '^ffmpeg-n(\d+)\.(\d+)-latest-win64-gpl-\d+\.\d+\.zip$') {
            $v = [version]($Matches[1] + '.' + $Matches[2])
            if ($v -gt $bestVer) { $bestVer = $v; $best = $a }
        }
    }
    if ($null -eq $best) { $best = @($r.assets | Where-Object { $_.name -eq 'ffmpeg-master-latest-win64-gpl.zip' })[0] }
    if ($null -eq $best) { throw 'No Windows ffmpeg build found in the BtbN release list.' }
    return (New-Object PSObject -Property @{ Name = [string]$best.name; Url = [string]$best.browser_download_url; Version = ('n' + $bestVer.ToString()) })
}

function Get-LatestVs {
    $r = Get-WebJson 'https://api.github.com/repos/vapoursynth/vapoursynth/releases/latest'
    return (New-Object PSObject -Property @{ Tag = [string]$r.tag_name; Url = '' })
}

# ---- ffmpeg ----

# ---- VapourSynth, assembled from four browser downloads ----
#   Python embeddable [python.org] + VapourSynth portable [GitHub] + the vapoursynth wheel inside it,
#   unpacked into Lib\site-packages, + KNLMeansCL and L-SMASH Works dlls in the autoload plugin folder.



# ---- the install steps: setup.cmd does the downloading [curl.exe] and unpacking [tar.exe] in its own
#      window, so nothing in this window downloads and a stopped step can never take the window down ----
function Clean-Tag([string]$s) { return ($s -replace '[^\w\.\-]', '_') }

function Invoke-SetupCmd([string]$step) {
    $cmd = Join-Path $G.Here 'setup.cmd'
    if (-not (Test-Path -LiteralPath $cmd)) { throw 'setup.cmd is missing next to the program.' }
    $res = Join-Path $G.Here 'logs\setup_result.txt'
    Remove-Item -LiteralPath $res -Force -ErrorAction SilentlyContinue
    Setup-Log ('Running the ' + $step + ' step in its own window...')
    [void](Run-AndWait $env:ComSpec ('/c ""' + $cmd + '" ' + $step + '"') $G.Here)
    if (-not (Test-Path -LiteralPath $res)) { throw ('The ' + $step + ' setup window closed before it finished. If your antivirus reported something, send its message.') }
    $r = ([System.IO.File]::ReadAllText($res)).Trim()
    if ($r.StartsWith('OK|')) { return $r.Substring(3) }
    throw ($r -replace '^FAIL\|', '')
}

function Install-Ffmpeg {
    $name = 'ffmpeg-master-latest-win64-gpl.zip'
    $url = 'https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/' + $name
    try { $rel = Get-LatestFfmpeg; $url = $rel.Url; $name = $rel.Name }
    catch { Setup-Log ('ffmpeg: could not read the newest release branch, using the master build. ' + $_.Exception.Message) }
    $env:AV1_FF_URL = $url
    $env:AV1_FF_NAME = $name
    $env:AV1_FF_OLD = Clean-Tag ([string](Get-Config $G.Here)['FFMPEG_BUILD'])
    $m = Invoke-SetupCmd 'ffmpeg'
    Set-ConfigValue 'FFMPEG_BUILD' $name
    $bin = Join-Path $G.Here 'bin'
    if ($env:PATH -notlike ($bin + ';*')) { $env:PATH = $bin + ';' + $env:PATH }
    Setup-Log $m
}

# rc11: AI OCR [optional]: the newest llama.cpp Windows Vulkan build + GLM-OCR Q8 into the ai folder
function Get-LatestLlama {
    # the builds are marked as pre-releases; "latest" is a release without builds, so the newest few are read
    $list = Get-WebJson 'https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=8'
    foreach ($r in @($list)) {
        foreach ($a in @($r.assets)) {
            if ([string]$a.name -match '^llama-(b\d+)-bin-win-vulkan-x64\.zip$') { return (New-Object PSObject -Property @{ Name = [string]$a.name; Url = [string]$a.browser_download_url; Tag = $Matches[1] }) }
        }
    }
    throw 'No Windows Vulkan build found in the newest llama.cpp releases.'
}

function Install-AiOcr {
    Assert-FreeSpace $G.Here 3.0 'AI OCR'
    $rel = Get-LatestLlama
    $env:AV1_AI_URL = $rel.Url
    $env:AV1_AI_TAG = $rel.Tag
    $m = Invoke-SetupCmd 'ai'
    Set-ConfigValue 'AI_OCR_BUILD' $rel.Tag
    Setup-Log $m
}

# rc13: Tesseract OCR [optional third reader]: the newest official Windows build [github.com/tesseract-ocr]
# into tess, and the best models of the common subtitle languages into tess\best
function Get-LatestTess {
    $r = Get-WebJson 'https://api.github.com/repos/tesseract-ocr/tesseract/releases/latest'
    foreach ($a in @($r.assets)) {
        if ([string]$a.name -match '^tesseract-ocr-w64-setup-.*\.exe$') { return (New-Object PSObject -Property @{ Name = [string]$a.name; Url = [string]$a.browser_download_url; Tag = [string]$r.tag_name }) }
    }
    throw 'The newest Tesseract release has no Windows installer.'
}

function Install-Tess {
    Assert-FreeSpace $G.Here 1.0 'Tesseract'
    $rel = Get-LatestTess
    $env:AV1_TS_URL = $rel.Url
    $env:AV1_TS_TAG = $rel.Tag
    $env:AV1_TS_LANGS = 'eng ron fra deu spa ita por pol rus'
    $m = Invoke-SetupCmd 'tess'
    Set-ConfigValue 'TESS_BUILD' $rel.Tag
    Setup-Log $m
}

# rc13: the heavier AI [optional]: Qwen3-VL by Alibaba's Qwen team [Apache 2.0], 8B on a graphics card with
# 9 GB or more, 4B from 5 GB; llama.cpp too when it is not there yet
function Install-AiHeavy {
    $gb = Get-GpuMemGB
    if ($gb -lt 5) { throw ('The heavier AI needs a graphics card with 5 GB of memory or more; this PC has ' + $gb + ' GB.') }
    $sz = '4B'; $size = '3 GB'; if ($gb -ge 9) { $sz = '8B'; $size = '5.8 GB' }
    Assert-FreeSpace $G.Here 8.0 'Heavier AI'
    $env:AV1_HV_REPO = 'Qwen3-VL-' + $sz + '-Instruct-GGUF'
    $env:AV1_HV_FILE = 'Qwen3VL-' + $sz + '-Instruct-Q4_K_M.gguf'
    $env:AV1_HV_PROJ = 'mmproj-Qwen3VL-' + $sz + '-Instruct-Q8_0.gguf'
    $env:AV1_HV_NAME = 'Qwen3-VL ' + $sz + ' [' + $size + ']'
    $env:AV1_AI_URL = ''
    if (-not (Test-Path -LiteralPath (Join-Path $G.Here 'ai\llama\llama-server.exe'))) {
        $rel = Get-LatestLlama
        $env:AV1_AI_URL = $rel.Url; $env:AV1_AI_TAG = $rel.Tag
        Set-ConfigValue 'AI_OCR_BUILD' $rel.Tag
    }
    $m = Invoke-SetupCmd 'heavy'
    Set-ConfigValue 'AI_HEAVY' $sz
    Setup-Log $m
}

function Install-VapourSynth {
    $tag = 'R82'
    try { $tag = (Get-LatestVs).Tag } catch { Setup-Log ('VapourSynth: could not read the newest version, using R82. ' + $_.Exception.Message) }
    $env:AV1_VS_TAG = $tag
    $env:AV1_VS_URL = 'https://github.com/vapoursynth/vapoursynth/releases/download/' + $tag + '/VapourSynth64-Portable-' + $tag + '.zip'
    $env:AV1_PY_URL = 'https://www.python.org/ftp/python/3.12.10/python-3.12.10-embed-amd64.zip'
    $kn = Get-WebJson 'https://pypi.org/pypi/vapoursynth-knlmeanscl/json'
    $w = @($kn.urls | Where-Object { [string]$_.filename -like '*win_amd64.whl' })[0]
    if ($null -eq $w) { throw 'No Windows KNLMeansCL build was found on PyPI.' }
    $env:AV1_KN_URL = [string]$w.url
    $ls = Get-WebJson 'https://api.github.com/repos/HomeOfAviSynthPlusEvolution/L-SMASH-Works/releases/latest'
    $assets = @($ls.assets)
    $a = @($assets | Where-Object { [string]$_.name -match '\.zip$' -and [string]$_.name -notmatch '(?i)(x86|win32|arm)' })[0]
    if ($null -eq $a) { $a = @($assets | Where-Object { [string]$_.name -match '\.(zip|7z)$' })[0] }
    if ($null -eq $a) { throw 'No L-SMASH Works download was found on GitHub.' }
    $env:AV1_LS_URL = [string]$a.browser_download_url
    $env:AV1_LS_NAME = [string]$a.name
    # a .7z needs 7-Zip when the Windows tar cannot open it: install it once through winget
    if ($env:AV1_LS_NAME -match '\.7z$' -and -not (Test-Path -LiteralPath (Join-Path $env:ProgramFiles '7-Zip\7z.exe'))) {
        $wg = Get-Command winget -ErrorAction SilentlyContinue
        if ($null -ne $wg) {
            Setup-Log 'L-SMASH Works comes as .7z: installing 7-Zip with winget, in case Windows tar cannot open it.'
            [void](Run-AndWait $wg.Source 'install --id 7zip.7zip -e --accept-package-agreements --accept-source-agreements' '')
        }
    }
    $m = Invoke-SetupCmd 'vs'
    Set-ConfigValue 'VS_VERSION' $tag
    Setup-Log $m
    $vsb = Join-Path $G.Here 'vs\vspipe.bat'
    $s = Get-GpuSpeeds $vsb
    if ($s.Count -gt 0) {
        $best = $s[0]
        foreach ($x in $s) { if ($x[1] -gt $best[1]) { $best = $x } }
        Set-ConfigValue 'KNLM_DEVICE' ([string]$best[0])
        Setup-Log ('VapourSynth: fastest GPU for KNLMeansCL is device ' + $best[0] + ' [' + $best[1] + ' fps on the test].')
    }
}

function Build-Svt([string]$id = 'mainline', [bool]$officialBin = $false) {
    $d = Get-EncoderDef $id
    $rel = Get-LatestEncoder $d.Id
    $tag = $rel.Tag
    Assert-FreeSpace $G.Here 2 ('building ' + $d.Name)
    $env:AV1_SVT_FORCEBIN = ''
    if ($officialBin) {
        $bin0 = Get-EncoderBinary $d.Id $tag
        if ($null -eq $bin0) { throw ('No official Windows build of ' + $d.Name + ' was found on its release page.') }
        Setup-Log ($d.Name + ': installing its official Windows build [' + $tag + ']')
        $env:AV1_SVT_FORCEBIN = '1'
        $t = New-Object PSObject -Property @{ VsPath = ''; VsMajor = 0; Clang = $false; Cmake = ''; Nasm = '' }
    }
    else {
        Setup-Log ($d.Name + ': building ' + $tag + ' from github.com/' + $d.Repo)
        $t = Install-BuildTools
    }
    $gen = 'Visual Studio 17 2022'
    if ($t.VsMajor -eq 16) { $gen = 'Visual Studio 16 2019' }
    elseif ($t.VsMajor -ge 18) { $gen = 'Visual Studio 18 2026' }
    $env:AV1_SVT_TAG = $tag
    $env:AV1_GEN = $gen
    $env:AV1_VSPATH = $t.VsPath
    # Clang only matters for Visual Studio 2022 17.8 and newer [their MSVC miscompiles the AVX-512 code].
    # Visual Studio 2019 builds SVT-AV1 correctly with its own compiler.
    # Clang on Windows cannot compile SVT-AV1's AVX-512 code [4.3 and newer], so it is built without it:
    # AVX2 is used instead, the same path as on CPUs without AVX-512.
    $env:AV1_TOOLSET = ''
    $env:AV1_CMAKE_EXTRA = ''
    if ($officialBin) { }
    elseif ($t.VsMajor -ge 17) {
        if ($t.Clang) { $env:AV1_TOOLSET = ' -T ClangCL'; $env:AV1_CMAKE_EXTRA = '-DENABLE_AVX512=OFF'; Setup-Log ('Compiler: Clang [Visual Studio ' + $t.VsMajor + ', AVX-512 code off, AVX2 used]') }
        else { Setup-Log ('Compiler: MSVC [Visual Studio ' + $t.VsMajor + ', Clang is not installed; AVX-512 code paths may be slower or unsafe on some CPUs]') }
    }
    else { Setup-Log ('Compiler: MSVC from Visual Studio ' + $t.VsMajor + ' [not affected by the AVX-512 bug, Clang not needed]') }
    $env:AV1_NASM_FWD = ''
    $env:AV1_CMAKE = $t.Cmake
    $env:AV1_NASM = $t.Nasm
    $env:AV1_NASM_FWD = $t.Nasm.Replace('\', '/')
    $env:AV1_FFMPEG = Get-Tool 'ffmpeg'
    $dest = Join-Path $G.Here $d.Dir
    $env:AV1_SVT_REPO = $d.Repo
    $env:AV1_SVT_DEST = $dest
    $env:AV1_SVT_BK = $d.Bk
    $env:AV1_SVT_NAME = $d.Name
    $env:AV1_SVT_BINURL = ''
    $env:AV1_SVT_BINEXT = ''
    $bin = Get-EncoderBinary $d.Id $tag
    if ($null -ne $bin) { $env:AV1_SVT_BINURL = $bin[0]; $env:AV1_SVT_BINEXT = $bin[1] }
    $env:AV1_SVT_OLD = Clean-Tag (Get-SvtVersion (Join-Path $dest 'SvtAv1EncApp.exe'))
    $m = Invoke-SetupCmd 'svt'
    $v = Get-SvtVersion (Join-Path $dest 'SvtAv1EncApp.exe')
    $how = 'built here'
    if ($m -match 'official Windows build') { $how = 'official Windows build' }
    $feat = ''
    $fm = [regex]::Match($m, 'Dolby Vision/HDR10\+: (yes|no)')
    if ($fm.Success) { $feat = ', DV/HDR10+ ' + $fm.Groups[1].Value }
    Set-ConfigValue $d.Cfg ($v + ' ' + $how + ' ' + (Get-Date -Format 'yyyy-MM-dd') + $feat)
    Setup-Log $m
}

function Find-BuildTools {
    $o = New-Object PSObject -Property @{ VsPath = ''; VsMajor = 0; Clang = $false; Cmake = ''; Nasm = ''; Winget = '' }
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path -LiteralPath $vswhere) {
        $r = Invoke-Native $vswhere @('-latest', '-products', '*', '-requires', 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64', '-format', 'json')
        $j = $null
        try { $j = @($r.Out | ConvertFrom-Json) } catch { }
        if ($null -ne $j -and $j.Count -gt 0 -and $j[0].installationPath) {
            $o.VsPath = [string]$j[0].installationPath
            $o.VsMajor = [int]([string]$j[0].installationVersion).Split('.')[0]
            $r2 = Invoke-Native $vswhere @('-latest', '-products', '*', '-requires', 'Microsoft.VisualStudio.Component.VC.Llvm.ClangToolset', '-property', 'installationPath')
            $o.Clang = ($r2.Out.Trim() -ne '')
        }
    }
    foreach ($c in @((Get-Command cmake -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1), (Join-Path $env:ProgramFiles 'CMake\bin\cmake.exe'))) {
        if ($null -eq $c) { continue }
        $p = [string]$c
        if ($c -is [System.Management.Automation.CommandInfo]) { $p = $c.Source }
        if (Test-Path -LiteralPath $p) { $o.Cmake = $p; break }
    }
    foreach ($c in @((Get-Command nasm -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1), (Join-Path $env:ProgramFiles 'NASM\nasm.exe'), (Join-Path $env:LOCALAPPDATA 'bin\NASM\nasm.exe'))) {
        if ($null -eq $c) { continue }
        $p = [string]$c
        if ($c -is [System.Management.Automation.CommandInfo]) { $p = $c.Source }
        if (Test-Path -LiteralPath $p) { $o.Nasm = $p; break }
    }
    $w = Get-Command winget -ErrorAction SilentlyContinue
    if ($null -ne $w) { $o.Winget = $w.Source }
    return $o
}

function Get-ToolsText {
    $t = Find-BuildTools
    $parts = @()
    if ($t.VsPath -ne '') {
        if ($t.Clang) { $parts += ('C++ build tools [VS ' + $t.VsMajor + '] with Clang: yes') }
        elseif ($t.VsMajor -lt 17) { $parts += ('C++ build tools [VS ' + $t.VsMajor + ']: yes, Clang not needed') }
        else { $parts += ('C++ build tools [VS ' + $t.VsMajor + ']: yes, Clang missing') }
    }
    else { $parts += 'C++ build tools: no' }
    if ($t.Cmake -ne '') { $parts += 'CMake: yes' } else { $parts += 'CMake: no' }
    if ($t.Nasm -ne '') { $parts += 'NASM: yes' } else { $parts += 'NASM: no' }
    return ('Build tools - ' + ($parts -join ',  '))
}

# Stops with a plain message when a drive is too full for the next step
function Assert-FreeSpace([string]$path, [double]$needGB, [string]$what) {
    try {
        $root = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($path))
        $free = (New-Object System.IO.DriveInfo($root)).AvailableFreeSpace / 1GB
        if ($free -lt $needGB) { throw ('Not enough free space on ' + $root + ' for ' + $what + ': ' + [math]::Round($free, 1) + ' GB free, about ' + $needGB + ' GB needed.') }
    }
    catch [System.ArgumentException] { }
}

function Install-BuildTools {
    $t = Find-BuildTools
    $needClang = ($t.VsPath -eq '' -or $t.VsMajor -ge 17)
    if ($t.VsPath -ne '' -and ($t.Clang -or -not $needClang) -and $t.Cmake -ne '' -and $t.Nasm -ne '') { return $t }
    $missing = @()
    if ($t.VsPath -eq '') { $missing += "Microsoft C++ Build Tools [about 5 GB; the compiler only, this is not Visual Studio Code]" }
    elseif ($needClang -and -not $t.Clang) { $missing += 'Clang for your Visual Studio 2022 Build Tools [about 1 GB]' }
    if ($t.Cmake -eq '') { $missing += 'CMake [about 100 MB]' }
    if ($t.Nasm -eq '') { $missing += 'NASM [a few MB]' }
    if ($t.Winget -eq '') {
        $r = Show-Ask 'Build tools needed' ("SVT-AV1 is compiled on this PC from its official source. That needs:`n`n - " + ($missing -join "`n - ") + "`n`nThey are installed with winget, which is part of 'App Installer' from the Microsoft Store, and it is missing on this PC. Install App Installer, then press Build latest again.") @('Open Microsoft Store', 'Close')
        if ($r -eq 'Open Microsoft Store') { Start-Process 'ms-windows-store://pdp/?productid=9NBLGGH4NNS1' }
        throw 'winget [App Installer] is missing, so the build tools could not be installed.'
    }
    $r = Show-Ask 'Build tools needed' ("SVT-AV1 is compiled on this PC from its official source, so it is built exactly for your CPU. That needs, once:`n`n - " + ($missing -join "`n - ") + "`n`nThey come straight from Microsoft, Kitware and the NASM project through winget. Windows asks for permission once. Install them now?") @('Install', 'Not now')
    if ($r -ne 'Install') { throw 'Not installed: the build tools are needed to compile SVT-AV1. The forks can use their official Windows build instead.' }
    Assert-FreeSpace $env:SystemDrive 8 'the build tools'
    $agree = '--accept-package-agreements --accept-source-agreements'
    if ($t.Cmake -eq '') {
        Setup-Log 'Build tools: installing CMake with winget...'
        [void](Run-AndWait $t.Winget ('install --id Kitware.CMake -e ' + $agree) '')
    }
    if ($t.Nasm -eq '') {
        Setup-Log 'Build tools: installing NASM with winget...'
        [void](Run-AndWait $t.Winget ('install --id NASM.NASM -e ' + $agree) '')
    }
    $components = '--add Microsoft.VisualStudio.Workload.VCTools --add Microsoft.VisualStudio.Component.VC.Llvm.Clang --add Microsoft.VisualStudio.Component.VC.Llvm.ClangToolset --includeRecommended'
    if ($t.VsPath -eq '') {
        Setup-Log 'Build tools: installing Visual Studio Build Tools with C++ and Clang. This is a few GB; Windows will ask to allow it.'
        [void](Run-AndWait $t.Winget ('install --id Microsoft.VisualStudio.2022.BuildTools -e ' + $agree + ' --override "--wait --passive --norestart ' + $components + '"') '')
    }
    elseif ($needClang -and -not $t.Clang) {
        Setup-Log 'Build tools: adding Clang to your Visual Studio Build Tools. Windows will ask to allow it.'
        $setup = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\setup.exe'
        [void](Run-AndWait $setup ('modify --installPath "' + $t.VsPath + '" --passive --norestart ' + $components) '')
    }
    $t = Find-BuildTools
    if ($t.VsPath -eq '' -or $t.Cmake -eq '' -or $t.Nasm -eq '') { throw ('The build tools are not complete yet. ' + (Get-ToolsText) + '. If an installer asked for a restart, restart and try again.') }
    return $t
}

# Tests a new SvtAv1EncApp.exe, keeps the current one in bin\backup, then installs the new one
function Install-SvtExe([string]$exe, [string]$label) {
    $newVer = Get-SvtVersion $exe
    if (-not (Test-SvtExe $exe)) { throw ('SVT-AV1 ' + $newVer + ' failed the two second test encode, so nothing was changed.') }
    $bin = Join-Path $G.Here 'bin'
    New-Item -ItemType Directory -Force -Path $bin | Out-Null
    $cur = Join-Path $bin 'SvtAv1EncApp.exe'
    $old = @($cur) + @(Get-ChildItem -LiteralPath $bin -Filter 'SvtAv1Enc*.dll' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    Backup-Files 'svt' (Get-SvtVersion $cur) $old
    Copy-Item -LiteralPath $exe -Destination $cur -Force
    foreach ($f in @(Get-ChildItem -LiteralPath (Split-Path -Parent $exe) -Filter 'SvtAv1Enc*.dll' -ErrorAction SilentlyContinue)) { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $bin $f.Name) -Force }
    Set-ConfigValue 'SVT_BUILT' ($newVer + ' ' + $label)
    return $newVer
}


function Restore-Backup([string]$what, [string]$destDir = 'bin') {
    $root = Join-Path $G.Here 'bin\backup'
    # 'svt_*' does not match 'svt-essential_*' or 'svt-hdr_*', so every encoder only gets its own backups
    $bks = @(Get-ChildItem -LiteralPath $root -Directory -Filter ($what + '_*') -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    if ($bks.Count -eq 0) { return ('There is no earlier ' + $what + ' to go back to.') }
    $bin = Join-Path $G.Here $destDir
    New-Item -ItemType Directory -Force -Path $bin | Out-Null
    foreach ($f in @(Get-ChildItem -LiteralPath $bks[0].FullName -File)) { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $bin $f.Name) -Force }
    $name = $bks[0].Name
    Remove-Item -LiteralPath $bks[0].FullName -Recurse -Force
    return ('Restored ' + $name + '.')
}

# ---- status and update check ----
function Get-ComponentStatus {
    $raw = Get-Config $G.Here
    $b = Get-Bundle $G.Here
    $o = New-Object PSObject -Property @{ Ffmpeg = ''; Vs = ''; Svt = ''; Ess = ''; Hdr = ''; Tables = ''; Ai = ''; Tess = ''; Heavy = ''; Complete = $false }
    if (Test-TessReady) {
        $o.Tess = 'In tess: Tesseract ' + [string]$raw['TESS_BUILD']
        if ([string]$raw['OCR_TESS'] -eq 'off') { $o.Tess += ', turned off' } else { $o.Tess += ', used for subtitle OCR' }
    }
    else { $o.Tess = 'Not downloaded [optional]' }
    $hp = Get-AiHeavyPaths
    if ($hp.Model -ne '') {
        $o.Heavy = 'In ai: ' + $hp.Name
        if ([string]$raw['OCR_HEAVY'] -eq 'off') { $o.Heavy += ', turned off' } else { $o.Heavy += ', used for subtitle OCR' }
    }
    else { $o.Heavy = 'Not downloaded [optional]' }
    if (Test-AiOcrReady) {
        $o.Ai = 'In ai: GLM-OCR Q8 + llama.cpp ' + [string]$raw['AI_OCR_BUILD'] + ' [Vulkan]'
        if ([string]$raw['OCR_AI'] -eq 'off') { $o.Ai += ', turned off' } else { $o.Ai += ', used for subtitle OCR' }
    }
    else { $o.Ai = 'Not downloaded [optional]' }
    foreach ($id in @('essential', 'hdr')) {
        $d = Get-EncoderDef $id
        $exe = Join-Path (Join-Path $G.Here $d.Dir) 'SvtAv1EncApp.exe'
        $txt = 'Not built yet [optional]'
        if (Test-Path -LiteralPath $exe) { $txt = 'In ' + $d.Dir + ': ' + (Get-SvtVersion $exe) + '  [' + [string]$raw[$d.Cfg] + ']' }
        if ($id -eq 'essential') { $o.Ess = $txt } else { $o.Hdr = $txt }
    }
    if ($b.Ffmpeg -ne '') { $o.Ffmpeg = 'In bin: ' + [string]$raw['FFMPEG_BUILD'] } else { $o.Ffmpeg = 'Not in bin yet' }
    if ($b.Vspipe -ne '') { $o.Vs = 'In vs: VapourSynth ' + [string]$raw['VS_VERSION'] } else { $o.Vs = 'Not set up yet' }
    if ($b.Svt -ne '') { $o.Svt = 'In bin: ' + (Get-SvtVersion $b.Svt) + '  [' + [string]$raw['SVT_BUILT'] + ']' } else { $o.Svt = 'Not in bin yet' }
    $o.Tables = ('{0} grain tables in the tables folder; missing sizes are made during encodes' -f $b.TableCount)
    $o.Complete = ($b.Ffmpeg -ne '' -and $b.Vspipe -ne '' -and $b.Svt -ne '')
    return $o
}

function Get-Updates {
    $raw = Get-Config $G.Here
    $b = Get-Bundle $G.Here
    $list = New-Object System.Collections.Generic.List[string]
    try {
        if ($b.Ffmpeg -ne '') {
            $f = Get-LatestFfmpeg
            if ($f.Name -ne [string]$raw['FFMPEG_BUILD']) { $list.Add('ffmpeg ' + $f.Version) }
        }
    }
    catch { }
    try {
        if ($b.Vspipe -ne '') {
            $v = Get-LatestVs
            if ($v.Tag -ne '' -and $v.Tag -ne [string]$raw['VS_VERSION']) { $list.Add('VapourSynth ' + $v.Tag) }
        }
    }
    catch { }
    try {
        $cur = Get-SvtVersion $G.Cfg['SVT_EXE']
        $s = Get-LatestSvt
        if ($cur -ne '' -and (Test-Newer $cur $s.Version)) { $list.Add('SVT-AV1 ' + $s.Version) }
    }
    catch { }
    foreach ($id in @('essential', 'hdr')) {
        try {
            $d = Get-EncoderDef $id
            $exe = Join-Path (Join-Path $G.Here $d.Dir) 'SvtAv1EncApp.exe'
            if (-not (Test-Path -LiteralPath $exe)) { continue }
            $cur = Get-SvtVersion $exe
            $r = Get-LatestEncoder $id
            if ($cur -ne '' -and (Test-Newer $cur $r.Version)) { $list.Add($d.Name + ' ' + $r.Version) }
        }
        catch { }
    }
    return , $list
}

# ---- Setup and updates window ----
$SetupXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Setup and updates" Width="780" MinWidth="560" MinHeight="360" SizeToContent="Height" MaxHeight="960" WindowStartupLocation="CenterOwner"
        Background="#000000" Foreground="#D6DAE1" FontFamily="Segoe UI" FontSize="13" ResizeMode="CanResize">
  <Window.Resources>
{{RES}}
  </Window.Resources>
  <ScrollViewer VerticalScrollBarVisibility="Auto">
  <StackPanel Margin="20">
    <TextBlock Text="SETUP AND UPDATES" FontSize="18" FontWeight="Bold" Foreground="#5B9BF0"/>
    <TextBlock TextWrapping="Wrap" Foreground="#8A919C" Margin="0,4,0,0"
               Text="Downloads and sets up everything the encoder needs in the folders next to it, so this folder works on any PC. Each step runs in its own small window [curl and tar, built into Windows]. Only your grain tables go into the tables folder by hand. Every update is tested first and the previous version is kept."/>

    <TextBlock Style="{StaticResource Head}" Text="FFMPEG + FFPROBE  [BtbN builds on GitHub, newest release branch]"/>
    <DockPanel><Button x:Name="btnFf" DockPanel.Dock="Right" Content="Download / update" Margin="8,0,0,0"/><TextBlock x:Name="txtFf" VerticalAlignment="Center" TextWrapping="Wrap"/></DockPanel>

    <TextBlock Style="{StaticResource Head}" Text="VAPOURSYNTH + KNLMEANSCL + L-SMASH WORKS  [official portable release]"/>
    <DockPanel><Button x:Name="btnVsSet" DockPanel.Dock="Right" Content="Download / update" Margin="8,0,0,0"/><TextBlock x:Name="txtVsSet" VerticalAlignment="Center" TextWrapping="Wrap"/></DockPanel>

    <TextBlock Style="{StaticResource Head}" Text="SVT-AV1  [official encoder, compiled here from github.com/AOMediaCodec/SVT-AV1]"/>
    <DockPanel><Button x:Name="btnSvtBuild" DockPanel.Dock="Right" Content="Build latest" Margin="8,0,0,0"/><TextBlock x:Name="txtSvtSet" VerticalAlignment="Center" TextWrapping="Wrap"/></DockPanel>

    <TextBlock Style="{StaticResource Head}" Text="SVT-AV1-ESSENTIAL  [optional fork by nekotrix, compiled here]"/>
    <DockPanel><StackPanel DockPanel.Dock="Right" Orientation="Horizontal"><Button x:Name="btnEssBuild" Content="Build latest" Margin="8,0,0,0"/><Button x:Name="btnEssBin" Content="Official build" Margin="8,0,0,0" ToolTip="Install the fork's own Windows build instead of compiling it here [no build tools needed]."/><Button x:Name="btnBackEss" Content="Roll back" Margin="8,0,0,0"/></StackPanel><TextBlock x:Name="txtEssSet" VerticalAlignment="Center" TextWrapping="Wrap"/></DockPanel>

    <TextBlock Style="{StaticResource Head}" Text="SVT-AV1-HDR  [optional fork by juliobbv, compiled here]"/>
    <DockPanel><StackPanel DockPanel.Dock="Right" Orientation="Horizontal"><Button x:Name="btnHdrBuild" Content="Build latest" Margin="8,0,0,0"/><Button x:Name="btnHdrBin" Content="Official build" Margin="8,0,0,0" ToolTip="Install the fork's own Windows build instead of compiling it here [no build tools needed]."/><Button x:Name="btnBackHdr" Content="Roll back" Margin="8,0,0,0"/></StackPanel><TextBlock x:Name="txtHdrSet" VerticalAlignment="Center" TextWrapping="Wrap"/></DockPanel>
    <TextBlock Foreground="#8A919C" TextWrapping="Wrap" Margin="0,6,0,0" Text="The forks are compiled with the same tools as SVT-AV1; if that fails, their official Windows build is used instead. Official build skips compiling altogether. Builds compiled here have Dolby Vision / HDR10+ metadata support only if their extra libraries were found; the status line says which."/>
    <TextBlock x:Name="txtTools" Foreground="#8A919C" TextWrapping="Wrap" Margin="0,6,0,0"/>

    <TextBlock Style="{StaticResource Head}" Text="AI OCR  [optional: GLM-OCR by Z.ai + llama.cpp for the GPU, 1.4 GB, both MIT]"/>
    <DockPanel><StackPanel DockPanel.Dock="Right" Orientation="Horizontal"><CheckBox x:Name="chkAiUse" Content="Use it" VerticalAlignment="Center" Margin="8,0,0,0" ToolTip="Read every picture subtitle a second time with the AI and use its read where the check agrees."/><Button x:Name="btnAiGet" Content="Download / update" Margin="8,0,0,0"/></StackPanel><TextBlock x:Name="txtAiSet" VerticalAlignment="Center" TextWrapping="Wrap"/></DockPanel>
    <TextBlock Foreground="#8A919C" TextWrapping="Wrap" Margin="0,6,0,0" Text="For subtitle OCR. A small AI reads each subtitle a second time on the GPU [AMD, NVIDIA or Intel, through Vulkan]. Its text is used only when it fits ours and the picture: it can fix letters and fill in a word Windows OCR left out, but a line it changes too much keeps our read and is marked [?] in the log. Strongest in English; other languages are checked the same way."/>

    <TextBlock Style="{StaticResource Head}" Text="TESSERACT  [optional: a third OCR reader, Apache 2.0, about 150 MB]"/>
    <DockPanel><StackPanel DockPanel.Dock="Right" Orientation="Horizontal"><CheckBox x:Name="chkTessUse" Content="Use it" VerticalAlignment="Center" Margin="8,0,0,0" ToolTip="Read the subtitles in doubt a third time with Tesseract: a word changes where two readers agree against Windows OCR."/><Button x:Name="btnTessGet" Content="Download / update" Margin="8,0,0,0"/></StackPanel><TextBlock x:Name="txtTessSet" VerticalAlignment="Center" TextWrapping="Wrap"/></DockPanel>
    <TextBlock Foreground="#8A919C" TextWrapping="Wrap" Margin="0,6,0,0" Text="The official Windows build, with the best models for English, Romanian, French, German, Spanish, Italian, Portuguese, Polish and Russian. It reads only the subtitles in doubt [our read unsure, or the AI read other words], on the CPU. Windows may ask for permission once while it installs [unless 7-Zip is there to unpack it]."/>

    <TextBlock Style="{StaticResource Head}" Text="HEAVIER AI  [optional: Qwen3-VL by Qwen, Apache 2.0, 3 to 6 GB]"/>
    <DockPanel><StackPanel DockPanel.Dock="Right" Orientation="Horizontal"><CheckBox x:Name="chkHeavyUse" Content="Use it" VerticalAlignment="Center" Margin="8,0,0,0" ToolTip="Read the subtitles in doubt again with the heavier AI, in place of GLM-OCR's read for those lines."/><Button x:Name="btnHeavyGet" Content="Download / update" Margin="8,0,0,0"/></StackPanel><TextBlock x:Name="txtHeavySet" VerticalAlignment="Center" TextWrapping="Wrap"/></DockPanel>
    <TextBlock Foreground="#8A919C" TextWrapping="Wrap" Margin="0,6,0,0" Text="A bigger vision model that knows languages and their accents far better than GLM-OCR. It reads only the subtitles in doubt, after the main read, on the graphics card [8B with 9 GB of graphics memory or more, 4B from 5 GB; less is not enough]. Its read goes through the same check as the AI OCR."/>

    <TextBlock Style="{StaticResource Head}" Text="GRAIN TABLES  [by hand]"/>
    <DockPanel><Button x:Name="btnTablesOpen" DockPanel.Dock="Right" Content="Open tables folder" Margin="8,0,0,0"/><Button x:Name="btnTablesMake" DockPanel.Dock="Right" Content="Make grain tables" Margin="8,0,0,0" ToolTip="Every ISO step from 100 to 6400 for the common 1080p, 720p and 4K sizes [SDR, and HDR10/HLG for 4K]. Any other size is made automatically when an encode needs it."/><TextBlock x:Name="txtTablesSet" VerticalAlignment="Center" TextWrapping="Wrap"/></DockPanel>

    <WrapPanel Margin="0,20,0,0">
      <Button x:Name="btnAll" Style="{StaticResource AccentButton}" Content="Set up everything" Margin="0,0,8,8"/>
      <Button x:Name="btnCheckUpd" Content="Check for updates" Margin="0,0,8,8"/>
      <Button x:Name="btnBackFf" Content="Roll back ffmpeg" Margin="0,0,8,8"/>
      <Button x:Name="btnBackSvt" Content="Roll back SVT-AV1" Margin="0,0,8,8"/>
      <Button x:Name="btnCloseSet" Content="Close" Margin="0,0,8,8"/>
    </WrapPanel>
    <DockPanel Margin="0,4,0,0">
      <TextBlock x:Name="txtBusy" Foreground="#5B9BF0" TextWrapping="Wrap" VerticalAlignment="Center"/>
    </DockPanel>
    <TextBlock Style="{StaticResource Head}" Text="LOG"/>
    <TextBox x:Name="tbLog" Height="190" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" FontFamily="Consolas" FontSize="12"/>
  </StackPanel>
  </ScrollViewer>
</Window>
'@

function Refresh-SetupStatus {
    $s = Get-ComponentStatus
    $G.U_txtFf.Text = $s.Ffmpeg
    $G.U_txtVsSet.Text = $s.Vs
    $G.U_txtSvtSet.Text = $s.Svt
    $G.U_txtEssSet.Text = $s.Ess
    $G.U_txtHdrSet.Text = $s.Hdr
    $G.U_txtTablesSet.Text = $s.Tables
    $G.U_txtTools.Text = Get-ToolsText
    $G.U_txtAiSet.Text = $s.Ai
    $G.U_chkAiUse.IsEnabled = (Test-AiOcrReady)
    $G.U_chkAiUse.IsChecked = ([string](Get-Config $G.Here)['OCR_AI'] -ne 'off')
    $G.U_txtTessSet.Text = $s.Tess
    $G.U_chkTessUse.IsEnabled = (Test-TessReady)
    $G.U_chkTessUse.IsChecked = ([string](Get-Config $G.Here)['OCR_TESS'] -ne 'off')
    $G.U_txtHeavySet.Text = $s.Heavy
    $G.U_chkHeavyUse.IsEnabled = (Test-AiHeavyReady)
    $G.U_chkHeavyUse.IsChecked = ([string](Get-Config $G.Here)['OCR_HEAVY'] -ne 'off')
}

function Set-SetupBusy([bool]$on) {
    foreach ($n in @('btnFf', 'btnVsSet', 'btnSvtBuild', 'btnEssBuild', 'btnHdrBuild', 'btnEssBin', 'btnHdrBin', 'btnBackEss', 'btnBackHdr', 'btnAll', 'btnCheckUpd', 'btnBackFf', 'btnBackSvt', 'btnCloseSet', 'btnAiGet', 'btnTessGet', 'btnHeavyGet')) { $G['U_' + $n].IsEnabled = -not $on }
    if (-not $on) { $G.U_txtBusy.Text = '' }
}

# Runs one setup step with the buttons locked, logging any error instead of stopping the window
function Invoke-SetupStep([string]$name, [scriptblock]$step) {
    Set-SetupBusy $true
    $G.U_txtBusy.Text = $name + '...'
    $ok = $true
    try { & $step }
    catch {
        $ok = $false
        Setup-Log ('[ERROR] ' + $name + ': ' + $_.Exception.Message)
        Write-LogFile 'errors.log' ($name + ': ' + $_.Exception.ToString() + "`r`n" + $_.InvocationInfo.PositionMessage)
    }
    Refresh-SetupStatus
    Set-SetupBusy $false
    return $ok
}

function Show-Setup {
    $w = Load-Xaml $SetupXaml
    $w.Owner = $G.Win
    $G.UW = $w
    foreach ($n in @('btnFf', 'txtFf', 'btnVsSet', 'txtVsSet', 'btnSvtBuild', 'txtSvtSet', 'btnEssBuild', 'btnEssBin', 'btnBackEss', 'txtEssSet', 'btnHdrBuild', 'btnHdrBin', 'btnBackHdr', 'txtHdrSet', 'txtTools', 'btnTablesOpen', 'btnTablesMake', 'txtTablesSet', 'btnAll', 'btnCheckUpd', 'btnBackFf', 'btnBackSvt', 'btnCloseSet', 'txtBusy', 'tbLog', 'btnAiGet', 'chkAiUse', 'txtAiSet', 'btnTessGet', 'chkTessUse', 'txtTessSet', 'btnHeavyGet', 'chkHeavyUse', 'txtHeavySet')) { $G['U_' + $n] = $w.FindName($n) }
    Refresh-SetupStatus
    New-Item -ItemType Directory -Force -Path (Join-Path $G.Here 'tables') | Out-Null

    $G.U_btnFf.Add_Click({ [void](Invoke-SetupStep 'ffmpeg' { Install-Ffmpeg }) })
    $G.U_btnAiGet.Add_Click({ [void](Invoke-SetupStep 'AI OCR' { Install-AiOcr }) })
    $G.U_chkAiUse.Add_Click({
            $v = 'auto'; if (-not [bool]$G.U_chkAiUse.IsChecked) { $v = 'off' }
            Set-ConfigValue 'OCR_AI' $v
            Refresh-SetupStatus
        })
    $G.U_btnTessGet.Add_Click({ [void](Invoke-SetupStep 'Tesseract' { Install-Tess }) })
    $G.U_chkTessUse.Add_Click({
            $v = 'auto'; if (-not [bool]$G.U_chkTessUse.IsChecked) { $v = 'off' }
            Set-ConfigValue 'OCR_TESS' $v
            Refresh-SetupStatus
        })
    $G.U_btnHeavyGet.Add_Click({ [void](Invoke-SetupStep 'Heavier AI' { Install-AiHeavy }) })
    $G.U_chkHeavyUse.Add_Click({
            $v = 'auto'; if (-not [bool]$G.U_chkHeavyUse.IsChecked) { $v = 'off' }
            Set-ConfigValue 'OCR_HEAVY' $v
            Refresh-SetupStatus
        })
    $G.U_btnVsSet.Add_Click({ [void](Invoke-SetupStep 'VapourSynth' { Install-VapourSynth }) })
    $G.U_btnSvtBuild.Add_Click({ [void](Invoke-SetupStep 'SVT-AV1' { Build-Svt 'mainline' }) })
    $G.U_btnEssBuild.Add_Click({ [void](Invoke-SetupStep 'SVT-AV1-Essential' { Build-Svt 'essential' }) })
    $G.U_btnHdrBuild.Add_Click({ [void](Invoke-SetupStep 'SVT-AV1-HDR' { Build-Svt 'hdr' }) })
    $G.U_btnEssBin.Add_Click({ [void](Invoke-SetupStep 'SVT-AV1-Essential' { Build-Svt 'essential' $true }) })
    $G.U_btnHdrBin.Add_Click({ [void](Invoke-SetupStep 'SVT-AV1-HDR' { Build-Svt 'hdr' $true }) })
    $G.U_btnBackEss.Add_Click({ Setup-Log (Restore-Backup 'svt-essential' 'bin\essential'); Refresh-SetupStatus })
    $G.U_btnBackHdr.Add_Click({ Setup-Log (Restore-Backup 'svt-hdr' 'bin\hdr'); Refresh-SetupStatus })
    $G.U_btnTablesMake.Add_Click({
            [void](Invoke-SetupStep 'Grain tables' { $n = New-BaselineTables (Join-Path $G.Here 'tables'); Setup-Log ('Grain tables: made ' + $n + ' new [tables\photon]. Other sizes are made when an encode needs them.') })
        })
    $G.U_btnTablesOpen.Add_Click({ Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + (Join-Path $G.Here 'tables') + '"') })
    $G.U_btnAll.Add_Click({
            Setup-Log 'Setting up everything: ffmpeg, VapourSynth, then SVT-AV1.'
            $b = Get-Bundle $G.Here
            if ($b.Ffmpeg -eq '') { [void](Invoke-SetupStep 'ffmpeg' { Install-Ffmpeg }) } else { Setup-Log 'ffmpeg: already in bin.' }
            if ($b.Vspipe -eq '') { [void](Invoke-SetupStep 'VapourSynth' { Install-VapourSynth }) } else { Setup-Log 'VapourSynth: already in vs.' }
            if ($b.Svt -eq '') { [void](Invoke-SetupStep 'SVT-AV1' { Build-Svt 'mainline' }) } else { Setup-Log 'SVT-AV1: already in bin. Use Build latest to compile a new version.' }
            [void](Invoke-SetupStep 'Grain tables' { $n = New-BaselineTables (Join-Path $G.Here 'tables'); if ($n -gt 0) { Setup-Log ('Grain tables: made ' + $n + ' [ISO 100-6400 for the common sizes].') } })
            $G.Cfg = Get-EffectiveConfig $G.Here
            $vs = Test-VapourSynth $G.Cfg['VSPIPE']
            $G.HasVs = $vs[0]
            $G.VsNote = $vs[1]
            $st = Get-ComponentStatus
            Setup-Log '---- Summary ----'
            Setup-Log ('ffmpeg:            ' + $st.Ffmpeg)
            Setup-Log ('VapourSynth:       ' + $st.Vs)
            Setup-Log ('SVT-AV1:           ' + $st.Svt)
            Setup-Log ('SVT-AV1-Essential: ' + $st.Ess)
            Setup-Log ('SVT-AV1-HDR:       ' + $st.Hdr)
            Setup-Log ('Grain tables:      ' + $st.Tables)
            if ($st.Complete) { Setup-Log 'Ready to encode. The forks are optional: build them here whenever you want them.' }
            else { Setup-Log 'Something is still missing [see above]. Press its button to try again; the log explains what went wrong.' }
        })
    $G.U_btnCheckUpd.Add_Click({
            Set-SetupBusy $true
            $G.U_txtBusy.Text = (T 'Checking for updates...')
            $u = Get-Updates
            Set-SetupBusy $false
            if ($u.Count -eq 0) { Setup-Log 'Everything is up to date.' } else { Setup-Log ('Updates available: ' + ($u -join ', ') + '. Press Download / update or Build latest for each.') }
            Set-ConfigValue 'UPDATE_LAST_CHECK' (Get-Date -Format 'yyyy-MM-dd')
        })
    $G.U_btnBackFf.Add_Click({ Setup-Log (Restore-Backup 'ffmpeg'); Refresh-SetupStatus })
    $G.U_btnBackSvt.Add_Click({ Setup-Log (Restore-Backup 'svt'); Refresh-SetupStatus })
    $G.U_btnCloseSet.Add_Click({ $G.UW.Close() })
    $w.Add_Closed({
            Set-ConfigValue 'SETUP_SHOWN' '1'
            $G.Cfg = Get-EffectiveConfig $G.Here
            $vs = Test-VapourSynth $G.Cfg['VSPIPE']
            $G.HasVs = $vs[0]
            $G.VsNote = $vs[1]
            foreach ($it in $G.Queue) { Normalize-Item $it }
            $G.HelpCache = @{}
            Fill-Encoders
            $G.lvQueue.Items.Refresh()
            Show-Details
        })
    [void]$w.ShowDialog()
}

# Once a day at most, quietly: are there newer versions of what is in bin and vs?
function Check-UpdatesQuietly {
    try {
        $raw = Get-Config $G.Here
        $today = Get-Date -Format 'yyyy-MM-dd'
        if ([string]$raw['UPDATE_LAST_CHECK'] -eq $today) { return }
        Set-ConfigValue 'UPDATE_LAST_CHECK' $today
        $u = Get-Updates
        $app = Get-AppUpdate
        if ($app -ne '') { $u.Insert(0, ('RazAV1 ' + $app + ' [see About]')) }
        if ($u.Count -gt 0) {
            $G.UpdateNote = ('   |   Updates: ' + ($u -join ', ') + ' - open Setup and updates')
            Update-Empty
        }
    }
    catch { }
}
