<#
  av1_helper.ps1  -  the entry point of RazAV1: the window, the engine and the helper modes

  Keep this file next to RazAV1.cmd and master_encode.bat, with the lib, profiles and lang folders.
  1.2.0: the code lives in lib\ [core = shared code and helper modes, engine = the per-file pipeline,
  setup = setup and updates, gui = the window]; this file holds the parameters and loads what a mode needs.
  bin, tables and vs folders next to it [the portable pack] are used before any installed copies.
  Start the GUI with "RazAV1.cmd" (or: powershell -STA -File av1_helper.ps1 -Mode gui).

  Modes
    analyze    one decode of the film: scene cuts plus a grain sample every second, grouped into segments,
               written as plan.csv [cuts.txt and noise.txt are kept so a second analysis is instant]
    summary    print a readable overview of plan.csv
    build      turn plan.csv into grain_timed.tbl (timed SVT-AV1 grain table)
    lookup     print "level iso table-path" for the segment at a given time (used by probes)
    table      print "path|exact, made, nearest or legacy|1 if the table matches HDR/SDR" for one ISO [made = generated now]
    tables     generate the baseline set of photon noise grain tables into -TableDir
    keyframes  write the frame numbers of the main scene cuts to -OutFile [for --force-key-frames]
    srcinfo    print size, HDR kind, Dolby Vision profile, mastering display, light levels and a suggested workflow
    probes     choose probe start times: no intro or end credits, starting on scene cuts, every denoise level covered
    watch      background job: CPU enforcer (priority, EcoQoS, cores) plus progress and ETA in the window title
    notify     Windows notification and a short beep
    estimate   size and time estimate from the probes, weighted by how much of the film each denoise level covers
    vpy        write the VapourSynth script [crop, HDR to SDR tonemap, scale, KNLMeansCL per scene] for one film
    index      open the source once through VapourSynth in the background, so its index is ready early
    vscheck    is VapourSynth there with KNLMeansCL and a source plugin?
    gputest    time KNLMeansCL on every OpenCL GPU and print the fastest device
    calibrate  measure the film's grain: how much of it KNLMeansCL removes at each strength [cached per film]
    quality    VMAF [or SSIM] and CAMBI of every probe against the source after the same crop and scale
    engine     run a job from the window [-Job job.cmd]: every file from crop scan to the finished .mkv
    audio      one audio track for the engine [Opus with two-pass loudness, or copied]
    gui        the window

  plan.csv columns: start,end,noise,level9,iso_table     (times in seconds)
  Edit grain plan in the window changes level (0-9) and iso_table per scene. Plans from before 1.1 are
  not read: the film is analysed again [its scene scan is reused].

  Grain tables are found by name: <width>x<height>-SRGB-ISO400.tbl [SDR], -PQ- [HDR10] and -HLG-.
  Older names keep working: ...ISO400.tbl for SDR, ...ISO400_HDR.tbl or -BT2020- for HDR10.
  When no table has the exact size, transfer and ISO, one is generated [photon noise model from libaom's
  photon_noise_table, BSD 2-Clause] and saved in tables\photon, so the folder grows with your library.
