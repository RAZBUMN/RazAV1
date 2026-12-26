# RazAV1 - shared code and the helper modes the engine runs [plan, grain tables, VapourSynth, probes, quality]
# Dot-sourced by av1_helper.ps1, which holds the script parameters every part reads.

# ---------------------------------------------------------------------------------------------
# Tunables
# ---------------------------------------------------------------------------------------------
# 1.1: denoise levels 0-9 on one fixed ladder of KNLMeansCL strengths [about 32% per step]. Level 0 is
# no denoise. Levels 5-9 are the strengths of 1.0 [0.70 to 2.20]; 1-4 are lighter, for clean films.
$LevelMax = 9
$HLadder = @(0.0, 0.25, 0.33, 0.44, 0.57, 0.76, 1.00, 1.32, 1.75, 2.30)
# The film-relative plan [used when the film's grain is not measured]: one level is
# one octave of grain ISO, as in v4.3
$LevelStep = 1.0
# 1.1 plans: the iso column is the table's own ISO at 100% grain [no hidden multiplier]
$PlanHeader = 'start,end,noise,level9,iso_table'
# 1.2.0: one line saved with every plan [plan_version.txt] says which plan logic made it, with which removal
# share and whether from the film's measured grain. A plan whose line differs is analysed again [the scene
# scan is reused]. Raise the number when the plan logic changes.
$PlanVersion = 'razav1-plan 4'
function Get-PlanVersionLine([string]$share, [bool]$measured) {
    if ($measured) { return ($PlanVersion + '|share=' + $share + '|measured') }
    return ($PlanVersion + '|film-relative')
}
# Measured plan: how much of the grain [its energy] the denoiser removes, and the strongest level it may use
$RemoveShare = 0.8
# rc8: above one octave over the film's typical grain, the grain put back grows at this rate [1 = off]
$SpikeTame = 0.5
# rc8: protected areas [edges, skin, dim areas] get a lighter denoise instead of the untouched source, so
# they keep their detail but not all of their grain. 1.2.0: that lighter denoise is this mix of the full
# denoise and the source, not a second KNLMeansCL at 0.57 of the strength: about the same grain kept
# [55% of the scene's full denoise, so about half of what it removes stays] for about 40% less GPU work.
$LightMix = 0.55
# 1.1: -Remove 60-100 [percent] or 0.6-1.0 sets it per file
if ($Remove -ne '') {
    $rv = 0.0
    if ([double]::TryParse($Remove, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$rv)) {
        if ($rv -gt 1.0) { $rv = $rv / 100.0 }
        # rc8: 95% and 100% are offered. 100% means as close to all of it as the measurement allows
        # [98% of the grain energy]: all of it would flatten the picture underneath with it.
        if ($rv -gt 0.98) { $rv = 0.98 }
        if ($rv -ge 0.3) { $RemoveShare = $rv }
    }
}
# 1.2.0: the removal share moves per scene by up to this much around the chosen one [0 = the same for every
# scene; -Adapt 0, 5 or 10 percent]
$AdaptShare = 0.10
if ($Adapt -ne '') {
    $av = 0.0
    if ([double]::TryParse($Adapt, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$av)) {
        if ($av -ge 1.0) { $av = $av / 100.0 }
        $AdaptShare = [math]::Min(0.15, [math]::Max(0.0, $av))
    }
}
# the plan's version line marks a per-scene share ["80a10"]; nothing when it is off
function Get-AdaptTag([string]$pct) {
    $n = [math]::Round((To-Num $pct))
    if ($n -le 0) { return '' }
    return ('a' + $n)
}

# rc8: the strongest level is open to the measured plan too [the grainiest scenes stopped at level 8]
$TopLevel = 9
# Film-relative plan only: synthesis gave back about half of the removed grain at the plan ISO in 1.0
$RelGrainMul = 2.8

# Chapter names that mark end credits (only counted in the last 40% of the film) and intros (skipped anywhere)
$CreditsRx = '(?i)(^|[^a-z])(end\s*credits|closing\s*credits|credits|ending|outro|ed|next\s*episode|preview)([^a-z]|$)'
$IntroRx = '(?i)(^|[^a-z])(intro|opening|op|recap|previously|title\s*sequence|main\s*titles?)([^a-z]|$)'

# Set in the main block once -WorkDir is known
$planCsv = ''
$cutsFile = ''

# ---------------------------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------------------------
function Fmt3([double]$x) { return $x.ToString('0.000', $inv) }
function Fmt1([double]$x) { return $x.ToString('0.0', $inv) }

# Grain ISO per denoise level for the film-relative plan: one octave per level, ISO 400 at level 7
function Get-IsoForLevel([int]$level) {
    $l = [math]::Min($LevelMax, [math]::Max(1, $level))
    return (Snap-Iso (400 * [math]::Pow(2, $LevelStep * ($l - 7))))
}

# Ladder strengths as a list [for vpy and the window]
function Get-LadderText([double]$scale) {
    if ($scale -le 0) { $scale = 1.0 }
    return ((@($HLadder | ForEach-Object { ([math]::Round($_ * $scale, 3)).ToString('0.###', $inv) })) -join ',')
}

# 1.1 grain amount in percent of the removed grain [100 = all of it back]. 1.1 kept a multiplier
# [1 to 8] under the same profile key: those values mean 100%.
function Get-GrainPct {
    $v = To-Num $GrainPct
    if ($v -lt 10 -or $v -gt 400) { $v = 100.0 }
    return $v
}

# Table ISO for a plan row: the plan's ISO is the grain at 100%; amplitude follows the square root of ISO,
# so 80% of the grain is 0.64 times the ISO
function Get-GrainIso([int]$iso) {
    $k = (Get-GrainPct) / 100.0
    $v = [math]::Round($iso * $k * $k / 10.0) * 10
    return [int][math]::Min(25600, [math]::Max(25, $v))
}

# Table ISO for the static grain choices [ISO 200/400/800 or the window's ISO]: the plain ISO gave back
# only about half of the grain, so it is raised as in 1.1 [x2.8 at 100%]
function Get-StaticIso([int]$iso) {
    return (Get-GrainIso ([int][math]::Round($iso * $RelGrainMul)))
}

# ISO rounded to sixths of an octave [then to 10], kept between 25 and 25600
function Quant-Iso([double]$iso) {
    if ($iso -le 25) { return 25 }
    $q = [math]::Pow(2, [math]::Round(6.0 * [math]::Log($iso, 2)) / 6.0)
    $v = [math]::Round($q / 10.0) * 10
    return [int][math]::Min(25600, [math]::Max(25, $v))
}

# 1.1 grain model of one film [knlm_calibration.txt]: k = KNLMeansCL strength per unit of grain that removes
# RemoveShare of the grain energy, curve = how much grain is left [share of the amplitude] at strength x grain,
# c400 = grain the ISO 400 table puts back at this output size [the same 10-bit measure]
function Read-NoiseModel([string]$path) {
    if ($path -eq '' -or -not (Test-Path -LiteralPath $path)) { return $null }
    try {
        $kv = Read-KeyValueFile $path
        $k = To-Num $kv['k']
        if ($k -le 0) { return $null }
        $xs = New-Object System.Collections.Generic.List[double]
        $rs = New-Object System.Collections.Generic.List[double]
        foreach ($pr in ([string]$kv['curve']).Split(';')) {
            $ab = $pr.Split(':')
            if ($ab.Count -eq 2) { $xs.Add((To-Num $ab[0])); $rs.Add((To-Num $ab[1])) }
        }
        if ($xs.Count -lt 3) { return $null }
        $c = To-Num $kv['c400']
        if ($c -le 0) { $c = 2.0 }
        $mo = New-Object PSObject -Property @{ K = $k; X = $xs.ToArray(); R = $rs.ToArray(); C400 = $c; Floor = (To-Num $kv['floor']); XK = $k; KB = 0.0; KGRef = 1.0; KGMin = 0.0; KGMax = 1e9; Floor0 = (To-Num $kv['floor0']); Q = (To-Num $kv['texture']); Clean = ([string]$kv['clean'] -eq '1') }
        if ($mo.Q -le 0) { $mo.Q = 1.0 }
        $mo.XK = Get-XForShare $mo $RemoveShare
        # rc7: the strength trend over the chunks [b, film grain, grain range]
        $kf = @(([string]$kv['kfit']).Split(',') | Where-Object { $_.Trim() -ne '' })
        if ($kf.Count -eq 4 -and (To-Num $kf[1]) -gt 0) {
            $mo.KB = [math]::Max(-0.5, [math]::Min(0.5, (To-Num $kf[0]))); $mo.KGRef = To-Num $kf[1]; $mo.KGMin = To-Num $kf[2]; $mo.KGMax = To-Num $kf[3]
            if ($mo.KGMax -lt $mo.KGMin) { $mo.KB = 0.0 }
        }
        return $mo
    }
    catch { return $null }
}

# Share of the grain amplitude left at strength/grain = x [linear between the measured points]
function Get-ResidualShare($m, [double]$x) {
    if ($x -le 0) { return 1.0 }
    $px = $m.X
    $pr = $m.R
    if ($x -le $px[0]) { return [math]::Min(1.0, 1.0 - (1.0 - $pr[0]) * $x / [math]::Max(1e-6, $px[0])) }
    for ($i = 1; $i -lt $px.Count; $i++) {
        if ($x -le $px[$i]) {
            $t = ($x - $px[$i - 1]) / [math]::Max(1e-6, $px[$i] - $px[$i - 1])
            return [math]::Min(1.0, [math]::Max(0.0, $pr[$i - 1] + ($pr[$i] - $pr[$i - 1]) * $t))
        }
    }
    return [math]::Max(0.0, $pr[$pr.Count - 1])
}

# One scene of the measured plan: @(level, ISO of the grain to put back at 100%)
# 1.1: strength per unit of grain that leaves the wanted share of the grain [inverse of the measured curve],
# so the share can change without measuring the film again
function Get-XForShare($m, [double]$share) {
    $want = [math]::Sqrt([math]::Max(0.0, 1.0 - $share))
    $px = $m.X
    $pr = $m.R
    if ($want -ge $pr[0]) { return [math]::Max(1e-4, $px[0] * (1.0 - $want) / [math]::Max(1e-6, 1.0 - $pr[0])) }
    for ($i = 1; $i -lt $px.Count; $i++) {
        if ($want -ge $pr[$i]) {
            $d = $pr[$i - 1] - $pr[$i]
            $t = 0.0
            if ($d -gt 1e-9) { $t = ($pr[$i - 1] - $want) / $d }
            return ($px[$i - 1] + ($px[$i] - $px[$i - 1]) * $t)
        }
    }
    return $px[$px.Count - 1]
}

# The scene's grain without the picture floor, and its strength trend factor [rc7: when the film's chunks
# showed that grainier scenes need more (or less) strength per unit of grain, this scene's strength follows
# that trend, and its curve is the film's stretched by the same factor]
# 1.2.1-rc19: what the texture check took off the grain no longer goes into the floor each scene subtracts:
# the scene subtracts the floor of the strength ladder, and its grain is scaled by the texture check. A floor
# raised by the check sat at the noise of a typical scene in a heavy-grain film [Home Alone 2: floor 3.32,
# median scene 3.30], so most scenes came out with no grain: no denoise, ISO 25 and a very big file. Grain
# models from before rc19 [no floor0] keep the old way.
function Get-MeasuredSigma($m, [double]$measured) {
    if ([double]$m.Floor0 -gt 0) { $sigma = [math]::Sqrt([math]::Max(0.0, $measured * $measured - $m.Floor0 * $m.Floor0)) * [double]$m.Q }
    else { $sigma = [math]::Sqrt([math]::Max(0.0, $measured * $measured - $m.Floor * $m.Floor)) }
    $adj = 1.0
    if ($sigma -gt 0.05 -and $m.KB -ne 0 -and $m.KGRef -gt 0) {
        $sc = [math]::Min($m.KGMax, [math]::Max($m.KGMin, $sigma))
        $adj = [math]::Pow($sc / $m.KGRef, $m.KB)
    }
    return @($sigma, $adj)
}

# 1.2.0: the grain a level leaves and the grain put back for it: @(iso, share of the grain left). The plan
# works out the level first [and evens it out], then this, so the grain put back always matches the level
# that runs.
function Get-MeasuredAtLevel($m, [double]$measured, [int]$lvl) {
    $sa = Get-MeasuredSigma $m $measured
    $sigma = [double]$sa[0]; $adj = [double]$sa[1]
    if ($sigma -le 0.05) { return @(25.0, 1.0) }
    $left = 1.0
    if ($lvl -gt 0) { $left = Get-ResidualShare $m ([double]$HLadder[$lvl] / $sigma / $adj) }
    $removed = $sigma * [math]::Sqrt([math]::Max(0.0, 1.0 - $left * $left))
    $iso = 400.0 * [math]::Pow($removed / $m.C400, 2)
    return @($iso, $left)
}

# The level that removes the wanted share of a scene's grain. 1.2.0: $xkScene, the strength per unit of grain
# for this scene's own removal share [0: the film's]. Returns @(level, iso, share of the grain left).
function Get-MeasuredScene($m, [double]$measured, [double]$scale, [double]$xkScene = 0) {
    $sa = Get-MeasuredSigma $m $measured
    $sigma = [double]$sa[0]; $adj = [double]$sa[1]
    if ($sigma -le 0.05) { return @(0, 25.0, 1.0) }
    $xk = $m.XK
    if ($xkScene -gt 0) { $xk = $xkScene }
    $h = $xk * $adj * $scale * $sigma
    $top = [double]$HLadder[$TopLevel]
    if ($h -gt $top) { $h = $top }
    $lvl = 0
    if ($h -ge 0.75 * $HLadder[1]) {
        $bd = [double]::MaxValue
        for ($l = 1; $l -le $TopLevel; $l++) {
            $d = [math]::Abs([math]::Log($h / $HLadder[$l]))
            if ($d -lt $bd) { $bd = $d; $lvl = $l }
        }
    }
    $at = Get-MeasuredAtLevel $m $measured $lvl
    return @($lvl, [double]$at[0], [double]$at[1])
}

# 1.2.0: each scene's removal share. The chosen share [RemoveShare] is the middle; a scene moves from it by up to
# AdaptShare, by what was measured:
#   - its grain against the film's typical grain [the most weight]: grainier scenes lose more [their noise
#     costs the most bits, and the grain put back covers it], cleaner ones keep more of their real texture;
#   - its brightness: dark scenes keep more [heavy denoising in shadows blotches and bands, and real grain
#     hides banding];
#   - how fast it is cut against the film [cuts in the minute around it]: fast scenes lose a little more,
#     since grain is hard to see in motion and costly to encode;
#   - a scene with no grain sample stays in the middle.
# Neighbouring scenes move at most 4 points apart, so the change does not show at the cuts. The grain put back
# is still what was removed, so a scene that loses more grain gets more grain synthesis back.
$script:SharesHaveLuma = $false
function Get-SceneShares($segs, [double[]]$noise, [double]$median, [double[]]$sT, [double[]]$sL, $cuts) {
    $n = $segs.Count
    $out = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) { $out[$i] = $RemoveShare }
    $script:SharesHaveLuma = $false
    if ($AdaptShare -le 0 -or $n -eq 0) { return , $out }
    # brightness per scene [the median of its samples]
    $luma = New-Object double[] $n
    $haveLuma = 0
    $ptr = 0
    for ($i = 0; $i -lt $n; $i++) {
        $s0 = [double]$segs[$i][0]; $s1 = [double]$segs[$i][1]
        while ($ptr -lt $sT.Length -and $sT[$ptr] -lt $s0) { $ptr++ }
        $vals = New-Object System.Collections.Generic.List[double]
        $q = $ptr
        while ($q -lt $sT.Length -and $sT[$q] -lt $s1) {
            if ($q -lt $sL.Length -and $sL[$q] -ge 0) { $vals.Add($sL[$q]) }
            $q++
        }
        if ($vals.Count -gt 0) { $luma[$i] = Get-Median $vals.ToArray(); $haveLuma++ } else { $luma[$i] = -1 }
    }
    $script:SharesHaveLuma = ($haveLuma -gt 0)
    # cuts in the minute around each scene, and the film's typical pace
    $ct = @($cuts | ForEach-Object { [double]$_ } | Sort-Object)
    $dens = New-Object double[] $n
    for ($i = 0; $i -lt $n; $i++) {
        $c = ([double]$segs[$i][0] + [double]$segs[$i][1]) / 2.0
        $k = 0
        foreach ($t in $ct) { if ($t -ge $c - 30 -and $t -le $c + 30) { $k++ } }
        $dens[$i] = $k
    }
    $densMed = Get-Median ([double[]]$dens)
    for ($i = 0; $i -lt $n; $i++) {
        if ($noise[$i] -le 0) { continue }
        # grain: octaves against the film's typical scene, -1..1
        $g = [math]::Max(-1.0, [math]::Min(1.0, [math]::Log([math]::Max($noise[$i], 0.01) / [math]::Max($median, 0.01), 2)))
        $t = 0.6 * $g
        # brightness [10-bit, video black at 64]: the full effect for a scene averaging about 100 [very dark],
        # half at 200, none from 300 up [an ordinary scene]
        if ($luma[$i] -ge 0) { $t -= 0.45 * [math]::Max(0.0, [math]::Min(1.0, (300.0 - $luma[$i]) / 200.0)) }
        # pace: octaves of cuts per minute against the film's typical pace, -1..1
        $pace = [math]::Max(-1.0, [math]::Min(1.0, [math]::Log(($dens[$i] + 1.0) / ($densMed + 1.0), 2)))
        $t += 0.2 * $pace
        $t = [math]::Max(-1.0, [math]::Min(1.0, $t))
        $out[$i] = $RemoveShare + $AdaptShare * $t
    }
    # neighbours at most 4 points apart, both ways
    for ($i = 1; $i -lt $n; $i++) { $out[$i] = [math]::Min($out[$i - 1] + 0.04, [math]::Max($out[$i - 1] - 0.04, $out[$i])) }
    for ($i = $n - 2; $i -ge 0; $i--) { $out[$i] = [math]::Min($out[$i + 1] + 0.04, [math]::Max($out[$i + 1] - 0.04, $out[$i])) }
    for ($i = 0; $i -lt $n; $i++) { $out[$i] = [math]::Min(0.98, [math]::Max(0.3, $out[$i])) }
    $script:ShareLuma = $luma
    $script:ShareDens = $dens
    return , $out
}

# plan_shares.txt: every scene's removal share, the grain its level really leaves [the table build lowers the
# dark-tone grain by that scene's own figure], its brightness and pace
$script:ShareLuma = $null
$script:ShareDens = $null
function Write-SceneShares($segs, [double[]]$shares, [double[]]$left) {
    try {
        $ls = @('start,end,share,left,brightness,cuts_per_minute')
        for ($i = 0; $i -lt $segs.Count; $i++) {
            $lu = -1.0; $de = 0.0
            if ($null -ne $script:ShareLuma -and $i -lt $script:ShareLuma.Length) { $lu = $script:ShareLuma[$i] }
            if ($null -ne $script:ShareDens -and $i -lt $script:ShareDens.Length) { $de = $script:ShareDens[$i] }
            $ls += ((Fmt3 $segs[$i][0]) + ',' + (Fmt3 $segs[$i][1]) + ',' + (Fmt3 $shares[$i]) + ',' + (Fmt3 $left[$i]) + ',' + (Fmt3 $lu) + ',' + (Fmt3 $de))
        }
        [System.IO.File]::WriteAllLines((Join-Path $WorkDir 'plan_shares.txt'), [string[]]$ls)
    }
    catch { }
}

# 1.2.0: the grain each scene's level leaves [plan_shares.txt], by start time [0.1 s]; empty when absent
function Read-SceneLeft {
    $map = @{}
    $p = Join-Path $WorkDir 'plan_shares.txt'
    if (-not (Test-Path -LiteralPath $p)) { return $map }
    try {
        $ls = @(Get-Content -LiteralPath $p)
        if ($ls.Count -lt 2) { return $map }
        $li = [array]::IndexOf([string[]]$ls[0].Split(','), 'left')
        if ($li -lt 0) { return $map }
        for ($k = 1; $k -lt $ls.Count; $k++) {
            $f = $ls[$k].Split(',')
            if ($f.Count -gt $li) { $map[[math]::Round([double]::Parse($f[0], $inv), 1)] = [double]::Parse($f[$li], $inv) }
        }
    }
    catch { }
    return $map
}

# One-scene flicker of a single level is evened out [the scene takes its neighbours' level]; real jumps of
# two levels or more are kept
function Remove-LevelFlicker([int[]]$lv) {
    $n = $lv.Count
    $sm = New-Object int[] $n
    for ($i = 0; $i -lt $n; $i++) { $sm[$i] = $lv[$i] }
    for ($i = 1; $i -lt ($n - 1); $i++) {
        if (($lv[$i - 1] -eq $lv[$i + 1]) -and ([math]::Abs($lv[$i] - $lv[$i - 1]) -eq 1)) { $sm[$i] = $lv[$i - 1] }
    }
    return , $sm
}

# Grain ISO steps [the same ladder as BlueSwordM's photon noise sets]
$IsoLadder = @(100, 200, 260, 320, 400, 500, 600, 800, 1000, 1200, 1400, 1600, 3200, 6400)

# Nearest ladder step, measured in octaves
function Snap-Iso([double]$iso) {
    if ($iso -le 0) { return 400 }
    $best = $IsoLadder[0]
    $bd = [double]::MaxValue
    foreach ($v in $IsoLadder) {
        $d = [math]::Abs([math]::Log($iso / $v, 2))
        if ($d -lt $bd) { $bd = $d; $best = $v }
    }
    return [int]$best
}

function Get-Median([double[]]$values) {
    $s = @($values | Sort-Object)
    $n = $s.Count
    if ($n -eq 0) { return 0.0 }
    if (($n % 2) -eq 1) { return [double]$s[[int](($n - 1) / 2)] }
    $hi = [int]($n / 2)
    return (([double]$s[$hi - 1]) + ([double]$s[$hi])) / 2.0
}

function Format-Clock([double]$sec) {
    return ([timespan]::FromSeconds([math]::Max(0, $sec))).ToString('hh\:mm\:ss')
}

function Read-Tail([string]$path) {
    try {
        $fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $len = $fs.Length
            $start = [math]::Max(0, $len - 8192)
            $null = $fs.Seek($start, [System.IO.SeekOrigin]::Begin)
            $buf = New-Object byte[] ($len - $start)
            $n = $fs.Read($buf, 0, $buf.Length)
            return [System.Text.Encoding]::ASCII.GetString($buf, 0, $n)
        }
        finally { $fs.Close() }
    }
    catch { return '' }
}

# ---------------------------------------------------------------------------------------------
# Running ffmpeg / ffprobe and reading their output as UTF-8 (titles and paths with diacritics stay intact)
# ---------------------------------------------------------------------------------------------
# One argument for a Windows command line [the C runtime's rules: backslashes before a quote and at the end
# of a quoted argument are doubled, so a folder like "D:\My Films\" stays one argument]
function Quote-Arg([string]$a, [switch]$Always) {
    if ($a -eq '') { return '""' }
    if (-not $Always -and $a -notmatch '[\s"]') { return $a }
    $q = [regex]::Replace($a, '(\\*)"', { param($m) $m.Groups[1].Value + $m.Groups[1].Value + '\"' })
    $q = [regex]::Replace($q, '(\\+)$', { param($m) $m.Groups[1].Value + $m.Groups[1].Value })
    return '"' + $q + '"'
}

# 1.1.1: ffprobe answers about a file are kept per file version [path, size and date] for the window's life,
# filled ahead of time by Prefetch-Probes [several files at once] and saved with the queue, so a file is not
# read again when it is added, shown or restored. Only ffprobe runs whose last argument is an existing file.
$script:ProbeCache = @{}
$ProbeSets = @(
    @('-v', 'error', '-select_streams', 'v:0', '-show_streams', '-show_format', '-of', 'json'),
    @('-v', 'error', '-select_streams', 'v:0', '-read_intervals', '%+#3', '-show_frames', '-of', 'json'),
    @('-v', 'error', '-select_streams', 'a', '-show_streams', '-of', 'json'),
    @('-v', 'error', '-select_streams', 's', '-show_streams', '-of', 'json')
)

function Get-ProbeKey([string]$exe, [string[]]$argv) {
    if ($null -eq $argv -or $argv.Count -lt 2) { return $null }
    if ([System.IO.Path]::GetFileNameWithoutExtension($exe) -ne 'ffprobe') { return $null }
    try {
        $fi = New-Object System.IO.FileInfo($argv[$argv.Count - 1])
        if (-not $fi.Exists) { return $null }
        return ($fi.FullName + '|' + $fi.Length + '|' + $fi.LastWriteTimeUtc.Ticks + '|' + (($argv[0..($argv.Count - 2)]) -join ' '))
    }
    catch { return $null }
}

function New-NativeStart([string]$exe, [string[]]$argv, [string]$cwd = '') {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = (($argv | ForEach-Object { Quote-Arg $_ }) -join ' ')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $psi.CreateNoWindow = $true
    if ($cwd -ne '') { $psi.WorkingDirectory = $cwd }
    $p = [System.Diagnostics.Process]::Start($psi)
    return (New-Object PSObject -Property @{ P = $p; OutTask = $p.StandardOutput.ReadToEndAsync(); ErrTask = $p.StandardError.ReadToEndAsync() })
}

# Runs the four ffprobe reads of every file not cached yet, up to 6 at a time, while the window keeps drawing
function Prefetch-Probes([string[]]$paths) {
    $todo = New-Object System.Collections.Generic.Queue[object]
    try { $ffprobe = Get-Tool 'ffprobe' } catch { return }
    foreach ($path in $paths) {
        foreach ($set in $ProbeSets) {
            $argv = [string[]]($set + @($path))
            $key = Get-ProbeKey $ffprobe $argv
            if ($null -ne $key -and -not $script:ProbeCache.ContainsKey($key)) { $todo.Enqueue(@($key, $argv)) }
        }
    }
    $total = $todo.Count
    if ($total -eq 0) { return }
    $running = New-Object System.Collections.Generic.List[object]
    $done = 0
    while ($todo.Count -gt 0 -or $running.Count -gt 0) {
        while ($running.Count -lt 6 -and $todo.Count -gt 0) {
            $job = $todo.Dequeue()
            try { $r = New-NativeStart $ffprobe $job[1]; $r | Add-Member -NotePropertyName Key -NotePropertyValue $job[0]; $running.Add($r) } catch { $done++ }
        }
        for ($i = $running.Count - 1; $i -ge 0; $i--) {
            $r = $running[$i]
            if ($r.P.HasExited -and $r.OutTask.IsCompleted -and $r.ErrTask.IsCompleted) {
                if ($r.P.ExitCode -eq 0) { $script:ProbeCache[$r.Key] = New-Object PSObject -Property @{ Out = $r.OutTask.Result; Err = $r.ErrTask.Result; Code = 0 } }
                $running.RemoveAt($i)
                $done++
            }
        }
        if ($null -ne $G -and $null -ne $G.txtStage) { $G.txtStage.Text = ((T 'Reading file {0} of {1}: {2}') -f ([math]::Ceiling($done / $ProbeSets.Count)), ([math]::Ceiling($total / $ProbeSets.Count)), '') }
        if ($script:GuiPump) { Pump-Ui }
        Start-Sleep -Milliseconds 30
    }
}

function Invoke-Native([string]$exe, [string[]]$argv, [string]$cwd = '') {
    $key = Get-ProbeKey $exe $argv
    if ($null -ne $key -and $script:ProbeCache.ContainsKey($key)) { return $script:ProbeCache[$key] }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = (($argv | ForEach-Object { Quote-Arg $_ }) -join ' ')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $psi.CreateNoWindow = $true
    if ($cwd -ne '') { $psi.WorkingDirectory = $cwd }
    $p = [System.Diagnostics.Process]::Start($psi)
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    # In the window, keep it responsive while the program runs [GPU test, version checks, ...]
    if ($script:GuiPump) { while (-not $p.HasExited) { Pump-Ui; Start-Sleep -Milliseconds 40 } }
    $p.WaitForExit()
    $res = New-Object PSObject -Property @{ Out = $outTask.Result; Err = $errTask.Result; Code = $p.ExitCode }
    if ($null -ne $key -and $res.Code -eq 0) { $script:ProbeCache[$key] = $res }
    return $res
}

function Get-Tool([string]$name) { return (Get-Command $name -ErrorAction Stop).Source }

# 1.1.1: the C# helpers are compiled once into a small DLL in %LOCALAPPDATA%\RazAV1\types [named by a hash
# of their source, so a new version compiles its own] and loaded from there, instead of being compiled again
# by every helper process. Anything going wrong falls back to compiling in memory as before.
function Add-CachedType([string]$typeName, [string]$source, [string[]]$refs = @()) {
    if ($typeName -as [type]) { return }
    $dll = $null
    try {
        $dir = Join-Path $env:LOCALAPPDATA 'RazAV1\types'
        $sha = [System.Security.Cryptography.SHA1]::Create()
        $hash = ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($source + '|' + ($refs -join ','))))).Replace('-', '').Substring(0, 16)
        $dll = Join-Path $dir ($typeName + '_' + $hash + '.dll')
        if (-not (Test-Path -LiteralPath $dll)) {
            New-Item -ItemType Directory -Force -Path $dir | Out-Null
            if ($refs.Count -gt 0) { Add-Type -TypeDefinition $source -Language CSharp -ReferencedAssemblies $refs -OutputAssembly $dll -OutputType Library }
            else { Add-Type -TypeDefinition $source -Language CSharp -OutputAssembly $dll -OutputType Library }
        }
        if (-not ($typeName -as [type])) { Add-Type -Path $dll }
    }
    catch {
        # a broken cache file [a stopped compile] is removed, so the next start builds it again
        try { if ($null -ne $dll -and -not ($typeName -as [type])) { Remove-Item -LiteralPath $dll -Force -ErrorAction SilentlyContinue } } catch { }
    }
    if ($typeName -as [type]) { return }
    if ($refs.Count -gt 0) { Add-Type -TypeDefinition $source -Language CSharp -ReferencedAssemblies $refs }
    else { Add-Type -TypeDefinition $source -Language CSharp }
}

function Get-Json($result) {
    if ($null -eq $result -or $null -eq $result.Out -or $result.Out.Trim() -eq '') { return $null }
    return ($result.Out | ConvertFrom-Json)
}

# "34000/50000" -> 0.68, "1000" -> 1000, anything else -> 0
function To-Num($v) {
    if ($null -eq $v) { return 0.0 }
    $s = ([string]$v).Trim()
    if ($s -match '^(-?[0-9.]+)\s*/\s*([0-9.]+)$') {
        $d = [double]::Parse($Matches[2], $inv)
        if ($d -eq 0) { return 0.0 }
        return [double]::Parse($Matches[1], $inv) / $d
    }
    $r = 0.0
    if ([double]::TryParse($s, [System.Globalization.NumberStyles]::Float, $inv, [ref]$r)) { return $r }
    return 0.0
}

function F4([double]$x) { return $x.ToString('0.0000', $inv) }

function Format-HM([double]$sec) {
    if ($sec -lt 0) { $sec = 0 }
    return ('{0}h {1:00}m' -f [math]::Floor($sec / 3600), [math]::Floor(($sec % 3600) / 60))
}

# Progress text for modes whose stdout is read by the batch file
function Say([string]$m) { [Console]::Error.WriteLine($m) }

function Clean-Text([string]$s) { return (($s -replace '[\|\r\n]', '/').Trim()) }

# ---------------------------------------------------------------------------------------------
# Noise estimator (C#): reads a mono y4m stream from ffmpeg and returns a robust noise estimate.
# Lower quartile of |Laplacian-of-Laplacian| over non-flat pixels. In tests it stays nearly flat
# across very different content and rises almost linearly with the amount of noise.
# Result unit: 10-bit luma levels.
# ---------------------------------------------------------------------------------------------
$noiseSource = @'
using System;
using System.Diagnostics;
using System.IO;
using System.Text;

public static class GrainNoise
{
    public static string LastMessage = "";

    public static double Measure(string exe, string arguments)
    {
        LastMessage = "";
        ProcessStartInfo psi = new ProcessStartInfo(exe, arguments);
        psi.UseShellExecute = false;
        psi.RedirectStandardOutput = true;
        psi.RedirectStandardError = true;
        psi.CreateNoWindow = true;

        StringBuilder err = new StringBuilder();
        Process p = new Process();
        p.StartInfo = psi;
        p.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e)
        {
            if (e.Data != null) { lock (err) { err.AppendLine(e.Data); } }
        };
        p.Start();
        p.BeginErrorReadLine();

        double sum = 0.0;
        int count = 0;
        try
        {
            Stream o = p.StandardOutput.BaseStream;
            string header = ReadLine(o);
            if (header == null || !header.StartsWith("YUV4MPEG2"))
            {
                LastMessage = "no video data from ffmpeg";
            }
            else
            {
                int w = 0;
                int h = 0;
                int bps = 1;
                string[] toks = header.Split(' ');
                for (int i = 0; i < toks.Length; i++)
                {
                    string t = toks[i];
                    if (t.Length > 1 && t[0] == 'W') { int.TryParse(t.Substring(1), out w); }
                    else if (t.Length > 1 && t[0] == 'H') { int.TryParse(t.Substring(1), out h); }
                    else if (t.StartsWith("Cmono") && t.Length > 5) { bps = 2; }
                }
                if (w < 16 || h < 16)
                {
                    LastMessage = "bad frame size in stream header";
                }
                else
                {
                    byte[] buf = new byte[w * h * bps];
                    int[] plane = new int[w * h];
                    int[] hist = new int[16 * 4095 + 2];
                    while (true)
                    {
                        string fl = ReadLine(o);
                        if (fl == null || !fl.StartsWith("FRAME")) { break; }
                        if (!ReadFully(o, buf, buf.Length)) { break; }
                        double v = Estimate(buf, plane, hist, w, h, bps);
                        if (v >= 0.0) { sum += v; count++; }
                    }
                }
            }
        }
        finally
        {
            try
            {
                if (!p.WaitForExit(15000)) { p.Kill(); }
                p.WaitForExit();
            }
            catch { }
        }

