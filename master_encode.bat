@echo off
if /i "%~1"=="--audio-worker" goto :audio_worker
if /i "%~1"=="--audio-worker2" goto :audio_worker2
setlocal disabledelayedexpansion
title RazAV1
set "JOB_FILE="
if /i "%~1"=="--job" set "JOB_FILE=%~2"

REM The engine of the RazAV1 window. RazAV1.cmd opens the window, which writes a job and runs this
REM script with --job. File names containing an exclamation mark are not supported.
REM bin, tables and vs folders next to this script are used first [portable pack].

set "VER=v1.1.1"
set "SELF=%~f0"
set "HERE=%~dp0"
set "HELPER=%~dp0av1_helper.ps1"
set "CONFIG=%~dp0av1_config.ini"
set "OLD_CP="
for /f "tokens=2 delims=:." %%c in ('chcp') do set "OLD_CP=%%c"
chcp 65001 >nul

REM ==================================================================
REM Settings: these are defaults. av1_config.ini next to this script overrides them,
REM and the GUI Settings window writes that file. Encode recipes live in the profiles folder.
REM ==================================================================
set "SVT_EXE=C:\GrainTables\SvtAv1EncApp.exe"
set "DIR_TABLES=C:\GrainTables"
set "VSPIPE=vspipe"
set "KNLM_DEVICE=0"
set "AUTO_WAIT=60"
set "PREF_LANG=eng"
set "DEFAULT_PROFILE=RAZ Triangle"
REM CPU mode: max = AboveNormal + EcoQoS off + all cores, normal = EcoQoS off, low = BelowNormal [the job sets it]
set "CPU_MODE=max"
REM Extra helper options for the adaptive plan, for example: -Gain 4 -MinSeg 10
set "PLAN_EXTRA="
REM Score every probe against the source [VMAF, or SSIM when ffmpeg has no libvmaf]: 1 = on, 0 = off
set "QUALITY=1"

if exist "%CONFIG%" goto :config_ready
>"%CONFIG%" echo # RazAV1 settings. The GUI writes this file; the .bat reads it.
>>"%CONFIG%" echo SVT_EXE=%SVT_EXE%
>>"%CONFIG%" echo DIR_TABLES=%DIR_TABLES%
>>"%CONFIG%" echo VSPIPE=%VSPIPE%
>>"%CONFIG%" echo KNLM_DEVICE=%KNLM_DEVICE%
>>"%CONFIG%" echo PREF_LANG=%PREF_LANG%
>>"%CONFIG%" echo AUTO_WAIT=%AUTO_WAIT%
>>"%CONFIG%" echo DEFAULT_PROFILE=%DEFAULT_PROFILE%
>>"%CONFIG%" echo QUALITY=%QUALITY%
:config_ready
for /f "usebackq eol=# tokens=1,* delims==" %%A in ("%CONFIG%") do set "%%A=%%B"

REM Portable pack: bin, tables and vs folders next to this script win over the settings above,
REM so the whole folder can be copied to another PC and run as it is.
if exist "%HERE%bin\ffmpeg.exe" set "PATH=%HERE%bin;%PATH%"
if exist "%HERE%bin\SvtAv1EncApp.exe" set "SVT_EXE=%HERE%bin\SvtAv1EncApp.exe"
dir /s /b "%HERE%tables\*.tbl" >nul 2>&1 && set "DIR_TABLES=%HERE%tables"
REM v1: grain tables are generated when missing, so the tables folder next to the script is always usable
if not exist "%DIR_TABLES%\" set "DIR_TABLES=%HERE%tables"
if not exist "%DIR_TABLES%\" mkdir "%DIR_TABLES%" >nul 2>&1
if exist "%HERE%vs\vspipe.exe" set "VSPIPE=%HERE%vs\vspipe.exe"
if exist "%HERE%vs\vspipe.bat" set "VSPIPE=%HERE%vs\vspipe.bat"

if defined JOB_FILE if exist "%JOB_FILE%" goto :have_job
echo RazAV1 runs from its window: open RazAV1.cmd next to this script.
pause
exit /b 1
:have_job
setlocal enabledelayedexpansion
set "QN=0"
call "%JOB_FILE%"
if "%QN%"=="0" exit /b 0

REM ------------------------------------------------------------------
REM Pre-flight checks [the encoder is checked per file: every file names its own]
REM ------------------------------------------------------------------
if not exist "%HELPER%" (
    echo [ERROR] av1_helper.ps1 must sit next to this script:
    echo         "%HELPER%"
    pause
    exit /b 1
)
for %%X in (ffmpeg ffprobe powershell) do (
    where %%X >nul 2>&1
    if errorlevel 1 (
        echo [ERROR] %%X was not found in PATH.
        pause
        exit /b 1
    )
)
set "HAS_ZSCALE=1"
ffmpeg -hide_banner -filters 2>nul | findstr /c:" zscale " >nul
if errorlevel 1 set "HAS_ZSCALE=0"

