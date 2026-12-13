# ``HDXLVoiceProcessing/PreparedIntervalCPPS/append(_:interval:)``

Supply the next contiguous piece of the declared recording.

- Parameters:
  - samples: Mono PCM in the processor's input precision.
  - interval: The matching sample range in the same stream epoch and at the original rate.

Split a recording into chunks in source order. Keep the sample count
and next start index exact. Changing chunk size does not create new
measurement boundaries. Start another interval when a gap interrupts
the recording. See <doc:OfflinePCM>.
