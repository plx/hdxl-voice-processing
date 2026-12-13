# ``HDXLVoiceProcessing``

Analyze voice recordings from PCM and keep the evidence behind each result.

## Overview

Start with <doc:VoiceGuide> for a runnable example. The exercises follow
one synthetic signal from samples to a measurement and then explore
two optional products. Choose the audio product for files and native input.
Choose the visualization product for SwiftUI views and replay.

Keep source timing, settings and applicability with every observation.
The same number can mean different things after a change in task, gain,
selection or algorithm. Acoustic data alone cannot establish vocal health,
effort or attractiveness.

## Topics

### Learn by doing

- <doc:VoiceGuide>
- <doc:ReadingMeasurements>

### Measurement catalog

- <doc:SamplesAndLevels>
- <doc:FrequencyAndProminence>
- <doc:PeriodicityAndCycles>
- <doc:ResonancesAndHarmonics>

### Read a result

- ``MeasurementResult``
- ``MeasurementOutcome``
- ``MeasurementKind``
- ``MeasurementUnit``
- ``ProfileIdentity``
- ``AnalysisTiming``
- ``SourceInterval``
- ``StreamEpoch``

### Measure prominence

- ``CPPSProfile``
- ``CPPSConfiguration``
- ``PreparedIntervalCPPS``
- ``PreparedPreviewCPPS``
- ``CPPSFrameResult``
- ``CPPSCompletion``

### Process several measures and preserve gaps

- ``AnalysisScheduleProfile``
- ``PreparedAnalysisSchedule``
- ``ScheduledFrame``
- ``PreparedAnalysisMask``
- ``BoundedResultPublisher``

### Work with personal data

- ``CalibrationTake``
- ``PersonalTargetEvaluation``
- ``ActivatedPersonalTarget``
- ``PersonalTargetFeedback``
- ``PersonalTargetFeedbackSnapshot``
- ``SessionArchiveHeader``