        if (count == 0)
        {
            lock (err) { LastMessage = LastMessage + " " + err.ToString(); }
            return -1.0;
        }
        return sum / count;
    }

    public static string ScanErr = "";
    // 1.2.0: the mean brightness of every grey frame [10-bit], for the per-scene removal share
    public static double[] ScanLuma = new double[0];

    // One ffmpeg run for the whole film: scene cuts arrive on stderr (showinfo), and a grey frame every
    // 1/sampleRate seconds arrives on stdout as y4m. Returns one noise value per grey frame (-1 = unusable).
    public static double[] Scan(string exe, string arguments, double sampleRate, double duration)
    {
        ScanErr = "";
        ProcessStartInfo psi = new ProcessStartInfo(exe, arguments);
        psi.UseShellExecute = false;
        psi.RedirectStandardOutput = true;
        psi.RedirectStandardError = true;
        psi.CreateNoWindow = true;
        StringBuilder err = new StringBuilder();
        Process p = new Process();
        p.StartInfo = psi;
        p.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e)
        {
            if (e.Data != null) { lock (err) { err.AppendLine(e.Data); } }
        };
        p.Start();
        p.BeginErrorReadLine();
        System.Collections.Generic.List<double> vals = new System.Collections.Generic.List<double>();
        System.Collections.Generic.List<double> lumas = new System.Collections.Generic.List<double>();
        try
        {
            Stream o = p.StandardOutput.BaseStream;
            string header = ReadLine(o);
            if (header != null && header.StartsWith("YUV4MPEG2"))
            {
                int w = 0;
                int h = 0;
                int bps = 1;
                string[] toks = header.Split(' ');
                for (int i = 0; i < toks.Length; i++)
                {
                    string t = toks[i];
                    if (t.Length > 1 && t[0] == 'W') { int.TryParse(t.Substring(1), out w); }
                    else if (t.Length > 1 && t[0] == 'H') { int.TryParse(t.Substring(1), out h); }
                    else if (t.StartsWith("Cmono") && t.Length > 5) { bps = 2; }
                }
                if (w >= 16 && h >= 16)
                {
                    byte[] buf = new byte[w * h * bps];
                    int[] plane = new int[w * h];
                    int[] hist = new int[16 * 4095 + 2];
                    int lastPct = -1;
                    while (true)
                    {
                        string fl = ReadLine(o);
                        if (fl == null || !fl.StartsWith("FRAME")) { break; }
                        if (!ReadFully(o, buf, buf.Length)) { break; }
                        vals.Add(Estimate(buf, plane, hist, w, h, bps));
                        long lsum = 0;
                        int lcnt = 0;
                        for (int li = 0; li < w * h; li += 7) { lsum += plane[li]; lcnt++; }
                        double lm = lcnt > 0 ? (double)lsum / lcnt : -1;
                        if (bps == 1 && lm >= 0) lm *= 4.0;
                        lumas.Add(lm);
                        if (duration > 0)
                        {
                            int pct = (int)Math.Min(99.0, Math.Floor(100.0 * vals.Count / sampleRate / duration));
                            if (pct != lastPct)
                            {
                                lastPct = pct;
                                Console.Error.Write("\r  Scanning scene cuts and grain in one pass: " + pct + "%   ");
                            }
                        }
                    }
                }
            }
        }
        finally
        {
            try { p.WaitForExit(); } catch { }
        }
        Console.Error.WriteLine("\r  Scanning scene cuts and grain in one pass: done.      ");
        lock (err) { ScanErr = err.ToString(); }
        ScanLuma = lumas.ToArray();
        return vals.ToArray();
    }

    public static double Estimate(byte[] buf, int[] plane, int[] hist, int w, int h, int bps)
    {
        int n = w * h;
        if (bps == 2)
        {
            for (int i = 0; i < n; i++) { plane[i] = buf[2 * i] | (buf[2 * i + 1] << 8); }
        }
        else
        {
            for (int i = 0; i < n; i++) { plane[i] = buf[i]; }
        }
        return EstimatePlane(plane, hist, w, h);
    }

    // v7: grain clumps. The plane is averaged in 2x2 blocks [summed, so values stay integers] and measured
    // again; film grain is spatially correlated, and these coarser clumps are what costs the encoder bits.
    public static double EstimateCoarse(int[] plane, int[] coarse, int[] hist, int w, int h)
    {
        int cw = w / 2;
        int ch = h / 2;
        for (int y = 0; y < ch; y++)
        {
            int a = 2 * y * w;
            int b = a + w;
            int o = y * cw;
            for (int x = 0; x < cw; x++)
            {
                coarse[o + x] = plane[a + 2 * x] + plane[a + 2 * x + 1] + plane[b + 2 * x] + plane[b + 2 * x + 1];
            }
        }
        double v = EstimatePlane(coarse, hist, cw, ch);
        if (v < 0.0) { return -1.0; }
        return v / 2.0;
    }

    public static double EstimatePlane(int[] plane, int[] hist, int w, int h)
    {
        Array.Clear(hist, 0, hist.Length);
        long total = 0;
        for (int y = 1; y < h - 1; y++)
        {
            int row = y * w;
            for (int x = 1; x < w - 1; x++)
            {
                int c = row + x;
                int r = plane[c - w - 1] - 2 * plane[c - w] + plane[c - w + 1]
                      - 2 * plane[c - 1] + 4 * plane[c] - 2 * plane[c + 1]
                      + plane[c + w - 1] - 2 * plane[c + w] + plane[c + w + 1];
                if (r < 0) { r = -r; }
                if (r > 0 && r < hist.Length) { hist[r]++; total++; }
            }
        }
        if (total < 1000) { return -1.0; }
        double target = 0.25 * (double)total;
        double cum = 0.0;
        for (int i = 1; i < hist.Length; i++)
        {
            double cnt = (double)hist[i];
            if (cum + cnt >= target)
            {
                double frac = cnt > 0.0 ? (target - cum) / cnt : 0.0;
                double val = (i - 1) + frac + 0.5;
                return val / (0.3186 * 6.0);
            }
            cum += cnt;
        }
        return -1.0;
    }

    // v7: one noise value per frame [-1 = too flat to measure]. Reads any y4m the encoder pipeline can
    // produce [mono, 4:2:0, 4:2:2, 4:4:4, 8 to 16 bit]; only the luma plane is measured, chroma is skipped.
    // When Dual is set, MeasureFrames gives two values per frame: fine grain, then grain clumps
    public static bool Dual = false;

    public static double[] MeasureFrames(string exe, string arguments)
    {
        LastMessage = "";
        ProcessStartInfo psi = new ProcessStartInfo(exe, arguments);
        psi.UseShellExecute = false;
        psi.RedirectStandardOutput = true;
        psi.RedirectStandardError = true;
        psi.CreateNoWindow = true;
        StringBuilder err = new StringBuilder();
        Process p = new Process();
        p.StartInfo = psi;
        p.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e)
        {
            if (e.Data != null) { lock (err) { if (err.Length < 20000) { err.AppendLine(e.Data); } } }
        };
        p.Start();
        p.BeginErrorReadLine();
        System.Collections.Generic.List<double> vals = new System.Collections.Generic.List<double>();
        try
        {
            Stream o = p.StandardOutput.BaseStream;
            string header = ReadLine(o);
            if (header == null || !header.StartsWith("YUV4MPEG2"))
            {
                LastMessage = "no video data";
            }
            else
            {
                int w = 0;
                int h = 0;
                string cs = "420";
                string[] toks = header.Split(' ');
                for (int i = 0; i < toks.Length; i++)
                {
                    string t = toks[i];
                    if (t.Length > 1 && t[0] == 'W') { int.TryParse(t.Substring(1), out w); }
                    else if (t.Length > 1 && t[0] == 'H') { int.TryParse(t.Substring(1), out h); }
                    else if (t.Length > 1 && t[0] == 'C') { cs = t.Substring(1); }
                }
                int bps = 1;
                System.Text.RegularExpressions.Match bm = System.Text.RegularExpressions.Regex.Match(cs, "(\\d+)$");
                if (cs.StartsWith("mono"))
                {
                    if (cs.Length > 4) { bps = 2; }
                }
                else if (cs.Contains("p") && bm.Success && int.Parse(bm.Groups[1].Value) > 8) { bps = 2; }
                long chroma = 0;
                int cw = (w + 1) / 2;
                int ch = (h + 1) / 2;
                if (cs.StartsWith("mono")) { chroma = 0; }
                else if (cs.StartsWith("444")) { chroma = 2L * w * h; }
                else if (cs.StartsWith("422")) { chroma = 2L * cw * h; }
                else { chroma = 2L * cw * ch; }
                if (w < 16 || h < 16)
                {
                    LastMessage = "bad frame size in stream header";
                }
                else
                {
                    byte[] buf = new byte[w * h * bps];
                    byte[] skip = new byte[Math.Max(1L, chroma * bps)];
                    int[] plane = new int[w * h];
                    int[] coarse = new int[(w / 2) * (h / 2)];
                    int[] hist = new int[16 * 4095 * 4 + 2];
                    while (true)
                    {
                        string fl = ReadLine(o);
                        if (fl == null || !fl.StartsWith("FRAME")) { break; }
                        if (!ReadFully(o, buf, buf.Length)) { break; }
                        if (chroma > 0 && !ReadFully(o, skip, (int)(chroma * bps))) { break; }
                        vals.Add(Estimate(buf, plane, hist, w, h, bps));
                        if (Dual) { vals.Add(EstimateCoarse(plane, coarse, hist, w, h)); }
                    }
                }
            }
        }
        finally
        {
            try
            {
                if (!p.WaitForExit(30000)) { p.Kill(); }
                p.WaitForExit();
            }
            catch { }
        }
        if (vals.Count == 0) { lock (err) { LastMessage = (LastMessage + " " + err.ToString()).Trim(); } }
        return vals.ToArray();
    }

    // v7: runs "a | b" without cmd.exe [no quoting trouble with .bat wrappers]. Returns b's stderr.
    public static int PipeCode = 0;
    public static string Pipe(string exeA, string argsA, string exeB, string argsB)
    {
        ProcessStartInfo pa = new ProcessStartInfo(exeA, argsA);
        pa.UseShellExecute = false;
        pa.RedirectStandardOutput = true;
        pa.RedirectStandardError = true;
        pa.CreateNoWindow = true;
        ProcessStartInfo pb = new ProcessStartInfo(exeB, argsB);
        pb.UseShellExecute = false;
        pb.RedirectStandardInput = true;
        pb.RedirectStandardOutput = true;
        pb.RedirectStandardError = true;
        pb.CreateNoWindow = true;
        StringBuilder errB = new StringBuilder();
        Process b = new Process();
        b.StartInfo = pb;
        b.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e)
        {
            if (e.Data != null) { lock (errB) { if (errB.Length < 200000) { errB.AppendLine(e.Data); } } }
        };
        b.OutputDataReceived += delegate(object sender, DataReceivedEventArgs e) { };
        Process a = new Process();
        a.StartInfo = pa;
        a.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e) { };
        b.Start();
        b.BeginErrorReadLine();
        b.BeginOutputReadLine();
        a.Start();
        a.BeginErrorReadLine();
        try
        {
            Stream src = a.StandardOutput.BaseStream;
            Stream dst = b.StandardInput.BaseStream;
            byte[] buf = new byte[1 << 20];
            while (true)
            {
                int n = src.Read(buf, 0, buf.Length);
                if (n <= 0) { break; }
                try { dst.Write(buf, 0, n); } catch { break; }
            }
            try { dst.Close(); } catch { }
        }
        finally
        {
            try { if (!a.WaitForExit(10000)) { a.Kill(); } } catch { }
            try { b.WaitForExit(); } catch { }
        }
        PipeCode = b.ExitCode;
        lock (errB) { return errB.ToString(); }
    }

    // 1.1.1 grain shape. Reads y4m GRAY16 frames that hold the grain alone [residual + 32768; 0 = not
    // measured there: edges, deep shadows, clipped highlights] and averages the products of each pixel with
    // its neighbours up to ly rows above and lx columns either side. Every second row and column is a centre.
    // Returns (ly + 1) * (2 lx + 1) values [index dy * (2 lx + 1) + dx + lx, the neighbour at row - dy,
    // column + dx], then the number of frames read. Empty when nothing could be read.
    public static double[] ShapeStats(string exe, string arguments, int ly, int lx)
    {
        LastMessage = "";
        ProcessStartInfo psi = new ProcessStartInfo(exe, arguments);
        psi.UseShellExecute = false;
        psi.RedirectStandardOutput = true;
        psi.RedirectStandardError = true;
        psi.CreateNoWindow = true;
        StringBuilder err = new StringBuilder();
        Process p = new Process();
        p.StartInfo = psi;
        p.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e)
        {
            if (e.Data != null) { lock (err) { err.AppendLine(e.Data); } }
        };
        p.Start();
        p.BeginErrorReadLine();
        int nw = 2 * lx + 1;
        double[] sum = new double[(ly + 1) * nw];
        long[] cnt = new long[(ly + 1) * nw];
        int frames = 0;
        try
        {
            Stream o = p.StandardOutput.BaseStream;
            string header = ReadLine(o);
            if (header != null && header.StartsWith("YUV4MPEG2"))
            {
                int w = 0;
                int h = 0;
                bool wide = false;
                string[] toks = header.Split(' ');
                for (int i = 0; i < toks.Length; i++)
                {
                    string t = toks[i];
                    if (t.Length > 1 && t[0] == 'W') { int.TryParse(t.Substring(1), out w); }
                    else if (t.Length > 1 && t[0] == 'H') { int.TryParse(t.Substring(1), out h); }
                    else if (t.StartsWith("Cmono") && t.Length > 5) { wide = true; }
                }
                if (w >= 32 && h >= 32 && wide)
                {
                    byte[] buf = new byte[w * h * 2];
                    int[] v = new int[w * h];
                    while (true)
                    {
                        string fl = ReadLine(o);
                        if (fl == null || !fl.StartsWith("FRAME")) { break; }
                        if (!ReadFully(o, buf, buf.Length)) { break; }
                        for (int i = 0; i < v.Length; i++) { v[i] = buf[2 * i] | (buf[2 * i + 1] << 8); }
                        for (int y = ly; y < h; y += 2)
                        {
                            for (int x = lx; x < w - lx; x += 2)
                            {
                                int c = v[y * w + x];
                                if (c == 0) { continue; }
                                double a = c - 32768;
                                for (int dy = 0; dy <= ly; dy++)
                                {
                                    int row = (y - dy) * w + x;
                                    int dx0 = (dy == 0) ? 0 : -lx;
                                    for (int dx = dx0; dx <= lx; dx++)
                                    {
                                        int nb = v[row + dx];
                                        if (nb == 0) { continue; }
                                        int k = dy * nw + dx + lx;
                                        sum[k] += a * (nb - 32768);
                                        cnt[k]++;
                                    }
                                }
                            }
                        }
                        frames++;
                    }
                }
                else { LastMessage = "the grain shape stream is not 16-bit grey"; }
            }
            else { LastMessage = "no video data from vspipe"; }
        }
        finally
        {
            try
            {
                if (!p.WaitForExit(15000)) { p.Kill(); }
                p.WaitForExit();
            }
            catch { }
        }
        if (frames == 0 || cnt[lx] < 1000)
        {
            lock (err) { LastMessage = LastMessage + " " + err.ToString(); }
            return new double[0];
        }
        double[] r = new double[(ly + 1) * nw + 1];
        for (int k = 0; k < sum.Length; k++) { r[k] = (cnt[k] > 0) ? sum[k] / cnt[k] : 0.0; }
        // the row of the pixel itself was only gathered to the right; the left side mirrors it
        for (int dx = 1; dx <= lx; dx++) { r[lx - dx] = r[lx + dx]; }
        r[r.Length - 1] = frames;
        return r;
    }

    // rc7: the grain alone, read from the same frame differences as the shape, as one GRAY16 picture: the
    // luma difference [0 = edge or motion], under it the brightness, under that the two colour differences
    // side by side at half size [0 = not measured there]. Returns ShapeStats' table [mid brightness only,
    // as before, the frame count last], then the luma grain over all brightness and its sample count, at
    // mid brightness and count, then BandEdges.Length - 1 brightness bands [grain, count each], then Cb grain
    // and count, Cr grain and count. A grain value is the Laplacian measure of a frame difference [16-bit
    // units, so the grain of two frames]; -1 when there were too few samples. Texture does not change from
    // one frame to the next, so none of it is in these values.
    public static readonly int[] BandEdges = { 4096, 10240, 16384, 24576, 32768, 40960, 51200, 61440 };

    public static double[] GrainLook(string exe, string arguments, int ly, int lx)
    {
        LastMessage = "";
        ProcessStartInfo psi = new ProcessStartInfo(exe, arguments);
        psi.UseShellExecute = false;
        psi.RedirectStandardOutput = true;
        psi.RedirectStandardError = true;
        psi.CreateNoWindow = true;
        StringBuilder err = new StringBuilder();
        Process p = new Process();
        p.StartInfo = psi;
        p.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e)
        {
            if (e.Data != null) { lock (err) { if (err.Length < 20000) { err.AppendLine(e.Data); } } }
        };
        p.Start();
        p.BeginErrorReadLine();
        int nw = 2 * lx + 1;
        double[] sum = new double[(ly + 1) * nw];
        long[] cnt = new long[(ly + 1) * nw];
        int nb = BandEdges.Length - 1;
        int[][] hb = new int[nb][];
        long[] nbc = new long[nb];
        for (int k = 0; k < nb; k++) { hb[k] = new int[65536]; }
        int[] hAll = new int[65536];
        int[] hMid = new int[65536];
        int[] hU = new int[65536];
        int[] hV = new int[65536];
        long nAll = 0, nMid = 0, nU = 0, nV = 0;
        int frames = 0;
        try
        {
            Stream o = p.StandardOutput.BaseStream;
            string header = ReadLine(o);
            if (header != null && header.StartsWith("YUV4MPEG2"))
            {
                int w = 0;
                int ht = 0;
                bool wide = false;
                string[] toks = header.Split(' ');
                for (int i = 0; i < toks.Length; i++)
                {
                    string t = toks[i];
                    if (t.Length > 1 && t[0] == 'W') { int.TryParse(t.Substring(1), out w); }
                    else if (t.Length > 1 && t[0] == 'H') { int.TryParse(t.Substring(1), out ht); }
                    else if (t.StartsWith("Cmono") && t.Length > 5) { wide = true; }
                }
                int h = (int)Math.Round(ht / 2.5);
                if (w >= 32 && h >= 32 && wide && (w % 2) == 0 && (h % 2) == 0 && 2 * h + h / 2 == ht)
                {
                    int n = w * h;
                    int cw = w / 2;
                    int chh = h / 2;
                    byte[] buf = new byte[w * ht * 2];
                    int[] v = new int[n];
                    int[] br = new int[n];
                    int[] cu = new int[cw * chh];
                    int[] cv = new int[cw * chh];
                    while (true)
                    {
                        string fl = ReadLine(o);
                        if (fl == null || !fl.StartsWith("FRAME")) { break; }
                        if (!ReadFully(o, buf, buf.Length)) { break; }
                        for (int i = 0; i < n; i++)
                        {
                            v[i] = buf[2 * i] | (buf[2 * i + 1] << 8);
                            int j = 2 * (n + i);
                            br[i] = buf[j] | (buf[j + 1] << 8);
                        }
                        for (int y = 0; y < chh; y++)
                        {
                            int row = (2 * h + y) * w;
                            for (int x = 0; x < cw; x++)
                            {
                                int a = 2 * (row + x);
                                int b = 2 * (row + cw + x);
                                cu[y * cw + x] = buf[a] | (buf[a + 1] << 8);
                                cv[y * cw + x] = buf[b] | (buf[b + 1] << 8);
                            }
                        }
                        // the shape: mid brightness only [as ShapeStats]
                        for (int y = ly; y < h; y += 2)
                        {
                            for (int x = lx; x < w - lx; x += 2)
                            {
                                int ci = y * w + x;
                                int c = v[ci];
                                if (c == 0 || br[ci] < 6500 || br[ci] > 56000) { continue; }
                                double a = c - 32768;
                                for (int dy = 0; dy <= ly; dy++)
                                {
                                    int row = (y - dy) * w + x;
                                    int dx0 = (dy == 0) ? 0 : -lx;
                                    for (int dx = dx0; dx <= lx; dx++)
                                    {
                                        int q = row + dx;
                                        int nbv = v[q];
                                        if (nbv == 0 || br[q] < 6500 || br[q] > 56000) { continue; }
                                        int k = dy * nw + dx + lx;
                                        sum[k] += a * (nbv - 32768);
                                        cnt[k]++;
                                    }
                                }
                            }
                        }
                        // the grain level, by the brightness of each pixel
                        for (int y = 1; y < h - 1; y++)
                        {
                            for (int x = 1; x < w - 1; x++)
                            {
                                int c = y * w + x;
                                int r = Lap(v, c, w);
                                if (r <= 0) { continue; }
                                int b = br[c];
                                if (b >= 4096 && b < 61440) { hAll[r]++; nAll++; }
                                if (b >= 6500 && b <= 56000) { hMid[r]++; nMid++; }
                                for (int k = 0; k < nb; k++)
                                {
                                    if (b >= BandEdges[k] && b < BandEdges[k + 1]) { hb[k][r]++; nbc[k]++; break; }
                                }
                            }
                        }
                        for (int y = 1; y < chh - 1; y++)
                        {
                            for (int x = 1; x < cw - 1; x++)
                            {
                                int c = y * cw + x;
                                int r = Lap(cu, c, cw);
                                if (r > 0) { hU[r]++; nU++; }
                                r = Lap(cv, c, cw);
                                if (r > 0) { hV[r]++; nV++; }
                            }
                        }
                        frames++;
                    }
                }
                else { LastMessage = "the grain stream does not have the expected layout [" + w + "x" + ht + "]"; }
            }
            else { LastMessage = "no video data from vspipe"; }
        }
        finally
        {
            try
            {
                if (!p.WaitForExit(15000)) { p.Kill(); }
                p.WaitForExit();
            }
            catch { }
        }
        if (frames == 0 || cnt[lx] < 1000)
        {
            lock (err) { LastMessage = LastMessage + " " + err.ToString(); }
            return new double[0];
        }
        int sn = (ly + 1) * nw;
        System.Collections.Generic.List<double> res = new System.Collections.Generic.List<double>();
        double[] r0 = new double[sn];
        for (int k = 0; k < sn; k++) { r0[k] = (cnt[k] > 0) ? sum[k] / cnt[k] : 0.0; }
        for (int dx = 1; dx <= lx; dx++) { r0[lx - dx] = r0[lx + dx]; }
        res.AddRange(r0);
        res.Add(frames);
        res.Add(Pct25(hAll, nAll)); res.Add(nAll);
        res.Add(Pct25(hMid, nMid)); res.Add(nMid);
        for (int k = 0; k < nb; k++) { res.Add(Pct25(hb[k], nbc[k])); res.Add(nbc[k]); }
        res.Add(Pct25(hU, nU)); res.Add(nU);
        res.Add(Pct25(hV, nV)); res.Add(nV);
        return res.ToArray();
    }

    // |Laplacian| at c when all nine pixels were measured [none is 0], else 0; capped at 65535
    static int Lap(int[] p, int c, int w)
    {
        int a0 = p[c - w - 1], a1 = p[c - w], a2 = p[c - w + 1];
        int b0 = p[c - 1], b1 = p[c], b2 = p[c + 1];
        int c0 = p[c + w - 1], c1 = p[c + w], c2 = p[c + w + 1];
        if (a0 == 0 || a1 == 0 || a2 == 0 || b0 == 0 || b1 == 0 || b2 == 0 || c0 == 0 || c1 == 0 || c2 == 0) { return 0; }
        int r = a0 - 2 * a1 + a2 - 2 * b0 + 4 * b1 - 2 * b2 + c0 - 2 * c1 + c2;
        if (r < 0) { r = -r; }
        if (r > 65535) { r = 65535; }
        return r;
    }

    // The same 25th-percentile measure as EstimatePlane, from a histogram of |Laplacian|
    static double Pct25(int[] hist, long total)
    {
        if (total < 4000) { return -1.0; }
        double target = 0.25 * (double)total;
        double cum = 0.0;
        for (int i = 1; i < hist.Length; i++)
        {
            double c = (double)hist[i];
            if (cum + c >= target)
            {
                double frac = c > 0.0 ? (target - cum) / c : 0.0;
                return ((i - 1) + frac + 0.5) / (0.3186 * 6.0);
            }
            cum += c;
        }
        return -1.0;
    }

    // Average product at offset (oy, ox) [neighbour minus pixel] from ShapeStats' table
    static double At(double[] r, int ly, int lx, int oy, int ox)
    {
        if (oy > 0) { oy = -oy; ox = -ox; }
        int dy = -oy;
        if (dy > ly || ox > lx || ox < -lx) { return 0.0; }
        return r[dy * (2 * lx + 1) + ox + lx];
    }

    // AV1 film grain AR coefficients for the luma grain, in the order AV1 uses [rows -lag..0, columns
    // -lag..lag, up to the pixel itself], from the normal equations; damp adds a little to the diagonal so
    // the filter stays tame. Empty when the system cannot be solved.
    public static double[] SolveAr(double[] r, int ly, int lx, int lag, double damp)
    {
        int n = 2 * lag * (lag + 1);
        int[] oy = new int[n];
        int[] ox = new int[n];
        int q = 0;
        for (int y = -lag; y <= 0; y++)
        {
            for (int x = -lag; x <= lag; x++)
            {
                if (y == 0 && x == 0) { break; }
                oy[q] = y; ox[q] = x; q++;
            }
        }
        double r0 = At(r, ly, lx, 0, 0);
        if (r0 <= 0) { return new double[0]; }
        double[,] m = new double[n, n + 1];
        for (int j = 0; j < n; j++)
        {
            for (int k = 0; k < n; k++) { m[j, k] = At(r, ly, lx, oy[j] - oy[k], ox[j] - ox[k]) / r0; }
            m[j, j] += damp;
            m[j, n] = At(r, ly, lx, oy[j], ox[j]) / r0;
        }
        for (int c = 0; c < n; c++)
        {
            int best = c;
            for (int i = c + 1; i < n; i++) { if (Math.Abs(m[i, c]) > Math.Abs(m[best, c])) { best = i; } }
            if (Math.Abs(m[best, c]) < 1e-12) { return new double[0]; }
            if (best != c) { for (int k = 0; k <= n; k++) { double t = m[c, k]; m[c, k] = m[best, k]; m[best, k] = t; } }
            for (int i = 0; i < n; i++)
            {
                if (i == c) { continue; }
                double f = m[i, c] / m[c, c];
                if (f == 0.0) { continue; }
                for (int k = c; k <= n; k++) { m[i, k] -= f * m[c, k]; }
            }
        }
        double[] a = new double[n];
        for (int i = 0; i < n; i++)
        {
            a[i] = m[i, n] / m[i, i];
            if (double.IsNaN(a[i]) || double.IsInfinity(a[i])) { return new double[0]; }
        }
        return a;
    }

    // How much the AR filter raises the grain [standard deviation ratio on a filtered test block, the way
    // the decoder builds its grain]. Large or endless values mean the filter runs away.
    public static double Gain(double[] a, int lag)
    {
        int w = 96;
        int h = 96;
        double[] g = new double[w * h];
        Random rnd = new Random(7391);
        double s2 = 0.0;
        int cn = 0;
        for (int y = 0; y < h; y++)
        {
            for (int x = 0; x < w; x++)
            {
                double u1 = 1.0 - rnd.NextDouble();
                double u2 = rnd.NextDouble();
                double v = Math.Sqrt(-2.0 * Math.Log(u1)) * Math.Cos(2.0 * Math.PI * u2);
                if (y >= lag && x >= lag && x < w - lag)
                {
                    int k = 0;
                    for (int dy = -lag; dy <= 0; dy++)
                    {
                        for (int dx = -lag; dx <= lag; dx++)
                        {
                            if (dy == 0 && dx == 0) { break; }
                            v += a[k++] * g[(y + dy) * w + x + dx];
                        }
                    }
                }
                g[y * w + x] = v;
                if (y >= 24 && x >= 24 && x < w - 24) { s2 += v * v; cn++; }
            }
        }
        double sd = Math.Sqrt(s2 / Math.Max(1, cn));
        if (double.IsNaN(sd) || double.IsInfinity(sd)) { return 1e9; }
        return sd;
    }

    static string ReadLine(Stream s)
    {
        StringBuilder sb = new StringBuilder();
        while (sb.Length < 4096)
        {
            int b = s.ReadByte();
            if (b < 0) { return sb.Length == 0 ? null : sb.ToString(); }
            if (b == 10) { return sb.ToString(); }
            sb.Append((char)b);
        }
        return null;
    }

    static bool ReadFully(Stream s, byte[] buf, int count)
    {
        int got = 0;
        while (got < count)
        {
            int n = s.Read(buf, got, count - got);
            if (n <= 0) { return false; }
            got += n;
        }
        return true;
    }
}
'@

# ---------------------------------------------------------------------------------------------
# Photon noise grain tables. A port of generate_photon_noise() from libaom examples/photon_noise_table.c
# [Copyright (c) 2021, Alliance for Open Media, BSD 2-Clause]. Same float math, so the tables come out
# identical to the ones photon_noise_table writes [checked against 742 published tables].
# Transfer: 0 = sRGB [SDR], 1 = PQ [HDR10], 2 = HLG.
# ---------------------------------------------------------------------------------------------
$photonSource = @'
using System;
public static class PhotonNoise
{
    static float Pw(float a, float b) { return (float)Math.Pow(a, b); }
    static float SrgbTo(float x) { return x <= 0.04045f ? x / 12.92f : Pw((x + 0.055f) / 1.055f, 2.4f); }
    static float SrgbFrom(float l) { return l <= 0.0031308f ? 12.92f * l : 1.055f * Pw(l, 1f / 2.4f) - 0.055f; }
    const float M1 = 2610f / 16384f;
    const float M2 = 128f * 2523f / 4096f;
    const float C1 = 3424f / 4096f;
    const float C2 = 32f * 2413f / 4096f;
    const float C3 = 32f * 2392f / 4096f;
    static float PqTo(float p)
    {
        float q = Pw(p, 1f / M2);
        return Pw(Math.Max(0f, q - C1) / (C2 - C3 * q), 1f / M1);
    }
    static float PqFrom(float l)
    {
        float q = Pw(l, M1);
        return Pw((C1 + C2 * q) / (1f + C3 * q), M2);
    }
    const float HA = 0.17883277f;
    const float HB = 0.28466892f;
    const float HC = 0.55991073f;
    static float HlgTo(float h)
    {
        float lin = h <= 0.5f ? h * h / 3f : ((float)Math.Exp((h - HC) / HA) + HB) / 12f;
        return Pw(lin, 1.2f);
    }
    static float HlgFrom(float l)
    {
        l = Pw(l, 1f / 1.2f);
        return l <= 1f / 12f ? (float)Math.Sqrt(3f * l) : HA * (float)Math.Log(12f * l - HB) + HC;
    }
    static float To(int tf, float x) { return tf == 1 ? PqTo(x) : (tf == 2 ? HlgTo(x) : SrgbTo(x)); }
    static float From(int tf, float x) { return tf == 1 ? PqFrom(x) : (tf == 2 ? HlgFrom(x) : SrgbFrom(x)); }
    static float Mid(int tf) { return tf == 1 ? 26f / 10000f : (tf == 2 ? 26f / 1000f : 0.18f); }

    // 14 luma scaling points, as "x0 y0 x1 y1 ..."
    public static int[] Points(int width, int height, int iso, int tf)
    {
        const float photons = 11260f;
        const float qe = 0.20f;
        const float prnu = 0.005f;
        const float readNoise = 1.5f;
        float midExposure = 10f / (float)iso;
        float pixelArea = (36000f * 24000f) / (float)(width * height);
        float midElectrons = qe * photons * midExposure * pixelArea;
        float maxElectrons = midElectrons / Mid(tf);
        int[] o = new int[28];
        for (int i = 0; i < 14; i++)
        {
            float x = (float)i / 13f;
            float linear = To(tf, x);
            float electrons = maxElectrons * linear;
            float noise = (float)Math.Sqrt(readNoise * readNoise + electrons + (prnu * prnu * electrons * electrons));
            float linNoise = noise / maxElectrons;
            float a = Math.Max(0f, linear - 2f * linNoise);
            float b = Math.Min(1f, linear + 2f * linNoise);
            float slope = (From(tf, b) - From(tf, a)) / (b - a);
            float enc = linNoise * slope;
            o[2 * i] = (int)Math.Round((double)(255f * x), MidpointRounding.AwayFromZero);
            o[2 * i + 1] = (int)Math.Min(255.0, Math.Round((double)(255f * 7.88f * enc), MidpointRounding.AwayFromZero));
        }
        return o;
    }

    // The lines under the E line, exactly as aom's table writer prints them
    public static string[] Lines(int width, int height, int iso, int tf)
    {
        int[] p = Points(width, height, iso, tf);
        System.Text.StringBuilder sy = new System.Text.StringBuilder("\tsY 14 ");
        for (int i = 0; i < 28; i += 2) { sy.Append(' ').Append(p[i]).Append(' ').Append(p[i + 1]); }
        return new string[] { "\tp 0 6 0 8 0 1 0 0 0 0 0 0", sy.ToString(), "\tsCb 0", "\tsCr 0", "\tcY", "\tcCb 0", "\tcCr 0" };
    }
}
'@

$TfNames = @('SRGB', 'PQ', 'HLG')

function Get-PhotonLines([int]$w, [int]$h, [int]$iso, [int]$tf) {
    Add-CachedType 'PhotonNoise' $photonSource
    return , ([PhotonNoise]::Lines($w, $h, $iso, $tf))
}

# Writes <dir>\<w>x<h>-<SRGB|PQ|HLG>-ISO<iso>.tbl and returns its path
function New-PhotonTable([int]$w, [int]$h, [int]$iso, [int]$tf, [string]$dir) {
    if ($w -lt 16 -or $h -lt 16 -or $iso -lt 25 -or $iso -gt 25600) { throw "Cannot make a grain table for ${w}x${h} ISO$iso." }
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $path = Join-Path $dir ('{0}x{1}-{2}-ISO{3}.tbl' -f $w, $h, $TfNames[$tf], $iso)
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('filmgrn1')
    $lines.Add('E 0 9223372036854775807 1 7391 1')
    foreach ($l in (Get-PhotonLines $w $h $iso $tf)) { $lines.Add($l) }
    # LF endings, like the tables photon_noise_table writes
    [System.IO.File]::WriteAllText($path, (($lines.ToArray() -join "`n") + "`n"))
    return $path
}

# Baseline sizes: 1080p and 720p in the common film ratios, 4K the same; HDR transfers only for 4K
$BaselineSdr = @('1920x1080', '1920x1040', '1920x960', '1920x816', '1920x804', '1920x800', '1440x1080', '1280x720', '1280x536',
    '3840x2160', '3840x2076', '3840x1920', '3840x1632', '3840x1608', '3840x1600')
$BaselineHdr = @('3840x2160', '3840x2076', '3840x1920', '3840x1632', '3840x1608', '3840x1600')

# Makes every missing baseline table; returns the number made
function New-BaselineTables([string]$tableDir) {
    $dir = Join-Path $tableDir 'photon'
    $made = 0
    $jobs = New-Object System.Collections.ArrayList
    foreach ($sz in $BaselineSdr) { [void]$jobs.Add(@($sz, 0)) }
    foreach ($sz in $BaselineHdr) { [void]$jobs.Add(@($sz, 1)); [void]$jobs.Add(@($sz, 2)) }
    foreach ($j in $jobs) {
        $wh = ([string]$j[0]).Split('x')
        foreach ($iso in $IsoLadder) {
            $p = Join-Path $dir ('{0}-{1}-ISO{2}.tbl' -f $j[0], $TfNames[[int]$j[1]], $iso)
            if (Test-Path -LiteralPath $p) { continue }
            [void](New-PhotonTable ([int]$wh[0]) ([int]$wh[1]) $iso ([int]$j[1]) $dir)
            $made++
        }
    }
    return $made
}

# ---------------------------------------------------------------------------------------------
# Plan file reading / writing
# ---------------------------------------------------------------------------------------------
function Read-Plan {
    if (-not (Test-Path -LiteralPath $planCsv)) { throw "plan.csv not found in $WorkDir. Run analyze first." }
    $rows = New-Object System.Collections.ArrayList
    $lineNo = 0
    foreach ($ln in (Get-Content -LiteralPath $planCsv)) {
        $lineNo++
        if ($lineNo -eq 1) {
            if ($ln.Trim() -ne $PlanHeader) { throw 'plan.csv was made by an older version [its levels and ISO mean something else]. Analyse the film again.' }
            continue
        }
        if ($ln.Trim() -eq '') { continue }
        $f = $ln.Split(',')
        if ($f.Count -lt 5) { throw "plan.csv line ${lineNo}: expected 5 columns (start,end,noise,level9,iso_table)." }
        try {
            $row = New-Object PSObject -Property @{
                Start = [double]::Parse($f[0].Trim(), $inv)
                End   = [double]::Parse($f[1].Trim(), $inv)
                Noise = [double]::Parse($f[2].Trim(), $inv)
                Level = [int]$f[3].Trim()
                Iso   = [int]$f[4].Trim()
            }
        }
        catch { throw "plan.csv line ${lineNo}: cannot read the numbers. Use a dot as decimal separator. ($($_.Exception.Message))" }
        if ($row.Level -lt 0 -or $row.Level -gt $LevelMax) { throw "plan.csv line ${lineNo}: level must be 0 to 9 [0 = no denoise]." }
        if ($row.Iso -lt 25 -or $row.Iso -gt 25600) { throw "plan.csv line ${lineNo}: iso must be between 25 and 25600 [the usual steps are 100 to 6400]." }
        if ($row.End -le $row.Start) { throw "plan.csv line ${lineNo}: end must be larger than start." }
        [void]$rows.Add($row)
    }
    if ($rows.Count -eq 0) { throw 'plan.csv has no data rows.' }
    for ($i = 1; $i -lt $rows.Count; $i++) {
        if ([math]::Abs($rows[$i].Start - $rows[$i - 1].End) -gt 0.01) {
            throw "plan.csv: row $($i + 1) does not start where row $i ends. Keep the rows contiguous."
        }
    }
    return , $rows
}

# ---------------------------------------------------------------------------------------------
# Grain tables
# ---------------------------------------------------------------------------------------------
# Transfer of a table, from its name: 0 = SDR, 1 = PQ [HDR10], 2 = HLG, 9 = SD gammas [never picked]
function Get-TableTf([string]$name) {
    if ($name -match '(?i)(_HDR\.tbl$|-PQ-|-BT2020-|smpte2084)') { return 1 }
    if ($name -match '(?i)(-HLG-|arib)') { return 2 }
    if ($name -match '(?i)bt470') { return 9 }
    return 0
}

$script:TableList = $null
function Get-TableList {
    if ($null -eq $script:TableList) {
        $script:TableList = @()
        if (Test-Path -LiteralPath $TableDir) {
            $script:TableList = @(Get-ChildItem -LiteralPath $TableDir -Recurse -Filter '*.tbl' -ErrorAction SilentlyContinue)
        }
    }
    return $script:TableList
}

# 1. a table with the exact size, transfer and ISO [your own tables first, then tables\photon]
# 2. otherwise one is generated for exactly this canvas
# 3. if that fails [read-only folder], the closest size, as before
# -Hdr: 0 = SDR, 1 = PQ, 2 = HLG
function Resolve-Table([int]$iso) {
    $tf = [math]::Max(0, [math]::Min(2, $Hdr))
    $rx = '(?i)^(\d+)x(\d+).*ISO(\d+)(_HDR)?\.tbl$'
    $exactOwn = $null
    $exactGen = $null
    foreach ($f in (Get-TableList)) {
        if ($f.Name -notmatch $rx) { continue }
        if ([int]$Matches[1] -ne $OutW -or [int]$Matches[2] -ne $OutH -or [int]$Matches[3] -ne $iso) { continue }
        if ((Get-TableTf $f.Name) -ne $tf) { continue }
        if ($f.DirectoryName -match '(?i)[\\/]photon$') { if ($null -eq $exactGen) { $exactGen = $f } }
        elseif ($null -eq $exactOwn) { $exactOwn = $f }
    }
    if ($null -ne $exactOwn) { return (New-Object PSObject -Property @{ Path = $exactOwn.FullName; Exact = $true; Made = $false; Legacy = $false; HdrMatch = $true }) }
    if ($null -ne $exactGen) { return (New-Object PSObject -Property @{ Path = $exactGen.FullName; Exact = $true; Made = $false; Legacy = $false; HdrMatch = $true }) }

    foreach ($dir in @((Join-Path $TableDir 'photon'), (Join-Path $env:TEMP 'av1_photon_tables'))) {
        try {
            $p = New-PhotonTable $OutW $OutH $iso $tf $dir
            $script:TableList = $null
            return (New-Object PSObject -Property @{ Path = $p; Exact = $true; Made = $true; Legacy = $false; HdrMatch = $true })
        }
        catch { }
    }

    # fallback: closest size, preferring the right transfer
    $best = $null
    $bestScore = [double]::MaxValue
    foreach ($f in (Get-TableList)) {
        if ($f.Name -notmatch $rx -or [int]$Matches[3] -ne $iso) { continue }
        $mw = [int]$Matches[1]
        $mh = [int]$Matches[2]
        $ftf = Get-TableTf $f.Name
        if ($ftf -eq 9) { continue }
        $score = [math]::Abs($mw - $OutW) * 4 + [math]::Abs($mh - $OutH)
        if ($ftf -ne $tf) { $score += 100000 }
        if ($score -lt $bestScore) { $bestScore = $score; $best = $f }
    }
    if ($null -ne $best) {
        return (New-Object PSObject -Property @{ Path = $best.FullName; Exact = ($bestScore -eq 0); Made = $false; Legacy = $false; HdrMatch = ((Get-TableTf $best.Name) -eq $tf) })
    }
    $legacy = Join-Path $TableDir ("iso{0}.tbl" -f $iso)
    if (Test-Path -LiteralPath $legacy) {
        return (New-Object PSObject -Property @{ Path = $legacy; Exact = $false; Made = $false; Legacy = $true; HdrMatch = ($tf -eq 0) })
    }
    throw "No ISO$iso grain table found in $TableDir, and none could be generated."
}

# Parameter lines (p, sY, sCb, ...) that sit under the first E line of a table.
function Get-TableParams([string]$path) {
    $out = New-Object System.Collections.Generic.List[string]
    $inEvent = $false
    foreach ($line in (Get-Content -LiteralPath $path)) {
        if ($line -match '^E\s') {
            if ($inEvent) { break }
            $inEvent = $true
            continue
        }
        if ($inEvent -and ($line.Trim() -ne '')) { $out.Add($line) }
    }
    if ($out.Count -eq 0) { throw "Could not read parameter lines from $path." }
    return , $out.ToArray()
}

# ---------------------------------------------------------------------------------------------
# analyze  (v5: one decode of the film gives both the scene cuts and the grain noise)
# ---------------------------------------------------------------------------------------------
# ---------------------------------------------------------------------------------------------
# Scene cuts (v1). Every frame gets a scene score [scaled down, full frame rate]; candidates above
# 0.08 are kept with their score. "Motion around it" = the highest score within a second that is not
# itself a strong jump. A candidate is a cut when it is
#   - strong [>= -SceneThreshold] and clearly above the motion around it [x1.6], or
#   - weaker [>= -SoftThreshold] but at least 2.5x the motion within a second around it
#     [catches cuts between similar shots and in dark scenes that a fixed threshold misses].
# Flashes [two strong, similar jumps within 0.25 s: in and out of the flash] are dropped, and of two
# cuts closer than 0.5 s only the stronger is kept.
# ---------------------------------------------------------------------------------------------
function Get-SceneFilter([string]$crop, [bool]$sink = $true) {
    $f = "$crop,scale=320:-2:flags=fast_bilinear,select='gt(scene,0.08)',metadata=mode=print:key=lavfi.scene_score"
    if ($sink) { $f += ',nullsink' }
    return $f
}

