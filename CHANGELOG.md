# Changelog

## 1.1.1

The grain, audio and speed release: the grain put back now looks like the film's own, dark scenes keep
the film's grain level, audio keeps its dynamics, and every film takes less time around the encode.

**Picture**
- Grain shape: the grain put back clumps like the film's own, measured on the untouched source by
  comparing neighbouring frames in still areas. The AV1 grain filter draws it at no cost in bits;
  its strength is corrected for the filter's own gain. Grain shape setting: Like the film [default],
  Fine, Medium or Coarse clumps.
- Protected areas [detail, skin, dim areas] keep their detail but not their grain: they get a lighter
  denoise instead of the untouched source, and in dark tones the grain put back is lowered by what
  the protection keeps. Before, dark scenes could end with about 120% of the film's grain.
- Low-light protection for faces and colours in dim and coloured light; skin protection now covers
  dim faces and keeps skin's own colour, not only its texture.
- Grain removal goes to 95% and 100%; the grainiest scenes can reach level 9; grain spike taming
  keeps very grainy shots from jumping out.
- Workflow 4 [4K HDR to 1080p SDR] tonemaps inside VapourSynth [Hable, matched to ffmpeg's], so it
  gets the GPU denoise and the measured plan like every other workflow. hqdn3d is gone.

**Audio**
- Loudness in two passes [EBU R128]: one fixed gain to the target, so quiet and loud scenes keep their
  distance. Target -18 LUFS by default [-16 and -20 available]; the peak limiter runs at 4x the
  sample rate and holds -3 dBFS.
- Dialogue: Normal, Clearer [default, +2 dB centre] or Strong [+4 dB]. 7.1 to 5.1 uses a fixed matrix.
- Optional second audio track for a second language: the same encode as the main track or copied
  as it is, encoded next to the main track so it adds no time.

**Speed**
- The grain scan keeps one frame per second before the crop, scale and tonemap; the VapourSynth index
  is built in the background; probes need no lookup each; compiled helper code is cached; timing
  and source details no longer start extra processes.
- The window reads several files at a time when adding them, and a restored queue no longer reads
  every file again.

**Fixes**
- File names with letters outside plain ASCII [Shōgun, accented names] no longer fail at the
  video encode: SVT-AV1 gets an ASCII-only work path and the stream is moved back.
- Problems VapourSynth hits with a protection are shown as warnings and logged instead of skipped
  quietly; the window no longer fills errors.log while reading the engine's load file.

**Removed**
- The console mode [dropping files on master_encode.bat, presets.ini, last_settings.ini, Send To].
  Open RazAV1.cmd as before. Plus code that never ran, found in a full audit before this release.

<details>
<summary>Release candidates rc1 to rc9 and the test build, in detail</summary>

### 1.1.1 test build

Everything from rc1 to rc9, plus the faster pipeline below. Encodes come out the same as rc9; only the
time around them changes.

**Faster per film**
- The grain scan keeps one frame per second before the crop, downscale and HDR tonemap, not after, so
  workflows 3 and 4 no longer filter every frame of the film just to throw most of them away.
- The VapourSynth index of the source is built in the background from the start of each file, next to
  the crop scan and the plan, instead of holding up the plan step.
- The probes file carries each probe's denoise level and grain table, so the engine no longer starts the
  helper once per probe to look them up.
- The helper's C# parts are compiled once and kept in %LOCALAPPDATA%\RazAV1\types, instead of being
  compiled again by every helper process.
- The engine takes the source details the window already read [no second ffprobe pass], and workflow 4
  takes its tonemap peak from them too.
- Timing the steps no longer starts PowerShell [eight starts per film less].

**Window**
- Adding files reads up to six ffprobe answers at a time while the window keeps drawing.
- What ffprobe said about the queued files is saved with the queue [probe_cache.json], so restoring a
  queue at start no longer reads every file again; changed files are read again.
- The duplicate check uses a set of paths instead of comparing every new file with the whole queue.

### 1.1.1-rc9

**Workflow 4 [4K HDR to 1080p SDR]**
- The tonemap moved into VapourSynth [the same Hable curve and peak as ffmpeg's tonemap filter, checked
  against it to under one 8-bit step on average], so this workflow gets KNLMeansCL, the measured grain
  plan, protections and spike taming like every other one. It used hqdn3d on the CPU with the older
  film-relative plan before.
- hqdn3d is gone completely: its strength table, the denoise.cmd file every plan wrote, and the hqdn3d
  values in every probe lookup.

**Cleanup [no change to how other files encode]**
- The console mode is gone: dropping files on master_encode.bat, its menus, presets.ini,
  last_settings.ini and the Send To shortcut. The .bat now only runs jobs from the window [about 550
  lines less]. Open RazAV1.cmd as before.
- Removed code that never ran or did nothing: two unused functions, two ignored script parameters,
  the hidden Stop waiting button in Setup, a late audio start that could not be reached, unread source
  values, a profile load the job overwrote, and profile keys written into every job but never read.
- SCALE_W is worked out once; comments that described the old hqdn3d calibration were corrected.

### 1.1.1-rc8

**Denoise**
- Protected areas keep their detail, not their grain. Detail, skin and low-light protection used to
  bring back part of the untouched source, grain and all, while the grain put back assumed the full
  share had been removed. Dark scenes came out with about 120% of the film's grain [Shōgun's
  candle-lit scenes]. Protected areas now get a lighter denoise [57% of the scene's strength] in
  place of the source, and in dark tones the grain put back is lowered by what the low-light
  protection keeps, so dim scenes end at the film's own grain. Real grain kept in dim areas at the
  default 80%: 41% before, 31% now.
- 95% and 100% grain removal. Every scene gets proportionally stronger: on a typical film about 1.6
  times the strength at 95% and 2.3 times at 100%. 100% means as much as the measurement allows
  [98% of the grain energy], since all of it would flatten the picture with it.
- The strongest level [9] is open to the measured plan; the grainiest scenes stopped at level 8.
- Grain spike taming: shots more than an octave grainier than the film's typical scene get less grain
  put back [it grows half as fast past that point; ISO 5800 against a typical 500 becomes about 2300],
  so very grainy shots no longer jump out.
- Plans from before rc8, or made with another removal share, are analysed again [the scene scan and
  the grain measurement are reused].

### 1.1.1-rc7

**Picture**
- Skin keeps its colour, not only its texture. Skin protection used to work on brightness only, so
  the colour denoise still evened out the small redness changes across faces [about 15% less colour
  spread on a test frame], and skin came out a touch lighter and smoother than the source. Skin now
  keeps part of the source's colour as well [one and a half times its brightness share, 60% with the
  default protection]. Skin is a small part of most frames and colour is cheap to encode, so the
  size change should be small.

