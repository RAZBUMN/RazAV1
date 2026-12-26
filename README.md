# RazAV1

**A specialised Windows tool for one job: shrinking 1080p Blu-ray remuxes to AV1 as far as possible
while they still look like film.** On the remuxes tested so far the result is **78-97% smaller**, with
good quality scores, in about half an hour per film on a strong home PC. Across the 17 encodes below,
**339 GB became 34 GB: 305 GB saved.**

> **Personal project, shared as-is.** I built RazAV1 for my own film collection. I fix bugs when I
> have time, but there is no support promised and no schedule. It is not a general video converter:
> it is tuned for 1080p film sources first. 4K works, but it is slow on the CPU encoder.

![RazAV1: the Files page](docs/screenshots/files.png)

## What it is tuned on

Every default, speed number and size estimate in this project comes from this PC:

| Part | |
|---|---|
| CPU | Intel Core i9-12900F |
| GPU | AMD Radeon RX 7900 XT (KNLMeansCL denoising and the AI OCR run on the GPU) |
| RAM | 64 GB DDR4 3600 MT/s CL18 |
| Storage | Samsung 980 NVMe SSD (PCIe 3.0) |
| OS | Windows 11 |

A laptop or a PC with a weak GPU will be much slower. **RAZ Triangle** needs an OpenCL GPU
(denoising runs only on the GPU); the stock profiles work on any PC.

## Results

Real encodes from that PC, all with the **RAZ Triangle** profile (SVT-AV1, CRF 30, preset 5, Opus
audio up to 5.1). VMAF and banding are measured on samples of the encode before film grain synthesis,
so they judge the picture itself, not the added grain. Banding under 5 is hard to see.

### 1.2.0 test builds

| Film (1080p) | Source | AV1 | Saved | Time | Speed | VMAF average / worst sample | Banding |
|---|---|---|---|---|---|---|---|
| Green Book (2018) | 31.02 GB | 2.01 GB | 94% | 56 min | 55.8 fps | 92.5 / 89.2 | 0.8 |
| Home Alone (1990), 4K remaster | 26.98 GB | 4.96 GB | 82% | 51 min | 48.3 fps | 90.2 / 84.7 | 0.6 |
| Mad Max: Fury Road (2015) | 26.14 GB | 4.73 GB | 82% | 42 min | 68.5 fps | 96.0 / 85.9 | 0.5 |
| Resident Evil (2026) | 23.44 GB | 1.72 GB | 93% | 27 min | 83.3 fps | 92.9 / 88.4 | 1.6 |
| Uncharted (2022) | 22.35 GB | 1.98 GB | 91% | 35 min | 79.5 fps | 95.2 / 91.2 | 1.3 |
| Unthinkable (2010), Extended | 20.94 GB | 4.69 GB | 78% | 44 min | 52.4 fps | 95.8 / 93.1 | 0.8 |
| By Any Means (2026) | 19.41 GB | 1.32 GB | 93% | 28 min | 90.8 fps | 95.3 / 92.8 | 2.1 |
| A Quiet Place (2018) | 18.26 GB | 1.36 GB | 93% | 23 min | 93.7 fps | 95.1 / 91.3 | 1.1 |
| Tears of Steel (2012, 12-min short, near-lossless source) | 11.13 GB | 0.40 GB | 96% | 4 min | 59.4 fps | 97.1 / 93.9 | 0.4 |
| Home Alone 3 (1997), WEB-DL source | 8.69 GB | 2.36 GB | 73% | 38 min | 64.7 fps | 94.8 / 91.0 | 0.8 |

### 1.1