# ffmpeg log -> list of @(time, score)
function Read-SceneScores([string]$log) {
    $out = New-Object System.Collections.ArrayList
    $t = -1.0
    foreach ($m in [regex]::Matches($log, '(?m)(pts_time:\s*(-?[0-9]+(?:\.[0-9]+)?))|(lavfi\.scene_score=([0-9]+(?:\.[0-9]+)?))')) {
        if ($m.Groups[2].Success) { $t = [double]::Parse($m.Groups[2].Value, $inv) }
        elseif ($m.Groups[4].Success -and $t -ge 0) {
            [void]$out.Add(@($t, [double]::Parse($m.Groups[4].Value, $inv)))
            $t = -1.0
        }
    }
    return , $out
}

function Select-Cuts($cand) {
    $n = $cand.Count
    $flash = New-Object bool[] $n
    $flashes = 0
    for ($i = 0; $i -lt $n - 1; $i++) {
        $a = $cand[$i]; $b = $cand[$i + 1]
        if (($b[0] - $a[0]) -le 0.25 -and $a[1] -ge $SceneThreshold * 0.6 -and $b[1] -ge $SceneThreshold * 0.6) {
            $r = [math]::Max($a[1], $b[1]) / [math]::Max([math]::Min($a[1], $b[1]), 0.001)
            if ($r -lt 2.0) { $flash[$i] = $true; $flash[$i + 1] = $true; $flashes++ }
        }
    }
    $picked = New-Object System.Collections.ArrayList
    $lo = 0
    for ($i = 0; $i -lt $n; $i++) {
        if ($flash[$i]) { continue }
        $t = $cand[$i][0]; $v = $cand[$i][1]
        while ($lo -lt $n -and $cand[$lo][0] -lt ($t - 1.0)) { $lo++ }
        $ctx = 0.0
        for ($j = $lo; $j -lt $n -and $cand[$j][0] -le ($t + 1.0); $j++) {
            if ($j -eq $i -or [math]::Abs($cand[$j][0] - $t) -lt 0.09 -or $cand[$j][1] -ge $SceneThreshold) { continue }
            if ($cand[$j][1] -gt $ctx) { $ctx = $cand[$j][1] }
        }
        $strong = ($v -ge $SceneThreshold) -and ($v -ge 1.6 * $ctx)
        $soft = ($v -ge $SoftThreshold) -and ($v -ge 2.5 * [math]::Max($ctx, 0.04))
        if ($strong -or $soft) { [void]$picked.Add(@($t, $v)) }
    }
    $final = New-Object System.Collections.ArrayList
    foreach ($c in $picked) {
        if ($final.Count -gt 0 -and ($c[0] - $final[$final.Count - 1][0]) -lt 0.5) {
            if ($c[1] -gt $final[$final.Count - 1][1]) { $final[$final.Count - 1] = $c }
            continue
        }
        [void]$final.Add($c)
    }
    if ($flashes -gt 0) { Write-Host ("  Ignored {0} flashes [two jumps within a quarter second]." -f $flashes) }
    return , $final
}

# cuts.txt: "time,score" per line [older files have the time only]
function Read-CutsFile([string]$path) {
    $out = New-Object System.Collections.ArrayList
    foreach ($ln in (Get-Content -LiteralPath $path)) {
        if ($ln.Trim() -eq '') { continue }
        $f = $ln.Split(',')
        $sc = 1.0
        if ($f.Count -ge 2) { $sc = [double]::Parse($f[1].Trim(), $inv) }
        [void]$out.Add(@([double]::Parse($f[0].Trim(), $inv), $sc))
    }
    return , $out
}

function Write-CutsFile([string]$path, $cuts) {
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($c in $cuts) { $lines.Add((Fmt3 $c[0]) + ',' + $c[1].ToString('0.000', $inv)) }
    [System.IO.File]::WriteAllLines($path, $lines.ToArray())
}

function Build-Segments($cuts, [double]$dur) {
    $segs = New-Object System.Collections.ArrayList
    $s = 0.0
    foreach ($c in $cuts) {
        if ($c -le $s) { continue }
        if ($c -ge $dur) { break }
        if (($c - $s) -ge $MinSeg) {
            [void]$segs.Add(@($s, [double]$c))
            $s = [double]$c
        }
    }
    if ((($dur - $s) -lt $MinSeg) -and ($segs.Count -gt 0)) {
        $last = $segs[$segs.Count - 1]
        $segs[$segs.Count - 1] = @($last[0], $dur)
    }
    else {
        [void]$segs.Add(@($s, $dur))
    }

    $out = New-Object System.Collections.ArrayList
    foreach ($sg in $segs) {
        $len = $sg[1] - $sg[0]
        if ($len -gt $MaxSeg) {
            $n = [int][math]::Ceiling($len / $MaxSeg)
            $step = $len / $n
            for ($i = 0; $i -lt $n; $i++) {
                [void]$out.Add(@(($sg[0] + $i * $step), ($sg[0] + ($i + 1) * $step)))
            }
        }
        else {
            [void]$out.Add($sg)
        }
    }
    return , $out
}

function Invoke-Analyze {
    if (($Source -eq '') -or (-not (Test-Path -LiteralPath $Source))) { throw 'Source file not found.' }
    if ($Duration -le 5) { throw 'Pass the film length in seconds with -Duration.' }
    $ffmpegPath = (Get-Command ffmpeg -ErrorAction Stop).Source
    Add-CachedType 'GrainNoise' $noiseSource

    $noiseFile = Join-Path $WorkDir 'noise.txt'
    $every = [math]::Max(0.25, $NoiseEvery)
    $rate = 1.0 / $every

    # 1. scene cuts + one grey frame per second, from a single decode [reused when both files exist]
    $cuts = @()
    $cutPairs = $null
    $samplesT = New-Object System.Collections.Generic.List[double]
    $samplesV = New-Object System.Collections.Generic.List[double]
    # 1.2.0: and the brightness of each sampled frame [-1 in a scan from before 1.2.0]
    $samplesL = New-Object System.Collections.Generic.List[double]
    if ((Test-Path -LiteralPath $cutsFile) -and (Test-Path -LiteralPath $noiseFile) -and (-not $Rescan)) {
        $cutPairs = Read-CutsFile $cutsFile
        $cuts = @($cutPairs | ForEach-Object { [double]$_[0] })
        foreach ($ln in (Get-Content -LiteralPath $noiseFile)) {
            $f = $ln.Split(',')
            if ($f.Count -ge 2) {
                $samplesT.Add([double]::Parse($f[0], $inv)); $samplesV.Add([double]::Parse($f[1], $inv))
                if ($f.Count -ge 3) { $samplesL.Add([double]::Parse($f[2], $inv)) } else { $samplesL.Add(-1.0) }
            }
        }
        Write-Host ("  Reusing {0} scene cuts and {1} grain samples from the earlier scan (use -Rescan to scan again)." -f $cuts.Count, $samplesT.Count)
    }
    else {
        $rateText = $rate.ToString('0.####', $inv)
        # 1.1.1: one frame per second is kept before the crop, scale and tonemap, not after
        $fc = "[0:v:0]split=2[sc][nz];[sc]" + (Get-SceneFilter $Crop) + ";[nz]fps=$rateText,$PreFilter,format=gray10le[out]"
        $argLine = "-hide_banner -nostdin -nostats -i `"$Source`" -filter_complex `"$fc`" -map `"[out]`" -an -sn -pix_fmt gray10le -strict -1 -f yuv4mpegpipe -"
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $vals = [GrainNoise]::Scan($ffmpegPath, $argLine, $rate, $Duration)
        $sw.Stop()
        if ($vals.Count -eq 0) {
            $tailText = [GrainNoise]::ScanErr
            if ($tailText.Length -gt 1500) { $tailText = $tailText.Substring($tailText.Length - 1500) }
            throw ('The analysis pass produced no frames. ffmpeg said: ' + $tailText)
        }
        $cand = Read-SceneScores ([GrainNoise]::ScanErr)
        $cutPairs = Select-Cuts $cand
        Write-CutsFile $cutsFile $cutPairs
        $cuts = @($cutPairs | ForEach-Object { [double]$_[0] })
        $nl = New-Object System.Collections.Generic.List[string]
        $lumaVals = [GrainNoise]::ScanLuma
        for ($k = 0; $k -lt $vals.Count; $k++) {
            if ($vals[$k] -gt 0) {
                $lk = -1.0; if ($k -lt $lumaVals.Length) { $lk = [double]$lumaVals[$k] }
                $samplesT.Add($k * $every)
                $samplesV.Add($vals[$k])
                $samplesL.Add($lk)
                $nl.Add((Fmt3 ($k * $every)) + ',' + (Fmt3 $vals[$k]) + ',' + (Fmt3 $lk))
            }
        }
        [System.IO.File]::WriteAllLines($noiseFile, $nl.ToArray())
        Write-Host ("  Found {0} scene cuts and {1} grain samples in {2}." -f $cuts.Count, $samplesT.Count, (Format-HM $sw.Elapsed.TotalSeconds))
    }
    if ($samplesT.Count -eq 0) { throw 'Noise measurement failed for every frame.' }

    # 2. segments
    $segs = Build-Segments $cuts $Duration
    Write-Host ("  Grouped into {0} segments (minimum {1} s, maximum {2} s)." -f $segs.Count, $MinSeg, $MaxSeg)

    # 3. noise per segment: the segment is cut into slices of about 12 s, each slice gets the median of its
    #    grain samples, and the segment is split wherever the noise jumps by SplitRatio or more between slices
    $sT = $samplesT.ToArray()
    $sV = $samplesV.ToArray()
    $ptr = 0
    $segs2 = New-Object System.Collections.ArrayList
    $noiseList = New-Object System.Collections.Generic.List[double]
    $failed = 0
    $splits = 0
    for ($i = 0; $i -lt $segs.Count; $i++) {
        $s0 = [double]$segs[$i][0]
        $s1 = [double]$segs[$i][1]
        $len = $s1 - $s0
        while (($ptr -lt $sT.Length) -and ($sT[$ptr] -lt $s0)) { $ptr++ }
        $n = [int][math]::Min($MaxSamples, [math]::Max(1, [math]::Ceiling($len / 12.0)))
        $gStart = $s0
        $grp = New-Object System.Collections.Generic.List[double]
        $prevPos = $s0
        $q = $ptr
        for ($j = 0; $j -lt $n; $j++) {
            $a = $s0 + $len * $j / $n
            $b = $s0 + $len * ($j + 1) / $n
            $slice = New-Object System.Collections.Generic.List[double]
            while (($q -lt $sT.Length) -and ($sT[$q] -lt $b)) {
                if ($sT[$q] -ge $a) { $slice.Add($sV[$q]) }
                $q++
            }
            if ($slice.Count -eq 0) { continue }
            $v = Get-Median $slice.ToArray()
            $pos = ($a + $b) / 2.0
            if ($grp.Count -gt 0) {
                $gm = Get-Median $grp.ToArray()
                $ratio = [math]::Max($v, $gm) / [math]::Max([math]::Min($v, $gm), 0.01)
                $mid = ($prevPos + $pos) / 2.0
                if (($ratio -ge $SplitRatio) -and (($mid - $gStart) -ge $MinSeg) -and (($s1 - $mid) -ge $MinSeg)) {
                    [void]$segs2.Add(@($gStart, $mid))
                    $noiseList.Add((Get-Median $grp.ToArray()))
                    $gStart = $mid
                    $grp.Clear()
                    $splits++
                }
            }
            $grp.Add($v)
            $prevPos = $pos
        }
        [void]$segs2.Add(@($gStart, $s1))
        if ($grp.Count -gt 0) { $noiseList.Add((Get-Median $grp.ToArray())) } else { $noiseList.Add(-1.0); $failed++ }
    }
    if ($splits -gt 0) { Write-Host ("  Split {0} long segments where the noise changed inside them." -f $splits) }
    $segs = $segs2
    $noise = $noiseList.ToArray()
    $valid = @($noise | Where-Object { $_ -gt 0 })
    if ($valid.Count -eq 0) { throw 'Noise measurement failed for every segment.' }
    if ($failed -gt 0) { Write-Host ("  [WARNING] {0} segments had no grain sample and get the baseline level." -f $failed) }

    $median = Get-Median ([double[]]$valid)
    if ($median -lt 0.05) { $median = 0.05 }
    Write-Host ("  Median noise of the film: {0} (10-bit luma units)." -f (Fmt3 $median))

    $mdl = Read-NoiseModel $Model
    $lv = New-Object int[] $segs.Count
    $oc = New-Object double[] $segs.Count
    if ($null -ne $mdl) {
        # 4m. 1.1 measured plan: the denoise strength follows each scene's own grain [about 80% of its energy
        #     is removed, up to level 8], and the grain put back is what was removed, from the measured tables
        $ksc = [math]::Min(3.0, [math]::Max(0.3, $KnlScale))
        $isoRaw = New-Object double[] $segs.Count
        $hs = 0
        # 1.2.0: each scene's own removal share around the chosen one [see Get-SceneShares]
        $shareOf = Get-SceneShares $segs $noise $median $samplesT.ToArray() $samplesL.ToArray() $cuts
        $leftOf = New-Object double[] $segs.Count
        for ($i = 0; $i -lt $segs.Count; $i++) {
            $sg = $noise[$i]
            if ($sg -le 0) { $sg = $median }
            $msr = Get-MeasuredScene $mdl $sg $ksc (Get-XForShare $mdl $shareOf[$i])
            $lv[$i] = [int]$msr[0]
            if ([int]$msr[0] -ge $TopLevel) { $hs++ }
        }
        # 1.2.0: one-scene flicker of a single level is evened out first, and only then is the grain put back
        # worked out, from the level that will run [before, the grain came from the level before this step]
        $lv = Remove-LevelFlicker $lv
        for ($i = 0; $i -lt $segs.Count; $i++) {
            $sg = $noise[$i]
            if ($sg -le 0) { $sg = $median }
            $at = Get-MeasuredAtLevel $mdl $sg $lv[$i]
            $isoRaw[$i] = [double]$at[0]
            $leftOf[$i] = [double]$at[1]
        }
        $posIso = @($isoRaw | Where-Object { $_ -gt 25 })
        $isoBase = 100.0
        if ($posIso.Count -gt 0) { $isoBase = Get-Median ([double[]]$posIso) }
        if ($isoBase -lt 25) { $isoBase = 25.0 }
        for ($i = 0; $i -lt $segs.Count; $i++) { $oc[$i] = [math]::Log([math]::Max(25.0, $isoRaw[$i]) / $isoBase, 2) }
        # rc8 grain spike taming: past one octave above the typical scene, the grain put back grows half as
        # fast [ISO 5800 against a typical 500 becomes about 2300], so very grainy shots do not jump out
        # 1.2.0: with the share per scene, a grainy scene already loses more of its own grain, so the taming
        # starts half an octave later, or the scene would end up flatter than the film
        $tameFrom = 1.0
        if ($AdaptShare -gt 0) { $tameFrom = 1.5 }
        $tamed = 0
        for ($i = 0; $i -lt $segs.Count; $i++) {
            if ($oc[$i] -gt $tameFrom) { $oc[$i] = $tameFrom + ($oc[$i] - $tameFrom) * $SpikeTame; $tamed++ }
        }
        Write-Host ("  Measured plan: the grain of every scene sets its denoise strength [{0}% of the grain energy removed, at most level {1}]; the grain put back is what was removed. Typical scene: ISO {2}." -f [math]::Round(100 * $RemoveShare), $TopLevel, [math]::Round($isoBase))
        # 1.2.1-rc19: most scenes with no grain in a film that has grain is a measuring problem, said out loud
        $noGrain = @($isoRaw | Where-Object { $_ -le 25.0 }).Count
        if (-not [bool]$mdl.Clean -and $segs.Count -gt 0 -and $noGrain -gt 0.5 * $segs.Count) { Write-Host ("  [NOTE] {0}% of the segments measured no grain over the picture floor, though the film has grain: they get no denoise and no grain put back, so the file comes out bigger. Check the plan, or send the log." -f [math]::Round(100.0 * $noGrain / $segs.Count)) }
        if ($hs -gt 0) { Write-Host ("  {0} grainy segments reached the strongest level allowed; they keep a little more of their own grain." -f $hs) }
        if ($tamed -gt 0) { Write-Host ("  {0} segments are over {1} octaves grainier than the typical scene; they get less grain put back [spike taming]." -f $tamed, $tameFrom.ToString('0.#', $inv)) }
        Write-SceneShares $segs $shareOf $leftOf
        if ($AdaptShare -gt 0) {
            $shs = @($shareOf | Sort-Object)
            $lo = [math]::Round(100 * $shs[[int][math]::Floor(0.05 * ($shs.Count - 1))])
            $hi = [math]::Round(100 * $shs[[int][math]::Ceiling(0.95 * ($shs.Count - 1))])
            $md = [math]::Round(100 * (Get-Median ([double[]]$shareOf)))
            Write-Host ("  Removal share per scene: {0}-{1}% for most scenes, typical {2}% [grainier and faster scenes lose more of their grain, darker and cleaner ones keep more]." -f $lo, $hi, $md)
            if (-not $script:SharesHaveLuma) { Write-Host '  [NOTE] The earlier scan has no brightness readings, so brightness does not count yet. Scan again [-Rescan] to use it.' }
        }
    }
    else {
        # 4. film-relative plan [no grain measurement]: noise -> level against the film's own median
        $lc = New-Object double[] $segs.Count
        for ($i = 0; $i -lt $segs.Count; $i++) {
            if ($noise[$i] -le 0) { $lv[$i] = $BaseLevel; $lc[$i] = $BaseLevel; continue }
            $ratio = [math]::Max($noise[$i], 0.01) / $median
            $lc[$i] = [math]::Min([double]$LevelMax, [math]::Max(1.0, $BaseLevel + $Gain * [math]::Log($ratio, 2)))
            $off = [int][math]::Round($Gain * [math]::Log($ratio, 2))
            $lv[$i] = [math]::Min($LevelMax, [math]::Max(1, $BaseLevel + $off))
        }
        # 4b. grain ISO: one level = one octave from the base ISO at the film's median
        $isoBase = $BaseIso
        if ($isoBase -le 0) { $isoBase = Get-IsoForLevel $BaseLevel }
        for ($i = 0; $i -lt $segs.Count; $i++) { $oc[$i] = ($lc[$i] - $BaseLevel) * $LevelStep }
    }
    # One-scene blips are evened out, and between neighbouring scenes the grain moves at most one octave
    # [two when both scenes are 20 s or longer: a real change, like a flashback on other stock]
    if ($segs.Count -ge 3) {
        $sm2 = New-Object double[] $segs.Count
        for ($i = 0; $i -lt $segs.Count; $i++) { $sm2[$i] = $oc[$i] }
        for ($i = 1; $i -lt ($segs.Count - 1); $i++) {
            $da = $oc[$i] - $oc[$i - 1]
            $db = $oc[$i] - $oc[$i + 1]
            if ([math]::Abs($oc[$i - 1] - $oc[$i + 1]) -le 0.5 -and [math]::Sign($da) -eq [math]::Sign($db) -and [math]::Abs($da) -le 1.25 -and [math]::Abs($db) -le 1.25) {
                $sm2[$i] = ($oc[$i - 1] + $oc[$i + 1]) / 2.0
            }
        }
        $oc = $sm2
    }
    for ($i = 1; $i -lt $segs.Count; $i++) {
        $lim = 1.0
        if ((([double]$segs[$i][1] - [double]$segs[$i][0]) -ge 20) -and (([double]$segs[$i - 1][1] - [double]$segs[$i - 1][0]) -ge 20)) { $lim = 2.0 }
        $oc[$i] = [math]::Min($oc[$i - 1] + $lim, [math]::Max($oc[$i - 1] - $lim, $oc[$i]))
    }
    # iso_table: the table's own ISO at 100% grain [quantised to sixths of an octave, so a film needs a few
    # dozen tables at most]. The film-relative plan keeps the ladder and the 1.0 correction [x2.8].
    $isoOf = New-Object int[] $segs.Count
    for ($i = 0; $i -lt $segs.Count; $i++) {
        if ($null -ne $mdl) { $isoOf[$i] = Quant-Iso ($isoBase * [math]::Pow(2, $oc[$i])) }
        else { $isoOf[$i] = Quant-Iso ((Snap-Iso ($isoBase * [math]::Pow(2, $oc[$i]))) * $RelGrainMul) }
    }

    # 5. smoothing: only remove one-segment flicker of a single level; real jumps of 2+ levels are kept
    #    [1.2.0: the measured plan did this before working out its grain]
    if ($null -eq $mdl) { $lv = Remove-LevelFlicker $lv }
    for ($i = 1; $i -lt $segs.Count; $i++) {
        $lo = $lv[$i - 1] - $MaxStep
        $hi = $lv[$i - 1] + $MaxStep
        if ($null -eq $mdl) { $lv[$i] = [math]::Min($hi, [math]::Max($lo, $lv[$i])) }
    }

    # 6. write plan.csv
    $out = @($PlanHeader)
    for ($i = 0; $i -lt $segs.Count; $i++) {
        $nz = $noise[$i]
        if ($nz -lt 0) { $nz = 0 }
        $out += ((Fmt3 $segs[$i][0]) + ',' + (Fmt3 $segs[$i][1]) + ',' + (Fmt3 $nz) + ',' + $lv[$i] + ',' + $isoOf[$i])
    }
    [System.IO.File]::WriteAllLines($planCsv, [string[]]$out)
    # 1.2.0: the plan's version line [which logic, removal share and measurement made it]
    $sharePct = [math]::Round(100 * $RemoveShare)
    $rq = To-Num $Remove
    if ($rq -gt 0) { if ($rq -le 1.0) { $rq = $rq * 100.0 }; $sharePct = [math]::Round($rq) }
    $sharePct = [string]$sharePct + (Get-AdaptTag ([string]([math]::Round(100 * $AdaptShare))))
    try { [System.IO.File]::WriteAllText((Join-Path $WorkDir 'plan_version.txt'), (Get-PlanVersionLine ([string]$sharePct) ($null -ne $mdl))) } catch { }
    Write-Host "  Plan written: $planCsv"
}

# ---------------------------------------------------------------------------------------------
# summary
# ---------------------------------------------------------------------------------------------
function Get-RowAt($rows, [double]$t) {
    foreach ($r in $rows) {
        if (($t -ge $r.Start) -and ($t -lt $r.End)) { return $r }
    }
    return $rows[$rows.Count - 1]
}

function Invoke-Summary {
    $rows = Read-Plan
    $first = [double]$rows[0].Start
    $last = [double]$rows[$rows.Count - 1].End
    $total = $last - $first
    $byLevel = @{}
    for ($k = 0; $k -le $LevelMax; $k++) { $byLevel[$k] = 0.0 }
    $byIso = @{}
    $changes = 0
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $len = $rows[$i].End - $rows[$i].Start
        $byLevel[$rows[$i].Level] += $len
        $ik = [int]$rows[$i].Iso
        if (-not $byIso.ContainsKey($ik)) { $byIso[$ik] = 0.0 }
        $byIso[$ik] += $len
        if (($i -gt 0) -and ($rows[$i].Level -ne $rows[$i - 1].Level)) { $changes++ }
    }
    Write-Host ''
    Write-Host '  ADAPTIVE PLAN'
    Write-Host ("  {0} segments over {1}, {2} denoise level changes." -f $rows.Count, (Format-Clock $total), $changes)
    $parts = @()
    for ($k = 0; $k -le $LevelMax; $k++) { if ($byLevel[$k] -le 0) { continue }; $parts += ("L{0} {1}%" -f $k, (Fmt1 (100.0 * $byLevel[$k] / $total))) }
    Write-Host ('  Denoise levels: ' + ($parts -join '   '))
    $parts = @()
    foreach ($k in @($byIso.Keys | Sort-Object)) { $parts += ("ISO{0} {1}%" -f $k, (Fmt1 (100.0 * $byIso[$k] / $total))) }
    Write-Host ('  Grain ISO:      ' + ($parts -join '   ') + '   [at 100%]')
    Write-Host ''
    Write-Host '  Timeline, one digit per minute (denoise level 0-9, 0 = none):'
    $line = ''
    $lineStart = $first
    $t = $first + 30.0
    while ($t -lt $last) {
        if ($line.Length -eq 0) { $lineStart = $t - 30.0 }
        $line += [string](Get-RowAt $rows $t).Level
        if ($line.Length -ge 60) {
            Write-Host ('  ' + (Format-Clock $lineStart) + '  ' + $line)
            $line = ''
        }
        $t += 60.0
    }
    if ($line.Length -gt 0) { Write-Host ('  ' + (Format-Clock $lineStart) + '  ' + $line) }
    Write-Host ''
    Write-Host ("  Plan file (edit level and iso if you like): $planCsv")
}

# ---------------------------------------------------------------------------------------------
# build
# ---------------------------------------------------------------------------------------------
function Invoke-Build {
    $rows = Read-Plan

    # 1.1.1: the grain shape measured with the film [measured plans only: -Model is the calibration file]
    $shape = Read-ShapeFile $Model
    $dim = Get-DimCorrection
    # 1.2.0: the dark-tone correction follows the grain each scene's level really leaves [scenes with the
    # share per scene differ], in steps of 4 points of that figure
    $leftOf = @{}
    if ($null -ne $dim) { $leftOf = Read-SceneLeft }
    $bucketOf = {
        param($row)
        $key = [math]::Round([double]$row.Start, 1)
        if ($leftOf.ContainsKey($key)) { return ([math]::Round([double]$leftOf[$key] / 0.04) * 0.04).ToString('0.00', $inv) }
        return 'film'
    }
    # grain_timed.tbl: one E event per run of rows with the same ISO tier [and dark-tone step]
    $blocks = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $bk = & $bucketOf $rows[$i]
        if (($i -eq 0) -or ((Get-GrainIso $rows[$i].Iso) -ne (Get-GrainIso $rows[$i - 1].Iso)) -or ($bk -ne (& $bucketOf $rows[$i - 1]))) {
            $st = 0.0
            if ($i -gt 0) { $st = [double]$rows[$i].Start }
            $gi = Get-GrainIso ([int]$rows[$i].Iso)
            [void]$blocks.Add((New-Object PSObject -Property @{ Start = $st; Iso = $gi; Bucket = $bk; Key = ([string]$gi + '|' + $bk) }))
        }
    }
    $tables = @{}
    $dims = @{}
    $warn = @()
    $made = @()
    # rc7: the film's grain by brightness and its colour grain [measured plans only]
    $look = Read-GrainLook $Model
    foreach ($b in $blocks) {
        if (-not $tables.ContainsKey($b.Key)) {
            $res = Resolve-Table $b.Iso
            $dimB = $dim
            if ($null -ne $dim -and $b.Bucket -ne 'film') {
                if (-not $dims.ContainsKey($b.Bucket)) { $dims[$b.Bucket] = Get-DimCorrection ([double]::Parse($b.Bucket, $inv)) }
                $dimB = $dims[$b.Bucket]
            }
            $tl = Set-DimLines (Set-BandLines (Get-TableParams $res.Path) $look.Bands) $dimB
            $tables[$b.Key] = Set-ShapeLines (Set-ChromaLines $tl $look.CU $look.CV) $shape
            if ($res.Made) { $made += ('ISO' + $b.Iso) }
            if (-not $res.Exact) { $warn += ("ISO{0}: no exact {1}x{2} table, using {3}" -f $b.Iso, $OutW, $OutH, $res.Path) }
            if (-not $res.HdrMatch) { $warn += ("ISO{0}: no table with the right transfer [HDR/SDR] found, so another one is used" -f $b.Iso) }
        }
    }
    $tbl = New-Object System.Collections.Generic.List[string]
    $tbl.Add('filmgrn1')
    for ($k = 0; $k -lt $blocks.Count; $k++) {
        $startTicks = [long][math]::Round([double]$blocks[$k].Start * 10000000.0)
        $endText = '9223372036854775807'
        if ($k -lt ($blocks.Count - 1)) {
            $endTicks = [long][math]::Round([double]$blocks[$k + 1].Start * 10000000.0)
            $endText = $endTicks.ToString($inv)
        }
        $seed = (7391 + 1013 * $k) % 65536
        $tbl.Add('E ' + $startTicks.ToString($inv) + ' ' + $endText + ' 1 ' + $seed + ' 1')
        foreach ($pl in $tables[$blocks[$k].Key]) { $tbl.Add($pl) }
    }
    $tblPath = Join-Path $WorkDir 'grain_timed.tbl'
    [System.IO.File]::WriteAllLines($tblPath, $tbl.ToArray())

    Write-Host ("  Wrote {0} grain events:    {1}" -f $blocks.Count, $tblPath)
    if ($null -ne $shape) { Write-Host ("  Grain shape: clumped like the film's own grain [AV1 grain filter, {0} coefficients]" -f $shape.Ar.Count) }
    if ($null -ne $look.Bands) { Write-Host ("  Grain by brightness: shadows and highlights follow the film's own balance [the film's grain from dark to bright, mid tones = 1: {0}]." -f ((@($look.Bands | ForEach-Object { if ($_ -gt 0) { $_.ToString('0.00', $inv) } else { '-' } })) -join ' ')) }
    if ($look.CU -gt 0 -or $look.CV -gt 0) { Write-Host ("  Colour grain: {0}% [Cb] and {1}% [Cr] of the brightness grain, as in the film." -f [math]::Round(100 * $look.CU), [math]::Round(100 * $look.CV)) }
    if ($null -ne $dim) {
        $dl = @($dims.Values | Where-Object { $null -ne $_ } | ForEach-Object { [math]::Round(100 * (1.0 - $_.MinF)) } | Sort-Object)
        if ($dl.Count -gt 1 -and $dl[0] -ne $dl[$dl.Count - 1]) { Write-Host ("  Dark tones: low-light protection keeps part of their grain, so {0}-{1}% less grain is put back there, by the grain each scene's level leaves." -f $dl[0], $dl[$dl.Count - 1]) }
        else { Write-Host ("  Dark tones: low-light protection keeps {0}% of their grain, so {1}% less grain is put back there." -f [math]::Round(100 * $dim.KeptE), [math]::Round(100 * (1.0 - $dim.MinF))) }
    }
    if ((Get-GrainPct) -ne 100) { Write-Host ("  Grain amount {0}%: ISO 400 in the plan = ISO {1} in the table." -f (Get-GrainPct), (Get-GrainIso 400)) }
    if ($made.Count -gt 0) { Write-Host ("  Made new {0}x{1} grain tables for: {2} [saved in tables\photon]" -f $OutW, $OutH, ($made -join ', ')) }
    foreach ($w in $warn) { Write-Host "  [WARNING] $w" }
}

# ---------------------------------------------------------------------------------------------
# lookup  (stdout carries one line only: level iso table-path)
# ---------------------------------------------------------------------------------------------
function Invoke-Lookup {
    $rows = Read-Plan
    $mid = $At + ($Length / 2.0)
    $row = Get-RowAt $rows $mid
    $res = Resolve-Table (Get-GrainIso ([int]$row.Iso))
    Write-Output ('{0} {1} {2}' -f $row.Level, (Get-GrainIso ([int]$row.Iso)), $res.Path)
}

# ---------------------------------------------------------------------------------------------
# table
# ---------------------------------------------------------------------------------------------
function Invoke-Table {
    $r = Resolve-Table (Get-StaticIso $Iso)
    $kind = 'nearest'
    if ($r.Legacy) { $kind = 'legacy' } elseif ($r.Made) { $kind = 'made' } elseif ($r.Exact) { $kind = 'exact' }
    $m = 0
    if ($r.HdrMatch) { $m = 1 }
    Write-Output ('{0}|{1}|{2}' -f $r.Path, $kind, $m)
}

# ---------------------------------------------------------------------------------------------
# tables: the baseline set [every ladder ISO for the common sizes]
# ---------------------------------------------------------------------------------------------
function Invoke-Tables {
    $n = New-BaselineTables $TableDir
    Write-Host ("  Made {0} grain tables in {1}" -f $n, (Join-Path $TableDir 'photon'))
}

# ---------------------------------------------------------------------------------------------
# keyframes: frame numbers of the main scene cuts, for SvtAv1EncApp --force-key-frames.
# Uses cuts.txt from the adaptive analysis when it is there, otherwise scans the film once.
# Strongest cuts first, at least -MinKfGap seconds apart, and the list is kept short enough
# for the Windows command line [the gap grows until it fits].
# ---------------------------------------------------------------------------------------------
function Invoke-Keyframes {
    if ($OutFile -eq '') { throw '-OutFile is required.' }
    if ($WorkDir -eq '') { throw '-WorkDir is required.' }
    if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null }
    $fp = $Fps.Split('/')
    $fpsN = To-Num $fp[0]
    $fpsD = 1.0
    if ($fp.Count -ge 2) { $fpsD = To-Num $fp[1] }
    if ($fpsN -le 0 -or $fpsD -le 0) { throw "Cannot read the frame rate '$Fps'." }
    $rate = $fpsN / $fpsD

    $cf = Join-Path $WorkDir 'cuts.txt'
    if ((Test-Path -LiteralPath $cf) -and -not $Rescan) {
        $cuts = Read-CutsFile $cf
        Write-Host ("  Using {0} scene cuts from the earlier scan." -f $cuts.Count)
    }
    else {
        if (($Source -eq '') -or (-not (Test-Path -LiteralPath $Source))) { throw 'Source file not found.' }
        $ffmpegPath = (Get-Command ffmpeg -ErrorAction Stop).Source
        Write-Host '  Scanning the film for scene cuts [one pass, the encode starts right after]...'
        $argLine = '-hide_banner -nostdin -nostats -i "' + $Source + '" -map 0:v:0 -an -sn -vf "' + (Get-SceneFilter $Crop $false) + '" -f null -'
        $psi = New-Object System.Diagnostics.ProcessStartInfo($ffmpegPath, $argLine)
        $psi.UseShellExecute = $false
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $p = [System.Diagnostics.Process]::Start($psi)
        $errText = $p.StandardError.ReadToEnd()
        $p.WaitForExit()
        $cuts = Select-Cuts (Read-SceneScores $errText)
        Write-CutsFile $cf $cuts
        Write-Host ("  Found {0} scene cuts in {1}." -f $cuts.Count, (Format-HM $sw.Elapsed.TotalSeconds))
    }

    $byScore = $cuts.ToArray()
    if ($byScore.Length -gt 1) {
        $keys = [double[]]@($byScore | ForEach-Object { - [double]$_[1] })
        [Array]::Sort($keys, $byScore)
    }
    $gap = [math]::Max(0.5, $MinKfGap)
    $kfText = ''
    $kept = 0
    for ($round = 0; $round -lt 40; $round++) {
        $buckets = @{}
        $times = New-Object System.Collections.Generic.List[double]
        foreach ($c in $byScore) {
            $t = [double]$c[0]
            if ($t -lt 1.0) { continue }
            if ($Duration -gt 0 -and $t -gt ($Duration - 1.0)) { continue }
            $bi = [long][math]::Floor($t / $gap)
            $ok = $true
            foreach ($k in @(($bi - 1), $bi, ($bi + 1))) {
                if ($buckets.ContainsKey($k)) {
                    foreach ($u in $buckets[$k]) { if ([math]::Abs($u - $t) -lt $gap) { $ok = $false } }
                }
            }
            if (-not $ok) { continue }
            if (-not $buckets.ContainsKey($bi)) { $buckets[$bi] = New-Object System.Collections.Generic.List[double] }
            $buckets[$bi].Add($t)
            $times.Add($t)
        }
        $frames = @($times.ToArray() | Sort-Object | ForEach-Object { ([long][math]::Round($_ * $rate)).ToString($inv) + 'f' })
        $kfText = $frames -join ','
        $kept = $frames.Count
        if ($kfText.Length -le 3000) { break }
        $gap += 1.0
    }
    [System.IO.File]::WriteAllText($OutFile, $kfText)
    Write-Host ("  {0} keyframes placed on scene cuts [at least {1} s apart]." -f $kept, $gap.ToString('0.#', $inv))
}

# ---------------------------------------------------------------------------------------------
# srcinfo   (one line: W|H|KIND|DVPROFILE|DVCOMPAT|HDR10PLUS|SUGGEST|DURATION|MASTERING|CLL|TEXT)
# ---------------------------------------------------------------------------------------------
function Add-SideData($info, $list) {
    if ($null -eq $list) { return }
    foreach ($s in @($list)) {
        $t = [string]$s.side_data_type
        if ($t -match 'Mastering display') { if ($null -eq $info.Md) { $info.Md = $s } }
        elseif ($t -match 'Content light') { if ($null -eq $info.Cl) { $info.Cl = $s } }
        elseif ($t -match 'DOVI configuration') { if ($null -eq $info.Dv) { $info.Dv = $s } }
        elseif ($t -match '2094-40|HDR10\+') { $info.H10p = $true }
    }
}

# rc8: an episode, not a short film: shorter than 70 minutes is not enough [Tears of Steel is 12 minutes].
# An episode name [S01E07, 1x07, Episode 7, E07], a season folder, or other big videos in the same folder.
function Test-EpisodeLike([string]$path) {
    $name = [System.IO.Path]::GetFileNameWithoutExtension($path)
    if ($name -match '(?i)(^|[^a-z0-9])(s\d{1,2}[ ._-]?e\d{1,3}|\d{1,2}x\d{2,3}|episode[ ._-]?\d{1,3}|ep?[ ._-]?\d{2,3})([^a-z0-9]|$)') { return $true }
    try {
        $dir = Split-Path -Parent $path
        if ((Split-Path -Leaf $dir) -match '(?i)(^|[^a-z])(season|staffel|saison|temporada|stagione|sezon)[ ._-]*\d|(^|[^a-z0-9])s\d{1,2}([^a-z0-9e]|$)') { return $true }
        $others = @(Get-ChildItem -LiteralPath $dir -File -ErrorAction Stop | Where-Object { $_.FullName -ne $path -and @('.mkv', '.mp4', '.m2ts', '.ts', '.avi', '.mov', '.m4v') -contains $_.Extension.ToLowerInvariant() -and $_.Length -gt 100MB })
        if ($others.Count -ge 2) { return $true }
    }
    catch { }
    return $false
}

