# ``HDXLVoiceProcessingAudio/CaptureResultSnapshot/frames``

The latest result per algorithm available to this snapshot.

Algorithms can report different centers and supports. Use each result's
source timing, even if several arrive together. A present frame can hold
an unavailable measurement. Inspect ``hasReportedAcquisitionLoss``
and ``latestDiscontinuity`` for gaps. A display consumer that skips an
update cannot infer acquisition loss from that alone.
