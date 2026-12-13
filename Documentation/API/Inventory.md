# Public API inventory

The ordinary clients see 5,798 entries on macOS and 5,779 on iOS, with 5,808 distinct entries across the two platforms. Counts include members, cases, requirements and extension nodes. The tables group declarations by source file. An outer name marked ‘members’ has its type declaration elsewhere. Synthesized entries without a location inherit their owner’s file.

See [the API decision](../Architecture/0005-public-api.md) for stability, limitations and commands. The file links point to the implementation. The machine inventory also includes signatures, conformances, generic constraints and the platform set for each entry.

Full inventory SHA-256 `c5b2de88d0f98641b75b8cf1303ae27a1f71749805720cbdf089a8bcb01900ce`

## HDXLVoiceProcessing

macOS exports 4,558 entries and iOS exports 4,558.

Declaration file | Outer names | macOS | iOS
--- | --- | ---: | ---:
[CPP/CPPConfiguration.swift](../../Sources/HDXLVoiceProcessing/CPP/CPPConfiguration.swift) | `CPPConfiguration`, `CPPError`, `CPPFitMethod`, `CPPLayout`, `CPPPeakInterpolation`, `CPPProfile` | 55 | 55
[CPP/CPPOutput.swift](../../Sources/HDXLVoiceProcessing/CPP/CPPOutput.swift) | `BorrowedCPPOutput`, `CPPFrameResult`, `CPPIntermediate`, `CPPObservation` | 31 | 31
[CPP/PreparedCPP.swift](../../Sources/HDXLVoiceProcessing/CPP/PreparedCPP.swift) | `PreparedCPP` | 9 | 9
[CPPS/CPPSConfiguration.swift](../../Sources/HDXLVoiceProcessing/CPPS/CPPSConfiguration.swift) | `CPPSConfiguration`, `CPPSEdgePolicy`, `CPPSError`, `CPPSLayout`, `CPPSProfile`, `CPPSSmoothingDefinition` | 43 | 43
[CPPS/CPPSOutput.swift](../../Sources/HDXLVoiceProcessing/CPPS/CPPSOutput.swift) | `BorrowedCPPSOutput`, `CPPSCompletion`, `CPPSFrameResult`, `CPPSIntermediate` | 34 | 34
[CPPS/CPPSRegionReport.swift](../../Sources/HDXLVoiceProcessing/CPPS/CPPSRegionReport.swift) | `CPPSRegionReport` | 13 | 13
[CPPS/CPPSStatisticProfile.swift](../../Sources/HDXLVoiceProcessing/CPPS/CPPSStatisticProfile.swift) | `CPPSAggregation`, `CPPSPopulation`, `CPPSStatisticProfile` | 23 | 23
[CPPS/PreparedCPPS.swift](../../Sources/HDXLVoiceProcessing/CPPS/PreparedCPPS.swift) | `PreparedCPPS` | 15 | 15
[CPPS/PreparedIntervalCPPS.swift](../../Sources/HDXLVoiceProcessing/CPPS/PreparedIntervalCPPS.swift) | `PreparedIntervalCPPS` | 12 | 12
[CPPS/PreparedPreviewCPPS.swift](../../Sources/HDXLVoiceProcessing/CPPS/PreparedPreviewCPPS.swift) | `PreparedPreviewCPPS` | 12 | 12
[CPPS/PreparedRollingCPPS.swift](../../Sources/HDXLVoiceProcessing/CPPS/PreparedRollingCPPS.swift) | `CPPSRollingResult`, `PreparedRollingCPPS` | 24 | 24
[Calibration/CalibrationAnalysis.swift](../../Sources/HDXLVoiceProcessing/Calibration/CalibrationAnalysis.swift) | `CalibrationAnalysisKey`, `CalibrationAnalysisRecord`, `CalibrationCoverage`, `CalibrationDecoderProvenance`, `CalibrationMetricSummary` | 56 | 56
[Calibration/CalibrationAssessment.swift](../../Sources/HDXLVoiceProcessing/Calibration/CalibrationAssessment.swift) | `CalibrationAssessmentFinding`, `CalibrationAssessmentPolicy`, `CalibrationConditionField`, `CalibrationTakeAssessment` | 34 | 34
[Calibration/CalibrationContracts.swift](../../Sources/HDXLVoiceProcessing/Calibration/CalibrationContracts.swift) | `CalibrationDigest`, `CalibrationError`, `CalibrationExclusion`, `CalibrationExclusionKind`, `CalibrationLabelExposure`, `CalibrationListeningLabel`, `CalibrationListeningPreference`, `CalibrationMediaReference`, `CalibrationProductionInstruction`, `CalibrationRecordLimits`, `CalibrationRecordingConditions`, `CalibrationTask`, `CalibrationTaskCategory` | 90 | 90
[Calibration/CalibrationDataset.swift](../../Sources/HDXLVoiceProcessing/Calibration/CalibrationDataset.swift) | `CalibrationDataset`, `CalibrationSession`, `CalibrationTake` | 39 | 39
[Calibration/CalibrationLabeling.swift](../../Sources/HDXLVoiceProcessing/Calibration/CalibrationLabeling.swift) | `CalibrationLabelingSession`, `CalibrationReplayItem`, `CalibrationReplayMedia`, `CalibrationReplayToken` | 19 | 19
[Calibration/CalibrationSplit.swift](../../Sources/HDXLVoiceProcessing/Calibration/CalibrationSplit.swift) | `CalibrationAssignedTake`, `CalibrationDatasetPartition`, `CalibrationSplitAssignment`, `CalibrationSplitPlan`, `CalibrationSplitRole` | 33 | 33
[Cepstrum/BoundedCepstrogram.swift](../../Sources/HDXLVoiceProcessing/Cepstrum/BoundedCepstrogram.swift) | `BorrowedCepstrogramColumn`, `BoundedCepstrogram`, `CepstrogramSlice`, `PowerCepstrogramExporter`, `PowerCepstrumFrame` | 40 | 40
[Cepstrum/CepstralFrame.swift](../../Sources/HDXLVoiceProcessing/Cepstrum/CepstralFrame.swift) | `BorrowedCepstralStage`, `BorrowedPowerCepstrum`, `CepstralFrameContext`, `CepstralStage`, `CepstralStageSnapshot` | 41 | 41
[Cepstrum/IntervalCepstrogramLayout.swift](../../Sources/HDXLVoiceProcessing/Cepstrum/IntervalCepstrogramLayout.swift) | `CepstrogramCompletion`, `IntervalCepstrogramLayout` | 16 | 16
[Cepstrum/PowerCepstrumConfiguration.swift](../../Sources/HDXLVoiceProcessing/Cepstrum/PowerCepstrumConfiguration.swift) | `CepstrogramConfiguration`, `CepstrumError`, `PowerCepstrumConfiguration`, `PowerCepstrumDefinition` | 43 | 43
[Cepstrum/PreparedIntervalCepstrogram.swift](../../Sources/HDXLVoiceProcessing/Cepstrum/PreparedIntervalCepstrogram.swift) | `PreparedIntervalCepstrogram` | 12 | 12
[Cepstrum/PreparedPowerCepstrum.swift](../../Sources/HDXLVoiceProcessing/Cepstrum/PreparedPowerCepstrum.swift) | `PreparedPowerCepstrum` | 6 | 6
[Cepstrum/PreparedPreviewCepstrogram.swift](../../Sources/HDXLVoiceProcessing/Cepstrum/PreparedPreviewCepstrogram.swift) | `CepstrogramProcessReport`, `PreparedPreviewCepstrogram` | 17 | 17
[Conditioning/ConditioningConfiguration.swift](../../Sources/HDXLVoiceProcessing/Conditioning/ConditioningConfiguration.swift) | `ConditioningConfiguration`, `ConditioningError`, `ConditioningGainPolicy`, `ConditioningMethod`, `ResamplingRatio` | 42 | 42
[Conditioning/IntervalConditioningLayout.swift](../../Sources/HDXLVoiceProcessing/Conditioning/IntervalConditioningLayout.swift) | `ConditionedInterval`, `IntervalConditioningLayout` | 20 | 20
[Conditioning/PreparedIntervalConditioner.swift](../../Sources/HDXLVoiceProcessing/Conditioning/PreparedIntervalConditioner.swift) | `PreparedIntervalConditioner` | 12 | 12
[Conditioning/PreparedPreviewConditioner.swift](../../Sources/HDXLVoiceProcessing/Conditioning/PreparedPreviewConditioner.swift) | `PreparedPreviewConditioner` | 13 | 13
[Conditioning/PreviewConditioningLayout.swift](../../Sources/HDXLVoiceProcessing/Conditioning/PreviewConditioningLayout.swift) | `PreviewConditionedBlock`, `PreviewConditioningCompletion`, `PreviewConditioningLayout`, `PreviewConditioningProcessReport` | 34 | 34
[Contracts/AnalysisProfile.swift](../../Sources/HDXLVoiceProcessing/Contracts/AnalysisProfile.swift) | `AnalysisProfile`, `PCMChannelSelection`, `ProfileSetting` | 31 | 31
[Contracts/ContractCoding.swift](../../Sources/HDXLVoiceProcessing/Contracts/ContractCoding.swift) | `ContractError` | 14 | 14
[Contracts/MeasurementIdentity.swift](../../Sources/HDXLVoiceProcessing/Contracts/MeasurementIdentity.swift) | `MeasurementDescriptor`, `MeasurementKind`, `MeasurementUnit`, `ProfileIdentity`, `VersionedIdentifier` | 74 | 74
[Contracts/MeasurementResult.swift](../../Sources/HDXLVoiceProcessing/Contracts/MeasurementResult.swift) | `IntermediateSnapshot`, `MeasurementOutcome`, `MeasurementResult`, `MeasurementWarning`, `ScalarEstimate`, `UnavailabilityReason` | 54 | 54
[Contracts/ProcessorContract.swift](../../Sources/HDXLVoiceProcessing/Contracts/ProcessorContract.swift) | `IntermediateOutputPolicy`, `PCMProcessor`, `PartialWindowPolicy`, `ResetReason` | 26 | 26
[Contracts/SourceDiscontinuity.swift](../../Sources/HDXLVoiceProcessing/Contracts/SourceDiscontinuity.swift) | `SourceDiscontinuity` | 7 | 7
[Contracts/SourceTiming.swift](../../Sources/HDXLVoiceProcessing/Contracts/SourceTiming.swift) | `AnalysisTiming`, `SourceInterval`, `StreamEpoch` | 30 | 30
[Delivery/BoundedResultPublisher.swift](../../Sources/HDXLVoiceProcessing/Delivery/BoundedResultPublisher.swift) | `BoundedResultPublisher`, `ResultSubscription` | 14 | 14
[Delivery/ResultDelivery.swift](../../Sources/HDXLVoiceProcessing/Delivery/ResultDelivery.swift) | `ResultDelivery`, `ResultDeliveryError`, `ResultDeliveryPolicy`, `ResultDeliveryStatistics`, `ResultDeliveryTermination`, `ResultPublicationReport` | 38 | 38
[Diagnostics/RuntimeDiagnostics.swift](../../Sources/HDXLVoiceProcessing/Diagnostics/RuntimeDiagnostics.swift) | `ResultRenderingDiagnostics`, `RuntimeDiagnosticMode`, `RuntimeLatencySummary` | 20 | 20
[Formants/BurgFormantFrame.swift](../../Sources/HDXLVoiceProcessing/Formants/BurgFormantFrame.swift) | `BurgFormantCandidate`, `BurgFormantDiagnostics`, `BurgFormantFrame`, `BurgFormantMeasurement`, `FormantCaution`, `FormantFitFailure`, `FormantPitchEvidence`, `FormantRejection` | 73 | 73
[Formants/BurgFormantProfile.swift](../../Sources/HDXLVoiceProcessing/Formants/BurgFormantProfile.swift) | `BurgFormantProfile` | 22 | 22
[Formants/PreparedBurgFormants.swift](../../Sources/HDXLVoiceProcessing/Formants/PreparedBurgFormants.swift) | `PreparedBurgFormants` | 8 | 8
[Fourier/FourierConfiguration.swift](../../Sources/HDXLVoiceProcessing/Fourier/FourierConfiguration.swift) | `FourierApplication`, `FourierBin`, `FourierConfiguration`, `FourierError` | 29 | 29
[Fourier/PreparedFourierTransform.swift](../../Sources/HDXLVoiceProcessing/Fourier/PreparedFourierTransform.swift) | `PreparedFourierTransform` | 9 | 9
[Fourier/PreparedSpectrum.swift](../../Sources/HDXLVoiceProcessing/Fourier/PreparedSpectrum.swift) | `PreparedSpectrum`, `SpectrumConfiguration` | 18 | 18
[Framing/FramingConfiguration.swift](../../Sources/HDXLVoiceProcessing/Framing/FramingConfiguration.swift) | `FramingCompletion`, `FramingConfiguration`, `FramingEndDisposition`, `FramingProcessReport`, `PCMFrameSupport` | 35 | 35
[Framing/PCMFramer.swift](../../Sources/HDXLVoiceProcessing/Framing/PCMFramer.swift) | `PCMFramer` | 13 | 13
[Framing/SampleCountQuantization.swift](../../Sources/HDXLVoiceProcessing/Framing/SampleCountQuantization.swift) | `SampleCountQuantization`, `SampleCountRounding` | 15 | 15
[Framing/WindowDefinition.swift](../../Sources/HDXLVoiceProcessing/Framing/WindowDefinition.swift) | `FramingError`, `PreparedWindow`, `WindowApplication`, `WindowDefinition`, `WindowSpecification` | 43 | 43
[HNR/HNRConfiguration.swift](../../Sources/HDXLVoiceProcessing/HNR/HNRConfiguration.swift) | `HNRConfiguration`, `HNRError`, `HNRFrameLayout`, `HNRIntervalLayout`, `HNRMethod`, `HNRNormalizationDefinition` | 72 | 72
[HNR/HNRFrameOutput.swift](../../Sources/HDXLVoiceProcessing/HNR/HNRFrameOutput.swift) | `BorrowedHNROutput`, `HNRExecutionStatistics`, `HNRFrameResult`, `HNRNormalization`, `HNRPeakCandidate`, `HNRPeakDisposition` | 61 | 61
[HNR/HNRFrameSelection.swift](../../Sources/HDXLVoiceProcessing/HNR/HNRFrameSelection.swift) | `HNRFrameSelection` | 10 | 10
[HNR/HNRNumerics.swift](../../Sources/HDXLVoiceProcessing/HNR/HNRNumerics.swift) | `HNRDecibelStatus`, `HNRPeriodicityEstimate` | 15 | 15
[HNR/HNRRegionReport.swift](../../Sources/HDXLVoiceProcessing/HNR/HNRRegionReport.swift) | `HNRRegionReport` | 27 | 27
[HNR/HNRStatisticProfile.swift](../../Sources/HDXLVoiceProcessing/HNR/HNRStatisticProfile.swift) | `HNRPopulation`, `HNRStatisticProfile` | 18 | 18
[HNR/PreparedHNR.swift](../../Sources/HDXLVoiceProcessing/HNR/PreparedHNR.swift) | `PreparedHNR` | 6 | 6
[HNR/PreparedHNRStream.swift](../../Sources/HDXLVoiceProcessing/HNR/PreparedHNRStream.swift) | `BorrowedHNRStreamingOutput`, `HNRCausalHop`, `HNRStreamingCompletion`, `PreparedHNRStream` | 30 | 30
[HNR/PreparedIntervalHNR.swift](../../Sources/HDXLVoiceProcessing/HNR/PreparedIntervalHNR.swift) | `BorrowedHNRAnalysisOutput`, `HNRAnalysisResult`, `HNRCompletion`, `HNRUnavailableFrame`, `PreparedIntervalHNR` | 50 | 50
[Harmonics/HarmonicCorrection.swift](../../Sources/HDXLVoiceProcessing/Harmonics/HarmonicCorrection.swift) | `PreparedHarmonicDifference` (members) | 1 | 1
[Harmonics/HarmonicFrames.swift](../../Sources/HDXLVoiceProcessing/Harmonics/HarmonicFrames.swift) | `CorrectedHarmonicFrame`, `HarmonicAmplitude`, `HarmonicFailure`, `HarmonicFormantContribution`, `HarmonicPitchObservation`, `RawHarmonicFrame` | 73 | 73
[Harmonics/HarmonicPitchRecipe.swift](../../Sources/HDXLVoiceProcessing/Harmonics/HarmonicPitchRecipe.swift) | `HarmonicPitchRecipe` | 7 | 7
[Harmonics/HarmonicProfiles.swift](../../Sources/HDXLVoiceProcessing/Harmonics/HarmonicProfiles.swift) | `HarmonicCorrectionProfile`, `HarmonicFitProfile` | 21 | 21
[Harmonics/PreparedHarmonicDifference.swift](../../Sources/HDXLVoiceProcessing/Harmonics/PreparedHarmonicDifference.swift) | `PreparedHarmonicDifference` | 8 | 8
[Harmonics/PreparedHarmonicFit.swift](../../Sources/HDXLVoiceProcessing/Harmonics/PreparedHarmonicFit.swift) | `PreparedHarmonicFit` | 5 | 5
[Jitter/JitterConfiguration.swift](../../Sources/HDXLVoiceProcessing/Jitter/JitterConfiguration.swift) | `JitterApplicability`, `JitterConfiguration`, `JitterError`, `JitterVariant` | 43 | 43
[Jitter/JitterOutput.swift](../../Sources/HDXLVoiceProcessing/Jitter/JitterOutput.swift) | `JitterAnalysisResult`, `JitterCoverage`, `JitterEstimate`, `JitterEstimateStatus`, `JitterExecutionStatistics`, `JitterRejectionCounts` | 64 | 64
[Jitter/JitterPeriodInput.swift](../../Sources/HDXLVoiceProcessing/Jitter/JitterPeriodInput.swift) | `JitterInputKind`, `JitterInputProvenance`, `JitterPeriodInput`, `JitterPeriodRejections`, `JitterQueryRange` | 38 | 38
[Jitter/PreparedJitter.swift](../../Sources/HDXLVoiceProcessing/Jitter/PreparedJitter.swift) | `PreparedJitter` | 9 | 9
[Jitter/PreparedPCMJitter.swift](../../Sources/HDXLVoiceProcessing/Jitter/PreparedPCMJitter.swift) | `BorrowedPCMJitterOutput`, `PreparedPCMJitter` | 15 | 15
[Jitter/PreparedRollingJitter.swift](../../Sources/HDXLVoiceProcessing/Jitter/PreparedRollingJitter.swift) | `JitterRollingExecutionStatistics`, `PreparedRollingJitter` | 20 | 20
[Levels/KWeighting.swift](../../Sources/HDXLVoiceProcessing/Levels/KWeighting.swift) | `KWeightingCoefficients`, `KWeightingResponse`, `LevelBiquadCoefficients` | 21 | 21
[Levels/LevelConfiguration.swift](../../Sources/HDXLVoiceProcessing/Levels/LevelConfiguration.swift) | `LevelAccumulation`, `LevelAveraging`, `LevelChannelPolicy`, `LevelConfiguration`, `LevelFilterPhasePolicy`, `LevelPCMReference`, `LevelWeighting` | 44 | 44
[Levels/LevelEnergy.swift](../../Sources/HDXLVoiceProcessing/Levels/LevelEnergy.swift) | `DigitalLevel`, `DigitalLevelStatus`, `LevelEnergy` | 26 | 26
[Levels/LevelInputDiagnostics.swift](../../Sources/HDXLVoiceProcessing/Levels/LevelInputDiagnostics.swift) | `LevelError`, `LevelInputDiagnostics`, `LevelInputStatus` | 32 | 32
[Levels/LevelWindowResult.swift](../../Sources/HDXLVoiceProcessing/Levels/LevelWindowResult.swift) | `LevelEnergyOutcome`, `LevelWindowResult` | 33 | 33
[Levels/PreparedLevelAnalyzer.swift](../../Sources/HDXLVoiceProcessing/Levels/PreparedLevelAnalyzer.swift) | `LevelCompletion`, `LevelEndDisposition`, `LevelExecutionStatistics`, `LevelProcessReport`, `PreparedLevelAnalyzer` | 34 | 34
[Masks/EnergyEligibility.swift](../../Sources/HDXLVoiceProcessing/Masks/EnergyEligibility.swift) | `EnergyEligibilityCompletion`, `EnergyEligibilityConfiguration`, `EnergyEligibilityFrame`, `PreparedEnergyEligibility` | 42 | 42
[Masks/LTSFActivityIntervals.swift](../../Sources/HDXLVoiceProcessing/Masks/LTSFActivityIntervals.swift) | `SpeechActivityInterval` | 4 | 4
[Masks/LTSFConfiguration.swift](../../Sources/HDXLVoiceProcessing/Masks/LTSFConfiguration.swift) | `LTSFConfiguration`, `LTSFIntervalLayout`, `LTSFSpectralGeometry` | 48 | 48
[Masks/MaskContracts.swift](../../Sources/HDXLVoiceProcessing/Masks/MaskContracts.swift) | `MaskError`, `MaskObservation`, `MaskPlan`, `MaskProvenance`, `MaskSelectionPolicy`, `MaskSelectionVote`, `MaskSourceCombination`, `MaskSourceKind`, `MaskTag` | 73 | 73
[Masks/MaskTimeline.swift](../../Sources/HDXLVoiceProcessing/Masks/MaskTimeline.swift) | `MaskCoverage`, `MaskExclusionReason`, `MaskSegment`, `MaskTagCoverage`, `MaskTimeline` | 44 | 44
[Masks/PreparedLTSFDetector.swift](../../Sources/HDXLVoiceProcessing/Masks/PreparedLTSFDetector.swift) | `BorrowedLTSFOutput`, `BorrowedLTSFSpectrum`, `LTSFAppendReport`, `LTSFCompletion`, `PreparedLTSFDetector` | 42 | 42
[Masks/PreparedMaskCursor.swift](../../Sources/HDXLVoiceProcessing/Masks/PreparedMaskCursor.swift) | `MaskAnalysisScope`, `MaskProcessReport`, `MaskRegionContext`, `PreparedMaskCursor` | 25 | 25
[PCMFormat.swift](../../Sources/HDXLVoiceProcessing/PCMFormat.swift) | `AnalysisPrecision`, `PCMEncoding`, `PCMFormat`, `PCMLayout` | 22 | 22
[PersonalTargets/PersonalTargetEvaluation.swift](../../Sources/HDXLVoiceProcessing/PersonalTargets/PersonalTargetEvaluation.swift) | `PersonalTargetFitter` (members) | 1 | 1
[PersonalTargets/PersonalTargetFeedback.swift](../../Sources/HDXLVoiceProcessing/PersonalTargets/PersonalTargetFeedback.swift) | `PersonalTargetFeedback` | 15 | 15
[PersonalTargets/PersonalTargetFeedbackContracts.swift](../../Sources/HDXLVoiceProcessing/PersonalTargets/PersonalTargetFeedbackContracts.swift) | `PersonalTargetFeedbackConfiguration`, `PersonalTargetFeedbackCoverage`, `PersonalTargetFeedbackError`, `PersonalTargetFeedbackFeature`, `PersonalTargetFeedbackInputDisposition`, `PersonalTargetFeedbackInterval`, `PersonalTargetFeedbackProgress`, `PersonalTargetFeedbackProximity`, `PersonalTargetFeedbackReason`, `PersonalTargetFeedbackReset`, `PersonalTargetFeedbackSnapshot`, `PersonalTargetFeedbackState`, `PersonalTargetFeedbackStatistics` | 149 | 149
[PersonalTargets/PersonalTargetFeedbackEvidence.swift](../../Sources/HDXLVoiceProcessing/PersonalTargets/PersonalTargetFeedbackEvidence.swift) | `PersonalTargetFeedbackEvidence` | 4 | 4
[PersonalTargets/PersonalTargetFitting.swift](../../Sources/HDXLVoiceProcessing/PersonalTargets/PersonalTargetFitting.swift) | `PersonalTargetFitter` | 3 | 3
[PersonalTargets/PersonalTargetModel.swift](../../Sources/HDXLVoiceProcessing/PersonalTargets/PersonalTargetModel.swift) | `ActivatedPersonalTarget`, `PersonalTargetCandidate`, `PersonalTargetContextRule`, `PersonalTargetRule`, `PersonalTargetScope` | 43 | 43
[PersonalTargets/PersonalTargetObservation.swift](../../Sources/HDXLVoiceProcessing/PersonalTargets/PersonalTargetObservation.swift) | `PersonalTargetClass`, `PersonalTargetGroupSummary`, `PersonalTargetObservation`, `PersonalTargetTakeReport`, `PersonalTargetValues` | 41 | 41
[PersonalTargets/PersonalTargetPolicy.swift](../../Sources/HDXLVoiceProcessing/PersonalTargets/PersonalTargetPolicy.swift) | `PersonalTargetContextMetric`, `PersonalTargetDirection`, `PersonalTargetError`, `PersonalTargetPolicy`, `PersonalTargetReason`, `PersonalTargetStatistic` | 81 | 81
[PersonalTargets/PersonalTargetReports.swift](../../Sources/HDXLVoiceProcessing/PersonalTargets/PersonalTargetReports.swift) | `PersonalTargetClassificationReport`, `PersonalTargetContextReport`, `PersonalTargetEvaluation`, `PersonalTargetFit`, `PersonalTargetGroupResult`, `PersonalTargetPartitionReport`, `PersonalTargetPrediction`, `PersonalTargetSessionReport` | 70 | 70
[PersonalTargets/PersonalTargetStatistics.swift](../../Sources/HDXLVoiceProcessing/PersonalTargets/PersonalTargetStatistics.swift) | `PersonalTargetConditionalInterval`, `PersonalTargetDistribution`, `PersonalTargetInterval` | 17 | 17
[PersonalTargets/PersonalTargetValidation.swift](../../Sources/HDXLVoiceProcessing/PersonalTargets/PersonalTargetValidation.swift) | `PersonalTargetMetricValidation`, `PersonalTargetValidationEvidence` | 19 | 19
[Pulses/PreparedPulseStream.swift](../../Sources/HDXLVoiceProcessing/Pulses/PreparedPulseStream.swift) | `PreparedPulseStream`, `PulseStreamState` | 21 | 21
[Pulses/PreparedPulseTracker.swift](../../Sources/HDXLVoiceProcessing/Pulses/PreparedPulseTracker.swift) | `PreparedPulseTracker` | 10 | 10
[Pulses/PulseConfiguration.swift](../../Sources/HDXLVoiceProcessing/Pulses/PulseConfiguration.swift) | `PulseConfiguration`, `PulseError`, `PulseSupportDefinition` | 42 | 42
[Pulses/PulseF0Contour.swift](../../Sources/HDXLVoiceProcessing/Pulses/PulseF0Contour.swift) | `PulseF0Contour`, `PulseF0Observation`, `PulseF0Unavailability` | 24 | 24
[Pulses/PulseOutput.swift](../../Sources/HDXLVoiceProcessing/Pulses/PulseOutput.swift) | `BorrowedPulseOutput`, `PulseAnalysisResult`, `PulseCycleAmplitude`, `PulseExecutionStatistics`, `PulseLandmark`, `PulsePeriod`, `PulsePeriodPair`, `PulseRejections`, `PulseSnapshot`, `PulseTrackingAttempt`, `PulseTrackingDirection` | 118 | 118
[Replay/ReplayAnalysis.swift](../../Sources/HDXLVoiceProcessing/Replay/ReplayAnalysis.swift) | `ReplayAnalysis`, `ReplayArchiveReceipt`, `ReplayEnvelope`, `ReplayRecipe`, `ReplayRecording`, `ReplayRequest` | 35 | 35
[Replay/ReplayPlayback.swift](../../Sources/HDXLVoiceProcessing/Replay/ReplayPlayback.swift) | `ReplayCommand`, `ReplayPhase`, `ReplayPlayback`, `ReplayRate`, `ReplayRenderClock` | 32 | 32
[Replay/ReplayTimeline.swift](../../Sources/HDXLVoiceProcessing/Replay/ReplayTimeline.swift) | `ReplayAlignment`, `ReplayClip`, `ReplayError`, `ReplayLink` | 37 | 37
[SWIPEPrime/PreparedSWIPEPrime.swift](../../Sources/HDXLVoiceProcessing/SWIPEPrime/PreparedSWIPEPrime.swift) | `PreparedSWIPEPrime` | 7 | 7
[SWIPEPrime/PreparedSWIPEPrimeAnalyzer.swift](../../Sources/HDXLVoiceProcessing/SWIPEPrime/PreparedSWIPEPrimeAnalyzer.swift) | `PreparedSWIPEPrimeAnalyzer` | 15 | 15
[SWIPEPrime/SWIPEPrimeConfiguration.swift](../../Sources/HDXLVoiceProcessing/SWIPEPrime/SWIPEPrimeConfiguration.swift) | `SWIPEPrimeConfiguration`, `SWIPEPrimeError`, `SWIPEPrimeLayout`, `SWIPEPrimeWindowMixture` | 52 | 52
[SWIPEPrime/SWIPEPrimeOutput.swift](../../Sources/HDXLVoiceProcessing/SWIPEPrime/SWIPEPrimeOutput.swift) | `BorrowedSWIPEPrimeOutput`, `BorrowedSWIPEPrimeWindow`, `SWIPEPrimeCandidate`, `SWIPEPrimeCompletion`, `SWIPEPrimeExecutionStatistics`, `SWIPEPrimeFrameResult`, `SWIPEPrimeIntermediateSnapshot`, `SWIPEPrimeKernelSnapshot`, `SWIPEPrimeObservation`, `SWIPEPrimeVoicingStatus`, `SWIPEPrimeWindowSnapshot` | 72 | 72
[Scheduling/AnalysisScheduleCoverage.swift](../../Sources/HDXLVoiceProcessing/Scheduling/AnalysisScheduleCoverage.swift) | `AnalysisCoverageCounts`, `AnalysisMaskProvenance`, `PreparedAnalysisMask` | 22 | 22
[Scheduling/AnalysisScheduleOrigin.swift](../../Sources/HDXLVoiceProcessing/Scheduling/AnalysisScheduleOrigin.swift) | `AnalysisScheduleOrigin` | 13 | 13
[Scheduling/AnalysisScheduleOutput.swift](../../Sources/HDXLVoiceProcessing/Scheduling/AnalysisScheduleOutput.swift) | `AnalysisScheduleCompletion`, `AnalysisScheduleProcessReport`, `AnalysisScheduleReset`, `BorrowedScheduledInspection`, `ScheduledFrame`, `ScheduledFrameValue`, `ScheduledMeasurementExport`, `ScheduledMetric` | 77 | 77
[Scheduling/AnalysisScheduleProfile.swift](../../Sources/HDXLVoiceProcessing/Scheduling/AnalysisScheduleProfile.swift) | `AnalysisScheduleChannelConversion`, `AnalysisScheduleError`, `AnalysisScheduleHistory`, `AnalysisScheduleMode`, `AnalysisSchedulePlacement`, `AnalysisScheduleProfile`, `AnalysisScheduleRequirements`, `AnalysisScheduleResetSemantics`, `ScheduledAlgorithm` | 70 | 70
[Scheduling/PreparedAnalysisSchedule.swift](../../Sources/HDXLVoiceProcessing/Scheduling/PreparedAnalysisSchedule.swift) | `PreparedAnalysisSchedule` | 21 | 21
[Scheduling/PreparedMaskedAnalysisSchedule.swift](../../Sources/HDXLVoiceProcessing/Scheduling/PreparedMaskedAnalysisSchedule.swift) | `MaskedScheduleCompletion`, `MaskedScheduleOutcome`, `PreparedMaskedAnalysisSchedule` | 32 | 32
[Sessions/SessionArchiveBoundary.swift](../../Sources/HDXLVoiceProcessing/Sessions/SessionArchiveBoundary.swift) | `SessionArchiveGap`, `SessionArchiveSeal` | 23 | 23
[Sessions/SessionArchiveCalibration.swift](../../Sources/HDXLVoiceProcessing/Sessions/SessionArchiveCalibration.swift) | `SessionArchiveCalibrationAnalysis`, `SessionArchiveCalibrationSplit`, `SessionArchiveTarget` (members), `SessionArchiveTargetCompatibility` | 18 | 18
[Sessions/SessionArchiveContracts.swift](../../Sources/HDXLVoiceProcessing/Sessions/SessionArchiveContracts.swift) | `SessionAcquisitionMetadata`, `SessionArchiveAudioPolicy`, `SessionArchiveCompletion`, `SessionArchiveError`, `SessionArchiveHeader`, `SessionArchiveLimits`, `SessionArchiveRecovery` | 65 | 65
[Sessions/SessionArchiveMedia.swift](../../Sources/HDXLVoiceProcessing/Sessions/SessionArchiveMedia.swift) | `SessionArchiveMediaAccess`, `SessionArchiveMediaChunk`, `SessionArchiveMediaInclusion`, `SessionArchiveMediaMapping`, `SessionArchiveMediaReference` | 27 | 27
[Sessions/SessionArchiveProfile.swift](../../Sources/HDXLVoiceProcessing/Sessions/SessionArchiveProfile.swift) | `SessionArchiveProfile` | 19 | 19
[Sessions/SessionArchiveReplayPlan.swift](../../Sources/HDXLVoiceProcessing/Sessions/SessionArchiveReplayPlan.swift) | `SessionArchiveReplayPlan` | 9 | 9
[Sessions/SessionArchiveStreaming.swift](../../Sources/HDXLVoiceProcessing/Sessions/SessionArchiveStreaming.swift) | `SessionArchiveEvent`, `SessionArchiveIOStatistics`, `SessionArchiveReader`, `SessionArchiveWriter` | 70 | 70
[Sessions/SessionArchiveTargetDocument.swift](../../Sources/HDXLVoiceProcessing/Sessions/SessionArchiveTargetDocument.swift) | `SessionArchiveTarget` | 12 | 12
[Sessions/SessionArchiveTimeline.swift](../../Sources/HDXLVoiceProcessing/Sessions/SessionArchiveTimeline.swift) | `SessionArchiveClock`, `SessionArchiveCoverage`, `SessionArchiveMask`, `SessionArchiveMeasurement`, `SessionArchiveScheduledMetadata`, `SessionArchiveSeries`, `SessionArchiveSource`, `SessionArchiveTimestamp` | 59 | 59
[Sessions/SessionArchiveValidationClaim.swift](../../Sources/HDXLVoiceProcessing/Sessions/SessionArchiveValidationClaim.swift) | `SessionArchiveValidationClaim` | 9 | 9
[Shimmer/PreparedPCMShimmer.swift](../../Sources/HDXLVoiceProcessing/Shimmer/PreparedPCMShimmer.swift) | `BorrowedPCMShimmerOutput`, `PreparedPCMShimmer` | 15 | 15
[Shimmer/PreparedRollingShimmer.swift](../../Sources/HDXLVoiceProcessing/Shimmer/PreparedRollingShimmer.swift) | `PreparedRollingShimmer`, `ShimmerRollingExecutionStatistics` | 19 | 19
[Shimmer/PreparedShimmer.swift](../../Sources/HDXLVoiceProcessing/Shimmer/PreparedShimmer.swift) | `PreparedShimmer` | 9 | 9
[Shimmer/ShimmerAmplitudeInput.swift](../../Sources/HDXLVoiceProcessing/Shimmer/ShimmerAmplitudeInput.swift) | `ShimmerAmplitudeInput`, `ShimmerAmplitudeRejections`, `ShimmerInputKind`, `ShimmerInputProvenance`, `ShimmerQueryRange` | 40 | 40
[Shimmer/ShimmerConfiguration.swift](../../Sources/HDXLVoiceProcessing/Shimmer/ShimmerConfiguration.swift) | `ShimmerApplicability`, `ShimmerConfiguration`, `ShimmerError`, `ShimmerVariant` | 47 | 47
[Shimmer/ShimmerOutput.swift](../../Sources/HDXLVoiceProcessing/Shimmer/ShimmerOutput.swift) | `ShimmerAnalysisResult`, `ShimmerCoverage`, `ShimmerEstimate`, `ShimmerEstimateStatus`, `ShimmerExecutionStatistics`, `ShimmerRejectionCounts` | 74 | 74
[SpectralProducts/LongTermSpectrum.swift](../../Sources/HDXLVoiceProcessing/SpectralProducts/LongTermSpectrum.swift) | `LongTermSpectrum`, `LongTermSpectrumAccumulator` | 21 | 21
[SpectralProducts/PreparedSpectrogram.swift](../../Sources/HDXLVoiceProcessing/SpectralProducts/PreparedSpectrogram.swift) | `PreparedSpectrogram` | 7 | 7
[SpectralProducts/RollingSpectralProducts.swift](../../Sources/HDXLVoiceProcessing/SpectralProducts/RollingSpectralProducts.swift) | `RollingSpectralProducts`, `SpectralDisplayAggregation`, `SpectralDisplayColumn`, `SpectralProductColumn`, `SpectralProductConfiguration`, `SpectralProductSnapshot` | 54 | 54
[SpectralProducts/SpectralProductLayout.swift](../../Sources/HDXLVoiceProcessing/SpectralProducts/SpectralProductLayout.swift) | `SpectralProductAxis`, `SpectralWeighting`, `SpectrogramLayout`, `SpectrumPresentation` | 31 | 31
[SpectralProducts/SpectralSelectionCoverage.swift](../../Sources/HDXLVoiceProcessing/SpectralProducts/SpectralSelectionCoverage.swift) | `SpectralSelectionCoverage` | 7 | 7
[SpectralProducts/SpectrogramFrame.swift](../../Sources/HDXLVoiceProcessing/SpectralProducts/SpectrogramFrame.swift) | `BorrowedSpectrogramFrame`, `LongTermSpectrum` (members), `PresentedSpectrum`, `SpectralFrameInfo`, `SpectralFrameStatus`, `SpectrogramFrame`, `SpectrumPresentationOrigin` | 39 | 39
[SpectralShape/PreparedSpectralShape.swift](../../Sources/HDXLVoiceProcessing/SpectralShape/PreparedSpectralShape.swift) | `PreparedSpectralShape` | 8 | 8
[SpectralShape/SpectralShapeProfile.swift](../../Sources/HDXLVoiceProcessing/SpectralShape/SpectralShapeProfile.swift) | `SpectralBandRatioDefinition`, `SpectralFrequencyBand`, `SpectralRegressionWeighting`, `SpectralShapeProfile`, `SpectralShapeSource`, `SpectralShapeWeighting`, `SpectralSlopeCoordinate` | 42 | 42
[SpectralShape/SpectralShapeResult.swift](../../Sources/HDXLVoiceProcessing/SpectralShape/SpectralShapeResult.swift) | `SpectralBandEnergies`, `SpectralShapeAggregateSupport`, `SpectralShapeDescriptor`, `SpectralShapeResult`, `SpectralShapeScalar`, `SpectralSlopeFit` | 47 | 47
[YIN/PreparedYIN.swift](../../Sources/HDXLVoiceProcessing/YIN/PreparedYIN.swift) | `PreparedYIN` | 6 | 6
[YIN/PreparedYINAnalyzer.swift](../../Sources/HDXLVoiceProcessing/YIN/PreparedYINAnalyzer.swift) | `PreparedYINAnalyzer` | 15 | 15
[YIN/PreparedYINTracker.swift](../../Sources/HDXLVoiceProcessing/YIN/PreparedYINTracker.swift) | `PreparedYINTracker` | 8 | 8
[YIN/YINConfiguration.swift](../../Sources/HDXLVoiceProcessing/YIN/YINConfiguration.swift) | `YINConfiguration`, `YINDifferenceBackend`, `YINError`, `YINProfile`, `YINTrackerConfiguration` | 60 | 60
[YIN/YINOutput.swift](../../Sources/HDXLVoiceProcessing/YIN/YINOutput.swift) | `BorrowedYINAnalysisOutput`, `BorrowedYINOutput`, `YINCandidate`, `YINCompletion`, `YINExecutionStatistics`, `YINFrameResult`, `YINIntermediate`, `YINTrackedFrameResult`, `YINVoicingStatus` | 61 | 61