function Get-SourceInfo([string]$path) {
    if (($path -eq '') -or (-not (Test-Path -LiteralPath $path))) { throw 'Source file not found.' }
    $ffprobe = Get-Tool 'ffprobe'
    $j = Get-Json (Invoke-Native $ffprobe ([string[]]($ProbeSets[0] + @($path))))
    if ($null -eq $j -or $null -eq $j.streams -or @($j.streams).Count -eq 0) { throw 'ffprobe found no video stream.' }
    $st = @($j.streams)[0]
    $w = [int]$st.width
    $h = [int]$st.height
    $trc = [string]$st.color_transfer
    $dur = 0.0
    if ($j.format) { $dur = To-Num $j.format.duration }

    $info = @{ Md = $null; Cl = $null; Dv = $null; H10p = $false }
    Add-SideData $info $st.side_data_list
    # HEVC sources carry the HDR metadata in the frames, not in the container
    $fj = Get-Json (Invoke-Native $ffprobe ([string[]]($ProbeSets[1] + @($path))))
    if ($null -ne $fj -and $null -ne $fj.frames) {
        foreach ($f in @($fj.frames)) { Add-SideData $info $f.side_data_list }
    }

    $kind = 'SDR'
    if ($trc -eq 'smpte2084') { $kind = 'HDR10' } elseif ($trc -eq 'arib-std-b67') { $kind = 'HLG' }
    $dvp = 0
    $dvc = 0
    if ($null -ne $info.Dv) {
        $dvp = [int](To-Num $info.Dv.dv_profile)
        $dvc = [int](To-Num $info.Dv.dv_bl_signal_compatibility_id)
        if ($dvc -eq 0) { $kind = 'DV5' }
        elseif ($kind -eq 'SDR' -and ($dvc -eq 1 -or $dvc -eq 6)) { $kind = 'HDR10' }
        elseif ($kind -eq 'SDR' -and $dvc -eq 4) { $kind = 'HLG' }
    }

    $mdcv = '-'
    if ($null -ne $info.Md) {
        $m = $info.Md
        $max = To-Num $m.max_luminance
        $gx = To-Num $m.green_x
        if ($max -gt 0 -and $gx -gt 0) {
            $mdcv = ('G({0},{1})B({2},{3})R({4},{5})WP({6},{7})L({8},{9})' -f (F4 $gx), (F4 (To-Num $m.green_y)), (F4 (To-Num $m.blue_x)), (F4 (To-Num $m.blue_y)), (F4 (To-Num $m.red_x)), (F4 (To-Num $m.red_y)), (F4 (To-Num $m.white_point_x)), (F4 (To-Num $m.white_point_y)), (F4 $max), (F4 (To-Num $m.min_luminance)))
        }
    }
    $cll = '-'
    if ($null -ne $info.Cl) {
        $mc = [int](To-Num $info.Cl.max_content)
        $ma = [int](To-Num $info.Cl.max_average)
        if ($mc -gt 0) { $cll = ('{0},{1}' -f $mc, $ma) }
    }

    $is4k = ($w -ge 2800) -or ($h -ge 1700)
    $sug = 1
    if ($kind -ne 'SDR') { $sug = 4 }
    elseif ($is4k) { $sug = 3 }
    elseif ($dur -gt 0 -and $dur -lt 4200 -and (Test-EpisodeLike $path)) { $sug = 2 }

    $parts = New-Object System.Collections.Generic.List[string]
    $parts.Add(('{0}x{1}' -f $w, $h))
    if ($kind -eq 'DV5') { $parts.Add('Dolby Vision profile 5 [no HDR10 base layer]') }
    else {
        $parts.Add($kind)
        if ($dvp -gt 0) { $parts.Add(('Dolby Vision {0}.{1}' -f $dvp, $dvc)) }
    }
    if ($info.H10p) { $parts.Add('HDR10+') }
    if ($cll -ne '-') { $parts.Add(('MaxCLL {0} nits' -f $cll.Split(',')[0])) }
    if ($dur -gt 0) { $parts.Add((Format-HM $dur)) }
    $srcText = Clean-Text ($parts -join ', ')

    return (New-Object PSObject -Property @{ W = $w; H = $h; Kind = $kind; Dv = $dvp; Dvc = $dvc; H10p = [bool]$info.H10p; Suggest = $sug; Dur = $dur; Mdcv = $mdcv; Cll = $cll; Text = $srcText })
}


function Invoke-SrcInfo {
    $i = Get-SourceInfo $Source
    Write-Output ('{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}|{8}|{9}|{10}' -f $i.W, $i.H, $i.Kind, $i.Dv, $i.Dvc, ([int]$i.H10p), $i.Suggest, (Fmt3 $i.Dur), $i.Mdcv, $i.Cll, $i.Text)
}

# ---------------------------------------------------------------------------------------------
# audio and subtitle tracks
# ---------------------------------------------------------------------------------------------
function Get-AudioTracks([string]$path) {
    $ffprobe = Get-Tool 'ffprobe'
    $j = Get-Json (Invoke-Native $ffprobe ([string[]]($ProbeSets[2] + @($path))))
    $streams = @()
    if ($null -ne $j -and $null -ne $j.streams) { $streams = @($j.streams) }
    $tracks = New-Object System.Collections.ArrayList
    $best = -1
    $bestScore = -1
    for ($i = 0; $i -lt $streams.Count; $i++) {
        $s = $streams[$i]
        $lang = 'und'
        $trackTitle = ''
        if ($null -ne $s.tags) {
            if ($s.tags.language) { $lang = ([string]$s.tags.language).ToLower() }
            if ($s.tags.title) { $trackTitle = Clean-Text ([string]$s.tags.title) }
        }
        $isDefault = $false
        $isComment = ($trackTitle -match '(?i)comment')
        if ($null -ne $s.disposition) {
            if ([int]$s.disposition.default -eq 1) { $isDefault = $true }
            if ([int]$s.disposition.comment -eq 1) { $isComment = $true }
        }
        $ch = [int]$s.channels
        $score = $ch
        if ($PrefLang -ne '' -and $lang -eq $PrefLang.ToLower()) { $score += 1000 }
        if (-not $isComment) { $score += 500 }
        if ($isDefault) { $score += 100 }
        if ($score -gt $bestScore) { $bestScore = $score; $best = $i }
        $codec = [string]$s.codec_name
        if ($s.profile -and ([string]$s.profile) -ne 'unknown') { $codec = $codec + ' ' + (Clean-Text ([string]$s.profile)) }
        $disp = ('[{0}] {1}  {2}  {3} ch' -f $i, $lang, $codec, $ch)
        if ($trackTitle -ne '') { $disp += ('  "' + $trackTitle + '"') }
        if ($isDefault) { $disp += '  [default]' }
        [void]$tracks.Add((New-Object PSObject -Property @{ Index = $i; Lang = $lang; Codec = $codec; Ch = $ch; Title = $trackTitle; Default = $isDefault; Display = $disp }))
    }
    return (New-Object PSObject -Property @{ Tracks = $tracks; Pick = $best })
}

# 1.1.1-rc5: the second audio track. The best track in another language than the main one [not
# commentary, then the default flag, then the most channels]; -1 when the file has no other language.
function Get-SecondPick($tracks, [int]$main) {
    $mainLang = ''
    foreach ($t in $tracks) { if ([int]$t.Index -eq $main) { $mainLang = [string]$t.Lang } }
    $best = -1
    $bestScore = -1
    foreach ($t in $tracks) {
        if ([int]$t.Index -eq $main) { continue }
        if ([string]$t.Lang -eq $mainLang -or [string]$t.Lang -eq 'und') { continue }
        $score = [int]$t.Ch
        if (-not ([string]$t.Title -match '(?i)comment')) { $score += 500 }
        if ($t.Default) { $score += 100 }
        if ($score -gt $bestScore) { $bestScore = $score; $best = [int]$t.Index }
    }
    return $best
}

function Get-SubTracks([string]$path) {
    $ffprobe = Get-Tool 'ffprobe'
    $j = Get-Json (Invoke-Native $ffprobe ([string[]]($ProbeSets[3] + @($path))))
    $streams = @()
    if ($null -ne $j -and $null -ne $j.streams) { $streams = @($j.streams) }
    $tracks = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt $streams.Count; $i++) {
        $s = $streams[$i]
        $lang = 'und'
        $trackTitle = ''
        if ($null -ne $s.tags) {
            if ($s.tags.language) { $lang = ([string]$s.tags.language).ToLower() }
            if ($s.tags.title) { $trackTitle = Clean-Text ([string]$s.tags.title) }
        }
        $flags = ''
        if ($null -ne $s.disposition) {
            if ([int]$s.disposition.forced -eq 1) { $flags += '  [forced]' }
            if ([int]$s.disposition.default -eq 1) { $flags += '  [default]' }
        }
        $disp = ('[{0}] {1}  {2}' -f $i, $lang, [string]$s.codec_name)
        if ($trackTitle -ne '') { $disp += ('  "' + $trackTitle + '"') }
        $disp += $flags
        $isForced = ($null -ne $s.disposition -and [int]$s.disposition.forced -eq 1)
        $isSdh = ($trackTitle -match '(?i)\bSDH\b|\bCC\b|hearing|\bHoH\b')
        [void]$tracks.Add((New-Object PSObject -Property @{ Index = $i; Lang = $lang; Codec = [string]$s.codec_name; Display = $disp; Title = $trackTitle; Forced = $isForced; Sdh = $isSdh; File = ''; Ext = $false }))
    }
    # rc11: SRT files next to the film [Film.eng.srt, Film.eng.sdh.srt, Film.rum.forced.srt] are tracks too
    foreach ($x in (Get-SideSubs $path)) { [void]$tracks.Add($x) }
    return , $tracks
}

# ---- rc11: the AI OCR files [Setup > AI OCR downloads them into the ai folder; never shipped] ----
function Get-AiOcrPaths {
    $d = Join-Path $AppRoot 'ai'
    return @{ Dir = $d; Server = (Join-Path $d 'llama\llama-server.exe'); Model = (Join-Path $d 'models\GLM-OCR-Q8_0.gguf'); Proj = (Join-Path $d 'models\mmproj-GLM-OCR-Q8_0.gguf') }
}

function Test-AiOcrReady {
    $p = Get-AiOcrPaths
    return ((Test-Path -LiteralPath $p.Server) -and (Test-Path -LiteralPath $p.Model) -and (Test-Path -LiteralPath $p.Proj))
}

# ---- rc13: the heavier AI [Qwen3-VL, Setup > Heavier AI; never shipped]: read again only the subtitles
#      that are in doubt, after the main read ----
function Get-AiHeavyPaths {
    $d = Join-Path $AppRoot 'ai'
    $res = @{ Dir = $d; Server = (Join-Path $d 'llama\llama-server.exe'); Model = ''; Proj = ''; Name = '' }
    foreach ($sz in @('8B', '4B')) {
        $m = Join-Path $d ('models\Qwen3VL-' + $sz + '-Instruct-Q4_K_M.gguf'); $pj = Join-Path $d ('models\mmproj-Qwen3VL-' + $sz + '-Instruct-Q8_0.gguf')
        if ((Test-Path -LiteralPath ($m + '.ok')) -and (Test-Path -LiteralPath ($pj + '.ok')) -and (Test-Path -LiteralPath $m) -and (Test-Path -LiteralPath $pj)) { $res.Model = $m; $res.Proj = $pj; $res.Name = 'Qwen3-VL ' + $sz; break }
    }
    return $res
}

function Test-AiHeavyReady {
    $p = Get-AiHeavyPaths
    return ($p.Model -ne '' -and (Test-Path -LiteralPath $p.Server))
}

# rc13: the graphics card's own memory in GB [the biggest card], 0 when it cannot be read
function Get-GpuMemGB {
    $vram = 0.0
    try {
        foreach ($k in @(Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue)) {
            try {
                $v = (Get-ItemProperty -LiteralPath $k.PSPath -Name 'HardwareInformation.qwMemorySize' -ErrorAction Stop).'HardwareInformation.qwMemorySize'
                if ($v -is [byte[]]) { $v = [BitConverter]::ToUInt64($v, 0) }
                if ([double]$v -gt $vram) { $vram = [double]$v }
            }
            catch { }
        }
    }
    catch { }
    if ($vram -le 0) {
        try { foreach ($g in @(Get-CimInstance Win32_VideoController -ErrorAction Stop)) { if ([double]$g.AdapterRAM -gt $vram) { $vram = [double]$g.AdapterRAM } } } catch { }
    }
    return [math]::Round($vram / 1GB, 1)
}

# ---- rc13: Tesseract OCR [Setup > Tesseract; never shipped]: a third reader for the subtitles in doubt ----
function Get-TessPaths {
    $d = Join-Path $AppRoot 'tess'
    return @{ Dir = $d; Exe = (Join-Path $d 'tesseract.exe'); Best = (Join-Path $d 'best'); Own = (Join-Path $d 'tessdata') }
}

function Test-TessReady { return (Test-Path -LiteralPath (Get-TessPaths).Exe) }

# Tesseract's name for a track language [ISO 639-2 or 2 letters], '' when there is none
function Get-TessLang([string]$lang) {
    $k = $lang.Trim().ToLowerInvariant()
    $map = @{ eng = 'eng'; en = 'eng'; rum = 'ron'; ron = 'ron'; ro = 'ron'; fre = 'fra'; fra = 'fra'; fr = 'fra'; ger = 'deu'; deu = 'deu'; de = 'deu'; spa = 'spa'; es = 'spa'; ita = 'ita'; it = 'ita'; pol = 'pol'; pl = 'pol'; por = 'por'; pt = 'por'; rus = 'rus'; ru = 'rus'; dut = 'nld'; nld = 'nld'; nl = 'nld'; hun = 'hun'; hu = 'hun'; cze = 'ces'; ces = 'ces'; cs = 'ces'; swe = 'swe'; sv = 'swe'; dan = 'dan'; da = 'dan'; fin = 'fin'; fi = 'fin'; tur = 'tur'; tr = 'tur'; gre = 'ell'; ell = 'ell'; el = 'ell'; bul = 'bul'; bg = 'bul'; hrv = 'hrv'; hr = 'hrv'; srp = 'srp'; sr = 'srp'; slo = 'slk'; slk = 'slk'; sk = 'slk'; slv = 'slv'; sl = 'slv'; ukr = 'ukr'; uk = 'ukr' }
    if ($map.ContainsKey($k)) { return [string]$map[$k] }
    return ''
}

# the folder with Tesseract's model for a language [the best models first], '' when there is none
function Get-TessDataDir([string]$tl) {
    $p = Get-TessPaths
    foreach ($d in @($p.Best, $p.Own)) { if ($tl -ne '' -and (Test-Path -LiteralPath (Join-Path $d ($tl + '.traineddata')))) { return $d } }
    return ''
}

# ---- rc11: subtitle files next to the film ----
$LangNames = @{ eng = 'English'; rum = 'Romanian'; ron = 'Romanian'; fre = 'French'; fra = 'French'; ger = 'German'; deu = 'German'; spa = 'Spanish'; ita = 'Italian'; pol = 'Polish'; por = 'Portuguese'; rus = 'Russian'; dut = 'Dutch'; nld = 'Dutch'; hun = 'Hungarian'; cze = 'Czech'; ces = 'Czech'; swe = 'Swedish'; dan = 'Danish'; nor = 'Norwegian'; fin = 'Finnish'; gre = 'Greek'; ell = 'Greek'; tur = 'Turkish'; bul = 'Bulgarian'; hrv = 'Croatian'; srp = 'Serbian'; slo = 'Slovak'; slk = 'Slovak'; slv = 'Slovenian'; ukr = 'Ukrainian'; jpn = 'Japanese'; chi = 'Chinese'; zho = 'Chinese'; kor = 'Korean'; ara = 'Arabic'; heb = 'Hebrew'; hin = 'Hindi'; tha = 'Thai'; vie = 'Vietnamese'; ind = 'Indonesian'; may = 'Malay'; est = 'Estonian'; lav = 'Latvian'; lit = 'Lithuanian'; ice = 'Icelandic'; cat = 'Catalan'; baq = 'Basque'; glg = 'Galician'; per = 'Persian'; und = '' }
$Lang2To3 = @{ en = 'eng'; ro = 'rum'; fr = 'fre'; de = 'ger'; es = 'spa'; it = 'ita'; pl = 'pol'; pt = 'por'; ru = 'rus'; nl = 'dut'; hu = 'hun'; cs = 'cze'; sv = 'swe'; da = 'dan'; no = 'nor'; nb = 'nor'; fi = 'fin'; el = 'gre'; tr = 'tur'; bg = 'bul'; hr = 'hrv'; sr = 'srp'; sk = 'slo'; sl = 'slv'; uk = 'ukr'; ja = 'jpn'; zh = 'chi'; ko = 'kor'; ar = 'ara'; he = 'heb'; hi = 'hin'; th = 'tha'; vi = 'vie'; id = 'ind'; ms = 'may'; et = 'est'; lv = 'lav'; lt = 'lit'; is = 'ice'; ca = 'cat'; eu = 'baq'; gl = 'glg'; fa = 'per' }

function Get-LangName([string]$lang) {
    $k = $lang.Trim().ToLowerInvariant()
    if ($LangNames.ContainsKey($k)) { return [string]$LangNames[$k] }
    return $k
}

# The title a text track gets: the language [and SDH / Forced], like the disc's own track names
function Get-SubTitleText([string]$lang, [bool]$sdh, [bool]$forced) {
    $t = Get-LangName $lang
    if ($t -eq '') { $t = 'Subtitles' }
    if ($sdh) { $t += ' SDH' }
    if ($forced) { $t += ' Forced' }
    return $t
}

# Film.mkv + eng, SDH, forced -> Film.eng.sdh.forced.srt next to it
# rc13: with how it was read after the language [ocr: Windows OCR and the fixes, ai: with AI OCR too], so
# both reads can sit next to the film: Film.eng.ocr.srt, Film.eng.ai.sdh.srt
function Get-SideSubPath([string]$film, [string]$lang, [bool]$sdh, [bool]$forced, [string]$how = '') {
    $dir = Split-Path -Parent $film
    $n = [System.IO.Path]::GetFileNameWithoutExtension($film) + '.' + $lang.Trim().ToLowerInvariant()
    if ($how -ne '') { $n += '.' + $how }
    if ($sdh) { $n += '.sdh' }
    if ($forced) { $n += '.forced' }
    return (Join-Path $dir ($n + '.srt'))
}

# A track number for a file that stays the same while the file is there [1000 and up; the disc's are 0-99]
function Get-SideSubIndex([string]$name) {
    $md5 = [System.Security.Cryptography.MD5]::Create()
    $h = $md5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($name.ToLowerInvariant()))
    return (1000 + [int]([BitConverter]::ToUInt32($h, 0) % 900000))
}

function Get-SideSubs([string]$path) {
    $res = @()
    try {
        $dir = Split-Path -Parent $path
        $base = [System.IO.Path]::GetFileNameWithoutExtension($path)
        if ($dir -eq '' -or -not (Test-Path -LiteralPath $dir)) { return $res }
        foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.srt' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            $nm = [string]$f.Name
            if (-not $nm.StartsWith($base + '.', [System.StringComparison]::OrdinalIgnoreCase)) { continue }
            $mid = $nm.Substring($base.Length, $nm.Length - $base.Length - 4).Trim('.')
            $lang = 'und'; $forced = $false; $sdh = $false; $how = ''
            foreach ($part in ($mid -split '\.')) {
                $q = $part.Trim().ToLowerInvariant()
                if ($q -eq '') { continue }
                if ($q -eq 'forced') { $forced = $true }
                elseif ($q -eq 'ocr' -or $q -eq 'ai') { $how = $q }
                elseif (@('sdh', 'cc', 'hi', 'hoh') -contains $q) { $sdh = $true }
                elseif ($q.Length -eq 3 -and $LangNames.ContainsKey($q)) { $lang = $q }
                elseif ($q.Length -eq 2 -and $Lang2To3.ContainsKey($q)) { $lang = $Lang2To3[$q] }
            }
            $ttl = Get-SubTitleText $lang $sdh $forced
            $tag = '[file]'
            if ($how -eq 'ocr') { $tag = '[file, OCR]' } elseif ($how -eq 'ai') { $tag = '[file, OCR + AI]' }
            elseif ($f.Length -lt 20MB) {
                # rc13: a file in an old encoding is converted in the encode; the list says how
                $fx = Get-SubTextFix ([string]$f.FullName) $lang
                if ($fx.Changed) { $tag = '[file, ' + $fx.Short + ']' }
            }
            $disp = ('{3} {0}  subrip  "{1}"  {2}' -f $lang, $ttl, $nm, $tag)
            $res += (New-Object PSObject -Property @{ Index = (Get-SideSubIndex $nm); Lang = $lang; Codec = 'subrip'; Display = $disp; Title = $ttl; Forced = $forced; Sdh = $sdh; File = [string]$f.FullName; Ext = $true; Ocr = $how })
        }
    }
    catch { }
    return $res
}

# ---- rc13: subtitle text files in any encoding ----
# Old subtitles are often not UTF-8: Romanian ones in Windows-1250 or ISO-8859-2/16 [shown with ordinal signs, thorns
# and a-tildes by players that expect UTF-8], or already broken once and saved as UTF-8 with those wrong letters. The
# text is read from the bytes: a byte order mark first, then strict UTF-8, then the code pages that fit the
# language, each read scored by how real its letters look [letters of the language's script count for it;
# control codes, marks stuck to letters, words that mix scripts or are mostly accented letters count against
# it]. Text that is valid UTF-8 but was read through Windows-1252 once is put back the same way. Romanian
# s and t with a cedilla become the correct letters with a comma below.
$SubTextSource = @'
using System;
using System.Collections.Generic;
using System.Text;
using System.Text.RegularExpressions;
public static class SubText
{
    static bool Good(char c, int fam)
    {
        int o = c;
        if (o < 0x80 || !char.IsLetter(c)) return false;
        switch (fam)
        {
            case 1250: return (o >= 0xC0 && o <= 0x17F) || (o >= 0x218 && o <= 0x21B);
            case 1251: return o >= 0x400 && o <= 0x4FF;
            case 1253: return o >= 0x370 && o <= 0x3FF;
            case 1254: return (o >= 0xC0 && o <= 0xFF) || o == 0x11E || o == 0x11F || o == 0x130 || o == 0x131 || o == 0x15E || o == 0x15F;
            case 1255: return o >= 0x590 && o <= 0x5FF;
            case 1256: return o >= 0x600 && o <= 0x6FF;
            case 1257: return o >= 0xC0 && o <= 0x17F;
            case 874: return o >= 0xE00 && o <= 0xE7F;
            case 932: case 936: case 949: case 950: return o >= 0x3000;
            case 1258: return true;
            default: return (o >= 0xC0 && o <= 0xFF && o != 0xD7 && o != 0xF7) || o == 0x152 || o == 0x153 || o == 0x160 || o == 0x161 || o == 0x17D || o == 0x17E || o == 0x178;
        }
    }

    // the second character of UTF-8 read as Windows-1252 [A-tilde and a copyright sign for an e with an accent]
    static bool Moj2(int o)
    {
        return (o >= 0x80 && o < 0xC0) || o == 0x152 || o == 0x153 || o == 0x160 || o == 0x161 || o == 0x178 || o == 0x17D || o == 0x17E || o == 0x192 || o == 0x20AC || o == 0x2122 || (o >= 0x2013 && o <= 0x203A);
    }

    static readonly Regex Words = new Regex(@"\p{L}+");

    // how real a text looks for a script family: score, good letters, bad signs
    public static int[] Score(string t, int fam)
    {
        int g = 0, b = 0;
        for (int i = 0; i < t.Length; i++)
        {
            char c = t[i];
            int o = c;
            if (o < 0x80) continue;
            if (Good(c, fam)) g++;
            if ((o >= 0x80 && o <= 0x9F) || o == 0xFFFD || (o >= 0xE000 && o <= 0xF8FF)) b++;
            char p = i > 0 ? t[i - 1] : ' ';
            char n = i + 1 < t.Length ? t[i + 1] : ' ';
            if (o > 0xA1 && o <= 0xBE && o != 0xAB && o != 0xBB && (char.IsLetter(p) || char.IsLetter(n))) b++;
            if ((o == 0xDE || o == 0xFE) && fam != 1252) b++;
            if ((o == 0xC2 || o == 0xC3 || o == 0xC4 || o == 0xC5 || o == 0xD0 || o == 0xD1) && Moj2(n)) b += 2;
        }
        foreach (Match m in Words.Matches(t))
        {
            string w = m.Value;
            int asc = 0, lat = 0, oth = 0;
            foreach (char c in w)
            {
                int o = c;
                if (o < 0x80) asc++;
                else if (o >= 0xC0 && o <= 0x24F) lat++;
                else if (o >= 0x370) oth++;
            }
            if (asc > 0 && oth > 0) b++;
            else if (w.Length >= 3 && lat * 2 > w.Length) b++;
        }
        return new int[] { g - 3 * b, g, b };
    }

    static int[] Order(params int[] xs)
    {
        List<int> r = new List<int>();
        foreach (int x in xs) { if (!r.Contains(x)) r.Add(x); }
        return r.ToArray();
    }

    static string Decode(byte[] bs, int cp)
    {
        try { return Encoding.GetEncoding(cp).GetString(bs); }
        catch { return null; }
    }

    // pri: the language's code page [1252 when unknown]; fam: its script family [0: unknown]; romanian: 0 no,
    // 1 yes, 2 tell from the text. note: what was done, "|" between [cp:N, utf16, repair:N or repair:utf8, comma]
    public static string Fix(byte[] bs, int pri, int fam, int romanian, out string note)
    {
        List<string> notes = new List<string>();
        string t = null;
        bool utf = true;
        if (bs.Length >= 3 && bs[0] == 0xEF && bs[1] == 0xBB && bs[2] == 0xBF) t = new UTF8Encoding(false, false).GetString(bs, 3, bs.Length - 3);
        else if (bs.Length >= 2 && bs[0] == 0xFF && bs[1] == 0xFE) { t = Encoding.Unicode.GetString(bs, 2, bs.Length - 2); notes.Add("utf16"); }
        else if (bs.Length >= 2 && bs[0] == 0xFE && bs[1] == 0xFF) { t = Encoding.BigEndianUnicode.GetString(bs, 2, bs.Length - 2); notes.Add("utf16"); }
        else
        {
            // UTF-16 without a mark: every other byte zero
            int z0 = 0, z1 = 0, lim = Math.Min(bs.Length, 4000);
            for (int i = 0; i + 1 < lim; i += 2) { if (bs[i] == 0) z0++; if (bs[i + 1] == 0) z1++; }
            if (lim > 20 && z1 > lim / 4 && z0 < lim / 40) { t = Encoding.Unicode.GetString(bs); notes.Add("utf16"); }
            else if (lim > 20 && z0 > lim / 4 && z1 < lim / 40) { t = Encoding.BigEndianUnicode.GetString(bs); notes.Add("utf16"); }
            else
            {
                try { t = new UTF8Encoding(false, true).GetString(bs); }
                catch (DecoderFallbackException)
                {
                    utf = false;
                    int best = int.MinValue, bestCp = pri;
                    foreach (int cp in Order(pri, 1252, 1250, 1251))
                    {
                        string tt = Decode(bs, cp);
                        if (tt == null) continue;
                        int s = Score(tt, fam > 0 ? fam : cp)[0];
                        if (s > best) { best = s; bestCp = cp; t = tt; }
                    }
                    notes.Add("cp:" + bestCp);
                }
            }
        }
        if (t == null) t = "";
        if (utf)
        {
            // valid UTF-8 that was read through Windows-1252 once and saved again
            int ofam = fam > 0 ? fam : 1252;
            int[] o = Score(t, ofam);
            if (o[2] > 0)
            {
                byte[] b2 = null;
                try { b2 = Encoding.GetEncoding(1252, EncoderFallback.ExceptionFallback, DecoderFallback.ReplacementFallback).GetBytes(t); }
                catch { b2 = null; }
                if (b2 != null)
                {
                    string bestT = null, bestName = null;
                    int bestS = int.MinValue, bestBad = 0;
                    try
                    {
                        string tu = new UTF8Encoding(false, true).GetString(b2);
                        int[] s = Score(tu, ofam);
                        bestT = tu; bestName = "utf8"; bestS = s[0]; bestBad = s[2];
                    }
                    catch (DecoderFallbackException) { }
                    foreach (int cp in Order(pri, 1250, 1251))
                    {
                        string tt = Decode(b2, cp);
                        if (tt == null) continue;
                        int[] s = Score(tt, fam > 0 ? fam : cp);
                        if (s[0] > bestS) { bestS = s[0]; bestBad = s[2]; bestT = tt; bestName = cp.ToString(); }
                    }
                    if (bestT != null && bestS - o[0] >= 5 && bestBad * 2 <= o[2]) { t = bestT; notes.Add("repair:" + bestName); }
                }
            }
        }
        bool ro = romanian == 1;
        if (romanian == 2) ro = (t.IndexOf('\u0103') >= 0 || t.IndexOf('\u0102') >= 0) && (t.IndexOf('\u015F') >= 0 || t.IndexOf('\u0163') >= 0 || t.IndexOf('\u0219') >= 0 || t.IndexOf('\u021B') >= 0);
        if (ro)
        {
            string t2 = t.Replace('\u015F', '\u0219').Replace('\u0163', '\u021B').Replace('\u015E', '\u0218').Replace('\u0162', '\u021A');
            if (t2 != t) { t = t2; notes.Add("comma"); }
        }
        note = string.Join("|", notes.ToArray());
        return t;
    }
}
'@

# the usual code page of old subtitles in each language [3-letter codes; others: Windows-1252]
$SubCodePages = @{ rum = 1250; ron = 1250; pol = 1250; cze = 1250; ces = 1250; slo = 1250; slk = 1250; hun = 1250; hrv = 1250; slv = 1250; bos = 1250; alb = 1250; sqi = 1250; rus = 1251; ukr = 1251; bul = 1251; mac = 1251; mkd = 1251; bel = 1251; srp = 1251; gre = 1253; ell = 1253; tur = 1254; aze = 1254; heb = 1255; ara = 1256; per = 1256; fas = 1256; urd = 1256; lit = 1257; lav = 1257; est = 1257; vie = 1258; tha = 874; jpn = 932; chi = 936; zho = 936; kor = 949 }
$script:SubFixCache = @{}

# A subtitle file's text as it should read, whatever its encoding. @{ Text; Changed; Note [English, for the
# log]; Short [for the list] }; Changed is $false when the file can be used as it is.
function Get-SubTextFix([string]$path, [string]$lang) {
    $res = @{ Text = ''; Changed = $false; Note = ''; Short = '' }
    try {
        $fi = Get-Item -LiteralPath $path -ErrorAction Stop
        $l = ([string]$lang).Trim().ToLowerInvariant()
        $key = $path + '|' + $fi.LastWriteTimeUtc.Ticks + '|' + $fi.Length + '|' + $l
        if ($script:SubFixCache.ContainsKey($key)) { return $script:SubFixCache[$key] }
        Add-CachedType 'SubText' $SubTextSource
        $bs = [System.IO.File]::ReadAllBytes($path)
        $pri = 1252; $fam = 0
        if ($SubCodePages.ContainsKey($l)) { $pri = [int]$SubCodePages[$l]; $fam = $pri }
        elseif ($l -ne '' -and $l -ne 'und') { $fam = 1252 }
        $ro = 0
        if ($l -eq 'rum' -or $l -eq 'ron') { $ro = 1 } elseif ($l -eq '' -or $l -eq 'und') { $ro = 2 }
        $code = ''
        $res.Text = [SubText]::Fix($bs, $pri, $fam, $ro, [ref]$code)
        $long = @(); $short = @()
        foreach ($c in ($code -split '\|')) {
            if ($c -match '^cp:(\d+)$') { $long += ('Windows-' + $Matches[1] + ' to UTF-8'); $short += ('Windows-' + $Matches[1] + ' -> UTF-8') }
            elseif ($c -eq 'utf16') { $long += 'UTF-16 to UTF-8'; $short += 'UTF-16 -> UTF-8' }
            elseif ($c -eq 'repair:utf8') { $long += 'broken letters repaired [UTF-8 read as Windows-1252]'; $short += 'letters repaired' }
            elseif ($c -match '^repair:(\d+)$') { $long += ('broken letters repaired [Windows-' + $Matches[1] + ' read as Windows-1252]'); $short += 'letters repaired' }
            elseif ($c -eq 'comma') { $long += 's and t with a cedilla made the Romanian letters with a comma'; $short += 's/t with a comma' }
        }
        if ($long.Count -gt 0) { $res.Changed = $true; $res.Note = $long -join ', '; $res.Short = $short -join ', ' }
        if ($script:SubFixCache.Count -gt 200) { $script:SubFixCache = @{} }
        $script:SubFixCache[$key] = $res
    }
    catch {
        try { $res.Text = [System.IO.File]::ReadAllText($path) } catch { }
    }
    return $res
}

# The file next to the film that was made from [or matches] this disc track, or $null
function Find-SideSubFor($tracks, $t) {
    if ($null -eq $t -or [bool]$t.Ext) { return $null }
    foreach ($x in $tracks) {
        if ([bool]$x.Ext -and [string]$x.Lang -eq [string]$t.Lang -and [bool]$x.Forced -eq [bool]$t.Forced -and [bool]$x.Sdh -eq [bool]$t.Sdh) { return $x }
    }
    return $null
}


# ---------------------------------------------------------------------------------------------
# probes   (writes start times to -OutFile, prints INFO|from|to|credits|notes)
# ---------------------------------------------------------------------------------------------
# End credits without a chapter: decode only the keyframes of the last part of the film and look for the
# long dark run at the very end (rolling credits on black). Returns the credits start, or -1.
function Find-Credits([string]$ffmpeg, [double]$dur) {
    $tail = [math]::Min($dur * 0.25, 1200.0)
    if ($tail -lt 60) { return -1.0 }
    $t0 = $dur - $tail
    $statName = 'credits_scan.txt'
    $statPath = Join-Path $WorkDir $statName
    if (Test-Path -LiteralPath $statPath) { Remove-Item -LiteralPath $statPath -Force }
    Say '  Looking for dark end credits in the last part of the film...'
    $vf = "$Crop,scale=256:-2,format=yuv420p,signalstats,metadata=mode=print:file=$statName"
    $null = Invoke-Native $ffmpeg @('-hide_banner', '-nostdin', '-v', 'error', '-skip_frame', 'nokey', '-ss', (Fmt3 $t0), '-i', $Source, '-map', '0:v:0', '-an', '-sn', '-vf', $vf, '-f', 'null', '-') $WorkDir
    if (-not (Test-Path -LiteralPath $statPath)) { return -1.0 }

    $list = New-Object System.Collections.ArrayList
    $cur = $null
    foreach ($ln in [System.IO.File]::ReadAllLines($statPath)) {
        if ($ln -match 'pts_time:\s*([0-9]+(?:\.[0-9]+)?)') {
            if ($null -ne $cur) { [void]$list.Add($cur) }
            $cur = @{ T = [double]::Parse($Matches[1], $inv); Avg = -1.0; High = -1.0 }
        }
        elseif ($null -ne $cur -and $ln -match 'signalstats\.YAVG=([0-9.]+)') { $cur.Avg = [double]::Parse($Matches[1], $inv) }
        elseif ($null -ne $cur -and $ln -match 'signalstats\.YHIGH=([0-9.]+)') { $cur.High = [double]::Parse($Matches[1], $inv) }
    }
    if ($null -ne $cur) { [void]$list.Add($cur) }
    if ($list.Count -lt 5) { return -1.0 }
    # timestamps restart at 0 after the seek
    if ($list[0].T -lt ($t0 - 5)) { foreach ($x in $list) { $x.T = $x.T + $t0 } }
    $s = @($list | Sort-Object { $_.T })

    $start = -1.0
    for ($i = $s.Count - 1; $i -ge 0; $i--) {
        $x = $s[$i]
        if ($x.T -gt ($dur - 2)) { continue }
        $dark = (($x.Avg -ge 0) -and ($x.Avg -le 32)) -or (($x.High -ge 0) -and ($x.High -le 40))
        if ($dark) { $start = $x.T; continue }
        $ref = $dur
        $limit = 45.0
        if ($start -ge 0) { $ref = $start; $limit = 30.0 }
        if (($ref - $x.T) -gt $limit) { break }
    }
    if ($start -lt 0) { return -1.0 }
    $credLen = $dur - $start
    if ($credLen -lt 30 -or $credLen -gt 900) { return -1.0 }
    $inRun = @($s | Where-Object { $_.T -ge $start -and $_.T -le ($dur - 2) })
    $nDark = @($inRun | Where-Object { (($_.Avg -ge 0) -and ($_.Avg -le 32)) -or (($_.High -ge 0) -and ($_.High -le 40)) }).Count
    if ($inRun.Count -gt 0 -and ($nDark / $inRun.Count) -lt 0.6) { return -1.0 }
    return $start
}

# Nearest scene cut within 8 s of a time, from a short scan around it. Returns $null when there is none.
function Find-NearCut([string]$ffmpeg, [double]$p, [double]$lo, [double]$hi) {
    $ws = [math]::Max(0.0, $p - 8.0)
    $vf = "$Crop,scale=320:-2,select='gt(scene,$($SceneThreshold.ToString('0.00', $inv)))',showinfo"
    $r = Invoke-Native $ffmpeg @('-hide_banner', '-nostdin', '-ss', (Fmt3 $ws), '-t', '16', '-i', $Source, '-map', '0:v:0', '-an', '-sn', '-vf', $vf, '-f', 'null', '-')
    $best = $null
    foreach ($m in [regex]::Matches($r.Err, 'Parsed_showinfo[^\r\n]*?pts_time:\s*([0-9]+(?:\.[0-9]+)?)')) {
        $t = [double]::Parse($m.Groups[1].Value, $inv)
        if ($t -lt ($ws - 1)) { $t = $t + $ws }
        if ($t -lt $lo -or $t -gt $hi) { continue }
        if ([math]::Abs($t - $p) -gt 8.0) { continue }
        if ($null -eq $best -or [math]::Abs($t - $p) -lt [math]::Abs($best - $p)) { $best = $t }
    }
    return $best
}