#>
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('analyze', 'summary', 'build', 'lookup', 'table', 'tables', 'keyframes', 'srcinfo', 'probes', 'watch', 'notify', 'estimate', 'vpy', 'index', 'vscheck', 'gputest', 'calibrate', 'quality', 'audio', 'ocr', 'engine', 'gui')]
    [string]$Mode,
    [string]$Source = '',
    [string]$WorkDir = '',
    [string]$Crop = 'null',
    [string]$PreFilter = 'null',
    [double]$Duration = 0,
    [int]$BaseLevel = 7,
    [double]$SceneThreshold = 0.30,
    [double]$MinSeg = 12,
    [double]$MaxSeg = 90,
    [double]$SplitRatio = 1.4,
    [int]$MaxSamples = 8,
    [double]$Gain = 3.0,
    [int]$MaxStep = 2,
    [string]$TableDir = 'C:\GrainTables',
    [int]$OutW = 1920,
    [int]$OutH = 1080,
    [double]$At = 0,
    [double]$Length = 0,
    [switch]$Rescan,
    [int]$Iso = 400,
    [int]$Hdr = 0,
    [string]$PlanDir = '',
    [string]$CutList = '',
    [string]$OutFile = '',
    [string]$PrefLang = 'eng',
    [string]$FlagFile = '',
    [string]$InfoFile = '',
    [string]$ProgressFile = '',
    [ValidateSet('max', 'normal', 'low', 'off')][string]$CpuMode = 'max',
    [string]$Title = '',
    [string]$Text = '',
    [string]$Fps = '24000/1001',
    [double]$NoiseEvery = 1.0,
    [int]$Level = 7,
    [int]$ScaleW = 0,
    [string]$CropBox = '',
    [int]$DeviceId = 0,
    [double]$ChromaH = 1.0,
    [string]$Denoiser = 'knlm',
    # rc9: 1 = HDR to SDR tonemap in VapourSynth [workflow 4]
    [int]$Tonemap = 0,
    # rc7: decode the source on the GPU [L-SMASH Works prefer_hw; 0 = the CPU]
    [int]$HwDec = 0,
    # 1.1.1: the source's HDR kind, MaxCLL and mastering display, from the engine [ffprobe runs when empty]
    [string]$HdrKind = '',
    [string]$Cll = '',
    [string]$Mdcv = '',
    [string]$Vspipe = 'vspipe',
    [string]$PointsFile = '',
    [string]$ProbeDir = '',
    [double]$CreditsAt = 0,
    [int]$AudioKbps = 256,
    [double]$ProbeCs = 0,
    [int]$ProbeOk = 0,
    [double]$SpeedFactor = 1.15,
    [string]$Vpy = '',
    [int]$KnlD = 1,
    [int]$KnlA = 2,
    [double]$KnlScale = 1.0,
    # rc7: 8 chunks for the grain measurement [6 before]: the strength trend needs a few more
    [int]$Points = 8,
    [int]$BaseIso = 0,
    [string]$GrainPct = '100',
    [string]$Model = '',
    [string]$SvtExe = '',
    [string]$Protect = '0',
    [string]$Skin = '0',
    [string]$Remove = '',
    # 1.2.0: how far the removal share may move per scene [percent; 0 = the same for every scene]
    [string]$Adapt = '',
    [string]$GrainShape = 'auto',
    # rc7: colour grain from the film [auto] or none [off]
    [string]$GrainColor = 'auto',
    [string]$LowLight = '0',
    [double]$MinKfGap = 2.0,
    [double]$SoftThreshold = 0.12,
    # 1.2.0: the engine [-Mode engine] runs the window's job file
    [string]$Job = '',
    # 1.2.0: one audio track for the engine [-Mode audio]
    [int]$AudioIdx = 0,
    [string]$AudioOut = '',
    [string]$AudioStatus = '',
    [string]$AudioProg = '',
    [string]$AudioFmt = 'opus',
    [string]$AudioFilter = '',
    [string]$AudioPre = '',
    [string]$AudioBr = '256k',
    [int]$TwoPass = 0,
    # the loudness target in LUFS without its minus sign [18 = -18 LUFS]
    [string]$LoudTarget = '18',
    # rc10: the surround check [5.1 with empty or copied surrounds becomes stereo] and the stereo version
    [int]$AudioCheck = 0,
    [string]$AudioPreStereo = '',
    [string]$AudioFilterStereo = '',
    [string]$AudioBrStereo = '',
    # rc10: image subtitles to text: tracks as "n:lang,n:lang", the work folder, 1 = a short test
    [string]$OcrTracks = '',
    [string]$OcrDir = '',
    [int]$OcrTest = 0,
    [int]$OcrAi = 0,
    # 1.2.1-rc6: 1 = use the OCR fixes learned from earlier reads against reference SRTs
    [int]$OcrFixes = 0,
    # 1.2.1-rc10: 1 = use the word base built from SRT files
    [int]$OcrWords = 0,
    # 1.2.1-rc13: 1 = the accents read from the picture; Tesseract and the heavier AI for the subtitles in doubt
    [int]$OcrInk = 1,
    [int]$OcrTess = 0,
    [int]$OcrHeavy = 0
)