REM VapourSynth with KNLMeansCL [GPU denoise]. Denoising is GPU-only; without VapourSynth a file that
REM needs denoising stops with a clear reason.
set "HAS_VS=0"
set "VS_EXE="
set "VS_NOTE=not checked"
for /f "usebackq tokens=1,* delims=|" %%A in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode vscheck -Vspipe "%VSPIPE%"`) do (
    if "%%A"=="OK" (
        set "HAS_VS=1"
        set "VS_EXE=%%B"
    ) else (
        set "VS_NOTE=%%B"
    )
)
set "WFN_1=1080p Movie"
set "WFN_2=1080p TV Episode"
set "WFN_3=4K SDR to 1080p"
set "WFN_4=4K HDR to 1080p SDR"
set "WFN_5=Anime"
set "WFN_6=4K SDR to 4K SDR"
set "WFN_7=4K HDR to 4K HDR10"

set "RUN_FLAG=%JOB_DIR%\run.flag"
set "WATCH_INFO=%JOB_DIR%\watch.txt"
set "VID_PROG=%JOB_DIR%\vprog.txt"
set "RESULTS=%JOB_DIR%\results.txt"
set "STATUS_FILE=%JOB_DIR%\status.txt"
set "STOP_FILE=%JOB_DIR%\stop.flag"

REM CPU enforcer and window-title progress run in the background for the whole queue
type nul >"%RUN_FLAG%"
start "" /b powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%HELPER%" -Mode watch -FlagFile "%RUN_FLAG%" -InfoFile "%WATCH_INFO%" -ProgressFile "%VID_PROG%" -CpuMode %CPU_MODE%

for /l %%N in (1,1,%QN%) do call :process_file %%N

REM ------------------------------------------------------------------
REM Queue finished
REM ------------------------------------------------------------------
del "%RUN_FLAG%" >nul 2>&1
if exist "%WATCH_INFO%" del "%WATCH_INFO%" >nul 2>&1
set "ST_STAGE=finished"
set "ST_DETAIL="
call :status
timeout /t 1 /nobreak >nul
title RazAV1 %VER% - finished
set /a N_OK=0, N_FAIL=0, N_SKIP=0
echo.
echo ====================================================================
echo QUEUE FINISHED
echo ====================================================================
if exist "%RESULTS%" for /f "usebackq tokens=1-4 delims=|" %%A in ("%RESULTS%") do (
    if "%%A"=="OK" (
        set /a N_OK+=1
        echo   [OK]   %%B  -  %%C, %%D
    )
    if "%%A"=="FAIL" (
        set /a N_FAIL+=1
        echo   [FAIL] %%B  -  %%C
    )
    if "%%A"=="SKIP" (
        set /a N_SKIP+=1
        echo   [SKIP] %%B  -  %%C
    )
    if "%%A"=="PLAN" (
        set /a N_OK+=1
        echo   [PLAN] %%B  -  %%C
    )
)
echo ====================================================================
powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode notify -Title "RazAV1 %VER%" -Text "%N_OK% finished, %N_FAIL% failed, %N_SKIP% skipped" >nul 2>&1
REM sleep or shut down when the queue is done: the window runs that countdown, with a Cancel button
if defined OLD_CP chcp %OLD_CP% >nul
exit /b 0


REM ==================================================================
REM One file, start to finish
REM ==================================================================
:process_file
setlocal
set "QI=%~1"
set "INPUT=!Q_%QI%!"
if not defined STOP_FILE goto :pf_not_stopped
if not exist "%STOP_FILE%" goto :pf_not_stopped
>>"%RESULTS%" echo(SKIP^|!INPUT!^|stopped before it started
exit /b 0
:pf_not_stopped
REM v1: never encode with blank settings. A missing or unreadable settings file stops this file.
set "S_SRC="
if not exist "%JOB_DIR%\item_%QI%.cmd" goto :pf_item_missing
call "%JOB_DIR%\item_%QI%.cmd"
if defined S_SRC goto :pf_item_loaded
:pf_item_missing
echo [ERROR] The settings for this file could not be read: "%JOB_DIR%\item_%QI%.cmd"
echo         Check that your antivirus did not block or remove it, then start again.
>>"%RESULTS%" echo(FAIL^|!INPUT!^|its settings file could not be read [antivirus?]: %JOB_DIR%\item_%QI%.cmd
exit /b 0
:pf_item_loaded
REM v1: every file can use its own encoder [SVT-AV1, -Essential or -HDR]
if defined S_SVT_EXE set "SVT_EXE=!S_SVT_EXE!"
if not defined S_ENC_NAME set "S_ENC_NAME=SVT-AV1"
if exist "!SVT_EXE!" goto :pf_enc_ok
>>"%RESULTS%" echo(FAIL^|!INPUT!^|!S_ENC_NAME! is not installed: open Setup and updates
exit /b 0
:pf_enc_ok
for %%I in ("!INPUT!") do (
    set "OUTDIR=%%~dpI"
    set "BASENAME=%%~nI"
    set "INEXT=%%~xI"
)
REM v1: output folder from the Output tab [blank = next to the source]. Work files go there too.
if not defined PF_out_dir goto :pf_outdir_done
set "OUTDIR=!PF_out_dir!"
if not "!OUTDIR:~-1!"=="\" set "OUTDIR=!OUTDIR!\"
if not exist "!OUTDIR!" mkdir "!OUTDIR!" >nul 2>&1
if exist "!OUTDIR!" goto :pf_outdir_done
>>"%RESULTS%" echo(FAIL^|!INPUT!^|cannot create the output folder !OUTDIR!
exit /b 0
:pf_outdir_done
set "RAW_VIDEO=!OUTDIR!!BASENAME!_temp_raw.ivf"
set "RAW_AUDIO=!OUTDIR!!BASENAME!_temp_audio.opus"
if /i "%PF_audio_format%"=="copy" set "RAW_AUDIO=!OUTDIR!!BASENAME!_temp_audio.mka"
set "PREVIEW_REEL=!OUTDIR!!BASENAME!_preview_reel.mkv"
set "AUDIO_STATUS=!OUTDIR!!BASENAME!_audio.status"
set "AUDIO_PROG=!OUTDIR!!BASENAME!_audio.progress"
REM 1.1.1-rc5: the optional second audio track [its own file, status and progress]
set "RAW_AUDIO2=!OUTDIR!!BASENAME!_temp_audio2.opus"
set "AUDIO2_STATUS=!OUTDIR!!BASENAME!_audio2.status"
set "AUDIO2_PROG=!OUTDIR!!BASENAME!_audio2.progress"
set "A2_ON=0"
set "RESUME_FILE=!OUTDIR!!BASENAME!_resume.txt"
set "ADAPT_DIR=!OUTDIR!!BASENAME!_plan"
if not exist "!ADAPT_DIR!\plan.csv" if exist "!OUTDIR!!BASENAME!_v4.2_plan\plan.csv" set "ADAPT_DIR=!OUTDIR!!BASENAME!_v4.2_plan"
set "FAIL_REASON="
set "PROBE_DIR="
set "LOG="
set "EST_TIME=N/A"
set "EST_GB=N/A"
set "SUB_RETRY=0"
set "SUBS_TEXT=dropped"
if "%S_SUBS%"=="1" set "SUBS_TEXT=all tracks kept, plus font attachments"
if defined SUB_SEL set "SUBS_TEXT=selected tracks kept, plus font attachments"
set "ST_STAGE=analysing"
set "ST_DETAIL="
set "ST_REEL="
set "DUR_CROP=-"
set "DUR_PLAN=-"
set "DUR_PROBES=-"
set "DUR_VIDEO=-"
set "DUR_FINISH=-"
call :now_unix TA0
call :cpu_text

title [!QI!/!QN!] Analysing - !BASENAME!
call :status
cls
echo ====================================================================
echo [!QI!/!QN!] Analysing: "!BASENAME!"
echo ====================================================================
if not exist "!INPUT!" (
    set "FAIL_REASON=Input file not found."
    goto :pf_fail
)

set "TOTAL_SEC="
for /f "tokens=*" %%a in ('ffprobe -v error -show_entries "format=duration" -of "default=nokey=1:noprint_wrappers=1" "%INPUT%" 2^>nul') do set "TOTAL_SEC=%%a"
echo %TOTAL_SEC%|findstr /r "^[0-9][0-9]*\.*[0-9]*$" >nul
if errorlevel 1 set "TOTAL_SEC=7200"

REM 1.1.1: the item file carries what the window read from the source; ffprobe only runs without it
set "SI_SRC=!INPUT!"
if not defined SI_TEXT call :srcinfo
set "SRC=%S_SRC%"
call :effective_wf
echo    - Source: !SI_TEXT!
if defined WF_FAIL (
    set "FAIL_REASON=!WF_FAIL!"
    goto :pf_fail
)
if defined WF_NOTE echo    - [NOTE] !WF_NOTE!
if "%SRC%"=="4" if "%HAS_ZSCALE%"=="0" (
    set "FAIL_REASON=This ffmpeg build has no zscale [libzimg] filter, which the HDR tonemap needs."
    goto :pf_fail
)

REM ------------------------------------------------------------------
REM Resume: a finished video stream from an earlier run
REM ------------------------------------------------------------------
set "RESUME=0"
if exist "!RESUME_FILE!" if exist "!RAW_VIDEO!" set "RESUME=1"
if "%RESUME%"=="0" goto :pf_fresh
echo.
echo A finished video stream from an earlier run was found and is kept [only audio and mux are redone]:
echo    "!RAW_VIDEO!"
goto :pf_resume

:pf_fresh_clean
if exist "!RAW_VIDEO!" del "!RAW_VIDEO!" >nul 2>&1
:pf_fresh
if exist "!RESUME_FILE!" del "!RESUME_FILE!" >nul 2>&1
goto :pf_normal

:pf_resume
set "FINAL_OUTPUT="
set "AUD2_IDX="
set "AUD2_LANG="
< "%RESUME_FILE%" (
    set /p "FINAL_OUTPUT="
    set /p "FPS="
    set /p "AUD_IDX="
    set /p "AUD_LANG="
    set /p "ENC_NOTE="
    set /p "AUD2_IDX="
    set /p "AUD2_LANG="
)
if not defined FINAL_OUTPUT goto :pf_fresh_clean
set "LOG=!FINAL_OUTPUT:~0,-4!.log"
>>"%LOG%" echo(%DATE% %TIME%  Resumed: video stream reused, audio and mux redone
call :now_unix T0
set "TV=!T0!"
call :audio_topology
call :audio2_setup
call :audio2_resume
set "AUDIO_OK=0"
set "AST=1"
if exist "%AUDIO_STATUS%" if exist "%RAW_AUDIO%" set /p AST=<"%AUDIO_STATUS%"
if "!AST!"=="0" set "AUDIO_OK=1"
if "%AUDIO_OK%"=="1" (
    echo    - The audio from the earlier run is complete too.
    goto :pf_audio_check
)
echo.
echo [4/6] Encoding audio...
title [!QI!/!QN!] Audio - !BASENAME!
if exist "%RAW_AUDIO%" del "%RAW_AUDIO%" >nul 2>&1
del "%RAW_AUDIO%.loud*" >nul 2>&1
call :audio_encode
goto :pf_audio_check

:pf_normal
REM ------------------------------------------------------------------
REM Audio track and topology
REM ------------------------------------------------------------------
REM the window picks the audio track [AUD_IDX, AUD_LANG in the item file]
if not defined AUD_IDX set "AUD_IDX=-1"
if "%AUD_IDX%"=="-1" (
    set "FAIL_REASON=The file has no audio track."
    goto :pf_fail
)
call :audio_topology
call :audio2_setup

REM 1.1: the audio only needs the source and its settings, so it starts now, while the crop scan,
REM plan and probes leave CPU time free. It is then done before the video instead of after it.
REM Analyse-only jobs do not encode, so they leave it out.
set "AUDIO_EARLY=0"
set "FILE_OK=0"
if "%ANALYSE_ONLY%"=="1" goto :pf_audio_early_done
if exist "%AUDIO_STATUS%" del "%AUDIO_STATUS%" >nul 2>&1
if exist "%RAW_AUDIO%" del "%RAW_AUDIO%" >nul 2>&1
del "%RAW_AUDIO%.loud*" >nul 2>&1
if exist "%AUDIO_PROG%" del "%AUDIO_PROG%" >nul 2>&1
call :audio2_clean
start "" /b cmd /c call "%SELF%" --audio-worker
if "%A2_ON%"=="1" start "" /b cmd /c call "%SELF%" --audio-worker2
set "AUDIO_EARLY=1"
echo    - Audio encode started in the background [track %AUD_IDX%, !AUDIO_TEXT!].
if "%A2_ON%"=="1" echo    - Second audio track started next to it [track %AUD2_IDX% !AUD2_LANG!, !AUDIO2_TEXT!].
:pf_audio_early_done

REM 1.1.1: the VapourSynth index of the source is built in the background from here, next to the crop scan
REM and the plan, instead of inside them. :index_wait holds the first VapourSynth step until it is done.
set "INDEX_BG=0"
if /i "%PF_denoiser%"=="knlm" if "%HAS_VS%"=="1" if not "%SRC%"=="5" set "INDEX_BG=1"
if "%INDEX_BG%"=="1" (
    if not exist "!ADAPT_DIR!" mkdir "!ADAPT_DIR!" >nul 2>&1
    if exist "!ADAPT_DIR!\index.done" del "!ADAPT_DIR!\index.done" >nul 2>&1
    start "" /b powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%HELPER%" -Mode index -Source "%INPUT%" -WorkDir "!ADAPT_DIR!" -Vspipe "%VS_EXE%"
)

REM ------------------------------------------------------------------
REM Analysis: frame rate, letterbox crop
REM ------------------------------------------------------------------
echo.
echo [1/6] Reading media parameters and scanning the whole film for black bars...
set "FPS="
for /f "tokens=*" %%F in ('ffprobe -v error -select_streams v:0 -show_entries "stream=r_frame_rate" -of "default=nokey=1:noprint_wrappers=1" "%INPUT%" 2^>nul') do set "FPS=%%F"
if "%FPS%"=="" set "FPS=24000/1001"
if "%FPS%"=="0/0" set "FPS=24000/1001"
echo    - Source frame rate: %FPS%
set "FPSN=24000"
set "FPSD=1001"
for /f "tokens=1,2 delims=/" %%a in ("%FPS%") do (
    set "FPSN=%%a"
    set "FPSD=%%b"
)
if not defined FPSD set "FPSD=1"
for /f "tokens=1 delims=." %%a in ("%FPSN%") do set "FPSN=%%a"
for /f "tokens=1 delims=." %%a in ("%FPSD%") do set "FPSD=%%a"
set /a "P15=15*FPSN/FPSD"

REM Short clips across the whole film [40 per hour, 2 seconds each].
REM The crop is widened to cover every aspect ratio found, so mixed-ratio films keep their full picture.
set "CROP_LIST=%TEMP%\svt_crop_%RANDOM%%RANDOM%.txt"
set "CROP_PTS=%TEMP%\svt_croppts_%RANDOM%%RANDOM%.txt"
if exist "%CROP_LIST%" del "%CROP_LIST%" >nul 2>&1

set "SRC_W=0"
set "SRC_H=0"
for /f "tokens=1,2 delims=," %%W in ('ffprobe -v error -select_streams v:0 -show_entries "stream=width,height" -of "csv=p=0" "%INPUT%" 2^>nul') do (
    set "SRC_W=%%W"
    set "SRC_H=%%X"
)

set "DETECTED_CROP="
set "CROP_FILTER="
set "CROP_UNION="
if /i "%PF_crop%"=="off" (
    echo    - Crop: off [full frame kept, as set for this file]
    goto :pf_crop_done
)

powershell -NoProfile -Command ^
  "$dur = [double]('%TOTAL_SEC%');" ^
  "$count = [int][math]::Max(20, [math]::Round($dur / 3600.0 * 40));" ^
  "$start = $dur * 0.04;" ^
  "$step = ($dur * 0.90) / $count;" ^
  "for ($i = 0; $i -lt $count; $i++) { [math]::Floor($start + ($i + 0.5) * $step) }" > "%CROP_PTS%"

set "CROP_N=0"
for /f %%A in ('type "%CROP_PTS%" ^| find /c /v ""') do set "CROP_N=%%A"
echo    - Scanning %CROP_N% short clips for aspect ratio changes [source %SRC_W%x%SRC_H%]...
for /f "usebackq tokens=*" %%P in ("%CROP_PTS%") do call :cropscan %%P
echo.

REM Merge: ignore one-off outlier clips, widen to the bounding box of the rest, snap near-full edges to full frame
set "CROP_UNION="
set "CROP_TOP="
set "CROP_KINDS=0"
set "CROP_SEEN=0"
for /f "usebackq tokens=1-4 delims=|" %%A in (`powershell -NoProfile -Command ^
  "$srcW = [int]'%SRC_W%'; $srcH = [int]'%SRC_H%';" ^
  "function Snap($s) { $p = $s -split ':'; $w = [int]$p[0]; $h = [int]$p[1]; $x = [int]$p[2]; $y = [int]$p[3]; if ($srcW -gt 0 -and ($srcW - $w) -le 16) { $x = 0; $w = $srcW }; if ($srcH -gt 0 -and ($srcH - $h) -le 16) { $y = 0; $h = $srcH }; return ('{0}:{1}:{2}:{3}' -f $w, $h, $x, $y) };" ^
  "$c = @(Get-Content '%CROP_LIST%' -ErrorAction SilentlyContinue | Where-Object { $_ -match '^[0-9]+:[0-9]+:[0-9]+:[0-9]+$' } | ForEach-Object { Snap $_ });" ^
  "if ($c.Count -eq 0) { exit };" ^
  "$groups = @($c | Group-Object | Sort-Object Count -Descending);" ^
  "$min = 1; if ($c.Count -ge 10) { $min = 2 };" ^
  "$use = @($groups | Where-Object { $_.Count -ge $min });" ^
  "if ($use.Count -eq 0) { $use = $groups };" ^
  "$x1 = 99999; $y1 = 99999; $x2 = 0; $y2 = 0;" ^
  "foreach ($g in $use) { $p = $g.Name -split ':'; $w = [int]$p[0]; $h = [int]$p[1]; $x = [int]$p[2]; $y = [int]$p[3]; if ($x -lt $x1) { $x1 = $x }; if ($y -lt $y1) { $y1 = $y }; if (($x + $w) -gt $x2) { $x2 = $x + $w }; if (($y + $h) -gt $y2) { $y2 = $y + $h } };" ^
  "('{0}:{1}:{2}:{3}|{4}|{5}|{6}' -f ($x2 - $x1), ($y2 - $y1), $x1, $y1, $groups[0].Name, $groups.Count, $c.Count)"`) do (
    set "CROP_UNION=%%A"
    set "CROP_TOP=%%B"
    set "CROP_KINDS=%%C"
    set "CROP_SEEN=%%D"
)
if exist "%CROP_LIST%" del "%CROP_LIST%" >nul 2>&1
if exist "%CROP_PTS%" del "%CROP_PTS%" >nul 2>&1

set "DETECTED_CROP="
set "CROP_FILTER="
if not defined CROP_UNION goto :pf_crop_none
if not "!CROP_TOP!"=="!CROP_UNION!" echo    - [NOTE] Aspect ratio varies: most common area !CROP_TOP!, covering all scenes needs !CROP_UNION!.
if "!CROP_UNION!"=="!SRC_W!:!SRC_H!:0:0" goto :pf_crop_none
set "DETECTED_CROP=crop=!CROP_UNION!"
set "CROP_FILTER=!DETECTED_CROP!,"
echo    - Crop: !DETECTED_CROP! [from !CROP_SEEN! clips, !CROP_KINDS! distinct shapes]
goto :pf_crop_done
:pf_crop_none
echo    - Full frame [no black bars, or mixed aspect ratios that need the whole frame].
:pf_crop_done
set "CUT_CROP=%DETECTED_CROP%"
if not defined CUT_CROP set "CUT_CROP=null"
set "CROP_BOX="
if defined DETECTED_CROP set "CROP_BOX=!CROP_UNION!"
call :now_unix TA1
call :dur TA1 TA0 DUR_CROP

REM ------------------------------------------------------------------
REM Video pipeline
REM ------------------------------------------------------------------
set "KEYINT=120"
set "VB_STRENGTH=%PF_vb_strength%"
set "BASE_SCALE="
set "TABLE_HDR=0"
set "COLOR_OPTS=--color-primaries bt709 --transfer-characteristics bt709 --matrix-coefficients bt709 --color-range studio"
set "HDR_OPTS="
set "TAG_SRC=1080p"

if "%SRC%"=="2" set "TAG_SRC=TVShow"
if "%SRC%"=="3" (
    set "BASE_SCALE=scale=1920:-2:flags=lanczos,"
    set "TAG_SRC=4Kto1080p"
)
if "%SRC%"=="4" (
    set "BASE_SCALE=zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=yuv420p10le,scale=1920:-2:flags=lanczos,"
    set "TAG_SRC=HDRtoSDR_4Kto1080p"
)
if "%SRC%"=="5" (
    set "TAG_SRC=Anime"
    set "KEYINT=240"
    set "VB_STRENGTH=1"
)
if "%SRC%"=="6" set "TAG_SRC=4K_SDR"
if "%SRC%"=="7" (
    set "TAG_SRC=4K_HDR10"
    set "TABLE_HDR=1"
)

REM v1: a smaller output size chosen in the window [only ever scales down; the tonemap workflow keeps its 1080p]
set "TARGET_W="
if defined PF_resize if not "%SRC%"=="4" if %SRC_W% GTR %PF_resize% set "TARGET_W=%PF_resize%"
if defined TARGET_W set "BASE_SCALE=scale=%TARGET_W%:-2:flags=lanczos,"
if "%TARGET_W%"=="1280" set "TAG_SRC=!TAG_SRC!_720p"
if "%TARGET_W%"=="1920" if not "%SRC%"=="3" set "TAG_SRC=!TAG_SRC!_1080p"
REM Output width for VapourSynth and the grain measurement [0 = as the source]
set "SCALE_W=0"
if "%SRC%"=="3" set "SCALE_W=1920"
if "%SRC%"=="4" set "SCALE_W=1920"
if defined TARGET_W set "SCALE_W=%TARGET_W%"
REM rc9: workflow 4 tonemaps HDR to SDR inside VapourSynth [Hable, as ffmpeg's tonemap filter], so it gets
REM KNLMeansCL and the measured plan like every other workflow. ffmpeg keeps its own tonemap [BASE_SCALE]
REM for the scene and grain scan, and for denoiser none.
set "TM_ARG=-Tonemap 0"
if "%SRC%"=="4" set "TM_ARG=-Tonemap 1 -HdrKind %SI_KIND% -Cll "%SI_CLL%" -Mdcv "%SI_MDCV%""

REM HDR passthrough: BT.2020 + PQ [or HLG] tags plus the source's mastering display and light levels
if not "%SRC%"=="7" goto :pf_color_done
set "HDR_TRC=16"
if /i "%SI_KIND%"=="HLG" set "HDR_TRC=18"
if /i "%SI_KIND%"=="HLG" set "TAG_SRC=4K_HLG"
if /i "%SI_KIND%"=="HLG" set "TABLE_HDR=2"
set "COLOR_OPTS=--color-primaries 9 --transfer-characteristics %HDR_TRC% --matrix-coefficients 9 --color-range studio"
REM --enable-hdr is only passed when this encoder build lists it in --help [newer builds may have dropped it;
REM the mastering display and light levels below write the HDR metadata either way]
set "HDR_OPTS="
"%SVT_EXE%" --help 2>&1 | findstr /c:"--enable-hdr" >nul && set "HDR_OPTS=--enable-hdr 1"
if not "!SI_MDCV!"=="-" set HDR_OPTS=!HDR_OPTS! --mastering-display "!SI_MDCV!"
if not "!SI_CLL!"=="-" set HDR_OPTS=!HDR_OPTS! --content-light !SI_CLL!
:pf_color_done

REM GPU-only denoising: without VapourSynth only anime and denoiser none can run, so the file stops here
REM with the reason instead of falling back to the CPU.
if /i "%PF_denoiser%"=="knlm" if "%HAS_VS%"=="0" if not "%SRC%"=="5" (
    set "FAIL_REASON=KNLMeansCL [GPU denoise] needs VapourSynth, which is not ready: !VS_NOTE!. Install it in Setup and updates, or set the denoiser to None."
    goto :pf_fail
)

REM Denoise levels 0-9 on one ladder; the grain choice 1-4 sets level 5, 6, 7 or 8. It is the static strength
REM and the baseline of the film-relative plan; the measured plan does not need it.
set "LEVEL9=7"
if "%S_GRAIN%"=="1" set "LEVEL9=5"
if "%S_GRAIN%"=="2" set "LEVEL9=6"
if "%S_GRAIN%"=="4" set "LEVEL9=8"
set "CAL_TEXT=not measured [static settings, an earlier plan, or measuring switched off]"
REM 1.1 grain amount: percent of the removed grain that is put back [100 = all of it]
set "GRAIN_PCT=%PF_grain_strength%"
if not defined GRAIN_PCT set "GRAIN_PCT=100"

REM ffmpeg's own filter chain: used for the encode only without a denoiser [denoiser none, anime], and as
REM the reference picture of the scans and the quality score
set "VF_PRE=%CROP_FILTER%%BASE_SCALE%format=yuv420p10le"
set "VFILTER=%VF_PRE%"

REM Film grain: pick the table that matches the final canvas size [and HDR, for workflow 7]
set "TABLE="
set "TABLE_KIND="
set "TABLE_HDRMATCH=1"
set "ISO_NUM="
set "TAG_GRAIN=Digital"
set "GRAIN_OPTS=--film-grain 0"
if "%S_GRAIN%"=="2" (
    set "ISO_NUM=200"
    set "TAG_GRAIN=ISO200"
)
if "%S_GRAIN%"=="3" (
    set "ISO_NUM=400"
    set "TAG_GRAIN=ISO400"
)
if "%S_GRAIN%"=="4" (
    set "ISO_NUM=800"
    set "TAG_GRAIN=ISO800"
)
REM v1: a grain ISO chosen in the window [100 to 6400] replaces the 200/400/800 of the grain choice.
REM With the adaptive plan it is the ISO at the film's typical grain level.
if defined ISO_NUM if defined PF_grain_iso (
    set "ISO_NUM=%PF_grain_iso%"
    set "TAG_GRAIN=ISO%PF_grain_iso%"
)

set "OUT_W=%SRC_W%"
set "OUT_H=%SRC_H%"
if defined ISO_NUM call :pick_table
if defined ISO_NUM if not defined TABLE (
    set "FAIL_REASON=No ISO%ISO_NUM% grain table found in %DIR_TABLES%."
    goto :pf_fail
)
if defined TABLE set GRAIN_OPTS=--film-grain 1 --film-grain-denoise 0 --fgs-table "%TABLE%"
REM v1: SVT-AV1's own synthetic grain, only when no grain table is used
if not defined TABLE if defined PF_film_grain if not "%PF_film_grain%"=="0" (
    set "GRAIN_OPTS=--film-grain %PF_film_grain%"
    set "TAG_GRAIN=FG%PF_film_grain%"
)

REM ------------------------------------------------------------------
REM Adaptive plan [per-scene denoise level and grain ISO]
REM ------------------------------------------------------------------
set "ADAPT=0"
if "%S_MODE%"=="2" if defined ISO_NUM if not "%SRC%"=="5" if /i not "%PF_denoiser%"=="none" set "ADAPT=1"
if not "%ADAPT%"=="1" goto :pf_adapt_done

set "BASE_LEVEL=%LEVEL9%"
REM 1.1: with KNLMeansCL and the film's grain measured, every scene's strength and grain come from that
REM measurement [the measured plan]; otherwise the film-relative plan of 1.0 is used
set "MODEL=0"
if /i "%PF_denoiser%"=="knlm" if "%HAS_VS%"=="1" if /i "%PF_knlm_h%"=="auto" set "MODEL=1"
set "PLAN_CSV=!ADAPT_DIR!\plan.csv"
set "PLAN_TABLE=!ADAPT_DIR!\grain_timed.tbl"
set "PRE_FILTER=%CROP_FILTER%%BASE_SCALE%null"
if not exist "!ADAPT_DIR!" mkdir "!ADAPT_DIR!" >nul 2>&1

echo.
echo ====================================================================
echo [1B/6] Adaptive plan: scene cuts, noise per scene, denoise level, grain ISO
echo ====================================================================
if exist "!PLAN_CSV!" findstr /b /c:"start,end,noise,level9,iso_table" "!PLAN_CSV!" >nul 2>&1 || (
    echo    - The earlier plan was made by an older version; analysing again [the scene scan is reused].
    del "!PLAN_CSV!" >nul 2>&1
    del "!ADAPT_DIR!\plan_original.csv" >nul 2>&1
)
REM 1.1.1: a measured plan from before the rc3 grain measurement is analysed again, so its tables get the shape
if exist "!PLAN_CSV!" if "%MODEL%"=="1" findstr /b /c:"key=cal7" "!ADAPT_DIR!\knlm_calibration.txt" >nul 2>&1 || (
    echo    - The earlier plan was made before the new grain measurement; analysing again [the scene scan is reused].
    del "!PLAN_CSV!" >nul 2>&1
    del "!ADAPT_DIR!\plan_original.csv" >nul 2>&1
)
REM rc8: plans from before rc8 [level 9, spike taming] or made with another removal share are analysed again
if exist "!PLAN_CSV!" if "%MODEL%"=="1" findstr /x /c:"share=%PF_knlm_remove%" "!ADAPT_DIR!\plan_rc8.txt" >nul 2>&1 || (
    echo    - The earlier plan was made by an older version or with another removal share; analysing again [the scene scan is reused].
    del "!PLAN_CSV!" >nul 2>&1
    del "!ADAPT_DIR!\plan_original.csv" >nul 2>&1
)
if not exist "!PLAN_CSV!" goto :pf_adapt_analyze
echo An earlier plan for this film is reused [Edit grain plan in the window changes it]:
echo    "!PLAN_CSV!"
goto :pf_adapt_review

:pf_adapt_analyze
title [!QI!/!QN!] Adaptive analysis - !BASENAME!
set "MODEL_ARG="
if "%MODEL%"=="1" call :index_wait
if "%MODEL%"=="1" call :grain_model
if "%MODEL%"=="1" set "MODEL_ARG=-Model "!ADAPT_DIR!\knlm_calibration.txt" -KnlScale %PF_knlm_scale% -Remove %PF_knlm_remove%"
set "ST_STAGE=adaptive"
call :status
powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode analyze -Source "%INPUT%" -WorkDir "%ADAPT_DIR%" -Crop "%CUT_CROP%" -PreFilter "%PRE_FILTER%" -Duration %TOTAL_SEC% -BaseLevel %BASE_LEVEL% -BaseIso %ISO_NUM% !MODEL_ARG! %PLAN_EXTRA%
if errorlevel 1 goto :pf_adapt_failed

:pf_adapt_review
powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode summary -WorkDir "%ADAPT_DIR%"
if errorlevel 1 goto :pf_adapt_failed

REM 1.1.1: a measured plan's tables get the grain shape saved with the film's measurement
set "BUILD_MODEL="
REM rc8: with the removal share and the low-light protection, the grain put back in dark tones is lowered by
REM what the protection keeps there
set "BUILD_LL=0.35"
if "%PF_knlm_lowlight%"=="0" set "BUILD_LL=0"
if "%MODEL%"=="1" set "BUILD_MODEL=-Model "%ADAPT_DIR%\knlm_calibration.txt" -Remove %PF_knlm_remove% -LowLight !BUILD_LL!"
powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode build -WorkDir "%ADAPT_DIR%" -TableDir "%DIR_TABLES%" -OutW %OUT_W% -OutH %OUT_H% -Hdr %TABLE_HDR% -GrainPct %GRAIN_PCT% !BUILD_MODEL!
if errorlevel 1 goto :pf_adapt_failed
if not exist "!PLAN_TABLE!" goto :pf_adapt_failed
set "TAG_GRAIN=%TAG_GRAIN%-Adaptive"
goto :pf_adapt_done

:pf_adapt_failed
echo.
echo [WARNING] The adaptive plan failed. Falling back to static settings.
set "ADAPT=0"
echo    - Using static denoise and grain settings.
:pf_adapt_done
call :now_unix TA2
call :dur TA2 TA1 DUR_PLAN

REM Analyse-only jobs from the window stop here, so the plan can be edited before the encode
if not "%ANALYSE_ONLY%"=="1" goto :pf_full_run
if "%ADAPT%"=="1" goto :pf_plan_only_ok
>>"%RESULTS%" echo(FAIL^|!BASENAME!^|no plan was made: adaptive mode needs a grain table and a non-anime workflow
goto :pf_end
:pf_plan_only_ok
echo    - Plan ready: "!PLAN_CSV!"
>>"%RESULTS%" echo(PLAN^|!BASENAME!^|plan ready^|!DUR_PLAN!
goto :pf_end
:pf_full_run

REM ------------------------------------------------------------------
REM Denoiser: KNLMeansCL on the GPU through VapourSynth
REM ------------------------------------------------------------------
set "USE_VS=0"
if /i "%PF_denoiser%"=="knlm" if "%HAS_VS%"=="1" set "USE_VS=1"
if "%SRC%"=="5" set "USE_VS=0"
set "DN_TEXT=none"
if "%SRC%"=="5" set "DN_TEXT=none [anime]"
if not "%USE_VS%"=="1" goto :pf_vpy_done
if not exist "!ADAPT_DIR!" mkdir "!ADAPT_DIR!" >nul 2>&1
set "VPY=!ADAPT_DIR!\encode.vpy"
set "VPY_PLAN="
if "%ADAPT%"=="1" set "VPY_PLAN=-PlanDir "!ADAPT_DIR!""
REM 1.1: one fixed ladder of strengths; the window's GPU strength is already in a measured plan's levels
set "VPY_SCALE=%PF_knlm_scale%"
if not defined VPY_SCALE set "VPY_SCALE=1.0"
if "%ADAPT%"=="1" if "%MODEL%"=="1" set "VPY_SCALE=1.0"
set "VPY_PROTECT=0.5"
if "%PF_knlm_protect%"=="0" set "VPY_PROTECT=0"
set "VPY_SKIN=0.4"
if "%PF_knlm_skin%"=="0" set "VPY_SKIN=0"
REM 1.1.1: low-light protection [dim areas keep part of the source, luma and colour]
set "VPY_LOWLIGHT=0.35"
if "%PF_knlm_lowlight%"=="0" set "VPY_LOWLIGHT=0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode vpy -Source "%INPUT%" -OutFile "%VPY%" -Fps "%FPS%" -CropBox "%CROP_BOX%" -ScaleW %SCALE_W% %TM_ARG% -Denoiser knlm -KnlScale %VPY_SCALE% -Protect %VPY_PROTECT% -Skin %VPY_SKIN% -LowLight %VPY_LOWLIGHT% -ChromaH %PF_knlm_chroma% -KnlD %PF_knlm_d% -KnlA %PF_knlm_a% -DeviceId %KNLM_DEVICE% -Level %LEVEL9% %VPY_PLAN% >nul
if errorlevel 1 goto :pf_vs_failed
echo.
call :index_wait
echo    - Preparing VapourSynth [starts KNLMeansCL on GPU %KNLM_DEVICE%]...
set "ST_STAGE=indexing"
call :status
call "%VS_EXE%" --info "%VPY%" >nul 2>"%ADAPT_DIR%\vs_error.txt"
if errorlevel 1 goto :pf_vs_failed
set "DN_TEXT=KNLMeansCL [GPU %KNLM_DEVICE%, d=%PF_knlm_d% a=%PF_knlm_a%, chroma x%PF_knlm_chroma%, detail protection %VPY_PROTECT%, skin protection %VPY_SKIN%, low-light protection %VPY_LOWLIGHT%]"
if "%ADAPT%"=="1" if "%MODEL%"=="1" set "DN_TEXT=!DN_TEXT! - level per scene from its measured grain"
if not "%ADAPT%"=="1" set "DN_TEXT=!DN_TEXT! - level %LEVEL9% x%VPY_SCALE%"
REM rc3: a protection VapourSynth could not build is shown and logged, not skipped quietly
set "VS_WARN="
for /f "usebackq delims=" %%W in (`findstr /b /c:"RazAV1 warning:" "%ADAPT_DIR%\vs_error.txt" 2^>nul`) do if not defined VS_WARN set "VS_WARN=%%W"
if defined VS_WARN echo    [WARNING] !VS_WARN!
if defined VS_WARN set "DN_TEXT=!DN_TEXT! [!VS_WARN!; see vs_error.txt in the plan folder]"
goto :pf_vpy_done
:pf_vs_failed
REM 1.1: no CPU fallback any more; the reason is in vs_error.txt
set "USE_VS=0"
echo [ERROR] VapourSynth could not run this film:
if exist "!ADAPT_DIR!\vs_error.txt" type "!ADAPT_DIR!\vs_error.txt"
set "FAIL_REASON=VapourSynth could not run this film [KNLMeansCL GPU denoise], see vs_error.txt in the plan folder: !ADAPT_DIR!"
goto :pf_fail
:pf_vpy_done

REM Dark-scene options from the profile [SVT-AV1 4.x]
set "SVT_EXTRA="
if not "%PF_luma_bias%"=="0" set "SVT_EXTRA=--luminance-qp-bias %PF_luma_bias%"
if "%PF_enable_qm%"=="1" set "SVT_EXTRA=!SVT_EXTRA! --enable-qm 1 --qm-min %PF_qm_min%"
if not "%PF_sharpness%"=="0" set "SVT_EXTRA=!SVT_EXTRA! --sharpness %PF_sharpness%"

REM v1: output name from the pattern [Output tab]: {name} {res} {grain} {encoder} {crf}
if not defined PF_out_name set "PF_out_name={name}_AV1_{res}_{grain}"
set "ONAME=!PF_out_name!"
set "ONAME=!ONAME:{name}=%BASENAME%!"
set "ONAME=!ONAME:{res}=%TAG_SRC%!"
set "ONAME=!ONAME:{grain}=%TAG_GRAIN%!"
set "ONAME=!ONAME:{encoder}=%S_ENC_NAME%!"
set "ONAME=!ONAME:{crf}=%S_CRF%!"
set "FINAL_OUTPUT=!OUTDIR!!ONAME!.mkv"
REM an output that already exists: number [default] adds " (2)", skip leaves it, replace overwrites it
if not exist "!FINAL_OUTPUT!" goto :pf_name_ok
if /i "%PF_out_exists%"=="replace" goto :pf_name_ok
if /i not "%PF_out_exists%"=="skip" goto :pf_name_number
echo.
echo [SKIP] "!FINAL_OUTPUT!" already exists [Output tab: skip].
>>"%RESULTS%" echo(SKIP^|!BASENAME!^|already exists: !FINAL_OUTPUT!
goto :pf_end
:pf_name_number
set "ONUM=2"
:pf_name_loop
if exist "!OUTDIR!!ONAME! (!ONUM!).mkv" set /a ONUM+=1
if exist "!OUTDIR!!ONAME! (!ONUM!).mkv" goto :pf_name_loop
set "ONAME=!ONAME! (!ONUM!)"
set "FINAL_OUTPUT=!OUTDIR!!ONAME!.mkv"
:pf_name_ok
set "LOG=!OUTDIR!!ONAME!.log"

REM SVT-AV1 settings. A blank preset or CRF [CRF 0] leaves the encoder's own default.
REM stock=1 profiles pass only what was set by hand: the encoder [or its fork] decides everything else.
if defined PF_keyint set "KEYINT=%PF_keyint%"
set "SVT_RATE="
if defined PF_preset set "SVT_RATE=--preset %PF_preset%"
if not "%S_CRF%"=="0" if not "%S_CRF%"=="" set "SVT_RATE=!SVT_RATE! --crf %S_CRF%"
REM Tune and variance boost from the window [blank = profile or encoder default; boost 0 = off]
set "TUNE_OPT="
if defined PF_tune set "TUNE_OPT=--tune %PF_tune%"
set "VB_OPT="
if defined PF_vboost set "VB_OPT=--enable-variance-boost 1 --variance-boost-strength %PF_vboost%"
if "%PF_vboost%"=="0" set "VB_OPT=--enable-variance-boost 0"
if "%PF_stock%"=="1" goto :pf_svt_stock
if not defined TUNE_OPT set "TUNE_OPT=--tune 0"
if not defined VB_OPT set "VB_OPT=--enable-variance-boost 1 --variance-boost-strength %VB_STRENGTH%"
set SVT_BASE=!SVT_RATE! !TUNE_OPT! --keyint %KEYINT% --enable-overlays 1 !VB_OPT! --scd 1 --tile-columns 1 --tile-rows 0 --lp 0 %COLOR_OPTS% %HDR_OPTS% %SVT_EXTRA% %PF_svt_params%
goto :pf_svt_base_done
:pf_svt_stock
set "SVT_K="
if defined PF_keyint set "SVT_K=--keyint %PF_keyint%"
set SVT_BASE=!SVT_RATE! !SVT_K! !TUNE_OPT! !VB_OPT! %COLOR_OPTS% %HDR_OPTS% %SVT_EXTRA% %PF_svt_params%
:pf_svt_base_done
set SVT_OPTS=%SVT_BASE% %GRAIN_OPTS%

set "CROP_TEXT=no crop"
if defined DETECTED_CROP set "CROP_TEXT=!DETECTED_CROP!"
set "ENC_NOTE=RazAV1 %VER% / !S_ENC_NAME! / !PF_name! / !WFN_%SRC%! / !TAG_GRAIN! / CRF %S_CRF% / preset %PF_preset% / !CROP_TEXT! / denoise !DN_TEXT!"

cls
echo ====================================================================
echo [!QI!/!QN!] "!BASENAME!"
echo Source:   !SI_TEXT!
echo Encoder:  !S_ENC_NAME!  ["!SVT_EXE!"]
echo Profile:  !PF_name!: !WFN_%SRC%! / !TAG_GRAIN!
echo SVT-AV1:  !SVT_BASE!
echo Denoise:  !DN_TEXT!
echo Video:    %FPS% fps, crop: !CROP_TEXT!
echo Audio:    track %AUD_IDX% [!AUD_LANG!], !IN_CH! ch [!IN_LAYOUT!] to !AUDIO_LAYOUT!, !AUDIO_TEXT!
if "%A2_ON%"=="1" echo Audio 2:  track %AUD2_IDX% [!AUD2_LANG!], !IN2_CH! ch [!IN2_LAYOUT!] to !AUDIO2_LAYOUT!, !AUDIO2_TEXT! [not the default track]
if "%SRC%"=="7" echo HDR:      kept as !SI_KIND!, mastering !SI_MDCV!, MaxCLL,MaxFALL !SI_CLL!
if "%ADAPT%"=="1" (
    if "%MODEL%"=="1" (
        echo Grain:    measured per scene: denoise level 0-9 from each scene's own grain, %GRAIN_PCT%%% of the removed grain put back
    ) else (
        echo Grain:    adaptive, film-relative: grain ISO by scene [ISO %ISO_NUM% at the film's typical grain], %GRAIN_PCT%%% grain, denoise level 1-9 [baseline level %BASE_LEVEL%]
    )
    echo Plan:     "!PLAN_CSV!"
) else if defined TABLE (
    echo Grain:    !TAG_GRAIN! at %GRAIN_PCT%%%, table "!TABLE!" [!TABLE_KIND!, canvas !OUT_W!x!OUT_H!]
) else (
    echo Grain:    off
)
echo Subs:     !SUBS_TEXT!
echo CPU:      !CPU_TEXT!
echo Output:   "!FINAL_OUTPUT!"
echo ====================================================================
if "%ADAPT%"=="0" if defined TABLE if "!TABLE_KIND!"=="closest size" echo [WARNING] No exact table for !OUT_W!x!OUT_H! and none could be made, using the closest one.
if not "%TABLE_HDR%"=="0" if defined TABLE if "!TABLE_HDRMATCH!"=="0" echo [WARNING] No HDR grain table for ISO %ISO_NUM%, so an SDR one is used on HDR video. Grain strength across brightness will differ.

>"%LOG%" echo(RazAV1 %VER% - %DATE% %TIME%
>>"%LOG%" echo(Input:    !INPUT!
>>"%LOG%" echo(Source:   !SI_TEXT!
>>"%LOG%" echo(Encoder:  !S_ENC_NAME! ["!SVT_EXE!"]
>>"%LOG%" echo(Settings: !ENC_NOTE!
if "%USE_VS%"=="1" >>"%LOG%" echo(Filter:   VapourSynth script !VPY!
if not "%USE_VS%"=="1" >>"%LOG%" echo(Filter:   !VFILTER!
if "%ADAPT%"=="1" (
    >>"%LOG%" echo(SVT:      !SVT_BASE! --film-grain 1 --film-grain-denoise 0 --fgs-table "!PLAN_TABLE!"
) else (
    >>"%LOG%" echo(SVT:      !SVT_OPTS!
)
>>"%LOG%" echo(Audio:    track %AUD_IDX% [!AUD_LANG!], !IN_CH! ch [!IN_LAYOUT!] to !AUDIO_LAYOUT!, !AUDIO_TEXT!
if "%A2_ON%"=="1" >>"%LOG%" echo(Audio 2:  track %AUD2_IDX% [!AUD2_LANG!], !IN2_CH! ch [!IN2_LAYOUT!] to !AUDIO2_LAYOUT!, !AUDIO2_TEXT! [not the default track]
>>"%LOG%" echo(Subs:     !SUBS_TEXT!
>>"%LOG%" echo(Denoise:  !DN_TEXT!
if "%USE_VS%"=="1" >>"%LOG%" echo(KNLM:     !CAL_TEXT!
if "%ADAPT%"=="1" >>"%LOG%" echo(Plan:     !PLAN_CSV!

REM ------------------------------------------------------------------
REM Sample probes [6 per hour, 15s each], placed by the helper:
REM no intro or end credits, starting on scene cuts, every denoise level covered
REM ------------------------------------------------------------------
echo [2/6] Choosing probe points...
title [!QI!/!QN!] Probes - !BASENAME!
set "ST_STAGE=probes"
set "ST_DETAIL=0/0"
call :status
set "PROBE_DIR=%TEMP%\svt_probe_%RANDOM%%RANDOM%"
REM 1.1.1-rc6: a user name with letters outside plain ASCII would break the probe paths for SVT-AV1
set "ASC_CHK=!TEMP!"
call :is_ascii ASC_CHK
if "!IS_ASCII!"=="0" call :stage_dir
if "!IS_ASCII!"=="0" if defined STAGE set "PROBE_DIR=!STAGE!\svt_probe_%RANDOM%%RANDOM%"
mkdir "%PROBE_DIR%" >nul 2>&1
set "PTS_FILE=%PROBE_DIR%\sample_points.txt"
set "CONCAT_LIST=%PROBE_DIR%\concat_list.txt"
set "PLAN_ARG="
if "%ADAPT%"=="1" set "PLAN_ARG=-PlanDir "!ADAPT_DIR!" -TableDir "%DIR_TABLES%" -OutW %OUT_W% -OutH %OUT_H% -Hdr %TABLE_HDR% -GrainPct %GRAIN_PCT%"
if "%ADAPT%"=="0" if exist "!ADAPT_DIR!\cuts.txt" set "PLAN_ARG=-CutList "!ADAPT_DIR!\cuts.txt""
set "CREDITS_AT=%TOTAL_SEC%"
set "PROBE_INFO="
for /f "usebackq tokens=1-4* delims=|" %%A in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode probes -Source "%INPUT%" -WorkDir "%PROBE_DIR%" -Duration %TOTAL_SEC% -Crop "%CUT_CROP%" -Fps "%FPS%" -OutFile "%PTS_FILE%" %PLAN_ARG%`) do (
    if "%%A"=="INFO" (
        set "CREDITS_AT=%%D"
        set "PROBE_INFO=%%E"
    )
)
if exist "%PTS_FILE%" (
    echo    - !PROBE_INFO!
) else (
    echo    - [NOTE] Smart probe placement failed, using evenly spaced probes.
    powershell -NoProfile -Command ^
      "$dur = [double]('%TOTAL_SEC%');" ^
      "$hours = [math]::Max(1, [math]::Round($dur / 3600.0, 1));" ^
      "$count = [math]::Max(6, [math]::Round($hours * 6));" ^
      "$start = $dur * 0.05;" ^
      "$end = $dur * 0.92;" ^
      "$step = ($end - $start) / ($count + 1);" ^
      "for ($i = 1; $i -le $count; $i++) { [math]::Floor($start + ($i * $step)) }" > "%PTS_FILE%"
)
>>"%LOG%" echo(Probes:   !PROBE_INFO!

set "TOTAL_PROBES=0"
for /f %%A in ('type "%PTS_FILE%" ^| find /c /v ""') do set "TOTAL_PROBES=%%A"

set /a SAMPLE_COUNT=0
set /a PROBE_FAIL=0
set "PROBE_ERR=none"
set /a PROBE_CS=0
set /a PROBE_VOK=0
REM 1.1.1: with a plan each line also carries the probe's level, ISO and grain table [no lookup per probe]
for /f "usebackq tokens=1,2,3,4*" %%T in ("%PTS_FILE%") do (
    set /a SAMPLE_COUNT+=1
    call :probe !SAMPLE_COUNT! %%T %%U %%V %%W "%%X"
)

REM v7: quality score of every probe against the source
set "Q_TEXT="
set "Q_BAND="
set "Q_SHORT="
if "%QUALITY%"=="1" if %PROBE_VOK% GTR 0 call :quality

REM Size estimate weighted by how much of the film each denoise level covers [end credits count as cheap];
REM time estimate from the probe encode speed, corrected for the start-up cost of short clips
set "EST_GB=N/A"
set "EST_TIME=N/A"
set "EST_METHOD=plain"
set "EST_PLAN="
if "%ADAPT%"=="1" set "EST_PLAN=-PlanDir "!ADAPT_DIR!""
REM 1.1: probes through VapourSynth pay a start-up cost [vspipe and KNLMeansCL start for every probe]
REM that the long encode pays once, so their speed is scaled up more. Measured: 72.3 fps predicted,
REM 81.2 fps real with the old factor 1.15; 1.1: 66.8 predicted, 82.3 real with 1.27 [needed 1.56];
REM 1.1 tests: 73.2 predicted, 68.4 real with 1.5 [needed 1.40], so 1.45.
if "%USE_VS%"=="1" set "EST_PLAN=!EST_PLAN! -SpeedFactor 1.45"
set "EST_PCT="
for /f "usebackq tokens=1-4 delims=|" %%E in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode estimate -Source "%INPUT%" -ProbeDir "%PROBE_DIR%" -PointsFile "%PTS_FILE%" -Duration %TOTAL_SEC% -CreditsAt %CREDITS_AT% -AudioKbps %EST_AKBPS% -Fps "%FPS%" -ProbeCs %PROBE_CS% -ProbeOk %PROBE_VOK% %EST_PLAN%`) do (
    set "EST_GB=%%E"
    set "EST_TIME=%%F"
    set "EST_METHOD=%%G"
    if not "%%H"=="-" set "EST_PCT=%%H"
)
call :now_unix TA3
call :dur TA3 TA2 DUR_PROBES

REM ------------------------------------------------------------------
REM Preview reel
REM ------------------------------------------------------------------
echo [3/6] Assembling preview reel...
if exist "%CONCAT_LIST%" (
    ffmpeg -y -nostdin -v error -f concat -safe 0 -i "%CONCAT_LIST%" -c copy "%PREVIEW_REEL%" >nul 2>&1
)
rmdir /s /q "%PROBE_DIR%" >nul 2>&1
set "PROBE_DIR="

echo --------------------------------------------------------------------
echo [ESTIMATE] Probes: %SAMPLE_COUNT% run, %PROBE_FAIL% failed
if defined EST_PCT (
    echo [ESTIMATE] Predicted final size: ~%EST_GB% GB, !EST_PCT!%% smaller than the source [including the audio, !EST_METHOD!]
) else (
    echo [ESTIMATE] Predicted final size: ~%EST_GB% GB [including the audio, !EST_METHOD!]
)
echo [ESTIMATE] Predicted encode time: ~%EST_TIME%
if defined Q_TEXT echo [QUALITY]  !Q_TEXT!
if defined Q_BAND echo [BANDING]  !Q_BAND!
if exist "!PREVIEW_REEL!" echo [PREVIEW]  Playable reel: "!PREVIEW_REEL!"
if exist "!PREVIEW_REEL!" set "ST_REEL=!PREVIEW_REEL!"
echo --------------------------------------------------------------------
>>"%LOG%" echo(Estimate: ~%EST_GB% GB [!EST_PCT!%% smaller], ~%EST_TIME% [%SAMPLE_COUNT% probes, %PROBE_FAIL% failed]
if defined Q_TEXT >>"%LOG%" echo(Quality:  !Q_TEXT!
if defined Q_BAND >>"%LOG%" echo(Banding:  !Q_BAND!

if %PROBE_FAIL% GEQ %SAMPLE_COUNT% (
    set "FAIL_REASON=Every probe failed, so the full encode was not started. Encoder message: !PROBE_ERR!"
    goto :pf_fail
)

REM The window answers through a small file: Y encode, N skip, H hold [wait without a time limit]
if not "%APPROVE%"=="1" goto :pf_encode
set "ST_STAGE=approve"
set "ST_DETAIL="
call :status
set "ANS_FILE=%JOB_DIR%\answer_%QI%.txt"
if exist "%ANS_FILE%" del "%ANS_FILE%" >nul 2>&1
echo.
echo Waiting for your answer in the window [Encode, Wait or Skip]. Encoding starts by itself in %AUTO_WAIT% s.
set /a AW=0
set "HOLD=0"
:pf_gui_wait
if exist "%ANS_FILE%" goto :pf_gui_answer
if "%HOLD%"=="0" set /a AW+=1
if "%HOLD%"=="0" if !AW! GTR %AUTO_WAIT% goto :pf_encode
timeout /t 1 /nobreak >nul
goto :pf_gui_wait
:pf_gui_answer
set "ANS="
set /p ANS=<"%ANS_FILE%"
del "%ANS_FILE%" >nul 2>&1
if /i "%ANS%"=="H" set "HOLD=1"
if /i "%ANS%"=="H" goto :pf_gui_wait
if /i not "%ANS%"=="N" goto :pf_encode
>>"%RESULTS%" echo(SKIP^|!BASENAME!^|skipped after the preview
>>"%LOG%" echo(Skipped after the preview.
echo Skipped.
goto :pf_end

REM ------------------------------------------------------------------
REM Full encode
REM ------------------------------------------------------------------
:pf_encode
REM v1: keyframes on the main scene cuts [profile key scene_kf=1]
set "KF_OPT="
if not "%PF_scene_kf%"=="1" goto :pf_kf_done
echo.
echo Keyframes at scene cuts...
set "KF_FILE=!ADAPT_DIR!\keyframes.txt"
if exist "!KF_FILE!" del "!KF_FILE!" >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode keyframes -Source "%INPUT%" -WorkDir "%ADAPT_DIR%" -Crop "%CUT_CROP%" -Duration %TOTAL_SEC% -Fps %FPS% -OutFile "!KF_FILE!"
if exist "!KF_FILE!" for /f "usebackq delims=" %%K in ("!KF_FILE!") do set "KF_OPT=--force-key-frames %%K"
if not defined KF_OPT echo [WARNING] No scene cuts found: the encoder places the keyframes on its own.
if defined KF_OPT >>"%LOG%" echo(Keyframes: on scene cuts, list in "!KF_FILE!"
:pf_kf_done
call :now_unix T0
>"%WATCH_INFO%" echo(!QI!/!QN!^|!BASENAME!^|%TOTAL_SEC%
if exist "%VID_PROG%" del "%VID_PROG%" >nul 2>&1

echo.
REM the audio started at the beginning of this file [analyse-only jobs stop before this point]
if exist "%AUDIO_STATUS%" (
    echo [4/6] Audio encode: already finished during the analysis.
) else (
    echo [4/6] Audio encode: still running from the start of this file.
)

echo.
echo [5/6] Encoding video with SVT-AV1 [audio runs in parallel, progress also in the window title]...
echo.
title [!QI!/!QN!] Encoding - !BASENAME!
set "ST_STAGE=encoding"
set "ST_DETAIL="
call :status
REM 1.1.1-rc6: SvtAv1EncApp reads its command line in the old Windows code page, so a name like
REM "Sh[o-macron]gun" reaches it as "Shogun" and the path is not found. Paths with such letters go through
REM an ASCII-only folder and the finished stream is moved back afterwards.
set "SVT_OUT=!RAW_VIDEO!"
set "SVT_TBL="
if defined TABLE set "SVT_TBL=!TABLE!"
if "%ADAPT%"=="1" set "SVT_TBL=!PLAN_TABLE!"
call :svt_stage
if "%ADAPT%"=="1" set SVT_OPTS=%SVT_BASE% --film-grain 1 --film-grain-denoise 0 --fgs-table "%SVT_TBL%"
if not "%ADAPT%"=="1" if "%SVT_STAGED%"=="1" if defined TABLE set SVT_OPTS=%SVT_BASE% --film-grain 1 --film-grain-denoise 0 --fgs-table "%SVT_TBL%"
if defined KF_OPT set "SVT_OPTS=!SVT_OPTS! !KF_OPT!"
if "%USE_VS%"=="1" goto :pf_encode_vs
if "%ADAPT%"=="1" pushd "%ADAPT_DIR%"
ffmpeg -nostdin -threads 0 -v error -nostats -progress "%VID_PROG%" -i "%INPUT%" -map 0:v:0 -vf "%VFILTER%" -r %FPS% -pix_fmt yuv420p10le -strict -1 -f yuv4mpegpipe - | "%SVT_EXE%" -i stdin --progress 2 %SVT_OPTS% -b "%SVT_OUT%"
set "VRC=%errorlevel%"
if "%ADAPT%"=="1" popd
goto :pf_encode_done
:pf_encode_vs
"%VS_EXE%" -c y4m -a "progress=%VID_PROG%" "%VPY%" - | "%SVT_EXE%" -i stdin --progress 2 %SVT_OPTS% -b "%SVT_OUT%"
set "VRC=%errorlevel%"
:pf_encode_done
if "%SVT_STAGED%"=="1" call :svt_unstage
call :now_unix TV
call :dur TV T0 DUR_VIDEO
REM 1.1: real speed of the video encode [frames of the film / encode time], for History
set "VID_FPS="
set "TSI=0"
for /f "tokens=1 delims=." %%a in ("%TOTAL_SEC%") do set /a "TSI=%%a" 2>nul
set /a "VSEC=TV-T0"
if !VSEC! LSS 0 set /a "VSEC+=86400"
if !VSEC! GTR 0 if !TSI! GTR 0 (
    set /a "VFR=TSI*FPSN/FPSD"
    set /a "VF10=VFR*10/VSEC"
    set /a "VFI=VF10/10, VFD=VF10%%10"
    set "VID_FPS=!VFI!.!VFD!"
)
if exist "%VID_PROG%" del "%VID_PROG%" >nul 2>&1

if not "%VRC%"=="0" (
    set "FAIL_REASON=Video encoding failed with code %VRC%. Check the parameters."
    goto :pf_fail
)
if not exist "%RAW_VIDEO%" (
    set "FAIL_REASON=The video stream was not created."
    goto :pf_fail
)

REM The video stream is done: remember what is needed to resume after a crash
>"%RESUME_FILE%" echo(!FINAL_OUTPUT!
>>"%RESUME_FILE%" echo(%FPS%
>>"%RESUME_FILE%" echo(%AUD_IDX%
>>"%RESUME_FILE%" echo(!AUD_LANG!
>>"%RESUME_FILE%" echo(!ENC_NOTE!
>>"%RESUME_FILE%" echo(%AUD2_IDX%
>>"%RESUME_FILE%" echo(!AUD2_LANG!

echo.
if exist "%AUDIO_STATUS%" (
    echo Audio encode already finished.
) else (
    echo Waiting for the audio encode to finish...
)
set "ST_STAGE=audio"
call :status
set /a WAIT_TICKS=0
:pf_wait_audio
set "A_DONE=0"
if exist "%AUDIO_STATUS%" set "A_DONE=1"
if "%A2_ON%"=="1" if not exist "%AUDIO2_STATUS%" set "A_DONE=0"
if "%A_DONE%"=="1" goto :pf_audio_check
set /a WAIT_TICKS+=1
if %WAIT_TICKS% GTR 600 (
    set "FAIL_REASON=The audio encode timed out. The finished video stream was kept, so run the file again to resume."
    goto :pf_fail
)
set /a SHOW_TICK=WAIT_TICKS %% 5
if %SHOW_TICK%==1 call :audio_percent
timeout /t 2 /nobreak >nul
goto :pf_wait_audio

:pf_audio_check
set "AUDIO_RC=1"
if exist "%AUDIO_STATUS%" set /p AUDIO_RC=<"%AUDIO_STATUS%"
if not "%AUDIO_RC%"=="0" (
    set "FAIL_REASON=The audio encode failed for track %AUD_IDX%. The video stream was kept, so run the file again to resume."
    goto :pf_fail
)
if not exist "%RAW_AUDIO%" (
    set "FAIL_REASON=The audio stream was not created. The video stream was kept, so run the file again to resume."
    goto :pf_fail
)

set "OUT_CH=0"
for /f %%C in ('ffprobe -v error -select_streams a:0 -show_entries "stream=channels" -of "default=nokey=1:noprint_wrappers=1" "%RAW_AUDIO%" 2^>nul') do set "OUT_CH=%%C"
if "%OUT_CH%"=="%AUDIO_CH%" (
    echo    - Audio check OK: !IN_CH! ch [!IN_LAYOUT!] became %OUT_CH% ch [!AUDIO_LAYOUT!]
) else (
    echo [WARNING] Audio channel mismatch: expected %AUDIO_CH% ch, the file has %OUT_CH% ch. Listen to it before deleting the source.
    >>"%LOG%" echo(WARNING: audio channel mismatch, expected %AUDIO_CH% ch, got %OUT_CH% ch
)
if exist "%RAW_AUDIO%.loud" (
    set "LOUD_NOTE="
    set /p LOUD_NOTE=<"%RAW_AUDIO%.loud"
    echo    - Loudness: !LOUD_NOTE!
    >>"%LOG%" echo(Loudness: !LOUD_NOTE!
    del "%RAW_AUDIO%.loud" >nul 2>&1
)
REM 1.1.1-rc5: a second track that failed is left out with a warning; the film still gets its main track
set "A2_MUX=0"
if not "%A2_ON%"=="1" goto :pf_a2_done
set "A2RC=1"
if exist "%AUDIO2_STATUS%" set /p A2RC=<"%AUDIO2_STATUS%"
if not "!A2RC!"=="0" goto :pf_a2_bad
if not exist "%RAW_AUDIO2%" goto :pf_a2_bad
set "A2_MUX=1"
echo    - Second audio track OK: track %AUD2_IDX% [!AUD2_LANG!], !AUDIO2_TEXT!
if exist "%RAW_AUDIO2%.loud" (
    set "LOUD_NOTE="
    set /p LOUD_NOTE=<"%RAW_AUDIO2%.loud"
    echo    - Loudness 2: !LOUD_NOTE!
    >>"%LOG%" echo(Loudness 2: !LOUD_NOTE!
    del "%RAW_AUDIO2%.loud" >nul 2>&1
)
goto :pf_a2_done
:pf_a2_bad
echo [WARNING] The second audio track [track %AUD2_IDX%] failed, so the file gets only the main track.
>>"%LOG%" echo(WARNING: the second audio track [track %AUD2_IDX%] failed, the file has only the main track
:pf_a2_done

REM ------------------------------------------------------------------
REM Mux
REM ------------------------------------------------------------------
:pf_mux
set "ST_STAGE=muxing"
call :status
echo.
echo ====================================================================
echo [6/6] Muxing final container [chapters kept, subtitles: !SUBS_TEXT!]...
echo ====================================================================
title [!QI!/!QN!] Muxing - !BASENAME!
set "SUB_MAP=-sn"
set "SUB_CODEC="
if "%S_SUBS%"=="1" if "%SUB_RETRY%"=="0" set "SUB_MAP=-map 2:s? -map 2:t?"
if defined SUB_SEL if "%SUB_RETRY%"=="0" set "SUB_MAP=!SUB_SEL!"
if "%S_SUBS%"=="1" for %%X in (.mp4 .m4v .mov) do if /i "%INEXT%"=="%%X" set "SUB_CODEC=-c:s srt"
if not defined AUD_LANG set "AUD_LANG=und"
REM 1.1.1-rc5: the second track is input 3 and audio stream 1; the main track stays the default
set "A2_IN="
set "A2_OPT="
if "%A2_MUX%"=="1" set A2_IN=-i "!RAW_AUDIO2!"
if "%A2_MUX%"=="1" set "A2_OPT=-map 3:a:0 -metadata:s:a:1 language=!AUD2_LANG! -disposition:v:0 default -disposition:a:0 default -disposition:a:1 0"

ffmpeg -nostdin -y -v error -stats -fflags +genpts -r %FPS% -i "%RAW_VIDEO%" -i "%RAW_AUDIO%" -i "%INPUT%" %A2_IN% ^
  -map 0:v:0 -map 1:a:0 %A2_OPT% %SUB_MAP% ^
  -c copy %SUB_CODEC% ^
  -map_chapters 2 ^
  -map_metadata:g -1 ^
  -metadata:s:a:0 language=%AUD_LANG% ^
  -metadata "comment=!ENC_NOTE!" ^
  -cues_to_front 1 -reserve_index_space 100k -max_interleave_delta 0 ^
  "%FINAL_OUTPUT%"
set "MRC=%errorlevel%"

if not "%MRC%"=="0" goto :pf_mux_failed
if not exist "%FINAL_OUTPUT%" goto :pf_mux_failed

del "%RAW_VIDEO%" >nul 2>&1
del "%RAW_AUDIO%" >nul 2>&1
del "%AUDIO_STATUS%" >nul 2>&1
del "%AUDIO_PROG%" >nul 2>&1
call :audio2_clean
del "%RESUME_FILE%" >nul 2>&1

set "FSIZE=0"
for %%F in ("!FINAL_OUTPUT!") do set "FSIZE=%%~zF"
set "ACT_GB=N/A"
for /f %%G in ('powershell -NoProfile -Command "[math]::Round(%FSIZE% / 1GB, 2).ToString([Globalization.CultureInfo]::InvariantCulture)"') do set "ACT_GB=%%G"

set "T1=%T0%"
call :now_unix T1
set /a "ELAPSED=T1-T0"
if !ELAPSED! LSS 0 set /a "ELAPSED+=86400"
set /a EH=ELAPSED/3600, EM=ELAPSED%%3600/60
call :dur T1 TV DUR_FINISH

echo.
echo ====================================================================
echo SUCCESS  [file !QI! of !QN!]
echo Output:  "!FINAL_OUTPUT!"
echo Size:    %ACT_GB% GB [estimated %EST_GB% GB]
if defined Q_TEXT echo Quality: !Q_TEXT!
if defined Q_BAND echo Banding: !Q_BAND!
echo Time:    %EH%h %EM%m [estimated %EST_TIME%]
if defined VID_FPS echo Speed:   !VID_FPS! fps on average [video encode]
echo Steps:   crop !DUR_CROP!, plan !DUR_PLAN!, probes !DUR_PROBES!, video !DUR_VIDEO!, finish !DUR_FINISH!
echo ====================================================================
>>"%LOG%" echo(Result:   OK, %ACT_GB% GB in %EH%h %EM%m - %DATE% %TIME%
>>"%LOG%" echo(Timing:   crop scan !DUR_CROP!, adaptive plan !DUR_PLAN!, probes !DUR_PROBES!, video encode !DUR_VIDEO!, audio wait and mux !DUR_FINISH!
if defined VID_FPS >>"%LOG%" echo(Speed:    !VID_FPS! fps on average in the video encode
>>"%RESULTS%" echo(OK^|!BASENAME!^|%ACT_GB% GB^|%EH%h %EM%m^|!Q_SHORT!^|!FINAL_OUTPUT!^|!VID_FPS!
set "FILE_OK=1"
goto :pf_end

:pf_mux_failed
if "%S_SUBS%"=="1" if "%SUB_RETRY%"=="0" (
    echo [WARNING] The mux failed with subtitles. Trying again without them...
    >>"%LOG%" echo(WARNING: mux with subtitles failed, retried without subtitles
    set "SUB_RETRY=1"
    set "SUBS_TEXT=dropped after a failed first try"
    goto :pf_mux
)
set "FAIL_REASON=The final mux failed. The temporary streams were kept, so run the file again to resume."
goto :pf_fail

:pf_fail
echo.
echo [ERROR] !FAIL_REASON!
if defined LOG >>"%LOG%" echo(FAILED: !FAIL_REASON!
>>"%RESULTS%" echo(FAIL^|!BASENAME!^|!FAIL_REASON!
if defined PROBE_DIR if exist "%PROBE_DIR%" rmdir /s /q "%PROBE_DIR%" >nul 2>&1
timeout /t 5 /nobreak >nul

:pf_end
REM 1.1: a file that stopped early [skipped, failed, plan only] must not leave the early audio encode
REM running or its half-written file behind. A finished video stream [resume file] keeps its audio.
if "%AUDIO_EARLY%"=="1" if not "%FILE_OK%"=="1" if not exist "%RESUME_FILE%" call :audio_stop
exit /b 0

:audio_stop
powershell -NoProfile -Command "$t = $env:RAW_AUDIO; $t2 = [string]$env:RAW_AUDIO2; Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'ffmpeg.exe' -and $_.CommandLine -and ($_.CommandLine.Contains($t) -or ($t2 -ne '' -and $_.CommandLine.Contains($t2))) } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }" >nul 2>&1
timeout /t 1 /nobreak >nul
if exist "%RAW_AUDIO%" del "%RAW_AUDIO%" >nul 2>&1
del "%RAW_AUDIO%.loud*" >nul 2>&1
if exist "%AUDIO_STATUS%" del "%AUDIO_STATUS%" >nul 2>&1
if exist "%AUDIO_PROG%" del "%AUDIO_PROG%" >nul 2>&1
call :audio2_clean
exit /b 0


REM ==================================================================
REM Settings subroutines
REM ==================================================================

:cpu_text
set "CPU_TEXT=max  [AboveNormal priority, EcoQoS off, all cores]"
if /i "%CPU_MODE%"=="normal" set "CPU_TEXT=normal  [EcoQoS off, normal priority]"
if /i "%CPU_MODE%"=="low" set "CPU_TEXT=low  [BelowNormal priority, the PC stays smooth]"
exit /b 0

:srcinfo
REM Reads SI_SRC. Sets SI_KIND [SDR, HDR10, HLG, DV5], SI_MDCV, SI_CLL and SI_TEXT [the helper prints
REM W|H|KIND|DVPROFILE|DVCOMPAT|HDR10PLUS|SUGGEST|DURATION|MASTERING|CLL|TEXT; the window uses the rest]
set "SI_KIND=SDR"
set "SI_MDCV=-"
set "SI_CLL=-"
set "SI_TEXT=unknown [the helper could not read the file]"
for /f "usebackq tokens=1-11 delims=|" %%A in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode srcinfo -Source "%SI_SRC%"`) do (
    set "SI_KIND=%%C"
    set "SI_MDCV=%%I"
    set "SI_CLL=%%J"
    set "SI_TEXT=%%K"
)
exit /b 0