| Film (1080p) | Source | AV1 | Saved | Time | Speed | VMAF average / worst probe |
|---|---|---|---|---|---|---|
| The Menu (2022) | 29.33 GB | 0.93 GB | 97% | 33 min | | 96.2 / 93.4 |
| Land of Bad (2024) | 25.55 GB | 1.75 GB | 93% | 33 min | | 92.0 / 82.3 |
| The Beekeeper (2024) | 22.71 GB | 1.68 GB | 93% | 30 min | 82.1 fps | 95.4 / 89.1 |
| Fall 2: Deadpoint (2026) | 18.03 GB | 2.04 GB | 89% | 34 min | 68.4 fps | 93.5 / 88.0 |
| The Platform / El hoyo (2019) | 16.90 GB | 0.84 GB | 95% | 30 min | 78.3 fps | 92.6 / 89.7 |
| Good Boy (2025) | 16.40 GB | 0.77 GB | 95% | 25 min | | 92.0 / 85.8 |
| Interior Chinatown S01E03 (streaming source) | 1.99 GB | 0.72 GB | 64% | 18 min | 57.8 fps | 93.3 / 84.0 |

### In total

| | Encodes | Source | AV1 | Saved |
|---|---|---|---|---|
| 1.2.0 test builds | 10 | 208.4 GB | 25.5 GB | **182.8 GB (88%)** |
| 1.1 | 7 | 130.9 GB | 8.7 GB | **122.2 GB (93%)** |
| **All** | **17** | **339.3 GB** | **34.3 GB** | **305.0 GB (90%)** |

Films with heavy grain (Home Alone, Mad Max) and full-frame 16:9 films (Unthinkable) cost the most:
the grain that is kept still needs bits, and a 16:9 frame has about a third more picture than a scope
[2.40:1] film whose black bars are cropped. A streaming or WEB-DL source is already compressed, so
there is less left to save. The speed column started in 1.1, so the oldest encodes have none.

## How it works, in short

Use it as a plain AV1 encoder with the encoders' own defaults, or with the tuned **RAZ Triangle**
pipeline: crop scan, the film's grain measured and GPU denoising chosen scene by scene, generated
film-grain tables that put the grain back, Blu-ray subtitles read to text, and a preview with a size
estimate and quality scores a few minutes into the encode.

Windows 10 1803 or newer, 64-bit. Nothing to install by hand: the app downloads and builds
everything it needs into its own folder.

## Screenshots

| Video | Denoise and grain | Audio |
|---|---|---|
| ![Video page](docs/screenshots/video.png) | ![Denoise and grain page](docs/screenshots/denoise.png) | ![Audio page](docs/screenshots/audio.png) |

| Subtitles | Output | Advanced |
|---|---|---|
| ![Subtitles page](docs/screenshots/subtitles.png) | ![Output page](docs/screenshots/output.png) | ![Advanced page](docs/screenshots/advanced.png) |

| Encoding | App settings |
|---|---|
| ![Encoding page](docs/screenshots/encoding.png) | ![App settings](docs/screenshots/settings.png) |

## Made with AI

About 90% of RazAV1's code was written by AI: **Claude** (Anthropic) for most of the project, and a
version of **Google Gemini** at the very start. The ideas, the tuning, the testing on real films and
every decision about what the tool should do are mine. Every release was tested on real films
before it went out.

## Your first encode

1. Download the latest `RazAV1_<version>.zip` from [Releases](../../releases) and unpack it anywhere
   (a folder of its own, not Program Files).
2. Open **RazAV1.cmd**. On the first start, choose **Tuned [RAZ Triangle]** or **Plain AV1**.
3. Press **Setup and updates > Set up everything**. This downloads ffmpeg and VapourSynth, installs
   the Visual Studio Build Tools with winget if they are missing (a few GB, once) and compiles
   SVT-AV1. Plan about 15 minutes the first time. The subtitle readers are separate, optional downloads
   in the same window: AI OCR [GLM-OCR, 1.4 GB], Tesseract [about 200 MB with its models] and the heavier
   AI [Qwen3-VL: 5.8 GB for 8B, about 3 GB for 4B, chosen by graphics memory].