function Invoke-Probes {
    if (($Source -eq '') -or (-not (Test-Path -LiteralPath $Source))) { throw 'Source file not found.' }
    if ($Duration -le 30) { throw 'Pass the film length in seconds with -Duration.' }
    if ($OutFile -eq '') { throw '-OutFile is required.' }
    $ffmpeg = Get-Tool 'ffmpeg'
    $ffprobe = Get-Tool 'ffprobe'
    $dur = $Duration
    $len = 15.0
    $count = [int][math]::Max(6, [math]::Round([math]::Max(1, [math]::Round($dur / 3600.0, 1)) * 6))
    $notes = New-Object System.Collections.Generic.List[string]

    # 1. chapters: end credits and intros
    $credAt = -1.0
    $credSrc = ''
    $excl = New-Object System.Collections.ArrayList
    try {
        $cj = Get-Json (Invoke-Native $ffprobe @('-v', 'error', '-show_chapters', '-of', 'json', $Source))
        if ($null -ne $cj -and $null -ne $cj.chapters) {
            foreach ($c in @($cj.chapters)) {
                $t = ''
                if ($null -ne $c.tags -and $c.tags.title) { $t = Clean-Text ([string]$c.tags.title) }
                if ($t -eq '') { continue }
                $cs = To-Num $c.start_time
                $ce = To-Num $c.end_time
                if (($t -match $CreditsRx) -and ($cs -gt ($dur * 0.6))) {
                    if (($credAt -lt 0) -or ($cs -lt $credAt)) { $credAt = $cs; $credSrc = "chapter '$t'" }
                }
                elseif (($t -match $IntroRx) -and ($ce -gt $cs)) {
                    [void]$excl.Add(@($cs, $ce))
                    $notes.Add("skips chapter '$t'")
                }
            }
        }
    }
    catch { }

    # 2. end credits without a chapter
    if ($credAt -lt 0) {
        try { $credAt = Find-Credits $ffmpeg $dur } catch { $credAt = -1.0 }
        if ($credAt -gt 0) { $credSrc = 'dark run at the end' }
    }
    if ($credAt -gt 0) { $notes.Insert(0, ('end credits from {0} [{1}]' -f (Format-Clock $credAt), $credSrc)) }
    else { $notes.Insert(0, 'no end credits found') }

    # 3. usable range
    $lo = $dur * 0.04
    $hiEnd = $dur * 0.95
    if ($credAt -gt 0) { $hiEnd = [math]::Min($hiEnd, $credAt) }
    $hi = $hiEnd - $len - 2.0
    if (($hi - $lo) -lt ($count * 20.0)) {
        $lo = $dur * 0.05
        $hi = $dur * 0.92 - $len
        $notes.Add('range too short, plain 5-92% range used')
    }
    if ($hi -le $lo) { $hi = $lo + 1.0 }

    # 4. evenly spaced targets, moved out of intro chapters
    $pts = New-Object System.Collections.Generic.List[double]
    # 1.1: the first probe sits in the opening minutes [titles over picture and establishing shots are often
    # the most expensive part, and the estimates of 1.1/1.1 came out 11-14% low without them]
    $first = [math]::Min($lo, [math]::Max(60.0, $dur * 0.015))
    if ($count -ge 2) {
        $pts.Add($first)
        for ($i = 1; $i -lt $count; $i++) { $pts.Add($lo + ($i - 0.5) * ($hi - $lo) / ($count - 1)) }
    }
    else { $pts.Add($lo + 0.5 * ($hi - $lo)) }
    for ($i = 0; $i -lt $pts.Count; $i++) {
        foreach ($e in $excl) {
            $p = $pts[$i]
            if ((($p + $len) -gt $e[0]) -and ($p -lt $e[1])) {
                if (($e[1] + 1.0) -le $hi) { $pts[$i] = $e[1] + 1.0 }
                elseif (($e[0] - $len - 1.0) -ge $lo) { $pts[$i] = $e[0] - $len - 1.0 }
            }
        }
    }

    # 5. start each probe on a scene cut [from the plan's cut list when there is one, else a short scan]
    $cuts = $null
    $cutSrc = $CutList
    if ($cutSrc -eq '' -and $PlanDir -ne '') { $cutSrc = Join-Path $PlanDir 'cuts.txt' }
    if ($cutSrc -ne '' -and (Test-Path -LiteralPath $cutSrc)) {
        $cuts = @(Get-Content -LiteralPath $cutSrc | Where-Object { $_.Trim() -ne '' } | ForEach-Object { [double]::Parse($_.Split(',')[0].Trim(), $inv) })
    }
    $snapped = 0
    for ($i = 0; $i -lt $pts.Count; $i++) {
        $p = $pts[$i]
        $near = $null
        if ($null -ne $cuts) {
            foreach ($c in $cuts) {
                if (($c -lt $lo) -or ($c -gt $hi) -or ([math]::Abs($c - $p) -gt 10.0)) { continue }
                if ($null -eq $near -or [math]::Abs($c - $p) -lt [math]::Abs($near - $p)) { $near = $c }
            }
        }
        else {
            [Console]::Error.Write(("`r  Finding scene cuts for the probes: {0}/{1}   " -f ($i + 1), $pts.Count))
            $near = Find-NearCut $ffmpeg $p $lo $hi
        }
        if ($null -ne $near) { $pts[$i] = $near + 0.02; $snapped++ }
    }
    if ($null -eq $cuts) { Say '' }
    $notes.Add(('{0} of {1} start on a scene cut' -f $snapped, $pts.Count))

    # 6. adaptive plan: make sure every denoise level that matters gets at least one probe
    $planPath = ''
    if ($PlanDir -ne '') { $planPath = Join-Path $PlanDir 'plan.csv' }
    if ($planPath -ne '' -and (Test-Path -LiteralPath $planPath)) {
        try {
            $script:planCsv = $planPath
            $rows = Read-Plan
            $share = @{}
            foreach ($r in $rows) {
                $a = [math]::Max($r.Start, $lo)
                $b = [math]::Min($r.End, $hi + $len)
                if ($b -gt $a) { $share[[int]$r.Level] = [double]$share[[int]$r.Level] + ($b - $a) }
            }
            $total = ($hi + $len) - $lo
            $covered = New-Object System.Collections.Generic.List[string]
            foreach ($lvl in @($share.Keys | Sort-Object)) {
                if ($share[$lvl] -lt [math]::Max(60.0, 0.02 * $total)) { continue }
                $have = $false
                foreach ($p in $pts) { if ([int](Get-RowAt $rows ($p + $len / 2)).Level -eq $lvl) { $have = $true; break } }
                if (-not $have) {
                    $bestRow = $null
                    $bestLen = 0.0
                    foreach ($r in $rows) {
                        if ([int]$r.Level -ne $lvl) { continue }
                        $a = [math]::Max($r.Start, $lo)
                        $b = [math]::Min($r.End, $hi + $len)
                        if (($b - $a) -gt $bestLen) { $bestLen = $b - $a; $bestRow = $r }
                    }
                    if ($null -ne $bestRow) {
                        $a = [math]::Max($bestRow.Start, $lo)
                        $cand = $a + 0.02
                        if ($bestLen -lt $len) { $cand = [math]::Max($lo, $a + $bestLen / 2 - $len / 2) }
                        if ($cand -gt $hi) { $cand = $hi }
                        # replace the nearest probe whose level already has two or more probes, else add one
                        $counts = @{}
                        foreach ($p in $pts) { $l = [int](Get-RowAt $rows ($p + $len / 2)).Level; $counts[$l] = [int]$counts[$l] + 1 }
                        $idx = -1
                        $bd = [double]::MaxValue
                        for ($k = 0; $k -lt $pts.Count; $k++) {
                            $l = [int](Get-RowAt $rows ($pts[$k] + $len / 2)).Level
                            if ([int]$counts[$l] -ge 2) {
                                $d = [math]::Abs($pts[$k] - $cand)
                                if ($d -lt $bd) { $bd = $d; $idx = $k }
                            }
                        }
                        if ($idx -ge 0) { $pts[$idx] = $cand } else { $pts.Add($cand) }
                    }
                }
                $covered.Add([string]$lvl)
            }
            if ($covered.Count -gt 0) { $notes.Add('denoise levels covered: ' + ($covered -join ',')) }
        }
        catch { $notes.Add('plan coverage skipped') }
    }

    # 7. sort, drop overlaps, write
    $final = New-Object System.Collections.Generic.List[double]
    foreach ($p in @($pts | Sort-Object)) {
        if ($final.Count -eq 0 -or ($p - $final[$final.Count - 1]) -ge ($len + 3.0)) { $final.Add($p) }
    }
    $fr = Get-FpsPair $Fps
    $lines = @($final | ForEach-Object { (Fmt3 $_) + ' ' + [string][long][math]::Round($_ * $fr[0] / $fr[1]) })
    # 1.1.1: with a plan and the table folder, each probe's denoise level, grain ISO and table go on its line
    # ["time frame level iso table"], so the engine needs no lookup per probe
    if ($planPath -ne '' -and $TableDir -ne '' -and (Test-Path -LiteralPath $planPath)) {
        try {
            $script:planCsv = $planPath
            $prow = Read-Plan
            $withInfo = New-Object System.Collections.Generic.List[string]
            for ($k = 0; $k -lt $final.Count; $k++) {
                $r = Get-RowAt $prow ($final[$k] + $len / 2)
                $giso = Get-GrainIso ([int]$r.Iso)
                $withInfo.Add($lines[$k] + ' ' + $r.Level + ' ' + $giso + ' ' + (Resolve-Table $giso).Path)
            }
            $lines = $withInfo.ToArray()
        }
        catch { }
    }
    [System.IO.File]::WriteAllLines($OutFile, [string[]]$lines)
    $cr = $dur
    if ($credAt -gt 0) { $cr = $credAt }
    Write-Output ('INFO|{0}|{1}|{2}|{3}' -f (Fmt3 $lo), (Fmt3 $hi), (Fmt3 $cr), (Clean-Text ($notes -join '; ')))
}

# ---------------------------------------------------------------------------------------------
# watch   (background: CPU enforcer + progress in the window title, ends when the flag file goes away)
# ---------------------------------------------------------------------------------------------
$powerSource = @'
using System;
using System.Runtime.InteropServices;
public static class Win32Power
{
    [StructLayout(LayoutKind.Sequential)]
    public struct PROCESS_POWER_THROTTLING_STATE
    {
        public uint Version;
        public uint ControlMask;
        public uint StateMask;
    }
    private const int ProcessPowerThrottling = 4;
    private const uint CURRENT_VERSION = 1;
    private const uint EXECUTION_SPEED = 1;
    private const uint PROCESS_SET_INFORMATION = 0x0200;
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetProcessInformation(IntPtr hProc, int infoClass, ref PROCESS_POWER_THROTTLING_STATE info, uint size);

    // Opts the process out of EcoQoS: Windows may no longer push it to efficiency cores or lower clocks
    public static bool StripEcoQoS(int pid)
    {
        IntPtr h = OpenProcess(PROCESS_SET_INFORMATION, false, pid);
        if (h == IntPtr.Zero) { return false; }
        try
        {
            PROCESS_POWER_THROTTLING_STATE s = new PROCESS_POWER_THROTTLING_STATE();
            s.Version = CURRENT_VERSION;
            s.ControlMask = EXECUTION_SPEED;
            s.StateMask = 0;
            return SetProcessInformation(h, ProcessPowerThrottling, ref s, (uint)Marshal.SizeOf(s));
        }
        finally { CloseHandle(h); }
    }
}
'@

function Invoke-Watch {
    if ($FlagFile -eq '') { throw '-FlagFile is required.' }
    $parentPid = 0
    try { $parentPid = [int](Get-CimInstance Win32_Process -Filter "ProcessId=$PID").ParentProcessId } catch { }

    $stripEco = ($CpuMode -eq 'max') -or ($CpuMode -eq 'normal')
    if ($stripEco) { Add-CachedType 'Win32Power' $powerSource }
    $prio = $null
    if ($CpuMode -eq 'max') { $prio = [System.Diagnostics.ProcessPriorityClass]::AboveNormal }
    elseif ($CpuMode -eq 'low') { $prio = [System.Diagnostics.ProcessPriorityClass]::BelowNormal }
    # All logical processors, worked out for this PC [the old enforcer had 24 cores hard-coded]
    $mask = [long]0
    $n = [Environment]::ProcessorCount
    if ($CpuMode -eq 'max' -and $n -lt 63) { $mask = ([long]1 -shl $n) - 1 }

    $enc = [System.Text.Encoding]::Default
    try { $enc = [System.Text.Encoding]::GetEncoding([Console]::OutputEncoding.CodePage) } catch { }
    $warned = $false

    # 1.1 load meter: CPU and GPU use, written next to watch.txt for the window [load.txt]
    $loadFile = ''
    if ($InfoFile -ne '') { $loadFile = Join-Path (Split-Path -Parent $InfoFile) 'load.txt' }
    $cpuCtr = $null
    foreach ($cc in @(@('Processor Information', '% Processor Utility'), @('Processor', '% Processor Time'))) {
        try { $cpuCtr = New-Object System.Diagnostics.PerformanceCounter($cc[0], $cc[1], '_Total'); [void]$cpuCtr.NextValue(); break }
        catch { $cpuCtr = $null }
    }
    $gpuCat = $null
    try { $gpuCat = New-Object System.Diagnostics.PerformanceCounterCategory('GPU Engine'); [void]$gpuCat.GetInstanceNames() } catch { $gpuCat = $null }
    $gpuCtrs = @{}
    # rc7: free memory, for Auto encodes side by side
    $ramCtr = $null
    try { $ramCtr = New-Object System.Diagnostics.PerformanceCounter('Memory', 'Available MBytes'); [void]$ramCtr.NextValue() } catch { $ramCtr = $null }
    $etaName = ''
    $etaT0 = Get-Date
    $etaO0 = 0.0

    while (Test-Path -LiteralPath $FlagFile) {
        if ($parentPid -gt 0 -and -not (Get-Process -Id $parentPid -ErrorAction SilentlyContinue)) { break }

        if ($CpuMode -ne 'off') {
            # 1.1: vspipe too - it runs the GPU denoise and feeds the encoder, so it must not be put on
            # the slow cores by Windows' efficiency mode while the encoder waits for its frames
            foreach ($p in @(Get-Process -Name 'ffmpeg', 'SvtAv1EncApp', 'vspipe' -ErrorAction SilentlyContinue)) {
                try {
                    # the crop scan starts and ends short ffmpeg runs all the time: skip ones that are already gone
                    if ($p.HasExited) { continue }
                    if ($stripEco) { [void][Win32Power]::StripEcoQoS($p.Id) }
                    if ($null -ne $prio -and $p.PriorityClass -ne $prio) { $p.PriorityClass = $prio }
                    if ($mask -ne 0 -and $null -ne $p.ProcessorAffinity -and $p.ProcessorAffinity.ToInt64() -ne $mask) { $p.ProcessorAffinity = [IntPtr]$mask }
                }
                catch {
                    if ($p.HasExited) { continue }
                    if (-not $warned) { Say ('[CPU] Could not tune ' + $p.ProcessName + ': ' + $_.Exception.Message); $warned = $true }
                }
            }
        }

        try {
            if (($ProgressFile -ne '') -and ($InfoFile -ne '') -and (Test-Path -LiteralPath $ProgressFile) -and (Test-Path -LiteralPath $InfoFile)) {
                $info = ([System.IO.File]::ReadAllText($InfoFile, $enc)).Trim().Split('|')
                $tail = Read-Tail $ProgressFile
                $ms = [regex]::Matches($tail, 'out_time_us=(\d+)')
                $ended = ($tail -match 'progress=end\s*$')
                if ($info.Count -ge 3 -and $ms.Count -gt 0 -and -not $ended) {
                    $name = $info[1]
                    $durS = To-Num $info[2]
                    $o = [double]$ms[$ms.Count - 1].Groups[1].Value / 1000000.0
                    if ($durS -gt 0) {
                        $pct = [math]::Min(99.9, 100.0 * $o / $durS)
                        if ($name -ne $etaName) { $etaName = $name; $etaT0 = Get-Date; $etaO0 = $o }
                        $eta = ''
                        $el = ((Get-Date) - $etaT0).TotalSeconds
                        if ($el -gt 20 -and $o -gt $etaO0) { $eta = ' | ETA ' + (Format-HM (($durS - $o) / (($o - $etaO0) / $el))) }
                        $Host.UI.RawUI.WindowTitle = ('{0}%{1} | [{2}] {3} | AV1 encoder' -f $pct.ToString('0.0', $inv), $eta, $info[0], $name)
                    }
                }
            }
        }
        catch { }

        if ($loadFile -ne '') {
            try {
                $cpu = -1
                if ($null -ne $cpuCtr) { $cpu = [math]::Min(100, [math]::Round($cpuCtr.NextValue())) }
                $gpu = -1.0
                $eng = ''
                if ($null -ne $gpuCat) {
                    # Task Manager's GPU % is the busiest engine; each engine is shared by all processes
                    $seen = @{}
                    $sums = @{}
                    foreach ($nm in $gpuCat.GetInstanceNames()) {
                        if ($nm -notmatch 'engtype_') { continue }
                        $seen[$nm] = $true
                        if (-not $gpuCtrs.ContainsKey($nm)) {
                            try { $c = New-Object System.Diagnostics.PerformanceCounter('GPU Engine', 'Utilization Percentage', $nm); [void]$c.NextValue(); $gpuCtrs[$nm] = $c } catch { }
                            continue
                        }
                        $key = $nm -replace '^pid_\d+_', ''
                        $sums[$key] = [double]$sums[$key] + [double]$gpuCtrs[$nm].NextValue()
                    }
                    foreach ($k in @($gpuCtrs.Keys)) { if (-not $seen.ContainsKey($k)) { try { $gpuCtrs[$k].Dispose() } catch { }; $gpuCtrs.Remove($k) } }
                    foreach ($k in $sums.Keys) { if ($sums[$k] -gt $gpu) { $gpu = $sums[$k]; $eng = ($k -replace '^.*engtype_', '') } }
                    if ($gpu -gt 100) { $gpu = 100 }
                }
                $ram = -1
                if ($null -ne $ramCtr) { try { $ram = [math]::Round($ramCtr.NextValue()) } catch { $ram = -1 } }
                else { try { $ram = [math]::Round([double](Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).FreePhysicalMemory / 1024.0) } catch { $ram = -1 } }
                [System.IO.File]::WriteAllText($loadFile, ('cpu=' + $cpu + "`r`ngpu=" + [math]::Round($gpu) + "`r`ngpu_engine=" + $eng + "`r`nram=" + $ram + "`r`n"))
            }
            catch { }
        }

        Start-Sleep -Seconds 3
    }
}

