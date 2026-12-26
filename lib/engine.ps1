# RazAV1 - the engine: runs a job from the window, one file after another
# Dot-sourced by av1_helper.ps1 [-Mode engine -Job <job.cmd>]. 1.2.0: this replaces the per-file pipeline
# of master_encode.bat. It reads the same job and item files and writes the same status, results, answer
# and progress files, so the window works with it as it did with the .bat. The helper modes it uses
# [calibrate, analyze, build, probes, quality...] still run as their own processes, as before.

$Utf8 = New-Object System.Text.UTF8Encoding($false)
$HelperPath = Join-Path $AppRoot 'av1_helper.ps1'

# ---------------------------------------------------------------------------------------------
# Output, files and processes
# ---------------------------------------------------------------------------------------------
function Out-Line([string]$s = '') { [Console]::Out.WriteLine($s); [Console]::Out.Flush() }
function Out-Part([string]$s) { [Console]::Out.Write($s); [Console]::Out.Flush() }
function Set-Title([string]$t) { try { $Host.UI.RawUI.WindowTitle = $t } catch { } }
function Add-Line([string]$path, [string]$line) {
    if ($path -eq '') { return }
    try { [System.IO.File]::AppendAllText($path, $line + "`r`n", $Utf8) } catch { }
}
function Remove-Quiet([string]$path) {
    if ($path -ne '' -and (Test-Path -LiteralPath $path)) { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue }
}
function Read-First([string]$path) {
    try { if (Test-Path -LiteralPath $path) { return ([string](Get-Content -LiteralPath $path -TotalCount 1 -Encoding UTF8)).Trim() } } catch { }
    return ''
}
function Format-Dur([double]$sec) {
    $s = [long][math]::Max(0, [math]::Floor($sec))
    return ('{0}h {1}m {2}s' -f [long][math]::Floor($s / 3600), [long][math]::Floor(($s % 3600) / 60), ($s % 60))
}
function Test-Ascii([string]$s) { return -not ($s -match '[\u0080-\uffff]') }

# job.cmd and item_N.cmd hold one 'set "KEY=value"' per line [% doubled, for the .bat that read them before]
function Read-CmdVars([string]$path) {
    $v = @{}
    if (-not (Test-Path -LiteralPath $path)) { return $v }
    foreach ($ln in [System.IO.File]::ReadAllLines($path, [System.Text.Encoding]::UTF8)) {
        $m = [regex]::Match($ln, '^\s*set\s+"([^=]+)=(.*)"\s*$')
        if ($m.Success) { $v[$m.Groups[1].Value] = $m.Groups[2].Value.Replace('%%', '%') }
    }
    return $v
}

# Runs a program with this engine's own output [the window shows it, SVT-AV1's progress included]
function Invoke-Inherit([string]$exe, [string[]]$argv, [string]$cwd = '') {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = (($argv | ForEach-Object { Quote-Arg $_ }) -join ' ')
    $psi.UseShellExecute = $false
    if ($cwd -ne '') { $psi.WorkingDirectory = $cwd }
    $p = [System.Diagnostics.Process]::Start($psi)
    $p.WaitForExit()
    return $p.ExitCode
}

# A command line through cmd.exe [pipes and redirections], with this engine's own output
function Invoke-CmdLine([string]$line, [string]$cwd = '') {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $env:ComSpec
    $psi.Arguments = '/d /s /c "' + $line + '"'
    $psi.UseShellExecute = $false
    if ($cwd -ne '') { $psi.WorkingDirectory = $cwd }
    $p = [System.Diagnostics.Process]::Start($psi)
    $p.WaitForExit()
    return $p.ExitCode
}

# Arguments for a cmd.exe line: also quoted when they hold a character cmd.exe would act on [& ( ) ^ ...]
function Quote-Cmd([string]$a) {
    if ($a -ne '' -and $a -notmatch '[\s"&|<>^(),;=%!]') { return $a }
    return (Quote-Arg $a -Always)
}
function Join-Args([string[]]$argv) { return (($argv | ForEach-Object { Quote-Cmd $_ }) -join ' ') }

# A helper mode as its own process. -Capture returns its output lines; otherwise its output is shown.
function Invoke-Helper([string[]]$argv, [switch]$Capture, [switch]$Background) {
    $all = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $HelperPath) + $argv
    if ($Background) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'powershell.exe'
        $psi.Arguments = Join-Args $all
        $psi.UseShellExecute = $false
        return [System.Diagnostics.Process]::Start($psi)
    }
    if ($Capture) {
        # only the answer lines are read; the helper's progress [on stderr] still shows in the window, as with
        # the .bat [the probe and scoring steps print their progress there]
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'powershell.exe'
        $psi.Arguments = Join-Args $all
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.StandardOutputEncoding = $Utf8
        $p = [System.Diagnostics.Process]::Start($psi)
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $p.WaitForExit()
        $lines = @(([string]$outTask.Result) -split "`r?`n" | Where-Object { $_ -ne '' })
        return (New-Object PSObject -Property @{ Code = $p.ExitCode; Lines = $lines; Err = '' })
    }
    $code = Invoke-Inherit 'powershell.exe' $all
    return (New-Object PSObject -Property @{ Code = $code; Lines = @(); Err = '' })
}

# Stops a background process and everything it started
function Stop-Tree($proc) {
    try { if ($null -ne $proc -and -not $proc.HasExited) { Invoke-Native 'taskkill.exe' @('/T', '/F', '/PID', [string]$proc.Id) | Out-Null } } catch { }
}

# ---------------------------------------------------------------------------------------------
# The audio worker [-Mode audio]: one track into Opus with two-pass loudness, or copied as it is.
# Writes the exit code into -AudioStatus; a one-line note for the log goes into <output>.loud.
# ---------------------------------------------------------------------------------------------
# rc10: is a 5.1 track really surround? The decoded 5.1 [7.1 already folded to 5.1] is read in 1-second windows
# at 12 kHz: the level of the fronts [FL, FR], of the surrounds [BL, BR] and of their difference [a copy of the
# fronts has none]. Returns windows, active [not silent], present [surrounds within 20 dB of the fronts], copy
# [present, but the same as the fronts], burst [surrounds as loud as the fronts, not a copy].
$SurroundSource = @'
using System;
using System.IO;
using System.Diagnostics;
public static class SurroundCheck
{
    public static string LastMessage = "";
    public static long[] Run(string exe, string arguments, int win)
    {
        LastMessage = "";
        ProcessStartInfo psi = new ProcessStartInfo(exe, arguments);
        psi.UseShellExecute = false;
        psi.RedirectStandardOutput = true;
        psi.RedirectStandardError = true;
        psi.CreateNoWindow = true;
        Process p = new Process();
        p.StartInfo = psi;
        p.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e) { };
        p.Start();
        p.BeginErrorReadLine();
        long windows = 0, active = 0, present = 0, copy = 0, burst = 0;
        double sl = 0, sr = 0, bl = 0, br = 0, dl = 0, dr = 0;
        int n = 0;
        byte[] buf = new byte[24 * 8192];
        int have = 0;
        try
        {
            Stream o = p.StandardOutput.BaseStream;
            while (true)
            {
                int got = o.Read(buf, have, buf.Length - have);
                if (got <= 0) { break; }
                have += got;
                int frames = have / 24;
                for (int f = 0; f < frames; f++)
                {
                    int q = f * 24;
                    double fl = BitConverter.ToSingle(buf, q);
                    double fr = BitConverter.ToSingle(buf, q + 4);
                    double bL = BitConverter.ToSingle(buf, q + 16);
                    double bR = BitConverter.ToSingle(buf, q + 20);
                    sl += fl * fl; sr += fr * fr; bl += bL * bL; br += bR * bR;
                    dl += (fl - bL) * (fl - bL); dr += (fr - bR) * (fr - bR);
                    n++;
                    if (n >= win)
                    {
                        double F = Math.Sqrt((sl + sr) / (2.0 * n)), S = Math.Sqrt((bl + br) / (2.0 * n)), D = Math.Sqrt((dl + dr) / (2.0 * n));
                        double fdb = 20.0 * Math.Log10(F + 1e-12), sdb = 20.0 * Math.Log10(S + 1e-12);
                        windows++;
                        if (fdb > -60.0 || sdb > -60.0)
                        {
                            active++;
                            if (sdb > -50.0 && sdb >= fdb - 20.0)
                            {
                                present++;
                                if (D < 0.1 * S) { copy++; }
                                else if (sdb > -40.0 && sdb >= fdb) { burst++; }
                            }
                        }
                        sl = sr = bl = br = dl = dr = 0; n = 0;
                    }
                }
                int rest = have - frames * 24;
                if (rest > 0) { Buffer.BlockCopy(buf, frames * 24, buf, 0, rest); }
                have = rest;
            }
        }
        finally
        {
            try { if (!p.WaitForExit(15000)) { p.Kill(); } p.WaitForExit(); } catch { }
        }
        return new long[] { windows, active, present, copy, burst };
    }
}
'@

# rc10: @(keep 5.1, reason). Real 5.1 when the surrounds carry their own sound in at least 1.5% of the film
# [a quiet thriller with three big scenes still counts] or in at least 3 seconds as loud as the fronts.
function Get-SurroundVerdict([string]$ff) {
    Add-CachedType 'SurroundCheck' $SurroundSource
    $pre = $AudioPre
    $args2 = (@('-nostdin', '-v', 'error', '-i', $Source, '-map', ('0:a:' + $AudioIdx), '-vn', '-sn', '-af', ($pre + ',aresample=12000'), '-f', 'f32le', '-') | ForEach-Object { Quote-Arg $_ }) -join ' '
    $r = [SurroundCheck]::Run($ff, $args2, 12000)
    if ($r.Count -lt 5 -or $r[1] -lt 60) { return @($true, 'too little sound to judge the surrounds, kept 5.1') }
    $own = [math]::Max(0, $r[2] - $r[3])
    $pct = 100.0 * $own / $r[1]
    $copyPct = 0.0; if ($r[2] -gt 0) { $copyPct = 100.0 * $r[3] / $r[2] }
    $why = 'surrounds with their own sound in {0}% of the film, {1}% of their sound a copy of the fronts, {2} s as loud as the fronts' -f $pct.ToString('0.0', $inv), [math]::Round($copyPct), $r[4]
    if ($pct -ge 1.5 -or $r[4] -ge 3) { return @($true, ('real 5.1: ' + $why)) }
    return @($false, ('stereo is enough: ' + $why))
}

function Invoke-AudioWorker {
    $ff = Get-Tool 'ffmpeg'
    $code = 1
    try {
        if ($AudioFmt -eq 'copy') {
            $code = (Invoke-Native $ff @('-nostdin', '-y', '-v', 'error', '-nostats', '-progress', $AudioProg, '-i', $Source, '-map', ('0:a:' + $AudioIdx), '-c:a', 'copy', $AudioOut)).Code
        }
        else {
            # rc10: a 5.1 whose surrounds are empty or a copy of the fronts becomes stereo
            if ($AudioCheck -eq 1 -and $AudioPreStereo -ne '') {
                $lay = $AudioOut + '.layout'
                try {
                    $v = Get-SurroundVerdict $ff
                    if ([bool]$v[0]) { [System.IO.File]::WriteAllText($lay, ('keep|' + $v[1]), $Utf8) }
                    else {
                        [System.IO.File]::WriteAllText($lay, ('stereo|' + $v[1]), $Utf8)
                        $AudioPre = $AudioPreStereo; $AudioFilter = $AudioFilterStereo; $AudioBr = $AudioBrStereo
                    }
                }
                catch { [System.IO.File]::WriteAllText($lay, ('keep|the surround check failed, kept 5.1 [' + (Clean-Text $_.Exception.Message) + ']'), $Utf8) }
            }
            $af = $AudioFilter
            if ($TwoPass -eq 1) {
                # pass 1: ebur128 over the whole track after the same channel shaping, then one fixed gain and
                # a limiter at 4x the sample rate holding -3 dBFS [Opus turns peaks between samples into real ones]
                $info = $AudioOut + '.loud'
                Remove-Quiet $info
                $m = Invoke-Native $ff @('-nostdin', '-hide_banner', '-nostats', '-v', 'info', '-progress', ($AudioOut + '.loud.txt.p'), '-i', $Source, '-map', ('0:a:' + $AudioIdx), '-vn', '-sn', '-af', ($AudioPre + ',ebur128=framelog=quiet'), '-f', 'null', '-')
                Remove-Quiet ($AudioOut + '.loud.txt.p')
                $t = [string]$m.Err
                $mi = [regex]::Matches($t, 'I:\s+(-?[0-9.]+) LUFS')
                $mr = [regex]::Match($t, 'LRA:\s+([0-9.]+) LU')
                if ($mi.Count -gt 0) {
                    $i = [double]::Parse($mi[$mi.Count - 1].Groups[1].Value, $inv)
                    $g = [math]::Max(-20.0, [math]::Min(20.0, -(To-Num $LoudTarget) - $i))
                    $lra = '?'
                    if ($mr.Success) { $lra = $mr.Groups[1].Value }
                    $gs = $g.ToString('0.00', $inv)
                    $af = $AudioPre + ',volume=' + $gs + 'dB,aresample=192000,alimiter=limit=0.7079:attack=5:release=100:level=false:latency=true,aresample=48000'
                    [System.IO.File]::WriteAllText($info, ('measured {0} LUFS [range {1} LU], gain {2} dB to -{3} LUFS, peaks held at -3 dBFS [4x oversampled]' -f $i.ToString('0.0', $inv), $lra, $gs, $LoudTarget), $Utf8)
                }
                else {
                    [System.IO.File]::WriteAllText($info, 'the measurement failed, so the single-pass loudnorm was used [the level rides up and down]', $Utf8)
                }
            }
            $code = (Invoke-Native $ff @('-nostdin', '-y', '-v', 'error', '-nostats', '-progress', $AudioProg, '-i', $Source, '-map', ('0:a:' + $AudioIdx), '-c:a', 'libopus', '-b:a', $AudioBr, '-vbr', 'on', '-frame_duration:a', '20', '-af', $af, $AudioOut)).Code
        }
    }
    catch { $code = 1 }
    [System.IO.File]::WriteAllText($AudioStatus, [string]$code, $Utf8)
    if ($code -eq 0) { Out-Line '[AUDIO] Audio encode finished.' } else { Out-Line ('[AUDIO] Audio encode FAILED with code ' + $code + '.') }
}

# ---------------------------------------------------------------------------------------------
# rc10: subtitles. The kept tracks [in the window's order] and their default choice come from SUB_SEL;
# image tracks [PGS] can be read to text [SRT] in the background while the film encodes.
# ---------------------------------------------------------------------------------------------
function Get-SubStreams([string]$ffprobe, [string]$path) {
    $res = @{}
    try {
        $j = Get-Json (Invoke-Native $ffprobe ([string[]]($ProbeSets[3] + @($path))))
        $st = @(); if ($null -ne $j -and $null -ne $j.streams) { $st = @($j.streams) }
        for ($i = 0; $i -lt $st.Count; $i++) {
            $s0 = $st[$i]
            $lang = 'und'; $ttl = ''
            if ($null -ne $s0.tags) {
                if ($s0.tags.language) { $lang = ([string]$s0.tags.language).ToLowerInvariant() }
                if ($s0.tags.title) { $ttl = [string]$s0.tags.title }
            }
            $fo = $false; $de = $false
            if ($null -ne $s0.disposition) { $fo = ([int]$s0.disposition.forced -eq 1); $de = ([int]$s0.disposition.default -eq 1) }
            $res[$i] = @{ Idx = $i; Codec = [string]$s0.codec_name; Lang = $lang; Title = $ttl; Forced = $fo; Default = $de }
        }
    }
    catch { }
    return $res
}

# The kept subtitles in order ['S:n' = the film's track n, 'F:n' = text file n from SUB_FILES] and the
# default choice per output position [+, - or none]
function Read-SubSel([string]$subSel, [string]$sSubs, $streams) {
    $kept = @()
    foreach ($m in [regex]::Matches($subSel, '-map (2:s:(\d+)|F:(\d+))')) {
        if ($m.Groups[2].Success) { $kept += ('S:' + $m.Groups[2].Value) } else { $kept += ('F:' + $m.Groups[3].Value) }
    }
    if ($kept.Count -eq 0 -and $sSubs -eq '1' -and $subSel -eq '') { $kept = @($streams.Keys | Sort-Object | ForEach-Object { 'S:' + $_ }) }
    $defs = @{}
    foreach ($m in [regex]::Matches($subSel, '-disposition:s:(\d+) ([+-])default')) { $defs[[int]$m.Groups[1].Value] = $m.Groups[2].Value }
    return @{ Kept = $kept; Defaults = $defs }
}

# rc11: the text files next to the film the window kept [n*lang*title*forced*path, | between them]
function Read-SubFiles([string]$v) {
    $res = @{}
    foreach ($e in ($v -split '\|')) {
        $f = $e.Split('*')
        if ($f.Count -lt 5 -or $f[0] -notmatch '^\d+$') { continue }
        $path = ($f[4..($f.Count - 1)] -join '*')
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $res[[int]$f[0]] = @{ Lang = $f[1]; Title = $f[2]; Forced = ($f[3] -eq '1'); Path = $path }
    }
    return $res
}

# The mux arguments for the subtitles: the film's tracks, the text read from its picture tracks and the
# text files next to it, in the kept order. @{ Inputs = srt files; Maps }
# rc13: the title of a text track in the film: only the language ["English", "Romanian"]; SDH and forced
# go in the track's flags, where players look for them
function Get-SubLangTitle([string]$lang) {
    $t = ''
    if ($lang.Trim() -ne '' -and $lang.Trim().ToLowerInvariant() -ne 'und') { $t = Get-LangName $lang }
    if ($t -eq '') { $t = 'Subtitles' }
    return $t
}

function Get-SubMuxArgs($sel, $streams, $ocrSrt, [string]$mode, [int]$base, $files) {
    $inputs = @()
    $maps = @()
    $n = 0
    for ($p = 0; $p -lt $sel.Kept.Count; $p++) {
        $key = [string]$sel.Kept[$p]
        $explicit = $sel.Defaults.ContainsKey($p)
        if ($key.StartsWith('F:')) {
            $fi = $files[[int]$key.Substring(2)]
            if ($null -eq $fi) { continue }
            $inputs += $fi.Path
            $ii = $base + $inputs.Count - 1
            $fl = @()
            if ($explicit -and $sel.Defaults[$p] -eq '+') { $fl += 'default' }
            if ($fi.Forced) { $fl += 'forced' }
            if ([string]$fi.Title -match '(?i)\bSDH\b|\bCC\b|hearing|\bHoH\b') { $fl += 'hearing_impaired' }
            $dv = '0'; if ($fl.Count -gt 0) { $dv = $fl -join '+' }
            $ttl = Get-SubLangTitle ([string]$fi.Lang)
            $maps += @('-map', ([string]$ii + ':0'), ('-metadata:s:s:' + $n), ('language=' + $fi.Lang), ('-metadata:s:s:' + $n), ('title=' + $ttl), ('-disposition:s:' + $n), $dv)
            $n++
            continue
        }
        $k = [int]$key.Substring(2)
        $si = $streams[$k]
        $isDef = $false
        if ($explicit) { $isDef = ($sel.Defaults[$p] -eq '+') } elseif ($null -ne $si) { $isDef = [bool]$si.Default }
        $srt = ''; if ($ocrSrt.ContainsKey($k)) { $srt = [string]$ocrSrt[$k] }
        if ($srt -ne '' -and $null -ne $si) {
            $inputs += $srt
            $ii = $base + $inputs.Count - 1
            $fl = @()
            if ($isDef) { $fl += 'default' }
            if ($si.Forced) { $fl += 'forced' }
            if ([string]$si.Title -match '(?i)\bSDH\b|\bCC\b|hearing|\bHoH\b') { $fl += 'hearing_impaired' }
            $dv = '0'; if ($fl.Count -gt 0) { $dv = $fl -join '+' }
            # rc13: only the language as the title [the disc's SDH / Forced are flags now]
            $ttl = Get-SubLangTitle ([string]$si.Lang)
            $maps += @('-map', ([string]$ii + ':0'), ('-metadata:s:s:' + $n), ('language=' + $si.Lang), ('-metadata:s:s:' + $n), ('title=' + $ttl), ('-disposition:s:' + $n), $dv)
            $n++
            if ($mode -eq 'both') { $maps += @('-map', ('2:s:' + $k), ('-disposition:s:' + $n), '-default'); $n++ }
        }
        else {
            $maps += @('-map', ('2:s:' + $k))
            if ($explicit) { $maps += @(('-disposition:s:' + $n), ($sel.Defaults[$p] + 'default')) }
            $n++
        }
    }
    $maps += @('-map', '2:t?')
    return @{ Inputs = $inputs; Maps = $maps }
}

# ---------------------------------------------------------------------------------------------
# Audio topology: what a track becomes [layout, channels, bitrate, filters], from the audio settings
# ---------------------------------------------------------------------------------------------
function Get-AudioPlan($E, [int]$idx, [string]$format, [string]$chanOverride = '') {
    $a = @{ Idx = $idx; Format = $format; InCh = 6; InLayout = 'unknown'; Layout = ''; Ch = 0; Kbps = 0; Br = ''; Pre = ''; Filter = ''; ProbeFilter = ''; TwoPass = 0; Text = '' }
    $r = Invoke-Native $E.Ffprobe @('-v', 'error', '-select_streams', ('a:' + $idx), '-show_entries', 'stream=channels,channel_layout', '-of', 'csv=p=0', $E.Input)
    $f = ([string]$r.Out).Trim().Split("`n")[0].Trim().Split(',')
    if ($f.Count -ge 1 -and $f[0] -match '^\d+$' -and [int]$f[0] -gt 0) { $a.InCh = [int]$f[0] }
    if ($f.Count -ge 2 -and $f[1].Trim() -ne '') { $a.InLayout = $f[1].Trim() }
    $chan = Get-Choice 'audio_channels' $E.P['PF_audio_channels']
    if ($chanOverride -ne '') { $chan = $chanOverride }
    $norm = Get-Choice 'audio_norm' $E.P['PF_audio_norm']
    $loud = Get-Choice 'audio_loudness' $E.P['PF_audio_loudness']
    $dlg = Get-Choice 'audio_dialogue' $E.P['PF_audio_dialogue']
    $a.Loudness = $loud
    $inCh = $a.InCh
    if ($format -eq 'copy') {
        # the original track goes into the file as it is; its bitrate is only needed for the size estimate
        $a.Layout = $a.InLayout
        $a.Ch = $inCh
        $bps = 0
        $b = Invoke-Native $E.Ffprobe @('-v', 'error', '-select_streams', ('a:' + $idx), '-show_entries', 'stream=bit_rate:stream_tags=BPS,BPS-eng', '-of', 'default=nokey=1:noprint_wrappers=1', $E.Input)
        foreach ($ln in ([string]$b.Out).Split("`n")) { if ($bps -eq 0 -and $ln.Trim() -match '^\d+$') { $bps = [long]$ln.Trim() } }
        $a.Kbps = 3500
        if ($inCh -le 2) { $a.Kbps = 640 }
        if ($bps -gt 0) { $a.Kbps = [int]($bps / 1000) }
        $a.Br = 'copy'
        $a.Text = 'kept as it is [copy, about ' + $a.Kbps + ' kb/s]'
        return $a
    }
    # auto: 6 or more channels [5.1, 6.1, 7.1] become 5.1, everything else keeps its own shape
    $kb51 = [string]$E.P['PF_audio_51_kbps']; if ($kb51 -notmatch '^\d+$') { $kb51 = $ProfileDefaults['audio_51_kbps'] }
    $a.Layout = '5.1'; $a.Ch = 6; $a.Kbps = [int]$kb51
    if ($inCh -eq 5) { $a.Layout = '5.0'; $a.Ch = 5; $a.Kbps = 224 }
    if (@(2, 3, 4) -contains $inCh) { $a.Layout = 'stereo'; $a.Ch = 2; $a.Kbps = 160 }
    if ($inCh -eq 1) { $a.Layout = 'mono'; $a.Ch = 1; $a.Kbps = 96 }
    if ($chan -eq 'keep') {
        if ($inCh -eq 8) { $a.Layout = '7.1'; $a.Ch = 8; $a.Kbps = 384 }
        if ($inCh -eq 7) { $a.Layout = '6.1'; $a.Ch = 7; $a.Kbps = 320 }
        if ($inCh -eq 4) { $a.Layout = 'quad'; $a.Ch = 4; $a.Kbps = 224 }
        if ($inCh -eq 3) { $a.Layout = '3.0'; $a.Ch = 3; $a.Kbps = 192 }
    }
    if ($chan -eq 'stereo' -and $inCh -ge 2) { $a.Layout = 'stereo'; $a.Ch = 2; $a.Kbps = 160 }
    $kbps = [string]$E.P['PF_audio_kbps']
    if ($kbps -match '^\d+$') { $a.Kbps = [int]$kbps }
    $a.Br = [string]$a.Kbps + 'k'
    # the channels are shaped first, so the loudness is measured on the final mix; aformat also relabels
    # 5.1[side] to 5.1, which libopus needs. 7.1 to 5.1: back and side surrounds both at -3 dB.
    $pre = 'aformat=channel_layouts=' + $a.Layout
    $dg = ''
    if ($dlg -eq '2') { $dg = '1.2589' }
    if ($dlg -eq '4') { $dg = '1.5849' }
    $fcx = 'FC'; if ($dg -ne '') { $fcx = $dg + '*FC' }
    $dlgOn = $false
    $matrix = $false
    if ($a.Layout -eq '5.1' -and $a.InLayout -eq '7.1') {
        $pre = 'pan=5.1|FL=FL|FR=FR|FC=' + $fcx + '|LFE=LFE|BL=0.7071*BL+0.7071*SL|BR=0.7071*BR+0.7071*SR'
        $matrix = $true
        if ($dg -ne '') { $dlgOn = $true }
    }
    # dialogue: only the centre channel is lifted, so music and effects stay as mixed
    if ($dg -ne '' -and -not $matrix) {
        if (@('3.0', '5.0', '5.1', '6.1', '7.1') -contains $a.Layout) {
            $panc = 'pan=' + $a.Layout + '|c0=c0|c1=c1|c2=' + $dg + '*c2'
            for ($c = 3; $c -le 7; $c++) { if ($c -lt $a.Ch) { $panc += '|c' + $c + '=c' + $c } }
            $pre += ',' + $panc
            $dlgOn = $true
        }
        if ($a.Layout -eq 'stereo' -and $inCh -ge 6) {
            $pre = 'aformat=channel_layouts=5.1,pan=5.1|c0=c0|c1=c1|c2=' + $dg + '*c2|c3=c3|c4=c4|c5=c5,aformat=channel_layouts=stereo'
            $dlgOn = $true
        }
    }
    $dlgText = ''
    if ($dlgOn) { $dlgText = ', dialogue +' + $dlg + ' dB' }
    $a.Pre = $pre
    $a.ProbeFilter = $pre + ',aresample=48000'
    if ($norm -eq '0') {
        $a.Filter = $a.ProbeFilter
        $a.TwoPass = 0
        $a.Text = 'Opus ' + $a.Br + ', level untouched' + $dlgText
    }
    else {
        # two passes: measured, one gain; the single-pass loudnorm is only the fallback
        $a.Filter = $pre + ',loudnorm=I=' + $loud + ':LRA=11:TP=-1.5,aresample=48000'
        $a.TwoPass = 1
        $a.Text = 'Opus ' + $a.Br + ', loudness ' + $loud + ' LUFS [measured, one gain, peaks limited]' + $dlgText
    }
    return $a
}