**Audio**
- The loudness default is now -18 LUFS [was -16]. Settings that still hold the old default move to
  -18 by themselves; -16 stays available and is kept when you pick it again.

### 1.1.1-rc6

**Fixes**
- Files with letters outside plain ASCII in the name or folder [Shōgun, Amélie, Ștefan as a user name]
  no longer fail at the video encode. SVT-AV1 reads its command line in the old Windows code page, so
  "Shōgun" reached it as "Shogun" and the path was not found. When a path has such letters, SVT-AV1
  now writes to an ASCII-only folder [RazAV1_work at the root of the output drive, otherwise in
  C:\Users\Public] and the finished stream is moved back, instantly on the same drive. The grain
  table goes the same way. Probes and the grain calibration use the same fallback when the user's
  TEMP folder has such letters.

### 1.1.1-rc5

**Audio**
- Optional second audio track, for a second language in the same file [for example the original plus a
  dub]. Audio tab > SECOND TRACK: Off [default], Same as the main track [the same Opus, loudness and
  dialogue steps, with its own channels] or Kept as it is [copied untouched]. WHICH TRACK picks it:
  automatic [the best track in another language than the main one, not commentary] or any track.
  Profiles: audio_second = off, same or copy.
- It encodes next to the main track, so it adds no time. The main track stays the default; both get
  their language. If the second track fails, the film is finished with the main track and a warning.
- The size estimate counts both tracks. Resumed encodes keep the second track.

### 1.1.1-rc4

**Picture**
- Clumped grain is no longer stronger than the film's. The clump filter raises the grain [on El Hoyo
  by about 18%] and nothing lowered it again, so the grain came out both bigger and stronger than
  rc2's. The grain tables are now lowered by the filter's own gain. The measured shape itself was
  right: drawn from its coefficients, the grain matched the film's clumps in every direction.
  Measured plans from rc3 are analysed again once [the scene scan is reused].