# ---------------------------------------------------------------------------------------------
# notify
# ---------------------------------------------------------------------------------------------
function Invoke-Notify {
    $shown = $false
    try {
        $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        $null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
        $t = [System.Security.SecurityElement]::Escape($Title)
        $b = [System.Security.SecurityElement]::Escape($Text)
        $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $xml.LoadXml("<toast><visual><binding template=`"ToastGeneric`"><text>$t</text><text>$b</text></binding></visual></toast>")
        $toast = [Windows.UI.Notifications.ToastNotification]::new($xml)
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe').Show($toast)
        $shown = $true
    }
    catch { }
    if (-not $shown) {
        try {
            Add-Type -AssemblyName System.Windows.Forms, System.Drawing
            $ni = New-Object System.Windows.Forms.NotifyIcon
            $ni.Icon = [System.Drawing.SystemIcons]::Information
            $ni.BalloonTipTitle = $Title
            $ni.BalloonTipText = $Text
            $ni.Visible = $true
            $ni.ShowBalloonTip(8000)
            Start-Sleep -Seconds 8
            $ni.Dispose()
        }
        catch { }
    }
    try { [Console]::Beep(880, 250); [Console]::Beep(1175, 350) } catch { }
}

# ---------------------------------------------------------------------------------------------
# Shared small things for v5: frame rate, config, profiles
# ---------------------------------------------------------------------------------------------
# "24000/1001" -> @(24000, 1001)
function Get-FpsPair([string]$f) {
    $n = 24000.0
    $d = 1001.0
    if ($f -match '^\s*([0-9.]+)\s*/\s*([0-9.]+)\s*$') {
        $n = [double]::Parse($Matches[1], $inv)
        $d = [double]::Parse($Matches[2], $inv)
    }
    elseif ($f -match '^\s*([0-9.]+)\s*$') {
        $n = [double]::Parse($Matches[1], $inv)
        $d = 1.0
    }
    if ($n -le 0 -or $d -le 0) { $n = 24000.0; $d = 1001.0 }
    return @($n, $d)
}

function Read-KeyValueFile([string]$path) {
    $h = [ordered]@{}
    if (-not (Test-Path -LiteralPath $path)) { return $h }
    foreach ($ln in [System.IO.File]::ReadAllLines($path)) {
        $t = $ln.Trim()
        if ($t -eq '' -or $t.StartsWith('#')) { continue }
        $k = $t.IndexOf('=')
        if ($k -lt 1) { continue }
        $h[$t.Substring(0, $k).Trim()] = $t.Substring($k + 1).Trim()
    }
    return $h
}

# 1.2.0: the settings that are a choice from a list, defined once: the allowed values in the order the window
# lists them, and the default. The window, its settings checks, the app defaults and the engine all read this.
$Choices = [ordered]@{
    crop           = @{ Values = @('auto', 'off'); Default = 'auto' }
    audio_format   = @{ Values = @('opus', 'copy'); Default = 'opus' }
    audio_channels = @{ Values = @('auto', 'keep', 'stereo'); Default = 'auto' }
    audio_norm     = @{ Values = @('1', '0'); Default = '1' }
    audio_loudness = @{ Values = @('-16', '-18', '-20'); Default = '-18' }
    audio_dialogue = @{ Values = @('0', '2', '4'); Default = '2' }
    audio_second   = @{ Values = @('off', 'same', 'copy'); Default = 'off' }
    out_exists     = @{ Values = @('number', 'skip', 'replace'); Default = 'number' }
}
$DefaultOutName = '{name}_AV1_{res}_{grain}'
# 1.2.0: per-scene CRF [a profile setting] and parallel encodes [an app setting, it depends on the PC]
$Choices['scene_crf'] = @{ Values = @('off', 'smaller', 'balanced', 'better'); Default = 'off' }
$Choices['parallel'] = @{ Values = @('auto', '1', '2', '3', '4', '6', '8'); Default = 'auto' }
# rc7: decode the source on the GPU. rc8: per codec from Settings > Test GPU decode: auto = where the GPU is
# fast enough and saves CPU; on = wherever it works; off = the CPU always
$Choices['hw_decode'] = @{ Values = @('auto', 'on', 'off'); Default = 'auto' }
# 1.2.0: the denoisers. rc7: av-denoise [rc6] is gone; a profile that still says avd gets KNLMeansCL
$Choices['denoiser'] = @{ Values = @('knlm', 'none'); Default = 'knlm' }
# rc7: colour grain from the film's measured colour grain [auto], or brightness grain only [off]
$Choices['grain_color'] = @{ Values = @('auto', 'off'); Default = 'auto' }
# rc10: image subtitles [PGS]: read to text [SRT] instead of them, next to them, or kept as they are
$Choices['sub_ocr'] = @{ Values = @('replace', 'both', 'off'); Default = 'replace' }
# 1.2.1-rc6: OCR reads compared with a reference SRT are kept [the OCR history], and the fixes learned from
# them are used [1 = on]
$Choices['ocr_learn'] = @{ Values = @('0', '1'); Default = '0' }
$Choices['ocr_fixes'] = @{ Values = @('0', '1'); Default = '0' }
# rc10: the OCR uses the word base built from SRT files [1 = on]
$Choices['ocr_words'] = @{ Values = @('0', '1'); Default = '0' }
# rc13: the accents read from the picture [Romanian: a comma under t and s, a breve or circumflex over a, i]
$Choices['ocr_ink'] = @{ Values = @('1', '0'); Default = '1' }
# rc6: the OCR history lives next to the app, a folder for each language [ocr_learn\rum, ocr_learn\eng]; the
# language codes that mean the same language share one
function Get-OcrDbLang([string]$lang) {
    $l = ([string]$lang).Trim().ToLowerInvariant()
    $same = @{ ron = 'rum'; ro = 'rum'; en = 'eng'; fra = 'fre'; fr = 'fre'; deu = 'ger'; de = 'ger'; nld = 'dut'; ces = 'cze'; slk = 'slo'; zho = 'chi'; sqi = 'alb'; ell = 'gre'; isl = 'ice'; mkd = 'mac'; fas = 'per'; it = 'ita'; es = 'spa'; pl = 'pol'; hu = 'hun'; pt = 'por' }
    if ($same.ContainsKey($l)) { $l = $same[$l] }
    if ($l -notmatch '^[a-z]{2,8}$') { $l = 'und' }
    return $l
}
function Get-OcrDbDir([string]$lang) { return (Join-Path (Join-Path $AppRoot 'ocr_learn') (Get-OcrDbLang $lang)) }

# ---- 1.2.1-rc10: the word base of a language, built from ordinary SRT files [ocr_learn\<language>] ----
#   words.tsv   every word and how often it was written [small letters, accents as written]
#   pairs.tsv   every two words that stood next to each other and how often
#   sources.tsv the files it was built from [one line each, so a file is not counted twice]
# The OCR uses it to put back accents [the form real text writes in that place: "de fa\u021B\u0103", "cu tine",
# "\u00EEi \u021Bine", "\u00EEn cas\u0103"]: a word is only changed into another form of itself that differs in its accents,
# when the words around it clearly ask for that form, or when its own form never turns up in real text and one
# other form clearly leads.
$WordBaseSource = @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;

public static class RazWordBase
{
    static Dictionary<string, int> uni = new Dictionary<string, int>(StringComparer.Ordinal);
    static Dictionary<string, int> bi = new Dictionary<string, int>(StringComparer.Ordinal);
    static Dictionary<string, List<string>> byKey = new Dictionary<string, List<string>>(StringComparer.Ordinal);
    static readonly Regex Tok = new Regex(@"\p{L}+");
    static readonly Regex Tag = new Regex(@"<[^>]*>|\{[^}]*\}");
    static readonly Regex Stop = new Regex(@"[\.!\?\u2026;:]");
    static readonly UTF8Encoding Enc = new UTF8Encoding(false);
    public static string Dir = "";
    public static long Total = 0;
    public static int Words { get { return uni.Count; } }
    public static int Pairs { get { return bi.Count; } }

    // a word without its accents and case: the key its other forms share
    public static string Key(string w)
    {
        string d = w.ToLowerInvariant().Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(d.Length);
        foreach (char c in d) if (CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark) sb.Append(c);
        return sb.ToString();
    }

    public static int Load(string dir)
    {
        uni.Clear(); bi.Clear(); byKey.Clear(); Dir = dir; Total = 0;
        string fw = Path.Combine(dir, "words.tsv"), fp = Path.Combine(dir, "pairs.tsv");
        if (File.Exists(fw)) foreach (string ln in File.ReadLines(fw, Enc)) { int t = ln.IndexOf('\t'); int n; if (t > 0 && int.TryParse(ln.Substring(t + 1), out n)) { uni[ln.Substring(0, t)] = n; Total += n; } }
        if (File.Exists(fp)) foreach (string ln in File.ReadLines(fp, Enc)) { int t = ln.LastIndexOf('\t'); int n; if (t > 0 && int.TryParse(ln.Substring(t + 1), out n)) bi[ln.Substring(0, t)] = n; }
        foreach (var kv in uni)
        {
            if (kv.Value < 2) continue;
            string k = Key(kv.Key);
            List<string> l;
            if (!byKey.TryGetValue(k, out l)) { l = new List<string>(); byKey[k] = l; }
            l.Add(kv.Key);
        }
        return uni.Count;
    }

    public static int Uni(string w) { int n; return (w != null && uni.TryGetValue(w.ToLowerInvariant(), out n)) ? n : 0; }
    public static int Bi(string a, string b) { int n; return (a != null && b != null && bi.TryGetValue(a.ToLowerInvariant() + " " + b.ToLowerInvariant(), out n)) ? n : 0; }

    // the lines of an SRT with the numbers, times and tags taken out; one block for each subtitle
    static List<string> Blocks(string text)
    {
        var res = new List<string>();
        var cur = new StringBuilder();
        foreach (string raw in text.Replace("\r", "").Split('\n'))
        {
            string ln = raw.Trim();
            if (ln.Length == 0) { if (cur.Length > 0) { res.Add(cur.ToString()); cur.Length = 0; } continue; }
            if (ln.Contains("-->")) continue;
            bool num = true; foreach (char c in ln) if (!char.IsDigit(c)) { num = false; break; }
            if (num) continue;
            cur.Append(Tag.Replace(ln, " ")).Append('\n');
        }
        if (cur.Length > 0) res.Add(cur.ToString());
        return res;
    }

    // how the text looks: words, words with the given letters [the language's accents], words that look like
    // an OCR misread [a word starting with l and a consonant: "lntr\u0103"; a small l between capitals: "SlM"]
    public static long[] Measure(string text, string accents)
    {
        long n = 0, acc = 0, ocr = 0;
        foreach (string b in Blocks(text))
            foreach (Match m in Tok.Matches(b))
            {
                string w = m.Value; n++;
                if (accents.Length > 0 && w.IndexOfAny(accents.ToCharArray()) >= 0) acc++;
                if (Regex.IsMatch(w, "^l[bcdfghjkmnpqrstvwxz]") || Regex.IsMatch(w, "\\p{Lu}l\\p{Lu}")) ocr++;
            }
        return new long[] { n, acc, ocr };
    }

    // adds a text to the loaded base [Load first]; Save writes it
    public static long AddText(string text)
    {
        long n = 0;
        foreach (string b in Blocks(text))
        {
            var ms = Tok.Matches(b);
            string prev = null; int prevEnd = 0;
            foreach (Match m in ms)
            {
                string w = m.Value.ToLowerInvariant();
                int c; uni.TryGetValue(w, out c); uni[w] = c + 1; n++; Total++;
                if (prev != null && !Stop.IsMatch(b.Substring(prevEnd, m.Index - prevEnd)))
                {
                    string k = prev + " " + w; int d; bi.TryGetValue(k, out d); bi[k] = d + 1;
                }
                prev = w; prevEnd = m.Index + m.Length;
            }
        }
        return n;
    }

    public static void Save()
    {
        Directory.CreateDirectory(Dir);
        using (var sw = new StreamWriter(Path.Combine(Dir, "words.tsv"), false, Enc)) foreach (var kv in uni) { sw.Write(kv.Key); sw.Write('\t'); sw.Write(kv.Value.ToString(CultureInfo.InvariantCulture)); sw.Write('\n'); }
        using (var sw = new StreamWriter(Path.Combine(Dir, "pairs.tsv"), false, Enc)) foreach (var kv in bi) { sw.Write(kv.Key); sw.Write('\t'); sw.Write(kv.Value.ToString(CultureInfo.InvariantCulture)); sw.Write('\n'); }
    }

    static string CaseLike(string w, string f)
    {
        if (w.Length > 1 && w.ToUpperInvariant() == w && w.ToLowerInvariant() != w) return f.ToUpperInvariant();
        if (char.IsUpper(w[0])) return char.ToUpperInvariant(f[0]) + f.Substring(1);
        return f;
    }

    // rc12: f only adds accents to w [the OCR loses accents, it does not make them up: "p\u0103sa" stays, it
    // never becomes "pas\u0103"; "viat\u0103" may become "via\u021B\u0103", not "via\u021Ba"]
    static bool OnlyAdds(string w, string f)
    {
        if (w.Length != f.Length) return false;
        for (int i = 0; i < w.Length; i++) if (w[i] != f[i] && Key(w[i].ToString()) != w[i].ToString()) return false;
        return true;
    }
    // rc12: only the last letter differs ["clipa" / "clip\u0103", "ca" / "c\u0103"]: in Romanian that is mostly the
    // article [the moment / a moment], which the word after it decides
    static bool LastOnly(string a, string b)
    {
        return a.Length == b.Length && a.Length >= 2 && a[a.Length - 1] != b[b.Length - 1] && string.CompareOrdinal(a, 0, b, 0, a.Length - 1) == 0;
    }

    // rc14: "-am" and "-\u0103m" are two tenses of a verb ["\u00EEncercam" I was trying, "\u00EEncerc\u0103m" we try;
    // "l\u0103sam" / "l\u0103s\u0103m"]: both real, so the one read stays
    static bool PastForm(string w, string f)
    {
        return w.Length >= 4 && w.EndsWith("am", StringComparison.Ordinal) && f.EndsWith("\u0103m", StringComparison.Ordinal);
    }

    // the form of a word that real text writes in this place [see above]
    public static string Pick(string prev, string w, string next)
    {
        if (w.Length < 2) return w;
        string lw = w.ToLowerInvariant();
        List<string> forms;
        if (!byKey.TryGetValue(Key(lw), out forms)) return w;
        string pl = prev == null ? null : prev.ToLowerInvariant();
        int sw = Bi(prev, lw) + Bi(lw, next);
        string best = lw; int sb = sw;
        foreach (string f in forms)
        {
            if (f == lw || !OnlyAdds(lw, f) || PastForm(lw, f)) continue;
            bool ending = LastOnly(lw, f);
            // rc12: another ending only when the next word itself asks for it ["clipa asta", "cu siguran\u021Ba
            // armelor", "Pentru ca Julia s\u0103"], and never after "ar", "a\u0219", "a" [the verb's own form: "ar exista"]
            if (ending && next != null && Bi(f, next) <= Bi(lw, next)) continue;
            if (ending && (pl == "ar" || pl == "a\u0219" || pl == "a")) continue;
            // rc12: "s\u0103" always has a word after it ["\u00EEn\u021Belepciunea sa," stays]
            if (f == "s\u0103" && next == null) continue;
            int s = Bi(prev, f) + Bi(f, next); if (s > sb) { sb = s; best = f; }
        }
        // the words around it must clearly ask for the other form
        if (best != lw && !(sb >= 3 && sb >= 4 * sw)) best = lw;
        if (best == lw && Uni(lw) == 0)
        {
            // never written this way in real text: the most common other form, when it clearly leads
            // [rc12: with the same last letter: the ending stays as read]
            string b1 = null; int n1 = 0, n2 = 0;
            char lc = lw[lw.Length - 1];
            foreach (string f in forms)
            {
                if (f == lw || f[f.Length - 1] != lc || !OnlyAdds(lw, f) || PastForm(lw, f)) continue;
                int c = Uni(f); if (c > n1) { n2 = n1; n1 = c; b1 = f; } else if (c > n2) n2 = c;
            }
            if (b1 != null && n1 >= 5 && n1 >= 3 * n2) best = b1;
        }
        if (best == lw) return w;
        return CaseLike(w, best);
    }

    static bool Joined(string gap)
    {
        foreach (char c in gap) if (!char.IsWhiteSpace(c) && c != '-') return false;
        return true;
    }

    // every word of a text checked against its neighbours [not across the end of a sentence]
    public static string Restore(string text)
    {
        if (byKey.Count == 0 || string.IsNullOrEmpty(text)) return text;
        var ms = Tok.Matches(text);
        if (ms.Count == 0) return text;
        var sb = new StringBuilder(text.Length + 8);
        int last = 0;
        for (int i = 0; i < ms.Count; i++)
        {
            Match m = ms[i];
            string prev = null, next = null;
            // [rc12: a neighbour only across spaces and a hyphen; a comma, a quote or a dash in between parts them]
            if (i > 0) { int a = ms[i - 1].Index + ms[i - 1].Length; if (Joined(text.Substring(a, m.Index - a))) prev = ms[i - 1].Value; }
            if (i + 1 < ms.Count) { int a = m.Index + m.Length; if (Joined(text.Substring(a, ms[i + 1].Index - a))) next = ms[i + 1].Value; }
            sb.Append(text, last, m.Index - last);
            sb.Append(Pick(prev, m.Value, next));
            last = m.Index + m.Length;
        }
        sb.Append(text, last, text.Length - last);
        return sb.ToString();
    }
}
'@
# 1.2.0: the denoise and grain settings, in the order the window lists them
$Choices['scene_kf'] = @{ Values = @('0', '1'); Default = '0' }
$Choices['knlm_protect'] = @{ Values = @('1', '0'); Default = '1' }
$Choices['knlm_skin'] = @{ Values = @('1', '0'); Default = '1' }
$Choices['knlm_lowlight'] = @{ Values = @('1', '0'); Default = '1' }
$Choices['knlm_remove'] = @{ Values = @('60', '70', '80', '90', '95', '100'); Default = '80' }
$Choices['knlm_adapt'] = @{ Values = @('0', '5', '10'); Default = '10' }
$Choices['knlm_d'] = @{ Values = @('0', '1', '2', '3'); Default = '1' }
$Choices['knlm_a'] = @{ Values = @('1', '2', '3', '4'); Default = '2' }
$Choices['grain_shape'] = @{ Values = @('auto', 'fine', 'medium', 'coarse'); Default = 'auto' }

# 1.2.0: the list settings a queue item carries one to one: its property, the profile key [the same name in
# $Choices] and the job file sets PF_<key>. Profile reading and saving, the settings check, a new item's
# defaults, the saved queue and the job file all go through this list, so a new setting of this kind is one
# line here, one in $Choices and its control in the window.
$ItemChoices = @(
    @{ Prop = 'SceneKf'; Key = 'scene_kf' }
    @{ Prop = 'SceneCrf'; Key = 'scene_crf' }
    @{ Prop = 'GrainColor'; Key = 'grain_color' }
    @{ Prop = 'SubOcr'; Key = 'sub_ocr' }
    @{ Prop = 'OcrLearn'; Key = 'ocr_learn' }
    @{ Prop = 'OcrFixes'; Key = 'ocr_fixes' }
    @{ Prop = 'OcrWords'; Key = 'ocr_words' }
    @{ Prop = 'OcrInk'; Key = 'ocr_ink' }
    @{ Prop = 'KnlmProtect'; Key = 'knlm_protect' }
    @{ Prop = 'KnlmRemove'; Key = 'knlm_remove' }
    @{ Prop = 'KnlmAdapt'; Key = 'knlm_adapt' }
    @{ Prop = 'KnlmSkin'; Key = 'knlm_skin' }
    @{ Prop = 'KnlmLowLight'; Key = 'knlm_lowlight' }
    @{ Prop = 'GrainShape'; Key = 'grain_shape' }
    @{ Prop = 'KnlmD'; Key = 'knlm_d' }
    @{ Prop = 'KnlmA'; Key = 'knlm_a' }
)

# How many chunk encodes run side by side. Auto: one SVT-AV1 at preset 4-6 does not keep a big CPU busy,
# so 8 threads get 2, 16 get 3, 24 get 4, more get 6; CPU mode low keeps one fewer.
function Get-ParallelWorkers([string]$setting, [string]$cpuMode) {
    $s = Get-Choice 'parallel' $setting
    $t = [Environment]::ProcessorCount
    if ($s -eq 'auto') {
        $w = 6
        if ($t -le 24) { $w = 4 }
        if ($t -le 16) { $w = 3 }
        if ($t -le 8) { $w = 2 }
        if ($t -le 4) { $w = 1 }
        if ($cpuMode -eq 'low') { $w = [math]::Max(1, $w - 1) }
        return $w
    }
    return [int]$s
}

# A value of a list setting, or its default when the value is not one of the allowed ones
function Get-Choice([string]$key, $value) {
    $c = $Choices[$key]
    $v = ([string]$value).Trim()
    # 1.2.0: the list's own spelling ["Fine" in a hand-edited profile is "fine"]
    foreach ($x in $c.Values) { if ($x -eq $v) { return $x } }
    return $c.Default
}

$ConfigDefaults = [ordered]@{
    SVT_EXE         = 'C:\GrainTables\SvtAv1EncApp.exe'
    DIR_TABLES      = 'C:\GrainTables'
    VSPIPE          = 'vspipe'
    KNLM_DEVICE     = '0'
    PREF_LANG       = 'eng'
    AUTO_WAIT       = '60'
    DEFAULT_PROFILE = 'RAZ Triangle'
    UPDATE_LAST_CHECK = ''
    SETUP_SHOWN     = ''
    FFMPEG_BUILD    = ''
    VS_VERSION      = ''
    SVT_BUILT       = ''
    QUALITY         = '1'
    GUI_CONSOLE     = '0'
    UI_SCALE        = 'auto'
    UI_LAYOUT       = ''
    UI_SIMPLE       = '0'
    FIRST_CHOICE    = ''
    UI_COLS         = ''
    DEF_AUDIO_FORMAT   = $Choices.audio_format.Default
    DEF_AUDIO_CHANNELS = $Choices.audio_channels.Default
    DEF_AUDIO_NORM     = $Choices.audio_norm.Default
    DEF_AUDIO_LOUDNESS = $Choices.audio_loudness.Default
    LOUD_DEFAULT_V     = '2'
    DEF_AUDIO_DIALOGUE = $Choices.audio_dialogue.Default
    DEF_CROP           = $Choices.crop.Default
    DEF_OUT_DIR        = ''
    DEF_OUT_NAME       = $DefaultOutName
    DEF_OUT_EXISTS     = $Choices.out_exists.Default
    ENC_PARALLEL       = 'auto'
    HW_DECODE          = 'auto'
    HW_DECODE_TEST     = ''
    UI_LANG            = 'en'
}

# Every profile key with the value used when a profile leaves it out [these equal the v4.3 behaviour]
$ProfileDefaults = [ordered]@{
    name              = 'Unnamed'
    description       = ''
    preset            = '5'
    preset_4k         = ''
    crf               = '30'
    crf_tv            = '26'
    mode              = '2'
    grain             = '3'
    grain_strength    = '100'
    denoiser          = 'knlm'
    knlm_h            = 'auto'
    knlm_chroma       = '1.4'
    knlm_scale        = '1.0'
    luma_bias         = '0'
    enable_qm         = '0'
    qm_min            = '8'
    sharpness         = '0'
    vb_strength       = '2'
    audio_51_kbps     = '256'
    subs              = '0'
    encoder           = 'mainline'
    stock             = '0'
    crop              = ''
    keyint            = ''
    svt_params        = ''
    resize            = ''
    tune              = ''
    vboost            = ''
    film_grain        = ''
    grain_iso         = ''
    audio_format      = ''
    audio_channels    = ''
    audio_kbps        = ''
    audio_norm        = ''
    audio_loudness    = ''
    audio_dialogue    = ''
    audio_second      = ''
    out_dir           = ''
    out_name          = ''
    out_exists        = ''
}
# 1.2.0: the list settings' defaults come from $Choices, so they are written once
foreach ($ic in $ItemChoices) { $ProfileDefaults[$ic.Key] = $Choices[$ic.Key].Default }

# v1: the encoders the app can build and use. Mainline lives in bin [as before], forks in their own folders.
$EncoderDefs = [ordered]@{
    mainline  = @{ Id = 'mainline'; Name = 'SVT-AV1'; Short = 'SVT-AV1'; Repo = 'AOMediaCodec/SVT-AV1'; TagRx = '^v(\d+\.\d+\.\d+)$'; Dir = 'bin'; Bk = 'svt'; Cfg = 'SVT_BUILT'
        About = 'The official encoder from the Alliance for Open Media.' }
    essential = @{ Id = 'essential'; Name = 'SVT-AV1-Essential'; Short = 'Essential'; Repo = 'nekotrix/SVT-AV1-Essential'; TagRx = '^v(\d+\.\d+\.\d+)-Essential$'; Dir = 'bin\essential'; Bk = 'svt-essential'; Cfg = 'ESSENTIAL_BUILT'
        About = 'Fork by nekotrix with sensible defaults and quality-of-life options [--speed, --quality]. Its defaults are slower than mainline.' }
    hdr       = @{ Id = 'hdr'; Name = 'SVT-AV1-HDR'; Short = 'HDR'; Repo = 'juliobbv-p/svt-av1-hdr'; TagRx = '^v(\d+\.\d+\.\d+)$'; Dir = 'bin\hdr'; Bk = 'svt-hdr'; Cfg = 'HDR_BUILT'
        About = 'Fork by juliobbv, the continuation of SVT-AV1-PSY: perceptual tuning for HDR and SDR, strong on film grain [--tune grain].' }
}

function Get-EncoderDef([string]$id) {
    if ($id -ne '' -and $EncoderDefs.Contains($id)) { return $EncoderDefs[$id] }
    return $EncoderDefs['mainline']
}

function Get-Config([string]$dir) {
    $c = [ordered]@{}
    foreach ($k in $ConfigDefaults.Keys) { $c[$k] = $ConfigDefaults[$k] }
    $f = Read-KeyValueFile (Join-Path $dir 'av1_config.ini')
    foreach ($k in $f.Keys) { $c[$k] = $f[$k] }
    # 1.1.1-rc7: the loudness default moved from -16 to -18 LUFS. A config saved before that still holds
    # the old default [nobody picked it], so it moves too; a -16 picked after rc7 is kept.
    if (-not $f.Contains('LOUD_DEFAULT_V') -and [string]$c['DEF_AUDIO_LOUDNESS'] -eq '-16') { $c['DEF_AUDIO_LOUDNESS'] = '-18' }
    return $c
}

# What the portable pack folders next to the program contain. Anything found here is used first.
function Get-Bundle([string]$dir) {
    $b = New-Object PSObject -Property @{ Bin = (Join-Path $dir 'bin'); Tables = (Join-Path $dir 'tables'); Vs = (Join-Path $dir 'vs'); Ffmpeg = ''; Ffprobe = ''; Svt = ''; TableCount = 0; Vspipe = '' }
    foreach ($t in @('ffmpeg', 'ffprobe')) {
        $p = Join-Path $b.Bin ($t + '.exe')
        if (Test-Path -LiteralPath $p) { if ($t -eq 'ffmpeg') { $b.Ffmpeg = $p } else { $b.Ffprobe = $p } }
    }
    $svt = Join-Path $b.Bin 'SvtAv1EncApp.exe'
    if (Test-Path -LiteralPath $svt) { $b.Svt = $svt }
    if (Test-Path -LiteralPath $b.Tables) { $b.TableCount = @(Get-ChildItem -LiteralPath $b.Tables -Recurse -Filter '*.tbl' -ErrorAction SilentlyContinue).Count }
    foreach ($v in @('vspipe.bat', 'vspipe.exe')) {
        $p = Join-Path $b.Vs $v
        if (Test-Path -LiteralPath $p) { $b.Vspipe = $p }
    }
    return $b
}

# The values actually used: the config, with the portable pack folders taking over where they have files
function Get-EffectiveConfig([string]$dir) {
    $c = Get-Config $dir
    $b = Get-Bundle $dir
    if ($b.Ffmpeg -ne '' -and ($env:PATH -notlike ($b.Bin + ';*'))) { $env:PATH = $b.Bin + ';' + $env:PATH }
    if ($b.Svt -ne '') { $c['SVT_EXE'] = $b.Svt }
    if ($b.TableCount -gt 0) { $c['DIR_TABLES'] = $b.Tables }
    if ($b.Vspipe -ne '') { $c['VSPIPE'] = $b.Vspipe }
    return $c
}

function Save-Config([string]$dir, $c) {
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# RazAV1 settings. The window writes this file; the engine reads it.')
    foreach ($k in $c.Keys) { $lines.Add(('{0}={1}' -f $k, $c[$k])) }
    [System.IO.File]::WriteAllLines((Join-Path $dir 'av1_config.ini'), $lines.ToArray())
}

function Get-Profiles([string]$dir) {
    $list = New-Object System.Collections.ArrayList
    $pdir = Join-Path $dir 'profiles'
    if (Test-Path -LiteralPath $pdir) {
        foreach ($f in @(Get-ChildItem -LiteralPath $pdir -Filter '*.profile' | Sort-Object Name)) {
            $p = [ordered]@{}
            foreach ($k in $ProfileDefaults.Keys) { $p[$k] = $ProfileDefaults[$k] }
            $p['name'] = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
            $kv = Read-KeyValueFile $f.FullName
            foreach ($k in $kv.Keys) { $p[$k] = $kv[$k] }
            [void]$list.Add($p)
        }
    }
    if ($list.Count -eq 0) {
        $p = [ordered]@{}
        foreach ($k in $ProfileDefaults.Keys) { $p[$k] = $ProfileDefaults[$k] }
        $p['name'] = 'Built-in defaults'
        [void]$list.Add($p)
    }
    return , $list
}

# ---------------------------------------------------------------------------------------------
# estimate   (prints GB|time text|method)
# Size: each probe's bitrate counts for the share of the film its denoise level covers in the plan,
#       end credits count at a quarter rate. Time: probe speed, corrected for the start-up cost of
#       short clips that the full encode only pays once.
# ---------------------------------------------------------------------------------------------
function Invoke-Estimate {
    $pctSaved = '-'
    $fr = Get-FpsPair $Fps
    $fpsV = $fr[0] / $fr[1]
    $dur = $Duration
    $cr = $CreditsAt
    if ($cr -le 0 -or $cr -gt $dur) { $cr = $dur }

    $pts = @()
    if ($PointsFile -ne '' -and (Test-Path -LiteralPath $PointsFile)) {
        $pts = @(Get-Content -LiteralPath $PointsFile | Where-Object { $_.Trim() -ne '' } | ForEach-Object { [double]::Parse(($_.Trim() -split '\s+')[0], $inv) })
    }
    $probes = New-Object System.Collections.ArrayList
    foreach ($f in @(Get-ChildItem -LiteralPath $ProbeDir -Filter 'p_*.ivf' -ErrorAction SilentlyContinue)) {
        if ($f.Length -le 0) { continue }
        if ($f.Name -match '^p_(\d+)\.ivf$') {
            $n = [int]$Matches[1]
            $t = -1.0
            if ($n -ge 1 -and $n -le $pts.Count) { $t = $pts[$n - 1] }
            [void]$probes.Add(@($t, ($f.Length / 15.0)))
        }
    }
    $gb = 'N/A'
    $method = 'plain'
    if ($probes.Count -gt 0) {
        $all = 0.0
        foreach ($p in $probes) { $all += $p[1] }
        $mean = $all / $probes.Count
        $vid = $mean * $cr
        $planPath = ''
        if ($PlanDir -ne '') { $planPath = Join-Path $PlanDir 'plan.csv' }
        if ($planPath -ne '' -and (Test-Path -LiteralPath $planPath)) {
            try {
                $script:planCsv = $planPath
                $rows = Read-Plan
                $byLevel = @{}
                foreach ($p in $probes) {
                    if ($p[0] -lt 0) { continue }
                    $l = [int](Get-RowAt $rows ($p[0] + 7.5)).Level
                    if (-not $byLevel.ContainsKey($l)) { $byLevel[$l] = New-Object System.Collections.Generic.List[double] }
                    $byLevel[$l].Add($p[1])
                }
                $vid = 0.0
                foreach ($r in $rows) {
                    $a = [math]::Max(0.0, $r.Start)
                    $b = [math]::Min($cr, $r.End)
                    if ($b -le $a) { continue }
                    $rate = $mean
                    $l = [int]$r.Level
                    # 1.1: a level without a probe takes the nearest level that has one [not the film's mean]
                    $use = -1
                    for ($dl = 0; $dl -le $LevelMax -and $use -lt 0; $dl++) {
                        if ($byLevel.ContainsKey($l - $dl)) { $use = $l - $dl }
                        elseif ($byLevel.ContainsKey($l + $dl)) { $use = $l + $dl }
                    }
                    if ($use -ge 0) {
                        $sum = 0.0
                        foreach ($v in $byLevel[$use]) { $sum += $v }
                        $rate = $sum / $byLevel[$use].Count
                    }
                    $vid += $rate * ($b - $a)
                }
                $method = 'weighted by denoise level'
            }
            catch { $vid = $mean * $cr }
        }
        $vid += 0.25 * $mean * ($dur - $cr)
        # 1.1: what 15 s probes still miss [keyframe spacing, transitions]; two full encodes came out 11% and
        # 14% above the plain estimate, part of it from the unprobed opening that is sampled now
        $vid = $vid * 1.06
        $aud = $AudioKbps * 1000.0 / 8.0 * $dur
        $gb = [math]::Round(($vid + $aud) / 1GB, 2).ToString($inv)
        # 1.1: space saved against the source file
        if ($Source -ne '' -and (Test-Path -LiteralPath $Source)) {
            $srcBytes = [double](Get-Item -LiteralPath $Source).Length
            if ($srcBytes -gt 0) { $pctSaved = [string][math]::Round(100.0 * (1.0 - ($vid + $aud) / $srcBytes)) }
        }
    }
    $eta = 'N/A'
    if ($ProbeCs -gt 0 -and $ProbeOk -gt 0) {
        $speed = ($ProbeOk * 15.0 * $fpsV) / ($ProbeCs / 100.0) * $SpeedFactor
        $sec = ($dur * $fpsV) / $speed
        $eta = ('{0} at about {1} fps' -f (Format-HM $sec), [math]::Round($speed, 1).ToString($inv))
    }
    Write-Output ('{0}|{1}|{2}|{3}' -f $gb, $eta, $method, $pctSaved)
}

# ---------------------------------------------------------------------------------------------
# VapourSynth: KNLMeansCL denoise on the GPU
# ---------------------------------------------------------------------------------------------
function PyStr([string]$s) { return "'" + $s.Replace('\', '\\').Replace("'", "\'") + "'" }

# The part every generated script shares: source, crop, scale, 16-bit working format
$VpyHead = @'
# Generated by av1_helper.ps1 for RazAV1. Safe to delete.
import vapoursynth as vs
core = vs.core

SRC = {{SRC}}
FPS_NUM = {{FPSN}}
FPS_DEN = {{FPSD}}
CROP = {{CROP}}          # (width, height, x, y) or None
SCALE_W = {{SCALEW}}     # 0 keeps the size
TONEMAP = {{TONEMAP}}    # None, or (source transfer, peak) for HDR to SDR [Hable, as ffmpeg's tonemap filter]
DEVICE_ID = {{DEVICE}}
KNL_D = {{KNLD}}         # temporal radius [frames before and after]
KNL_A = {{KNLA}}         # search radius
HWDEC = {{HWDEC}}        # rc7: L-SMASH Works prefer_hw [0 = the CPU decodes, 3 = the GPU when it can]


def arg(name, default=None):
    v = globals().get(name, default)
    if isinstance(v, bytes):
        v = v.decode('utf-8')
    return v


def load(path):
    if hasattr(core, 'lsmas'):
        if HWDEC:
            # rc9: a source the GPU cannot decode [H.264 High 4:4:4 or lossless, 4:2:2, some old codecs] stops
            # with an error instead of falling back, so the CPU takes it then
            try:
                return core.lsmas.LWLibavSource(path, fpsnum=FPS_NUM, fpsden=FPS_DEN, prefer_hw=HWDEC)
            except vs.Error:
                import sys
                sys.stderr.write('RazAV1 warning: GPU decode is off for this source [the GPU cannot decode it, the CPU does]\n')
        return core.lsmas.LWLibavSource(path, fpsnum=FPS_NUM, fpsden=FPS_DEN)
    if hasattr(core, 'bs'):
        return core.bs.VideoSource(path, fpsnum=FPS_NUM, fpsden=FPS_DEN)
    if hasattr(core, 'ffms2'):
        return core.ffms2.Source(path, fpsnum=FPS_NUM, fpsden=FPS_DEN)
    raise vs.Error('No source plugin found. Install L-SMASH Works, BestSource or FFMS2.')


def cfr_fix(c):
    # 1.2.0: some sources [WEB-DLs] miss frames: their timestamps jump [1.5 s at 10:49 in one film], and a few
    # frames share one. Players follow the timestamps, but a clip counted frame by frame ran ahead of the sound
    # after every jump. L-SMASH Works did not fill those gaps, so they are read from its index [.lwi next to
    # the film] and filled by repeating the frame before; a frame on the same time as another is dropped. The
    # result is cached in the temp folder.
    import os
    import re
    import sys
    import hashlib
    import tempfile
    idx = SRC + '.lwi'
    try:
        st = os.stat(idx)
    except OSError:
        return c
    key = hashlib.md5(('%s|%d|%d|%d|%d|%d' % (SRC, st.st_size, int(st.st_mtime), FPS_NUM, FPS_DEN, c.num_frames)).encode('utf-8')).hexdigest()
    cache = os.path.join(tempfile.gettempdir(), 'razav1_cfr_' + key + '.txt')
    runs = None
    note = ''
    try:
        with open(cache, 'r') as fh:
            lines = fh.read().split('\n')
        note = lines[0].strip()
        runs = [tuple(int(v) for v in ln.split()) for ln in lines[1:] if ln.strip()]
    except Exception:
        runs = None
    if runs is None:
        runs = []
        try:
            with open(idx, 'rb') as fh:
                data = fh.read()
            m = re.search(rb'<ActiveVideoStreamIndex>([+-]?\d+)<', data)
            vi = int(m.group(1)) if m else -1
            tb = re.search(rb'<StreamInfo=%d,\d+>\s*Codec=\d+,TimeBase=(\d+)/(\d+)' % vi, data) if vi >= 0 else None
            pts = sorted(int(p) for p in re.findall(rb'^Index=%d,POS=\d+,PTS=(-?\d+)' % vi, data, re.M)) if tb else []
            if tb and len(pts) == c.num_frames and len(pts) > 1 and int(tb.group(2)) > 0:
                tn, td = int(tb.group(1)), int(tb.group(2))
                sec = [p * tn / float(td) for p in pts]
                dur = FPS_DEN / float(FPS_NUM)
                total = int(round((sec[-1] - sec[0]) / dur)) + 1
                src = []
                i = 0
                for k in range(total):
                    t = sec[0] + k * dur + dur * 0.5
                    while i + 1 < len(sec) and sec[i + 1] <= t:
                        i += 1
                    src.append(i)
                a = b = src[0]
                for s in src[1:]:
                    if s == b + 1:
                        b = s
                    else:
                        runs.append((a, b))
                        a = b = s
                runs.append((a, b))
                used = len(set(src))
                gaps = sum(1 for x, y in zip(sec, sec[1:]) if y - x > dur * 1.5)
                if len(runs) > 1 or total != c.num_frames:
                    note = ('RazAV1 timing: the source misses frames in %d places [its timestamps jump, %.1f s in all]; '
                            '%d frames repeated and %d dropped so the picture stays with the sound [%d frames, was %d]'
                            % (gaps, (total - used) * dur, total - used, c.num_frames - used, total, c.num_frames))
        except Exception as ex:
            sys.stderr.write('RazAV1 warning: frame timing check is off [%s]\n' % re.sub(r'[^A-Za-z0-9 .,:_=-]', ' ', str(ex))[:120])
            return c
        try:
            tmp = cache + '.%d' % os.getpid()
            with open(tmp, 'w') as fh:
                fh.write(note + '\n' + ''.join('%d %d\n' % r for r in runs))
            os.replace(tmp, cache)
        except Exception:
            pass
    if len(runs) <= 1 and (not runs or (runs[0][0] == 0 and runs[0][1] == c.num_frames - 1)):
        return c
    if note:
        sys.stderr.write(note + '\n')
    pieces = [c[a:b + 1] for a, b in runs]
    return pieces[0] if len(pieces) == 1 else core.std.Splice(pieces)


clip = load(SRC)
if hasattr(core, 'lsmas'):
    clip = cfr_fix(clip)
if CROP:
    w, h, x, y = CROP
    clip = core.std.Crop(clip, left=x, right=clip.width - x - w, top=y, bottom=clip.height - y - h)
if TONEMAP:
    # rc9: the HDR to SDR workflow. Linear light at 100 nits = 1.0 in BT.709 primaries, then ffmpeg's Hable
    # curve on the brightest of R, G and B [desat 0], one factor for all three, then BT.709 limited range.
    trc, peak = TONEMAP
    lin = core.resize.Bilinear(clip, format=vs.RGBS, matrix_in_s='2020ncl', range_in_s='limited', transfer_in_s=trc,
                               primaries_in_s='2020', transfer_s='linear', primaries_s='709', nominal_luminance=100)
    rgb = [core.std.ShufflePlanes(lin, i, vs.GRAY) for i in range(3)]
    hable = 'x 0.15 * 0.05 + x * 0.004 + x 0.15 * 0.5 + x * 0.06 + / 0.0666666667 -'
    hpeak = (peak * (peak * 0.15 + 0.05) + 0.004) / (peak * (peak * 0.15 + 0.5) + 0.06) - 0.0666666667
    sig = core.std.Expr(rgb, 'x y max z max 0.000001 max')
    k = core.std.Expr(sig, hable + ' {:.9f} / x /'.format(hpeak))
    rgb = core.std.ShufflePlanes([core.std.Expr([c, k], 'x y *') for c in rgb], [0, 0, 0], vs.RGB)
    clip = core.resize.Bilinear(rgb, format=vs.YUV420P16, matrix_s='709', range_s='limited', transfer_in_s='linear',
                                transfer_s='709', primaries_in_s='709', primaries_s='709')
if SCALE_W and SCALE_W != clip.width:
    nh = int(round(clip.height * SCALE_W / clip.width / 2.0)) * 2
    clip = core.resize.Lanczos(clip, width=SCALE_W, height=nh)
clip = core.resize.Point(clip, format=clip.format.replace(bits_per_sample=16, sample_type=vs.INTEGER).id)
n = clip.num_frames
'@

$VpyTemplate = $VpyHead + @'

DENOISE = {{DENOISE}}
H = [{{HLIST}}]          # KNLMeansCL strength for denoise levels 0-9 [0 = no denoise]
CHROMA_H = {{CHROMAH}}   # chroma strength = luma strength * this
STATIC_LEVEL = {{LEVEL}}
PLAN = {{PLAN}}          # plan.csv for per-scene levels, or None
PROTECT = {{PROTECT}}    # 1.1: share of the source kept on edges and texture [0 = off]
SKIN = {{SKIN}}          # 1.1: share of the source kept on skin [0 = off]
LIGHT = {{LIGHT}}        # 1.2.0: protected areas get this share of the full denoise mixed with the source
LOWLIGHT = {{LOWLIGHT}}  # 1.1.1: share of the source kept in dim areas, luma and colour [0 = off]


def detail_mask(dn):
    # 1.1 detail protection: edges and texture are found on the denoised picture [grain is gone there, so it
    # does not count as texture], widened and softened; up to PROTECT of the source is kept there
    y = core.std.ShufflePlanes(dn, 0, vs.GRAY)
    e = core.std.Sobel(y)
    e = core.std.Expr(e, 'x 1200 - 65535 5000 / * 0 max %d min' % int(65535 * PROTECT))
    e = core.std.Maximum(e)
    return core.std.BoxBlur(e, hradius=2, vradius=2)


def skin_mask(src):
    # 1.1 skin protection: skin tones sit in one corner of the colour plane [the classic Cb 77-127 and
    # Cr 133-173 box, for every skin colour], away from the darkest and brightest areas; the mask is
    # scaled to the picture and softened, and there up to SKIN of the source is kept
    u = core.std.ShufflePlanes(src, 1, vs.GRAY)
    v = core.std.ShufflePlanes(src, 2, vs.GRAY)
    s = core.std.Expr([u, v], 'x 19789 >= x 32639 <= and y 34181 >= y 44461 <= and and %d 0 ?' % int(65535 * SKIN))
    if s.width != src.width or s.height != src.height:
        s = core.resize.Bilinear(s, width=src.width, height=src.height)
    yl = core.std.ShufflePlanes(src, 0, vs.GRAY)
    # 1.1.1: dim faces count too [the floor was 10280, about 12% above black; now 5600, about 3%]
    s = core.std.Expr([s, yl], 'y 5600 >= y 60395 <= and x 0 ?')
    return core.std.BoxBlur(s, hradius=3, vradius=3)


def dim_mask(src):
    # 1.1.1 low-light protection: dim areas [about 2% to 32% above black, full from about 9% to 19%] keep up
    # to LOWLIGHT of the source. It goes by brightness only, so faces and colours under red, blue or green
    # light are covered too, where the skin mask cannot see them. Nothing is brightened.
    y = core.std.ShufflePlanes(src, 0, vs.GRAY)
    y = core.std.BoxBlur(y, hradius=2, vradius=2)
    d = core.std.Expr(y, 'x 5200 - 3800 / 22000 x - 7000 / min 0 max 1 min %d *' % int(65535 * LOWLIGHT))
    return core.std.BoxBlur(d, hradius=3, vradius=3)


_WARNED = set()


def warn(what, ex):
    # rc3: a protection that cannot be built is reported [vs_error.txt and the log], not skipped quietly
    if what in _WARNED:
        return
    _WARNED.add(what)
    import re
    import sys
    msg = re.sub(r'[^A-Za-z0-9 .,:_=-]', ' ', str(ex))[:160]
    sys.stderr.write('RazAV1 warning: %s is off [%s]\n' % (what, msg))


def protect(src, dn, dm=None, sk=None):
    if PROTECT <= 0 and sk is None and dm is None:
        return dn
    m = None
    if PROTECT > 0:
        try:
            m = detail_mask(dn)
        except Exception as ex:
            warn('detail protection', ex)
            m = None
    if sk is not None:
        m = sk if m is None else core.std.Expr([m, sk], 'x y max')
    if dm is not None:
        m = dm if m is None else core.std.Expr([m, dm], 'x y max')
    if m is None:
        return dn
    try:
        return core.std.MaskedMerge(dn, src, m, planes=[0])
    except Exception as ex:
        warn('all protection', ex)
        return dn


def knl(c, level):
    level = max(0, min(len(H) - 1, level))
    h = H[level]
    if h <= 0:
        return c
    dm = None
    if LOWLIGHT > 0:
        try:
            dm = dim_mask(c)
        except Exception as ex:
            warn('low-light protection', ex)
            dm = None
    sk = None
    if SKIN > 0:
        try:
            sk = skin_mask(c)
        except Exception as ex:
            warn('skin protection', ex)
            sk = None
    d = core.knlm.KNLMeansCL(c, d=KNL_D, a=KNL_A, s=4, h=h, channels='Y', device_type='gpu', device_id=DEVICE_ID)
    # rc8: what the protections bring back is a lighter denoise of the source, not the source itself, so
    # edges, skin and dim areas keep their detail without keeping all of their grain
    # 1.2.0: a mix of the source and the full denoise, not a second KNLMeansCL [about 40% less GPU work]
    lt = c
    if LIGHT > 0 and (PROTECT > 0 or sk is not None or dm is not None):
        try:
            lt = core.std.Merge(c, d, weight=[LIGHT, 0])
        except Exception as ex:
            warn('lighter denoise in protected areas', ex)
            lt = c
    d = protect(lt, d, dm, sk)
    if CHROMA_H > 0:
        dc = core.knlm.KNLMeansCL(d, d=KNL_D, a=KNL_A, s=4, h=h * CHROMA_H, channels='UV', device_type='gpu', device_id=DEVICE_ID)
        if dm is not None:
            # 1.1.1: in dim areas the colour is the scene [coloured light], so the strong chroma pass is
            # softened there the same way [d still holds the source's colour planes]
            try:
                dc = core.std.MaskedMerge(dc, d, dm, planes=[1, 2], first_plane=True)
            except Exception as ex:
                warn('low-light colour protection', ex)
        if sk is not None:
            # 1.1.1-rc7: skin keeps part of its own colour too. The chroma pass evened out the small
            # redness changes across faces [about 15% less colour spread], which read as lighter, more
            # even skin. On skin half again as much of the source colour is kept as of its brightness.
            try:
                skc = core.std.Expr(sk, 'x 1.5 * 58982 min')
                dc = core.std.MaskedMerge(dc, d, skc, planes=[1, 2], first_plane=True)
            except Exception as ex:
                warn('skin colour protection', ex)
        d = dc
    return d


r0 = int(arg('start', 0) or 0)
r1 = int(arg('end', n - 1) or (n - 1))

if arg('raw'):
    out = clip      # the reference for the quality score: same crop and scale, no denoise
elif not DENOISE:
    out = clip
elif PLAN is None:
    out = knl(clip, STATIC_LEVEL)
else:
    rows = []
    with open(PLAN, 'r') as fh:
        for i, line in enumerate(fh):
            p = line.strip().split(',')
            if i == 0 or len(p) < 4:
                continue
            rows.append((float(p[0]), float(p[1]), int(p[3])))
    fps = FPS_NUM / float(FPS_DEN)
    cache = {}
    pieces = []
    f0 = 0
    for k, (s, e, lvl) in enumerate(rows):
        f1 = n if k == len(rows) - 1 else min(n, int(round(e * fps)))
        if f1 <= f0:
            continue
        if f1 - 1 < r0 or f0 > r1:
            src = clip      # outside the frames being encoded [probes]: no need to denoise
        else:
            if lvl not in cache:
                cache[lvl] = knl(clip, lvl)
            src = cache[lvl]
        pieces.append(src[f0:f1])
        f0 = f1
        if f0 >= n:
            break
    if f0 < n:
        pieces.append(clip[f0:n])
    out = pieces[0] if len(pieces) == 1 else core.std.Splice(pieces)

# 1.1: ordered dither instead of error diffusion. Error diffusion is slow and runs mostly on one core per
# plane, which took CPU time from the encoder; at 16 to 10 bit the difference cannot be seen.
out = core.resize.Point(out, format=out.format.replace(bits_per_sample=10).id, dither_type='ordered')

# 1.2.0: rangefile = a list of first-last frames, one pair per line; only those frames come out, joined.
# The per-scene CRF trial uses it to encode a short sample of every chunk in one run.
rangefile = arg('rangefile')
if rangefile:
    parts = []
    with open(rangefile, 'r') as fh:
        for line in fh:
            p = line.strip().split('-')
            if len(p) == 2:
                a, b = max(0, int(p[0])), min(n - 1, int(p[1]))
                if b >= a:
                    parts.append(out[a:b + 1])
    if parts:
        out = parts[0] if len(parts) == 1 else core.std.Splice(parts)

progress = arg('progress')
if progress:
    def report(n, f):
        if n % 24 == 0:
            try:
                with open(progress, 'w') as fh:
                    fh.write('out_time_us=%d\n' % int(n * FPS_DEN * 1000000.0 / FPS_NUM))
            except Exception:
                pass
        return f
    out = core.std.ModifyFrame(out, out, report)

out.set_output()
'@

# v7 calibration: short chunks of the film, each run through KNLMeansCL at a ladder of strengths.
# Only luma comes out [10-bit grey], in the order: strength, then chunk, then frame.
$CalTemplate = $VpyHead + @'

POINTS = [{{POINTS}}]    # first frame of each chunk
LEN = {{LEN}}
SKIP = {{SKIP}}          # frames dropped at the start of each chunk [temporal filters settle first]
HGRID = [{{HGRID}}]      # 0 = no denoise [the source itself]

chunks = [clip[p:p + LEN] for p in POINTS if p >= 0 and p + LEN <= n]
allc = chunks[0] if len(chunks) == 1 else core.std.Splice(chunks)
END = LEN - KNL_D        # the last frames of a chunk would look into the next chunk, so they are left out
parts = []
for hv in HGRID:
    # one KNLMeansCL instance per strength [each one sets up OpenCL once]
    x = allc if hv <= 0 else core.knlm.KNLMeansCL(allc, d=KNL_D, a=KNL_A, s=4, h=hv, channels='Y', device_type='gpu', device_id=DEVICE_ID)
    for i in range(len(chunks)):
        parts.append(x[i * LEN + SKIP:i * LEN + END])
out = parts[0] if len(parts) == 1 else core.std.Splice(parts)
out = core.std.ShufflePlanes(out, 0, vs.GRAY)
out = core.resize.Point(out, format=vs.GRAY10, dither_type='error_diffusion')
out.set_output()
'@

# 1.1.1-rc3 grain shape: measured on the untouched source, before any denoise. Grain changes from frame to
# frame while a still picture does not, so the difference of two neighbouring frames in still, flat
# areas is grain alone, its clumps included [a denoised copy keeps the clumps and hid them from the rc2
# measurement]. Slow light changes are taken out by removing the local average. 32768 = no grain, 0 = not
# measured there. rc7: the same differences also give the grain level without any texture in it, the grain
# at each brightness and the grain in the colour planes. One GRAY16 picture: the luma difference [edges and
# motion left out], under it the brightness, under that the Cb and Cr differences side by side at half size
# [mid brightness only].
$ShapeTemplate = $VpyHead + @'

POINTS = [{{POINTS}}]
LEN = {{LEN}}

ys = core.std.ShufflePlanes(clip, 0, vs.GRAY)
ys = core.std.Crop(ys, right=ys.width % 4, bottom=ys.height % 4)
W = ys.width
HH = ys.height
cpl = []
for i in (1, 2):
    c = core.std.ShufflePlanes(clip, i, vs.GRAY)
    if W // 2 <= c.width <= W // 2 + 2 and HH // 2 <= c.height <= HH // 2 + 2:
        c = core.std.Crop(c, right=c.width - W // 2, bottom=c.height - HH // 2)
    else:
        c = core.resize.Bilinear(c, width=W // 2, height=HH // 2)
    cpl.append(c)


def pairs(pl):
    pa = []
    pb = []
    for p in POINTS:
        if p >= 0 and p + LEN <= n:
            c = pl[p:p + LEN]
            pa.append(c[1::2])
            pb.append(c[0:LEN - 1:2])
    a = pa[0] if len(pa) == 1 else core.std.Splice(pa)
    b = pb[0] if len(pb) == 1 else core.std.Splice(pb)
    return a, b


a, b = pairs(ys)
d = core.std.Expr([a, b], 'x y - 32768 +')
hp = core.std.Expr([d, core.std.BoxBlur(d, hradius=10, vradius=10)], 'x y - 32768 +')
ba = core.std.BoxBlur(a, hradius=2, vradius=2)
mo = core.std.Expr([core.std.BoxBlur(a, hradius=4, vradius=4), core.std.BoxBlur(b, hradius=4, vradius=4)], 'x y - abs')
mo = core.std.BoxBlur(mo, hradius=6, vradius=6)
e = core.std.Maximum(core.std.Sobel(ba))
yo = core.std.Expr([hp, mo, e], 'z 2500 > y 400 > or 0 x 1 max 65535 min ?')
m = core.std.Expr([mo, e, ba], 'y 2500 > x 400 > or z 6500 < or z 56000 > or 0 65535 ?')
mc = core.resize.Bilinear(m, width=W // 2, height=HH // 2)
co = []
for c in cpl:
    ca, cb = pairs(c)
    dc = core.std.Expr([ca, cb], 'x y - 32768 +')
    hc = core.std.Expr([dc, core.std.BoxBlur(dc, hradius=5, vradius=5)], 'x y - 32768 +')
    co.append(core.std.Expr([hc, mc], 'y 65000 < 0 x 1 max 65535 min ?'))
out = core.std.StackVertical([yo, ba, core.std.StackHorizontal(co)])
out.set_output()
'@

# The products are measured up to 3 rows above and 6 columns either side; the AV1 grain filter looks
# 3 pixels back [24 coefficients]
$ShapeLY = 3
$ShapeLX = 6
$ShapeLag = 3
$GrainShapes = $Choices['grain_shape'].Values

# Products of a grain made by blurring white noise [sigma in pixels]: the Medium and Coarse presets
function Get-PresetShapeStats([double]$sigma) {
    $nw = 2 * $ShapeLX + 1
    $r = New-Object double[] (($ShapeLY + 1) * $nw + 1)
    for ($dy = 0; $dy -le $ShapeLY; $dy++) {
        for ($dx = -$ShapeLX; $dx -le $ShapeLX; $dx++) {
            $r[$dy * $nw + $dx + $ShapeLX] = [math]::Exp( - (($dy * $dy) + ($dx * $dx)) / (4.0 * $sigma * $sigma))
        }
    }
    $r[$r.Length - 1] = 1
    return , $r
}

# How strongly a pixel's grain follows its right-hand neighbour [0 = single-pixel grain, near 1 = big clumps]
function Get-ShapeCorr([double[]]$r) {
    if ($null -eq $r -or $r.Count -lt (2 * $ShapeLX + 2) -or $r[$ShapeLX] -le 0) { return 0.0 }
    return [math]::Max(0.0, $r[$ShapeLX + 1] / $r[$ShapeLX])
}

# AV1 AR coefficients [integers, shift 7] and grain scale shift that make grain with these products.
# The filter is tamed until it raises the grain at most 3x; $null when no tame filter is found.
function Get-ShapeFromStats([double[]]$r) {
    Add-CachedType 'GrainNoise' $noiseSource
    $a = [GrainNoise]::SolveAr($r, $ShapeLY, $ShapeLX, $ShapeLag, 0.05)
    if ($a.Count -eq 0) { return $null }
    $q = New-Object int[] $a.Count
    $gain = 1e9
    for ($t = 0; $t -lt 12; $t++) {
        for ($i = 0; $i -lt $a.Count; $i++) { $q[$i] = [int][math]::Max(-128, [math]::Min(127, [math]::Round($a[$i] * 128.0))) }
        $qd = New-Object double[] $q.Count
        for ($i = 0; $i -lt $q.Count; $i++) { $qd[$i] = $q[$i] / 128.0 }
        $gain = [GrainNoise]::Gain($qd, $ShapeLag)
        if ($gain -le 3.0) { break }
        for ($i = 0; $i -lt $a.Count; $i++) { $a[$i] = $a[$i] * 0.85 }
    }
    if ($gain -gt 3.0) { return $null }
    # the decoder keeps its grain in a fixed range; a smaller start leaves room for the bigger clumps
    $gss = 0
    if ($gain -gt 1.4) { $gss = 1 }
    if ($gain -gt 2.8) { $gss = 2 }
    return (New-Object PSObject -Property @{ Ar = $q; Gss = $gss; Gain = $gain })
}

# The grain shape for the setting. auto = measured from the film [fine when the film has almost no grain or
# its grain is fine already]; fine = single-pixel grain [1.1 and older]; medium and coarse = set clump sizes.
# $stats = the film's measured products [empty when not measured]. Returns @{ Shape = $null or the shape;
# Text = for the log }
function Resolve-GrainShape([string]$mode, [double[]]$stats, [bool]$clean) {
    $m = ([string]$mode).Trim().ToLowerInvariant()
    if ($GrainShapes -notcontains $m) { $m = 'auto' }
    $r = $null
    $what = ''
    if ($m -eq 'medium') { $r = Get-PresetShapeStats 0.55; $what = 'medium clumps [set]' }
    elseif ($m -eq 'coarse') { $r = Get-PresetShapeStats 0.85; $what = 'coarse clumps [set]' }
    elseif ($m -eq 'auto') {
        $c = Get-ShapeCorr $stats
        if ($null -eq $stats -or $stats.Count -eq 0) { return @{ Shape = $null; Text = 'grain shape fine [not measured]' } }
        if ($clean) { return @{ Shape = $null; Text = 'grain shape fine [almost no grain to measure]' } }
        if ($c -lt 0.12) { return @{ Shape = $null; Text = ('grain shape fine, measured [neighbour correlation {0}]' -f $c.ToString('0.00', $inv)) } }
        $r = $stats
        $kind = 'slightly soft grain'
        if ($c -ge 0.3) { $kind = 'medium clumps' }
        if ($c -ge 0.6) { $kind = 'coarse clumps' }
        $what = ('measured from the film [neighbour correlation {0}, {1}]' -f $c.ToString('0.00', $inv), $kind)
    }
    else { return @{ Shape = $null; Text = 'grain shape fine [set]' } }
    $sh = Get-ShapeFromStats $r
    if ($null -eq $sh) { return @{ Shape = $null; Text = 'grain shape fine [the clump filter could not be made stable]' } }
    return @{ Shape = $sh; Text = ('grain shape ' + $what + ', grain filter x' + $sh.Gain.ToString('0.0', $inv)) }
}

# The grain table lines with the shape put in [AR lag 3, shift 7]; unchanged for fine grain
# rc8: the low-light protection keeps part of the grain in dim tones [a lighter denoise there]. The grain
# put back assumed all of the planned share was removed, so dark scenes ended up grainier than the film.
# The luma scaling points are lowered in those tones by what the protection keeps. Its mask goes by
# brightness only: about 2% to 32% above black, full from about 9% to 19% [8-bit codes 20 to 86].
# 1.2.0: $rIn, the share of the grain a scene's level leaves [plan_shares.txt]; without it, the film's share
function Get-DimCorrection([double]$rIn = -1) {
    $ll = To-Num $LowLight
    if ($ll -le 0) { return $null }
    $m = Read-NoiseModel $Model
    if ($null -eq $m) { return $null }
    $r = Get-ResidualShare $m $m.XK
    if ($rIn -ge 0) { $r = [math]::Min(1.0, $rIn) }
    # 1.2.0: the protected areas are the mix [LightMix of the full denoise], so what stays is the source
    # grain times 1 - LightMix plus what the full denoise leaves times LightMix
    $rl = [math]::Min(1.0, (1.0 - $LightMix) + $LightMix * $r)
    $base = 1.0 - $r * $r
    if ($base -le 0.02) { return $null }
    $kept = (1.0 - $ll) * $r + $ll * $rl
    $minF = [math]::Sqrt([math]::Max(0.0, 1.0 - $kept * $kept) / $base)
    if ($minF -gt 0.99) { return $null }
    return (New-Object PSObject -Property @{ R = $r; RL = $rl; LL = $ll; Base = $base; MinF = [math]::Min(1.0, $minF); KeptE = ($kept * $kept) })
}

function Get-DimFactor($dim, [double]$x) {
    $w = [math]::Min(($x - 20.2) / 14.8, (85.6 - $x) / 27.2)
    $w = $dim.LL * [math]::Max(0.0, [math]::Min(1.0, $w))
    if ($w -le 0) { return 1.0 }
    $kept = (1.0 - $w) * $dim.R + $w * $dim.RL
    return [math]::Min(1.0, [math]::Sqrt([math]::Max(0.0, 1.0 - $kept * $kept) / $dim.Base))
}

function Set-DimLines([string[]]$lines, $dim) {
    if ($null -eq $dim) { return , $lines }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($l in $lines) {
        $t = $l.Trim()
        if ($t -match '^sY') {
            $f = $t.Split([char[]]@(' ', "`t"), [StringSplitOptions]::RemoveEmptyEntries)
            for ($i = 3; $i -lt $f.Count; $i += 2) {
                $v = [int]$f[$i]
                $fx = Get-DimFactor $dim ([double][int]$f[$i - 1])
                if ($v -gt 0 -and $fx -lt 0.999) { $f[$i] = [string][math]::Max(1, [int][math]::Floor($v * $fx + 0.5)) }
            }
            $out.Add("`t" + ($f -join ' '))
        }
        else { $out.Add($l) }
    }
    return , $out.ToArray()
}

