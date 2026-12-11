# SVT-AV1-Essential: the encoder exactly as its authors ship it.
# Nothing is tuned: no denoising, no grain tables, no crop, no extra options.
# Preset and CRF are blank, so the encoder uses its own defaults; set them in the window if you like.
description=Stock SVT-AV1-Essential with its own defaults. Only what you set in the window is passed on.
encoder=essential
stock=1
preset=
# 1.1: preset for the 4K workflows [6 and 7]; blank = the same as preset. 6-7 is about 30-100% faster at 4K.
preset_4k=
crf=
crf_tv=
mode=1
grain=1
denoiser=none
crop=
keyint=
svt_params=
audio_51_kbps=256
subs=0
# v1: grain ISO [blank = from the grain choice; 100, 200, 260, 320, 400, 500, 600, 800, 1000, 1200, 1400, 1600, 3200 or 6400]
grain_iso=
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