### 1.1.1-rc3

**Picture**
- Grain shape is measured on the untouched source. Grain changes from frame to frame while a still
  picture does not, so two neighbouring frames are compared in still, flat, mid-bright areas. rc2
  measured what a denoise took away, and a denoise mostly takes the fine part: the clumps stayed in
  the clean picture and were missed, so the grain came out too fine [El Hoyo measured 0.14; in tests
  this way finds grain like it at about 0.45]. Measured plans from rc2 are analysed again once [the
  scene scan is reused].
- The log names the shape honestly: slightly soft grain, medium clumps or coarse clumps.
- A protection VapourSynth cannot build [detail, skin, low-light] is now shown as a warning and
  written to the log and vs_error.txt. Before, it was skipped quietly.

**Audio**
- The peak limiter runs at 4x the sample rate and holds -3 dBFS. Opus turns peaks between samples
  into real peaks: on El Hoyo the centre channel reached +2 dBFS with the rc1 limiter. In a test on
  its loudest scene, the peak went from +0.8 to -0.6 dBFS.

**Fixes**
- The window read load.txt while the engine was writing it, which filled errors.log with sharing
  errors. It now reads without locking.

### 1.1.1-rc2

**Picture**
- Grain shape: the grain put back now clumps like the film's own. With the film's grain measurement,
  the grain alone [the source minus a strong denoise, on flat, mid-bright areas] is measured for how
  it follows its neighbours, and the grain tables get the AV1 grain filter [24 coefficients] that
  draws grain of the same size. Before, the grain was single-pixel noise that looked too fine on
  35mm films. It costs no bits: the player draws the grain. The grain amount is measured again with
  the new shape, so the amount put back stays right.
- Grain shape setting: Like the film [measured, default], Fine [single-pixel, as 1.1], Medium or
  Coarse clumps. Films with almost no grain, or with fine grain, stay Fine on Like the film. Measured
  plans made by 1.1 are analysed again once [the scene scan is reused], so their tables get the shape.
- Low-light protection: dim areas [about 2% to 32% above black] keep up to 35% of the source, in
  brightness and in colour. It goes by brightness, so faces and colours under red, blue or green
  light are covered too, where skin protection cannot see them. Nothing is brightened. The strong
  chroma denoise is softened there the same way, against blotchy colour in coloured light. Costs a
  little more in dim scenes.
- Skin protection covers dim faces: its floor went from about 12% to about 3% above black.
- New settings in the Denoise tab and profile keys grain_shape and knlm_lowlight, translated in all
  nine languages. The log shows the shape and the low-light protection.

### 1.1.1-rc1

**Audio**
- Loudness in two passes. The whole track is measured first [EBU R128], then raised or lowered by
  one fixed amount to the target, with a peak limiter at -2 dBFS. Quiet and loud scenes keep their
  distance; before, the single-pass loudnorm rode the level up and down and squeezed the film's
  dynamics. If the measurement fails, the old single-pass loudnorm is used and the log says so.
- Loudness target: -16 LUFS [default, as loud as 1.1.0], -18 or -20. Quieter targets leave more
  room for explosions, so less of the peaks is held back.
- Dialogue: Normal, Clearer [+2 dB on the centre channel, the new default] or Strong [+4 dB]. Only
  the centre channel is lifted, so music and effects stay as mixed. Stereo mixes made from 5.1 get
  the lift before the downmix.
- 7.1 to 5.1 uses a fixed matrix: the back and side surrounds both go into the 5.1 surrounds at
  -3 dB. Before, ffmpeg's automatic downmix decided.