# 1.2.0: where a stream [-select_streams v:0, a:1, ...] or the whole file starts in the source, in seconds; 0
# when ffprobe does not say
function Get-StartTime($E, [string]$sel = '') {
    try {
        $a = @('-v', 'error')
        if ($sel -ne '') { $a += @('-select_streams', $sel, '-show_entries', 'stream=start_time') } else { $a += @('-show_entries', 'format=start_time') }
        $r = Invoke-Native $E.Ffprobe ($a + @('-of', 'default=nokey=1:noprint_wrappers=1', $E.Input))
        $t = (([string]$r.Out).Trim() -split "`r?`n")[0].Trim()
        if ($t -match '^-?[0-9]+(\.[0-9]+)?$') { return [double]::Parse($t, $inv) }
    }
    catch { }
    return 0.0
}

# 1.2.0: "-itsoffset x" for an audio input that starts later [or earlier] than the video in the source, so the
# offset is kept in the output [each input of a mux starts at 0, so it was lost]
function Get-OffsetArgs([double]$off) {
    if ([math]::Abs($off) -lt 0.001 -or [math]::Abs($off) -gt 30) { return @() }
    return @('-itsoffset', $off.ToString('0.######', $inv))
}

function Start-AudioJob($E, $a, [string]$out, [string]$status, [string]$prog) {
    $argv = @('-Mode', 'audio', '-Source', $E.Input, '-AudioIdx', [string]$a.Idx, '-AudioOut', $out, '-AudioStatus', $status, '-AudioProg', $prog, '-AudioFmt', $a.Format, '-AudioFilter', [string]$a.Filter, '-AudioPre', [string]$a.Pre, '-AudioBr', [string]$a.Br, '-TwoPass', [string]$a.TwoPass, '-LoudTarget', ([string]$a.Loudness).TrimStart('-'))
    if ($null -ne $a.Stereo) { $argv += @('-AudioCheck', '1', '-AudioPreStereo', [string]$a.Stereo.Pre, '-AudioFilterStereo', [string]$a.Stereo.Filter, '-AudioBrStereo', [string]$a.Stereo.Br) }
    # 1.2.0: the window shows the audio's progress beside the main stage, from these files
    # [progress * output * status; entries split by |]
    $entry = $prog + '*' + $out + '*' + $status
    $cur = @(([string]$E.AudioFiles).Split('|') | Where-Object { $_ -ne '' -and $_ -ne $entry })
    $E.AudioFiles = (@($cur) + @($entry)) -join '|'
    Write-Status $E
    return (Invoke-Helper $argv -Background)
}

function Clear-AudioFiles([string]$out, [string]$status, [string]$prog) {
    Remove-Quiet $out
    Remove-Quiet ($out + '.loud')
    Remove-Quiet ($out + '.layout')
    Remove-Quiet ($out + '.loud.txt.p')
    Remove-Quiet $status
    Remove-Quiet $prog
}

# ---------------------------------------------------------------------------------------------
# Small steps
# ---------------------------------------------------------------------------------------------
function Write-Status($E) {
    if ($E.StatusFile -eq '') { return }
    $lines = @(
        ('index=' + $E.QI), ('total=' + $E.QN), ('name=' + $E.Base), ('stage=' + $E.Stage), ('detail=' + $E.Detail),
        ('estimate=' + $E.EstGb), ('estimate_pct=' + $E.EstPct), ('eta=' + $E.EstTime), ('reel=' + $E.Reel),
        ('duration=' + $E.TotalSecText), ('fps=' + $E.Fps), ('audio_kbps=' + $E.AudioKbps), ('quality=' + $E.QShort),
        ('approve=' + $E.Approve), ('estimate_from=' + $E.EstFrom), ('audio_files=' + [string]$E.AudioFiles)
    )
    try { [System.IO.File]::WriteAllLines($E.StatusFile, [string[]]$lines, $Utf8) } catch { }
}

function Set-Stage($E, [string]$stage, [string]$detail = '') { $E.Stage = $stage; $E.Detail = $detail; Write-Status $E }

function Add-Result($E, [string]$line) { Add-Line $E.Results $line }

function Write-Log($E, [string]$line) { if ($E.Log -ne '') { Add-Line $E.Log $line } }

# In: the chosen workflow and the source's HDR kind. Out: the workflow that fits the file, a note, a failure
function Get-EffectiveWorkflow([int]$src, [string]$kind) {
    $note = ''; $fail = ''
    if ($kind -eq 'SDR') {
        if ($src -eq 4) { $src = 3; $note = 'The source is SDR, so workflow 4 [tonemap] runs as 3 [plain downscale].' }
        if ($src -eq 7) { $src = 6; $note = 'The source is SDR, so workflow 7 [HDR10] runs as 6 [4K SDR].' }
    }
    else {
        if ($src -eq 3) { $src = 4; $note = 'The source is HDR, so workflow 3 runs as 4 [tonemap to SDR].' }
        if ($src -eq 6) { $src = 7; $note = 'The source is HDR, so workflow 6 runs as 7 [HDR10 kept].' }
        if (@(1, 2, 5) -contains $src) { $note = 'The source is HDR but workflow ' + $src + ' is SDR, so colours will look washed out. Workflows 4 and 7 handle HDR.' }
        if ($kind -eq 'DV5' -and $src -eq 4) { $note = 'Dolby Vision profile 5 has no HDR10 base layer, so the tonemap may give a green or purple tint.' }
        if ($kind -eq 'DV5' -and $src -eq 7) { $fail = 'Dolby Vision profile 5 has no HDR10 base layer, so it cannot be kept as HDR10. Use workflow 4.' }
    }
    return @($src, $note, $fail)
}

# Is a saved plan still valid? Returns '' when it is, otherwise why not [for the console line].
# A plan from 1.1.x has no version line yet: it gets one when its old markers say it is still valid.
function Test-PlanVersion([string]$dir, [string]$remove, [bool]$model, [string]$adapt = '0') {
    $csv = Join-Path $dir 'plan.csv'
    if ((Read-First $csv) -ne $PlanHeader) { return 'was made by an older version' }
    $verFile = Join-Path $dir 'plan_version.txt'
    $share = [string][math]::Round((To-Num $remove)) + (Get-AdaptTag $adapt)
    $want = Get-PlanVersionLine $share $true
    if (-not (Test-Path -LiteralPath $verFile)) {
        # a 1.1.x plan: a film-relative one is still made the same way; a measured one is made again
        # [rc7 measures more of the grain]
        if ($model) { return 'was made before the new grain measurement' }
        try { [System.IO.File]::WriteAllText($verFile, (Get-PlanVersionLine '' $false), $Utf8) } catch { }
        Remove-Quiet (Join-Path $dir 'plan_rc8.txt')
        return ''
    }
    $have = Read-First $verFile
    if (-not $have.StartsWith($PlanVersion + '|')) { return 'was made by an older version' }
    if ($model -and $have -ne $want) { return 'was made with another removal share [or per-scene share] or without the measured grain' }
    return ''
}

# Letterbox: short clips across the whole film [80 per hour, 2 seconds each], up to eight at a time. The crop
# is widened to cover every aspect ratio found, so mixed-ratio films keep their full picture.
function Get-FilmCrop($E) {
    $dur = $E.TotalSec
    $count = [int][math]::Max(30, [math]::Round($dur / 3600.0 * 80))
    $side = [int][math]::Min(8, [math]::Max(2, [math]::Floor([Environment]::ProcessorCount / 2)))
    $start = $dur * 0.04
    $step = ($dur * 0.90) / $count
    $pts = @(for ($i = 0; $i -lt $count; $i++) { [long][math]::Floor($start + ($i + 0.5) * $step) })
    Out-Line ('   - Scanning {0} short clips for aspect ratio changes [source {1}x{2}]...' -f $pts.Count, $E.SrcW, $E.SrcH)
    $found = New-Object System.Collections.Generic.List[string]
    $todo = New-Object System.Collections.Generic.Queue[long]
    foreach ($p in $pts) { $todo.Enqueue($p) }
    $running = New-Object System.Collections.Generic.List[object]
    while ($todo.Count -gt 0 -or $running.Count -gt 0) {
        while ($running.Count -lt $side -and $todo.Count -gt 0) {
            $p = $todo.Dequeue()
            $running.Add((New-NativeStart $E.Ffmpeg @('-hide_banner', '-nostdin', '-threads', '2', '-ss', [string]$p, '-i', $E.Input, '-t', '2', '-an', '-sn', '-vf', 'cropdetect=limit=0.094:round=16:reset=0', '-f', 'null', '-')))
        }
        for ($i = $running.Count - 1; $i -ge 0; $i--) {
            $r = $running[$i]
            if ($r.P.HasExited -and $r.ErrTask.IsCompleted -and $r.OutTask.IsCompleted) {
                $ms = [regex]::Matches([string]$r.ErrTask.Result, 'crop=(\d+:\d+:\d+:\d+)')
                if ($ms.Count -gt 0) { $found.Add($ms[$ms.Count - 1].Groups[1].Value) }
                $running.RemoveAt($i)
                Out-Part '.'
            }
        }
        Start-Sleep -Milliseconds 40
    }
    Out-Line ''
    # ignore one-off outlier clips, widen to the bounding box of the rest, snap near-full edges to full frame
    $snap = {
        param($s)
        $q = $s -split ':'; $w = [int]$q[0]; $h = [int]$q[1]; $x = [int]$q[2]; $y = [int]$q[3]
        if ($E.SrcW -gt 0 -and ($E.SrcW - $w) -le 16) { $x = 0; $w = $E.SrcW }
        if ($E.SrcH -gt 0 -and ($E.SrcH - $h) -le 16) { $y = 0; $h = $E.SrcH }
        return ('{0}:{1}:{2}:{3}' -f $w, $h, $x, $y)
    }
    $c = @($found | ForEach-Object { & $snap $_ })
    if ($c.Count -eq 0) { return $null }
    $groups = @($c | Group-Object | Sort-Object Count -Descending)
    # a shape must be seen in about 2% of the clips [at least twice] to count, so a few odd clips
    # [a flash, a title card] do not widen the crop
    $min = 1; if ($c.Count -ge 10) { $min = [math]::Max(2, [int][math]::Round($c.Count / 50.0)) }
    $use = @($groups | Where-Object { $_.Count -ge $min })
    if ($use.Count -eq 0) { $use = $groups }
    $x1 = 99999; $y1 = 99999; $x2 = 0; $y2 = 0
    foreach ($g in $use) {
        $q = $g.Name -split ':'; $w = [int]$q[0]; $h = [int]$q[1]; $x = [int]$q[2]; $y = [int]$q[3]
        if ($x -lt $x1) { $x1 = $x }; if ($y -lt $y1) { $y1 = $y }
        if (($x + $w) -gt $x2) { $x2 = $x + $w }; if (($y + $h) -gt $y2) { $y2 = $y + $h }
    }
    return (New-Object PSObject -Property @{ Union = ('{0}:{1}:{2}:{3}' -f ($x2 - $x1), ($y2 - $y1), $x1, $y1); Top = $groups[0].Name; Kinds = $groups.Count; Seen = $c.Count })
}

# A writable folder with an ASCII-only path [SVT-AV1 reads its command line in the old Windows code page].
# The root of the output drive comes first, so the finished stream is moved without copying.
function Get-StageDir([string]$outDir) {
    $cands = New-Object System.Collections.Generic.List[string]
    try { $root = [System.IO.Path]::GetPathRoot($outDir); if ($root -match '^[A-Za-z]:\\$') { $cands.Add($root + 'RazAV1_work') } } catch { }
    $cands.Add((Join-Path $env:PUBLIC 'RazAV1_work'))
    $cands.Add(($env:SystemDrive + '\RazAV1_work'))
    foreach ($d in $cands) {
        if (-not (Test-Ascii $d)) { continue }
        try {
            New-Item -ItemType Directory -Force -Path $d | Out-Null
            $t = Join-Path $d 'write.tmp'
            [System.IO.File]::WriteAllText($t, 'x')
            Remove-Item -LiteralPath $t -Force
            return $d
        }
        catch { }
    }
    return ''
}

function Get-OutCanvas($E) {
    # the final picture size: the crop, then the downscale of the 4K-to-1080p workflows or the window's resize
    $w = $E.SrcW; $h = $E.SrcH
    if ($w -le 0) { $w = 1920 }
    if ($h -le 0) { $h = 1080 }
    if ($E.CropBox -ne '') { $q = $E.CropBox.Split(':'); $w = [int]$q[0]; $h = [int]$q[1] }
    $to = 0
    if ($E.Src -eq 3 -or $E.Src -eq 4) { $to = 1920 }
    if ($E.TargetW -gt 0) { $to = $E.TargetW }
    if ($to -gt 0) { $h = [int]([math]::Round($h * $to / $w / 2) * 2); $w = $to }
    return @($w, $h)
}

# =============================================================================================
# 1.2.0: chunks [encodes side by side at scene cuts, resumed chunk by chunk] and per-scene CRF
# =============================================================================================
$IvfSource = @'
using System;
using System.IO;
public static class Av1Ivf
{
    static int ReadFull(Stream s, byte[] b, int n)
    {
        int got = 0;
        while (got < n) { int r = s.Read(b, got, n - got); if (r <= 0) { break; } got += r; }
        return got;
    }
    static bool IsIvf(byte[] h) { return h[0] == 0x44 && h[1] == 0x4B && h[2] == 0x49 && h[3] == 0x46; }

    // Frames in an IVF file, or -1 when it is cut short or not IVF
    public static long Count(string path)
    {
        try
        {
            using (FileStream f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                byte[] h = new byte[32];
                if (ReadFull(f, h, 32) != 32 || !IsIvf(h)) { return -1; }
                f.Seek(Math.Max(32, (int)BitConverter.ToUInt16(h, 6)), SeekOrigin.Begin);
                byte[] fh = new byte[12];
                long n = 0, len = f.Length;
                while (true)
                {
                    int r = ReadFull(f, fh, 12);
                    if (r == 0) { break; }
                    if (r != 12) { return -1; }
                    long size = BitConverter.ToUInt32(fh, 0);
                    if (f.Position + size > len) { return -1; }
                    f.Seek(size, SeekOrigin.Current);
                    n++;
                }
                return n;
            }
        }
        catch { return -1; }
    }

    // Joins IVF files in order into one: the first file's header, timestamps counted on. Returns the frames.
    public static long Join(string[] inputs, string output)
    {
        long total = 0, step = 1;
        bool stepSet = false, first = true;
        byte[] fh = new byte[12];
        byte[] buf = new byte[1 << 20];
        using (FileStream o = new FileStream(output, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 20))
        {
            foreach (string path in inputs)
            {
                using (FileStream f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20))
                {
                    byte[] h = new byte[32];
                    if (ReadFull(f, h, 32) != 32 || !IsIvf(h)) { throw new IOException("not an IVF file: " + path); }
                    f.Seek(Math.Max(32, (int)BitConverter.ToUInt16(h, 6)), SeekOrigin.Begin);
                    if (first) { h[6] = 32; h[7] = 0; o.Write(h, 0, 32); first = false; }
                    long prev = long.MinValue;
                    while (true)
                    {
                        int r = ReadFull(f, fh, 12);
                        if (r == 0) { break; }
                        if (r != 12) { throw new IOException("cut short: " + path); }
                        int size = (int)BitConverter.ToUInt32(fh, 0);
                        long pts = BitConverter.ToInt64(fh, 4);
                        if (!stepSet && prev != long.MinValue && pts > prev) { step = pts - prev; stepSet = true; }
                        prev = pts;
                        if (buf.Length < size) { buf = new byte[size]; }
                        if (ReadFull(f, buf, size) != size) { throw new IOException("cut short: " + path); }
                        Array.Copy(BitConverter.GetBytes(total * step), 0, fh, 4, 8);
                        o.Write(fh, 0, 12);
                        o.Write(buf, 0, size);
                        total++;
                    }
                }
            }
            if (first) { throw new IOException("no chunks to join"); }
            o.Seek(24, SeekOrigin.Begin);
            o.Write(BitConverter.GetBytes((uint)total), 0, 4);
        }
        return total;
    }
}
'@

function Get-TextHash([string]$s) {
    $md5 = [System.Security.Cryptography.MD5]::Create()
    try { return (($md5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($s)) | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0, 16) }
    finally { $md5.Dispose() }
}

# Sets, replaces or [with an empty value] removes one SVT-AV1 option that takes a plain value
function Set-SvtOpt([string]$opts, [string]$name, [string]$value) {
    $rx = '(^|\s)' + [regex]::Escape($name) + '\s+[^\s"]+'
    if ($value -eq '') { return (([regex]::Replace($opts, $rx, ' ')) -replace '\s+', ' ').Trim() }
    if ($opts -match $rx) { return [regex]::Replace($opts, $rx, ('${1}' + $name + ' ' + $value)) }
    return ($opts + ' ' + $name + ' ' + $value).Trim()
}

# --lp for each of several encodes side by side [SVT-AV1's level of parallelism, 1-6; 0 = all of the PC]
function Get-ChunkLp([int]$workers) {
    if ($workers -le 1) { return '' }
    if ($workers -eq 2) { return '4' }
    if ($workers -eq 3) { return '3' }
    return '2'
}

# A program line through cmd.exe in the background [its output goes to files named in the line]
function Start-CmdLine([string]$line, [string]$cwd = '') {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $env:ComSpec
    $psi.Arguments = '/d /s /c "' + $line + '"'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    if ($cwd -ne '') { $psi.WorkingDirectory = $cwd }
    return [System.Diagnostics.Process]::Start($psi)
}

# The folder for the chunks: next to the output, or an ASCII-only folder when the path has other letters
# [SVT-AV1 cannot read those]. Named by the film, so a second run finds the finished chunks again.
function Get-ChunkDir([string]$stem, [string]$outDir) {
    $d = $stem + '_chunks'
    if (-not (Test-Ascii $d)) {
        $sd = Get-StageDir $outDir
        if ($sd -eq '') { return '' }
        $d = Join-Path $sd ('chunks_' + (Get-TextHash $stem))
    }
    try { New-Item -ItemType Directory -Force -Path $d | Out-Null } catch { return '' }
    return $d
}

# Chunks of about a minute that start on scene cuts [the plan's segments, else the scene scan, else every
# minute]. No chunk is shorter than 20 s or longer than 150 s. Frames as the VapourSynth script counts them.
function Get-ChunkList([string]$adaptDir, [long]$nFrames, $fpsPair) {
    $rate = $fpsPair[0] / $fpsPair[1]
    $cand = New-Object System.Collections.Generic.List[long]
    $how = 'every 45 s [no scene scan for this film]'
    $plan = Join-Path $adaptDir 'plan.csv'
    $cuts = Join-Path $adaptDir 'cuts.txt'
    if (Test-Path -LiteralPath $plan) {
        $k = 0
        foreach ($ln in [System.IO.File]::ReadAllLines($plan)) {
            $k++
            if ($k -eq 1) { continue }
            $p = $ln.Split(',')
            if ($p.Count -ge 4) { $cand.Add([long][math]::Round((To-Num $p[0]) * $rate)) }
        }
        $how = 'at the start of plan segments [scene cuts]'
    }
    elseif (Test-Path -LiteralPath $cuts) {
        foreach ($ln in [System.IO.File]::ReadAllLines($cuts)) {
            $p = $ln.Split(',')
            if ($p[0].Trim() -ne '') { $cand.Add([long][math]::Round((To-Num $p[0]) * $rate)) }
        }
        $how = 'on scene cuts'
    }
    # a cut at least 45 s after the last one starts a new chunk, so most chunks run 45-90 s [about a minute]
    $target = [long]($rate * 45); $min = [long]($rate * 20); $max = [long]($rate * 150)
    $bounds = New-Object System.Collections.Generic.List[long]
    $bounds.Add(0)
    $cur = 0L
    foreach ($b in @($cand | Where-Object { $_ -gt 0 -and $_ -lt $nFrames } | Sort-Object -Unique)) {
        while (($b - $cur) -gt $max) { $cur += $target; $bounds.Add($cur) }
        if (($b - $cur) -ge $target) { $bounds.Add($b); $cur = $b }
    }
    while (($nFrames - $cur) -gt $max) { $cur += $target; $bounds.Add($cur) }
    if (($nFrames - $cur) -lt $min -and $bounds.Count -gt 1) { $bounds.RemoveAt($bounds.Count - 1) }
    $list = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $bounds.Count; $i++) {
        $end = $nFrames - 1
        if ($i + 1 -lt $bounds.Count) { $end = $bounds[$i + 1] - 1 }
        $list.Add(@{ N = ($i + 1); Start = $bounds[$i]; End = $end; Crf = ''; Name = ('c_{0:0000}' -f ($i + 1)) })
    }
    return (New-Object PSObject -Property @{ Chunks = $list; How = $how })
}

# The timed grain table cut to one chunk: its events moved to start at 0 [the chunk is a stream of its own]
function Write-GrainSlice([string]$src, [string]$dst, [long]$t0, [long]$t1) {
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add('filmgrn1')
    $keep = $false
    $maxT = [long]::MaxValue
    foreach ($ln in [System.IO.File]::ReadAllLines($src)) {
        if ($ln -eq 'filmgrn1') { continue }
        $m = [regex]::Match($ln, '^E (\d+) (\d+) (.*)$')
        if ($m.Success) {
            $s = [long]$m.Groups[1].Value; $e = [long]$m.Groups[2].Value
            $keep = ($e -gt $t0 -and $s -lt $t1)
            if ($keep) {
                $ns = [math]::Max($s, $t0) - $t0
                if ($out.Count -eq 1) { $ns = 0 }
                $ne = $maxT
                if ($e -lt $t1) { $ne = $e - $t0 }
                $out.Add(('E {0} {1} {2}' -f $ns, $ne, $m.Groups[3].Value))
            }
            continue
        }
        if ($keep) { $out.Add($ln) }
    }
    if ($out.Count -lt 2) { return $false }
    [System.IO.File]::WriteAllLines($dst, $out.ToArray())
    return $true
}