## HDXLVoiceProcessingAudio

macOS exports 695 entries and iOS exports 676.

Declaration file | Outer names | macOS | iOS
--- | --- | ---: | ---:
[AudioFileAnalysisBatch.swift](../../Sources/HDXLVoiceProcessingAudio/AudioFileAnalysisBatch.swift) | `AudioFileAnalysisBatch`, `AudioFileBatchAction`, `AudioFileBatchCheckpoint`, `AudioFileBatchFailure`, `AudioFileBatchReport`, `AudioFileBatchResult`, `AudioFileScheduleInput` | 33 | 33
[AudioFileScheduleContracts.swift](../../Sources/HDXLVoiceProcessingAudio/AudioFileScheduleContracts.swift) | `AudioFileDecodingProvenance`, `AudioFileMaskRouting`, `AudioFileScheduleCompletion`, `AudioFileScheduleError`, `AudioFileScheduleProgress`, `AudioFileScheduledFrame`, `AudioFileStorageFormat` | 38 | 38
[CalibrationFileAnalysis.swift](../../Sources/HDXLVoiceProcessingAudio/CalibrationFileAnalysis.swift) | `CalibrationFileAnalysis`, `CalibrationFileAnalysisBatch` | 4 | 4
[CalibrationFileContracts.swift](../../Sources/HDXLVoiceProcessingAudio/CalibrationFileContracts.swift) | `CalibrationFileAnalysisResult`, `CalibrationFileBatchReport`, `CalibrationFileCheckpoint`, `CalibrationFileExecution`, `CalibrationFileFailure`, `CalibrationFileInputResult`, `CalibrationFileLimits`, `CalibrationFileStage` | 57 | 57
[CaptureBuffering.swift](../../Sources/HDXLVoiceProcessingAudio/CaptureBuffering.swift) | `CaptureBuffering` | 5 | 5
[CaptureCalibrationContext.swift](../../Sources/HDXLVoiceProcessingAudio/CaptureCalibrationContext.swift) | `CaptureCalibrationComparison`, `CaptureCalibrationContext`, `CaptureCalibrationField` | 22 | 22
[CaptureConfigurationObservation.swift](../../Sources/HDXLVoiceProcessingAudio/CaptureConfigurationObservation.swift) | `CaptureConfigurationObservation`, `CaptureInputIdentity`, `CaptureObservation`, `CaptureProcessingObservation` | 22 | 22
[CaptureIntegration.swift](../../Sources/HDXLVoiceProcessingAudio/CaptureIntegration.swift) | `AudioCapability`, `AudioCapabilityAvailability`, `CaptureCapabilityProviding`, `CaptureConfigurationConflict`, `CaptureConfigurationDecision`, `CaptureConfigurationNegotiating`, `CaptureExecutionRequest`, `CaptureInputAvailability`, `CaptureIntegrationError`, `CapturePreflight`, `CaptureProcessingRequest`, `CaptureRequest`, `CaptureSessionDelegation`, `CaptureSessionOwnership`, `MicrophoneAuthorization`, `MicrophoneAuthorizationProviding` | 76 | 76
[CaptureLifecycle.swift](../../Sources/HDXLVoiceProcessingAudio/CaptureLifecycle.swift) | `CaptureLifecycle` | 15 | 15
[CaptureLifecycleContracts.swift](../../Sources/HDXLVoiceProcessingAudio/CaptureLifecycleContracts.swift) | `CaptureLifecycleAnalysis`, `CaptureLifecycleChange`, `CaptureLifecycleCompletion`, `CaptureLifecycleConfiguration`, `CaptureLifecycleEvent`, `CaptureLifecycleFailure`, `CaptureLifecycleFailureReason`, `CaptureLifecycleRecovery`, `CaptureLifecycleRecoveryIntent`, `CaptureLifecycleStage`, `CaptureLifecycleStartIntent`, `CaptureLifecycleState`, `CaptureLifecycleWorkerLimits` | 82 | 82
[CaptureResultSnapshot.swift](../../Sources/HDXLVoiceProcessingAudio/CaptureResultSnapshot.swift) | `CaptureResultFrames`, `CaptureResultLoss`, `CaptureResultSnapshot` | 27 | 27
[CaptureRuntimeDiagnostics.swift](../../Sources/HDXLVoiceProcessingAudio/CaptureRuntimeDiagnostics.swift) | `CaptureRuntimeDiagnostics`, `CaptureWorkerObservation` | 21 | 21
[IOSCaptureContracts.swift](../../Sources/HDXLVoiceProcessingAudio/IOSCaptureContracts.swift) | `IOSAudioSessionObservation`, `IOSCaptureChange`, `IOSCaptureEvent`, `IOSCaptureFailure`, `IOSCaptureFailureReason`, `IOSCaptureHostActivity`, `IOSCaptureHostLease`, `IOSCaptureObservation`, `IOSCaptureSession`, `IOSCaptureSessionDisposition`, `IOSCaptureStage`, `IOSCaptureStartIntent` | 78 | 78
[IOSMicrophoneCapture.swift](../../Sources/HDXLVoiceProcessingAudio/IOSMicrophoneCapture.swift) | `IOSMicrophoneCapture` | 0 | 10
[MacOSMicrophoneCapture.swift](../../Sources/HDXLVoiceProcessingAudio/MacOSMicrophoneCapture.swift) | `MacOSCaptureBuffering`, `MacOSCaptureEvent`, `MacOSCaptureFailure`, `MacOSCaptureFailureReason`, `MacOSCaptureSession`, `MacOSMicrophoneCapture` | 29 | 0
[PCMTransfer.swift](../../Sources/HDXLVoiceProcessingAudio/PCMTransfer.swift) | `PCMTransfer` | 8 | 8
[PCMTransferConfiguration.swift](../../Sources/HDXLVoiceProcessingAudio/PCMTransferConfiguration.swift) | `PCMTransferBlock`, `PCMTransferConfiguration`, `PCMTransferEpochToken`, `PCMTransferEvent`, `PCMTransferGap`, `PCMTransferLostInterval`, `PCMTransferOfferResult`, `PCMTransferReadResult`, `PCMTransferSnapshot` | 72 | 72
[PreparedAudioFileSchedule.swift](../../Sources/HDXLVoiceProcessingAudio/PreparedAudioFileSchedule.swift) | `PreparedAudioFileSchedule` | 16 | 16
[PreparedCaptureTap.swift](../../Sources/HDXLVoiceProcessingAudio/PreparedCaptureTap.swift) | `CaptureTapFailure`, `PreparedCaptureTap` | 12 | 12
[PreparedPCMTransferSchedule.swift](../../Sources/HDXLVoiceProcessingAudio/PreparedPCMTransferSchedule.swift) | `PCMTransferScheduleDrain`, `PCMTransferScheduleEvent`, `PCMTransferScheduledFrame`, `PreparedPCMTransferSchedule` | 27 | 27
[ReplayAudioAnalysis.swift](../../Sources/HDXLVoiceProcessingAudio/ReplayAudioAnalysis.swift) | `ReplayAudioAsset` (members) | 1 | 1
[ReplayAudioAsset.swift](../../Sources/HDXLVoiceProcessingAudio/ReplayAudioAsset.swift) | `ReplayAudioAsset` | 4 | 4
[ReplayPlayer.swift](../../Sources/HDXLVoiceProcessingAudio/ReplayPlayer.swift) | `ReplayPlayer`, `ReplaySessionOwner` | 9 | 9
[SessionArchiveAudioReplay.swift](../../Sources/HDXLVoiceProcessingAudio/SessionArchiveAudioReplay.swift) | extension `CalibrationDecoderProvenance`, `SessionArchiveAudioReplay`, `SessionArchiveReplayLimits`, `SessionArchiveReplayResult` | 23 | 23
[SessionArchiveFiles.swift](../../Sources/HDXLVoiceProcessingAudio/SessionArchiveFiles.swift) | `SessionArchiveFilePublication`, `SessionArchiveFiles` | 11 | 11
[SystemMicrophoneAuthorization.swift](../../Sources/HDXLVoiceProcessingAudio/SystemMicrophoneAuthorization.swift) | `SystemMicrophoneAuthorization` | 3 | 3

