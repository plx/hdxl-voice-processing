# Ownership and concurrency review

Use this alongside [the compatibility decision](../Architecture/0005-public-api.md).
The reviewed unit is one instance, subscription or stream epoch. A value
type can still contain borrowed storage. Copying its wrapper does not
extend the callback lifetime.

## Choose the owner before starting work

| Owner | May keep | Give up or recreate |
| --- | --- | --- |
| Control actor | Immutable requests, validated profiles, resource limits, intent and generation | Cancel superseded starts, retire callbacks and await termination before replacing the owner. |
| One serial analysis worker | A prepared processor, its mutable workspace and the current stream state | Reset at declared discontinuities. Finish or explicitly discard partial work before a profile change. Never call the same active processor recursively. |
| Synchronous callback | An owned result, or an explicitly budgeted copy of selected stages | Finish reading the borrowed input, output and axes before returning. Do not carry a borrowed view into a task or retain it as history. |
| Delivery owner | One serialized publisher, a bounded mailbox per subscription and an optional latest value | Terminate subscribers, drop old generations and report coalescing separately from acquisition loss. |
| Main actor | UI state, selection, an owned inspection, replay and capture control | Cancel displaced tasks and feeds, reject stale responses, and stop playback before releasing the lease. |

Choose an actor, serial executor or single synchronous call chain for
mutable DSP. The prepared processor itself does not cross isolation domains.
A `Sendable` sample or immutable profile imposes no serialization on the
processor that consumes it. See [Swift concurrency](https://docs.swift.org/swift-book/documentation/the-swift-programming-language/concurrency/)
and the [scheduler contract](../Architecture/0004-shared-scheduling.md).

## The two explicit Sendable exceptions

The default products contain two `@unchecked Sendable` classes. The
[syntax check](../../Tools/API/SourceInspection.swift) parses inherited
types, including extensions. The [client gate](../../Tools/API/clients.py)
matches each exception to its declaring file and type. Both classes
join native capture to a worker. Preserve the single producer and single
consumer even when a client has references on several executors.

- [PCMTransfer](../../Sources/HDXLVoiceProcessingAudio/PCMTransfer.swift)
  owns fixed-capacity storage. One admitted producer copies the input
  synchronously. The reader owns a published slot during `withNext`.
  Publication and slot release delimit their respective turns.
  A close request and a quiescent producer are different states. Keep
  the owner alive through the last callback. [Transfer tests](../../Tests/HDXLVoiceProcessingAudioTests/PCMTransferTests.swift)
  cover the copy, context lifetime, overlapping admission, consumer
  reentry, concurrent bursts and final publication during close.
- [PreparedCaptureTap](../../Sources/HDXLVoiceProcessingAudio/PreparedCaptureTap.swift)
  binds the immutable native format and epoch to that transfer.
  Only the admitted callback uses mutable descriptors and clock state.
  The native buffers belong to the callback. Overlap, format changes and
  queue loss have explicit outcomes. [Retirement](../../Sources/HDXLVoiceProcessingAudio/RetiredCaptureTap.swift)
  keeps the final release off the audio callback. [Tap tests](../../Tests/HDXLVoiceProcessingAudioTests/MacOSCaptureTests.swift)
  cover format changes, overlap, overflow, late failure reporting and
  holding the last callback reference after stop.

Neither class offers multi-writer scheduling. The worker owns analysis.
There is no per-buffer dispatch task, history construction or UI work in
the tap. Recheck the [handoff decision](../Architecture/0003-pcm-transfer.md)
and named tests before changing either exception.

## Lifecycle and retained references

- **Mac.** [The controller](../../Sources/HDXLVoiceProcessingAudio/MacOSMicrophoneCapture.swift)
  installs its timer on the main run loop. This is the precondition
  for its isolated poll. The weak timer and notification callbacks
  avoid retaining the controller. A generation check discards old
  events. [The backend](../../Sources/HDXLVoiceProcessingAudio/SystemMacOSCaptureEngine.swift)
  removes its configuration observer and tap. Device lookup borrows the
  audio unit within the SDK closure. The returned device UID is caller
  owned under `kAudioDevicePropertyDeviceUID` in CoreAudio's
  `AudioHardwareBase.h`. Convert that retained value once. A missing
  identity stays unknown. Use the synthetic configuration-change and
  deinitialization tests in the tap suite above.
- **iOS.** [The controller](../../Sources/HDXLVoiceProcessingAudio/IOSCaptureController.swift)
  also creates the polling timer on the main actor. An intent must still
  be current after suspension. Invalidating a host lease terminates its
  authority. [The backend](../../Sources/HDXLVoiceProcessingAudio/SystemIOSCaptureBackend.swift)
  separates session observation from per-engine observation. Each set
  has explicit removal, with weak captures and generation checks at
  delivery. [Controller tests](../../Tests/HDXLVoiceProcessingAudioTests/IOSCaptureControllerTests.swift)
  exercise late permission, cancellation during activation, lease
  invalidation, a changed route and a new epoch. Check effective settings
  again before calibration reuse.
- **Shared control.** [CaptureLifecycle](../../Sources/HDXLVoiceProcessingAudio/CaptureLifecycle.swift)
  suppresses obsolete output on stop and coordinates driver shutdown,
  worker completion and delivery. Its event closures can outlive a view.
  Capture an owning host weakly, as in [Monitor](../../Examples/VoiceWorkbench/Sources/Workbench/Monitor.swift).
  Wait for `finish()` even after cancellation. A terminal wakeup
  must reach subscribers when the owner disappears. See
  [lifecycle tests](../../Tests/HDXLVoiceProcessingAudioTests/CaptureLifecycleTests.swift)
  and [snapshot tests](../../Tests/HDXLVoiceProcessingAudioTests/CaptureResultSnapshotTests.swift).
- **Presentation.** [Result publication](../ResultDelivery.md) limits
  publication counts. Bound the byte size of each payload separately.
  [Live plots](../../Sources/HDXLVoiceProcessingVisualization/AcousticLivePlots.swift)
  cancel displaced subscriptions. [Playback](../../Sources/HDXLVoiceProcessingAudio/ReplayPlayer.swift)
  filters old completions and releases ownership on stop or teardown.
  [Subscription](../../Tests/HDXLVoiceProcessingTests/ResultDeliveryTests.swift),
  [live plot](../../Tests/HDXLVoiceProcessingVisualizationTests/LivePlotTests.swift)
  and [playback](../../Tests/HDXLVoiceProcessingAudioTests/ReplayPlayerTests.swift)
  tests cover termination, replacement and cancellation.

## Scoped storage by implementation

The groups below cover the sample, workspace, file and native-call boundaries
reviewed for this candidate. Source links identify the implementations.
Tests exercise the named contracts using supported call sequences. The
stage-level benchmark accessors are development-only.

### Contracts

Read the declared input only for the operation. The caller supplies the receiver. Owned intermediate snapshots have a shared scalar budget.

[ProcessorContract](../../Sources/HDXLVoiceProcessing/Contracts/ProcessorContract.swift)

[Contract tests](../../Tests/HDXLVoiceProcessingTests/ContractTests.swift)

### Framing

Retain the window during emission, including cancellation. Finish handles a partial tail once. The next epoch starts on its own grid.

[PCMFramer](../../Sources/HDXLVoiceProcessing/Framing/PCMFramer.swift) · [WindowDefinition](../../Sources/HDXLVoiceProcessing/Framing/WindowDefinition.swift)

[Framing tests](../../Tests/HDXLVoiceProcessingTests/FramingTests.swift) · [Window tests](../../Tests/HDXLVoiceProcessingTests/WindowTests.swift)

### Levels

Keep the ring, weighting state and compensated sums with one worker. Samples and conversion buffers are transient.

[LevelFilter](../../Sources/HDXLVoiceProcessing/Levels/LevelFilter.swift) · [LevelInputDiagnostics](../../Sources/HDXLVoiceProcessing/Levels/LevelInputDiagnostics.swift) · [LevelWindowStorage](../../Sources/HDXLVoiceProcessing/Levels/LevelWindowStorage.swift) · [PreparedLevelAnalyzer](../../Sources/HDXLVoiceProcessing/Levels/PreparedLevelAnalyzer.swift)

[LevelLifecycle tests](../../Tests/HDXLVoiceProcessingTests/LevelLifecycleTests.swift) · [LevelStreaming tests](../../Tests/HDXLVoiceProcessingTests/LevelStreamingTests.swift)

### Conditioning

Use one prepared filter and coefficient store per worker. The Float and Double vDSP dot products use the current support synchronously. Preview retains its own filter tail.

[PreparedIntervalConditioner](../../Sources/HDXLVoiceProcessing/Conditioning/PreparedIntervalConditioner.swift) · [PreparedPreviewConditioner](../../Sources/HDXLVoiceProcessing/Conditioning/PreparedPreviewConditioner.swift)

[ConditioningReference tests](../../Tests/HDXLVoiceProcessingTests/ConditioningReferenceTests.swift) · [PreviewConditioning tests](../../Tests/HDXLVoiceProcessingTests/PreviewConditioningTests.swift)

### Fourier

Prepared transforms own the precision-specific vDSP setup and split workspace. Real packing, length, normalization and one-sided bins belong to the selected layout.

[PreparedFourierTransform](../../Sources/HDXLVoiceProcessing/Fourier/PreparedFourierTransform.swift) · [PreparedSpectrum](../../Sources/HDXLVoiceProcessing/Fourier/PreparedSpectrum.swift)

[Fourier tests](../../Tests/HDXLVoiceProcessingTests/FourierTests.swift) · [Spectrum tests](../../Tests/HDXLVoiceProcessingTests/SpectrumTests.swift)

### Spectral products

A row is temporary. Own a copy for later display. The long-term accumulator consumes the row before reuse.

[LongTermSpectrum](../../Sources/HDXLVoiceProcessing/SpectralProducts/LongTermSpectrum.swift) · [PreparedSpectrogram](../../Sources/HDXLVoiceProcessing/SpectralProducts/PreparedSpectrogram.swift) · [SpectrogramFrame](../../Sources/HDXLVoiceProcessing/SpectralProducts/SpectrogramFrame.swift)

[SpectralProduct tests](../../Tests/HDXLVoiceProcessingTests/SpectralProductTests.swift)

### Spectral shape

Moments, regressions and band ratios consume a compatible spectrum during the call. Keep their units and explicit invalidity.

[PreparedSpectralShape](../../Sources/HDXLVoiceProcessing/SpectralShape/PreparedSpectralShape.swift) · [SpectralShapeMoments](../../Sources/HDXLVoiceProcessing/SpectralShape/SpectralShapeMoments.swift) · [SpectralShapeRegression](../../Sources/HDXLVoiceProcessing/SpectralShape/SpectralShapeRegression.swift)

[SpectralShape tests](../../Tests/HDXLVoiceProcessingTests/SpectralShapeTests.swift)

### Cepstrum

A bounded column refers to prepared scratch. Preserve dependency timing when converting input or retaining a selected snapshot.

[BoundedCepstrogram](../../Sources/HDXLVoiceProcessing/Cepstrum/BoundedCepstrogram.swift) · [CepstralFrame](../../Sources/HDXLVoiceProcessing/Cepstrum/CepstralFrame.swift) · [CepstralInputConversion](../../Sources/HDXLVoiceProcessing/Cepstrum/CepstralInputConversion.swift) · [PreparedIntervalCepstrogram](../../Sources/HDXLVoiceProcessing/Cepstrum/PreparedIntervalCepstrogram.swift) · [PreparedPowerCepstrum](../../Sources/HDXLVoiceProcessing/Cepstrum/PreparedPowerCepstrum.swift) · [PreparedPreviewCepstrogram](../../Sources/HDXLVoiceProcessing/Cepstrum/PreparedPreviewCepstrogram.swift)

[CepstrumKernel tests](../../Tests/HDXLVoiceProcessingTests/CepstrumKernelTests.swift) · [CepstrumStreaming tests](../../Tests/HDXLVoiceProcessingTests/CepstrumStreamingTests.swift)

### CPP

A fit and peak search use the current column and fit workspace. Export selected curves inside that call.

[CPPOutput](../../Sources/HDXLVoiceProcessing/CPP/CPPOutput.swift) · [CPPSelection](../../Sources/HDXLVoiceProcessing/CPP/CPPSelection.swift) · [PreparedCPP](../../Sources/HDXLVoiceProcessing/CPP/PreparedCPP.swift)

[CPPKernel tests](../../Tests/HDXLVoiceProcessingTests/CPPKernelTests.swift) · [CPPStreaming tests](../../Tests/HDXLVoiceProcessingTests/CPPStreamingTests.swift)

### CPPS

The smoothing ring owns the columns needed for lookahead. Each emission lends its stage buffers until return. Preserve the union of dependencies.

[CPPSOutput](../../Sources/HDXLVoiceProcessing/CPPS/CPPSOutput.swift) · [PreparedCPPS](../../Sources/HDXLVoiceProcessing/CPPS/PreparedCPPS.swift) · [PreparedIntervalCPPS](../../Sources/HDXLVoiceProcessing/CPPS/PreparedIntervalCPPS.swift) · [PreparedPreviewCPPS](../../Sources/HDXLVoiceProcessing/CPPS/PreparedPreviewCPPS.swift)

[CPPSLifecycle tests](../../Tests/HDXLVoiceProcessingTests/CPPSLifecycleTests.swift) · [CPPSStreaming tests](../../Tests/HDXLVoiceProcessingTests/CPPSStreamingTests.swift) · [CPPSTiming tests](../../Tests/HDXLVoiceProcessingTests/CPPSTimingTests.swift)

### YIN

One worker owns the lag workspace and tracker. Copy a selected curve during emission, keeping unavailable lags distinct.

[PreparedYIN](../../Sources/HDXLVoiceProcessing/YIN/PreparedYIN.swift) · [PreparedYINAnalyzer](../../Sources/HDXLVoiceProcessing/YIN/PreparedYINAnalyzer.swift) · [YINOutput](../../Sources/HDXLVoiceProcessing/YIN/YINOutput.swift)

[YINStreaming tests](../../Tests/HDXLVoiceProcessingTests/YINStreamingTests.swift) · [YINTracker tests](../../Tests/HDXLVoiceProcessingTests/YINTrackerTests.swift)

### SWIPE′

Per-window state and candidate strengths are sequential. Bound retained frequency grids and restart continuity after gaps.

[PreparedSWIPEPrime](../../Sources/HDXLVoiceProcessing/SWIPEPrime/PreparedSWIPEPrime.swift) · [PreparedSWIPEPrimeAnalyzer](../../Sources/HDXLVoiceProcessing/SWIPEPrime/PreparedSWIPEPrimeAnalyzer.swift) · [SWIPEPrimeNumerics](../../Sources/HDXLVoiceProcessing/SWIPEPrime/SWIPEPrimeNumerics.swift) · [SWIPEPrimeOutput](../../Sources/HDXLVoiceProcessing/SWIPEPrime/SWIPEPrimeOutput.swift) · [SWIPEPrimeWindowStorage](../../Sources/HDXLVoiceProcessing/SWIPEPrime/SWIPEPrimeWindowStorage.swift)

[SWIPEPrimeFrame tests](../../Tests/HDXLVoiceProcessingTests/SWIPEPrimeFrameTests.swift) · [SWIPEPrimeStreaming tests](../../Tests/HDXLVoiceProcessingTests/SWIPEPrimeStreamingTests.swift)

### HNR

Interval and stream owners keep different normalization supports. Read the selected lag and correlation before reuse. Do not share the search workspace.

[HNRFrameOutput](../../Sources/HDXLVoiceProcessing/HNR/HNRFrameOutput.swift) · [HNRNumerics](../../Sources/HDXLVoiceProcessing/HNR/HNRNumerics.swift) · [HNRPairedSearch](../../Sources/HDXLVoiceProcessing/HNR/HNRPairedSearch.swift) · [PreparedHNR](../../Sources/HDXLVoiceProcessing/HNR/PreparedHNR.swift) · [PreparedHNRCorrelation](../../Sources/HDXLVoiceProcessing/HNR/PreparedHNRCorrelation.swift) · [PreparedHNRStream](../../Sources/HDXLVoiceProcessing/HNR/PreparedHNRStream.swift) · [PreparedIntervalHNR](../../Sources/HDXLVoiceProcessing/HNR/PreparedIntervalHNR.swift)

[HNRCorrelation tests](../../Tests/HDXLVoiceProcessingTests/HNRCorrelationTests.swift) · [HNRStreaming tests](../../Tests/HDXLVoiceProcessingTests/HNRStreamingTests.swift) · [HNRInterval tests](../../Tests/HDXLVoiceProcessingTests/HNRIntervalTests.swift)

### Pulses

Contour, search support and rolling pulse history belong to the current source. Own selected marks before advancing the stream.

[PreparedPulseStream](../../Sources/HDXLVoiceProcessing/Pulses/PreparedPulseStream.swift) · [PreparedPulseTracker](../../Sources/HDXLVoiceProcessing/Pulses/PreparedPulseTracker.swift) · [PulseF0Contour](../../Sources/HDXLVoiceProcessing/Pulses/PulseF0Contour.swift) · [PulseOutput](../../Sources/HDXLVoiceProcessing/Pulses/PulseOutput.swift) · [PulseSearchKernel](../../Sources/HDXLVoiceProcessing/Pulses/PulseSearchKernel.swift)

[PulseHistory tests](../../Tests/HDXLVoiceProcessingTests/PulseHistoryTests.swift) · [PulseStreaming tests](../../Tests/HDXLVoiceProcessingTests/PulseStreamingTests.swift)

### Jitter

Use the eligible period sequence and one rolling store per stream. Preserve excluded boundaries when taking snapshots.

[JitterKernel](../../Sources/HDXLVoiceProcessing/Jitter/JitterKernel.swift) · [JitterRollingStorage](../../Sources/HDXLVoiceProcessing/Jitter/JitterRollingStorage.swift) · [PreparedJitter](../../Sources/HDXLVoiceProcessing/Jitter/PreparedJitter.swift) · [PreparedPCMJitter](../../Sources/HDXLVoiceProcessing/Jitter/PreparedPCMJitter.swift)

[JitterPrepared tests](../../Tests/HDXLVoiceProcessingTests/JitterPreparedTests.swift) · [JitterRolling tests](../../Tests/HDXLVoiceProcessingTests/JitterRollingTests.swift)

### Shimmer

Read the source cycles while available. Retain amplitudes and rolling state only for the configured support.

[PreparedPCMShimmer](../../Sources/HDXLVoiceProcessing/Shimmer/PreparedPCMShimmer.swift) · [PreparedRollingShimmer](../../Sources/HDXLVoiceProcessing/Shimmer/PreparedRollingShimmer.swift) · [PreparedShimmer](../../Sources/HDXLVoiceProcessing/Shimmer/PreparedShimmer.swift) · [ShimmerKernel](../../Sources/HDXLVoiceProcessing/Shimmer/ShimmerKernel.swift)

[ShimmerPrepared tests](../../Tests/HDXLVoiceProcessingTests/ShimmerPreparedTests.swift) · [ShimmerRolling tests](../../Tests/HDXLVoiceProcessingTests/ShimmerRollingTests.swift)

### Formants

Keep Burg and root-fitting scratch local to the current worker and preserve the order and validity of returned candidates.

[FormantBenchmarkStages](../../Sources/HDXLVoiceProcessing/Formants/FormantBenchmarkStages.swift) · [FormantBurgFit](../../Sources/HDXLVoiceProcessing/Formants/FormantBurgFit.swift) · [PreparedBurgFormants](../../Sources/HDXLVoiceProcessing/Formants/PreparedBurgFormants.swift)

[BurgFormant tests](../../Tests/HDXLVoiceProcessingTests/BurgFormantTests.swift)

### Harmonics

Use source-aligned pitch and formants. Keep sinusoidal regression scratch private to the operation and propagate unavailable inputs.

[HarmonicRegression](../../Sources/HDXLVoiceProcessing/Harmonics/HarmonicRegression.swift) · [PreparedHarmonicDifference](../../Sources/HDXLVoiceProcessing/Harmonics/PreparedHarmonicDifference.swift) · [PreparedHarmonicFit](../../Sources/HDXLVoiceProcessing/Harmonics/PreparedHarmonicFit.swift)

[HarmonicDifference tests](../../Tests/HDXLVoiceProcessingTests/HarmonicDifferenceTests.swift)

### Masks

A cursor advances in source order. Keep detector histories with that cursor and separate aggregation from selection.

[EnergyEligibility](../../Sources/HDXLVoiceProcessing/Masks/EnergyEligibility.swift) · [LTSFActivityIntervals](../../Sources/HDXLVoiceProcessing/Masks/LTSFActivityIntervals.swift) · [LTSFStorage](../../Sources/HDXLVoiceProcessing/Masks/LTSFStorage.swift) · [PreparedLTSFDetector](../../Sources/HDXLVoiceProcessing/Masks/PreparedLTSFDetector.swift) · [PreparedMaskCursor](../../Sources/HDXLVoiceProcessing/Masks/PreparedMaskCursor.swift)

[MaskTimeline tests](../../Tests/HDXLVoiceProcessingTests/MaskTimelineTests.swift) · [LTSFStreaming tests](../../Tests/HDXLVoiceProcessingTests/LTSFStreamingTests.swift) · [EnergyEligibility tests](../../Tests/HDXLVoiceProcessingTests/EnergyEligibilityTests.swift)

### Scheduling

Borrow the source tile and intermediate frames only inside worker callbacks. Reconfiguration resets dependent stages together.

[PreparedAnalysisSchedule](../../Sources/HDXLVoiceProcessing/Scheduling/PreparedAnalysisSchedule.swift) · [PreparedMaskedAnalysisSchedule](../../Sources/HDXLVoiceProcessing/Scheduling/PreparedMaskedAnalysisSchedule.swift)

[AnalysisScheduleProcessing tests](../../Tests/HDXLVoiceProcessingTests/AnalysisScheduleProcessingTests.swift) · [AnalysisScheduleMask tests](../../Tests/HDXLVoiceProcessingTests/AnalysisScheduleMaskTests.swift)

### Sessions

Read or write bounded wire chunks. Persist typed records and owned bytes across calls. Preserve exact schema and source provenance.

[SessionArchiveWire](../../Sources/HDXLVoiceProcessing/Sessions/SessionArchiveWire.swift)

[SessionArchiveWire tests](../../Tests/HDXLVoiceProcessingTests/SessionArchiveWireTests.swift) · [SessionArchiveStreaming tests](../../Tests/HDXLVoiceProcessingTests/SessionArchiveStreamingTests.swift)

### Audio

The decoder and transfer worker own their conversion storage. Distinguish channel counts from frame counts. Copy retained analysis and close files on cancellation. See the two handoffs above.

[CalibrationMediaSnapshot](../../Sources/HDXLVoiceProcessingAudio/CalibrationMediaSnapshot.swift) · [PCMTransfer](../../Sources/HDXLVoiceProcessingAudio/PCMTransfer.swift) · [PCMTransferConfiguration](../../Sources/HDXLVoiceProcessingAudio/PCMTransferConfiguration.swift) · [PreparedAudioFileSchedule](../../Sources/HDXLVoiceProcessingAudio/PreparedAudioFileSchedule.swift) · [PreparedCaptureTap](../../Sources/HDXLVoiceProcessingAudio/PreparedCaptureTap.swift) · [PreparedPCMTransferSchedule](../../Sources/HDXLVoiceProcessingAudio/PreparedPCMTransferSchedule.swift) · [SessionArchiveFiles](../../Sources/HDXLVoiceProcessingAudio/SessionArchiveFiles.swift) · [SystemMacOSCaptureEngine](../../Sources/HDXLVoiceProcessingAudio/SystemMacOSCaptureEngine.swift)

[AudioFileSchedule tests](../../Tests/HDXLVoiceProcessingAudioTests/AudioFileScheduleTests.swift) · [PCMTransferSchedule tests](../../Tests/HDXLVoiceProcessingAudioTests/PCMTransferScheduleTests.swift) · [CalibrationFileAnalysis tests](../../Tests/HDXLVoiceProcessingAudioTests/CalibrationFileAnalysisTests.swift) · [SessionArchiveFile tests](../../Tests/HDXLVoiceProcessingAudioTests/SessionArchiveFileTests.swift) · [MacOSCapture tests](../../Tests/HDXLVoiceProcessingAudioTests/MacOSCaptureTests.swift)

### Visualization

Synthetic previews and frozen experiments borrow only while constructing owned projections. Stop superseded experiments and bound snapshots before publication.

[AcousticPlotFamilyFixtures](../../Sources/HDXLVoiceProcessingVisualization/AcousticPlotFamilyFixtures.swift) · [AcousticPlotFixtures](../../Sources/HDXLVoiceProcessingVisualization/AcousticPlotFixtures.swift) · [FrozenInspectionExperiment](../../Sources/HDXLVoiceProcessingVisualization/FrozenInspectionExperiment.swift) · [ReplayPreview](../../Sources/HDXLVoiceProcessingVisualization/ReplayPreview.swift)

[InspectionReplay tests](../../Tests/HDXLVoiceProcessingVisualizationTests/InspectionReplayTests.swift) · [ScheduledInspection tests](../../Tests/HDXLVoiceProcessingVisualizationTests/ScheduledInspectionTests.swift) · [VisualizationPreview tests](../../Tests/HDXLVoiceProcessingVisualizationTests/VisualizationPreviewTests.swift)

## Verification and remaining limits

Run the paired consumers and the [API checks](../Architecture/0005-public-api.md).
The Core client keeps one result from a prepared interval and requests no
curves. VoiceGuide requests the same CPPS frame with seven owned curves.
They must agree on profile and on dB within 1e−10 for this synthetic input.
This is a presentation check. It gives no absolute allocation or latency
bound. The interval processor still requires time-domain and smoothing
storage even if the caller keeps only a scalar.

Use [inspector measurements](../../Tools/Visualization/README.md)
to compare disabled, selected and sampled capture against direct processing.
Use [benchmark comparisons](../BenchmarkComparisons.md) for allocation
and timing under a fixed workload and build. Subscription histories, curves
and render work belong to opted-in consumers. Keep them off the input callback.

Review found no open ownership blocker in these supported call sequences.
The remaining physical capture, route and sustained-device checks are
[pending #74](https://github.com/plx/hdxl-voice-processing/issues/74).
Fuzzing, sanitizers and similar checks are prospectively useful and were
deliberately skipped for this work. A new unchecked conformance, a changed
callback lifetime or an unexplained retention regression needs review and
focused tests before release.