- Opus frames are 20 ms [the encoder's default, a little more efficient] instead of 10 ms.
- The old extra gain of x1.4 before the loudness step is gone; the measured gain replaces it.
- The log has a Loudness line: the measured loudness, its range and the gain used.
- New settings in the Audio tab and in Settings > Defaults, profile keys audio_loudness and
  audio_dialogue, translated in all nine languages.

</details>

## 1.1.0

**Picture: measured denoise and grain**
- The film's grain is measured before the plan [on the GPU, once per film, cached], and so is the
  grain the grain tables really put back at the output size. Every scene gets the denoise strength
  that removes about 80% of its own grain, and the grain put back is what was removed. Clean films
  and clean scenes are left almost alone [new level 0 = no denoise].
- Grain removed: 60%, 70%, 80% [default] or 90% of each scene's grain. Less keeps more real texture;
  changing it needs no new measurement.
- Grain amount: 80%, 100% [default], 120% or 150% of the removed grain comes back as film grain
  synthesis.
- Detail protection [on by default]: edges and texture [hair, beards, fabric, eyes] keep up to half
  of the source, so denoising works mostly on flat areas like skies and walls.
- Skin protection [on by default]: skin-coloured areas of every skin tone keep part of the source,
  so faces keep their pores and texture.
- Colour noise is denoised a little harder than brightness.
- Denoise levels 0-9 on one fixed ladder; plans made by 1.0 are made again automatically [the scene
  scan is reused, so it is quick].
- Ordered dither after KNLMeansCL: faster, with no visible difference.

**GPU-only denoising**
- hqdn3d [CPU] is no longer a choice and the RAZ Triangle Classic profile is gone. Without
  VapourSynth, or when it fails on a film, the file stops with the reason instead of falling back to
  the CPU. Workflow 4 [HDR to SDR tonemap] still uses hqdn3d inside ffmpeg. The stock profiles need
  no GPU.

**Quality checks and estimates**
- Banding score [CAMBI] for every probe next to VMAF, on the picture without film grain. The source
  is scored too, so banding that is already on the disc is not blamed on the encode.
- The estimate shows the space saved, for example "~1.93 GB, 89% smaller".
- One probe now covers the opening minutes, and the size and time estimates are tuned on real encodes.

**Speed**
- The audio is encoded at the start of each film, while the analysis leaves CPU time free, so it no
  longer adds time at the end.
- vspipe gets the same CPU priority and efficiency-mode opt-out as the encoder.
- Load meter: CPU and GPU use next to the speed on the Encoding page.

**Window**
- Pause and Resume during an encode.
- Italian and Polish: nine languages in all, and every text in the window is translated now.
- The Encoding page shows the source size after the file name; the queue's Quality column shows
  banding; History shows banding and the real average speed [fps] of every encode.
- Denoise and grain tab: frames compared [d], search area [a], Grain removed, Protect detail and
  Protect skin can be set per file.
- Profiles: `preset_4k`, a separate preset for the 4K workflows.

**Fixes**
- Subtitles keep their language and name after they are picked, reordered and set as default;
  chapter names are kept too.
- The Simple view quality choices and the GPU strength labels can be translated.

## 1.0.1

- Fixed: 4K HDR10/HLG passthrough failed on every probe with SVT-AV1 4.3 [the encoder refused an
  option it no longer has], and the failure was counted as a success, so the size and time estimates
  were wrong. `--enable-hdr` is now only passed when the encoder still supports it.
- A probe that produces no video now counts as failed and shows the encoder's own error message.
  When every probe fails, the full encode does not start.
- Translations of the window: Romanian, Spanish, French, German, Portuguese (Brazil) and Russian
  [AI-translated, corrections welcome]. Pick one in Settings > Appearance > Language.
- Keyboard: Delete removes the selected files, Alt+Up/Down moves them, Ctrl+O / Ctrl+Shift+O add
  files or a folder, Ctrl+1 / Ctrl+2 switch between the Files and Encoding pages.

## 1.0.0 (first public release)

The first public version of RazAV1 (developed privately as "AV1 Master Encoder").

**Encoders and profiles**
- SVT-AV1, SVT-AV1-Essential and SVT-AV1-HDR, each compiled from its own source with its own update
  check and rollback (official Windows builds as a fallback for the forks).
- Profiles: RAZ Triangle (tuned, GPU denoise), RAZ Triangle Classic (CPU denoise) and a stock profile
  for every encoder. **Save as...** makes your own.
- First start asks for tuned or plain AV1 as the default.

**Picture**
- Crop scan over the whole film that keeps changing aspect ratios.
- Adaptive plan: a denoise level and a grain ISO per scene, gradual changes between scenes, editable
  on a timeline.
- Denoising with KNLMeansCL on the GPU (fixed strength per level, or measured on each film) or hqdn3d.
- SVT-AV1 compiles with Visual Studio 2019 (MSVC) or 2022 (Clang; built without its AVX-512 code
  there, AVX2 is used, quality is the same).
- Grain tables made by the app: a port of libaom's photon noise generator, any output size, 14 ISO
  steps from 100 to 6400, SDR, HDR10 and HLG. Your own `.tbl` files still come first.
- Scene cut detection that adapts to motion and ignores flashes; optional keyframes on scene cuts.
- Workflows for 1080p films, TV episodes, 4K to 1080p, HDR to SDR tonemapping, anime and 4K passthrough.

**Preview and encoding**
- Probes over the whole film: preview reel, size and time estimate, VMAF per probe, before the full encode.
- Audio in parallel: Opus (5.1, 7.1 or stereo, automatic or custom bitrate, EBU R128 loudness) or copy.
- Subtitles: choose tracks, order and the default track; fonts are kept.
- Output folder, file name pattern and existing-file rule.
- The engine refuses to encode a file whose settings it cannot read, instead of using blank settings.

**Window**
- Files and Encoding pages, settings in tabs (Video, Denoise and grain, Audio, Subtitles, Output,
  Source, Advanced, Command), tabs marked when they differ from the profile, reset per tab.
- Simple and Advanced views, warnings for choices that make little sense.
- Live engine output with size, time left, speed and bitrate; History with the space saved.
- Graphite dark theme, a UI size that follows the window, resizable panels and columns.
- Settings > Defaults for audio, crop and output across all profiles.
- Update check and one-click **Update now**, Copy diagnostics, language files for translations.

## Before 1.0 (private versions, as "AV1 Master Encoder")

**v7** - KNLMeansCL calibrated per film against the hqdn3d levels, VMAF scores for the probes, engine
output, live size/time/speed and abort inside the window, grain plan editor.

**v6** - Portable folder with automatic setup: ffmpeg, VapourSynth and SVT-AV1 compiled locally.

**v5** - The window, profiles, KNLMeansCL denoising on the GPU.

**v4.3** - From one file to a queue.
- Drop several files or whole folders; each gets its own crop, plan and audio pick, with no
  questions in between. "Send To" menu entry.
- Presets file and last settings, a start screen and a ready screen that carry on by themselves.
- Source detection (SDR, HDR10, HLG, Dolby Vision) with a suggested workflow, and warnings when the
  chosen workflow doesn't fit the file.
- New workflows: 4K SDR kept at 4K, and 4K HDR10/HLG passthrough with the mastering display and
  light levels kept. HDR grain tables.
- Audio track picked automatically (preferred language, no commentary, most channels).
- Resume after a crash: a finished video stream is reused, only audio and mux are redone.
- Smart probe placement: no intro or end credits, probes start on scene cuts, every denoise level
  covered. Encode time estimate next to the size estimate.
- A log file per encode, optional subtitles and fonts (with a retry without them if the mux fails).
- CPU mode (max, normal, low), sleep or shutdown when the queue is done, a notification at the end.

**v4.2** - Adaptive mode: the film is split into scenes, each gets a denoise level (1-5) and a grain
tier, applied with timed hqdn3d commands and a timed grain table. The plan can be reused or edited
in Notepad, and the probes use the settings of the scene they land in.

**v4.1** - Analysis pass that measures brightness and scene cuts across the film (report only), the
groundwork for the adaptive mode.

**v4.0** - ISO 200 grain table. The audio's real channel layout is read: 7.1 and 6.1 become 5.1,
5.0, stereo and mono keep their shape, with the downmix before loudness normalisation and a channel
check after the encode. Audio progress in percent. Grain tables picked by the output size.

**v3.4.2** - Crop scan over the whole film (40 short clips per hour) that keeps every aspect ratio,
so mixed-ratio films keep their full picture.

**v3.4.1** - Checks before starting (encoder, ffmpeg, the tonemap filter), audio track choice, crop
detection, the source frame rate kept, a denoise strength per grain profile, audio encoded in
parallel with the video, a confirmation after the preview, the real size and time at the end, and
the temporary streams kept when something fails.

**v2.5.4** - The first version: a script to drop a film on. Five workflows (1080p film, TV episode,
4K to 1080p, 4K HDR/Dolby Vision to 1080p SDR with tonemapping, anime), hqdn3d denoising, ISO 400
and ISO 800 grain tables, CRF 30 or 26, SVT-AV1 preset 5, six probes per hour with a size estimate
and a playable preview reel, Opus 5.1 audio with loudness normalisation.