:effective_wf
REM In: SRC [chosen workflow] and SI_KIND. Out: SRC adjusted to the file, WF_NOTE, WF_FAIL.
set "WF_NOTE="
set "WF_FAIL="
if /i not "%SI_KIND%"=="SDR" goto :ewf_hdr
if "%SRC%"=="4" (
    set "SRC=3"
    set "WF_NOTE=The source is SDR, so workflow 4 [tonemap] runs as 3 [plain downscale]."
)
if "%SRC%"=="7" (
    set "SRC=6"
    set "WF_NOTE=The source is SDR, so workflow 7 [HDR10] runs as 6 [4K SDR]."
)
exit /b 0
:ewf_hdr
if "%SRC%"=="3" (
    set "SRC=4"
    set "WF_NOTE=The source is HDR, so workflow 3 runs as 4 [tonemap to SDR]."
)
if "%SRC%"=="6" (
    set "SRC=7"
    set "WF_NOTE=The source is HDR, so workflow 6 runs as 7 [HDR10 kept]."
)
for %%W in (1 2 5) do if "%SRC%"=="%%W" set "WF_NOTE=The source is HDR but workflow %%W is SDR, so colours will look washed out. Workflows 4 and 7 handle HDR."
if /i "%SI_KIND%"=="DV5" if "%SRC%"=="4" set "WF_NOTE=Dolby Vision profile 5 has no HDR10 base layer, so the tonemap may give a green or purple tint."
if /i "%SI_KIND%"=="DV5" if "%SRC%"=="7" set "WF_FAIL=Dolby Vision profile 5 has no HDR10 base layer, so it cannot be kept as HDR10. Use workflow 4."
exit /b 0

