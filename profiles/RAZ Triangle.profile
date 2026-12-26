# RAZ Triangle - the balance of size, time and look.
# Your v4.3 settings plus KNLMeansCL on the GPU and the dark-scene options of SVT-AV1 4.x.
# 1.0: fixed KNLMeansCL strengths per denoise level; the adaptive plan still picks the level for every scene.
# 1.1: the film's grain is measured, every scene gets its own denoise strength and the removed grain back,
#      detail protection, GPU-only denoising.
# Edit any value in Notepad. Lines starting with # are ignored.
description=v4.3 settings plus GPU denoising [KNLMeansCL, a level per scene] and more bits for dark scenes.
preset=5
# 1.1: preset for the 4K workflows [6 and 7]; blank = the same as preset. 6-7 is about 30-100% faster at 4K.
preset_4k=
crf=30
crf_tv=26
# mode: 1 = static, 2 = adaptive      grain: static 1-4 = none/ISO200/ISO400/ISO800, adaptive 2-4 = light/medium/heavy
# [with knlm_h=auto the adaptive plan is measured on the film and the grain choice is not needed]
mode=2
grain=3
# denoiser: knlm [GPU, needs VapourSynth and an OpenCL GPU] or none. 1.1: hqdn3d [CPU] is no longer a choice;
# only workflow 4 [HDR to SDR tonemap] uses it, inside ffmpeg.
denoiser=knlm
# auto = measure the film's grain [once per film, cached in the plan folder]: every scene gets the strength
#        that removes about 80% of its own grain, and the grain put back is what was removed
# fixed = the film-relative plan of 1.0 [levels around the film's typical grain, from the grain choice]
knlm_h=auto
# multiply the denoise strength [1.15 = 15% stronger, 0.9 = gentler]
knlm_scale=1.0
# detail protection: edges and texture keep up to half of the source [1 = on, 0 = off]
knlm_protect=1
# skin protection: skin-coloured areas keep part of the source, so faces keep their texture [1 = on, 0 = off]
knlm_skin=1
# 1.1.1: dim areas keep part of the source, brightness and colour [faces and colours under coloured light]
knlm_lowlight=1
# measured plan: how much of each scene's grain is removed [60, 70, 80 or 90 percent of its energy];
# the rest stays as real grain, the removed part comes back as film grain synthesis
knlm_remove=80
# 1.2.0: each scene's removal may move this many points around it [0, 5 or 10]: grainier and faster scenes lose
# more of their grain, darker and cleaner ones keep more
knlm_adapt=10
# temporal radius [1 = previous and next frame; 2 is stronger on grain but about half the GPU speed]
knlm_d=1
# search radius [2 is the usual; 3 finds more matches, slower]
knlm_a=2
# chroma strength = luma strength x this [colour noise costs bits and carries little detail]
knlm_chroma=1.4
# Dark scenes: more bits for dark frames, quantisation matrices for smoother gradients
luma_bias=10
enable_qm=1
qm_min=2
sharpness=0
vb_strength=2
audio_51_kbps=256
# subs: 1 = keep all subtitle tracks, 0 = drop [the GUI lets you pick per file]
subs=0
# v1: encoder and crop [the window can change both per file]
encoder=mainline
crop=auto
# v1: grain ISO [blank = from the grain choice; 100, 200, 260, 320, 400, 500, 600, 800, 1000, 1200, 1400, 1600, 3200 or 6400]
grain_iso=
# 1.1: grain amount, percent of the removed grain that is put back [80, 100, 120 or 150]
grain_strength=100
# 1.1.1: how the grain clumps: auto [measured with the film], fine [1.1], medium or coarse
grain_shape=auto
# rc7: colour grain: auto [measured with the film] or off [brightness grain only]
grain_color=auto
# rc10: image subtitles [Blu-ray PGS]: replace [text only], both [text and the images] or off
sub_ocr=replace
# 1.2.1-rc6: OCR reads compared with a reference SRT are kept in the OCR history [ocr_learn next to the app],
# and the OCR uses the fixes learned from them [1 = on, 0 = off]
ocr_learn=1
ocr_fixes=1
# 1.2.1-rc10: the OCR uses the word base built from SRT files [Word base... on the subtitles page]
ocr_words=1
# 1.2.1-rc13: the accents read from the picture [Romanian]
ocr_ink=1
# v1: keyframes on scene cuts [1 = on, experimental]
scene_kf=0
# v1: audio [blank = Settings > Defaults]: audio_format opus or copy, audio_channels auto, keep or stereo,
# audio_kbps a number or blank for automatic, audio_norm 1 = even loudness, 0 = untouched
audio_format=
audio_channels=
audio_kbps=
audio_norm=
# 1.1.1 [blank = Settings > Defaults]: audio_loudness -16, -18 or -20 LUFS, audio_dialogue 0, 2 or 4 dB on the centre channel
audio_loudness=
audio_dialogue=
# 1.1.1-rc5 [blank = off]: audio_second off, same [a second language, processed like the main track] or copy [kept as it is]
audio_second=
# v1: output [blank = Settings > Defaults]: out_dir a folder, out_name e.g. {name}_AV1_{res}_{grain}, out_exists number, skip or replace
out_dir=
out_name=
out_exists=