## HDXLVoiceProcessingVisualization

macOS exports 545 entries and iOS exports 545.

Declaration file | Outer names | macOS | iOS
--- | --- | ---: | ---:
[AcousticLivePlots.swift](../../Sources/HDXLVoiceProcessingVisualization/AcousticLivePlots.swift) | `AcousticLivePlots` | 3 | 3
[AcousticMetricObservation.swift](../../Sources/HDXLVoiceProcessingVisualization/AcousticMetricObservation.swift) | `AcousticMetricObservation`, `AcousticPerturbationContext` | 25 | 25
[AcousticPlotCoordinates.swift](../../Sources/HDXLVoiceProcessingVisualization/AcousticPlotCoordinates.swift) | `AcousticEnvelopeBucket`, `AcousticPlotData` (members), `AcousticPlotIndex` | 14 | 14
[AcousticPlotData.swift](../../Sources/HDXLVoiceProcessingVisualization/AcousticPlotData.swift) | `AcousticPlotData`, `AcousticPlotKind`, `AcousticPlotPayload` | 41 | 41
[AcousticPlotDiagnostics.swift](../../Sources/HDXLVoiceProcessingVisualization/AcousticPlotDiagnostics.swift) | `AcousticPlotDiagnostics`, extension `EnvironmentValues` | 7 | 7
[AcousticPlotOverlays.swift](../../Sources/HDXLVoiceProcessingVisualization/AcousticPlotOverlays.swift) | `AcousticPersonalTargetOverlay`, `AcousticPlotMarker` | 24 | 24
[AcousticPlotView.swift](../../Sources/HDXLVoiceProcessingVisualization/AcousticPlotView.swift) | `AcousticPlotView` | 4 | 4
[AlgorithmInspection.swift](../../Sources/HDXLVoiceProcessingVisualization/AlgorithmInspection.swift) | `AlgorithmInspection`, `InspectionContext`, `InspectionCurve`, `InspectionField`, `InspectionHistory`, `InspectionOrigin`, `InspectionSampling` | 54 | 54
[AlgorithmInspectorView.swift](../../Sources/HDXLVoiceProcessingVisualization/AlgorithmInspectorView.swift) | `AcousticPlotInspectorView`, `AlgorithmInspectorView`, `FrozenInspectionComparisonView` | 13 | 13
[FrozenInspectionExperiment.swift](../../Sources/HDXLVoiceProcessingVisualization/FrozenInspectionExperiment.swift) | `FrozenInspectionComparison`, `FrozenInspectionExperiment`, `FrozenInspectionInput`, `FrozenInspectionRecipe`, `InspectionSettingChange` | 25 | 25
[FrozenInspectionExperimentView.swift](../../Sources/HDXLVoiceProcessingVisualization/FrozenInspectionExperimentView.swift) | `FrozenInspectionExperimentView`, `InspectionAlternative` | 9 | 9
[InspectionPeriodicity.swift](../../Sources/HDXLVoiceProcessingVisualization/InspectionPeriodicity.swift) | `AlgorithmInspection` (members) | 3 | 3
[InspectionPerturbation.swift](../../Sources/HDXLVoiceProcessingVisualization/InspectionPerturbation.swift) | `AlgorithmInspection` (members) | 2 | 2
[InspectionPitchAndCepstrum.swift](../../Sources/HDXLVoiceProcessingVisualization/InspectionPitchAndCepstrum.swift) | `AlgorithmInspection` (members) | 4 | 4
[InspectionSchedule.swift](../../Sources/HDXLVoiceProcessingVisualization/InspectionSchedule.swift) | `AlgorithmInspection` (members) | 1 | 1
[InspectionSpectrum.swift](../../Sources/HDXLVoiceProcessingVisualization/InspectionSpectrum.swift) | `AlgorithmInspection` (members) | 5 | 5
[ReplayComparisonView.swift](../../Sources/HDXLVoiceProcessingVisualization/ReplayComparisonView.swift) | `ReplayComparisonView` | 4 | 4
[ReplayOverview.swift](../../Sources/HDXLVoiceProcessingVisualization/ReplayOverview.swift) | `ReplayOverview` | 5 | 5
[ReplayTrack.swift](../../Sources/HDXLVoiceProcessingVisualization/ReplayTrack.swift) | `ReplaySelectionSummary`, `ReplayTrack` | 18 | 18
[ReplayWorkspace.swift](../../Sources/HDXLVoiceProcessingVisualization/ReplayWorkspace.swift) | `ReplayAnnotation`, `ReplayDifference`, `ReplayLane`, `ReplaySide`, `ReplayWorkspace` | 56 | 56
[VisualizationComponentInventory.swift](../../Sources/HDXLVoiceProcessingVisualization/VisualizationComponentInventory.swift) | `VisualizationComponentDescriptor`, `VisualizationComponentKind` | 18 | 18
[VisualizationComponents.swift](../../Sources/HDXLVoiceProcessingVisualization/VisualizationComponents.swift) | `VisualizationMeasurementReadout`, `VisualizationMetricPanel`, `VisualizationStatusView` | 14 | 14
[VisualizationContextSnapshots.swift](../../Sources/HDXLVoiceProcessingVisualization/VisualizationContextSnapshots.swift) | `VisualizationDiagnosticValue`, `VisualizationDiagnosticsSnapshot`, `VisualizationProfileDefinition`, `VisualizationProfileSnapshot`, `VisualizationSegmentationSnapshot` | 27 | 27
[VisualizationContracts.swift](../../Sources/HDXLVoiceProcessingVisualization/VisualizationContracts.swift) | `VisualizationError`, `VisualizationLimits`, `VisualizationSelection`, `VisualizationSource`, `VisualizationState`, `VisualizationTimeAxis`, `VisualizationTimeSpan` | 46 | 46
[VisualizationFormatting.swift](../../Sources/HDXLVoiceProcessingVisualization/VisualizationFormatting.swift) | `VisualizationFormattedValue`, `VisualizationText`, `VisualizationUnitConversion`, `VisualizationUnitLabel`, `VisualizationValueFormat` | 23 | 23
[VisualizationFrames.swift](../../Sources/HDXLVoiceProcessingVisualization/VisualizationFrames.swift) | `VisualizationFrameDomain`, `VisualizationFramePayload`, `VisualizationFrameSnapshot` | 28 | 28
[VisualizationMeasurements.swift](../../Sources/HDXLVoiceProcessingVisualization/VisualizationMeasurements.swift) | `VisualizationMeasurement`, `VisualizationMeasurementID`, `VisualizationMetricSnapshot`, `VisualizationSeriesKey` | 27 | 27
[VisualizationMetricStore.swift](../../Sources/HDXLVoiceProcessingVisualization/VisualizationMetricStore.swift) | `VisualizationMetricStore`, `VisualizationPresentation`, `VisualizationScale` | 24 | 24
[VisualizationPreviewFixtures.swift](../../Sources/HDXLVoiceProcessingVisualization/VisualizationPreviewFixtures.swift) | `VisualizationFixtureView`, `VisualizationPreviewFixture`, `VisualizationPreviewScenario` | 21 | 21