:audio_topology
REM Reads the real channel layout and picks the target from the audio settings:
REM   PF_audio_format   opus [default] or copy [the original track, untouched]
REM   PF_audio_channels auto [default: 6 or more channels become 5.1], keep [7.1 stays 7.1], or stereo
REM   PF_audio_kbps     blank = by channel count, or a number
REM   PF_audio_norm     1 [default] = EBU R128 loudness, 0 = level untouched
REM   PF_audio_loudness 1.1.1: the loudness target in LUFS: -16 [as 1.1.0], -18 [default since rc7] or -20
REM   PF_audio_dialogue 1.1.1: centre channel [dialogue] lift in dB: 0, 2 [default] or 4
set "IN_CH=0"
set "IN_LAYOUT=unknown"
for /f "tokens=1,2 delims=," %%A in ('ffprobe -v error -select_streams a:%AUD_IDX% -show_entries "stream=channels,channel_layout" -of "csv=p=0" "%INPUT%" 2^>nul') do (
    set "IN_CH=%%A"
    set "IN_LAYOUT=%%B"
)
if "%IN_CH%"=="0" set "IN_CH=6"
if not defined PF_audio_format set "PF_audio_format=opus"
if not defined PF_audio_channels set "PF_audio_channels=auto"
if not defined PF_audio_norm set "PF_audio_norm=1"
if not defined PF_audio_loudness set "PF_audio_loudness=-18"
if not defined PF_audio_dialogue set "PF_audio_dialogue=2"
set "AL_OK=0"
for %%L in (-16 -18 -20) do if "%PF_audio_loudness%"=="%%L" set "AL_OK=1"
if "%AL_OK%"=="0" set "PF_audio_loudness=-18"
set "AL_OK=0"
for %%L in (0 2 4) do if "%PF_audio_dialogue%"=="%%L" set "AL_OK=1"
if "%AL_OK%"=="0" set "PF_audio_dialogue=2"
set "AUDIO_TWOPASS=0"
if /i "%PF_audio_format%"=="copy" goto :at_copy

