# On-device audio research · [#14](https://github.com/Lzchyi/Lunely/issues/14)

**Recommendation — leave streaming playback unchanged.** Lunely controls a media element inside [WKWebView](https://developer.apple.com/documentation/webkit/wkwebview). Its current bridge provides playback controls and timing, with no PCM input to an app-owned audio engine. I found no verified, permitted processing path for this player. Do not capture, record, extract or reroute service audio to obtain one.

[Google’s audio settings](https://support.google.com/youtubemusic/answer/9076559?hl=en) list a 256 kbps AAC/Opus ceiling for high quality. The actual codec and bitrate in Lunely have not been measured. Resampling or writing FLAC cannot recover information discarded by encoding. A restoration model estimates missing detail and can introduce new artifacts.

## Evidence

| Candidate | Decision |
| --- | --- |
| [Apollo](https://arxiv.org/pdf/2409.08514) | The paper simulates MP3 at 24–128 kbps. Its [M3 test](https://github.com/JusperLee/Apollo/blob/main/MACOS_ARM64.md) took 5.78 seconds for six seconds of audio with 4.83 GiB peak footprint on MPS. That leaves little headroom. The [repository license](https://github.com/JusperLee/Apollo/blob/main/LICENSE) is CC BY-SA 4.0. Checkpoint redistribution needs separate review. |
| [North Star](https://github.com/Lercas/north-star) | Worth watching. Its aggregate ViSQOL score was 4.633 versus 4.652 for the input. The research checkpoint is withheld and the [release page](https://github.com/Lercas/north-star/releases) had no public package at review. M4 Max throughput cannot establish sustained M2 Air performance. |
| [AudioSR](https://github.com/haoheliu/versatile_audio_super_resolution) | The authors describe training on low-pass filters and difficulties with codec artifacts. Defer for this use case. |
| [RESTORE](https://github.com/MelissaChen15/restore) | Targets historical recordings and has a [noncommercial license](https://github.com/MelissaChen15/restore/blob/main/LICENSE). Exclude from the base app. |

## What would change the decision

1. Start with authorized local stereo reference files. Compare untouched AAC and Opus at 128 and 256 kbps, an opt-in [AVAudioUnitEQ](https://developer.apple.com/documentation/avfaudio/avaudiouniteq) baseline with headroom, and any candidate model. Include a bypass. Use level-matched blind comparisons, transient and stereo checks, and objective metrics. Reject regressions or an inconclusive benefit.
2. Confirm RAM on a fanless M2 MacBook Air. Measure sustained throughput and latency, memory, battery and thermals across transitions in a long session. Require ample real-time margin and zero dropouts. No device or listening measurements were made for this review.
3. Only revisit streaming after confirming an authorized supported integration. Keep any experiments local until then.
4. If those gates pass, keep the feature off by default. Disclose model size, license, tested hardware, cost and estimated output before download. Use a separate versioned data-only package with a signed manifest, compatibility limits, size and SHA-256 checks, atomic installation, cancellation and removal. Keep inference code in the app and prefer Core ML. Bypass on errors or resource pressure and release memory when disabled.

No model, new permission, runtime or download is included in this build.