function Set-ShapeLines([string[]]$lines, $shape) {
    if ($null -eq $shape -or $null -eq $shape.Ar) { return , $lines }
    $n = $shape.Ar.Count
    # grain strength after the filter: Gain, divided by 2 per grain scale shift step
    $amt = 1.0
    $g = [double]$shape.Gain
    if ($g -gt 0) { $amt = [math]::Pow(2.0, [int]$shape.Gss) / $g }
    if ($amt -gt 1.0) { $amt = 1.0 }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($l in $lines) {
        $t = $l.Trim()
        if ($t -match '^p\s') {
            $f = $t.Split([char[]]@(' ', "`t"), [StringSplitOptions]::RemoveEmptyEntries)
            if ($f.Count -ge 4) { $f[1] = [string]$ShapeLag; $f[2] = '7'; $f[3] = [string]$shape.Gss }
            $out.Add("`t" + ($f -join ' '))
        }
        elseif ($t -match '^sY' -and $amt -lt 0.995) {
            # rc4: the clump filter raises the grain [Gain]; the scaling points are lowered by the same amount,
            # so clumped grain comes out as strong as the film's, not stronger
            $f = $t.Split([char[]]@(' ', "`t"), [StringSplitOptions]::RemoveEmptyEntries)
            for ($i = 3; $i -lt $f.Count; $i += 2) {
                $v = [int]$f[$i]
                if ($v -gt 0) { $f[$i] = [string][math]::Max(1, [int][math]::Floor($v * $amt + 0.5)) }
            }
            $out.Add("`t" + ($f -join ' '))
        }
        elseif ($t -match '^cY') { $out.Add("`tcY " + (@($shape.Ar | ForEach-Object { [string]$_ }) -join ' ')) }
        elseif ($t -match '^cCb') { $out.Add("`tcCb" + (' 0' * ($n + 1))) }
        elseif ($t -match '^cCr') { $out.Add("`tcCr" + (' 0' * ($n + 1))) }
        else { $out.Add($l) }
    }
    return , $out.ToArray()
}

# rc7: the parts of GrainNoise.GrainLook's result, or $null when nothing was read
function Split-LookStats($arr) {
    $sn = ($ShapeLY + 1) * (2 * $ShapeLX + 1) + 1
    $nb = 7
    if ($null -eq $arr -or $arr.Count -lt ($sn + 4 + 2 * $nb + 4)) { return $null }
    $shape = New-Object double[] $sn
    for ($i = 0; $i -lt $sn; $i++) { $shape[$i] = [double]$arr[$i] }
    $o = $sn
    $bands = New-Object double[] $nb
    $bn = New-Object double[] $nb
    for ($i = 0; $i -lt $nb; $i++) { $bands[$i] = [double]$arr[$o + 4 + 2 * $i]; $bn[$i] = [double]$arr[$o + 5 + 2 * $i] }
    $c = $o + 4 + 2 * $nb
    return (New-Object PSObject -Property @{ Shape = $shape; GAll = [double]$arr[$o]; NAll = [double]$arr[$o + 1]; GMid = [double]$arr[$o + 2]; NMid = [double]$arr[$o + 3]
            Bands = $bands; BandN = $bn; GU = [double]$arr[$c]; NU = [double]$arr[$c + 1]; GV = [double]$arr[$c + 2]; NV = [double]$arr[$c + 3] })
}

# rc7: the centres of GrainLook's brightness bands, in 8-bit levels [the x of the table's scaling points]
$BandCentres = @(28.0, 52.0, 80.0, 112.0, 144.0, 180.0, 220.0)

# rc7: grain by brightness and colour grain from the calibration file, for the tables. Bands = one factor per
# band against the mid tones [0 = not measured], or $null; CU and CV = colour grain against the brightness
# grain [0 = none: off in the profile, the chroma denoise is off, or the film has almost none]
function Read-GrainLook([string]$path) {
    $res = New-Object PSObject -Property @{ Bands = $null; CU = 0.0; CV = 0.0 }
    if ($path -eq '' -or -not (Test-Path -LiteralPath $path)) { return $res }
    try {
        $kv = Read-KeyValueFile $path
        $bt = @(([string]$kv['bands']).Split(','))
        if ($bt.Count -eq $BandCentres.Count) {
            $b = New-Object double[] $bt.Count
            $any = $false
            for ($i = 0; $i -lt $bt.Count; $i++) { if ($bt[$i].Trim() -ne '-' -and (To-Num $bt[$i]) -gt 0) { $b[$i] = To-Num $bt[$i]; $any = $true } }
            if ($any) { $res.Bands = $b }
        }
        $col = ([string]$GrainColor).Trim().ToLowerInvariant()
        if ($col -ne 'off' -and $ChromaH -gt 0 -and [string]$kv['clean'] -ne '1') {
            # rc9: at most 60% of the brightness grain [rc8: 90%]; colour noise shows more than brightness grain
            $u = [math]::Min(0.6, (To-Num $kv['cu'])); $v = [math]::Min(0.6, (To-Num $kv['cv']))
            if ([math]::Max($u, $v) -ge 0.12) {
                if ($u -ge 0.05) { $res.CU = $u }
                if ($v -ge 0.05) { $res.CV = $v }
            }
        }
    }
    catch { }
    return $res
}

# The values of a scaling line [sY, sCb, sCr] as x and y lists
function Get-ScalingPoints([string]$line) {
    $f = $line.Trim().Split([char[]]@(' ', "`t"), [StringSplitOptions]::RemoveEmptyEntries)
    $xs = New-Object System.Collections.Generic.List[double]
    $ys = New-Object System.Collections.Generic.List[double]
    for ($i = 3; $i -lt $f.Count; $i += 2) { $xs.Add([double][int]$f[$i - 1]); $ys.Add([double][int]$f[$i]) }
    return @(, $xs.ToArray()) + @(, $ys.ToArray())
}

function Get-Interp([double[]]$xs, [double[]]$ys, [double]$x) {
    if ($xs.Count -eq 0) { return 0.0 }
    if ($x -le $xs[0]) { return $ys[0] }
    for ($i = 1; $i -lt $xs.Count; $i++) {
        if ($x -le $xs[$i]) {
            $t = ($x - $xs[$i - 1]) / [math]::Max(1e-6, $xs[$i] - $xs[$i - 1])
            return $ys[$i - 1] + ($ys[$i] - $ys[$i - 1]) * $t
        }
    }
    return $ys[$ys.Count - 1]
}

# rc7: the luma scaling points follow the film's grain by brightness. The photon tables have their own
# curve over brightness; each band gets film / table [both against the mid tones], between 0.4x and 2x, so
# the mid tones keep the grain the plan set and shadows and highlights get the film's own balance.
function Set-BandLines([string[]]$lines, $bands) {
    if ($null -eq $bands) { return , $lines }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($l in $lines) {
        $t = $l.Trim()
        if ($t -notmatch '^sY') { $out.Add($l); continue }
        $pt = Get-ScalingPoints $t
        $px = [double[]]$pt[0]; $py = [double[]]$pt[1]
        $tab = New-Object double[] $BandCentres.Count
        $tr = 0.0
        for ($i = 0; $i -lt $BandCentres.Count; $i++) { $tab[$i] = Get-Interp $px $py $BandCentres[$i]; if ($i -ge 2 -and $i -le 4) { $tr += $tab[$i] / 3.0 } }
        if ($tr -le 0) { $out.Add($l); continue }
        $fx = New-Object System.Collections.Generic.List[double]
        $fy = New-Object System.Collections.Generic.List[double]
        for ($i = 0; $i -lt $BandCentres.Count; $i++) {
            if ($bands[$i] -le 0 -or $tab[$i] -le 0) { continue }
            $fx.Add($BandCentres[$i]); $fy.Add([math]::Min(2.0, [math]::Max(0.4, $bands[$i] / ($tab[$i] / $tr))))
        }
        if ($fx.Count -eq 0) { $out.Add($l); continue }
        $f = $t.Split([char[]]@(' ', "`t"), [StringSplitOptions]::RemoveEmptyEntries)
        for ($i = 3; $i -lt $f.Count; $i += 2) {
            $v = [int]$f[$i]
            $fac = Get-Interp $fx.ToArray() $fy.ToArray() ([double][int]$f[$i - 1])
            if ($v -gt 0) { $f[$i] = [string][math]::Max(1, [math]::Min(255, [int][math]::Floor($v * $fac + 0.5))) }
        }
        $out.Add("`t" + ($f -join ' '))
    }
    return , $out.ToArray()
}

# rc7: colour grain. AV1 draws it from its own scaling points [at most 10], here the luma points times the
# film's colour grain share, looked up by the brightness under each colour pixel [cb_mult 128, cb_luma_mult
# 192, cb_offset 256 = brightness only]. The colour grain stays uncorrelated [its AR coefficients are 0].
# Both colour planes get points [AV1 4:2:0 needs both or neither].
function Set-ChromaLines([string[]]$lines, [double]$cu, [double]$cv) {
    if ($cu -le 0 -and $cv -le 0) { return , $lines }
    $sy = @($lines | Where-Object { $_.Trim() -match '^sY' })
    if ($sy.Count -eq 0) { return , $lines }
    $pt = Get-ScalingPoints $sy[0]
    $px = [double[]]$pt[0]; $py = [double[]]$pt[1]
    if ($px.Count -lt 2) { return , $lines }
    $mk = {
        param([double]$share)
        $t = New-Object System.Text.StringBuilder
        [void]$t.Append(' 10')
        for ($i = 0; $i -lt 10; $i++) {
            $x = [int][math]::Round(255.0 * $i / 9.0)
            $y = [int][math]::Min(255, [math]::Max(0, [math]::Floor((Get-Interp $px $py $x) * $share + 0.5)))
            [void]$t.Append(' ' + $x + ' ' + $y)
        }
        return $t.ToString()
    }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($l in $lines) {
        $t = $l.Trim()
        if ($t -match '^p\s') {
            $f = $t.Split([char[]]@(' ', "`t"), [StringSplitOptions]::RemoveEmptyEntries)
            if ($f.Count -ge 13) { $f[5] = '0'; $f[7] = '128'; $f[8] = '192'; $f[9] = '256'; $f[10] = '128'; $f[11] = '192'; $f[12] = '256' }
            $out.Add("`t" + ($f -join ' '))
        }
        elseif ($t -match '^sCb') { $out.Add("`tsCb" + (& $mk $cu)) }
        elseif ($t -match '^sCr') { $out.Add("`tsCr" + (& $mk $cv)) }
        else { $out.Add($l) }
    }
    return , $out.ToArray()
}

# The shape saved in the calibration file [ar = 24 integers, gss], or $null
function Read-ShapeFile([string]$path) {
    if ($path -eq '' -or -not (Test-Path -LiteralPath $path)) { return $null }
    try {
        $kv = Read-KeyValueFile $path
        $txt = ([string]$kv['ar']).Trim()
        if ($txt -eq '') { return $null }
        $q = @($txt.Split(' ', [StringSplitOptions]::RemoveEmptyEntries) | ForEach-Object { [int]$_ })
        if ($q.Count -ne (2 * $ShapeLag * ($ShapeLag + 1))) { return $null }
        return (New-Object PSObject -Property @{ Ar = [int[]]$q; Gss = [int](To-Num $kv['gss']); Gain = $(if ((To-Num $kv['gain']) -gt 0) { To-Num $kv['gain'] } else { 1.0 }) })
    }
    catch { return $null }
}

function Get-CropPy([string]$box) {
    if ($box -match '^(\d+):(\d+):(\d+):(\d+)$') {
        $cw = [int]$Matches[1]; $ch = [int]$Matches[2]; $cx = [int]$Matches[3]; $cy = [int]$Matches[4]
        # 4:2:0 needs even crop values
        $cx = $cx - ($cx % 2); $cy = $cy - ($cy % 2); $cw = $cw - ($cw % 2); $ch = $ch - ($ch % 2)
        return ('({0}, {1}, {2}, {3})' -f $cw, $ch, $cx, $cy)
    }
    return 'None'
}

# rc9: the tonemap of workflow 4 for the VapourSynth head. The peak follows ffmpeg's tonemap filter: MaxCLL,
# else the mastering display's maximum, else 10000 nits for PQ and 1000 for HLG [100 nits = 1.0].
function Get-TonemapPy {
    if ($Tonemap -ne 1) { return 'None' }
    if ($HdrKind -ne '') { $i = New-Object PSObject -Property @{ Kind = $HdrKind; Cll = $Cll; Mdcv = $Mdcv } }
    else { $i = Get-SourceInfo $Source }
    $trc = 'st2084'
    $peak = 100.0
    if ([string]$i.Kind -eq 'HLG') { $trc = 'std-b67'; $peak = 10.0 }
    $maxCll = 0.0
    if ([string]$i.Cll -match '^(\d+)') { $maxCll = [double]$Matches[1] }
    $mdl = 0.0
    if ([string]$i.Mdcv -match 'L\(([0-9.]+),') { $mdl = To-Num $Matches[1] }
    if ($maxCll -gt 0) { $peak = $maxCll / 100.0 } elseif ($mdl -gt 0) { $peak = $mdl / 100.0 }
    $peak = [math]::Max(1.0, $peak)
    return ("('{0}', {1})" -f $trc, $peak.ToString('0.###', $inv))
}

function Fill-VpyHead([string]$t) {
    $fr = Get-FpsPair $Fps
    $t = $t.Replace('{{SRC}}', (PyStr $Source)).Replace('{{FPSN}}', ([long]$fr[0]).ToString($inv)).Replace('{{FPSD}}', ([long]$fr[1]).ToString($inv))
    $t = $t.Replace('{{CROP}}', (Get-CropPy $CropBox)).Replace('{{SCALEW}}', $ScaleW.ToString($inv)).Replace('{{DEVICE}}', $DeviceId.ToString($inv))
    $t = $t.Replace('{{TONEMAP}}', (Get-TonemapPy)).Replace('{{HWDEC}}', ([math]::Min(3, [math]::Max(0, $HwDec))).ToString($inv))
    $t = $t.Replace('{{KNLD}}', ([math]::Min(3, [math]::Max(0, $KnlD))).ToString($inv)).Replace('{{KNLA}}', ([math]::Min(4, [math]::Max(1, $KnlA))).ToString($inv))
    return $t
}

# 1.1.1 index: opens the source once through VapourSynth in the background, so L-SMASH Works writes its
# index [.lwi next to the film] while the crop scan and the plan run. index.done in -WorkDir says it is
# finished [its exit code inside]; the engine waits for it before its first VapourSynth script.
function Invoke-Index {
    if ($WorkDir -eq '') { throw '-WorkDir is required.' }
    New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
    $flag = Join-Path $WorkDir 'index.done'
    $code = 1
    try {
        $vpy = Join-Path $WorkDir 'index.vpy'
        $t = Fill-VpyHead ($VpyHead + "`nclip.set_output()`n")
        [System.IO.File]::WriteAllText($vpy, $t, (New-Object System.Text.UTF8Encoding($false)))
        $vs = Resolve-Vspipe $Vspipe
        if ($vs -ne '') { $code = (Invoke-Native $vs @('--info', $vpy)).Code }
    }
    catch { $code = 1 }
    [System.IO.File]::WriteAllText($flag, [string]$code)
}

function Invoke-Vpy {
    if ($OutFile -eq '') { throw '-OutFile is required.' }
    # 1.1: the fixed ladder of levels 0-9, times the strength from the window [1 when the plan already has it]
    $ks = [math]::Min(3.0, [math]::Max(0.3, $KnlScale))
    $hv = @((Get-LadderText $ks).Split(','))
    $plan = 'None'
    if ($PlanDir -ne '') {
        $pp = Join-Path $PlanDir 'plan.csv'
        if (Test-Path -LiteralPath $pp) { $plan = PyStr $pp }
    }
    $den = 'True'
    if ($Denoiser -ne 'knlm') { $den = 'False' }
    $lvl = [math]::Min($LevelMax, [math]::Max(0, $Level))
    $t = Fill-VpyHead $VpyTemplate
    $t = $t.Replace('{{DENOISE}}', $den)
    $t = $t.Replace('{{HLIST}}', ($hv -join ', ')).Replace('{{CHROMAH}}', $ChromaH.ToString('0.###', $inv))
    $t = $t.Replace('{{LEVEL}}', $lvl.ToString($inv)).Replace('{{PLAN}}', $plan)
    $t = $t.Replace('{{PROTECT}}', ([math]::Min(0.9, [math]::Max(0.0, (To-Num $Protect)))).ToString('0.##', $inv))
    $t = $t.Replace('{{SKIN}}', ([math]::Min(0.9, [math]::Max(0.0, (To-Num $Skin)))).ToString('0.##', $inv))
    $t = $t.Replace('{{LIGHT}}', $LightMix.ToString('0.##', $inv))
    $t = $t.Replace('{{LOWLIGHT}}', ([math]::Min(0.9, [math]::Max(0.0, (To-Num $LowLight)))).ToString('0.##', $inv))
    [System.IO.File]::WriteAllText($OutFile, $t, (New-Object System.Text.UTF8Encoding($false)))
    Write-Output 'OK'
}

$CalGrid = @(0.0, 0.15, 0.2, 0.27, 0.36, 0.48, 0.64, 0.85, 1.13, 1.5, 2.0, 2.7, 3.6, 4.8, 6.4)
$CalLen = 20
$CalSkip = 6

function Get-MeanValid([double[]]$v, [int]$from, [int]$count) {
    $sum = 0.0
    $k = 0
    for ($i = $from; $i -lt ($from + $count) -and $i -lt $v.Count; $i++) {
        if ($v[$i] -gt 0) { $sum += $v[$i]; $k++ }
    }
    if ($k -eq 0) { return -1.0 }
    return $sum / $k
}

function Solve-Strength([double[]]$grid, [double[]]$curve, [double]$target) {
    $m = $grid.Count - 1
    if ($target -ge $curve[0]) { return @(0.05, $false) }
    if ($target -ge $curve[1]) {
        $d = $curve[0] - $curve[1]
        $h = $grid[1]
        if ($d -gt 1e-9) { $h = $grid[1] * ($curve[0] - $target) / $d }
        return @([math]::Max(0.05, $h), $false)
    }
    for ($k = 1; $k -lt $m; $k++) {
        if ($curve[$k] -ge $target -and $target -ge $curve[$k + 1]) {
            $d = $curve[$k] - $curve[$k + 1]
            $f = 0.0
            if ($d -gt 1e-9) { $f = ($curve[$k] - $target) / $d }
            $lh = [math]::Log($grid[$k]) + $f * ([math]::Log($grid[$k + 1]) - [math]::Log($grid[$k]))
            return @([math]::Exp($lh), $false)
        }
    }
    return @($grid[$m], $true)
}

function Get-CalPoints([double]$dur, [double]$fpsV, [int]$count, [string]$cutsPath) {
    $cuts = @()
    if ($cutsPath -ne '' -and (Test-Path -LiteralPath $cutsPath)) {
        $cuts = @(Get-Content -LiteralPath $cutsPath | Where-Object { $_.Trim() -ne '' } | ForEach-Object { [double]::Parse($_.Split(',')[0].Trim(), $inv) } | Sort-Object)
    }
    $span = ($CalLen + 2) / $fpsV
    $frames = New-Object System.Collections.Generic.List[long]
    for ($i = 0; $i -lt $count; $i++) {
        $t = $dur * (0.10 + 0.75 * ($i + 0.5) / $count)
        # Start just after a nearby scene cut, so no chunk runs across a cut [temporal filters behave differently there]
        $best = -1.0
        for ($k = 0; $k -lt $cuts.Count; $k++) {
            $c = $cuts[$k]
            if ([math]::Abs($c - $t) -gt 20) { continue }
            $next = $dur
            if ($k + 1 -lt $cuts.Count) { $next = $cuts[$k + 1] }
            if (($next - $c) -lt ($span + 0.6)) { continue }
            if ($best -lt 0 -or [math]::Abs($c - $t) -lt [math]::Abs($best - $t)) { $best = $c }
        }
        if ($best -ge 0) { $t = $best + 0.3 }
        $frames.Add([long][math]::Round($t * $fpsV))
    }
    return , $frames
}