REM auto: 6 or more channels [5.1, 6.1, 7.1] become 5.1, everything else keeps its own shape
set "AUDIO_LAYOUT=5.1"
set "AUDIO_CH=6"
set "AUDIO_KBPS=%PF_audio_51_kbps%"
if not defined AUDIO_KBPS set "AUDIO_KBPS=256"
if "%IN_CH%"=="5" (
    set "AUDIO_LAYOUT=5.0"
    set "AUDIO_CH=5"
    set "AUDIO_KBPS=224"
)
for %%N in (2 3 4) do if "%IN_CH%"=="%%N" (
    set "AUDIO_LAYOUT=stereo"
    set "AUDIO_CH=2"
    set "AUDIO_KBPS=160"
)
if "%IN_CH%"=="1" (
    set "AUDIO_LAYOUT=mono"
    set "AUDIO_CH=1"
    set "AUDIO_KBPS=96"
)
REM keep: the source's own channels [Opus can carry up to 7.1]
if /i not "%PF_audio_channels%"=="keep" goto :at_not_keep
if "%IN_CH%"=="8" set "AUDIO_LAYOUT=7.1"
if "%IN_CH%"=="8" set "AUDIO_CH=8"
if "%IN_CH%"=="8" set "AUDIO_KBPS=384"
if "%IN_CH%"=="7" set "AUDIO_LAYOUT=6.1"
if "%IN_CH%"=="7" set "AUDIO_CH=7"
if "%IN_CH%"=="7" set "AUDIO_KBPS=320"
if "%IN_CH%"=="4" set "AUDIO_LAYOUT=quad"
if "%IN_CH%"=="4" set "AUDIO_CH=4"
if "%IN_CH%"=="4" set "AUDIO_KBPS=224"
if "%IN_CH%"=="3" set "AUDIO_LAYOUT=3.0"
if "%IN_CH%"=="3" set "AUDIO_CH=3"
if "%IN_CH%"=="3" set "AUDIO_KBPS=192"
:at_not_keep
if /i not "%PF_audio_channels%"=="stereo" goto :at_not_stereo
if %IN_CH% LSS 2 goto :at_not_stereo
set "AUDIO_LAYOUT=stereo"
set "AUDIO_CH=2"
set "AUDIO_KBPS=160"
:at_not_stereo
if defined PF_audio_kbps set "AUDIO_KBPS=%PF_audio_kbps%"
set "AUDIO_BR=%AUDIO_KBPS%k"

