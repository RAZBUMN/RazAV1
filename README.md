# RazAV1

**A specialised Windows tool for one job: shrinking 1080p Blu-ray remuxes to AV1 as far as possible
while they still look like film.** On the films tested so far the result is **89-97% smaller** than the
remux, with good quality scores, in a reasonable time on a strong home PC.

> **Personal project, shared as-is.** I built RazAV1 for my own film collection. I fix bugs when I
> have time, but there is no support promised and no schedule. It is not a general video converter:
> it is tuned for 1080p film sources first. 4K works, but it is slow on the CPU encoder.

![RazAV1: the Files page](docs/screenshots/files.png)

## What it is tuned on

Every default, speed number and size estimate in this project comes from this PC:

| Part | |
|---|---|
| CPU | Intel Core i9-12900F |
| GPU | AMD Radeon RX 7900 XT (KNLMeansCL denoising on the GPU) |
| RAM | 64 GB DDR4 3600 MT/s CL18 |
| Storage | Samsung 980 NVMe SSD (PCIe 3.0) |
| OS | Windows 11 |

A laptop or a PC with a weak GPU will be much slower. **RAZ Triangle** needs an OpenCL GPU
(denoising runs only on the GPU since 1.1); the stock profiles work on any PC.

## Results

Real encodes from the History window of that PC, all with the **RAZ Triangle** profile
(SVT-AV1, CRF 30, preset 5, Opus 5.1 audio). The speed column started in 1.1, so older encodes
have none.

| Film (1080p) | Source | AV1 | Saved | Time | Speed | VMAF average / worst probe |
|---|---|---|---|---|---|---|
| The Menu (2022) | 29.33 GB | 0.93 GB | 97% | 33 min | | 96.2 / 93.4 |
| Green Book (2018) | 31.02 GB | 1.82 GB | 94% | 44 min | 69.9 fps | 93.3 / 87.0 |
| Land of Bad (2024) | 25.55 GB | 1.75 GB | 93% | 33 min | | 92.0 / 82.3 |
| The Beekeeper (2024) | 22.71 GB | 1.68 GB | 93% | 30 min | 82.1 fps | 95.4 / 89.1 |
| Fall 2: Deadpoint (2026) | 18.03 GB | 2.04 GB | 89% | 34 min | 68.4 fps | 93.5 / 88.0 |
| The Platform / El hoyo (2019) | 16.90 GB | 0.84 GB | 95% | 30 min | 78.3 fps | 92.6 / 89.7 |
| Good Boy (2025) | 16.40 GB | 0.77 GB | 95% | 25 min | | 92.0 / 85.8 |
| Interior Chinatown S01E03 (streaming source) | 1.99 GB | 0.72 GB | 64% | 18 min | 57.8 fps | 93.3 / 84.0 |

**Seven Blu-ray remuxes: 159.9 GB down to 9.8 GB, about 94% smaller.** That is 1.4 GB per film on
average, in about 33 minutes each, at 68-82 fps for the video encode. Banding scores stayed at 1.1-2.0
[under 5 is hard to see]. A streaming source is already compressed, so there is less left to save.

![History: every encode with its size, time, speed and quality](docs/screenshots/history.png)

Full-frame [16:9] films cost more than scope [2.40:1] films, because the black bars are cropped and
a 16:9 frame has about a third more picture to encode. VMAF and banding are measured on the probes
before film grain synthesis, so they judge the picture itself, not the added grain.

## How it works, in short

Use it as a plain AV1 encoder with the encoders' own defaults, or with the tuned **RAZ Triangle**
pipeline: crop scan, GPU denoising chosen scene by scene, generated film-grain tables, and a preview
with a size estimate and quality scores before you commit to the full encode.

Windows 10 1803 or newer, 64-bit. Nothing to install by hand: the app downloads and builds
everything it needs into its own folder.

## Screenshots