# Per-frame VMAF [and CAMBI] from a libvmaf JSON log: two arrays, NaN where a frame has no score
function Read-VmafFrames([string]$path, [long]$n) {
    $vm = New-Object 'double[]' $n
    $cb = New-Object 'double[]' $n
    for ($i = 0; $i -lt $n; $i++) { $vm[$i] = [double]::NaN; $cb[$i] = [double]::NaN }
    if (-not (Test-Path -LiteralPath $path)) { return @($vm, $cb) }
    $txt = [System.IO.File]::ReadAllText($path)
    foreach ($m in [regex]::Matches($txt, '"frameNum":\s*(\d+),\s*"metrics":\s*\{([^}]*)\}')) {
        $f = [long]$m.Groups[1].Value
        if ($f -ge $n) { continue }
        $body = $m.Groups[2].Value
        $v = [regex]::Match($body, '"vmaf":\s*([-0-9.eE+]+)')
        if ($v.Success) { $vm[$f] = [double]::Parse($v.Groups[1].Value, $inv) }
        $c = [regex]::Match($body, '"cambi":\s*([-0-9.eE+]+)')
        if ($c.Success) { $cb[$f] = [double]::Parse($c.Groups[1].Value, $inv) }
    }
    return @($vm, $cb)
}

function Get-MeanRange($arr, [long]$a, [long]$len) {
    $s = 0.0; $k = 0
    for ($i = $a; $i -lt ($a + $len) -and $i -lt $arr.Length; $i++) { if (-not [double]::IsNaN($arr[$i])) { $s += $arr[$i]; $k++ } }
    if ($k -eq 0) { return [double]::NaN }
    return $s / $k
}

# Waits for background program lines, at most $max at a time. $jobs: hashtables with Line [and Cwd];
# each gets Code and Secs. $tick runs every second with the number finished [for the status]; $done runs
# when a job ends, with the job and the number finished so far.
function Invoke-CmdJobs($jobs, [int]$max, [scriptblock]$tick = $null, [scriptblock]$done = $null) {
    $queue = New-Object System.Collections.Generic.Queue[object]
    foreach ($j in $jobs) { $queue.Enqueue($j) }
    $running = New-Object System.Collections.Generic.List[object]
    $finished = 0
    $last = Get-Date
    try {
        while ($queue.Count -gt 0 -or $running.Count -gt 0) {
            while ($running.Count -lt $max -and $queue.Count -gt 0) {
                $j = $queue.Dequeue()
                $j.Started = Get-Date
                $j.Proc = Start-CmdLine $j.Line ([string]$j.Cwd)
                $running.Add($j)
            }
            for ($i = $running.Count - 1; $i -ge 0; $i--) {
                $j = $running[$i]
                if ($j.Proc.HasExited) {
                    $j.Code = $j.Proc.ExitCode
                    $j.Secs = ((Get-Date) - $j.Started).TotalSeconds
                    $running.RemoveAt($i)
                    $finished++
                    if ($null -ne $done) { & $done $j $finished }
                }
            }
            if ($null -ne $tick -and ((Get-Date) - $last).TotalSeconds -ge 1) { & $tick $finished; $last = Get-Date }
            Start-Sleep -Milliseconds 200
        }
    }
    finally { foreach ($j in $running) { Stop-Tree $j.Proc } }
}

# Per-scene CRF: a 4 s sample from the middle of every chunk is encoded fast [preset 10, two CRFs] and
# scored with VMAF against the denoised picture the encoder gets; each chunk's line of quality against CRF gives the CRF that brings
# it to the film's typical quality [Balanced], a little below [Smaller] or above [Better], within the
# profile's CRF +-3. Chunks that band at the higher CRF [CAMBI 5 or more] never go above the profile's CRF.
# Fills Crf in every chunk; returns a one-line summary, or '' when it could not run [CRFs stay as set].
function Invoke-SceneCrf($C, $E) {
    Add-CachedType 'Av1Ivf' $IvfSource
    $t0 = Get-Date
    $base = $C.BaseCrf
    $lo = [math]::Max(1, $base - 3); $hi = [math]::Min(63, $base + 3)
    $offset = @{ smaller = -1.0; balanced = 0.0; better = 1.0 }[$C.Mode]
    $tqFile = Join-Path $C.Dir 'scene_crf.txt'
    $sig = Get-TextHash ($C.Sig + '|' + $C.Mode + '|' + (($C.Chunks | ForEach-Object { [string]$_.Start }) -join ','))
    # an earlier run of the same film and settings: its CRFs are used again
    if (Test-Path -LiteralPath $tqFile) {
        $ln = [System.IO.File]::ReadAllLines($tqFile)
        if ($ln.Count -eq ($C.Chunks.Count + 2) -and $ln[0] -eq $sig) {
            for ($i = 0; $i -lt $C.Chunks.Count; $i++) { $C.Chunks[$i].Crf = $ln[$i + 2].Split(' ')[2] }
            return ($ln[1] + ' [from the earlier run]')
        }
    }
    # rc5: 4 s per chunk [rc4: 8 s took 11 minutes for a 54-minute episode]
    $sampleLen = [long][math]::Round(4 * $C.Rate)
    $ranges = New-Object System.Collections.Generic.List[string]
    $kf = New-Object System.Collections.Generic.List[string]
    $off = 0L
    foreach ($ch in $C.Chunks) {
        $len = $ch.End - $ch.Start + 1
        $L = [math]::Min($len, $sampleLen)
        $sa = $ch.Start + [long][math]::Floor(($len - $L) / 2)
        $ch.SA = $off; $ch.SL = $L
        $ranges.Add(('{0}-{1}' -f $sa, ($sa + $L - 1)))
        if ($off -gt 0) { $kf.Add([string]$off + 'f') }
        $off += $L
    }
    # a full path: vspipe runs the script in the script's own folder, so a bare file name is not found
    $rangeFile = Join-Path $C.Dir 'scene_crf_ranges.txt'
    [System.IO.File]::WriteAllLines($rangeFile, $ranges.ToArray())
    $opts = Set-SvtOpt (Set-SvtOpt (Set-SvtOpt $C.SvtBase '--crf' '') '--preset' '') '--lp' ''
    $tp = 10
    $mp = [regex]::Match($C.SvtBase, '--preset\s+(-?\d+)')
    if ($mp.Success -and [int]$mp.Groups[1].Value -gt 10) { $tp = [int]$mp.Groups[1].Value }
    $kfOpt = ''
    $kft = $kf -join ','
    if ($kf.Count -gt 0 -and $kft.Length -le 6000) { $kfOpt = ' --force-key-frames ' + $kft }
    Out-Line ('   - Per-scene CRF [{0}]: encoding a 4 s sample of each of the {1} chunks at CRF {2} and {3} [preset {4}]...' -f $C.Mode, $C.Chunks.Count, $lo, $hi, $tp)
    $jobs = @()
    foreach ($q in @($lo, $hi)) {
        $line = (Join-Args @($C.VsExe, '-c', 'y4m', '-a', ('rangefile=' + $rangeFile), $C.Vpy, '-')) + ' 2>trial_' + $q + '_vs.txt | ' + (Quote-Cmd $C.Svt) + ' -i stdin --progress 0 ' + $opts + ' --preset ' + $tp + ' --lp 3 --crf ' + $q + ' --film-grain 0' + $kfOpt + ' -b trial_' + $q + '.ivf >nul 2>trial_' + $q + '.log'
        $jobs += @{ Line = $line; Cwd = $C.Dir; Q = $q }
    }
    Invoke-CmdJobs $jobs 2
    foreach ($j in $jobs) {
        $cnt = [Av1Ivf]::Count((Join-Path $C.Dir ('trial_' + $j.Q + '.ivf')))
        if ($j.Code -ne 0 -or $cnt -ne $off) {
            Out-Line ('   - [NOTE] The per-scene CRF trial encode did not work [CRF {0}, {1} of {2} frames], so every chunk keeps CRF {3}. Details: trial_{0}_vs.txt and trial_{0}.log in {4}' -f $j.Q, $cnt, $off, $base, $C.Dir)
            return ''
        }
    }
    Out-Line '   - Scoring the samples against the source [VMAF, banding]...'
    $threads = [math]::Max(2, [math]::Floor([Environment]::ProcessorCount / 2))
    $model = ''
    if ($C.OutW -ge 2560) { $model = 'model=version=vmaf_4k_v0.6.1:' }
    foreach ($cambi in @($true, $false)) {
        $jobs = @()
        foreach ($q in @($lo, $hi)) {
            $feat = ''
            if ($cambi -and $q -eq $hi) { $feat = ':feature=name=cambi' }
            $graph = '[0:v]setpts=PTS-STARTPTS,settb=AVTB,format=yuv420p10le[d];[1:v]setpts=PTS-STARTPTS,settb=AVTB,format=yuv420p10le[r];[d][r]libvmaf=' + $model + 'n_subsample=3:n_threads=' + $threads + $feat + ':log_fmt=json:log_path=trial_' + $q + '.json'
            Remove-Quiet (Join-Path $C.Dir ('trial_' + $q + '.json'))
            # the reference is the picture the encoder gets [denoised]: the grain taken out on purpose must not
            # count as loss, or grainy scenes would get a lower CRF for the wrong reason
            $line = (Join-Args @($C.VsExe, '-c', 'y4m', '-a', ('rangefile=' + $rangeFile), $C.Vpy, '-')) + ' 2>nul | ' + (Join-Args @($C.Ffmpeg, '-hide_banner', '-nostats', '-i', ('trial_' + $q + '.ivf'), '-f', 'yuv4mpegpipe', '-i', '-', '-lavfi', $graph, '-f', 'null', '-')) + ' 2>trial_' + $q + '_score.txt'
            $jobs += @{ Line = $line; Cwd = $C.Dir; Q = $q }
        }
        Invoke-CmdJobs $jobs 2
        $ok = $true
        foreach ($j in $jobs) { if (-not (Test-Path -LiteralPath (Join-Path $C.Dir ('trial_' + $j.Q + '.json')))) { $ok = $false } }
        if ($ok) { break }
        if (-not $cambi) { Out-Line ('   - [NOTE] The samples could not be scored [VMAF], so every chunk keeps CRF {0}.' -f $base); return '' }
    }
    $ra = Read-VmafFrames (Join-Path $C.Dir ('trial_' + $lo + '.json')) $off
    $rb = Read-VmafFrames (Join-Path $C.Dir ('trial_' + $hi + '.json')) $off
    $sumW = 0.0; $sumV = 0.0
    foreach ($ch in $C.Chunks) {
        $vA = Get-MeanRange $ra[0] $ch.SA $ch.SL
        $vB = Get-MeanRange $rb[0] $ch.SA $ch.SL
        $ch.Cambi = Get-MeanRange $rb[1] $ch.SA $ch.SL
        $ch.VBase = [double]::NaN
        if ([double]::IsNaN($vA) -or [double]::IsNaN($vB)) { continue }
        $ch.Slope = [math]::Max(0.15, ($vA - $vB) / ($hi - $lo))
        $ch.VBase = $vB + $ch.Slope * ($hi - $base)
        $w = [double]($ch.End - $ch.Start + 1)
        $sumW += $w; $sumV += $ch.VBase * $w
    }
    if ($sumW -le 0) { Out-Line ('   - [NOTE] No sample got a score, so every chunk keeps CRF {0}.' -f $base); return '' }
    $target = $sumV / $sumW + $offset
    $guard = 0
    $crfSum = 0.0; $crfMin = 99; $crfMax = 0
    $rows = New-Object System.Collections.Generic.List[string]
    foreach ($ch in $C.Chunks) {
        $cv = $base
        if (-not [double]::IsNaN($ch.VBase)) {
            $cv = $base + [int][math]::Round(($ch.VBase - $target) / $ch.Slope)
            $cv = [math]::Max([math]::Max(1, $base - 3), [math]::Min([math]::Min(63, $base + 3), $cv))
            if ($cv -gt $base -and -not [double]::IsNaN($ch.Cambi) -and $ch.Cambi -ge $CambiWarn) { $cv = $base; $guard++ }
        }
        $ch.Crf = [string]$cv
        $crfSum += $cv * ($ch.End - $ch.Start + 1)
        if ($cv -lt $crfMin) { $crfMin = $cv }
        if ($cv -gt $crfMax) { $crfMax = $cv }
        $vt = '-'; if (-not [double]::IsNaN($ch.VBase)) { $vt = $ch.VBase.ToString('0.00', $inv) }
        $bt = '-'; if (-not [double]::IsNaN($ch.Cambi)) { $bt = $ch.Cambi.ToString('0.0', $inv) }
        $rows.Add(('{0} {1} {2} {3} {4}' -f $ch.Start, $ch.End, $cv, $vt, $bt))
    }
    $avg = $crfSum / [double]($C.Chunks[$C.Chunks.Count - 1].End + 1)
    $sum = 'CRF {0}-{1}, {2} on average [profile {3}], aimed at VMAF {4} in the fast samples' -f $crfMin, $crfMax, $avg.ToString('0.0', $inv), $base, $target.ToString('0.0', $inv)
    if ($guard -gt 0) { $sum += (', {0} chunks held at CRF {1} against banding' -f $guard, $base) }
    $sum += (', {0}' -f (Format-Dur ((Get-Date) - $t0).TotalSeconds))
    [System.IO.File]::WriteAllLines($tqFile, [string[]](@($sig, $sum) + $rows.ToArray()))
    return $sum
}

# rc7: the chunks encoded first, spread evenly over the film, so the estimate, the preview reel and the
# quality score come from real chunks a few minutes into the encode. rc8: about every 7th chunk [3 to 16,
# at least as many as run side by side] over the whole film, the end credits included: rc7 left out the
# last 10%, so the credits counted like a busy scene and the size came out 23% too high.
function Get-SampleChunks($chunks, [int]$workers) {
    $n = $chunks.Count
    $want = [int][math]::Round($n / 7.0)
    $want = [math]::Max([math]::Max(3, $workers), $want)
    $want = [math]::Min([math]::Min(16, $n), $want)
    $set = @{}
    for ($i = 0; $i -lt $want; $i++) {
        $k = [int][math]::Floor(($i + 0.5) * $n / $want)
        $k = [math]::Max(0, [math]::Min($n - 1, $k))
        $set[[int]$chunks[$k].N] = $true
    }
    return $set
}

# rc7: one key=value file, read without locking [load.txt is rewritten every 3 s]
function Read-SharedKv([string]$path) {
    $kv = @{}
    try {
        if (-not (Test-Path -LiteralPath $path)) { return $kv }
        $fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
        try { $rd = New-Object System.IO.StreamReader($fs); $txt = $rd.ReadToEnd() } finally { $fs.Close() }
        foreach ($ln in ($txt -split "`r?`n")) { $q = $ln.IndexOf('='); if ($q -gt 0) { $kv[$ln.Substring(0, $q).Trim()] = $ln.Substring($q + 1).Trim() } }
    }
    catch { }
    return $kv
}

# A helper mode in the background with its answer lines kept [its progress is not shown]
function Start-HelperQuiet([string[]]$argv) {
    $all = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $HelperPath) + $argv
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = Join-Args $all
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $Utf8
    $p = [System.Diagnostics.Process]::Start($psi)
    try { $p.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal } catch { }
    return @{ Proc = $p; Out = $p.StandardOutput.ReadToEndAsync(); Err = $p.StandardError.ReadToEndAsync() }
}

# rc7: the sample chunks are finished. The preview reel is the first 15 s of each with its audio; the
# quality score of the same 15 s starts in the background [below normal priority, the encode goes on].
# Returns the scoring job or $null.
function Complete-Samples($C, $E, $samples) {
    $R = $C.Reel
    $dir = Join-Path $C.Dir 'preview'
    Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $list = Join-Path $dir 'concat.txt'
    $ptsFile = Join-Path $dir 'points.txt'
    $pts = New-Object System.Collections.Generic.List[string]
    $n = 0
    $vOff = 0.0; if ($null -ne $R.VOff) { $vOff = [double]$R.VOff }
    foreach ($ch in @($samples | Sort-Object { [long]$_.Start })) {
        $n++
        $sec = $ch.Start / $C.Rate
        # 1.2.0: a whole number of frames, and the audio exactly as long, so the clips join without drifting;
        # the audio is cut at the source time of the chunk's first frame [the video's start in the source
        # counted: a source whose picture starts after its audio put the reel's sound early]
        $nf = [long][math]::Min([double]$ch.Len, [math]::Round(15.0 * $C.Rate))
        $len = $nf / $C.Rate
        $ss = $sec.ToString('0.###', $inv)
        $ssA = ($sec + $vOff).ToString('0.######', $inv)
        $tt = $len.ToString('0.######', $inv)
        $pv = Join-Path $dir ('p_' + $n + '.ivf')
        [void](Invoke-Native $R.Ffmpeg @('-y', '-nostdin', '-v', 'error', '-i', $ch.Ivf, '-frames:v', [string]$nf, '-c', 'copy', '-f', 'ivf', $pv))
        $pts.Add(($ss + ' ' + $ch.Start))
        if (-not (Test-Path -LiteralPath $pv)) { continue }
        $a = Join-Path $dir ('a_' + $n + '.mka')
        if ($R.AudFmt -eq 'copy') { [void](Invoke-Native $R.Ffmpeg @('-y', '-nostdin', '-v', 'error', '-ss', $ssA, '-i', $R.Input, '-t', $tt, '-map', ('0:a:' + $R.AudIdx), '-c:a', 'copy', $a)) }
        else { [void](Invoke-Native $R.Ffmpeg @('-y', '-nostdin', '-v', 'error', '-ss', $ssA, '-i', $R.Input, '-t', $tt, '-map', ('0:a:' + $R.AudIdx), '-c:a', 'libopus', '-b:a', $R.AudBr, '-vbr', 'on', '-frame_duration:a', '20', '-af', $R.AudFilter, $a)) }
        $clip = Join-Path $dir ('clip_' + $n + '.mkv')
        $inA = @()
        if (Test-Path -LiteralPath $a) { $inA = @('-i', $a) }
        [void](Invoke-Native $R.Ffmpeg (@('-y', '-nostdin', '-v', 'error', '-r', $R.Fps, '-i', $pv) + $inA + @('-c', 'copy', $clip)))
        # a quote in a concat list line is written as '\''
        if (Test-Path -LiteralPath $clip) { Add-Line $list ("file '" + $clip.Replace("'", "'\''") + "'") }
    }
    [System.IO.File]::WriteAllLines($ptsFile, $pts.ToArray())
    if (Test-Path -LiteralPath $list) {
        Remove-Quiet $C.ReelPath
        [void](Invoke-Native $R.Ffmpeg @('-y', '-nostdin', '-v', 'error', '-f', 'concat', '-safe', '0', '-i', $list, '-c', 'copy', $C.ReelPath))
        if (Test-Path -LiteralPath $C.ReelPath) { $E.Reel = $C.ReelPath }
    }
    if ($null -eq $C.QualityArgs) { return $null }
    return (Start-HelperQuiet (@('-Mode', 'quality', '-ProbeDir', $dir, '-PointsFile', $ptsFile) + $C.QualityArgs))
}

# rc7: the score lines of the quality mode, into $C.Result [QText, QBand] and $E.QShort
function Read-QualityJob($job, $C, $E) {
    $out = ''
    try { $out = [string]$job.Out.Result } catch { $out = '' }
    foreach ($ln in ($out -split "`r?`n")) {
        $f = $ln.Split('|')
        if ($f[0] -eq 'OK' -and $f.Count -ge 5) {
            $C.Result.QText = '{0} {1} average, worst sample {2} [{3} samples of 15 s, before grain synthesis]' -f $f[1], $f[2], $f[3], $f[4]
            $E.QShort = '{0} {1} / {2}' -f $f[1], $f[2], $f[3]
            if ($f.Count -ge 8 -and $f[5] -ne '-' -and $f[5] -ne '') {
                $E.QShort = '{0} {1}/{2}, band {3}' -f $f[1], $f[2], $f[3], $f[5]
                $C.Result.QBand = 'banding {0} average, worst {1} in sample {2} [CAMBI without grain; under 5 is hard to see]' -f $f[5], $f[6], $f[7]
                if ($f.Count -ge 9 -and $f[8] -ne '-' -and $f[8] -ne '') { $C.Result.QBand = 'banding {0} average, worst {1} in sample {2} [source {3}] [CAMBI without grain; under 5 is hard to see]' -f $f[5], $f[6], $f[7], $f[8] }
            }
        }
    }
}

# rc7: size and time from the chunks finished so far. rc8: every chunk still to do counts with the bits per
# frame of the three sample chunks nearest to it in the film [spread evenly, so together they stand for
# the film, while the nearest ones follow its parts]; rc7 copied the single nearest finished chunk, which
# kept one busy scene's rate for whole stretches. The time is the frames still to do at the speed of the
# last three minutes.
function Update-ChunkEstimate($C, $E, $chunks, [double]$fps, [double]$elapsed, [long]$live, [long]$total) {
    $ref = New-Object System.Collections.Generic.List[int]
    for ($i = 0; $i -lt $chunks.Count; $i++) {
        $ch = $chunks[$i]
        if ($ch.Done -and $ch.Len -gt 0 -and $null -ne $C.Samples -and $C.Samples.ContainsKey([int]$ch.N)) { $ref.Add($i) }
    }
    # without finished samples [an old run], any finished chunk
    if ($ref.Count -eq 0) { for ($i = 0; $i -lt $chunks.Count; $i++) { if ($chunks[$i].Done -and $chunks[$i].Len -gt 0) { $ref.Add($i) } } }
    if ($ref.Count -eq 0) { return }
    $take = [math]::Min(3, $ref.Count)
    $bytes = 0.0
    for ($i = 0; $i -lt $chunks.Count; $i++) {
        $ch = $chunks[$i]
        if ($ch.Done) { $bytes += $ch.Bytes; continue }
        $near = @($ref | Sort-Object { [math]::Abs($_ - $i) } | Select-Object -First $take)
        $nb = 0.0; $nf = 0.0
        foreach ($r in $near) { $nb += $chunks[$r].Bytes; $nf += $chunks[$r].Len }
        if ($nf -gt 0) { $bytes += $ch.Len * ($nb / $nf) }
    }
    $all = $bytes * 1.003 + $C.AudioBytes
    $E.EstGb = ([math]::Round($all / 1GB, 2)).ToString($inv)
    if ($C.SrcBytes -gt 0) { $E.EstPct = [string][math]::Round(100.0 * (1.0 - $all / $C.SrcBytes)) }
    if ($fps -gt 0) {
        $left = [math]::Max(0.0, ($total - $live) / $fps)
        $E.EstTime = '{0} at about {1} fps, {2} left' -f (Format-HM ($elapsed + $left)), $fps.ToString('0.0', $inv), (Format-HM $left)
    }
    $E.EstFrom = ('{0} of {1} chunks' -f @($chunks | Where-Object { $_.Done }).Count, $chunks.Count)
}

# rc7: Auto encodes side by side. Every minute [after 2.5 minutes to settle in, and 2 minutes after a
# change] the last minute decides: CPU under 90%, GPU under 92% and memory to spare start one more encode;
# when the next minute is not at least 4% faster, it goes back and stays there for this film. Little free
# memory takes one away. What limits the speed [CPU, GPU] is written to the log when it changes.
function Step-Workers($ctl, [int]$workers, $win, [double]$fps, [int]$left, $E) {
    $w = $workers
    $ctl.Next = (Get-Date).AddSeconds(60)
    if ($win.N -lt 5 -or $fps -le 0) { return $w }
    $verdict = 'balanced'
    if ($win.Gpu -ge 95) { $verdict = 'the GPU denoise' }
    elseif ($win.Cpu -ge 95) { $verdict = 'the CPU' }
    if ($verdict -ne $ctl.Verdict) {
        $ctl.Verdict = $verdict
        $vt = 'Load: CPU {0}%, GPU {1}% with {2} encodes' -f [math]::Round($win.Cpu), [math]::Round($win.Gpu), $w
        if ($verdict -ne 'balanced') { $vt += (' - ' + $verdict + ' is the limit') }
        Write-Log $E $vt
        $ctl.Notes.Add($vt)
    }
    if (-not $ctl.Auto) { return $w }
    if ($ctl.Probe) {
        $ctl.Probe = $false
        $ctl.Next = (Get-Date).AddSeconds(120)
        if ($fps -lt $ctl.FpsBefore * 1.04) {
            $w--
            $ctl.Locked = $true
            $t = 'One more encode did not help [{0} to {1} fps], back to {2} side by side.' -f $ctl.FpsBefore.ToString('0.0', $inv), $fps.ToString('0.0', $inv), $w
        }
        else { $t = 'One more encode: {0} to {1} fps with {2} side by side.' -f $ctl.FpsBefore.ToString('0.0', $inv), $fps.ToString('0.0', $inv), $w }
        Out-Line ''; Out-Line ('   - ' + $t); Write-Log $E $t; $ctl.Notes.Add($t)
        return $w
    }
    if ($win.Ram -ge 0 -and $win.Ram -lt 1500 -and $w -gt 1) {
        $w--
        $ctl.Locked = $true
        $ctl.Next = (Get-Date).AddSeconds(120)
        $t = 'Little memory left [{0} MB free], so {1} side by side.' -f [math]::Round($win.Ram), $w
        Out-Line ''; Out-Line ('   - ' + $t); Write-Log $E $t; $ctl.Notes.Add($t)
        return $w
    }
    if (-not $ctl.Locked -and $w -lt $ctl.MaxW -and $left -gt $w -and $win.Cpu -ge 0 -and $win.Cpu -lt 90 -and $win.Gpu -lt 92 -and $win.Ram -ge ($ctl.RamPer + 2048)) {
        $ctl.FpsBefore = $fps
        $ctl.Probe = $true
        $w++
        $ctl.Next = (Get-Date).AddSeconds(150)
        $t = 'CPU at {0}% and the GPU at {1}%: trying {2} side by side.' -f [math]::Round($win.Cpu), [math]::Round($win.Gpu), $w
        Out-Line ''; Out-Line ('   - ' + $t); Write-Log $E $t; $ctl.Notes.Add($t)
    }
    if ($w -gt $ctl.Most) { $ctl.Most = $w }
    return $w
}