REM AUDIO_PRE shapes the channels first, so the loudness is measured on the final mix.
REM aformat also relabels 5.1[side] to 5.1, which libopus requires.
set "AUDIO_PRE=aformat=channel_layouts=%AUDIO_LAYOUT%"
REM 1.1.1: 7.1 to 5.1 with a fixed matrix instead of ffmpeg's automatic one: the back and side
REM surrounds both go into the 5.1 surrounds at -3 dB, the front, centre and LFE stay as they are.
set "DLG_G="
if "%PF_audio_dialogue%"=="2" set "DLG_G=1.2589"
if "%PF_audio_dialogue%"=="4" set "DLG_G=1.5849"
set "FCX=FC"
if defined DLG_G set "FCX=%DLG_G%*FC"
set "AUDIO_DLG=0"
set "AUDIO_MATRIX=0"
if "%AUDIO_LAYOUT%"=="5.1" if /i "%IN_LAYOUT%"=="7.1" (
    set "AUDIO_PRE=pan=5.1|FL=FL|FR=FR|FC=%FCX%|LFE=LFE|BL=0.7071*BL+0.7071*SL|BR=0.7071*BR+0.7071*SR"
    set "AUDIO_MATRIX=1"
    if defined DLG_G set "AUDIO_DLG=1"
)
REM 1.1.1: dialogue. Films keep the voices in the centre channel, so lifting only that channel makes speech
REM clearer without touching music and effects. Layouts with a centre: 3.0, 5.0, 5.1, 6.1, 7.1 [channel 2].
REM A stereo mix from 5.1 or more gets the lift before the downmix.
if not defined DLG_G goto :at_dlg_done
if "%AUDIO_MATRIX%"=="1" goto :at_dlg_done
set "PANC="
for %%L in (3.0 5.0 5.1 6.1 7.1) do if "%AUDIO_LAYOUT%"=="%%L" set "PANC=pan=%AUDIO_LAYOUT%|c0=c0|c1=c1|c2=%DLG_G%*c2"
if defined PANC for /L %%i in (3,1,7) do if %%i LSS %AUDIO_CH% set "PANC=!PANC!|c%%i=c%%i"
if defined PANC (
    set "AUDIO_PRE=!AUDIO_PRE!,!PANC!"
    set "AUDIO_DLG=1"
)
if "%AUDIO_LAYOUT%"=="stereo" if %IN_CH% GEQ 6 (
    set "AUDIO_PRE=aformat=channel_layouts=5.1,pan=5.1|c0=c0|c1=c1|c2=%DLG_G%*c2|c3=c3|c4=c4|c5=c5,aformat=channel_layouts=stereo"
    set "AUDIO_DLG=1"
)
:at_dlg_done
set "AUDIO_DLG_TEXT="
if "%AUDIO_DLG%"=="1" set "AUDIO_DLG_TEXT=, dialogue +%PF_audio_dialogue% dB"
REM Probes only need the size, so they skip the loudness work.
set "AUDIO_PROBE_FILTER=%AUDIO_PRE%,aresample=48000"
REM 1.1.1: two passes. The audio encode first measures the whole track [ebur128], then applies one fixed gain
REM to the target and a peak limiter at -3 dBFS, so quiet and loud scenes keep their distance. The
REM single-pass loudnorm below [it rides the level up and down] is only the fallback when the measurement fails.
set "AUDIO_FILTER=%AUDIO_PRE%,loudnorm=I=%PF_audio_loudness%:LRA=11:TP=-1.5,aresample=48000"
set "AUDIO_TWOPASS=1"
set "AUDIO_TEXT=Opus %AUDIO_BR%, loudness %PF_audio_loudness% LUFS [measured, one gain, peaks limited]%AUDIO_DLG_TEXT%"
if "%PF_audio_norm%"=="0" set "AUDIO_FILTER=%AUDIO_PROBE_FILTER%"
if "%PF_audio_norm%"=="0" set "AUDIO_TWOPASS=0"
if "%PF_audio_norm%"=="0" set "AUDIO_TEXT=Opus %AUDIO_BR%, level untouched%AUDIO_DLG_TEXT%"
exit /b 0

