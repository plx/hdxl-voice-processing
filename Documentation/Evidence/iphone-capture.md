# Foreground iPhone capture at startup

On 2026-12-26 UTC the signed Capture Check host opened the built-in
microphone on an iPhone 14 Pro Max (`iPhone15,3`, arm64), iOS 27.2.1
(`24B156`). After the [startup correction](https://github.com/plx/hdxl-voice-processing/issues/320),
ten short captures on the same owner finished with ten distinct epochs.
The longer run delivered 122 seconds of audio. Its formal acceptance
remains deferred because callback durations were not measured.

## Results

| Run | Active time | Accepted / drained chunks | Consumed frames | Outcome |
| --- | ---: | ---: | ---: | --- |
| Original, first grant | 3.054 s | 30 / 30 | 144,000 | Passed |
| Original, first restart | 4.81 ms | 0 / 0 | 0 | Failed, route boundary |
| Original, new launch with permission | 2.03 ms | 0 / 0 | 0 | Failed, route boundary |
| Original, route reason observed | 5.93 ms | 0 / 0 | 0 | Failed, category change |
| Corrected, ten starts and stops | 20.180 s total | 200 / 200 | 960,000 | Passed |
| Corrected, continuous foreground | 122.015 s | 1,220 / 1,220 | 5,856,000 | Deferred, missing callback timing |

The original package was `a0f84ea00f4493c121a5d6d3028c7fcdc6ec30be`,
the tree merged by [#319](https://github.com/plx/hdxl-voice-processing/pull/319).
The corrected package was `603dadbeb3b02d1861c845123f77b266101606d1`.
All three failed starts reported unknown loss extent. The host stopped
each attempt. No accessory was switched. On the diagnostic repetition,
iOS delivered reason 3 (category change) after the first control reading.
The previous route had speaker output and no input. The observed recording
route had built-in microphone input and no output. The same transition
occurred on all ten successful starts after the correction.

The foreground host owned activation and deactivation. It requested the
record category, measurement mode, no category options, the native format
and arithmetic channel mean. The session and tap both reported 48 kHz,
with a 23 ms session I/O buffer. Tap data was mono planar Float32. The
engine reported voice processing disabled and the session reported its
echo-cancelled input feature disabled. Other echo cancellation, gain
control, noise suppression and the rest of the device path remain unknown.

The tap hint was 4,096 frames, the limit was 32,768 frames per chunk
and the queue had 16 slots. In every corrected epoch the peak was one
slot, the closed queue drained to zero, and there were no dropped frames,
invalid chunks, overflows, oversized chunks, gaps or producer violations.
Each short capture consumed 96,000 frames. The average of 4,800 frames
per delivered chunk does not establish the size of each callback.

## Collection and limits

The phone was wired to the development Mac with Low Power Mode off.
Xcode 27.2 (`27B52`, iPhoneOS 27.2 SDK) built Release with one job.
The host ran in the foreground without an attached debugger. The
operator authorized the microphone checks. There was no prescribed
speech or calibrated stimulus. The worker discarded audio in memory.

1. Build the [iOS host](../../Examples/IOSCaptureHost/README.md) with
   development signing. Verify the signed app's microphone usage
   description and absence of background audio. Launch idle, request
   permission explicitly, grant it and stop after three seconds.
2. Use the [native protocol](../NativeCaptureAcceptance.md) with the same
   owner for each two-second start. Leave at least 450 ms after each stop.
   Relaunch for the continuous 122-second trial. Preserve any failed
   attempt and stop the sequence at an unexpected boundary.
3. These runs used a private control screen to call the example's Start
   and Stop actions, retain each terminal snapshot and sample history,
   and observe route reasons and port types. The capture worker, audio
   adapter and callback came from the indicated source revisions.
   Authorization on the first launch was undetermined until the user
   explicitly started the check. The later sequences were operator-approved
   foreground launches with permission already granted.
4. Evaluate the individual private forms with
   `python3 Tools/Capture/device_trial.py evaluate <trial.json>`.
   Cross-check monotonic epoch order, terminal admissions, worker totals,
   sample depths against peak occupancy and readings during the active
   end window. The continuous run had 120 readings including the final
   drain. The last active reading was at 121.326 seconds.

These observations apply to one phone and route. They establish no
background support, processing deadline, power budget, acoustic accuracy or
general support tier. [#74](https://github.com/plx/hdxl-voice-processing/issues/74)
tracks further physical checks. [#316](https://github.com/plx/hdxl-voice-processing/issues/316)
tracks deferred resource measurements. The earlier release acceptance
report describes the original candidate.