# 1.1: how much grain the ISO 400 table puts back at this output size, in the same 10-bit measure as the
# analysis. A short ramp [dark to bright] is encoded with the table and decoded with and without the grain.
# Cached per size and transfer in tables\photon\grain_ref.txt. Returns 0 when it cannot be measured.
# 1.1.1: with a grain shape the table is measured with that shape [clumped grain comes out stronger], and
# the cache key carries the shape.
function Get-GrainRef($shape = $null) {
    # rc9: why it was not measured, for the calibration line
    $script:GrainRefWhy = ''
    $script:GrainNote = ''
    if ($SvtExe -eq '' -or -not (Test-Path -LiteralPath $SvtExe)) { $script:GrainRefWhy = 'SVT-AV1 not found'; return 0.0 }
    $tf = [math]::Max(0, [math]::Min(2, $Hdr))
    $pdir = Join-Path $TableDir 'photon'
    $refFile = Join-Path $pdir 'grain_ref.txt'
    $rk = ('{0}x{1}-tf{2}' -f $OutW, $OutH, $tf)
    if ($null -ne $shape -and $null -ne $shape.Ar) { $rk += ('-ar{0}g{1}' -f (@($shape.Ar | ForEach-Object { [string]$_ }) -join '.'), $shape.Gss) }
    $kv = Read-KeyValueFile $refFile
    if ($kv.Contains($rk) -and (To-Num $kv[$rk]) -gt 0) { return (To-Num $kv[$rk]) }
    # 1.1.1-rc6: SVT-AV1 reads its command line in the old Windows code page, so every path it gets
    # must be plain ASCII [a user name like Stefan with a comma-below s would break TEMP].
    $troot = $env:TEMP
    if ($troot -match '[\u0080-\uffff]') { $troot = Join-Path $env:PUBLIC 'RazAV1_work' }
    $tmp = Join-Path $troot ('razav1_grainref_' + $PID)
    try {
        New-Item -ItemType Directory -Force -Path $tmp | Out-Null
        $tbl = (Resolve-Table 400).Path
        if ($tbl -match '[\u0080-\uffff]') {
            $tcopy = Join-Path $tmp 'ref.tbl'
            Copy-Item -LiteralPath $tbl -Destination $tcopy -Force
            $tbl = $tcopy
        }
        $plainTbl = $tbl
        if ($null -ne $shape -and $null -ne $shape.Ar) {
            $shaped = Join-Path $tmp 'shaped.tbl'
            $tl = @('filmgrn1', 'E 0 9223372036854775807 1 7391 1') + @(Set-ShapeLines (Get-TableParams $tbl) $shape)
            [System.IO.File]::WriteAllText($shaped, (($tl -join "`n") + "`n"))
            $tbl = $shaped
        }
        $ff = (Get-Command ffmpeg -ErrorAction Stop).Source
        $ivf = Join-Path $tmp 'ref.ivf'
        # 1.2.0: even sizes [4:2:0 needs them; an odd crop made the test clip fail]
        $tw = [math]::Max(64, 2 * [math]::Floor($OutW / 2)); $th = [math]::Max(64, 2 * [math]::Floor($OutH / 2))
        $gen = ('"{0}" -hide_banner -nostdin -v error -f lavfi -i "nullsrc=s={1}x{2}:r=24,format=yuv420p10le,geq=lum=96+X*800/W:cb=512:cr=512" -frames:v 48 -pix_fmt yuv420p10le -strict -1 -f yuv4mpegpipe -' -f $ff, $tw, $th)
        # 1.2.0: tried in steps. When the encode with the film's grain shape makes no file, the plain table is
        # measured instead and scaled the way the shaped table is built [the scaling points are lowered by
        # 2^gss / gain, so the shaped grain is the plain grain x min(1, gain / 2^gss)]; the last step uses the
        # fewest options. The reason kept is SVT-AV1's error, not its banner.
        $tries = @(
            @{ Tbl = $tbl; Opt = '--preset 10 --crf 20 --keyint 48'; Scale = 1.0 },
            @{ Tbl = $plainTbl; Opt = '--preset 10 --crf 20 --keyint 48'; Scale = -1.0 },
            @{ Tbl = $plainTbl; Opt = '--preset 8 --crf 20'; Scale = -1.0 }
        )
        $scale = 1.0
        $errs = @()
        $ok = $false
        foreach ($tr in $tries) {
            # without a shape the second step is the first one again
            if ($tr.Scale -lt 0 -and [string]$tr.Tbl -eq [string]$tbl -and $errs.Count -eq 1) { continue }
            Remove-Item -LiteralPath $ivf -Force -ErrorAction SilentlyContinue
            $enc = ('"{0}" -i stdin {1} --film-grain 1 --film-grain-denoise 0 --fgs-table "{2}" -b "{3}"' -f $SvtExe, $tr.Opt, $tr.Tbl, $ivf)
            $er = Invoke-CmdPipe ($gen + ' | ' + $enc) $tmp
            if ((Test-Path -LiteralPath $ivf) -and (Get-Item -LiteralPath $ivf).Length -ge 1024) {
                $ok = $true
                if ($tr.Scale -lt 0 -and $null -ne $shape -and $null -ne $shape.Ar -and [double]$shape.Gain -gt 0) { $scale = [math]::Min(1.0, [double]$shape.Gain / [math]::Pow(2.0, [int]$shape.Gss)) }
                if ($errs.Count -gt 0) { $script:GrainNote = ('measured with ' + $(if ([string]$tr.Tbl -eq [string]$plainTbl -and [string]$plainTbl -ne [string]$tbl) { 'the plain table' } else { 'fewer options' }) + ' after: ' + $errs[0]) }
                # 1.2.1-rc19: the table SVT-AV1 turned down is kept next to the plan [grain_ref_rejected.tbl], so
                # it can be looked at; the measure from the plain table is scaled the same way, so nothing is lost
                if ($errs.Count -gt 0 -and [string]$tbl -ne [string]$plainTbl -and (Test-Path -LiteralPath $tbl)) {
                    try { Copy-Item -LiteralPath $tbl -Destination (Join-Path $WorkDir 'grain_ref_rejected.tbl') -Force; $script:GrainNote += ' [the table is kept as grain_ref_rejected.tbl]' } catch { }
                }
                break
            }
            $errs += (Get-ToolError ([string]$er))
        }
        if (-not $ok) {
            $script:GrainRefWhy = 'the test encode with the table made no file: ' + $errs[0]
            if ($script:GrainRefWhy.Length -gt 400) { $script:GrainRefWhy = $script:GrainRefWhy.Substring(0, 400) }
            return 0.0
        }
        [GrainNoise]::Dual = $false
        $dec = '-hide_banner -nostdin -v error -c:v libdav1d {0}-i "' + $ivf + '" -pix_fmt gray10le -strict -1 -f yuv4mpegpipe -'
        $with = [GrainNoise]::MeasureFrames($ff, ($dec -f ''))
        $without = [GrainNoise]::MeasureFrames($ff, ($dec -f '-export_side_data film_grain '))
        $mg = Get-MeanValid ([double[]]$with) 4 ([math]::Max(0, $with.Count - 4))
        $m0 = Get-MeanValid ([double[]]$without) 4 ([math]::Max(0, $without.Count - 4))
        if ($mg -le 0) { $script:GrainRefWhy = 'the decoded test clip could not be measured [ffmpeg without libdav1d?]'; return 0.0 }
        if ($m0 -lt 0) { $m0 = 0.0 }
        $c = [math]::Sqrt([math]::Max(0.0, $mg * $mg - $m0 * $m0)) * $scale
        if ($c -le 0.05) { $script:GrainRefWhy = ('the table put back almost no grain [{0} with, {1} without]' -f $mg.ToString('0.00', $inv), $m0.ToString('0.00', $inv)); return 0.0 }
        New-Item -ItemType Directory -Force -Path $pdir | Out-Null
        [System.IO.File]::AppendAllText($refFile, ($rk + '=' + $c.ToString('0.0000', $inv) + "`r`n"))
        return $c
    }
    catch { $script:GrainRefWhy = $_.Exception.Message; return 0.0 }
    finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

# ---------------------------------------------------------------------------------------------
# calibrate  (1.1)   prints OK|text   or   FAIL|reason
# Measures the film's grain: chunks of the film go through KNLMeansCL at a ladder of strengths, and the
# grain left at each strength gives the curve the plan uses to set every scene's strength [RemoveShare of
# the grain energy removed] and how much grain to put back. Cached in the plan folder as knlm_calibration.txt.
# ---------------------------------------------------------------------------------------------
function Invoke-Calibrate {
    if (($Source -eq '') -or (-not (Test-Path -LiteralPath $Source))) { throw 'Source file not found.' }
    if ($Duration -lt 120) { throw 'The film is too short to measure.' }
    if ($WorkDir -eq '') { throw '-WorkDir is required.' }
    New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
    Add-CachedType 'GrainNoise' $noiseSource
    $cache = Join-Path $WorkDir 'knlm_calibration.txt'
    # cal5 [1.1.1]: the measurement also holds the grain's shape; cal6 [rc3]: the shape is measured on the source;
    # cal8 [1.2.0-rc7]: texture check, strength trend over the chunks, grain by brightness and colour grain
    # [cal9, 1.2.1-rc19: the texture check's limit follows the grain, and floor0 is kept]
    $key = ('cal9|d={0}|a={1}|crop={2}|scalew={3}|pre={4}|size={5}|share={6}' -f $KnlD, $KnlA, $CropBox, $ScaleW, $PreFilter, (Get-Item -LiteralPath $Source).Length, $RemoveShare)
    if (Test-Path -LiteralPath $cache) {
        $kv = Read-KeyValueFile $cache
        if ([string]$kv['key'] -eq $key -and (To-Num $kv['k']) -gt 0) {
            # the shape setting can change without measuring again: the shape and the table measurement follow it
            $st = [double[]]@(([string]$kv['shapestats']).Split(',', [StringSplitOptions]::RemoveEmptyEntries) | ForEach-Object { To-Num $_ })
            $rs = Resolve-GrainShape $GrainShape $st ([string]$kv['clean'] -eq '1')
            $c400 = Get-GrainRef $rs.Shape
            if ($c400 -le 0) { $c400 = 2.0 }
            $kv['c400'] = $c400.ToString('0.0000', $inv)
            $kv['ar'] = ''; $kv['gss'] = '0'
            if ($null -ne $rs.Shape) { $kv['ar'] = (@($rs.Shape.Ar | ForEach-Object { [string]$_ }) -join ' '); $kv['gss'] = [string]$rs.Shape.Gss }
            $kv['shape'] = $rs.Text
            $kv['gain'] = '1'
            if ($null -ne $rs.Shape) { $kv['gain'] = $rs.Shape.Gain.ToString('0.####', $inv) }
            [System.IO.File]::WriteAllLines($cache, [string[]]@($kv.Keys | ForEach-Object { $_ + '=' + $kv[$_] }))
            Write-Output ('OK|reused the grain measurement of this film: {0}; {1}' -f $kv['info'], $rs.Text)
            return
        }
    }
    $exe = Resolve-Vspipe $Vspipe
    if ($exe -eq '') { throw 'vspipe was not found.' }
    $fr = Get-FpsPair $Fps
    $fpsV = $fr[0] / $fr[1]
    $cutsPath = Join-Path $WorkDir 'cuts.txt'
    if ($PlanDir -ne '') { $cutsPath = Join-Path $PlanDir 'cuts.txt' }
    $pts = Get-CalPoints $Duration $fpsV ([math]::Max(3, [math]::Min(12, $Points))) $cutsPath
    $sw = [System.Diagnostics.Stopwatch]::StartNew()

    # 1. KNLMeansCL ladder on the GPU [one vspipe run]
    Say ('  Measuring the grain: {0} KNLMeansCL strengths on {1} chunks of the film [the first run also indexes the source]...' -f ($CalGrid.Count - 1), $pts.Count)
    $vpyPath = Join-Path $WorkDir 'calibrate.vpy'
    $gridText = (@($CalGrid | ForEach-Object { $_.ToString('0.###', $inv) }) -join ', ')
    $t = Fill-VpyHead $CalTemplate
    $t = $t.Replace('{{POINTS}}', (($pts | ForEach-Object { $_.ToString($inv) }) -join ', ')).Replace('{{LEN}}', [string]$CalLen).Replace('{{SKIP}}', [string]$CalSkip).Replace('{{HGRID}}', $gridText)
    [System.IO.File]::WriteAllText($vpyPath, $t, (New-Object System.Text.UTF8Encoding($false)))
    [GrainNoise]::Dual = $false
    $vals = [GrainNoise]::MeasureFrames($exe, ('-c y4m "' + $vpyPath + '" -'))
    $dClamp = [math]::Min(3, [math]::Max(0, $KnlD))
    $per = ($CalLen - $dClamp) - $CalSkip
    $nv = $vals.Count
    if ($nv -eq 0 -or ($nv % ($CalGrid.Count * $per)) -ne 0) {
        throw ('vspipe gave {0} frames for the grain measurement. {1}' -f $nv, (Clean-Text ([GrainNoise]::LastMessage)))
    }
    $all = [double[]]$vals
    $chunks = [int]($nv / ($CalGrid.Count * $per))
    $curve = New-Object double[] $CalGrid.Count
    for ($gi = 0; $gi -lt $CalGrid.Count; $gi++) {
        $curve[$gi] = Get-MeanValid $all ($gi * $chunks * $per) ($chunks * $per)
        if ($curve[$gi] -le 0) { throw 'The chunks are too flat or dark to measure.' }
        # the curve can only go down as the strength goes up; this irons out measuring noise
        if ($gi -gt 0 -and $curve[$gi] -gt $curve[$gi - 1]) { $curve[$gi] = $curve[$gi - 1] }
    }

    # 2. rc7: the grain alone, from frame differences of the untouched source in still, flat areas: its shape
    #    [how it clumps], its level without any texture in it, its level at each brightness and in the colour
    #    planes. One vspipe run on the same chunks.
    $look = $null
    try {
        $sv = Join-Path $WorkDir 'grainshape.vpy'
        $t2 = Fill-VpyHead $ShapeTemplate
        $t2 = $t2.Replace('{{POINTS}}', (($pts | ForEach-Object { $_.ToString($inv) }) -join ', ')).Replace('{{LEN}}', [string]$CalLen)
        [System.IO.File]::WriteAllText($sv, $t2, (New-Object System.Text.UTF8Encoding($false)))
        $look = Split-LookStats ([GrainNoise]::GrainLook($exe, ('-c y4m "' + $sv + '" -'), $ShapeLY, $ShapeLX))
        if ($null -eq $look) { Say ('  [NOTE] The grain could not be measured from frame differences, so its shape stays fine and the texture check is skipped. ' + (Clean-Text ([GrainNoise]::LastMessage))) }
    }
    catch { $look = $null }

    # 3. what the strongest setting leaves is picture, not grain [the floor]; the rest of the measure is grain.
    #    rc7 texture check: strong denoising also smooths fine texture [fabric, foliage], which then counted as
    #    grain. The frame differences have no texture in them, so when they find a different grain level the
    #    split between grain and picture follows them [within 0.5x to 1.4x, rc9].
    $floor = $curve[$CalGrid.Count - 1]
    $floor0 = $floor
    $src = $curve[0]
    $grainLadder = [math]::Sqrt([math]::Max(0.0, $src * $src - $floor * $floor))
    $grain = $grainLadder
    $q = 1.0
    $texText = ''
    if ($null -ne $look -and $look.GAll -gt 0 -and $look.NAll -ge 30000 -and $grainLadder -ge 0.15) {
        $gT = $look.GAll / [math]::Sqrt(2.0) / 64.0
        $qRaw = $gT / $grainLadder
        # rc9: down to 0.5x [rc7: 0.65x]; a clean digital film full of texture [Tears of Steel: 0.36] needs it
        # 1.2.1-rc19: the more grain the ladder finds, the less the check may take off: 0.5x up to a ladder grain
        # of 1.5, 0.75x from 2.5. An AVC Blu-ray carries part of the grain from frame to frame, so the frame
        # differences see less of it [Home Alone 2: 1.48 against a ladder grain of 3.75]
        $minQ = 0.5 + 0.25 * [math]::Min(1.0, [math]::Max(0.0, $grainLadder - 1.5))
        $q = [math]::Min(1.4, [math]::Max($minQ, $qRaw))
        if ([math]::Abs($q - 1.0) -lt 0.05) { $q = 1.0 }
        $grain = [math]::Min($src * 0.98, $grainLadder * $q)
        $floor = [math]::Sqrt([math]::Max(0.0, $src * $src - $grain * $grain))
        $texText = ('texture check: {0} from frame differences against {1} from the strength ladder' -f $gT.ToString('0.00', $inv), $grainLadder.ToString('0.00', $inv))
        if ($q -lt 1.0) { $texText += (', so part of what looked like grain is texture and is kept [grain x{0}]' -f $q.ToString('0.00', $inv)) }
        elseif ($q -gt 1.0) { $texText += (', so the strongest setting left grain behind [grain x{0}]' -f $q.ToString('0.00', $inv)) }
        else { $texText += ', they agree' }
    }
    $clean = ($grain -lt 0.15)
    $g = [math]::Max(0.15, $grain)
    $left = [math]::Sqrt(1.0 - $RemoveShare)
    $target = [math]::Sqrt($floor * $floor + $left * $left * $g * $g)
    $sol = Solve-Strength $CalGrid $curve $target
    $k = [double]$sol[0] / $g
    $pairs = New-Object System.Collections.Generic.List[string]
    $prevR = 1.0
    for ($gi = 1; $gi -lt $CalGrid.Count; $gi++) {
        $r = [math]::Sqrt([math]::Max(0.0, $curve[$gi] * $curve[$gi] - $floor * $floor)) / $g
        if ($r -gt $prevR) { $r = $prevR }
        $prevR = $r
        $pairs.Add((($CalGrid[$gi] / $g).ToString('0.####', $inv) + ':' + $r.ToString('0.####', $inv)))
    }

    # 4. rc7: every chunk has its own curve. When the grainier chunks need clearly more [or less] strength per
    #    unit of grain than the cleaner ones, the plan follows that trend scene by scene [strength x
    #    (scene grain / film grain) ^ b, within the grain range of the chunks]; one film-wide strength otherwise.
    $kfit = ''
    $kText = ''
    if (-not $clean -and $chunks -ge 4) {
        $lgs = New-Object System.Collections.Generic.List[double]
        $lks = New-Object System.Collections.Generic.List[double]
        $gmin = [double]::MaxValue; $gmax = 0.0
        for ($ci = 0; $ci -lt $chunks; $ci++) {
            $cc = New-Object double[] $CalGrid.Count
            $okc = $true
            for ($gi = 0; $gi -lt $CalGrid.Count; $gi++) {
                $cc[$gi] = Get-MeanValid $all (($gi * $chunks + $ci) * $per) $per
                if ($cc[$gi] -le 0) { $okc = $false; break }
                if ($gi -gt 0 -and $cc[$gi] -gt $cc[$gi - 1]) { $cc[$gi] = $cc[$gi - 1] }
            }
            if (-not $okc) { continue }
            $s0 = $cc[0]
            $gc = [math]::Min($s0 * 0.98, [math]::Sqrt([math]::Max(0.0, $s0 * $s0 - $cc[$CalGrid.Count - 1] * $cc[$CalGrid.Count - 1])) * $q)
            if ($gc -lt 0.2) { continue }
            $fc = [math]::Sqrt([math]::Max(0.0, $s0 * $s0 - $gc * $gc))
            $sc = Solve-Strength $CalGrid $cc ([math]::Sqrt($fc * $fc + $left * $left * $gc * $gc))
            if ($sc[1]) { continue }
            $lgs.Add([math]::Log($gc / $g)); $lks.Add([math]::Log(([double]$sc[0] / $gc) / $k))
            if ($gc -lt $gmin) { $gmin = $gc }
            if ($gc -gt $gmax) { $gmax = $gc }
        }
        if ($lgs.Count -ge 4 -and $gmax / $gmin -ge 1.4) {
            $mx = 0.0; $my = 0.0
            for ($i = 0; $i -lt $lgs.Count; $i++) { $mx += $lgs[$i]; $my += $lks[$i] }
            $mx /= $lgs.Count; $my /= $lgs.Count
            $sxy = 0.0; $sxx = 0.0; $syy = 0.0
            for ($i = 0; $i -lt $lgs.Count; $i++) { $sxy += ($lgs[$i] - $mx) * ($lks[$i] - $my); $sxx += ($lgs[$i] - $mx) * ($lgs[$i] - $mx); $syy += ($lks[$i] - $my) * ($lks[$i] - $my) }
            if ($sxx -gt 1e-6 -and $syy -gt 1e-9) {
                $bfit = $sxy / $sxx
                $r2 = ($sxy * $sxy) / ($sxx * $syy)
                # a weak trend is mostly measuring noise, so it counts only as far as it is clear
                $beff = [math]::Max(-0.5, [math]::Min(0.5, $bfit * $r2))
                if ([math]::Abs($beff) -ge 0.08) {
                    $kfit = ('{0},{1},{2},{3}' -f $beff.ToString('0.####', $inv), $g.ToString('0.####', $inv), $gmin.ToString('0.####', $inv), $gmax.ToString('0.####', $inv))
                    $kText = ('strength follows each scene''s grain [x grain^{0}, from {1} chunks]' -f $beff.ToString('0.00', $inv), $lgs.Count)
                }
                else { $kText = ('one strength per unit of grain fits every chunk [{0} chunks]' -f $lgs.Count) }
            }
        }
    }

    # 5. rc7: grain by brightness [shadows to highlights, against the mid tones] and colour grain [against the
    #    brightness grain], for the tables
    $bandText = ''
    $bandVals = ''
    $cuText = ''; $cvText = ''
    $colText = ''
    if ($null -ne $look -and -not $clean) {
        $refS = 0.0; $refN = 0.0
        for ($bi = 2; $bi -le 4; $bi++) { if ($look.Bands[$bi] -gt 0) { $refS += $look.Bands[$bi] * $look.BandN[$bi]; $refN += $look.BandN[$bi] } }
        if ($refN -gt 0) {
            $gref = $refS / $refN
            $fv = @()
            for ($bi = 0; $bi -lt $look.Bands.Count; $bi++) {
                if ($look.Bands[$bi] -gt 0) { $fv += ($look.Bands[$bi] / $gref).ToString('0.###', $inv) } else { $fv += '-' }
            }
            $bandVals = $fv -join ','
            $bandText = ('grain by brightness [shadows to highlights, mid tones = 1]: ' + ($fv -join ' '))
        }
        if ($look.GMid -gt 0 -and $look.GU -gt 0 -and $look.GV -gt 0) {
            $cu = $look.GU / $look.GMid; $cv2 = $look.GV / $look.GMid
            $cuText = $cu.ToString('0.###', $inv); $cvText = $cv2.ToString('0.###', $inv)
            $colText = ('colour grain {0}% [Cb] and {1}% [Cr] of the brightness grain' -f [math]::Round(100 * $cu), [math]::Round(100 * $cv2))
        }
    }
    $stats = New-Object double[] 0
    if ($null -ne $look) { $stats = $look.Shape }
    $rs = Resolve-GrainShape $GrainShape $stats $clean
    $c400 = Get-GrainRef $rs.Shape
    $cText = 'grain tables not measured, a standard value is used'
    if ([string]$script:GrainRefWhy -ne '') { $cText += ' [' + (Clean-Text $script:GrainRefWhy) + ']' }
    if ($c400 -gt 0) {
        $cText = ('the ISO 400 table puts back {0}' -f $c400.ToString('0.00', $inv))
        if ([string]$script:GrainNote -ne '') { $cText += ' [' + (Clean-Text $script:GrainNote) + ']' }
    }
    $sw.Stop()
    $info = ('film grain {0} over a picture floor of {1} [10-bit]; {2}% of the grain energy goes at h {3} [{4} per unit of grain]; {5}; {6} chunks in {7} s' -f $grain.ToString('0.00', $inv), $floor.ToString('0.00', $inv), [math]::Round(100 * $RemoveShare), ([double]$sol[0]).ToString('0.00', $inv), $k.ToString('0.000', $inv), $cText, $chunks, [math]::Round($sw.Elapsed.TotalSeconds))
    if ($clean) { $info += ' [almost no grain: most scenes get no denoise]' }
    if ($sol[1]) { $info += ' [needed the strongest setting tried]' }
    foreach ($x in @($texText, $kText, $bandText, $colText)) { if ($x -ne '') { $info += '; ' + $x } }
    $cv = $c400
    if ($cv -le 0) { $cv = 2.0 }
    $arText = ''
    $gssText = '0'
    if ($null -ne $rs.Shape) { $arText = (@($rs.Shape.Ar | ForEach-Object { [string]$_ }) -join ' '); $gssText = [string]$rs.Shape.Gss }
    $cleanText = '0'
    if ($clean) { $cleanText = '1' }
    $gainText = '1'
    if ($null -ne $rs.Shape) { $gainText = $rs.Shape.Gain.ToString('0.####', $inv) }
    $lines = @(('key=' + $key), ('k=' + $k.ToString('0.######', $inv)), ('floor=' + $floor.ToString('0.####', $inv)), ('curve=' + ($pairs -join ';')), ('c400=' + $cv.ToString('0.0000', $inv)), ('info=' + $info),
        ('clean=' + $cleanText), ('shapestats=' + (@($stats | ForEach-Object { $_.ToString('0.######', $inv) }) -join ',')), ('ar=' + $arText), ('gss=' + $gssText), ('gain=' + $gainText), ('shape=' + $rs.Text),
        ('kfit=' + $kfit), ('bands=' + $bandVals), ('cu=' + $cuText), ('cv=' + $cvText), ('texture=' + $q.ToString('0.###', $inv)), ('floor0=' + $floor0.ToString('0.####', $inv)))
    [System.IO.File]::WriteAllLines($cache, [string[]]$lines)
    Write-Output ('OK|{0}; {1}' -f $info, $rs.Text)
}

# ---------------------------------------------------------------------------------------------
# quality  (v7)   prints OK|VMAF|mean|worst|count   or   FAIL|reason
# Scores every probe against the source after the same crop and scale [no denoise]. Film grain synthesis
# is left out of the decoded probe, so the score shows what the encoder and the denoiser kept.
# ---------------------------------------------------------------------------------------------
# "a | b" through cmd.exe, exactly like the encode pipes vspipe into SVT-AV1. A pipe opened by .NET
# would start with a UTF-8 byte order mark after chcp 65001, which breaks the y4m stream. Returns stderr.
# 1.2.0: the lines of a tool's output that say what went wrong [SVT-AV1 prints a long banner of Svt[info] lines
# first, which filled the 300 characters kept before]; the last lines when none says so
function Get-ToolError([string]$text) {
    $ls = @(([string]$text) -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' -and $_ -notmatch '^Svt\[info\]' -and $_ -notmatch '^-+$' })
    $bad = @($ls | Where-Object { $_ -match '(?i)error|warn|invalid|unknown|not (found|supported|valid)|fail|cannot|could not|unable|must|out of range' })
    if ($bad.Count -eq 0) { $bad = @($ls | Select-Object -Last 3) }
    $t = (($bad | Select-Object -First 4) -join ' / ')
    if ($t -eq '') { $t = 'no message [the encoder stopped without saying why]' }
    return (Clean-Text $t)
}

function Invoke-CmdPipe([string]$line, [string]$cwd = '') {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $env:ComSpec
    $psi.Arguments = '/d /s /c "' + $line + '"'
    if ($cwd -ne '') { $psi.WorkingDirectory = $cwd }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    $p.WaitForExit()
    return ([string]$errTask.Result + "`n" + [string]$outTask.Result)
}

function Invoke-Quality {
    if ($ProbeDir -eq '' -or -not (Test-Path -LiteralPath $ProbeDir)) { throw 'Probe folder not found.' }
    $ffmpegPath = (Get-Command ffmpeg -ErrorAction Stop).Source
    Add-CachedType 'GrainNoise' $noiseSource
    $filters = Invoke-Native $ffmpegPath @('-hide_banner', '-filters')
    $kind = 'SSIM'
    if ($filters.Out -match '\slibvmaf\s') { $kind = 'VMAF' }
    $fr = Get-FpsPair $Fps
    $p15 = [long][math]::Floor(15 * $fr[0] / $fr[1])
    $lines = @()
    if ($PointsFile -ne '' -and (Test-Path -LiteralPath $PointsFile)) { $lines = @(Get-Content -LiteralPath $PointsFile | Where-Object { $_.Trim() -ne '' }) }
    $vsExe = ''
    if ($Vpy -ne '' -and (Test-Path -LiteralPath $Vpy)) { $vsExe = Resolve-Vspipe $Vspipe }
    $threads = [math]::Max(2, [Environment]::ProcessorCount)
    # 1.1: CAMBI [banding] comes from the same libvmaf run, on the picture without film grain, which is
    # what players that skip grain [many hardware decoders] show. full_ref also scores the source, so
    # banding that was already on the disc is not blamed on the encode. If CAMBI ever breaks the run,
    # it is switched off and the probe is scored again with VMAF alone.
    # cambiMode: 2 = encode and source, 1 = encode only, 0 = off. Each failure steps it down once.
    $cambiMode = 0
    if ($kind -eq 'VMAF') { $cambiMode = 2 }
    $model = ''
    if ($OutW -ge 2560) { $model = 'model=version=vmaf_4k_v0.6.1:' }
    $metricFor = {
        param([int]$num)
        if ($kind -ne 'VMAF') { return 'ssim' }
        $m = ('libvmaf={0}n_subsample=3:n_threads={1}' -f $model, $threads)
        if ($cambiMode -eq 2) { $m += (":feature='name=cambi\:full_ref=true':log_fmt=json:log_path=q_{0}.json" -f $num) }
        elseif ($cambiMode -eq 1) { $m += (':feature=name=cambi:log_fmt=json:log_path=q_{0}.json' -f $num) }
        return $m
    }
    $scores = New-Object System.Collections.Generic.List[double]
    $bands = New-Object System.Collections.Generic.List[double]
    $bandWorst = -1.0; $bandWorstAt = 0; $bandWorstSrc = -1.0
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $n = $i + 1
        $ivf = Join-Path $ProbeDir ('p_' + $n + '.ivf')
        # a probe with only its 32-byte header has no video to score [it was already reported as failed]
        if (-not (Test-Path -LiteralPath $ivf) -or (Get-Item -LiteralPath $ivf).Length -le 1024) { continue }
        $f = $lines[$i].Trim() -split '\s+'
        $sec = (To-Num $f[0])
        :again while ($true) {
        $metric = & $metricFor $n
        $dist = '[0:v]setpts=PTS-STARTPTS,settb=AVTB,format=yuv420p10le[d];'
        $err = ''
        if ($vsExe -ne '') {
            $f0 = [long][math]::Floor($sec * $fr[0] / $fr[1])
            if ($f.Count -ge 2) { $f0 = [long](To-Num $f[1]) }
            $f1 = $f0 + $p15 - 1
            $graph = $dist + '[1:v]setpts=PTS-STARTPTS,settb=AVTB,format=yuv420p10le[r];[d][r]' + $metric
            $a = ('-c y4m -s {0} -e {1} -a raw=1 "{2}" -' -f $f0, $f1, $Vpy)
            $b = '-hide_banner -nostats -export_side_data film_grain -i "' + $ivf + '" -f yuv4mpegpipe -i - -lavfi "' + $graph + '" -f null -'
            $err = Invoke-CmdPipe ('"' + $vsExe + '" ' + $a + ' | "' + $ffmpegPath + '" ' + $b) $ProbeDir
        }
        else {
            $ss = $sec.ToString('0.###', $inv)
            $graph = $dist + '[1:v:0]' + $PreFilter + ',setpts=PTS-STARTPTS,settb=AVTB,format=yuv420p10le[r];[d][r]' + $metric
            $r = Invoke-Native $ffmpegPath @('-hide_banner', '-nostdin', '-nostats', '-export_side_data', 'film_grain', '-i', $ivf, '-ss', $ss, '-t', '15', '-i', $Source, '-lavfi', $graph, '-f', 'null', '-') $ProbeDir
            $err = $r.Err
        }
        $v = -1.0
        if ($kind -eq 'VMAF') {
            $m = [regex]::Match($err, 'VMAF score[:=\s]+([0-9.]+)')
            if ($m.Success) { $v = [double]::Parse($m.Groups[1].Value, $inv) }
        }
        else {
            $m = [regex]::Match($err, 'SSIM[^\r\n]*All:([0-9.]+)')
            if ($m.Success) { $v = [double]::Parse($m.Groups[1].Value, $inv) }
        }
        if ($v -lt 0 -and $cambiMode -gt 0) {
            # the CAMBI part failed: try the simpler form, then VMAF alone [VMAF is never lost to CAMBI]
            $cambiMode--
            if ($cambiMode -eq 0) { Say '    [NOTE] The banding score [CAMBI] did not work with this ffmpeg; scoring with VMAF only.' }
            continue again
        }
        break again
        }
        if ($v -lt 0) {
            $tail = Clean-Text $err
            if ($tail.Length -gt 300) { $tail = $tail.Substring($tail.Length - 300) }
            Say ('    Probe {0}: no score [{1}]' -f $n, $tail)
            continue
        }
        $scores.Add($v)
        $bandText = ''
        if ($cambiMode -gt 0) {
            $b = Read-CambiLog (Join-Path $ProbeDir ('q_' + $n + '.json'))
            if ($null -ne $b) {
                $bands.Add($b.Enc)
                $bandText = ', banding ' + $b.Enc.ToString('0.0', $inv)
                if ($b.Src -ge 0) { $bandText += ' [source ' + $b.Src.ToString('0.0', $inv) + ']' }
                if ($b.Enc -gt $bandWorst) { $bandWorst = $b.Enc; $bandWorstAt = $n; $bandWorstSrc = $b.Src }
                $added = $b.Enc
                if ($b.Src -ge 0) { $added = $b.Enc - $b.Src }
                if ($b.Enc -ge $CambiWarn -and $added -ge 2.0) { $bandText += '  <- visible banding likely where players skip film grain' }
            }
        }
        if ($kind -eq 'VMAF') { Say ('    Probe {0}: VMAF {1}{2}' -f $n, $v.ToString('0.0', $inv), $bandText) }
        else { Say ('    Probe {0}: SSIM {1}' -f $n, $v.ToString('0.0000', $inv)) }
    }
    if ($scores.Count -eq 0) { Write-Output 'FAIL|no probe could be scored'; return }
    $mean = 0.0
    $worst = [double]::MaxValue
    foreach ($v in $scores) { $mean += $v; if ($v -lt $worst) { $worst = $v } }
    $mean = $mean / $scores.Count
    $fmt = '0.0'
    if ($kind -ne 'VMAF') { $fmt = '0.0000' }
    $bMean = '-'; $bWorst = '-'; $bAt = '-'; $bSrc = '-'
    if ($bands.Count -gt 0) {
        $t = 0.0; foreach ($x in $bands) { $t += $x }
        $bMean = ($t / $bands.Count).ToString('0.0', $inv)
        $bWorst = $bandWorst.ToString('0.0', $inv)
        $bAt = [string]$bandWorstAt
        if ($bandWorstSrc -ge 0) { $bSrc = $bandWorstSrc.ToString('0.0', $inv) }
    }
    Write-Output ('OK|{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}' -f $kind, $mean.ToString($fmt, $inv), $worst.ToString($fmt, $inv), $scores.Count, $bMean, $bWorst, $bAt, $bSrc)
}

# CAMBI from a libvmaf JSON log: the encode's mean, and the source's when full_ref worked [-1 when not].
$CambiWarn = 5.0
function Read-CambiLog([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try {
        $j = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        $pm = $j.pooled_metrics
        if ($null -eq $pm -or $null -eq $pm.cambi) { return $null }
        $src = -1.0
        if ($null -ne $pm.cambi_source) { $src = [double]$pm.cambi_source.mean }
        return [pscustomobject]@{ Enc = [double]$pm.cambi.mean; Src = $src }
    }
    catch { return $null }
}

function Resolve-Vspipe([string]$v) {
    $p = ''
    if ($v -ne '' -and (Test-Path -LiteralPath $v)) { $p = (Resolve-Path -LiteralPath $v).Path }
    else {
        $c = Get-Command $v -ErrorAction SilentlyContinue
        if ($null -ne $c) { $p = $c.Source }
    }
    if ($p -ne '') { $p = Get-QuietWrapper $p }
    return $p
}

# Portable VapourSynth starts vspipe through vspipe.bat. A batch file that echoes its own commands would
# push that text into the video pipe, so when the first line is not silent, a silent wrapper is put around it.
function Get-QuietWrapper([string]$p) {
    if ($p -notmatch '\.(bat|cmd)$') { return $p }
    $first = ''
    foreach ($ln in [System.IO.File]::ReadAllLines($p)) { if ($ln.Trim() -ne '') { $first = $ln.Trim(); break } }
    if ($first.StartsWith('@')) { return $p }
    $q = Join-Path (Split-Path -Parent $p) 'vspipe_quiet.bat'
    try {
        [System.IO.File]::WriteAllLines($q, [string[]]@('@echo off', ('call "%~dp0' + [System.IO.Path]::GetFileName($p) + '" %*')))
        return $q
    }
    catch { return $p }
}

# Is VapourSynth there, with KNLMeansCL and a source plugin? Prints OK|path or NO|reason.
function Test-VapourSynth([string]$v) {
    $exe = Resolve-Vspipe $v
    if ($exe -eq '') { return @($false, 'vspipe was not found. Install VapourSynth or set its path in Settings.') }
    $tmp = Join-Path $env:TEMP ('av1_vscheck_' + $PID + '.vpy')
    $code = @'
import vapoursynth as vs
core = vs.core
missing = []
if not hasattr(core, 'knlm'):
    missing.append('KNLMeansCL')
if not (hasattr(core, 'lsmas') or hasattr(core, 'bs') or hasattr(core, 'ffms2')):
    missing.append('L-SMASH Works [or BestSource / FFMS2]')
if missing:
    raise vs.Error('Missing VapourSynth plugins: ' + ', '.join(missing))
core.std.BlankClip(width=64, height=64, length=1).set_output()
'@
    [System.IO.File]::WriteAllText($tmp, $code, (New-Object System.Text.UTF8Encoding($false)))
    try {
        $r = Invoke-Native $exe @('--info', $tmp)
        if ($r.Code -ne 0) {
            $m = [regex]::Match($r.Err, 'Missing VapourSynth plugins:[^\r\n]*')
            if ($m.Success) { return @($false, $m.Value) }
            return @($false, ('vspipe failed: ' + (Clean-Text $r.Err)))
        }
        return @($true, $exe)
    }
    finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

function Invoke-VsCheck {
    $t = Test-VapourSynth $Vspipe
    if ($t[0]) { Write-Output ('OK|' + $t[1]) } else { Write-Output ('NO|' + (Clean-Text $t[1])) }
}

# Times KNLMeansCL on each OpenCL GPU so the encoder uses the fast card, not an integrated one
function Get-GpuSpeeds([string]$v) {
    $exe = Resolve-Vspipe $v
    $res = New-Object System.Collections.ArrayList
    if ($exe -eq '') { return , $res }
    for ($id = 0; $id -le 3; $id++) {
        $tmp = Join-Path $env:TEMP ('av1_gputest_' + $PID + '_' + $id + '.vpy')
        $code = @'
import vapoursynth as vs
core = vs.core
c = core.std.BlankClip(width=1920, height=1080, format=vs.YUV420P16, length=240)
c = core.knlm.KNLMeansCL(c, d=1, a=2, s=4, h=0.8, channels='Y', device_type='gpu', device_id={{ID}})
c = core.knlm.KNLMeansCL(c, d=1, a=2, s=4, h=0.8, channels='UV', device_type='gpu', device_id={{ID}})
c.set_output()
'@
        [System.IO.File]::WriteAllText($tmp, $code.Replace('{{ID}}', [string]$id), (New-Object System.Text.UTF8Encoding($false)))
        try {
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $r = Invoke-Native $exe @($tmp, '.')
            $sw.Stop()
            if ($r.Code -eq 0) { [void]$res.Add(@($id, [math]::Round(240.0 / [math]::Max(0.01, $sw.Elapsed.TotalSeconds), 1))) }
        }
        finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
    return , $res
}

# 1.2.0: how fast the GPU denoise can feed the encoder, without encoding: the 1.1.1 denoise [three
# KNLMeansCL passes], the 1.2 one [the protected areas mixed, two passes], the 1.2 one with smaller
# patches [s=3, a test], each with $n scripts at once like the chunk encodes. A made-up 1080p picture.
# Returns @(name, fps) for each that ran.
function Get-DenoiseSpeeds([string]$v, [string]$device, [int]$n, [scriptblock]$each = $null) {
    $exe = Resolve-Vspipe $v
    $res = New-Object System.Collections.ArrayList
    if ($exe -eq '') { return , $res }
    $frames = 150
    # a changing pattern instead of a flat picture
    $head = "import vapoursynth as vs`ncore = vs.core`nc = core.std.BlankClip(width=1920, height=1080, format=vs.YUV420P16, length=$frames)`nc = core.std.Expr(c, ['X 7919 * Y 104729 * + N 31 * + 4096 % 30000 +', 'X 13 * Y 17 * + N + 2048 % 31000 +'])`n"
    $k = "d=1, a=2, s={0}, device_type='gpu', device_id=$device"
    $variants = @(
        @('1.1.1 [three passes]', ("y = core.knlm.KNLMeansCL(c, h=1.0, channels='Y', $k)`nl = core.knlm.KNLMeansCL(c, h=0.57, channels='Y', $k)`nm = core.std.Merge(y, l, weight=[0.5, 0])`no = core.knlm.KNLMeansCL(m, h=1.4, channels='UV', $k)`n" -f 4)),
        @('1.2 [mixed protection]', ("y = core.knlm.KNLMeansCL(c, h=1.0, channels='Y', $k)`nl = core.std.Merge(c, y, weight=[0.55, 0])`nm = core.std.Merge(y, l, weight=[0.5, 0])`no = core.knlm.KNLMeansCL(m, h=1.4, channels='UV', $k)`n" -f 4)),
        @('1.2 with smaller patches [s=3, a test]', ("y = core.knlm.KNLMeansCL(c, h=1.0, channels='Y', $k)`nl = core.std.Merge(c, y, weight=[0.55, 0])`nm = core.std.Merge(y, l, weight=[0.5, 0])`no = core.knlm.KNLMeansCL(m, h=1.4, channels='UV', $k)`n" -f 3))
    )
    $i = 0
    foreach ($var in $variants) {
        $i++
        $tmp = Join-Path $env:TEMP ('av1_dnspeed_' + $PID + '_' + $i + '.vpy')
        [System.IO.File]::WriteAllText($tmp, ($head + $var[1] + "o.set_output()`n"), (New-Object System.Text.UTF8Encoding($false)))
        try {
            $procs = @()
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            for ($j = 0; $j -lt $n; $j++) {
                $psi = New-Object System.Diagnostics.ProcessStartInfo
                $psi.FileName = $exe
                $psi.Arguments = (Quote-Arg $tmp) + ' .'
                $psi.UseShellExecute = $false
                $psi.CreateNoWindow = $true
                $procs += [System.Diagnostics.Process]::Start($psi)
            }
            $ok = $true
            foreach ($p in $procs) {
                while (-not $p.WaitForExit(200)) { if ($null -ne $each) { & $each '' } }
                if ($p.ExitCode -ne 0) { $ok = $false }
            }
            $sw.Stop()
            if ($ok) { [void]$res.Add(@($var[0], [math]::Round($frames * $n / [math]::Max(0.01, $sw.Elapsed.TotalSeconds), 1))) }
            if ($null -ne $each) { & $each $var[0] }
        }
        finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
    return , $res
}

# rc7: can the GPU decode the source for VapourSynth [L-SMASH Works prefer_hw=3: NVIDIA, then Intel, then
# D3D11VA, D3D12VA and Vulkan for any GPU in newer builds; older builds fall back to the CPU without a word]?
# Two test clips [H.264 1080p 30 s, and HEVC 10-bit 4K 10 s when ffmpeg has x265] are decoded both ways,
# each timed twice [the faster run counts]. The pictures must be the same [compared at a few frames out of
# order, like chunk starts]. rc8: a result per codec: auto = the GPU is at least 0.7x as fast and saves a
# third of the CPU work or more [used on Auto and On]; on = it works but is slower or saves little [used
# only on On]; fail = it did not work. Returns @{ Pass; Text; Result = 'h264=auto;hevc=on' }.
function Test-HwDecode([string]$v, [scriptblock]$each = $null) {
    $exe = Resolve-Vspipe $v
    if ($exe -eq '') { return @{ Pass = $false; Text = 'vspipe was not found. Check VapourSynth first.' } }
    $ff = (Get-Command ffmpeg -ErrorAction SilentlyContinue)
    if ($null -eq $ff) { return @{ Pass = $false; Text = 'ffmpeg was not found.' } }
    $ff = $ff.Source
    $root = $env:TEMP
    if ($root -match '[\u0080-\uffff]') { $root = Join-Path $env:PUBLIC 'RazAV1_work' }
    $dir = Join-Path $root ('razav1_hwdec_' + $PID)
    $cpuCtr = $null
    foreach ($cc in @(@('Processor Information', '% Processor Utility'), @('Processor', '% Processor Time'))) {
        try { $cpuCtr = New-Object System.Diagnostics.PerformanceCounter($cc[0], $cc[1], '_Total'); [void]$cpuCtr.NextValue(); break }
        catch { $cpuCtr = $null }
    }
    try {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $encs = [string](Invoke-Native $ff @('-hide_banner', '-encoders')).Out
        $clips = @()
        if ($encs -match 'libx264') { $clips += , @('H.264 1080p', (Join-Path $dir 'h264.mkv'), @('-f', 'lavfi', '-i', 'testsrc2=size=1920x1080:rate=24', '-t', '30', '-vf', 'noise=alls=10:allf=t', '-c:v', 'libx264', '-preset', 'ultrafast', '-crf', '16', '-pix_fmt', 'yuv420p')) }
        if ($encs -match 'libx265') { $clips += , @('HEVC 10-bit 4K', (Join-Path $dir 'hevc.mkv'), @('-f', 'lavfi', '-i', 'testsrc2=size=3840x2160:rate=24', '-t', '10', '-vf', 'noise=alls=10:allf=t', '-c:v', 'libx265', '-preset', 'ultrafast', '-x265-params', 'log-level=error', '-crf', '18', '-pix_fmt', 'yuv420p10le')) }
        if ($clips.Count -eq 0) { return @{ Pass = $false; Text = 'This ffmpeg cannot make a test clip [no x264 or x265].' } }
        $lines = @()
        $codecRes = @{}
        foreach ($c in $clips) {
            $ck = 'h264'; if ($c[0] -like 'HEVC*') { $ck = 'hevc' }
            $codecRes[$ck] = 'fail'
            if ($null -ne $each) { & $each ('making ' + $c[0]) }
            [void](Invoke-Native $ff (@('-hide_banner', '-nostdin', '-v', 'error', '-y') + $c[2] + @($c[1])))
            if (-not (Test-Path -LiteralPath $c[1])) { continue }
            $src = PyStr $c[1]
            $mk = {
                param([int]$hw)
                $vp = Join-Path $dir ('dec_' + $hw + '.vpy')
                $txt = "import vapoursynth as vs`ncore = vs.core`n"
                if ($hw -gt 0) { $txt += "c = core.lsmas.LWLibavSource($src, prefer_hw=$hw)`n" } else { $txt += "c = core.lsmas.LWLibavSource($src)`n" }
                $txt += "c.set_output()`n"
                [System.IO.File]::WriteAllText($vp, $txt, (New-Object System.Text.UTF8Encoding($false)))
                return $vp
            }
            $v0 = & $mk 0
            $v3 = & $mk 3
            # the index first [not timed]
            $ir = Invoke-Native $exe @('--info', $v0)
            if ($ir.Code -ne 0) { $lines += ($c[0] + ': L-SMASH Works could not open the test clip.'); continue }
            # the same pictures: both decoders, frames asked for out of order
            $cmp = Join-Path $dir 'cmp.vpy'
            $ct = "import sys`nimport vapoursynth as vs`ncore = vs.core`na = core.lsmas.LWLibavSource($src)`nb = core.lsmas.LWLibavSource($src, prefer_hw=3)`n" +
                "if a.num_frames != b.num_frames or a.format.id != b.format.id:`n    raise vs.Error('RAZHW frames %d/%d' % (a.num_frames, b.num_frames))`n" +
                "d = core.std.PlaneStats(a, b)`nworst = 0.0`nfor i in [a.num_frames // 2, 7, a.num_frames - 3, a.num_frames // 3, 30]:`n    worst = max(worst, d.get_frame(min(a.num_frames - 1, i)).props['PlaneStatsDiff'])`n" +
                "sys.stderr.write('RAZHW diff %.8f\n' % worst)`na.set_output()`n"
            [System.IO.File]::WriteAllText($cmp, $ct, (New-Object System.Text.UTF8Encoding($false)))
            $cr = Invoke-Native $exe @('--info', $cmp)
            $m = [regex]::Match([string]$cr.Err, 'RAZHW diff ([0-9.]+)')
            if ($cr.Code -ne 0 -or -not $m.Success) {
                $why = (([string]$cr.Err) -replace '\s+', ' ').Trim()
                if ($why.Length -gt 200) { $why = $why.Substring($why.Length - 200) }
                $lines += ($c[0] + ': the GPU decode did not run [' + $why + ']'); continue
            }
            if ((To-Num $m.Groups[1].Value) -gt 0.0000001) { $lines += ($c[0] + ': the GPU decode gave different pictures, so it is not used.'); continue }
            # speed and CPU work, each way, twice [the faster run counts: the first may still be warming up]
            $res = @{}
            foreach ($hw in @(0, 3, 0, 3)) {
                $vp = $v0; if ($hw -gt 0) { $vp = $v3 }
                if ($null -ne $cpuCtr) { [void]$cpuCtr.NextValue() }
                $sw = [System.Diagnostics.Stopwatch]::StartNew()
                $psi = New-Object System.Diagnostics.ProcessStartInfo
                $psi.FileName = $exe
                $psi.Arguments = (Quote-Arg $vp) + ' .'
                $psi.UseShellExecute = $false
                $psi.CreateNoWindow = $true
                $pr = [System.Diagnostics.Process]::Start($psi)
                $load = 0.0; $ticks = 0
                while (-not $pr.WaitForExit(250)) {
                    if ($null -ne $cpuCtr) { $load += $cpuCtr.NextValue(); $ticks++ }
                    if ($null -ne $each) { & $each '' }
                }
                $sw.Stop()
                if ($null -ne $cpuCtr) { $load += $cpuCtr.NextValue(); $ticks++ }
                $secs = [math]::Max(0.05, $sw.Elapsed.TotalSeconds)
                $cpuSec = -1.0
                if ($ticks -gt 0) { $cpuSec = ($load / $ticks) / 100.0 * $secs * [Environment]::ProcessorCount }
                if ($pr.ExitCode -ne 0) { $res[$hw] = @($pr.ExitCode, $secs, $cpuSec) }
                elseif (-not $res.ContainsKey($hw) -or ($res[$hw][0] -eq 0 -and $secs -lt $res[$hw][1])) { $res[$hw] = @(0, $secs, $cpuSec) }
            }
            if ($res[0][0] -ne 0 -or $res[3][0] -ne 0) { $lines += ($c[0] + ': a decode stopped with an error.'); continue }
            $speed = $res[0][1] / $res[3][1]
            $t = '{0}: GPU decode {1}x the speed of the CPU decode' -f $c[0], $speed.ToString('0.00', $inv)
            $gain = 0.0
            if ($res[0][2] -gt 0 -and $res[3][2] -ge 0) {
                $gain = 1.0 - $res[3][2] / $res[0][2]
                $t += (', {0}% less CPU work' -f [math]::Round(100 * $gain))
            }
            if ($speed -ge 0.7 -and $gain -ge 0.33) { $codecRes[$ck] = 'auto'; $t += ' - used on Auto and On' }
            else { $codecRes[$ck] = 'on'; $t += ' - works, used only on On [slower here or saves little CPU]' }
            $lines += $t
        }
        if ($lines.Count -eq 0) { return @{ Pass = $false; Text = 'The test clips could not be made.'; Result = '' } }
        $pass = (@($codecRes.Values | Where-Object { $_ -ne 'fail' }).Count -gt 0)
        $result = (@($codecRes.Keys | Sort-Object | ForEach-Object { $_ + '=' + $codecRes[$_] })) -join ';'
        return @{ Pass = $pass; Text = ($lines -join "`n"); Result = $result }
    }
    catch { return @{ Pass = $false; Text = ('The test failed: ' + $_.Exception.Message) } }
    finally {
        if ($null -ne $cpuCtr) { try { $cpuCtr.Dispose() } catch { } }
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# rc8: prefer_hw for a source codec [ffprobe's codec_name] from the setting [auto, on, off] and the last
# test result [h264=auto;hevc=on]. rc7's plain "pass" counts as auto for both. 0 = the CPU decodes.
function Get-HwDecFor([string]$mode, [string]$test, [string]$codec) {
    $mode = Get-Choice 'hw_decode' $mode
    # rc9: rc7's single "pass" said nothing per codec [rc8 took it as both]: test again first
    if ($mode -eq 'off' -or $test -eq '' -or $test -eq 'pass' -or $test -eq 'fail') { return 0 }
    $key = ''
    switch -regex ($codec.ToLowerInvariant()) { '^(h264|avc)' { $key = 'h264' } '^(hevc|h265)' { $key = 'hevc' } }
    if ($key -eq '') { return 0 }
    foreach ($kv in $test.Split(';')) {
        $f = $kv.Split('=')
        if ($f.Count -eq 2 -and $f[0].Trim() -eq $key) {
            $v = $f[1].Trim()
            if ($v -eq 'auto') { return 3 }
            if ($v -eq 'on' -and $mode -eq 'on') { return 3 }
        }
    }
    return 0
}

function Invoke-GpuTest {
    $s = Get-GpuSpeeds $Vspipe
    $best = -1
    $bestFps = 0.0
    foreach ($x in $s) {
        Write-Output ('DEV|{0}|{1}' -f $x[0], $x[1].ToString($inv))
        if ($x[1] -gt $bestFps) { $bestFps = $x[1]; $best = $x[0] }
    }
    Write-Output ('BEST|{0}' -f $best)
}

# ---------------------------------------------------------------------------------------------
# v6: portable pack builder and SVT-AV1 updates
# ---------------------------------------------------------------------------------------------
function Pump-Ui {
    [System.Windows.Threading.Dispatcher]::CurrentDispatcher.Invoke([action] { }, [System.Windows.Threading.DispatcherPriority]::Background)
}

# 1.2.1-rc6: waits [ms] while the window keeps working: the window's own message loop runs in the meantime, so
# minimising and restoring it from the taskbar, moving and drawing it work during a long read [Pump-Ui and a
# sleep left the window deaf for most of the wait]
function Wait-Ui([int]$ms) {
    $frame = New-Object System.Windows.Threading.DispatcherFrame
    $tm = New-Object System.Windows.Threading.DispatcherTimer
    $tm.Interval = [TimeSpan]::FromMilliseconds([math]::Max(10, $ms))
    $tm.Tag = $frame
    $tm.Add_Tick({ param($sd, $e) $sd.Stop(); $sd.Tag.Continue = $false })
    $tm.Start()
    try { [System.Windows.Threading.Dispatcher]::PushFrame($frame) } finally { $tm.Stop() }
}