:at_copy
REM The original track goes into the file as it is. Its bitrate is only needed for the size estimate.
set "AUDIO_LAYOUT=%IN_LAYOUT%"
set "AUDIO_CH=%IN_CH%"
set "AUDIO_FILTER="
set "AUDIO_PROBE_FILTER="
set "A_BPS="
for /f "tokens=*" %%B in ('ffprobe -v error -select_streams a:%AUD_IDX% -show_entries "stream=bit_rate:stream_tags=BPS,BPS-eng" -of "default=nokey=1:noprint_wrappers=1" "%INPUT%" 2^>nul') do call :at_bps "%%B"
set "AUDIO_KBPS=3500"
if %IN_CH% LEQ 2 set "AUDIO_KBPS=640"
if defined A_BPS set /a "AUDIO_KBPS=A_BPS/1000"
set "AUDIO_BR=copy"
set "AUDIO_TEXT=kept as it is [copy, about %AUDIO_KBPS% kb/s]"
exit /b 0

:audio2_setup
REM 1.1.1-rc5: the optional second audio track. PF_audio_second off [default], same [the same steps as the
REM main track, with its own channels and loudness] or copy [untouched]. The track is the one the window
REM picked, or the best track in another language than the main one [not commentary]; none = one track.
set "A2_ON=0"
set "AUDIO2_KBPS=0"
set "AUDIO2_TEXT="
set "EST_AKBPS=%AUDIO_KBPS%"
if not defined PF_audio_second set "PF_audio_second=off"
if /i "%PF_audio_second%"=="off" exit /b 0
REM AUD2_IDX and AUD2_LANG come from the item file [the window's pick] or, on resume, from the resume file
if not defined AUD2_IDX set "AUD2_IDX=-1"
if "%AUD2_IDX%"=="%AUD_IDX%" set "AUD2_IDX=-1"
if "%AUD2_IDX%"=="-1" (
    echo    - Second audio track: there is no track in another language, so the file gets one audio track.
    exit /b 0
)
if not defined AUD2_LANG set "AUD2_LANG=und"
REM the second track's own shape, by the same rules; then the main track's values are put back
set "A2_SAVE_IDX=%AUD_IDX%"
set "A2_SAVE_FMT=%PF_audio_format%"
set "AUD_IDX=%AUD2_IDX%"
if /i "%PF_audio_second%"=="copy" set "PF_audio_format=copy"
call :audio_topology
set "AUDIO2_FMT=!PF_audio_format!"
set "AUDIO2_FILTER=!AUDIO_FILTER!"
set "AUDIO2_PRE=!AUDIO_PRE!"
set "AUDIO2_BR=!AUDIO_BR!"
set "AUDIO2_TWOPASS=!AUDIO_TWOPASS!"
set "AUDIO2_KBPS=!AUDIO_KBPS!"
set "AUDIO2_LAYOUT=!AUDIO_LAYOUT!"
set "AUDIO2_TEXT=!AUDIO_TEXT!"
set "IN2_CH=!IN_CH!"
set "IN2_LAYOUT=!IN_LAYOUT!"
set "AUD_IDX=%A2_SAVE_IDX%"
set "PF_audio_format=%A2_SAVE_FMT%"
call :audio_topology
set "RAW_AUDIO2=!OUTDIR!!BASENAME!_temp_audio2.opus"
if /i "%AUDIO2_FMT%"=="copy" set "RAW_AUDIO2=!OUTDIR!!BASENAME!_temp_audio2.mka"
set /a "EST_AKBPS=AUDIO_KBPS+AUDIO2_KBPS"
set "A2_ON=1"
exit /b 0

:audio2_clean
if exist "%RAW_AUDIO2%" del "%RAW_AUDIO2%" >nul 2>&1
del "%RAW_AUDIO2%.loud*" >nul 2>&1
if exist "%AUDIO2_STATUS%" del "%AUDIO2_STATUS%" >nul 2>&1
if exist "%AUDIO2_PROG%" del "%AUDIO2_PROG%" >nul 2>&1
exit /b 0

:audio2_resume
REM a resumed file finishes its second track here [the main track follows]
if not "%A2_ON%"=="1" exit /b 0
set "A2RC=1"
if exist "%AUDIO2_STATUS%" if exist "%RAW_AUDIO2%" set /p A2RC=<"%AUDIO2_STATUS%"
if "!A2RC!"=="0" exit /b 0
echo    - Encoding the second audio track [track %AUD2_IDX%]...
call :audio2_clean
call :audio2_encode
exit /b 0

:audio2_encode
REM Runs the shared audio encode with the second track's values. Only %%-variables [the worker has no
REM delayed expansion]; setlocal keeps the main track's values untouched in the calling process.
setlocal
set "AUD_IDX=%AUD2_IDX%"
set "RAW_AUDIO=%RAW_AUDIO2%"
set "AUDIO_STATUS=%AUDIO2_STATUS%"
set "AUDIO_PROG=%AUDIO2_PROG%"
set "AUDIO_FILTER=%AUDIO2_FILTER%"
set "AUDIO_PRE=%AUDIO2_PRE%"
set "AUDIO_BR=%AUDIO2_BR%"
set "AUDIO_TWOPASS=%AUDIO2_TWOPASS%"
set "PF_audio_format=%AUDIO2_FMT%"
call :audio_encode
endlocal
exit /b 0