4. Drag a film into the queue and press **Start encoding**.
5. The app scans the film, measures its grain and starts encoding in chunks spread over the whole
   film. A few minutes in it shows a **preview reel**, the predicted size, time and VMAF score while
   the encode goes on; **Skip file** stops it, **Wait, I am watching** holds it while you look.
6. When it's done, **History** shows the space saved, with **Play** and **Open folder** for the result.

## Profiles

| Profile | What it does |
|---|---|
| **RAZ Triangle** | The tuned pipeline: crop scan, measured grain plan, KNLMeansCL denoising on the GPU, timed grain tables shaped like the film's own grain, extra bits for dark scenes. |
| **SVT-AV1 stock**, **SVT-AV1-Essential stock**, **SVT-AV1-HDR stock** | The encoder exactly as its authors ship it. Only what you set in the window is passed on. |

Profiles are plain text files in `profiles\`. **Save as...** on the Video page turns the settings of a
file into a new profile, or copy one and edit it in Notepad. Your file handling (audio, crop, output
folder and name) comes from the app defaults for every profile that leaves those blank, so the stock
profiles get your habits but not the picture tuning.

## Encoders

| Encoder | What it is |
|---|---|
| **SVT-AV1** | The official encoder from the Alliance for Open Media, compiled on your PC from the official source. |
| **SVT-AV1-Essential** | Fork by nekotrix with sensible defaults and extra options. Optional. |
| **SVT-AV1-HDR** | Fork by juliobbv, the continuation of SVT-AV1-PSY, tuned for HDR and film grain. Optional. |

Each one is built, updated and rolled back on its own from **Setup and updates**.

## How the tuned pipeline works

- **Crop**: short clips from the whole film are scanned for black bars. Films with changing aspect
  ratios (IMAX scenes) keep their full picture.
- **Grain measurement**: before the plan, the film's grain is measured on the GPU on short chunks of
  the film: how strong it is, how big its clumps are, how it changes from shadows to highlights and how
  much colour grain there is. The grain the tables put back at the output size is measured too. Both
  are cached.
- **Adaptive plan**: the film is split at its scene cuts into segments. Each segment gets the denoise
  level (0-9, 0 = none) that removes a share of its own grain, so clean scenes are left almost alone and
  grainy ones are cleaned. The share is 80% by default [60% to 100% to choose], and **Per scene** lets it
  move up to 10 points with each scene's measurements: grainier and faster scenes lose more, darker and
  cleaner ones keep more. The plan can be edited on a timeline before the encode.
- **Denoising**: KNLMeansCL on any OpenCL GPU through VapourSynth, with detail protection: edges and
  texture (hair, fabric, eyes) keep part of the source, so the cleaning happens mostly on flat areas.
  Skin keeps part of its texture, and dim areas keep part of the source in brightness and colour, so
  faces and colours under coloured light don't turn smooth and blotchy. Chroma is denoised a little
  harder than luma, except in dim areas. (The HDR-to-SDR workflow tonemaps inside VapourSynth first,
  so it gets the same denoise and measured plan.)
- **Grain synthesis**: the removed grain is added back at playback by the AV1 decoder from a
  photon-noise grain table, made for the exact output size and switched scene by scene, so the grain
  put back always matches the denoise that ran. The grain **clumps like the film's own** (or Fine,
  Medium or Coarse by hand), and the balance from shadows to highlights and the **colour grain** follow
  the film too. **Grain strength** sets how much of the removed grain comes back (80%, 100% by default,
  120% or 150%). Players or hardware decoders that skip film grain show none at all.
- **Chunks side by side**: the film is cut into chunks of about a minute at scene cuts and several are
  encoded at once [Auto adds one more while the CPU has room]. A stopped or crashed encode keeps every
  finished chunk. The chunks spread over the film go first and give the preview reel, the estimate and
  the VMAF score; the estimate gets closer with every finished chunk.
- **Sources that need care**: a source whose frames are missing [timestamps that jump, as in some
  WEB-DLs] is filled to a steady frame rate, and an audio track that starts before or after the
  picture keeps that offset, so picture, sound and subtitles stay together. The log says when either
  happened.

### Why its own grain tables instead of SVT-AV1's built-in film grain

SVT-AV1's `--film-grain` estimates the grain itself: it denoises internally and models the grain
of the whole encode with one setting. That works, but on films whose grain changes from scene to
scene it can't follow the changes, and its internal denoiser isn't controllable per scene.

RazAV1 splits the two jobs: it denoises each scene by the amount that scene needs, then adds the
grain back from photon-noise tables with an ISO matched to that scene. Size and look are then both
predictable, and the preview shows the result before the full encode is done.

SVT-AV1's own grain is still available: the **Synthetic grain** field on the Advanced page (used when
no grain table is chosen), which is how the stock profiles can use it.

> Tip: some players skip film grain when they decode AV1 on the GPU (for example MPC with hardware
> decoding). If an encode looks too clean, turn hardware decoding for AV1 off and compare again.

## Subtitles

- **Blu-ray subtitles to text**: picture subtitles [PGS] are read to SRT, on by default. Windows' own
  OCR reads them [no download], then the text is fixed with the Windows spell checker and the film's
  own words: italics stood upright, punctuation read from the ink, SDH brackets, speaker tags and music
  notes, names the film uses. The picture track can be kept next to the text, or dropped.
- **AI OCR, optional**: GLM-OCR [Z.ai] runs on the GPU through llama.cpp and checks Windows OCR's read.
  It may only change what the ink supports, so it fixes misreads without inventing words. On a full SDH
  film it brought the wrong lines from 81 to 39 out of 1,603.
- **Tesseract and a heavier AI, optional**: the subtitles in doubt are read again by Tesseract [a third
  reader, with the best models] and by Qwen3-VL [8B or 4B, through llama.cpp]. Where the readers agree
  the word is fixed; the AI check still refuses what the ink, the dictionary or the other readers do not
  support. Speaker names, [sounds] and the words people say [gotta, whoo] are known, so the [?] marks
  point at lines that really are in doubt.
- **Romanian**: accents checked from the letter shapes in the picture, ș/ț, î/â and the common
  hyphenated forms [ți-a, s-o, n-am], kept apart from the English rules. On Kingsman about 15 small slips
  were left in 1,728 Romanian lines and about 12 in 1,703 English ones.
- **OCR history and word base**: tracks you keep with a reference SRT teach fixes for the next films, and
  **Word base...** counts the words of ordinary SRT files to put back missing accents. Both live in
  `ocr_learn`, a folder for each language, and updates never touch it.
- **Test OCR on this track** shows the reads side by side with what changed each line, and **Read to
  SRT now** saves the text before the encode. Either can be compared with a reference SRT you trust.
  The **OCR log** under the buttons shows each step as it runs [Windows OCR, AI, Tesseract, heavier AI].
- **Subtitle files**: a `Film.<language>.srt` next to the film is listed by itself, and **Add file...**
  brings one from any folder [language, SDH and forced are guessed and you confirm them]. Old
  encodings [Windows-1250, ISO-8859-2, broken UTF-8, Romanian s and t with a cedilla] are converted by
  themselves.
- Choose which tracks to keep, their order and which one is on by default. Fonts are kept.

## Features

- Queue with drag and drop, per-file settings, a remembered queue and a choice of what happens when
  it's done (nothing, sleep or shut down).
- Movies, TV episodes, 4K and HDR sources are recognised and get a matching workflow: 1080p film,
  TV episode, 4K to 1080p, 4K HDR to 1080p SDR (tonemapped), anime, 4K SDR, 4K HDR10/HLG passthrough.
- **Pages**: Files, Video, Denoise and grain, Audio, Subtitles, Output, Advanced [encoder options,
  source details, the exact engine command], Encoding and App settings. The file list sits beside every
  settings page, so you always see which files a change applies to; a page that differs from its
  profile can be reset.
- **Simple view** for people who just want smaller files.
- Every tuned feature is a switch, so any encoder can use it: adaptive grain, denoise strength,
  dark-scene tuning, crop, grain ISO, keyframes on scene cuts.
- **Audio**: Opus (7.1 to 5.1, keep 7.1, or stereo; automatic or custom bitrate) or the original
  track copied as it is. A 5.1 track whose surrounds are silent or a copy of the fronts becomes stereo.
  Loudness is measured over the whole track and set with one fixed gain [-18 LUFS by default, or -16 /
  -20, peaks limited], and the centre channel can be lifted for clearer dialogue. An optional second
  audio track [another language] is processed the same way or kept as it is. Encoded while the video
  encodes.
- **GPU decode**: a test finds which codecs the GPU decodes faster and lighter than the CPU, and uses it
  only for those.
- **Output**: folder, file name pattern (`{name} {res} {grain} {encoder} {crf}`) and what to do when
  the file exists.
- Live engine output with final size estimate, time left, speed and bitrate; a live line that shows
  the main stage, the subtitle reading and the audio side by side.
- History of every encode with the space saved, free-space check, Copy diagnostics for bug reports.
- Graphite dark theme, a UI size that follows the window, update check and one-click updates.
- Window in nine languages (see below).
- Keyboard: Delete removes files from the queue, Alt+Up/Down reorders them, Ctrl+O adds files
  (Ctrl+Shift+O a folder), Ctrl+1 / Ctrl+2 jump to Files / Encoding.

## Updates

**About** checks this repository for a new release once a day. **Update now** installs it in one
click: your encoders, settings, grain tables, AI OCR, Tesseract, OCR history, queue and own profiles
stay, and the old version
is backed up in `_update_backup`.

## Translating

The window comes in English, Romanian, Spanish, French, German, Italian, Polish, Portuguese (Brazil)
and Russian. The translations were made with AI, so corrections are welcome. The window's texts are in
`lang\en.txt`. Copy it to, for example, `lang\nl.txt`, translate the text after each `=`, and choose
the language in **App settings > Appearance > Language**. Lines you leave out stay English.
`lang\README.txt` explains the details. Translations are welcome as pull requests.

## Folder layout

```
RazAV1.cmd            opens the window
av1_helper.ps1        starts the window, the engine and the helper tools
lib\                  the program: core.ps1 [shared code, helper tools], engine.ps1 [the encode
                      engine], ocr.ps1 [subtitles to text], setup.ps1 [setup and updates],
                      gui.ps1 [the window]
master_encode.bat     the old engine entry; only forwards a job to the engine
setup.cmd             downloads and builds
profiles\             encode recipes
lang\                 window texts and translations
tables\               grain tables (the app makes them in tables\photon)
bin\  vs\  ai\        created by setup: ffmpeg, the encoders, VapourSynth, the optional AI OCR
logs\                 setup and engine logs, history
```

## Antivirus

Some antivirus programs (Kaspersky in particular) watch scripts that download and run programs. All
downloads happen in `setup.cmd` and the Setup window with Windows' own `curl` and `tar`, in a window
you can see. If a file's settings can't be read, the engine stops that file with a message instead of
encoding it with the wrong settings.

## Reporting a problem

Press **Copy diagnostics** above the engine output, paste it into a
[GitHub issue](../../issues) and describe what happened. The text contains your settings and folder
paths, so look it over before posting.

## Credits and licence

MIT, see [LICENSE](LICENSE). The programs and the AI model this app downloads are separate projects
under their own licences, credited in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

The grain table generator is a port of libaom's photon noise generator and makes the same tables as
the ones in [AV1 - The Super Doc](https://github.com/BlueSwordM/AV1-The-Super-Doc) by BlueSwordM,
which was the starting point for the grain work in this app.