# The chunk encodes: up to $C.Workers at a time [Auto: more while there is room], each "vspipe | SvtAv1EncApp"
# for its own frames with its own CRF and grain table slice. A chunk is finished when its .ok file names the
# same settings, so a second run keeps every finished chunk. Prints a progress line like SVT-AV1's own [the
# window reads it], writes the progress file for the window title, joins the chunks into $C.Out.
# rc7: the sample chunks go first; when they are done the preview reel, the quality score and the estimate
# come from them, and the question in the window [Encode, Wait, Skip] runs while the encode goes on: Wait
# holds the chunks not started yet, Skip stops the file. Returns @{ Frames; Skipped }.
function Invoke-ChunkEncode($C, $E) {
    Add-CachedType 'Av1Ivf' $IvfSource
    $chunks = $C.Chunks
    $total = [long]($chunks[$chunks.Count - 1].End + 1)
    $rate = $C.Rate
    $staticTbl = ''
    if ($C.Grain -eq 'static') {
        $staticTbl = $C.Table
        if (-not (Test-Ascii $staticTbl)) { $staticTbl = Join-Path $C.Dir 'static.tbl'; Copy-Item -LiteralPath $C.Table -Destination $staticTbl -Force }
    }
    $kfAll = @()
    if ($C.Kf -ne '') { $kfAll = @(($C.Kf -split ',') | ForEach-Object { [long](($_ -replace '[^0-9]', '')) }) }
    $doneFrames = 0L; $doneBytes = 0L; $kept = 0
    $first = New-Object System.Collections.Generic.List[object]
    $rest = New-Object System.Collections.Generic.List[object]
    $samples = New-Object System.Collections.Generic.List[object]
    foreach ($ch in $chunks) {
        $ch.Ivf = Join-Path $C.Dir ($ch.Name + '.ivf')
        $ch.Ok = Join-Path $C.Dir ($ch.Name + '.ok')
        $ch.Prog = Join-Path $C.Dir ($ch.Name + '.p')
        $ch.Len = $ch.End - $ch.Start + 1
        $ch.Sig = Get-TextHash ($C.Sig + '|' + $ch.Start + '|' + $ch.End + '|' + $ch.Crf)
        $ch.Tries = 0
        $ch.Done = $false
        $ch.Bytes = 0L
        $isSample = ($null -ne $C.Samples -and $C.Samples.ContainsKey([int]$ch.N))
        if ($isSample) { $samples.Add($ch) }
        if ((Read-First $ch.Ok) -eq $ch.Sig -and (Test-Path -LiteralPath $ch.Ivf)) {
            $ch.Done = $true
            $ch.Bytes = (Get-Item -LiteralPath $ch.Ivf).Length
            $doneFrames += $ch.Len; $doneBytes += $ch.Bytes; $kept++
            continue
        }
        Remove-Quiet $ch.Ok
        if ($isSample) { $first.Add($ch) } else { $rest.Add($ch) }
    }
    $todo = New-Object System.Collections.Generic.Queue[object]
    foreach ($ch in $first) { $todo.Enqueue($ch) }
    foreach ($ch in $rest) { $todo.Enqueue($ch) }
    if ($kept -gt 0) { Out-Line ('   - {0} of {1} chunks were finished by an earlier run and are kept.' -f $kept, $chunks.Count) }
    if ($samples.Count -gt 0) { Out-Line ('   - {0} chunks spread over the film go first: the estimate, the preview reel and the quality score come from them.' -f $samples.Count) }
    $pendingSamples = $first.Count
    $samplesDone = ($samples.Count -eq 0)
    $startFrames = $doneFrames
    $t0 = Get-Date
    $running = New-Object System.Collections.Generic.List[object]
    $lastShow = [datetime]::MinValue
    $lastEst = [datetime]::MinValue
    $lastLoad = [datetime]::MinValue
    $workers = [math]::Max(1, $C.Workers)
    $ctl = @{ Auto = [bool]$C.Adaptive; Next = (Get-Date).AddSeconds(150); Probe = $false; FpsBefore = 0.0; Locked = $false; MaxW = [math]::Max($workers, [int]$C.MaxWorkers)
        RamPer = [double]$C.RamPer; Verdict = ''; Most = $workers; Notes = (New-Object System.Collections.Generic.List[string]) }
    $C.Result = @{ QText = ''; QBand = ''; SampleGb = ''; SampleTime = ''; SampleSecs = 0.0; Notes = $ctl.Notes; Most = $workers; Start = $workers; Skipped = $false }
    $prog = New-Object System.Collections.Generic.List[object]
    $loads = New-Object System.Collections.Generic.List[object]
    $approving = $false; $hold = $false; $approveT0 = Get-Date
    $qJob = $null
    $skip = $false
    $live = $doneFrames
    $fpsWin = 0.0
    try {
        while ($todo.Count -gt 0 -or $running.Count -gt 0) {
            if (Test-Path -LiteralPath $C.StopFile) { throw 'Stopped.' }
            # the answer from the window [Y go on, N skip the file, H hold the chunks not started yet]
            if ($approving -or $hold) {
                if (Test-Path -LiteralPath $C.AnswerFile) {
                    $a0 = (Read-First $C.AnswerFile).ToUpperInvariant()
                    Remove-Quiet $C.AnswerFile
                    if ($a0 -eq 'N') { $skip = $true; break }
                    if ($a0 -eq 'H') {
                        if (-not $hold) { Out-Line ''; Out-Line '   - Holding: the chunks already running finish, no new ones start until you press Encode or Skip file.' }
                        $hold = $true; $E.Approve = 'held'; Write-Status $E
                    }
                    else {
                        if ($hold) {
                            Out-Line ''; Out-Line '   - Going on.'
                            # the held minutes would look like a slow encode to Auto side by side
                            $ctl.Next = (Get-Date).AddSeconds(150); $ctl.Probe = $false
                        }
                        $hold = $false; $approving = $false; $E.Approve = ''; Write-Status $E
                    }
                }
                elseif ($approving -and -not $hold -and ((Get-Date) - $approveT0).TotalSeconds -gt $C.AutoWait) { $approving = $false; $E.Approve = ''; Write-Status $E }
            }
            while (-not $hold -and $running.Count -lt $workers -and $todo.Count -gt 0) {
                $ch = $todo.Dequeue()
                $ch.Tries++
                Remove-Quiet $ch.Ivf; Remove-Quiet $ch.Prog
                $o = $C.SvtBase
                if ($ch.Crf -ne '') { $o = Set-SvtOpt $o '--crf' $ch.Crf }
                if ($C.Grain -eq 'plan') {
                    $tbl = Join-Path $C.Dir ($ch.Name + '.tbl')
                    $f2t = 10000000.0 / $rate
                    if (Write-GrainSlice $C.Table $tbl ([long][math]::Round($ch.Start * $f2t)) ([long][math]::Round(($ch.End + 1) * $f2t))) { $o += ' --film-grain 1 --film-grain-denoise 0 --fgs-table "' + $tbl + '"' }
                }
                elseif ($C.Grain -eq 'static') { $o += ' --film-grain 1 --film-grain-denoise 0 --fgs-table "' + $staticTbl + '"' }
                elseif ($C.Grain -ne '') { $o += ' ' + $C.Grain }
                $kfc = @($kfAll | Where-Object { $_ -gt $ch.Start -and $_ -le $ch.End } | ForEach-Object { [string]($_ - $ch.Start) + 'f' })
                if ($kfc.Count -gt 0) { $o += ' --force-key-frames ' + ($kfc -join ',') }
                $line = (Join-Args @($C.VsExe, '-c', 'y4m', '-s', [string]$ch.Start, '-e', [string]$ch.End, '-a', ('start=' + $ch.Start), '-a', ('end=' + $ch.End), '-a', ('progress=' + $ch.Prog), $C.Vpy, '-')) + ' 2>' + (Quote-Cmd (Join-Path $C.Dir ($ch.Name + '_vs.txt'))) + ' | ' + (Quote-Cmd $C.Svt) + ' -i stdin --progress 0 ' + $o + ' -b ' + (Quote-Cmd $ch.Ivf) + ' >nul 2>' + (Quote-Cmd (Join-Path $C.Dir ($ch.Name + '.log')))
                $ch.Proc = Start-CmdLine $line $C.Dir
                $running.Add($ch)
            }
            for ($i = $running.Count - 1; $i -ge 0; $i--) {
                $ch = $running[$i]
                if (-not $ch.Proc.HasExited) { continue }
                $running.RemoveAt($i)
                $cnt = -1
                if ($ch.Proc.ExitCode -eq 0) { $cnt = [Av1Ivf]::Count($ch.Ivf) }
                if ($cnt -gt 0) {
                    if ($cnt -ne $ch.Len) { Write-Log $E ('Chunk {0}: {1} frames, {2} expected' -f $ch.N, $cnt, $ch.Len) }
                    [System.IO.File]::WriteAllText($ch.Ok, ($ch.Sig + "`r`n" + $cnt))
                    $ch.Done = $true
                    $ch.Bytes = (Get-Item -LiteralPath $ch.Ivf).Length
                    $doneFrames += $ch.Len; $doneBytes += $ch.Bytes
                    if ($null -ne $C.Samples -and $C.Samples.ContainsKey([int]$ch.N)) { $pendingSamples-- }
                    continue
                }
                $msg = ''
                $lg = Join-Path $C.Dir ($ch.Name + '.log')
                if (Test-Path -LiteralPath $lg) {
                    $sl = @([System.IO.File]::ReadAllLines($lg))
                    $er = @($sl | Where-Object { $_ -match '(?i)error' } | Select-Object -First 1)
                    if ($er.Count -gt 0) { $msg = $er[0] } elseif ($sl.Count -gt 0) { $msg = $sl[$sl.Count - 1] }
                }
                if ($msg.Trim() -eq '') { $msg = 'the encoder stopped without a message' }
                Write-Log $E ('Chunk {0} failed [try {1}]: {2}' -f $ch.N, $ch.Tries, $msg)
                if ($ch.Tries -lt 2) { Out-Line ''; Out-Line ('   [WARNING] Chunk {0} failed, trying it once more: {1}' -f $ch.N, $msg); $todo.Enqueue($ch); continue }
                throw ('Chunk {0} of {1} failed twice: {2} [details in {3}]' -f $ch.N, $chunks.Count, $msg, $lg)
            }
            # the samples are finished: preview reel, quality score, the first estimate and the question
            if (-not $samplesDone -and $pendingSamples -le 0) {
                $samplesDone = $true
                $C.Result.SampleSecs = ((Get-Date) - $t0).TotalSeconds
                Out-Line ''
                Out-Line ('   - The {0} sample chunks are done after {1}: making the preview reel...' -f $samples.Count, (Format-Dur $C.Result.SampleSecs))
                try { $qJob = Complete-Samples $C $E $samples } catch { Write-Log $E ('Preview reel: ' + $_.Exception.Message) }
                # rc8: the speed of the frames really done [the running chunks too] over the last minutes; rc7 counted
                # finished chunks only and started from 62 fps when the encode was doing 74
                $el = ((Get-Date) - $t0).TotalSeconds
                $sf = $fpsWin
                if ($sf -le 0 -and $el -gt 0) { $sf = ($live - $startFrames) / $el }
                Update-ChunkEstimate $C $E $chunks $sf $el ([math]::Max($live, $doneFrames)) $total
                $C.Result.SampleGb = $E.EstGb; $C.Result.SampleTime = $E.EstTime
                Out-Line '--------------------------------------------------------------------'
                if ($E.EstPct -ne '') { Out-Line ('[ESTIMATE] Final size: ~{0} GB, {1}% smaller than the source [from {2} finished chunks, with the audio; it gets closer as chunks finish]' -f $E.EstGb, $E.EstPct, @($chunks | Where-Object { $_.Done }).Count) }
                else { Out-Line ('[ESTIMATE] Final size: ~{0} GB [from the finished chunks, with the audio]' -f $E.EstGb) }
                Out-Line ('[ESTIMATE] Video encode time: ~' + $E.EstTime)
                if ($E.Reel -ne '') { Out-Line ('[PREVIEW]  Playable reel: "' + $E.Reel + '"') }
                if ($null -ne $qJob) { Out-Line '[QUALITY]  Scoring the samples in the background...' }
                Out-Line '--------------------------------------------------------------------'
                Write-Log $E ('Estimate: ~{0} GB [{1}% smaller], ~{2} [from {3} sample chunks after {4}]' -f $E.EstGb, $E.EstPct, $E.EstTime, $samples.Count, (Format-Dur $C.Result.SampleSecs))
                if ($C.Approve) {
                    Remove-Quiet $C.AnswerFile
                    $approving = $true; $approveT0 = Get-Date
                    $E.Approve = 'wait'
                    Out-Line ('The encode goes on. In the window: Skip file stops it, Wait holds the chunks not started yet [the question closes by itself in {0} s].' -f $C.AutoWait)
                }
                Write-Status $E
            }
            if ($null -ne $qJob -and $qJob.Proc.HasExited) {
                Read-QualityJob $qJob $C $E
                if ($C.Result.QText -ne '') { Out-Line ''; Out-Line ('[QUALITY]  ' + $C.Result.QText); Write-Log $E ('Quality:  ' + $C.Result.QText) }
                if ($C.Result.QBand -ne '') { Out-Line ('[BANDING]  ' + $C.Result.QBand); Write-Log $E ('Banding:  ' + $C.Result.QBand) }
                $qJob = $null
                Write-Status $E
            }
            # the load meter [the watcher writes it every 3 s]: CPU, GPU and free memory of the last ten minutes
            if (((Get-Date) - $lastLoad).TotalSeconds -ge 3 -and $C.LoadFile -ne '') {
                $lastLoad = Get-Date
                $kv = Read-SharedKv $C.LoadFile
                if ($kv.Count -gt 0) {
                    $ram = -1.0; if ([string]$kv['ram'] -ne '') { $ram = To-Num $kv['ram'] }
                    $loads.Add(@((Get-Date), (To-Num $kv['cpu']), (To-Num $kv['gpu']), $ram))
                    while ($loads.Count -gt 0 -and ((Get-Date) - $loads[0][0]).TotalSeconds -gt 600) { $loads.RemoveAt(0) }
                }
            }
            if (((Get-Date) - $lastShow).TotalSeconds -ge 2) {
                $lastShow = Get-Date
                $live = $doneFrames; $bytes = $doneBytes
                foreach ($ch in $running) {
                    $ms = [regex]::Matches((Read-Tail $ch.Prog), 'out_time_us=(\d+)')
                    if ($ms.Count -gt 0) { $live += [math]::Max(0, [math]::Min($ch.Len, [long]([double]$ms[$ms.Count - 1].Groups[1].Value / 1000000.0 * $rate) - $ch.Start)) }
                    try { if (Test-Path -LiteralPath $ch.Ivf) { $bytes += (Get-Item -LiteralPath $ch.Ivf).Length } } catch { }
                }
                $el = ((Get-Date) - $t0).TotalSeconds
                $fps = 0.0; if ($el -gt 0) { $fps = ($live - $startFrames) / $el }
                # speed of the last three minutes [the estimate] and of the last minute [Auto side by side]
                $prog.Add(@((Get-Date), $live))
                while ($prog.Count -gt 2 -and ((Get-Date) - $prog[0][0]).TotalSeconds -gt 180) { $prog.RemoveAt(0) }
                $fpsWin = $fps
                $sp = ((Get-Date) - $prog[0][0]).TotalSeconds
                if ($sp -ge 30) { $fpsWin = ($live - $prog[0][1]) / $sp }
                $kbps = 0.0; if ($live -gt 0) { $kbps = $bytes * 8.0 / 1000.0 / ($live / $rate) }
                try { [System.IO.File]::WriteAllText($C.VidProg, ('out_time_us=' + [long]($live / $rate * 1000000.0) + "`r`n")) } catch { }
                $ts = [timespan]::FromSeconds([math]::Round($el))
                $fin = @($chunks | Where-Object { $_.Done }).Count
                $tail = ''
                if ($hold) { $tail = ', holding' }
                Out-Part (('Encoding: {0}/{1} Frames @ {2} fps | {3} kb/s | Size: {4} MB | Time: {5}:{6:00}:{7:00} | chunks {8}/{9}, {10} running{11}' -f $live, $total, $fps.ToString('0.00', $inv), $kbps.ToString('0.00', $inv), ($bytes / 1MB).ToString('0.00', $inv), [math]::Floor($ts.TotalHours), $ts.Minutes, $ts.Seconds, $fin, $chunks.Count, $running.Count, $tail) + "`r")
                if ($samplesDone -and $samples.Count -gt 0 -and ((Get-Date) - $lastEst).TotalSeconds -ge 10) {
                    $lastEst = Get-Date
                    Update-ChunkEstimate $C $E $chunks $fpsWin $el $live $total
                    Write-Status $E
                }
            }
            # Auto side by side, and the verdict on what limits the speed
            if (-not $hold -and (Get-Date) -ge $ctl.Next -and $loads.Count -gt 0) {
                $win = @{ Cpu = 0.0; Gpu = 0.0; Ram = -1.0; N = 0 }
                $rmin = [double]::MaxValue
                foreach ($l in $loads) {
                    if (((Get-Date) - $l[0]).TotalSeconds -gt 60) { continue }
                    $win.N++; $win.Cpu += $l[1]; $win.Gpu += $l[2]
                    if ($l[3] -ge 0 -and $l[3] -lt $rmin) { $rmin = $l[3] }
                }
                if ($win.N -gt 0) { $win.Cpu /= $win.N; $win.Gpu /= $win.N }
                if ($rmin -lt [double]::MaxValue) { $win.Ram = $rmin }
                # speed of the last minute
                $f60 = $fpsWin
                $old = $null
                foreach ($pp in $prog) { if (((Get-Date) - $pp[0]).TotalSeconds -le 62) { $old = $pp; break } }
                if ($null -ne $old) { $spn = ((Get-Date) - $old[0]).TotalSeconds; if ($spn -ge 30) { $f60 = ($live - $old[1]) / $spn } }
                $workers = Step-Workers $ctl $workers $win $f60 $todo.Count $E
            }
            Start-Sleep -Milliseconds 300
        }
    }
    finally {
        foreach ($ch in $running) { Stop-Tree $ch.Proc }
        if ($null -ne $qJob) { Stop-Tree $qJob.Proc }
        if ($E.Approve -ne '') { $E.Approve = ''; Write-Status $E }
    }
    $C.Result.Most = $ctl.Most
    Out-Line ''
    if ($skip) { $C.Result.Skipped = $true; return @{ Frames = 0; Skipped = $true } }
    $frames = [Av1Ivf]::Join([string[]]@($chunks | ForEach-Object { $_.Ivf }), $C.Out)
    if ($frames -ne $total) { Write-Log $E ('Joined {0} frames, the script has {1}' -f $frames, $total) }
    return @{ Frames = $frames; Skipped = $false }
}