:at_bps
REM first plain number wins [bit_rate, then the BPS tag mkvmerge writes]
if defined A_BPS exit /b 0
echo(%~1| findstr /r "^[0-9][0-9]*$" >nul || exit /b 0
set "A_BPS=%~1"
exit /b 0

:cropscan
REM %1 = start second of a 2 second clip. The limit is a fraction so 8-bit and 10-bit sources both work.
set "LASTCROP="
for /f "tokens=2 delims==" %%K in ('ffmpeg -hide_banner -nostdin -ss %~1 -i "%INPUT%" -t 2 -an -sn -vf "cropdetect=limit=0.094:round=16:reset=0" -f null - 2^>^&1 ^| findstr /r "crop=[0-9]*:[0-9]*:[0-9]*:[0-9]*"') do set "LASTCROP=%%K"
if defined LASTCROP >>"%CROP_LIST%" echo %LASTCROP%
<nul set /p "=."
exit /b 0

:is_ascii
REM %1 = name of a variable. IS_ASCII=1 when its value has only plain ASCII letters, 0 otherwise.
set "IS_ASCII=1"
for /f %%R in ('powershell -NoProfile -Command "if ($env:%~1 -match '[\u0080-\uffff]') { 0 } else { 1 }"') do set "IS_ASCII=%%R"
exit /b 0

:stage_dir
REM Finds a writable folder with an ASCII-only path -> STAGE [empty when none is found].
REM The root of the output drive comes first, so the finished stream is moved without copying.
set "STAGE="
set "STG_C1="
for %%D in ("!OUTDIR!") do set "STG_C1=%%~dD"
if defined STG_C1 if not "!STG_C1:~1,1!"==":" set "STG_C1="
if defined STG_C1 set "STG_C1=!STG_C1!\RazAV1_work"
for %%C in ("!STG_C1!" "!PUBLIC!\RazAV1_work" "!SystemDrive!\RazAV1_work") do if not defined STAGE if not "%%~C"=="" call :stage_try "%%~C"
set "IS_ASCII=0"
exit /b 0

:stage_try
set "STG_T=%~1"
if "!STG_T:~0,1!"=="\" exit /b 0
call :is_ascii STG_T
if "!IS_ASCII!"=="0" exit /b 0
if not exist "!STG_T!\" mkdir "!STG_T!" >nul 2>&1
(>"!STG_T!\write.tmp" echo x) 2>nul
if exist "!STG_T!\write.tmp" (
    del "!STG_T!\write.tmp" >nul 2>&1
    set "STAGE=!STG_T!"
)
exit /b 0

:svt_stage
REM In: SVT_OUT [stream to write], SVT_TBL [grain table, may be empty]. When either path has letters
REM SVT-AV1 cannot read, both are pointed at an ASCII-only folder and SVT_STAGED=1.
set "SVT_STAGED=0"
set "SVT_CHK=!SVT_OUT! !SVT_TBL!"
call :is_ascii SVT_CHK
if "!IS_ASCII!"=="1" exit /b 0
call :stage_dir
if not defined STAGE (
    echo [WARNING] The file path has letters SVT-AV1 cannot read and no ASCII-only work folder was found.
    if defined LOG >>"%LOG%" echo(Warning: non-ASCII path and no ASCII-only work folder found, SVT-AV1 may fail.
    exit /b 0
)
REM leftovers from a stopped encode [a stream still being written is locked and stays]
del /q "!STAGE!\enc_*.ivf" >nul 2>&1
set "STG_TAG=!RANDOM!!RANDOM!"
set "SVT_OUT=!STAGE!\enc_!STG_TAG!.ivf"
if defined SVT_TBL (
    copy /y "!SVT_TBL!" "!STAGE!\grain_!STG_TAG!.tbl" >nul 2>&1
    set "SVT_TBL=!STAGE!\grain_!STG_TAG!.tbl"
)
set "SVT_STAGED=1"
echo    The file name has letters SVT-AV1 cannot read, so it writes to "!STAGE!" first.
if defined LOG >>"%LOG%" echo(SVT paths staged in !STAGE! [non-ASCII letters in the path]
exit /b 0

:svt_unstage
REM Moves the finished stream to its real name and removes the staged table
if defined SVT_TBL if exist "!SVT_TBL!" del "!SVT_TBL!" >nul 2>&1
if not exist "!SVT_OUT!" exit /b 0
if not "%VRC%"=="0" (
    del "!SVT_OUT!" >nul 2>&1
    exit /b 0
)
move /y "!SVT_OUT!" "!RAW_VIDEO!" >nul 2>&1
if exist "!SVT_OUT!" (
    echo [WARNING] Could not move the stream from "!SVT_OUT!" to "!RAW_VIDEO!".
    if defined LOG >>"%LOG%" echo(Could not move !SVT_OUT! to !RAW_VIDEO!
)
exit /b 0

:pick_table
REM Needs ISO_NUM. Works out the final canvas size, then asks the helper for the closest table.
if "%OUT_W%"=="0" set "OUT_W=1920"
if "%OUT_H%"=="0" set "OUT_H=1080"
if defined DETECTED_CROP for /f "tokens=1,2 delims=:" %%A in ("!CROP_UNION!") do (
    set "OUT_W=%%A"
    set "OUT_H=%%B"
)
set "SCALED=0"
set "SCALE_TO=1920"
if "%SRC%"=="3" set "SCALED=1"
if "%SRC%"=="4" set "SCALED=1"
if defined TARGET_W (
    set "SCALED=1"
    set "SCALE_TO=%TARGET_W%"
)
if "%SCALED%"=="1" for /f "tokens=1,2" %%A in ('powershell -NoProfile -Command "$w = [double]%OUT_W%; $h = [double]%OUT_H%; $t = [double]%SCALE_TO%; Write-Output ('%SCALE_TO% ' + ([math]::Round($h * $t / $w / 2) * 2))"') do (
    set "OUT_W=%%A"
    set "OUT_H=%%B"
)
set "TABLE="
set "TABLE_KIND="
set "TABLE_HDRMATCH=1"
for /f "usebackq tokens=1-3 delims=|" %%A in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode table -TableDir "%DIR_TABLES%" -Iso %ISO_NUM% -OutW %OUT_W% -OutH %OUT_H% -Hdr %TABLE_HDR% -GrainPct %GRAIN_PCT% 2^>nul`) do (
    set "TABLE=%%A"
    set "TABLE_KIND=%%B"
    set "TABLE_HDRMATCH=%%C"
)
if "!TABLE_KIND!"=="exact" set "TABLE_KIND=exact size"
if "!TABLE_KIND!"=="made" set "TABLE_KIND=made for this size"
if "!TABLE_KIND!"=="nearest" set "TABLE_KIND=closest size"
exit /b 0

:probe
REM %1 = probe number, %2 = start second, %3 = start frame [empty for the fallback points],
REM %4 %5 %6 = denoise level, grain ISO and table from the probes file [empty without them]
set "PN=%~1"
set "PT=%~2"
set "PF0=%~3"
set "ST_DETAIL=%PN%/%TOTAL_PROBES%"
call :status
for /f "tokens=1 delims=." %%a in ("%PT%") do set /a "PTI=%%a"
if not defined PF0 set /a "PF0=PTI*FPSN/FPSD"
set /a "PF1=PF0+P15-1"
set /a "TH=PTI/3600, TM=(PTI%%3600)/60, TSS=PTI%%60"
set "TM=0%TM%"
set "TSS=0%TSS%"
set "TS=%TH%:%TM:~-2%:%TSS:~-2%"
title [!QI!/!QN!] Probe !PN!/!TOTAL_PROBES! - !BASENAME!
set "PVF=%VFILTER%"
set POPTS=%SVT_OPTS%
set "PINFO="
if "%ADAPT%"=="1" if not "%~6"=="" (
    set POPTS=%SVT_BASE% --film-grain 1 --film-grain-denoise 0 --fgs-table "%~6"
    set "PINFO=  [denoise level %~4, ISO%~5]"
)
if "%ADAPT%"=="1" if "%~6"=="" call :probe_adapt
echo    - Probe %PN% of %TOTAL_PROBES% at [%TS%]%PINFO%

call :now_cs
set /a "PT_A=NOW_CS"
if "%USE_VS%"=="1" goto :probe_vs
ffmpeg -nostdin -threads 0 -v error -ss %PT% -i "%INPUT%" -t 15 -map 0:v:0 -vf "%PVF%" -r %FPS% -pix_fmt yuv420p10le -strict -1 -f yuv4mpegpipe - 2>nul | "%SVT_EXE%" -i stdin --progress 0 %POPTS% -b "%PROBE_DIR%\p_%PN%.ivf" >nul 2>"%PROBE_DIR%\svt_%PN%.txt"
goto :probe_video_done
:probe_vs
"%VS_EXE%" -c y4m -s %PF0% -e %PF1% -a start=%PF0% -a end=%PF1% "%VPY%" - 2>nul | "%SVT_EXE%" -i stdin --progress 0 %POPTS% -b "%PROBE_DIR%\p_%PN%.ivf" >nul 2>"%PROBE_DIR%\svt_%PN%.txt"
:probe_video_done
call :now_cs
set /a "PT_D=NOW_CS-PT_A"
if %PT_D% LSS 0 set /a "PT_D+=8640000"
REM An .ivf with only its 32-byte header means the encoder stopped before the first frame
set "PV_OK=0"
if exist "%PROBE_DIR%\p_%PN%.ivf" for %%Z in ("%PROBE_DIR%\p_%PN%.ivf") do if %%~zZ GTR 1024 set "PV_OK=1"
if "%PV_OK%"=="0" goto :probe_no_video
set /a "PROBE_CS+=PT_D, PROBE_VOK+=1"

if /i "%PF_audio_format%"=="copy" ffmpeg -y -nostdin -v error -ss %PT% -i "%INPUT%" -t 15 -map 0:a:%AUD_IDX% -c:a copy "%PROBE_DIR%\a_%PN%.mka" >nul 2>&1
if /i not "%PF_audio_format%"=="copy" ffmpeg -y -nostdin -v error -ss %PT% -i "%INPUT%" -t 15 -map 0:a:%AUD_IDX% -c:a libopus -b:a %AUDIO_BR% -vbr on -frame_duration:a 20 -af "%AUDIO_PROBE_FILTER%" "%PROBE_DIR%\a_%PN%.mka" >nul 2>&1

ffmpeg -y -nostdin -v error -r %FPS% -i "%PROBE_DIR%\p_%PN%.ivf" -i "%PROBE_DIR%\a_%PN%.mka" -c copy "%PROBE_DIR%\chunk_%PN%.mkv" >nul 2>&1

if exist "%PROBE_DIR%\chunk_%PN%.mkv" >>"%CONCAT_LIST%" echo file '%PROBE_DIR%\chunk_%PN%.mkv'
if not exist "%PROBE_DIR%\chunk_%PN%.mkv" set /a PROBE_FAIL+=1
exit /b 0

:probe_no_video
set /a PROBE_FAIL+=1
set "SVT_ERR="
if exist "%PROBE_DIR%\svt_%PN%.txt" for /f "usebackq delims=" %%L in (`findstr /i /c:"error" "%PROBE_DIR%\svt_%PN%.txt"`) do if not defined SVT_ERR set "SVT_ERR=%%L"
if not defined SVT_ERR if exist "%PROBE_DIR%\svt_%PN%.txt" for /f "usebackq delims=" %%L in ("%PROBE_DIR%\svt_%PN%.txt") do set "SVT_ERR=%%L"
if not defined SVT_ERR set "SVT_ERR=the encoder stopped without a message"
set "PROBE_ERR=!SVT_ERR!"
echo      [FAIL] no video came out of the encoder: !SVT_ERR!
if defined LOG >>"%LOG%" echo(Probe %PN% failed: !SVT_ERR!
exit /b 0

:probe_adapt
REM Looks up denoise level, ISO tier and table for the segment in the middle of this probe
for /f "tokens=1,2*" %%A in ('powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode lookup -WorkDir "%ADAPT_DIR%" -TableDir "%DIR_TABLES%" -OutW %OUT_W% -OutH %OUT_H% -Hdr %TABLE_HDR% -GrainPct %GRAIN_PCT% -At %PT% -Length 15') do (
    set POPTS=%SVT_BASE% --film-grain 1 --film-grain-denoise 0 --fgs-table "%%C"
    set "PINFO=  [denoise level %%A, ISO%%B]"
)
exit /b 0

:audio_percent
REM Reads ffmpeg's progress file and prints how far the audio encode is
set "APCT="
for /f %%Q in ('powershell -NoProfile -Command "$l = Get-Content '%AUDIO_PROG%' -Tail 30 -ErrorAction SilentlyContinue | Where-Object { $_ -like 'out_time_us=*' } | Select-Object -Last 1; if ($l) { $v = $l.Split('=')[1]; if ($v -match '^[0-9]+$') { [math]::Min(99, [math]::Floor([double]$v / 1000000 / [double]%TOTAL_SEC% * 100)) } }"') do set "APCT=%%Q"
if defined APCT echo    - Audio encode: %APCT%%%
exit /b 0

:index_wait
REM Waits for the background index [INDEX_BG=1] at most an hour; the next VapourSynth step indexes itself otherwise
if not "%INDEX_BG%"=="1" exit /b 0
if exist "!ADAPT_DIR!\index.done" exit /b 0
echo    - Waiting for the VapourSynth index of the source...
set /a "IW=0"
:index_wait_loop
if exist "!ADAPT_DIR!\index.done" exit /b 0
if !IW! GEQ 3600 exit /b 0
timeout /t 1 /nobreak >nul
set /a "IW+=1"
goto :index_wait_loop

:now_cs
REM Centiseconds since midnight, from %TIME% [any locale separator]
set "NOW_T=%time: =0%"
for /f "tokens=1-4 delims=:.," %%a in ("%NOW_T%") do set /a "NOW_CS=(((1%%a-100)*60+(1%%b-100))*60+(1%%c-100))*100+(1%%d-100)"
exit /b 0

:dur
REM %1 = end time variable, %2 = start time variable, %3 = result variable ["1h 02m 05s"]
set /a "DUR_S=!%~1!-!%~2!"
if !DUR_S! LSS 0 set /a "DUR_S+=86400"
set /a "DUR_H=DUR_S/3600, DUR_M=(DUR_S%%3600)/60, DUR_SS=DUR_S%%60"
set "%~3=!DUR_H!h !DUR_M!m !DUR_SS!s"
exit /b 0

:status
REM Writes the progress file the GUI reads [only in GUI mode]
if not defined STATUS_FILE exit /b 0
>"%STATUS_FILE%" (
    echo(index=!QI!
    echo(total=!QN!
    echo(name=!BASENAME!
    echo(stage=!ST_STAGE!
    echo(detail=!ST_DETAIL!
    echo(estimate=!EST_GB!
    echo(estimate_pct=!EST_PCT!
    echo(eta=!EST_TIME!
    echo(reel=!ST_REEL!
    echo(duration=!TOTAL_SEC!
    echo(fps=!FPS!
    echo(audio_kbps=!AUDIO_KBPS!
    echo(quality=!Q_SHORT!
)
exit /b 0

:grain_model
REM 1.1: measures the film's grain [KNLMeansCL ladder on chunks of the film] and what the grain tables put
REM back at this size [cached]. Both are kept in the plan folder; without them the film-relative plan is used.
set "CAL_OK=0"
set "CAL_TEXT=the grain could not be measured, so the film-relative plan is used"
set "ST_STAGE=calibrating"
set "ST_DETAIL="
call :status
echo    - Measuring the film's grain and the grain tables [once per film, then cached]...
for /f "usebackq tokens=1* delims=|" %%A in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode calibrate -Source "%INPUT%" -WorkDir "%ADAPT_DIR%" -PreFilter "%VF_PRE%" -CropBox "%CROP_BOX%" -ScaleW %SCALE_W% %TM_ARG% -Fps "%FPS%" -Duration %TOTAL_SEC% -DeviceId %KNLM_DEVICE% -Vspipe "%VS_EXE%" -KnlD %PF_knlm_d% -KnlA %PF_knlm_a% -SvtExe "%SVT_EXE%" -TableDir "%DIR_TABLES%" -OutW %OUT_W% -OutH %OUT_H% -Hdr %TABLE_HDR% -GrainShape "%PF_grain_shape%"`) do (
    if "%%A"=="OK" (
        set "CAL_OK=1"
        set "CAL_TEXT=%%B"
    )
    if "%%A"=="FAIL" set "CAL_TEXT=the grain could not be measured [%%B], so the film-relative plan is used"
)
if not "!CAL_OK!"=="1" set "MODEL=0"
echo      !CAL_TEXT!
if defined LOG >>"%LOG%" echo(Grain:    !CAL_TEXT!
exit /b 0

:quality
REM v7: VMAF [or SSIM] of every probe against the source after the same crop and scale
set "ST_STAGE=quality"
set "ST_DETAIL="
call :status
echo [2/6] Scoring the probes against the source...
title [!QI!/!QN!] Quality - !BASENAME!
set "Q_VPY="
if "%USE_VS%"=="1" set "Q_VPY=%VPY%"
set "Q_W=1920"
if "%SRC%"=="6" set "Q_W=3840"
if "%SRC%"=="7" set "Q_W=3840"
set "Q_BAND="
for /f "usebackq tokens=1-9 delims=|" %%A in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Mode quality -ProbeDir "%PROBE_DIR%" -PointsFile "%PTS_FILE%" -Source "%INPUT%" -PreFilter "%VF_PRE%" -Fps "%FPS%" -Vspipe "%VS_EXE%" -Vpy "%Q_VPY%" -OutW %Q_W%`) do (
    if "%%A"=="OK" (
        set "Q_TEXT=%%B %%C average, worst probe %%D [%%E probes, before grain synthesis]"
        set "Q_SHORT=%%B %%C / %%D"
        if not "%%F"=="-" if not "%%F"=="" (
            set "Q_SHORT=%%B %%C/%%D, band %%F"
            set "Q_BAND=banding %%F average, worst %%G in probe %%H [CAMBI without grain; under 5 is hard to see]"
            if not "%%I"=="-" set "Q_BAND=banding %%F average, worst %%G in probe %%H [source %%I] [CAMBI without grain; under 5 is hard to see]"
        )
    )
)
call :status
exit /b 0

:now_unix
REM %1 = variable: seconds since midnight, from %TIME% [1.1.1: no PowerShell start]. Only differences are
REM used; a difference that crosses midnight is fixed by adding a day [:dur, VSEC, ELAPSED].
set "NOW_T=%time: =0%"
for /f "tokens=1-3 delims=:.," %%a in ("%NOW_T%") do set /a "%~1=((1%%a-100)*60+(1%%b-100))*60+(1%%c-100)"
exit /b 0

:audio_encode
REM Shared by the background worker and by resume
REM 1.1.1: 20 ms Opus frames [the encoder's default, a little more efficient than the 10 ms used before]
REM Runs in the worker process, which has no delayed expansion: only %%-variables here.
if /i "%PF_audio_format%"=="copy" goto :audio_encode_copy
set "AF_USE=%AUDIO_FILTER%"
if "%AUDIO_TWOPASS%"=="1" call :audio_measure
ffmpeg -nostdin -y -v error -nostats -progress "%AUDIO_PROG%" -i "%INPUT%" -map 0:a:%AUD_IDX% -c:a libopus -b:a %AUDIO_BR% -vbr on -frame_duration:a 20 -af "%AF_USE%" "%RAW_AUDIO%"
goto :audio_encode_done
:audio_encode_copy
ffmpeg -nostdin -y -v error -nostats -progress "%AUDIO_PROG%" -i "%INPUT%" -map 0:a:%AUD_IDX% -c:a copy "%RAW_AUDIO%"
:audio_encode_done
set "ARC=%errorlevel%"
>"%AUDIO_STATUS%" echo %ARC%
exit /b %ARC%

:audio_measure
REM 1.1.1: pass 1 of the loudness: ebur128 over the whole track, after the same channel shaping.
REM The -progress file carries the audio file's name, so stopping the job also stops this ffmpeg.
REM Writes one line for the log into %%RAW_AUDIO%%.loud and sets AF_USE to the one-gain filter.
set "LOUD_TXT=%RAW_AUDIO%.loud.txt"
set "LOUD_INFO=%RAW_AUDIO%.loud"
set "LOUD_I="
set "LOUD_GAIN="
set "LOUD_LRA="
if exist "%LOUD_INFO%" del "%LOUD_INFO%" >nul 2>&1
ffmpeg -nostdin -hide_banner -nostats -v info -progress "%LOUD_TXT%.p" -i "%INPUT%" -map 0:a:%AUD_IDX% -vn -sn -af "%AUDIO_PRE%,ebur128=framelog=quiet" -f null - 2>"%LOUD_TXT%"
for /f "tokens=1-3 delims=|" %%A in ('powershell -NoProfile -Command "$c = [Globalization.CultureInfo]::InvariantCulture; $t = [string](Get-Content -Raw -LiteralPath $env:LOUD_TXT -ErrorAction SilentlyContinue); $m = [regex]::Matches($t, 'I:\s+(-?[0-9.]+) LUFS'); $r = [regex]::Match($t, 'LRA:\s+([0-9.]+) LU'); if ($m.Count -gt 0) { $i = [double]::Parse($m[$m.Count - 1].Groups[1].Value, $c); $g = [math]::Max(-20.0, [math]::Min(20.0, [double]::Parse($env:PF_audio_loudness, $c) - $i)); $l = '?'; if ($r.Success) { $l = $r.Groups[1].Value }; [string]::Format($c, '{0:0.0}|{1:0.00}|{2}', $i, $g, $l) }"') do (
    set "LOUD_I=%%A"
    set "LOUD_GAIN=%%B"
    set "LOUD_LRA=%%C"
)
del "%LOUD_TXT%" >nul 2>&1
del "%LOUD_TXT%.p" >nul 2>&1
if not defined LOUD_GAIN goto :audio_measure_failed
REM rc3: the limiter runs at 4x the sample rate, so it also catches the peaks between samples, which Opus turns
REM into real peaks; the ceiling is -3 dBFS, as Opus can still add a little on the hardest hits
set "AF_USE=%AUDIO_PRE%,volume=%LOUD_GAIN%dB,aresample=192000,alimiter=limit=0.7079:attack=5:release=100:level=false:latency=true,aresample=48000"
>"%LOUD_INFO%" echo measured %LOUD_I% LUFS [range %LOUD_LRA% LU], gain %LOUD_GAIN% dB to %PF_audio_loudness% LUFS, peaks held at -3 dBFS [4x oversampled]
exit /b 0
:audio_measure_failed
>"%LOUD_INFO%" echo the measurement failed, so the single-pass loudnorm was used [the level rides up and down]
exit /b 0


REM ==================================================================
REM Entry points that do not run the main flow
REM ==================================================================

:audio_worker
REM Runs as a separate process started by the main script. Environment variables are inherited from it.
call :audio_encode
if "%ARC%"=="0" (
    echo [AUDIO] Audio encode finished.
) else (
    echo [AUDIO] Audio encode FAILED with code %ARC%.
)
exit

:audio_worker2
REM 1.1.1-rc5: the second audio track, in its own process next to the main one
call :audio2_encode
exit
