# On-device audio research · [#14](https://github.com/Lzchyi/Lunely/issues/14)

**EQ, volume leveling and Audio Lab are disabled as of 0.6.0 build 17.** Playback stays inside [WKWebView](https://developer.apple.com/documentation/webkit/wkwebview). Lunely does not capture, record or export service audio. Prior EQ preferences are ignored.

## What the tests established

The build 16 experiment changed the frequency response of locally generated signals. A separate guest test with two YouTube Music calibration tracks showed no measurable input at the filters while playback advanced. A muted reference branch confirmed that the meter worked. A running Web Audio context alone cannot confirm an effect on streamed audio. [WebKit issue 266922](https://bugs.webkit.org/show_bug.cgi?id=266922) describes a similar problem with MediaSource playback.

The archived filter and local file experiments live under `Tests/LunelyTests/AudioExperiments`. Their former settings views are in `Experiments/Audio`. The optional host check below exercises only the synthetic Web Audio experiment.

```sh
swiftc -swift-version 6 Tests/LunelyTests/AudioExperiments/{Equalizer,EqualizerBridge}.swift Sources/Lunely/Services/PlaybackHost.swift script/verify_audio.swift -o .build/verify_audio
.build/verify_audio
```

## True bandwidth extension and compression repair

Bandwidth extension predicts energy above a cutoff. Compression repair also targets artifacts within the retained frequencies. A model optimized for a low-pass cutoff or speech can change music that already has high-frequency content. The first baseline should be unprocessed, level-matched stereo at the actual target codec and bitrate.

[Google’s audio settings](https://support.google.com/youtubemusic/answer/9076559?hl=en) list a 256 kbps AAC/Opus ceiling for high quality. The actual codec and bitrate in Lunely have not been measured. Resampling or writing FLAC cannot recover information discarded by encoding. A restoration model estimates missing detail and can introduce new artifacts.

## Evidence

| Candidate | Decision |
| --- | --- |
| [Apollo](https://arxiv.org/pdf/2409.08514) | The paper simulates MP3 at 24–128 kbps. Its [M3 test](https://github.com/JusperLee/Apollo/blob/main/MACOS_ARM64.md) took 5.78 seconds for six seconds of audio with 4.83 GiB peak footprint on MPS. Six-second chunks with one second of overlap took 12.59 seconds for 12 seconds of stereo audio at 5.39 GiB peak. That configuration falls behind playback. The [repository license](https://github.com/JusperLee/Apollo/blob/main/LICENSE) is CC BY-SA 4.0. Checkpoint redistribution needs separate review. |
| [North Star](https://github.com/Lercas/north-star) | Worth watching for music-specific repair. Its aggregate ViSQOL score was 4.633 versus 4.652 for the input. The research checkpoint is withheld and the [release page](https://github.com/Lercas/north-star/releases) had no public package at review. M4 Max throughput cannot establish sustained M2 Air performance. |
| [FlashSR](https://huggingface.co/YatharthS/FlashSR) | A small model that expects 16 kHz input and predicts 48 kHz output. Feeding it full-band music would first require discarding frequencies above 8 kHz. Reject for this path. |
| [AudioSR](https://github.com/haoheliu/versatile_audio_super_resolution) | The authors describe training on low-pass filters and difficulties with codec artifacts. Defer for this use case. |
| [RESTORE](https://github.com/MelissaChen15/restore) | Targets historical recordings and has a [noncommercial license](https://github.com/MelissaChen15/restore/blob/main/LICENSE). Exclude from the base app. |

## What would change the decision

1. Start with authorized local stereo reference files. Compare untouched AAC and Opus at 128 and 256 kbps, an opt-in [AVAudioUnitEQ](https://developer.apple.com/documentation/avfaudio/avaudiouniteq) baseline with headroom, and any candidate model. Include a bypass. Use level-matched blind comparisons, transient and stereo checks, and objective metrics. Reject regressions or an inconclusive benefit.
2. Confirm RAM on a fanless M2 MacBook Air. Measure sustained throughput and latency, memory, battery and thermals across transitions in a long session. Require ample real-time margin and zero dropouts. No device or listening measurements were made for this review.
3. Only revisit streaming after confirming an authorized supported integration. Keep any experiments local until then.
4. If those gates pass, keep the feature off by default. Disclose model size, license, tested hardware, cost and estimated output before download. Use a separate versioned data-only package with a signed manifest, compatibility limits, size and SHA-256 checks, atomic installation, cancellation and removal. Keep inference code in the app and prefer Core ML. Bypass on errors or resource pressure and release memory when disabled.

If a candidate passes, distribute a versioned model as a data-only GitHub release asset. Keep the installer disabled by default. [Apple documents on-device model compilation](https://developer.apple.com/documentation/coreml/downloading-and-compiling-a-model-on-the-user-s-device). It solves the packaging step only. Never load downloaded executables or scripts.

The longer-term hardware and listening checks above remain open for a general-purpose music model.