# ---------------------------------------------------------------------------------------------
# The job
# ---------------------------------------------------------------------------------------------
function Invoke-Engine {
    try { [Console]::OutputEncoding = $Utf8 } catch { }
    $J = Read-CmdVars $Job
    $qn = [int](To-Num ([string]$J['QN']))
    if ($qn -le 0) { return }
    $cfg = Get-EffectiveConfig $AppRoot
    if (-not (Test-Path -LiteralPath ([string]$cfg['DIR_TABLES']))) { $cfg['DIR_TABLES'] = Join-Path $AppRoot 'tables' }
    New-Item -ItemType Directory -Force -Path ([string]$cfg['DIR_TABLES']) | Out-Null
    $jobDir = [string]$J['JOB_DIR']
    $S = @{
        Cfg = $cfg; JobDir = $jobDir; QN = $qn; CpuMode = [string]$J['CPU_MODE']; Approve = ([string]$J['APPROVE'] -eq '1')
        AnalyseOnly = ([string]$J['ANALYSE_ONLY'] -eq '1'); AutoWait = [int](To-Num ([string]$cfg['AUTO_WAIT']))
        RunFlag = (Join-Path $jobDir 'run.flag'); WatchInfo = (Join-Path $jobDir 'watch.txt'); VidProg = (Join-Path $jobDir 'vprog.txt')
        Results = (Join-Path $jobDir 'results.txt'); StatusFile = (Join-Path $jobDir 'status.txt'); StopFile = (Join-Path $jobDir 'stop.flag')
        Quality = ([string]$cfg['QUALITY'] -ne '0'); PlanExtra = [string]$cfg['PLAN_EXTRA']; KnlmDevice = [string]$cfg['KNLM_DEVICE']
        TableDir = [string]$cfg['DIR_TABLES']; SvtDefault = [string]$cfg['SVT_EXE']
    }
    if ($S.AutoWait -le 0) { $S.AutoWait = 60 }
    if ($S.CpuMode -eq '') { $S.CpuMode = 'max' }
    if ($S.KnlmDevice -eq '') { $S.KnlmDevice = '0' }
    try { $S.Ffmpeg = Get-Tool 'ffmpeg'; $S.Ffprobe = Get-Tool 'ffprobe' }
    catch { Out-Line '[ERROR] ffmpeg and ffprobe were not found. Open Setup and updates.'; return }
    $filters = [string](Invoke-Native $S.Ffmpeg @('-hide_banner', '-filters')).Out
    $S.HasZscale = $filters -match '\szscale\s'
    $S.HasVmaf = $filters -match '\slibvmaf\s'
    $S.Parallel = [string]$cfg['ENC_PARALLEL']
    # VapourSynth with KNLMeansCL [GPU denoise]: without it, a file that needs denoising stops with the reason
    $vt = Test-VapourSynth ([string]$cfg['VSPIPE'])
    $S.HasVs = [bool]$vt[0]
    $S.VsExe = ''; $S.VsNote = ''
    if ($S.HasVs) { $S.VsExe = [string]$vt[1] } else { $S.VsNote = [string]$vt[1] }
    # rc7: the GPU decodes the source when Settings > Test GPU decode passed on this PC. rc8: per codec, set
    # for each file [Get-HwDecFor]
    $S.HwMode = [string]$cfg['HW_DECODE']
    $S.HwTest = [string]$cfg['HW_DECODE_TEST']
    $S.HwDec = 0

    # CPU enforcer and the load meter run in the background for the whole queue
    [System.IO.File]::WriteAllText($S.RunFlag, '')
    $watch = Invoke-Helper @('-Mode', 'watch', '-FlagFile', $S.RunFlag, '-InfoFile', $S.WatchInfo, '-ProgressFile', $S.VidProg, '-CpuMode', $S.CpuMode) -Background

    for ($qi = 1; $qi -le $qn; $qi++) {
        try { Invoke-EngineFile $S $J $qi }
        catch {
            # anything unexpected fails this file with the reason, and the queue goes on
            $why = Clean-Text $_.Exception.Message
            Out-Line ('[ERROR] ' + $why)
            Add-Line $S.Results ('FAIL|' + [System.IO.Path]::GetFileNameWithoutExtension([string]$J['Q_' + $qi]) + '|the engine stopped on this file: ' + $why)
            try { [System.IO.File]::AppendAllText((Join-Path $AppRoot 'logs\crash.log'), ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ENGINE  ' + $_.Exception.ToString() + "`r`n" + $_.InvocationInfo.PositionMessage + "`r`n")) } catch { }
        }
    }

    # the queue is finished
    Remove-Quiet $S.RunFlag
    Remove-Quiet $S.WatchInfo
    Write-Status @{ StatusFile = $S.StatusFile; QI = ''; QN = $S.QN; Base = ''; Stage = 'finished'; Detail = ''; EstGb = ''; EstPct = ''; EstTime = ''; Reel = ''; TotalSecText = ''; Fps = ''; AudioKbps = ''; QShort = '' }
    Start-Sleep -Seconds 1
    $nOk = 0; $nFail = 0; $nSkip = 0
    Out-Line ''
    Out-Line '===================================================================='
    Out-Line 'QUEUE FINISHED'
    Out-Line '===================================================================='
    if (Test-Path -LiteralPath $S.Results) {
        foreach ($ln in [System.IO.File]::ReadAllLines($S.Results, [System.Text.Encoding]::UTF8)) {
            $f = $ln.Split('|')
            if ($f.Count -lt 3) { continue }
            switch ($f[0]) {
                'OK' { $nOk++; $extra = ''; if ($f.Count -ge 4) { $extra = ', ' + $f[3] }; Out-Line ('  [OK]   {0}  -  {1}{2}' -f $f[1], $f[2], $extra) }
                'FAIL' { $nFail++; Out-Line ('  [FAIL] {0}  -  {1}' -f $f[1], $f[2]) }
                'SKIP' { $nSkip++; Out-Line ('  [SKIP] {0}  -  {1}' -f $f[1], $f[2]) }
                'PLAN' { $nOk++; Out-Line ('  [PLAN] {0}  -  {1}' -f $f[1], $f[2]) }
            }
        }
    }
    Out-Line '===================================================================='
    Invoke-Helper @('-Mode', 'notify', '-Title', ('RazAV1 v' + $AppVersion), '-Text', ('{0} finished, {1} failed, {2} skipped' -f $nOk, $nFail, $nSkip)) -Capture | Out-Null
    # sleep or shut down when the queue is done: the window runs that countdown, with a Cancel button.
    # The watch job ends by itself now that run.flag is gone [it puts the priorities back first].
    $null = $watch
}

# ---------------------------------------------------------------------------------------------
# One file, start to finish
# ---------------------------------------------------------------------------------------------
function Invoke-EngineFile($S, $J, [int]$qi) {
    $input0 = [string]$J['Q_' + $qi]
    if (Test-Path -LiteralPath $S.StopFile) { Add-Line $S.Results ('SKIP|' + $input0 + '|stopped before it started'); return }
    # never encode with blank settings: a missing or unreadable item file stops this file
    $itemFile = Join-Path $S.JobDir ('item_' + $qi + '.cmd')
    $P = Read-CmdVars $itemFile
    if ([string]$P['S_SRC'] -eq '') {
        Out-Line ('[ERROR] The settings for this file could not be read: "' + $itemFile + '"')
        Out-Line '        Check that your antivirus did not block or remove it, then start again.'
        Add-Line $S.Results ('FAIL|' + $input0 + '|its settings file could not be read [antivirus?]: ' + $itemFile)
        return
    }
    # a value from the item file, or $d when it is blank. A profile key the item file does not have at all
    # [an older window] gets the profile default from core; a blank one stays blank [preset, keyint...].
    $pv = {
        param($k, $d = '')
        if (-not $P.ContainsKey($k) -and $k.StartsWith('PF_')) { $pd = [string]$ProfileDefaults[$k.Substring(3)]; if ($pd -ne '') { return $pd } }
        $v = [string]$P[$k]
        if ($v -eq '') { return $d }
        return $v
    }
    # 1.2.0: a list setting of the one table [$ItemChoices], checked against its allowed values
    $pc = { param($k) Get-Choice $k (& $pv ('PF_' + $k) '') }

    $E = @{
        P = $P; QI = $qi; QN = $S.QN; Input = $input0; Ffmpeg = $S.Ffmpeg; Ffprobe = $S.Ffprobe
        StatusFile = $S.StatusFile; Results = $S.Results; Log = ''; Stage = 'analysing'; Detail = ''; Reel = ''
        EstGb = 'N/A'; EstPct = ''; EstTime = 'N/A'; TotalSecText = ''; TotalSec = 7200.0; Fps = ''; AudioKbps = ''; QShort = ''
        Approve = ''; EstFrom = ''; AudioFiles = ''
    }
    # every file can use its own encoder [SVT-AV1, -Essential or -HDR]
    $svt = & $pv 'S_SVT_EXE' $S.SvtDefault
    $encName = & $pv 'S_ENC_NAME' 'SVT-AV1'
    if (-not (Test-Path -LiteralPath $svt)) { Add-Result $E ('FAIL|' + $input0 + '|' + $encName + ' is not installed: open Setup and updates'); return }
    $outDir = [System.IO.Path]::GetDirectoryName($input0)
    $base = [System.IO.Path]::GetFileNameWithoutExtension($input0)
    $inExt = [System.IO.Path]::GetExtension($input0)
    $E.Base = $base
    # output folder from the Output tab [blank = next to the source]; work files go there too
    $od = & $pv 'PF_out_dir'
    if ($od -ne '') {
        $outDir = $od
        try { New-Item -ItemType Directory -Force -Path $outDir | Out-Null } catch { }
        if (-not (Test-Path -LiteralPath $outDir)) { Add-Result $E ('FAIL|' + $input0 + '|cannot create the output folder ' + $outDir); return }
    }
    $stem = Join-Path $outDir $base
    $audFmt = Get-Choice 'audio_format' $P['PF_audio_format']
    $rawVideo = $stem + '_temp_raw.ivf'
    $rawAudio = $stem + '_temp_audio.opus'
    if ($audFmt -eq 'copy') { $rawAudio = $stem + '_temp_audio.mka' }
    $reelPath = $stem + '_preview_reel.mkv'
    $audioStatus = $stem + '_audio.status'
    $audioProg = $stem + '_audio.progress'
    $rawAudio2 = $stem + '_temp_audio2.opus'
    $audio2Status = $stem + '_audio2.status'
    $audio2Prog = $stem + '_audio2.progress'
    $resumeFile = $stem + '_resume.txt'
    $adaptDir = $stem + '_plan'
    if (-not (Test-Path -LiteralPath (Join-Path $adaptDir 'plan.csv')) -and (Test-Path -LiteralPath ($stem + '_v4.2_plan\plan.csv'))) { $adaptDir = $stem + '_v4.2_plan' }
    $sSubs = & $pv 'S_SUBS' '0'
    $subSel = & $pv 'SUB_SEL'
    $subFiles = Read-SubFiles (& $pv 'SUB_FILES')
    $subNoOcr = @(([string](& $pv 'SUB_NOOCR')).Split(',') | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ })
    $ocrAi = & $pv 'OCR_AI' '0'
    $ocrTess = & $pv 'OCR_TESS' '0'
    $ocrHeavy = & $pv 'OCR_HEAVY' '0'
    $subsText = 'dropped'
    if ($sSubs -eq '1') { $subsText = 'all tracks kept, plus font attachments' }
    if ($subSel -ne '') { $subsText = 'selected tracks kept, plus font attachments' }
    $durs = @{ Crop = '-'; Plan = '-'; Probes = '-'; Video = '-'; Finish = '-' }
    $tA0 = Get-Date
    $cpuText = 'max  [AboveNormal priority, EcoQoS off, all cores]'
    if ($S.CpuMode -eq 'normal') { $cpuText = 'normal  [EcoQoS off, normal priority]' }
    if ($S.CpuMode -eq 'low') { $cpuText = 'low  [BelowNormal priority, the PC stays smooth]' }
    $audioJob = $null; $audio2Job = $null; $indexJob = $null
    $audioEarly = $false; $fileOk = $false
    $probeDir = ''
    $failReason = ''
    $R7 = $null

    Set-Title ('[{0}/{1}] Analysing - {2}' -f $qi, $S.QN, $base)
    Write-Status $E
    Out-Line '===================================================================='
    Out-Line ('[{0}/{1}] Analysing: "{2}"' -f $qi, $S.QN, $base)
    Out-Line '===================================================================='
    try {
        if (-not (Test-Path -LiteralPath $input0)) { throw 'Input file not found.' }
        $dr = Invoke-Native $S.Ffprobe @('-v', 'error', '-show_entries', 'format=duration', '-of', 'default=nokey=1:noprint_wrappers=1', $input0)
        $dt = ([string]$dr.Out).Trim()
        if ($dt -match '^[0-9]+(\.[0-9]+)?$') { $E.TotalSecText = $dt; $E.TotalSec = [double]::Parse($dt, $inv) } else { $E.TotalSecText = '7200'; $E.TotalSec = 7200.0 }
        # rc8: GPU decode per codec of this source
        $vCodec = ''
        try { $vCodec = ([string](Invoke-Native $S.Ffprobe @('-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=codec_name', '-of', 'default=nokey=1:noprint_wrappers=1', $input0)).Out).Trim() } catch { $vCodec = '' }
        $S.HwDec = Get-HwDecFor $S.HwMode $S.HwTest $vCodec

        # the item file carries what the window read from the source; ffprobe only runs without it
        $siKind = & $pv 'SI_KIND'; $siMdcv = & $pv 'SI_MDCV' '-'; $siCll = & $pv 'SI_CLL' '-'; $siText = & $pv 'SI_TEXT'
        if ($siText -eq '') {
            try { $si = Get-SourceInfo $input0; $siKind = [string]$si.Kind; $siMdcv = [string]$si.Mdcv; $siCll = [string]$si.Cll; $siText = [string]$si.Text }
            catch { $siKind = 'SDR'; $siText = 'unknown [the source could not be read]' }
        }
        if ($siKind -eq '') { $siKind = 'SDR' }
        $ew = Get-EffectiveWorkflow ([int](To-Num (& $pv 'S_SRC' '1'))) $siKind
        $src = [int]$ew[0]
        Out-Line ('   - Source: ' + $siText)
        if ($ew[2] -ne '') { throw $ew[2] }
        if ($ew[1] -ne '') { Out-Line ('   - [NOTE] ' + $ew[1]) }
        if ($src -eq 4 -and -not $S.HasZscale) { throw 'This ffmpeg build has no zscale [libzimg] filter, which the HDR tonemap needs.' }
        $E.Src = $src

        $denoiser = Get-Choice 'denoiser' $P['PF_denoiser']
        $isKnlm = ($denoiser -ne 'none')
        $wfNames = @('', '1080p Movie', '1080p TV Episode', '4K SDR to 1080p', '4K HDR to 1080p SDR', 'Anime', '4K SDR to 4K SDR', '4K HDR to 4K HDR10')
        $wfName = $wfNames[[math]::Min(7, [math]::Max(1, $src))]

        # ---- the main and the optional second audio track ----
        $audIdx = [int](To-Num (& $pv 'AUD_IDX' '-1'))
        $audLang = & $pv 'AUD_LANG' 'und'
        $aud2Idx = [int](To-Num (& $pv 'AUD2_IDX' '-1'))
        $aud2Lang = & $pv 'AUD2_LANG' 'und'
        $resume = ((Test-Path -LiteralPath $resumeFile) -and (Test-Path -LiteralPath $rawVideo))
        $finalOutput = ''; $encNote = ''
        if ($resume) {
            $rl = @([System.IO.File]::ReadAllLines($resumeFile, [System.Text.Encoding]::UTF8)) + @('', '', '', '', '', '', '', '')
            $finalOutput = $rl[0].Trim()
            if ($finalOutput -eq '') { $resume = $false; Remove-Quiet $rawVideo }
            else {
                $E.Fps = $rl[1].Trim(); $audIdx = [int](To-Num $rl[2]); $audLang = $rl[3].Trim(); $encNote = $rl[4].Trim()
                if ($rl[5].Trim() -ne '') { $aud2Idx = [int](To-Num $rl[5]); $aud2Lang = $rl[6].Trim() }
            }
        }
        if (-not $resume) { Remove-Quiet $resumeFile }
        if ($audIdx -lt 0) { throw 'The file has no audio track.' }
        $A = Get-AudioPlan $E $audIdx $audFmt
        # rc10: Auto channels: a 5.1 result is checked for real surround while the audio encodes; the stereo
        # version is ready for when it is not
        $A.Stereo = $null
        if ($audFmt -ne 'copy' -and (Get-Choice 'audio_channels' $P['PF_audio_channels']) -eq 'auto' -and $A.Ch -eq 6) { $A.Stereo = Get-AudioPlan $E $audIdx $audFmt 'stereo' }
        $E.AudioKbps = [string]$A.Kbps
        $estAkbps = $A.Kbps
        $a2On = $false; $A2 = $null
        $sec = Get-Choice 'audio_second' $P['PF_audio_second']
        if ($sec -ne 'off') {
            if ($aud2Idx -eq $audIdx) { $aud2Idx = -1 }
            if ($aud2Idx -lt 0) { Out-Line '   - Second audio track: there is no track in another language, so the file gets one audio track.' }
            else {
                $f2 = $audFmt; if ($sec -eq 'copy') { $f2 = 'copy' }
                $A2 = Get-AudioPlan $E $aud2Idx $f2
                $A2.Stereo = $null
                if ($f2 -ne 'copy' -and (Get-Choice 'audio_channels' $P['PF_audio_channels']) -eq 'auto' -and $A2.Ch -eq 6) { $A2.Stereo = Get-AudioPlan $E $aud2Idx $f2 'stereo' }
                $rawAudio2 = $stem + '_temp_audio2.opus'
                if ($f2 -eq 'copy') { $rawAudio2 = $stem + '_temp_audio2.mka' }
                $estAkbps = $A.Kbps + $A2.Kbps
                $a2On = $true
            }
        }

        # 1.2.0: where the video and the audio start in the source. The audio is muxed with the same distance to
        # the first frame [a track that starts 0.3 s after the picture stays 0.3 s after it], and the preview
        # reel cuts its audio at the time of each chunk's first frame.
        $fStart = Get-StartTime $E
        $vStart = Get-StartTime $E 'v:0'
        $aOff = 0.0; $a2Off = 0.0
        if ($audIdx -ge 0) { $aOff = (Get-StartTime $E ('a:' + $audIdx)) - $vStart }
        if ($a2On) { $a2Off = (Get-StartTime $E ('a:' + $aud2Idx)) - $vStart }
        foreach ($o in @(@($aOff, 'The audio'), @($a2Off, 'The second audio track'))) {
            $ms = [math]::Round(1000 * [double]$o[0])
            if ([math]::Abs($ms) -ge 5 -and [math]::Abs([double]$o[0]) -le 30) {
                $side = 'after'; if ($ms -lt 0) { $side = 'before' }
                Out-Line ('   - {0} starts {1} ms {2} the picture in the source: kept that way in the output.' -f $o[1], [math]::Abs($ms), $side)
            }
        }

        # rc10: image subtitles [PGS] to text, in the background while the film encodes
        $ocrJob = $null; $ocrDir = $stem + '_ocr'; $ocrSrt = @{}; $subStreams = @{}; $subSelInfo = $null
        $ocrMode = & $pc 'sub_ocr'
        if (-not $S.AnalyseOnly -and ($sSubs -eq '1' -or $subSel -ne '')) {
            $subStreams = Get-SubStreams $S.Ffprobe $input0
            $subSelInfo = Read-SubSel $subSel $sSubs $subStreams
            if ($subFiles.Count -gt 0) {
                $subsText += (', {0} text file(s) from next to the film' -f $subFiles.Count)
                foreach ($fk in @($subFiles.Keys | Sort-Object)) {
                    $sfName = [System.IO.Path]::GetFileName([string]$subFiles[$fk].Path)
                    # rc13: a file in an old encoding [Windows-1250, ISO-8859-2, broken letters saved as UTF-8...]
                    # goes into the film as UTF-8, from a converted copy; the file next to the film stays as it is
                    $fixNote = ''
                    try {
                        $fx = Get-SubTextFix ([string]$subFiles[$fk].Path) ([string]$subFiles[$fk].Lang)
                        if ($fx.Changed -and $fx.Text.Trim() -ne '') {
                            $subDir = $stem + '_subs'
                            New-Item -ItemType Directory -Force -Path $subDir | Out-Null
                            $conv = Join-Path $subDir ('file_' + $fk + '.srt')
                            [System.IO.File]::WriteAllText($conv, $fx.Text, (New-Object System.Text.UTF8Encoding($false)))
                            $subFiles[$fk].Path = $conv
                            $fixNote = ', ' + $fx.Note
                            Write-Log $E ('Subtitle file ' + $sfName + ': ' + $fx.Note)
                        }
                    }
                    catch { }
                    Out-Line ('   - Subtitle file: ' + $sfName + ' [' + $subFiles[$fk].Lang + ', "' + $subFiles[$fk].Title + '"' + $fixNote + ']')
                }
            }
            # rc11: a picture track with its own text file next to the film is not read again
            $ocrList = @()
            if ($ocrMode -ne 'off') {
                $ocrList = @($subSelInfo.Kept | Where-Object { ([string]$_).StartsWith('S:') } | ForEach-Object { [int]([string]$_).Substring(2) } | Where-Object { $null -ne $subStreams[$_] -and $subStreams[$_].Codec -eq 'hdmv_pgs_subtitle' -and -not ($subNoOcr -contains $_) })
            }
            if ($ocrList.Count -gt 0) {
                $ocrArg = (@($ocrList | ForEach-Object { [string]$_ + ':' + $subStreams[[int]$_].Lang })) -join ','
                $prevOk = ((Read-First (Join-Path $ocrDir 'done.txt')) -eq '0' -and (Read-First (Join-Path $ocrDir 'tracks.txt')) -eq $ocrArg)
                if (-not $prevOk) {
                    Remove-Item -LiteralPath $ocrDir -Recurse -Force -ErrorAction SilentlyContinue
                    New-Item -ItemType Directory -Force -Path $ocrDir | Out-Null
                    [System.IO.File]::WriteAllText((Join-Path $ocrDir 'tracks.txt'), $ocrArg, $Utf8)
                    $ocrJob = Invoke-Helper @('-Mode', 'ocr', '-Source', $input0, '-OcrTracks', $ocrArg, '-OcrDir', $ocrDir, '-OcrAi', $ocrAi, '-OcrFixes', (& $pc 'ocr_fixes'), '-OcrWords', (& $pc 'ocr_words'), '-OcrInk', (& $pc 'ocr_ink'), '-OcrTess', $ocrTess, '-OcrHeavy', $ocrHeavy) -Background
                    $aiTxt = ''; if ($ocrAi -eq '1') { $aiTxt = ' + AI OCR check' }
                    Out-Line ('   - Image subtitles to text started in the background [Windows OCR' + $aiTxt + ', tracks ' + (($ocrList | ForEach-Object { [string]$_ }) -join ', ') + '].')
                }
                else { Out-Line '   - Image subtitles: the text from an earlier run is kept.' }
                $subsText += ', image subtitles read to text [OCR]'
                if ($ocrMode -eq 'both') { $subsText += ' next to the originals' }
            }
        }

        if ($resume) {
            # a finished video stream from an earlier run: only audio and mux are redone
            Out-Line ''
            Out-Line 'A finished video stream from an earlier run was found and is kept [only audio and mux are redone]:'
            Out-Line ('   "' + $rawVideo + '"')
            $E.Log = $finalOutput.Substring(0, $finalOutput.Length - 4) + '.log'
            Write-Log $E ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  Resumed: video stream reused, audio and mux redone')
            $t0 = Get-Date; $tV = $t0
            if ($a2On -and -not ((Read-First $audio2Status) -eq '0' -and (Test-Path -LiteralPath $rawAudio2))) {
                Out-Line ('   - Encoding the second audio track [track ' + $aud2Idx + ']...')
                Clear-AudioFiles $rawAudio2 $audio2Status $audio2Prog
                $j2 = Start-AudioJob $E $A2 $rawAudio2 $audio2Status $audio2Prog
                $j2.WaitForExit()
            }
            if ((Read-First $audioStatus) -eq '0' -and (Test-Path -LiteralPath $rawAudio)) { Out-Line '   - The audio from the earlier run is complete too.' }
            else {
                Out-Line ''
                Out-Line '[4/6] Encoding audio...'
                Clear-AudioFiles $rawAudio $audioStatus $audioProg
                $j1 = Start-AudioJob $E $A $rawAudio $audioStatus $audioProg
                $j1.WaitForExit()
            }
            $adapt = $false
        }
        else {
            # the audio only needs the source and its settings, so it starts now and is done before the video.
            # Analyse-only jobs do not encode, so they leave it out.
            if (-not $S.AnalyseOnly) {
                Clear-AudioFiles $rawAudio $audioStatus $audioProg
                Clear-AudioFiles $rawAudio2 $audio2Status $audio2Prog
                $audioJob = Start-AudioJob $E $A $rawAudio $audioStatus $audioProg
                if ($a2On) { $audio2Job = Start-AudioJob $E $A2 $rawAudio2 $audio2Status $audio2Prog }
                $audioEarly = $true
                Out-Line ('   - Audio encode started in the background [track ' + $audIdx + ', ' + $A.Text + '].')
                if ($a2On) { Out-Line ('   - Second audio track started next to it [track ' + $aud2Idx + ' ' + $aud2Lang + ', ' + $A2.Text + '].') }
            }
            # the VapourSynth index of the source is built in the background, next to the crop scan and the plan
            $indexBg = ($isKnlm -and $S.HasVs -and $src -ne 5)
            if ($indexBg) {
                New-Item -ItemType Directory -Force -Path $adaptDir | Out-Null
                Remove-Quiet (Join-Path $adaptDir 'index.done')
                $indexJob = Invoke-Helper @('-Mode', 'index', '-Source', $input0, '-WorkDir', $adaptDir, '-Vspipe', $S.VsExe) -Background
            }
            $waitIndex = {
                if (-not $indexBg) { return }
                $flag = Join-Path $adaptDir 'index.done'
                if (Test-Path -LiteralPath $flag) { return }
                Out-Line '   - Waiting for the VapourSynth index of the source...'
                $k = 0
                while (-not (Test-Path -LiteralPath $flag) -and $k -lt 3600) { Start-Sleep -Seconds 1; $k++ }
            }

            # ---- [1/6] frame rate and letterbox crop ----
            Out-Line ''
            Out-Line '[1/6] Reading media parameters and scanning the whole film for black bars...'
            $fr = ([string](Invoke-Native $S.Ffprobe @('-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=r_frame_rate', '-of', 'default=nokey=1:noprint_wrappers=1', $input0)).Out).Trim()
            if ($fr -eq '' -or $fr -eq '0/0') { $fr = '24000/1001' }
            $E.Fps = $fr
            Out-Line ('   - Source frame rate: ' + $fr)
            $wh = ([string](Invoke-Native $S.Ffprobe @('-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=width,height', '-of', 'csv=p=0', $input0)).Out).Trim().Split("`n")[0].Split(',')
            $E.SrcW = 0; $E.SrcH = 0
            if ($wh.Count -ge 2) { $E.SrcW = [int](To-Num $wh[0]); $E.SrcH = [int](To-Num $wh[1]) }
            $detectedCrop = ''; $E.CropBox = ''
            if ((Get-Choice 'crop' $P['PF_crop']) -eq 'off') { Out-Line '   - Crop: off [full frame kept, as set for this file]' }
            else {
                $cr = Get-FilmCrop $E
                if ($null -ne $cr -and $cr.Union -ne ('{0}:{1}:0:0' -f $E.SrcW, $E.SrcH)) {
                    if ($cr.Top -ne $cr.Union) { Out-Line ('   - [NOTE] Aspect ratio varies: most common area ' + $cr.Top + ', covering all scenes needs ' + $cr.Union + '.') }
                    $detectedCrop = 'crop=' + $cr.Union
                    $E.CropBox = $cr.Union
                    Out-Line ('   - Crop: {0} [from {1} clips, {2} distinct shapes]' -f $detectedCrop, $cr.Seen, $cr.Kinds)
                }
                else {
                    if ($null -ne $cr -and $cr.Top -ne $cr.Union) { Out-Line ('   - [NOTE] Aspect ratio varies: most common area ' + $cr.Top + ', covering all scenes needs ' + $cr.Union + '.') }
                    Out-Line '   - Full frame [no black bars, or mixed aspect ratios that need the whole frame].'
                }
            }
            $cropFilter = ''; if ($detectedCrop -ne '') { $cropFilter = $detectedCrop + ',' }
            $cutCrop = 'null'; if ($detectedCrop -ne '') { $cutCrop = $detectedCrop }
            $tA1 = Get-Date
            $durs.Crop = Format-Dur ($tA1 - $tA0).TotalSeconds
        }

        if (-not $resume) {
            # ---- video pipeline ----
            $keyint = '120'
            $vbStrength = & $pv 'PF_vb_strength' '2'
            $baseScale = ''
            $tableHdr = 0
            $colorOpts = '--color-primaries bt709 --transfer-characteristics bt709 --matrix-coefficients bt709 --color-range studio'
            $hdrOpts = ''
            $tagSrc = '1080p'
            switch ($src) {
                2 { $tagSrc = 'TVShow' }
                3 { $baseScale = 'scale=1920:-2:flags=lanczos,'; $tagSrc = '4Kto1080p' }
                4 { $baseScale = 'zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=yuv420p10le,scale=1920:-2:flags=lanczos,'; $tagSrc = 'HDRtoSDR_4Kto1080p' }
                5 { $tagSrc = 'Anime'; $keyint = '240'; $vbStrength = '1' }
                6 { $tagSrc = '4K_SDR' }
                7 { $tagSrc = '4K_HDR10'; $tableHdr = 1 }
            }
            # a smaller output size chosen in the window [only ever scales down; the tonemap workflow keeps its 1080p]
            $E.TargetW = 0
            $rs = & $pv 'PF_resize'
            if ($rs -match '^\d+$' -and $src -ne 4 -and $E.SrcW -gt [int]$rs) { $E.TargetW = [int]$rs }
            if ($E.TargetW -gt 0) { $baseScale = 'scale=' + $E.TargetW + ':-2:flags=lanczos,' }
            if ($E.TargetW -eq 1280) { $tagSrc += '_720p' }
            if ($E.TargetW -eq 1920 -and $src -ne 3) { $tagSrc += '_1080p' }
            # output width for VapourSynth and the grain measurement [0 = as the source]
            $scaleW = 0
            if ($src -eq 3 -or $src -eq 4) { $scaleW = 1920 }
            if ($E.TargetW -gt 0) { $scaleW = $E.TargetW }
            # workflow 4 tonemaps HDR to SDR inside VapourSynth [Hable, as ffmpeg's]; ffmpeg keeps its own
            # tonemap [baseScale] for the scene and grain scan, and for denoiser none
            $tmArgs = @('-Tonemap', '0')
            if ($src -eq 4) { $tmArgs = @('-Tonemap', '1', '-HdrKind', $siKind, '-Cll', $siCll, '-Mdcv', $siMdcv) }
            # HDR passthrough: BT.2020 + PQ [or HLG] tags plus the source's mastering display and light levels
            if ($src -eq 7) {
                $trc = 16
                if ($siKind -eq 'HLG') { $trc = 18; $tagSrc = '4K_HLG'; $tableHdr = 2 }
                $colorOpts = '--color-primaries 9 --transfer-characteristics ' + $trc + ' --matrix-coefficients 9 --color-range studio'
                # --enable-hdr only when this encoder build lists it [newer builds may have dropped it]
                $help = Invoke-Native $svt @('--help')
                if (([string]$help.Out + [string]$help.Err) -match '--enable-hdr') { $hdrOpts = '--enable-hdr 1' }
                if ($siMdcv -ne '-' -and $siMdcv -ne '') { $hdrOpts += ' --mastering-display "' + $siMdcv + '"' }
                if ($siCll -ne '-' -and $siCll -ne '') { $hdrOpts += ' --content-light ' + $siCll }
            }
            # GPU-only denoising: without VapourSynth only anime and denoiser none can run
            if ($isKnlm -and -not $S.HasVs -and $src -ne 5) { throw ('GPU denoising needs VapourSynth, which is not ready: ' + $S.VsNote + '. Install it in Setup and updates, or set the denoiser to None.') }
            # denoise levels 0-9; the grain choice 1-4 sets level 5, 6, 7 or 8 [static strength, film-relative baseline]
            $sGrain = [int](To-Num (& $pv 'S_GRAIN' '3'))
            $level9 = 7
            if ($sGrain -eq 1) { $level9 = 5 }; if ($sGrain -eq 2) { $level9 = 6 }; if ($sGrain -eq 4) { $level9 = 8 }
            $calText = 'not measured [static settings, an earlier plan, or measuring switched off]'
            $grainPct = & $pv 'PF_grain_strength' '100'
            # ffmpeg's own filter chain: the encode without a denoiser, and the reference of the scans and scores
            $vfPre = $cropFilter + $baseScale + 'format=yuv420p10le'
            $vFilter = $vfPre

            # ---- film grain: the table that matches the final canvas size [and HDR, for workflow 7] ----
            $table = ''; $tableKind = ''; $tableHdrMatch = '1'
            $isoNum = ''
            $tagGrain = 'Digital'
            $grainOpts = '--film-grain 0'
            if ($sGrain -eq 2) { $isoNum = '200' }; if ($sGrain -eq 3) { $isoNum = '400' }; if ($sGrain -eq 4) { $isoNum = '800' }
            if ($isoNum -ne '' -and (& $pv 'PF_grain_iso') -ne '') { $isoNum = & $pv 'PF_grain_iso' }
            if ($isoNum -ne '') { $tagGrain = 'ISO' + $isoNum }
            $cv = Get-OutCanvas $E
            $outW = $cv[0]; $outH = $cv[1]
            if ($isoNum -ne '') {
                $tr = Invoke-Helper @('-Mode', 'table', '-TableDir', $S.TableDir, '-Iso', $isoNum, '-OutW', [string]$outW, '-OutH', [string]$outH, '-Hdr', [string]$tableHdr, '-GrainPct', $grainPct) -Capture
                foreach ($ln in $tr.Lines) { $f = $ln.Split('|'); if ($f.Count -ge 3) { $table = $f[0]; $tableKind = $f[1]; $tableHdrMatch = $f[2] } }
                if ($tableKind -eq 'exact') { $tableKind = 'exact size' }
                if ($tableKind -eq 'made') { $tableKind = 'made for this size' }
                if ($tableKind -eq 'nearest') { $tableKind = 'closest size' }
                if ($table -eq '') { throw ('No ISO' + $isoNum + ' grain table found in ' + $S.TableDir + '.') }
                $grainOpts = '--film-grain 1 --film-grain-denoise 0 --fgs-table "' + $table + '"'
            }
            # SVT-AV1's own synthetic grain, only when no grain table is used
            $fg = & $pv 'PF_film_grain'
            if ($table -eq '' -and $fg -ne '' -and $fg -ne '0') { $grainOpts = '--film-grain ' + $fg; $tagGrain = 'FG' + $fg }

            # ---- [1B/6] adaptive plan: per-scene denoise level and grain ISO ----
            $sMode = & $pv 'S_MODE' '2'
            $adapt = ($sMode -eq '2' -and $isoNum -ne '' -and $src -ne 5 -and $denoiser -ne 'none')
            $model = $false
            $planCsv = Join-Path $adaptDir 'plan.csv'
            $planTable = Join-Path $adaptDir 'grain_timed.tbl'
            $remove = & $pc 'knlm_remove'
            # 1.2.0: the removal share per scene, up to this many points around it
            $adaptPct = & $pc 'knlm_adapt'
            $lowLight = '0.35'; if ((& $pc 'knlm_lowlight') -eq '0') { $lowLight = '0' }
            if ($adapt) {
                # with KNLMeansCL and the film's grain measured, every scene's strength and grain come from that
                # measurement [the measured plan]; otherwise the film-relative plan of 1.0 is used
                $model = ($isKnlm -and $S.HasVs -and (& $pv 'PF_knlm_h' 'auto') -eq 'auto')
                New-Item -ItemType Directory -Force -Path $adaptDir | Out-Null
                Out-Line ''
                Out-Line '===================================================================='
                Out-Line '[1B/6] Adaptive plan: scene cuts, noise per scene, denoise level, grain ISO'
                Out-Line '===================================================================='
                # 1.2.0: the plan's version line [plan_version.txt, written by the analysis] decides whether a saved
                # plan is still valid; anything else is analysed again, with the scene scan reused. Edit grain
                # plan in the window keeps the line.
                if (Test-Path -LiteralPath $planCsv) {
                    $why = Test-PlanVersion $adaptDir $remove $model $adaptPct
                    if ($why -ne '') {
                        Out-Line ('   - The earlier plan ' + $why + '; analysing again [the scene scan is reused].')
                        Remove-Quiet $planCsv
                        Remove-Quiet (Join-Path $adaptDir 'plan_original.csv')
                    }
                }
                $planOk = $true
                if (Test-Path -LiteralPath $planCsv) {
                    Out-Line 'An earlier plan for this film is reused [Edit grain plan in the window changes it]:'
                    Out-Line ('   "' + $planCsv + '"')
                }
                else {
                    Set-Title ('[{0}/{1}] Adaptive analysis - {2}' -f $qi, $S.QN, $base)
                    $modelArgs = @()
                    if ($model) {
                        & $waitIndex
                        # the film's grain [KNLMeansCL ladder on chunks of the film] and what the tables put back, cached
                        Set-Stage $E 'calibrating'
                        Out-Line "   - Measuring the film's grain and the grain tables [once per film, then cached]..."
                        $calText = 'the grain could not be measured, so the film-relative plan is used'
                        $calOk = $false
                        $cr = Invoke-Helper (@('-Mode', 'calibrate', '-Source', $input0, '-WorkDir', $adaptDir, '-PreFilter', $vfPre, '-CropBox', $E.CropBox, '-ScaleW', [string]$scaleW) + $tmArgs + @('-Fps', $E.Fps, '-Duration', $E.TotalSecText, '-DeviceId', $S.KnlmDevice, '-Vspipe', $S.VsExe, '-KnlD', (& $pc 'knlm_d'), '-KnlA', (& $pc 'knlm_a'), '-SvtExe', $svt, '-TableDir', $S.TableDir, '-OutW', [string]$outW, '-OutH', [string]$outH, '-Hdr', [string]$tableHdr, '-GrainShape', (& $pc 'grain_shape'))) -Capture
                        foreach ($ln in $cr.Lines) {
                            $f = $ln.Split('|', 2)
                            if ($f[0] -eq 'OK' -and $f.Count -ge 2) { $calOk = $true; $calText = $f[1] }
                            if ($f[0] -eq 'FAIL' -and $f.Count -ge 2) { $calText = 'the grain could not be measured [' + $f[1] + '], so the film-relative plan is used' }
                        }
                        if (-not $calOk) { $model = $false }
                        Out-Line ('     ' + $calText)
                        if ($model) { $modelArgs = @('-Model', (Join-Path $adaptDir 'knlm_calibration.txt'), '-KnlScale', (& $pv 'PF_knlm_scale' '1.0'), '-Remove', $remove, '-Adapt', $adaptPct) }
                    }
                    Set-Stage $E 'adaptive'
                    $extra = @()
                    if ($S.PlanExtra.Trim() -ne '') { $extra = @($S.PlanExtra.Trim() -split '\s+') }
                    $ar = Invoke-Helper (@('-Mode', 'analyze', '-Source', $input0, '-WorkDir', $adaptDir, '-Crop', $cutCrop, '-PreFilter', ($cropFilter + $baseScale + 'null'), '-Duration', $E.TotalSecText, '-BaseLevel', [string]$level9, '-BaseIso', $isoNum) + $modelArgs + $extra)
                    if ($ar.Code -ne 0) { $planOk = $false }
                }
                if ($planOk) { $planOk = ((Invoke-Helper @('-Mode', 'summary', '-WorkDir', $adaptDir)).Code -eq 0) }
                if ($planOk) {
                    # a measured plan's tables get the film's grain shape, and less grain in dark tones by what the
                    # low-light protection keeps there
                    $bArgs = @('-Mode', 'build', '-WorkDir', $adaptDir, '-TableDir', $S.TableDir, '-OutW', [string]$outW, '-OutH', [string]$outH, '-Hdr', [string]$tableHdr, '-GrainPct', $grainPct)
                    if ($model) { $bArgs += @('-Model', (Join-Path $adaptDir 'knlm_calibration.txt'), '-Remove', $remove, '-LowLight', $lowLight, '-GrainColor', (& $pc 'grain_color'), '-ChromaH', (& $pv 'PF_knlm_chroma' '1.4')) }
                    $planOk = ((Invoke-Helper $bArgs).Code -eq 0 -and (Test-Path -LiteralPath $planTable))
                }
                # the plan sets the grain per scene, so the name says Adaptive without the base ISO
                if ($planOk) { $tagGrain = 'Adaptive' }
                else {
                    Out-Line ''
                    Out-Line '[WARNING] The adaptive plan failed. Falling back to static settings.'
                    Out-Line '   - Using static denoise and grain settings.'
                    $adapt = $false
                }
            }
            $tA2 = Get-Date
            $durs.Plan = Format-Dur ($tA2 - $tA1).TotalSeconds

            # analyse-only jobs from the window stop here, so the plan can be edited before the encode
            if ($S.AnalyseOnly) {
                if ($adapt) {
                    Out-Line ('   - Plan ready: "' + $planCsv + '"')
                    Add-Result $E ('PLAN|' + $base + '|plan ready|' + $durs.Plan)
                }
                else { Add-Result $E ('FAIL|' + $base + '|no plan was made: adaptive mode needs a grain table and a non-anime workflow') }
                return
            }

            # ---- denoiser: KNLMeansCL on the GPU through VapourSynth ----
            $useVs = ($isKnlm -and $S.HasVs -and $src -ne 5)
            $dnText = 'none'
            if ($src -eq 5) { $dnText = 'none [anime]' }
            $vpy = ''
            if ($useVs) {
                New-Item -ItemType Directory -Force -Path $adaptDir | Out-Null
                $vpy = Join-Path $adaptDir 'encode.vpy'
                # one fixed ladder of strengths; the window's GPU strength is already in a measured plan's levels
                $vpyScale = & $pv 'PF_knlm_scale' '1.0'
                if ($adapt -and $model) { $vpyScale = '1.0' }
                $protect = '0.5'; if ((& $pc 'knlm_protect') -eq '0') { $protect = '0' }
                $skin = '0.4'; if ((& $pc 'knlm_skin') -eq '0') { $skin = '0' }
                $vArgs = @('-Mode', 'vpy', '-Source', $input0, '-OutFile', $vpy, '-Fps', $E.Fps, '-CropBox', $E.CropBox, '-ScaleW', [string]$scaleW) + $tmArgs + @('-Denoiser', 'knlm', '-KnlScale', $vpyScale, '-Protect', $protect, '-Skin', $skin, '-LowLight', $lowLight, '-ChromaH', (& $pv 'PF_knlm_chroma' '1.4'), '-KnlD', (& $pc 'knlm_d'), '-KnlA', (& $pc 'knlm_a'), '-DeviceId', $S.KnlmDevice, '-Level', [string]$level9, '-HwDec', [string]$S.HwDec)
                if ($adapt) { $vArgs += @('-PlanDir', $adaptDir) }
                $vr = Invoke-Helper $vArgs -Capture
                $vsErr = Join-Path $adaptDir 'vs_error.txt'
                $vsOk = ($vr.Code -eq 0)
                if ($vsOk) {
                    Out-Line ''
                    & $waitIndex
                    Out-Line ('   - Preparing VapourSynth [starts KNLMeansCL on GPU ' + $S.KnlmDevice + ']...')
                    Set-Stage $E 'indexing'
                    $ir = Invoke-Native $S.VsExe @('--info', $vpy)
                    [System.IO.File]::WriteAllText($vsErr, [string]$ir.Err, $Utf8)
                    $vsOk = ($ir.Code -eq 0)
                }
                if (-not $vsOk -and $S.HwDec -gt 0) {
                    # rc9: the GPU could not decode this source: the CPU decodes it instead
                    Out-Line '   - The GPU cannot decode this source, so the CPU decodes it.'
                    Write-Log $E 'GPU decode failed for this source, the CPU decodes it.'
                    $S.HwDec = 0
                    $vArgs = @($vArgs | ForEach-Object { $_ })
                    for ($vi = 0; $vi -lt $vArgs.Count - 1; $vi++) { if ($vArgs[$vi] -eq '-HwDec') { $vArgs[$vi + 1] = '0' } }
                    $vr = Invoke-Helper $vArgs -Capture
                    $vsOk = ($vr.Code -eq 0)
                    if ($vsOk) {
                        $ir = Invoke-Native $S.VsExe @('--info', $vpy)
                        [System.IO.File]::WriteAllText($vsErr, [string]$ir.Err, $Utf8)
                        $vsOk = ($ir.Code -eq 0)
                    }
                }
                if (-not $vsOk) {
                    # no CPU fallback for the denoise; the reason is in vs_error.txt
                    Out-Line '[ERROR] VapourSynth could not run this film:'
                    if (Test-Path -LiteralPath $vsErr) { Out-Line ([System.IO.File]::ReadAllText($vsErr)) }
                    throw ('VapourSynth could not run this film [GPU denoise], see vs_error.txt in the plan folder: ' + $adaptDir + '.')
                }
                $dnText = 'KNLMeansCL [GPU {0}, d={1} a={2}, chroma x{3}, detail protection {4}, skin protection {5}, low-light protection {6}]' -f $S.KnlmDevice, (& $pc 'knlm_d'), (& $pc 'knlm_a'), (& $pv 'PF_knlm_chroma' '1.4'), $protect, $skin, $lowLight
                if ($adapt -and $model) { $dnText += ' - level per scene from its measured grain' }
                if (-not $adapt) { $dnText += ' - level ' + $level9 + ' x' + $vpyScale }
                # rc9: the script fell back to the CPU decode by itself [the header then says so]
                if (([System.IO.File]::ReadAllText($vsErr)) -match 'GPU decode is off') { $S.HwDec = 0 }
                # 1.2.0: a source with gaps in its frame timing was filled to a steady frame rate
                foreach ($tl in @([System.IO.File]::ReadAllLines($vsErr) | Where-Object { $_.StartsWith('RazAV1 timing:') } | Select-Object -First 1)) {
                    Out-Line ('   - ' + $tl.Substring(15))
                    Write-Log $E ('Timing:   ' + $tl.Substring(15))
                }
                # a protection VapourSynth could not build is shown and logged, not skipped quietly
                $vsWarn = @([System.IO.File]::ReadAllLines($vsErr) | Where-Object { $_.StartsWith('RazAV1 warning:') -and $_ -notmatch 'GPU decode is off' } | Select-Object -First 1)
                if ($vsWarn.Count -gt 0) {
                    Out-Line ('   [WARNING] ' + $vsWarn[0])
                    $dnText += ' [' + $vsWarn[0] + '; see vs_error.txt in the plan folder]'
                }
            }

            # dark-scene options from the profile [SVT-AV1 4.x]
            $svtExtra = ''
            $lb = & $pv 'PF_luma_bias' '0'; if ($lb -ne '0') { $svtExtra = '--luminance-qp-bias ' + $lb }
            if ((& $pv 'PF_enable_qm' '0') -eq '1') { $svtExtra += ' --enable-qm 1 --qm-min ' + (& $pv 'PF_qm_min' '8') }
            $sh = & $pv 'PF_sharpness' '0'; if ($sh -ne '0') { $svtExtra += ' --sharpness ' + $sh }

            # output name from the pattern [Output tab]: {name} {res} {grain} {encoder} {crf}
            $crf = & $pv 'S_CRF' '0'
            $oname = (& $pv 'PF_out_name' $DefaultOutName).Replace('{name}', $base).Replace('{res}', $tagSrc).Replace('{grain}', $tagGrain).Replace('{encoder}', $encName).Replace('{crf}', $crf)
            $finalOutput = Join-Path $outDir ($oname + '.mkv')
            # an output that already exists: number [default] adds " (2)", skip leaves it, replace overwrites it
            $exists = Get-Choice 'out_exists' $P['PF_out_exists']
            if (Test-Path -LiteralPath $finalOutput) {
                if ($exists -eq 'skip') {
                    Out-Line ''
                    Out-Line ('[SKIP] "' + $finalOutput + '" already exists [Output tab: skip].')
                    Add-Result $E ('SKIP|' + $base + '|already exists: ' + $finalOutput)
                    return
                }
                if ($exists -ne 'replace') {
                    $n = 2
                    while (Test-Path -LiteralPath (Join-Path $outDir ('{0} ({1}).mkv' -f $oname, $n))) { $n++ }
                    $oname = '{0} ({1})' -f $oname, $n
                    $finalOutput = Join-Path $outDir ($oname + '.mkv')
                }
            }
            $E.Log = Join-Path $outDir ($oname + '.log')

            # SVT-AV1 settings. A blank preset or CRF 0 leaves the encoder's own default; stock profiles pass only
            # what was set by hand, so the encoder [or its fork] decides everything else.
            $kint = & $pv 'PF_keyint'; if ($kint -ne '') { $keyint = $kint }
            $preset = & $pv 'PF_preset'
            $rate = ''
            if ($preset -ne '') { $rate = '--preset ' + $preset }
            if ($crf -ne '0' -and $crf -ne '') { $rate += ' --crf ' + $crf }
            $tune = & $pv 'PF_tune'
            $tuneOpt = ''; if ($tune -ne '') { $tuneOpt = '--tune ' + $tune }
            $vb = & $pv 'PF_vboost'
            $vbOpt = ''
            if ($vb -ne '') { $vbOpt = '--enable-variance-boost 1 --variance-boost-strength ' + $vb }
            if ($vb -eq '0') { $vbOpt = '--enable-variance-boost 0' }
            $userOpts = & $pv 'PF_svt_params'
            if ((& $pv 'PF_stock' '0') -eq '1') {
                $k2 = ''; if ($kint -ne '') { $k2 = '--keyint ' + $kint }
                $svtBase = (@($rate, $k2, $tuneOpt, $vbOpt, $colorOpts, $hdrOpts, $svtExtra, $userOpts) | Where-Object { $_ -ne '' }) -join ' '
            }
            else {
                if ($tuneOpt -eq '') { $tuneOpt = '--tune 0' }
                if ($vbOpt -eq '') { $vbOpt = '--enable-variance-boost 1 --variance-boost-strength ' + $vbStrength }
                $svtBase = (@($rate, $tuneOpt, ('--keyint ' + $keyint), '--enable-overlays 1', $vbOpt, '--scd 1 --tile-columns 1 --tile-rows 0 --lp 0', $colorOpts, $hdrOpts, $svtExtra, $userOpts) | Where-Object { $_ -ne '' }) -join ' '
            }
            $svtBase = ($svtBase -replace '\s+', ' ').Trim()
            $svtOpts = $svtBase + ' ' + $grainOpts

            $cropText = 'no crop'; if ($detectedCrop -ne '') { $cropText = $detectedCrop }
            $encNote = 'RazAV1 v{0} / {1} / {2} / {3} / {4} / CRF {5} / preset {6} / {7} / denoise {8}' -f $AppVersion, $encName, (& $pv 'PF_name'), $wfName, $tagGrain, $crf, $preset, $cropText, $dnText

            Out-Line '===================================================================='
            Out-Line ('[{0}/{1}] "{2}"' -f $qi, $S.QN, $base)
            Out-Line ('Source:   ' + $siText)
            Out-Line ('Encoder:  {0}  ["{1}"]' -f $encName, $svt)
            Out-Line ('Profile:  {0}: {1} / {2}' -f (& $pv 'PF_name'), $wfName, $tagGrain)
            Out-Line ('SVT-AV1:  ' + $svtBase)
            Out-Line ('Denoise:  ' + $dnText)
            if ($S.HasVs -and $S.HwDec -gt 0) { Out-Line ('Decode:   ' + $vCodec + ' on the GPU [L-SMASH Works prefer_hw=3, from Settings > Test GPU decode]') }
            elseif ($S.HasVs -and $vCodec -ne '' -and (Get-Choice 'hw_decode' $S.HwMode) -ne 'off' -and $S.HwTest -ne '') { Out-Line ('Decode:   ' + $vCodec + ' on the CPU [the GPU test did not choose the GPU for it]') }
            Out-Line ('Video:    {0} fps, crop: {1}' -f $E.Fps, $cropText)
            Out-Line ('Audio:    track {0} [{1}], {2} ch [{3}] to {4}, {5}' -f $audIdx, $audLang, $A.InCh, $A.InLayout, $A.Layout, $A.Text)
            if ($a2On) { Out-Line ('Audio 2:  track {0} [{1}], {2} ch [{3}] to {4}, {5} [not the default track]' -f $aud2Idx, $aud2Lang, $A2.InCh, $A2.InLayout, $A2.Layout, $A2.Text) }
            if ($src -eq 7) { Out-Line ('HDR:      kept as {0}, mastering {1}, MaxCLL,MaxFALL {2}' -f $siKind, $siMdcv, $siCll) }
            if ($adapt) {
                if ($model) { Out-Line ("Grain:    measured per scene: denoise level 0-9 from each scene's own grain, " + $grainPct + '% of the removed grain put back') }
                else { Out-Line ("Grain:    adaptive, film-relative: grain ISO by scene [ISO {0} at the film's typical grain], {1}% grain, denoise level 1-9 [baseline level {2}]" -f $isoNum, $grainPct, $level9) }
                Out-Line ('Plan:     "' + $planCsv + '"')
            }
            elseif ($table -ne '') { Out-Line ('Grain:    {0} at {1}%, table "{2}" [{3}, canvas {4}x{5}]' -f $tagGrain, $grainPct, $table, $tableKind, $outW, $outH) }
            else { Out-Line 'Grain:    off' }
            Out-Line ('Subs:     ' + $subsText)
            Out-Line ('CPU:      ' + $cpuText)
            Out-Line ('Output:   "' + $finalOutput + '"')
            Out-Line '===================================================================='
            if (-not $adapt -and $table -ne '' -and $tableKind -eq 'closest size') { Out-Line ('[WARNING] No exact table for {0}x{1} and none could be made, using the closest one.' -f $outW, $outH) }
            if ($tableHdr -ne 0 -and $table -ne '' -and $tableHdrMatch -eq '0') { Out-Line ('[WARNING] No HDR grain table for ISO {0}, so an SDR one is used on HDR video. Grain strength across brightness will differ.' -f $isoNum) }

            [System.IO.File]::WriteAllText($E.Log, ('RazAV1 v' + $AppVersion + ' - ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + "`r`n"), $Utf8)
            Write-Log $E ('Input:    ' + $input0)
            Write-Log $E ('Source:   ' + $siText)
            Write-Log $E ('Encoder:  {0} ["{1}"]' -f $encName, $svt)
            Write-Log $E ('Settings: ' + $encNote)
            if ($useVs) { Write-Log $E ('Filter:   VapourSynth script ' + $vpy) } else { Write-Log $E ('Filter:   ' + $vFilter) }
            if ($adapt) { Write-Log $E ('SVT:      ' + $svtBase + ' --film-grain 1 --film-grain-denoise 0 --fgs-table "' + $planTable + '"') } else { Write-Log $E ('SVT:      ' + $svtOpts) }
            Write-Log $E ('Audio:    track {0} [{1}], {2} ch [{3}] to {4}, {5}' -f $audIdx, $audLang, $A.InCh, $A.InLayout, $A.Layout, $A.Text)
            if ($a2On) { Write-Log $E ('Audio 2:  track {0} [{1}], {2} ch [{3}] to {4}, {5} [not the default track]' -f $aud2Idx, $aud2Lang, $A2.InCh, $A2.InLayout, $A2.Layout, $A2.Text) }
            Write-Log $E ('Subs:     ' + $subsText)
            Write-Log $E ('Denoise:  ' + $dnText)
            if ($useVs) { Write-Log $E ('KNLM:     ' + $calText) }
            if ($adapt) { Write-Log $E ('Plan:     ' + $planCsv) }

            # ---- 1.2.0: chunks [encodes side by side at scene cuts] and per-scene CRF ----
            $fpsPair = Get-FpsPair $E.Fps
            $workers = Get-ParallelWorkers $S.Parallel $S.CpuMode
            $sceneCrf = & $pc 'scene_crf'
            $baseCrf = [int](To-Num $crf)
            $useChunks = $false; $chunks = $null; $chunkDir = ''; $chunkVpy = ''; $crfNote = ''
            $lp = Get-ChunkLp $workers
            if ($userOpts -match '(^|\s)--lp\s') { $lp = '' }
            # rc7: with VapourSynth every film goes in chunks [one at a time is fine too]: the samples go first and
            # give the estimate and the preview from real chunks, so the probes are gone there
            if ($S.HasVs) {
                $nFrames = 0L
                if ($useVs) {
                    $chunkVpy = $vpy
                    $mf = [regex]::Match([string]$ir.Out, 'Frames:\s*(\d+)')
                    if ($mf.Success) { $nFrames = [long]$mf.Groups[1].Value }
                }
                else {
                    # denoiser none and anime: a script without the denoise, so the film can be cut frame-exact
                    New-Item -ItemType Directory -Force -Path $adaptDir | Out-Null
                    $chunkVpy = Join-Path $adaptDir 'encode_plain.vpy'
                    $vr2 = Invoke-Helper (@('-Mode', 'vpy', '-Source', $input0, '-OutFile', $chunkVpy, '-Fps', $E.Fps, '-CropBox', $E.CropBox, '-ScaleW', [string]$scaleW) + $tmArgs + @('-Denoiser', 'none', '-HwDec', [string]$S.HwDec)) -Capture
                    if ($vr2.Code -eq 0) {
                        & $waitIndex
                        $ir2 = Invoke-Native $S.VsExe @('--info', $chunkVpy)
                        $mf = [regex]::Match([string]$ir2.Out, 'Frames:\s*(\d+)')
                        if ($ir2.Code -eq 0 -and $mf.Success) { $nFrames = [long]$mf.Groups[1].Value }
                    }
                }
                if ($nFrames -gt 0) { $chunkDir = Get-ChunkDir $stem $outDir }
                if ($nFrames -gt 0 -and $chunkDir -ne '') {
                    $cl = Get-ChunkList $adaptDir $nFrames $fpsPair
                    $chunks = $cl.Chunks
                    $useChunks = $true
                    $chunkNote = '{0} chunks of about a minute {1}, {2} encoded side by side' -f $chunks.Count, $cl.How, $workers
                    if ($workers -le 1) { $chunkNote = '{0} chunks of about a minute {1}, one at a time' -f $chunks.Count, $cl.How }
                    if ($lp -ne '') { $chunkNote += (' [--lp {0} each]' -f $lp) }
                    if ((Get-Choice 'parallel' $S.Parallel) -eq 'auto' -and $S.CpuMode -ne 'low') { $chunkNote += ', Auto adds more while the CPU has room' }
                    Out-Line ('Chunks:   ' + $chunkNote)
                    Write-Log $E ('Chunks:   ' + $chunkNote + ', work folder ' + $chunkDir)
                }
                else { Out-Line '   - [NOTE] The film could not be split into chunks, so it is encoded in one piece.' }
            }
            $svtChunk = $svtBase
            if ($useChunks -and $lp -ne '') { $svtChunk = Set-SvtOpt $svtBase '--lp' $lp }
            if ($useChunks) {
                # what the chunks are made with: a finished chunk is only kept when all of it is the same
                $tblText = ''
                if ($adapt -and (Test-Path -LiteralPath $planTable)) { $tblText = [System.IO.File]::ReadAllText($planTable) + '|' + [System.IO.File]::ReadAllText($planCsv) }
                elseif ($table -ne '') { $tblText = [System.IO.File]::ReadAllText($table) }
                $sigBase = Get-TextHash ($svtChunk + '|' + $grainOpts + '|' + [System.IO.File]::ReadAllText($chunkVpy) + '|' + $tblText)
                if ($sceneCrf -ne 'off') {
                    if ($baseCrf -le 0) { Out-Line '   - [NOTE] Per-scene CRF needs a CRF in the profile [not the encoder default], so it is off for this file.' }
                    elseif (-not $S.HasVmaf) { Out-Line ('   - [NOTE] Per-scene CRF needs VMAF [libvmaf in ffmpeg], which this ffmpeg does not have: every chunk keeps CRF {0}.' -f $baseCrf) }
                    else {
                        Set-Stage $E 'scenecrf'
                        Set-Title ('[{0}/{1}] Per-scene CRF - {2}' -f $qi, $S.QN, $base)
                        $crfNote = Invoke-SceneCrf @{ Dir = $chunkDir; Vpy = $chunkVpy; VsExe = $S.VsExe; Svt = $svt; SvtBase = $svtChunk; BaseCrf = $baseCrf; Mode = $sceneCrf; Ffmpeg = $S.Ffmpeg; Chunks = $chunks; Rate = ($fpsPair[0] / $fpsPair[1]); OutW = $outW; Sig = $sigBase } $E
                        if ($crfNote -ne '') {
                            Out-Line ('   - Per-scene CRF [' + $sceneCrf + ']: ' + $crfNote)
                            Write-Log $E ('SceneCRF: ' + $sceneCrf + ', ' + $crfNote)
                            $encNote = $encNote.Replace(' / CRF ' + $crf + ' / ', ' / CRF ' + $crf + ' per scene [' + $sceneCrf + '] / ')
                        }
                    }
                }
            }
            elseif ($sceneCrf -ne 'off') { Out-Line '   - [NOTE] Per-scene CRF needs VapourSynth [the film is cut into chunks there], so it is off for this file.' }

            $qText = ''; $qBand = ''
            if ($useChunks) {
                # rc7: the sample chunks give the estimate, the preview reel and the score during the encode
                $durs.Probes = '-'
            }
            else {
                # ---- [2/6] probes: 6 per hour, 15 s each, placed by the helper ----
                Out-Line '[2/6] Choosing probe points...'
                Set-Title ('[{0}/{1}] Probes - {2}' -f $qi, $S.QN, $base)
                Set-Stage $E 'probes' '0/0'
                $tmpRoot = $env:TEMP
                if (-not (Test-Ascii $tmpRoot)) { $sd = Get-StageDir $outDir; if ($sd -ne '') { $tmpRoot = $sd } }
                $probeDir = Join-Path $tmpRoot ('svt_probe_' + (Get-Random))
                New-Item -ItemType Directory -Force -Path $probeDir | Out-Null
                $ptsFile = Join-Path $probeDir 'sample_points.txt'
                $concatList = Join-Path $probeDir 'concat_list.txt'
                $planArgs = @()
                if ($adapt) { $planArgs = @('-PlanDir', $adaptDir, '-TableDir', $S.TableDir, '-OutW', [string]$outW, '-OutH', [string]$outH, '-Hdr', [string]$tableHdr, '-GrainPct', $grainPct) }
                elseif (Test-Path -LiteralPath (Join-Path $adaptDir 'cuts.txt')) { $planArgs = @('-CutList', (Join-Path $adaptDir 'cuts.txt')) }
                $creditsAt = $E.TotalSecText
                $probeInfo = ''
                $pr = Invoke-Helper (@('-Mode', 'probes', '-Source', $input0, '-WorkDir', $probeDir, '-Duration', $E.TotalSecText, '-Crop', $cutCrop, '-Fps', $E.Fps, '-OutFile', $ptsFile) + $planArgs) -Capture
                foreach ($ln in $pr.Lines) { $f = $ln.Split('|', 5); if ($f[0] -eq 'INFO' -and $f.Count -ge 5) { $creditsAt = $f[3]; $probeInfo = $f[4] } }
                if (Test-Path -LiteralPath $ptsFile) { Out-Line ('   - ' + $probeInfo) }
                else {
                    Out-Line '   - [NOTE] Smart probe placement failed, using evenly spaced probes.'
                    $count = [int][math]::Max(6, [math]::Round([math]::Max(1, [math]::Round($E.TotalSec / 3600.0, 1)) * 6))
                    $st = $E.TotalSec * 0.05; $en = $E.TotalSec * 0.92; $step = ($en - $st) / ($count + 1)
                    [System.IO.File]::WriteAllLines($ptsFile, [string[]]@(for ($i = 1; $i -le $count; $i++) { [string][long][math]::Floor($st + $i * $step) }))
                }
                Write-Log $E ('Probes:   ' + $probeInfo)
                $pts = @([System.IO.File]::ReadAllLines($ptsFile) | Where-Object { $_.Trim() -ne '' })
                $p15 = [long][math]::Floor(15 * $fpsPair[0] / $fpsPair[1])
                $probeFail = 0; $probeErr = 'none'; $probeCs = 0; $probeOk = 0; $n = 0
                # 1.2.0: with chunks the probes run side by side like the chunks will, so their speed predicts the encode
                $probeWorkers = 1
                if ($useChunks -and $useVs) { $probeWorkers = $workers }
                $plist = New-Object System.Collections.Generic.List[object]
                foreach ($ln in $pts) {
                    $n++
                    $f = $ln.Trim() -split '\s+', 5
                    $pt = $f[0]
                    $ptSec = To-Num $pt
                    $pf0 = 0L
                    if ($f.Count -ge 2 -and $f[1] -match '^\d+$') { $pf0 = [long]$f[1] } else { $pf0 = [long][math]::Floor([math]::Floor($ptSec) * $fpsPair[0] / $fpsPair[1]) }
                    $pf1 = $pf0 + $p15 - 1
                    $popts = $svtOpts
                    $pinfo = ''
                    if ($adapt) {
                        if ($f.Count -ge 5) {
                            $popts = $svtBase + ' --film-grain 1 --film-grain-denoise 0 --fgs-table "' + $f[4] + '"'
                            $pinfo = '  [denoise level {0}, ISO{1}]' -f $f[2], $f[3]
                        }
                        else {
                            $lk = Invoke-Helper @('-Mode', 'lookup', '-WorkDir', $adaptDir, '-TableDir', $S.TableDir, '-OutW', [string]$outW, '-OutH', [string]$outH, '-Hdr', [string]$tableHdr, '-GrainPct', $grainPct, '-At', $pt, '-Length', '15') -Capture
                            foreach ($l2 in $lk.Lines) { $g = $l2.Trim() -split '\s+', 3; if ($g.Count -ge 3) { $popts = $svtBase + ' --film-grain 1 --film-grain-denoise 0 --fgs-table "' + $g[2] + '"'; $pinfo = '  [denoise level {0}, ISO{1}]' -f $g[0], $g[1] } }
                        }
                    }
                    if ($crfNote -ne '') {
                        foreach ($ch in $chunks) { if ($pf0 -ge $ch.Start -and $pf0 -le $ch.End -and $ch.Crf -ne '') { $popts = Set-SvtOpt $popts '--crf' $ch.Crf; $pinfo += ' [CRF ' + $ch.Crf + ']' } }
                    }
                    if ($probeWorkers -gt 1 -and $lp -ne '') { $popts = Set-SvtOpt $popts '--lp' $lp }
                    $ts = '{0}:{1:00}:{2:00}' -f [long][math]::Floor($ptSec / 3600), [long][math]::Floor(($ptSec % 3600) / 60), [long][math]::Floor($ptSec % 60)
                    $ptext = 'Probe {0} of {1} at [{2}]{3}' -f $n, $pts.Count, $ts, $pinfo
                    $ivf = Join-Path $probeDir ('p_' + $n + '.ivf')
                    $svtLog = Join-Path $probeDir ('svt_' + $n + '.txt')
                    if ($useVs) { $left = (Join-Args @($S.VsExe, '-c', 'y4m', '-s', [string]$pf0, '-e', [string]$pf1, '-a', ('start=' + $pf0), '-a', ('end=' + $pf1), $vpy, '-')) + ' 2>nul' }
                    else { $left = (Join-Args @($S.Ffmpeg, '-nostdin', '-threads', '0', '-v', 'error', '-ss', $pt, '-i', $input0, '-t', '15', '-map', '0:v:0', '-vf', $vFilter, '-r', $E.Fps, '-pix_fmt', 'yuv420p10le', '-strict', '-1', '-f', 'yuv4mpegpipe', '-')) + ' 2>nul' }
                    $plist.Add(@{ N = $n; Pt = $pt; Ivf = $ivf; Log = $svtLog; Text = $ptext; Line = ($left + ' | ' + (Quote-Cmd $svt) + ' -i stdin --progress 0 ' + $popts + ' -b ' + (Quote-Cmd $ivf) + ' >nul 2>' + (Quote-Cmd $svtLog)) })
                }
                # 1.2.0: each probe is listed when it is finished [side by side they finish in any order]
                if ($probeWorkers -gt 1) { Out-Line ('   - Encoding {0} probes, {1} at a time...' -f $pts.Count, $probeWorkers) }
                else { Out-Line ('   - Encoding {0} probes...' -f $pts.Count) }
                Set-Stage $E 'probes' ('1/{0}' -f $pts.Count)
                Set-Title ('[{0}/{1}] Probes - {2}' -f $qi, $S.QN, $base)
                $sw = [System.Diagnostics.Stopwatch]::StartNew()
                Invoke-CmdJobs $plist $probeWorkers { param($d) Set-Stage $E 'probes' ('{0}/{1}' -f [math]::Min($pts.Count, $d + 1), $pts.Count) } {
                    param($j, $d)
                    $state = 'done'
                    if (-not ((Test-Path -LiteralPath $j.Ivf) -and (Get-Item -LiteralPath $j.Ivf).Length -gt 1024)) { $state = 'FAILED' }
                    Out-Line ('   - {0}  {1} in {2} s  [{3} of {4} finished]' -f $j.Text, $state, [math]::Round($j.Secs), $d, $pts.Count)
                }
                $sw.Stop()
                $probeCs = [long]($sw.Elapsed.TotalMilliseconds / 10)
                foreach ($pj in $plist) {
                    $n = $pj.N; $pt = $pj.Pt; $ivf = $pj.Ivf; $svtLog = $pj.Log
                    if ((Test-Path -LiteralPath $ivf) -and (Get-Item -LiteralPath $ivf).Length -gt 1024) {
                        $probeOk++
                        $aChunk = Join-Path $probeDir ('a_' + $n + '.mka')
                        # 1.2.0: cut at the source time of the probe's first frame [the video's start counted]
                        $ptA = $pt
                        if ([math]::Abs($vStart - $fStart) -ge 0.001) { $ptA = ((To-Num $pt) + $vStart - $fStart).ToString('0.######', $inv) }
                        if ($audFmt -eq 'copy') { [void](Invoke-Native $S.Ffmpeg @('-y', '-nostdin', '-v', 'error', '-ss', $ptA, '-i', $input0, '-t', '15', '-map', ('0:a:' + $audIdx), '-c:a', 'copy', $aChunk)) }
                        else { [void](Invoke-Native $S.Ffmpeg @('-y', '-nostdin', '-v', 'error', '-ss', $ptA, '-i', $input0, '-t', '15', '-map', ('0:a:' + $audIdx), '-c:a', 'libopus', '-b:a', $A.Br, '-vbr', 'on', '-frame_duration:a', '20', '-af', $A.ProbeFilter, $aChunk)) }
                        $chunk = Join-Path $probeDir ('chunk_' + $n + '.mkv')
                        [void](Invoke-Native $S.Ffmpeg @('-y', '-nostdin', '-v', 'error', '-r', $E.Fps, '-i', $ivf, '-i', $aChunk, '-c', 'copy', $chunk))
                        if (Test-Path -LiteralPath $chunk) { Add-Line $concatList ("file '" + $chunk + "'") } else { $probeFail++ }
                    }
                    else {
                        $probeFail++
                        $msg = ''
                        if (Test-Path -LiteralPath $svtLog) {
                            $sl = @([System.IO.File]::ReadAllLines($svtLog))
                            $er = @($sl | Where-Object { $_ -match '(?i)error' } | Select-Object -First 1)
                            if ($er.Count -gt 0) { $msg = $er[0] } elseif ($sl.Count -gt 0) { $msg = $sl[$sl.Count - 1] }
                        }
                        if ($msg.Trim() -eq '') { $msg = 'the encoder stopped without a message' }
                        $probeErr = $msg
                        Out-Line ('     [FAIL] probe {0}: no video came out of the encoder: {1}' -f $n, $msg)
                        Write-Log $E ('Probe {0} failed: {1}' -f $n, $msg)
                    }
                }

                # quality score of every probe against the source
                $qText = ''; $qBand = ''
                if ($S.Quality -and $probeOk -gt 0) {
                    Set-Stage $E 'quality'
                    Out-Line '[2/6] Scoring the probes against the source...'
                    Set-Title ('[{0}/{1}] Quality - {2}' -f $qi, $S.QN, $base)
                    $qW = '1920'; if ($src -eq 6 -or $src -eq 7) { $qW = '3840' }
                    $qVpy = ''; if ($useVs) { $qVpy = $vpy }
                    $qr = Invoke-Helper @('-Mode', 'quality', '-ProbeDir', $probeDir, '-PointsFile', $ptsFile, '-Source', $input0, '-PreFilter', $vfPre, '-Fps', $E.Fps, '-Vspipe', $S.VsExe, '-Vpy', $qVpy, '-OutW', $qW) -Capture
                    foreach ($ln in $qr.Lines) {
                        $f = $ln.Split('|')
                        if ($f[0] -eq 'OK' -and $f.Count -ge 5) {
                            $qText = '{0} {1} average, worst probe {2} [{3} probes, before grain synthesis]' -f $f[1], $f[2], $f[3], $f[4]
                            $E.QShort = '{0} {1} / {2}' -f $f[1], $f[2], $f[3]
                            if ($f.Count -ge 8 -and $f[5] -ne '-' -and $f[5] -ne '') {
                                $E.QShort = '{0} {1}/{2}, band {3}' -f $f[1], $f[2], $f[3], $f[5]
                                $qBand = 'banding {0} average, worst {1} in probe {2} [CAMBI without grain; under 5 is hard to see]' -f $f[5], $f[6], $f[7]
                                if ($f.Count -ge 9 -and $f[8] -ne '-' -and $f[8] -ne '') { $qBand = 'banding {0} average, worst {1} in probe {2} [source {3}] [CAMBI without grain; under 5 is hard to see]' -f $f[5], $f[6], $f[7], $f[8] }
                            }
                        }
                    }
                    Write-Status $E
                }

                # size estimate weighted by how much of the film each denoise level covers; time from the probe
                # speed, scaled for the start-up cost VapourSynth probes pay that the long encode pays once
                $estMethod = 'plain'
                $eArgs = @('-Mode', 'estimate', '-Source', $input0, '-ProbeDir', $probeDir, '-PointsFile', $ptsFile, '-Duration', $E.TotalSecText, '-CreditsAt', $creditsAt, '-AudioKbps', [string]$estAkbps, '-Fps', $E.Fps, '-ProbeCs', [string]$probeCs, '-ProbeOk', [string]$probeOk)
                if ($adapt) { $eArgs += @('-PlanDir', $adaptDir) }
                # probes through VapourSynth pay a start-up cost the long encode pays once [1.1 measurements: 1.45];
                # chunks pay it once a minute, so their factor is lower [first guess, to be checked on real logs]
                if ($useVs -and $useChunks) { $eArgs += @('-SpeedFactor', '1.35') }
                elseif ($useVs) { $eArgs += @('-SpeedFactor', '1.45') }
                $er = Invoke-Helper $eArgs -Capture
                foreach ($ln in $er.Lines) {
                    $f = $ln.Split('|')
                    if ($f.Count -ge 3) { $E.EstGb = $f[0]; $E.EstTime = $f[1]; $estMethod = $f[2]; if ($f.Count -ge 4 -and $f[3] -ne '-') { $E.EstPct = $f[3] } }
                }
                $tA3 = Get-Date
                $durs.Probes = Format-Dur ($tA3 - $tA2).TotalSeconds

                # ---- [3/6] preview reel ----
                Out-Line '[3/6] Assembling preview reel...'
                if (Test-Path -LiteralPath $concatList) { [void](Invoke-Native $S.Ffmpeg @('-y', '-nostdin', '-v', 'error', '-f', 'concat', '-safe', '0', '-i', $concatList, '-c', 'copy', $reelPath)) }
                Remove-Item -LiteralPath $probeDir -Recurse -Force -ErrorAction SilentlyContinue
                $probeDir = ''
                Out-Line '--------------------------------------------------------------------'
                Out-Line ('[ESTIMATE] Probes: {0} run, {1} failed' -f $pts.Count, $probeFail)
                if ($E.EstPct -ne '') { Out-Line ('[ESTIMATE] Predicted final size: ~{0} GB, {1}% smaller than the source [including the audio, {2}]' -f $E.EstGb, $E.EstPct, $estMethod) }
                else { Out-Line ('[ESTIMATE] Predicted final size: ~{0} GB [including the audio, {1}]' -f $E.EstGb, $estMethod) }
                Out-Line ('[ESTIMATE] Predicted encode time: ~' + $E.EstTime)
                if ($qText -ne '') { Out-Line ('[QUALITY]  ' + $qText) }
                if ($qBand -ne '') { Out-Line ('[BANDING]  ' + $qBand) }
                if (Test-Path -LiteralPath $reelPath) { Out-Line ('[PREVIEW]  Playable reel: "' + $reelPath + '"'); $E.Reel = $reelPath }
                Out-Line '--------------------------------------------------------------------'
                Write-Log $E ('Estimate: ~{0} GB [{1}% smaller], ~{2} [{3} probes, {4} failed]' -f $E.EstGb, $E.EstPct, $E.EstTime, $pts.Count, $probeFail)
                if ($qText -ne '') { Write-Log $E ('Quality:  ' + $qText) }
                if ($qBand -ne '') { Write-Log $E ('Banding:  ' + $qBand) }
                if ($probeFail -ge $pts.Count) { throw ('Every probe failed, so the full encode was not started. Encoder message: ' + $probeErr) }

                # the window answers through a small file: Y encode, N skip, H hold [wait without a time limit]
                if ($S.Approve) {
                    Set-Stage $E 'approve'
                    $ans = Join-Path $S.JobDir ('answer_' + $qi + '.txt')
                    Remove-Quiet $ans
                    Out-Line ''
                    Out-Line ('Waiting for your answer in the window [Encode, Wait or Skip]. Encoding starts by itself in {0} s.' -f $S.AutoWait)
                    $waited = 0; $hold = $false; $answer = 'Y'
                    while ($true) {
                        if (Test-Path -LiteralPath $ans) {
                            $a0 = (Read-First $ans).ToUpperInvariant()
                            Remove-Quiet $ans
                            if ($a0 -eq 'H') { $hold = $true; continue }
                            $answer = $a0
                            break
                        }
                        if (-not $hold) { $waited++; if ($waited -gt $S.AutoWait) { break } }
                        Start-Sleep -Seconds 1
                    }
                    if ($answer -eq 'N') {
                        Add-Result $E ('SKIP|' + $base + '|skipped after the preview')
                        Write-Log $E 'Skipped after the preview.'
                        Out-Line 'Skipped.'
                        return
                    }
                }
            }

            # ---- full encode ----
            $kfOpt = ''
            if ((& $pc 'scene_kf') -eq '1') {
                Out-Line ''
                Out-Line 'Keyframes at scene cuts...'
                New-Item -ItemType Directory -Force -Path $adaptDir | Out-Null
                $kfFile = Join-Path $adaptDir 'keyframes.txt'
                Remove-Quiet $kfFile
                [void](Invoke-Helper @('-Mode', 'keyframes', '-Source', $input0, '-WorkDir', $adaptDir, '-Crop', $cutCrop, '-Duration', $E.TotalSecText, '-Fps', $E.Fps, '-OutFile', $kfFile))
                $kf = Read-First $kfFile
                if ($kf -ne '') { $kfOpt = '--force-key-frames ' + $kf; Write-Log $E ('Keyframes: on scene cuts, list in "' + $kfFile + '"') }
                else { Out-Line '[WARNING] No scene cuts found: the encoder places the keyframes on its own.' }
            }
            $t0 = Get-Date
            [System.IO.File]::WriteAllText($S.WatchInfo, ('{0}/{1}|{2}|{3}' -f $qi, $S.QN, $base, $E.TotalSecText), $Utf8)
            Remove-Quiet $S.VidProg
            Out-Line ''
            if (Test-Path -LiteralPath $audioStatus) { Out-Line '[4/6] Audio encode: already finished during the analysis.' }
            else { Out-Line '[4/6] Audio encode: still running from the start of this file.' }
            Out-Line ''
            if ($useChunks) { Out-Line ('[5/6] Encoding video with SVT-AV1 in {0} chunks, {1} at a time [audio runs in parallel]...' -f $chunks.Count, $workers) }
            else { Out-Line '[5/6] Encoding video with SVT-AV1 [audio runs in parallel]...' }
            Out-Line ''
            Set-Title ('[{0}/{1}] Encoding - {2}' -f $qi, $S.QN, $base)
            Set-Stage $E 'encoding'
            $chunkErr = ''
            if ($useChunks) {
                $grainKind = $grainOpts; $grainTbl = ''
                if ($adapt) { $grainKind = 'plan'; $grainTbl = $planTable }
                elseif ($table -ne '') { $grainKind = 'static'; $grainTbl = $table }
                $kfList = ''
                if ($kfOpt -ne '') { $kfList = $kf }
                $vrc = 0
                # rc7: Auto side by side may add encodes while the CPU has room [up to half the threads, at most 8];
                # each needs about 1.5 GB of memory up to 1080p and 4 GB above
                $ramPer = 1536; if ($outW -gt 1920) { $ramPer = 4096 }
                $qArgs = $null
                if ($S.Quality) {
                    $qW = '1920'; if ($src -eq 6 -or $src -eq 7) { $qW = '3840' }
                    $qVpy = ''; if ($useVs) { $qVpy = $vpy }
                    $qArgs = @('-Source', $input0, '-PreFilter', $vfPre, '-Fps', $E.Fps, '-Vspipe', $S.VsExe, '-Vpy', $qVpy, '-OutW', $qW)
                }
                $srcBytes = 0.0
                try { $srcBytes = [double](Get-Item -LiteralPath $input0).Length } catch { }
                # rc10: a track the surround check already made stereo counts at its stereo bitrate
                $estA = $estAkbps
                foreach ($pair in @(@($A, $rawAudio), @($A2, $rawAudio2))) {
                    if ($null -ne $pair[0] -and $null -ne $pair[0].Stereo -and (Read-First ([string]$pair[1] + '.layout')).StartsWith('stereo')) { $estA -= ($pair[0].Kbps - $pair[0].Stereo.Kbps) }
                }
                $CC = @{ Dir = $chunkDir; Vpy = $chunkVpy; VsExe = $S.VsExe; Svt = $svt; SvtBase = $svtChunk; Grain = $grainKind; Table = $grainTbl; Kf = $kfList; Workers = $workers; Chunks = $chunks
                    Rate = ($fpsPair[0] / $fpsPair[1]); VidProg = $S.VidProg; StopFile = $S.StopFile; Sig = $sigBase; Out = $rawVideo
                    Samples = (Get-SampleChunks $chunks $workers); Approve = $S.Approve; AnswerFile = (Join-Path $S.JobDir ('answer_' + $qi + '.txt')); AutoWait = $S.AutoWait
                    Adaptive = ((Get-Choice 'parallel' $S.Parallel) -eq 'auto'); MaxWorkers = [math]::Min(8, [math]::Max(1, [math]::Floor([Environment]::ProcessorCount / 2))); RamPer = $ramPer
                    LoadFile = (Join-Path $S.JobDir 'load.txt'); SrcBytes = $srcBytes; AudioBytes = ($estA * 1000.0 / 8.0 * $E.TotalSec); ReelPath = $reelPath; QualityArgs = $qArgs
                    Reel = @{ Ffmpeg = $S.Ffmpeg; Input = $input0; AudIdx = $audIdx; AudFmt = $audFmt; AudBr = $A.Br; AudFilter = $A.ProbeFilter; Fps = $E.Fps; VOff = ($vStart - $fStart) }
                }
                if ($S.CpuMode -eq 'low') { $CC.Adaptive = $false }
                $chunkRes = $null
                try { $chunkRes = Invoke-ChunkEncode $CC $E }
                catch { $vrc = 1; $chunkErr = Clean-Text $_.Exception.Message }
                $R7 = $CC.Result
                if ($null -ne $R7) {
                    $qText = [string]$R7.QText; $qBand = [string]$R7.QBand
                    if ($R7.SampleSecs -gt 0) { $durs.Probes = Format-Dur $R7.SampleSecs }
                    if ($R7.Most -gt $workers) { Write-Log $E ('Side by side: {0} at the start, up to {1}' -f $workers, $R7.Most) }
                }
                if ($null -ne $chunkRes -and $chunkRes.Skipped) {
                    Add-Result $E ('SKIP|' + $base + '|skipped after the preview')
                    Write-Log $E 'Skipped after the preview.'
                    Out-Line 'Skipped. The chunks of this file are deleted.'
                    Remove-Item -LiteralPath $chunkDir -Recurse -Force -ErrorAction SilentlyContinue
                    Remove-Quiet $S.VidProg
                    return
                }
            }
            else {
                # SvtAv1EncApp reads its command line in the old Windows code page, so a name with letters outside
                # plain ASCII reaches it changed and the path is not found. Such paths go through an ASCII-only folder.
                $svtOut = $rawVideo
                $svtTbl = $table
                if ($adapt) { $svtTbl = $planTable }
                $staged = $false
                if (-not (Test-Ascii ($svtOut + $svtTbl))) {
                    $sd = Get-StageDir $outDir
                    if ($sd -eq '') {
                        Out-Line '[WARNING] The file path has letters SVT-AV1 cannot read and no ASCII-only work folder was found.'
                        Write-Log $E 'Warning: non-ASCII path and no ASCII-only work folder found, SVT-AV1 may fail.'
                    }
                    else {
                        Get-ChildItem -LiteralPath $sd -Filter 'enc_*.ivf' -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
                        $tag = [string](Get-Random)
                        $svtOut = Join-Path $sd ('enc_' + $tag + '.ivf')
                        if ($svtTbl -ne '') { $t2 = Join-Path $sd ('grain_' + $tag + '.tbl'); Copy-Item -LiteralPath $svtTbl -Destination $t2 -Force; $svtTbl = $t2 }
                        $staged = $true
                        Out-Line ('   The file name has letters SVT-AV1 cannot read, so it writes to "' + $sd + '" first.')
                        Write-Log $E ('SVT paths staged in ' + $sd + ' [non-ASCII letters in the path]')
                    }
                }
                if ($svtTbl -ne '') { $svtOpts = $svtBase + ' --film-grain 1 --film-grain-denoise 0 --fgs-table "' + $svtTbl + '"' }
                if ($kfOpt -ne '') { $svtOpts += ' ' + $kfOpt }
                $right = (Quote-Cmd $svt) + ' -i stdin --progress 2 ' + $svtOpts + ' -b ' + (Quote-Cmd $svtOut)
                if ($useVs) { $left = Join-Args @($S.VsExe, '-c', 'y4m', '-a', ('progress=' + $S.VidProg), $vpy, '-') }
                else { $left = Join-Args @($S.Ffmpeg, '-nostdin', '-threads', '0', '-v', 'error', '-nostats', '-progress', $S.VidProg, '-i', $input0, '-map', '0:v:0', '-vf', $vFilter, '-r', $E.Fps, '-pix_fmt', 'yuv420p10le', '-strict', '-1', '-f', 'yuv4mpegpipe', '-') }
                $vrc = Invoke-CmdLine ($left + ' | ' + $right)
                if ($staged) {
                    if ($svtTbl -ne '' -and $svtTbl -ne $table -and $svtTbl -ne $planTable) { Remove-Quiet $svtTbl }
                    if (Test-Path -LiteralPath $svtOut) {
                        if ($vrc -eq 0) {
                            try { Move-Item -LiteralPath $svtOut -Destination $rawVideo -Force }
                            catch { Out-Line ('[WARNING] Could not move the stream from "' + $svtOut + '" to "' + $rawVideo + '".'); Write-Log $E ('Could not move ' + $svtOut + ' to ' + $rawVideo) }
                        }
                        else { Remove-Quiet $svtOut }
                    }
                }
            }
            $tV = Get-Date
            $durs.Video = Format-Dur ($tV - $t0).TotalSeconds
            # real speed of the video encode [frames of the film / encode time], for History
            $vidFps = ''
            $vsec = ($tV - $t0).TotalSeconds
            if ($vsec -gt 0 -and $E.TotalSec -gt 0) { $vidFps = ([math]::Floor($E.TotalSec * $fpsPair[0] / $fpsPair[1] / $vsec * 10) / 10).ToString('0.0', $inv) }
            Remove-Quiet $S.VidProg
            if ($chunkErr -ne '') { throw ('Video encoding failed: ' + $chunkErr + ' The finished chunks are kept, so run the file again to go on from there.') }
            if ($vrc -ne 0) { throw ('Video encoding failed with code ' + $vrc + '. Check the parameters.') }
            if (-not (Test-Path -LiteralPath $rawVideo)) { throw 'The video stream was not created.' }
            # the video stream is done: remember what is needed to resume after a crash
            [System.IO.File]::WriteAllLines($resumeFile, [string[]]@($finalOutput, $E.Fps, [string]$audIdx, $audLang, $encNote, [string]$aud2Idx, $aud2Lang), $Utf8)
            # the joined stream is safe on disk, so the chunks can go
            if ($useChunks -and $chunkDir -ne '') { Remove-Item -LiteralPath $chunkDir -Recurse -Force -ErrorAction SilentlyContinue }

            Out-Line ''
            if (Test-Path -LiteralPath $audioStatus) { Out-Line 'Audio encode already finished.' } else { Out-Line 'Waiting for the audio encode to finish...' }
            Set-Stage $E 'audio'
            $ticks = 0
            while ($true) {
                $done = (Test-Path -LiteralPath $audioStatus)
                if ($a2On -and -not (Test-Path -LiteralPath $audio2Status)) { $done = $false }
                if ($done) { break }
                $ticks++
                if ($ticks -gt 600) { throw 'The audio encode timed out. The finished video stream was kept, so run the file again to resume.' }
                if ($ticks % 5 -eq 1 -and $E.TotalSec -gt 0) {
                    $tail = Read-Tail $audioProg
                    $m = [regex]::Matches($tail, 'out_time_us=(\d+)')
                    if ($m.Count -gt 0) { Out-Line ('   - Audio encode: {0}%' -f [math]::Min(99, [math]::Floor([double]$m[$m.Count - 1].Groups[1].Value / 1000000 / $E.TotalSec * 100))) }
                }
                Start-Sleep -Seconds 2
            }
        }

        # ---- audio check ----
        # rc10: what the surround check decided [the file then has 2 channels, not 6]
        foreach ($pair in @(@($A, $rawAudio, ''), @($A2, $rawAudio2, '2'))) {
            $pa = $pair[0]
            if ($null -eq $pa -or $null -eq $pa.Stereo) { continue }
            $lt = Read-First ([string]$pair[1] + '.layout')
            if ($lt -eq '') { continue }
            $lf = $lt.Split('|', 2)
            $lw = ''; if ($lf.Count -ge 2) { $lw = $lf[1] }
            if ($lf[0] -eq 'stereo') { $pa.Ch = 2; $pa.Layout = 'stereo'; $pa.Kbps = $pa.Stereo.Kbps; $pa.Text = $pa.Stereo.Text }
            Out-Line ('   - Surround check' + $pair[2] + ': ' + $lw)
            Write-Log $E ('Surround check' + $pair[2] + ': ' + $lw)
        }
        if ((Read-First $audioStatus) -ne '0') { throw ('The audio encode failed for track ' + $audIdx + '. The video stream was kept, so run the file again to resume.') }
        if (-not (Test-Path -LiteralPath $rawAudio)) { throw 'The audio stream was not created. The video stream was kept, so run the file again to resume.' }
        $oc = ([string](Invoke-Native $S.Ffprobe @('-v', 'error', '-select_streams', 'a:0', '-show_entries', 'stream=channels', '-of', 'default=nokey=1:noprint_wrappers=1', $rawAudio)).Out).Trim()
        if ($oc -eq [string]$A.Ch) { Out-Line ('   - Audio check OK: {0} ch [{1}] became {2} ch [{3}]' -f $A.InCh, $A.InLayout, $oc, $A.Layout) }
        else {
            Out-Line ('[WARNING] Audio channel mismatch: expected {0} ch, the file has {1} ch. Listen to it before deleting the source.' -f $A.Ch, $oc)
            Write-Log $E ('WARNING: audio channel mismatch, expected {0} ch, got {1} ch' -f $A.Ch, $oc)
        }
        $ln = Read-First ($rawAudio + '.loud')
        if ($ln -ne '') { Out-Line ('   - Loudness: ' + $ln); Write-Log $E ('Loudness: ' + $ln); Remove-Quiet ($rawAudio + '.loud') }
        # a second track that failed is left out with a warning; the film still gets its main track
        $a2Mux = $false
        if ($a2On) {
            if ((Read-First $audio2Status) -eq '0' -and (Test-Path -LiteralPath $rawAudio2)) {
                $a2Mux = $true
                Out-Line ('   - Second audio track OK: track {0} [{1}], {2}' -f $aud2Idx, $aud2Lang, $A2.Text)
                $ln = Read-First ($rawAudio2 + '.loud')
                if ($ln -ne '') { Out-Line ('   - Loudness 2: ' + $ln); Write-Log $E ('Loudness 2: ' + $ln); Remove-Quiet ($rawAudio2 + '.loud') }
            }
            else {
                Out-Line ('[WARNING] The second audio track [track {0}] failed, so the file gets only the main track.' -f $aud2Idx)
                Write-Log $E ('WARNING: the second audio track [track {0}] failed, the file has only the main track' -f $aud2Idx)
            }
        }

        # ---- rc10: the subtitle text ----
        if ($null -ne $ocrJob) {
            if (-not $ocrJob.HasExited) { Out-Line ''; Out-Line '   - Waiting for the subtitle text [OCR]...' }
            $ow = 0
            while (-not $ocrJob.HasExited -and $ow -lt 3600) {
                if (Test-Path -LiteralPath $S.StopFile) { Stop-Tree $ocrJob; throw 'Stopped.' }
                Start-Sleep -Seconds 1; $ow++
            }
            if (-not $ocrJob.HasExited) { Stop-Tree $ocrJob; Out-Line '[WARNING] The subtitle OCR took over an hour and was stopped; the image subtitles stay.' }
        }
        if ($null -ne $subSelInfo) {
            foreach ($kk in $subSelInfo.Kept) {
                if (-not ([string]$kk).StartsWith('S:')) { continue }
                $k = [int]([string]$kk).Substring(2)
                $sf = Join-Path $ocrDir ('sub_' + $k + '.txt')
                if (-not (Test-Path -LiteralPath $sf)) { continue }
                $rf = (Read-First $sf).Split('|')
                if ($rf[0] -eq 'OK' -and $rf.Count -ge 5 -and [int](To-Num $rf[1]) -gt 0 -and (Test-Path -LiteralPath (Join-Path $ocrDir ('sub_' + $k + '.srt')))) {
                    $ocrSrt[[int]$k] = Join-Path $ocrDir ('sub_' + $k + '.srt')
                    $ot = 'Subtitles: track {0} [{1}] read to text, {2} subtitles, {3} marked unsure [Windows OCR {4}' -f $k, $subStreams[[int]$k].Lang, $rf[1], $rf[3], $rf[4]
                    if ($rf.Count -ge 6 -and $rf[5] -ne '') { $ot += ', ' + $rf[5] }
                    if ($rf.Count -ge 7 -and $rf[6] -ne '') { $ot += (', AI OCR used for {0}, not used for {1}' -f $rf[6].Split('/')[0], $rf[6].Split('/')[1]) }
                    if ($rf.Count -ge 8 -and [int](To-Num $rf[7]) -gt 0) { $ot += (', {0} rows read twice' -f $rf[7]) }
                    $ot += ']'
                }
                elseif ($rf[0] -eq 'OK') { $ot = 'Subtitles: track {0} gave no text, the image subtitle stays' -f $k }
                else { $ot = 'Subtitles: track {0} stays an image subtitle [{1}]' -f $k, ($rf[1..($rf.Count - 1)] -join '|') }
                Out-Line ('   - ' + $ot)
                Write-Log $E $ot
            }
        }

        # ---- [6/6] mux ----
        $subRetry = $false
        while ($true) {
            Set-Stage $E 'muxing'
            Out-Line ''
            Out-Line '===================================================================='
            Out-Line ('[6/6] Muxing final container [chapters kept, subtitles: ' + $subsText + ']...')
            Out-Line '===================================================================='
            Set-Title ('[{0}/{1}] Muxing - {2}' -f $qi, $S.QN, $base)
            $subMap = @('-sn')
            $subCodec = @()
            if (-not $subRetry) {
                if ($sSubs -eq '1') { $subMap = @('-map', '2:s?', '-map', '2:t?') }
                if ($subSel -ne '') { $subMap = @($subSel.Trim() -split '\s+') }
                if ($sSubs -eq '1' -and @('.mp4', '.m4v', '.mov') -contains $inExt.ToLowerInvariant()) { $subCodec = @('-c:s', 'srt') }
            }
            if ($audLang -eq '') { $audLang = 'und' }
            $mArgs = @('-nostdin', '-y', '-v', 'error', '-stats', '-fflags', '+genpts', '-r', $E.Fps, '-i', $rawVideo) + @(Get-OffsetArgs $aOff) + @('-i', $rawAudio, '-i', $input0)
            if ($a2Mux) { $mArgs += @(Get-OffsetArgs $a2Off) + @('-i', $rawAudio2) }
            # rc10: the text versions of image subtitles come in as their own inputs, in the kept order
            if (-not $subRetry -and ($ocrSrt.Count -gt 0 -or $subFiles.Count -gt 0) -and $null -ne $subSelInfo) {
                $base = 3; if ($a2Mux) { $base = 4 }
                $sm = Get-SubMuxArgs $subSelInfo $subStreams $ocrSrt $ocrMode $base $subFiles
                foreach ($sfile in $sm.Inputs) { $mArgs += @('-i', $sfile) }
                $subMap = $sm.Maps
            }
            $mArgs += @('-map', '0:v:0', '-map', '1:a:0')
            # the second track is input 3 and audio stream 1; the main track stays the default
            if ($a2Mux) { $mArgs += @('-map', '3:a:0', '-metadata:s:a:1', ('language=' + $aud2Lang), '-disposition:a:1', '0') }
            # rc8: the video and the main audio are always the default tracks [ffmpeg left the flag off without a
            # second track, so MKVToolNix and some players saw no default track]
            $mArgs += @('-disposition:v:0', 'default', '-disposition:a:0', 'default')
            $mArgs += $subMap
            $mArgs += @('-c', 'copy') + $subCodec
            $mArgs += @('-map_chapters', '2', '-map_metadata:g', '-1', '-metadata:s:a:0', ('language=' + $audLang), '-metadata', ('comment=' + $encNote), '-cues_to_front', '1', '-reserve_index_space', '100k', '-max_interleave_delta', '0', $finalOutput)
            $mrc = Invoke-Inherit $S.Ffmpeg $mArgs
            if ($mrc -eq 0 -and (Test-Path -LiteralPath $finalOutput)) { break }
            # rc10: first without the subtitle text [the image subtitles instead], then without subtitles
            if ($ocrSrt.Count -gt 0 -and -not $subRetry) {
                Out-Line '[WARNING] The mux failed with the subtitle text. Trying again with the image subtitles...'
                Write-Log $E 'WARNING: mux with the OCR subtitles failed, retried with the image subtitles'
                $ocrSrt = @{}
                continue
            }
            if (($sSubs -eq '1' -or $subSel -ne '') -and -not $subRetry) {
                Out-Line '[WARNING] The mux failed with subtitles. Trying again without them...'
                Write-Log $E 'WARNING: mux with subtitles failed, retried without subtitles'
                $subRetry = $true
                $subsText = 'dropped after a failed first try'
                continue
            }
            throw 'The final mux failed. The temporary streams were kept, so run the file again to resume.'
        }

        Remove-Quiet $rawVideo
        if (Test-Path -LiteralPath $ocrDir) { Remove-Item -LiteralPath $ocrDir -Recurse -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath ($stem + '_subs')) { Remove-Item -LiteralPath ($stem + '_subs') -Recurse -Force -ErrorAction SilentlyContinue }
        Clear-AudioFiles $rawAudio $audioStatus $audioProg
        Clear-AudioFiles $rawAudio2 $audio2Status $audio2Prog
        Remove-Quiet $resumeFile
        $actGb = ([math]::Round((Get-Item -LiteralPath $finalOutput).Length / 1GB, 2)).ToString($inv)
        $t1 = Get-Date
        $el = ($t1 - $t0).TotalSeconds
        $eh = [long][math]::Floor($el / 3600); $em = [long][math]::Floor(($el % 3600) / 60)
        $durs.Finish = Format-Dur ($t1 - $tV).TotalSeconds
        if ($resume) { $vidFps = '' }
        Out-Line ''
        Out-Line '===================================================================='
        Out-Line ('SUCCESS  [file {0} of {1}]' -f $qi, $S.QN)
        Out-Line ('Output:  "' + $finalOutput + '"')
        # rc7: with chunks, the estimate made when the sample chunks were done [it was updated up to the end]
        $estGbShown = $E.EstGb; $estTimeShown = $E.EstTime; $estWhen = ''
        if ($null -ne $R7 -and [string]$R7.SampleGb -ne '') { $estGbShown = $R7.SampleGb; $estTimeShown = $R7.SampleTime; $estWhen = ' after the samples' }
        Out-Line ('Size:    {0} GB [estimated {1} GB{2}]' -f $actGb, $estGbShown, $estWhen)
        if ($resume) { $qText = ''; $qBand = '' }
        if ($qText -ne '') { Out-Line ('Quality: ' + $qText) }
        if ($qBand -ne '') { Out-Line ('Banding: ' + $qBand) }
        Out-Line ('Time:    {0}h {1}m [estimated {2}{3}]' -f $eh, $em, $estTimeShown, $estWhen)
        if ($vidFps -ne '') { Out-Line ('Speed:   ' + $vidFps + ' fps on average [video encode]') }
        Out-Line ('Steps:   crop {0}, plan {1}, preview {2}, video {3}, finish {4}' -f $durs.Crop, $durs.Plan, $durs.Probes, $durs.Video, $durs.Finish)
        Out-Line '===================================================================='
        Write-Log $E ('Result:   OK, {0} GB in {1}h {2}m - {3}' -f $actGb, $eh, $em, (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
        Write-Log $E ('Timing:   crop scan {0}, adaptive plan {1}, preview {2} [with chunks: inside the video encode], video encode {3}, audio wait and mux {4}' -f $durs.Crop, $durs.Plan, $durs.Probes, $durs.Video, $durs.Finish)
        if ($estWhen -ne '') { Write-Log $E ('Estimate: {0} GB and {1} after the samples; real {2} GB in {3}h {4}m' -f $estGbShown, $estTimeShown, $actGb, $eh, $em) }
        if ($vidFps -ne '') { Write-Log $E ('Speed:    ' + $vidFps + ' fps on average in the video encode') }
        Add-Result $E ('OK|{0}|{1} GB|{2}h {3}m|{4}|{5}|{6}' -f $base, $actGb, $eh, $em, $E.QShort, $finalOutput, $vidFps)
        $fileOk = $true
    }
    catch {
        $failReason = Clean-Text $_.Exception.Message
        Out-Line ''
        Out-Line ('[ERROR] ' + $failReason)
        Write-Log $E ('FAILED: ' + $failReason)
        Add-Result $E ('FAIL|' + $base + '|' + $failReason)
        if ($probeDir -ne '' -and (Test-Path -LiteralPath $probeDir)) { Remove-Item -LiteralPath $probeDir -Recurse -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Seconds 5
    }
    finally {
        # a file that stopped early [skipped, failed, plan only] must not leave the early audio encode running
        # or its half-written file behind. A finished video stream [resume file] keeps its audio.
        # rc10: the subtitle OCR stops with the file
        if ($null -ne $ocrJob -and -not $fileOk) { try { if (-not $ocrJob.HasExited) { Stop-Tree $ocrJob } } catch { } }
        if ($audioEarly -and -not $fileOk -and -not (Test-Path -LiteralPath $resumeFile)) {
            Stop-Tree $audioJob
            Stop-Tree $audio2Job
            Start-Sleep -Milliseconds 500
            Clear-AudioFiles $rawAudio $audioStatus $audioProg
            Clear-AudioFiles $rawAudio2 $audio2Status $audio2Prog
        }
    }
}