| Encoding page | Setup and updates | Settings |
|---|---|---|
| ![Encoding page](docs/screenshots/encoding.png) | ![Setup and updates](docs/screenshots/setup.png) | ![Settings](docs/screenshots/settings.png) |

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
   SVT-AV1. Plan about 15 minutes the first time.
4. Drag a film into the queue and press **Start**.
5. The app scans the film, encodes short probes and shows a **preview reel**, the predicted size,
   time and VMAF score. Press **Encode** (or let it start by itself after 60 s).
6. When it's done, **Play** or **Open folder** shows the result, and **History** shows the space saved.

<!-- Screenshot: the Encoding page during an encode -->

## Profiles

| Profile | What it does |
|---|---|
| **RAZ Triangle** | The tuned pipeline: crop scan, adaptive grain plan, KNLMeansCL denoising on the GPU, timed grain tables, extra bits for dark scenes. |
| **SVT-AV1 stock**, **SVT-AV1-Essential stock**, **SVT-AV1-HDR stock** | The encoder exactly as its authors ship it. Only what you set in the window is passed on. |

Profiles are plain text files in `profiles\`. **Save as...** turns the settings of a file into a new
profile, or copy one and edit it in Notepad. Your file handling (audio, crop, output folder and
name) comes from **Settings > Defaults** for every profile that leaves those blank, so the stock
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
- **Grain measurement**: before the plan, the film's grain is measured on the GPU on short chunks
  of the film, and so is the grain the grain tables put back at the output size (both cached).
- **Adaptive plan**: the film is split at its scene cuts into segments. Each segment gets the
  denoise level (0-9, 0 = none) that removes about 80% of its own grain [60% to 100% to choose],
  so clean scenes are left almost alone and grainy ones are cleaned, and a grain ISO that puts back
  what was removed. Shots far grainier than the rest get less grain put back, so the grain stays
  even across scenes. The plan can be edited on a timeline before the encode.
- **Denoising**: KNLMeansCL on any OpenCL GPU through VapourSynth, with detail protection: edges and
  texture (hair, fabric, eyes) keep part of the source, so the cleaning happens mostly on flat areas.
  Skin keeps part of its texture, and dim areas keep part of the source in brightness and colour, so
  faces and colours under coloured light don't turn smooth and blotchy. Chroma is denoised a little
  harder than luma, except in dim areas. (The HDR-to-SDR workflow tonemaps inside
  VapourSynth first, so it gets the same denoise and measured plan.)
- **Grain synthesis**: the removed grain is added back at playback by the AV1 decoder from a
  photon-noise grain table, made for the exact output size and switched scene by scene. The grain
  **clumps like the film's own**: its size is measured with the film's grain, and the table's AV1
  grain filter draws grain of the same size (or Fine, Medium or Coarse by hand). The
  **grain amount** sets how much of the removed grain comes back (80%, 100% by default, 120% or
  150%). Players or hardware decoders that skip film grain show none at all.
- **Preview first**: probes spread over the film give a playable preview reel, a size and time
  estimate and a VMAF score per probe, before the hours of the full encode.

### Why its own grain tables instead of SVT-AV1's built-in film grain

SVT-AV1's `--film-grain` estimates the grain itself: it denoises internally and models the grain
of the whole encode with one setting. That works, but on films whose grain changes from scene to
scene it can't follow the changes, and its internal denoiser isn't controllable per scene.

RazAV1 splits the two jobs: it denoises each scene by the amount that scene needs, then adds the
grain back from photon-noise tables with an ISO matched to that scene. Size and look are then both
predictable, and the preview shows the result before the full encode.

SVT-AV1's own grain is still available: the **Synthetic grain** field in the Advanced tab (used when
no grain table is chosen), which is how the stock profiles can use it.

> Tip: some players skip film grain when they decode AV1 on the GPU (for example MPC with hardware
> decoding). If an encode looks too clean, turn hardware decoding for AV1 off and compare again.

## Features

- Queue with drag and drop, per-file settings, a remembered queue and a choice of what happens when
  it's done (nothing, sleep or shut down).
- Movies, TV episodes, 4K and HDR sources are recognised and get a matching workflow: 1080p film,
  TV episode, 4K to 1080p, 4K HDR to 1080p SDR (tonemapped), anime, 4K SDR, 4K HDR10/HLG passthrough.
- **Files** and **Encoding** pages; settings in tabs: Video, Denoise and grain, Audio, Subtitles,
  Output, Source, Advanced, Command. A tab that differs from its profile is marked with `*` and can
  be reset.
- **Simple view** for people who just want smaller files, **Advanced view** for every setting.
- Every tuned feature is a switch, so any encoder can use it: adaptive grain, denoise strength,
  dark-scene tuning, crop, grain ISO, keyframes on scene cuts.
- **Audio**: Opus (7.1 to 5.1, keep 7.1, or stereo; automatic or custom bitrate) or the original
  track copied as it is. Loudness is measured over the whole track and set with one fixed gain
  [-18 LUFS by default, or -16 / -20, peaks limited], and the centre channel can be lifted for clearer dialogue.
  An optional second audio track [another language, e.g. the original plus a dub] can be processed the
  same way or kept as it is; the main track stays the default.
  Encoded while the video encodes.
- **Subtitles**: choose which tracks to keep, their order and which one is on by default. Fonts are kept.
- **Output**: folder, file name pattern (`{name} {res} {grain} {encoder} {crf}`) and what to do when
  the file exists.
- **Source** tab with every stream and HDR10 / Dolby Vision data; **Command** tab with exactly what
  the engine runs.
- Live engine output with final size estimate, time left, speed and bitrate.
- History of every encode with the space saved, free-space check, Copy diagnostics for bug reports.
- Graphite dark theme, a UI size that follows the window, update check and one-click updates.
- Language files for translations (see below).
- Keyboard: Delete removes files from the queue, Alt+Up/Down reorders them, Ctrl+O adds files,
  Ctrl+1 / Ctrl+2 switch pages.

## Updates

**About** checks this repository for a new release once a day. **Update now** installs it in one
click: your encoders, settings, grain tables, queue and own profiles stay, and the old version is
backed up in `_update_backup`.

## Translating

The window comes in English, Romanian, Spanish, French, German, Italian, Polish, Portuguese (Brazil) and Russian.
The translations were made with AI, so corrections are welcome. The window's texts are in `lang\en.txt`. Copy it to, for example, `lang\ro.txt`, translate the text
after each `=`, and choose the language in **Settings > Appearance > Language**. Lines you leave out
stay English. `lang\README.txt` explains the details. Translations are welcome as pull requests.

## Folder layout

```
RazAV1.cmd            opens the window
master_encode.bat     the encode engine the window runs
av1_helper.ps1        the window and the helper tools
setup.cmd             downloads and builds
profiles\             encode recipes
lang\                 window texts and translations
tables\               grain tables (the app makes them in tables\photon)
bin\  vs\             created by setup: ffmpeg, the encoders, VapourSynth
logs\                 setup and engine logs, history
```

## Antivirus

Some antivirus programs (Kaspersky in particular) watch scripts that download and run programs. All
downloads happen in `setup.cmd` with Windows' own `curl` and `tar`, in a window you can see. If a
file's settings can't be read, the engine stops that file with a message instead of encoding it
with the wrong settings.

## Reporting a problem

Press **Copy diagnostics** above the engine output, paste it into a
[GitHub issue](../../issues) and describe what happened. The text contains your settings and folder
paths, so look it over before posting.

## Credits and licence

MIT, see [LICENSE](LICENSE). The programs this app downloads are separate projects under their own
licences, credited in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

The grain table generator is a port of libaom's photon noise generator and makes the same tables as
the ones in [AV1 - The Super Doc](https://github.com/BlueSwordM/AV1-The-Super-Doc) by BlueSwordM,
which was the starting point for the grain work in this app.
