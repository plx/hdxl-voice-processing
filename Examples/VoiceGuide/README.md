# VoiceGuide

Run the [DocC lessons](../../Documentation/DeveloperGuide.md) from a
checkout on macOS 27 with Xcode 27.0 and Swift 6.4. This independent Swift
package uses public products and generates its own PCM. From the root, run

```sh
swift run --package-path Examples/VoiceGuide VoiceGuide
```

- [Offline.swift](Sources/VoiceGuide/Offline.swift) measures 240 ms of a
  two-harmonic signal. Expect 71 available frames, a partial coverage
  warning at the first frame and an unavailable short input. Compare
  the profile hashes after doubling the time smoothing window.
- [Inspection.swift](Sources/VoiceGuide/Inspection.swift) checks 2,049
  one-sided spectrum bins and seven CPPS curves at frame index 20.
  Its CPPS line should match the [Core consumer](../CoreConsumer/Sources/CoreConsumer/ScalarCPPS.swift)
  on the measurement and profile. Only the inspection exports curves.
  Read the printed axis units. The SwiftUI view compiles as part of the
  example. Use [Voice Workbench](../VoiceWorkbench/README.md) for an
  interactive inspector.
- [Comparison.swift](Sources/VoiceGuide/Comparison.swift) writes two WAV
  files to a temporary folder and analyzes their contents independently.
  Halving amplitude halves RMS. The two recordings lack acquisition context,
  so the workspace withholds a difference. The example removes its files
  on return.

Success ends with `Passed offline, unavailable, profiles, spectrum, cepstrum and replay`.
No microphone, private data or service is required. The capture and
personal-feedback lessons use the [native host](../VoiceWorkbench/README.md)
for their compiled excerpts.