$ErrorActionPreference = 'Stop'
$inv = [System.Globalization.CultureInfo]::InvariantCulture

# The version, shown in the window and the logs and compared with the newest GitHub release
$AppVersion = '1.2.1'
# The GitHub repository of this app, as owner/name. When set, the window checks it once a day for a newer release.
$AppRepo = 'RAZBUMN/RazAV1'
$AppRoot = $PSScriptRoot

# Helper modes write UTF-8 [file names with any letters reach the engine and the window as they are]
if ($Mode -ne 'gui') { try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { } }

# 1.2.0: every mode loads the shared part; the engine adds its pipeline, the window adds setup and itself
. (Join-Path $AppRoot 'lib\core.ps1')
if (@('engine', 'audio') -contains $Mode) { . (Join-Path $AppRoot 'lib\engine.ps1') }
# rc10: image subtitles to text
if (@('engine', 'ocr') -contains $Mode) { . (Join-Path $AppRoot 'lib\ocr.ps1') }
if ($Mode -eq 'gui') {
    . (Join-Path $AppRoot 'lib\setup.ps1')
    . (Join-Path $AppRoot 'lib\gui.ps1')
}

# ---------------------------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------------------------
try {
    if (@('analyze', 'summary', 'build', 'lookup', 'probes') -contains $Mode) {
        if ($WorkDir -eq '') { throw '-WorkDir is required.' }
        if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null }
        $planCsv = Join-Path $WorkDir 'plan.csv'
        $cutsFile = Join-Path $WorkDir 'cuts.txt'
    }
    switch ($Mode) {
        'analyze'   { Invoke-Analyze }
        'summary'   { Invoke-Summary }
        'build'     { Invoke-Build }
        'lookup'    { Invoke-Lookup }
        'table'     { Invoke-Table }
        'tables'    { Invoke-Tables }
        'keyframes' { Invoke-Keyframes }
        'srcinfo'   { Invoke-SrcInfo }
        'probes'    { Invoke-Probes }
        'estimate'  { Invoke-Estimate }
        'vpy'       { Invoke-Vpy }
        'vscheck'   { Invoke-VsCheck }
        'index'     { Invoke-Index }
        'gputest'   { Invoke-GpuTest }
        'calibrate' { Invoke-Calibrate }
        'quality'   { Invoke-Quality }
        'watch'     { Invoke-Watch }
        'notify'    { Invoke-Notify }
        'engine'    { Invoke-Engine }
        'audio'     { Invoke-AudioWorker }
        'ocr'       { Invoke-Ocr }
        'gui'       { Start-Gui }
    }
}
catch {
    if ($Mode -eq 'gui') {
        try { [System.IO.File]::AppendAllText((Join-Path $AppRoot 'logs\crash.log'), ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  WINDOW  ' + $_.Exception.ToString() + "`r`n" + $_.InvocationInfo.PositionMessage + "`r`n")) } catch { }
        try {
            Add-Type -AssemblyName PresentationFramework
            $why = $_.Exception.Message
            $inner = $_.Exception.InnerException
            while ($null -ne $inner) { $why += "`n`n" + $inner.Message; $inner = $inner.InnerException }
            [void][System.Windows.MessageBox]::Show(('The window could not start: ' + $why + "`n`n" + $_.InvocationInfo.PositionMessage + "`n`nCtrl+C copies this message."), 'RazAV1')
        }
        catch { }
    }
    if ($Mode -eq 'calibrate') { Write-Output ('FAIL|' + ([string]$_.Exception.Message).Replace('|', '/').Replace("`r", ' ').Replace("`n", ' ')) }
    [Console]::Error.WriteLine('ERROR: ' + $_.Exception.Message)
    exit 1
}
