# Review instructions: HDXLVoiceProcessingAudio

These checks add to the root `REVIEW.md` for changes under
`Sources/HDXLVoiceProcessingAudio/`. This product owns native capture, the
bounded `PCMTransfer` handoff, the capture lifecycle, result delivery, and
file/archive input. The governing contracts are
`Documentation/Architecture/0003-pcm-transfer.md`, `Documentation/PCMTransfer.md`,
`Documentation/CaptureLifecycle.md`, `Documentation/ResultDelivery.md`,
`Documentation/HostCaptureIntegration.md` and `Documentation/SessionInterchange.md`.

## What Important means here

Bugs here usually show up only under real-time scheduling, contention, or a
late callback fault. A test suite that passes is not evidence that these are
absent. Treat any of the following as Important, even when no test fails:

- Work on the capture callback path that can allocate, lock, block, log,
  create a task, hop actors, or touch a resilient type.
- Weakened memory ordering, or a new spin or retry loop, in `PCMTransfer` or
  `PreparedCaptureTap`.
- Lost PCM that becomes silence, a gap that gets bridged, or an unknown loss
  (`nil`) that becomes zero.
- A terminal outcome that reports success when a fault, a cancellation or a
  violation is still pending.
- The library requesting permission, or configuring, activating or
  deactivating an audio session the host did not delegate.
- An unbounded queue, stream buffer, or per-buffer `Task`.
- Archive or media bytes decoded or reused before their size and hash have
  been verified.

## Real-time capture path

The path is `PreparedCaptureTap.accept`, then `PCMTransfer.offerInterleaved` or
`offerPlanar`, then the private `offer`. The tap closures installed in
`SystemMacOSCaptureEngine.swift` and `SystemIOSCaptureBackend.swift` must do
nothing except call `accept`. On that path, flag:

- Allocation, `Array` or `String` construction, logging, signposts, locks,
  `Task` creation, `await`, or actor isolation hops.
- Reads of `configuration` or other resilient Core/SDK values. Use the cached
  fixed-layout limits and the prepared `captureToken`. Do not construct epoch
  values in the callback.
- `UnsafeMutableAudioBufferListPointer` or other collection witnesses. Raw
  descriptor offsets are deliberate.
- Any copy that is not bounded by the prepared byte maximum and the
  32-channel limit.
- Clock conversion that does not use the timebase cached in `init`. An
  unrepresentable host time must become `nil`. It must not be clamped or
  wrapped.

`Tools/Transport/audit_callback.py` and `Tools/Streaming/callback_audit.py`
audit the optimized callback. They allow only bounded `memmove`, one native
compare-and-swap with no retry edge, and a short allowlist of AVFAudio getters.
If a PR changes this path and its description does not report a passing audit
and the capture lanes from `CONTRIBUTING.md`, say so in the review summary.

## Atomics, admission and shutdown

- The producer writes bytes and metadata, then publishes the head with a
  release store. The consumer acquire-loads the head. The consumer
  release-publishes the tail after the borrow ends, and the producer
  acquire-loads the tail before it reuses a slot. Flag any weakening of these
  orderings, and any reordering of a write after the publish.
- The control word combines a participant count with active, closed and
  violation bits. That combination is load-bearing: separate booleans can
  observe a stale idle state. Flag splitting it into separate atomics.
- Registration precedes the single strong compare-exchange. Unregistration is
  a release subtraction that runs after fault publication. Terminal drain
  requires closed control with no active or registered participants. This
  includes a rejected producer that has not yet published its fault, which is
  the subject of the regression test
  `transferDelayedCollisionPublishesBeforeTerminalDrain`.
- Producer and consumer admission must not spin, wait, or apply
  backpressure. Overlap permanently closes the transfer and sets the
  violation flag.
- `close()` returns without waiting or freeing. Final release belongs on a
  control or worker thread. A callback must never be the last owner.
- `.finished` is sticky. After a violation, the consumer discards unread PCM
  and emits a gap of unknown extent before finishing.

## Loss and gaps

- On overflow, the newest chunk is dropped whole. An oversized buffer is also
  dropped whole. Neither is truncated or split.
- Lost PCM is never zero-filled. A gap is delivered before the chunk that
  follows it, and a pending tail gap is delivered before `.finished`.
- A missing interval is exact only when it is contiguous with the next block.
  Otherwise it is `nil`, which means unknown. Flag code that converts `nil`
  to a zero duration, or that counts unknown-extent gaps as exact.
- Consumers reset overlap and history on every gap, including unknown ones.
  They never concatenate PCM from before and after a gap into one analysis
  window.
- Counters saturate rather than wrap. Diagnostic snapshot fields are
  independently sampled relaxed loads, and `depth` may be `nil` under
  contention.

## Host-owned permission and audio session

- `Sources/` must never request microphone permission
  (`requestRecordPermission`, `requestAccess`, or the equivalent).
  Authorization providers only report status. Preflight inspects state and
  changes nothing.
- On iOS, `.hostManaged` means never configure, activate or deactivate the
  session. The adapter may change the session only when all of these hold:
  ownership is delegated, the lease reports it as inactive, and activation is
  permitted. Deactivation must pass every gate in `releaseSession`. Unknown
  lease activity must fail before any native side effect. Do not restore stale
  session settings.
- On macOS, delegated ownership and background execution are rejected.
- Public errors and diagnostics must not carry file paths, device identifiers
  or decoder strings.

## Lifecycle, cancellation and terminal outcomes

- In `CaptureLifecycle.start`, and in the iOS controller's staged start, every
  `await` and every reentrant handler publication must be followed by a
  re-check of the current operation and of `Task.isCancelled` before the next
  side effect. A start that the caller cancelled must not leave capture or the
  analysis pump running.
- Only stop or cancel may be issued from inside an event handler. The other
  commands raise a conflict by design.
- A stopped event is not success. Before reporting completion, outcomes must
  reconcile late callback faults through `RetiredCaptureTap` and through
  `finish()`. `finish()` binds to the operation that the same call stopped.
- Events and batches from an older generation are dropped. Each new
  configuration gets a new epoch and announces a discontinuity.

## Bounded delivery

- Transfer limits are 1 to 65,536 frames per chunk, 1 to 32 channels, 2 to 4,096
  power-of-two slots, and 64 MiB in total. The defaults and limits are stated
  in code and in three documents (`PCMTransferConfiguration.swift`,
  `Documentation/PCMTransfer.md` and ADR 0003). A change to one must update
  all three.
- Result subscriptions are capped. The overflow policies are `.newest` and
  `.failOnOverflow` only. Flag any unbounded option, a default-buffered
  `AsyncStream`, an unbounded history array, or a `Task` per buffer, frame or
  result.
- When a worker batch overflows, the batch is cancelled and
  `resultCapacityExceeded` is reported. Partial results are never published.

## Concurrency and `Sendable`

- The only `@unchecked Sendable` types are `PCMTransfer` and
  `PreparedCaptureTap`. Each has a written synchronization audit. Flag any new
  `@unchecked Sendable`, `nonisolated(unsafe)` or `Sendable` conformance that
  lacks an equivalent audit. This applies especially to borrowed views such as
  `PCMTransferBlock`, `PCMTransferEvent`, `PreparedPCMTransferSchedule` and
  `PreparedAudioFileSchedule`, which are deliberately non-`Sendable`.
- The `CaptureAnalysisWorker` actor is the sole owner of DSP scratch. Control
  owners are `@MainActor`. SDK notification callbacks hop to the main actor
  and never tear down inside the SDK callback.

## Session archives and media input

- Publication is staged and atomic. Directories are created with mode `0700`
  and files with mode `0600`, using `O_CREAT|O_EXCL|O_NOFOLLOW`. Each file is
  synced before an exclusive rename. Nothing that can throw may follow the
  commit. Flag a regression to `FileManager` convenience writes or to a
  non-exclusive replace in this path.
- Check the size before reading. A regular-file check and a maximum-byte
  check precede any read, and reads go in bounded chunks. Expansion limits are
  checked before allocation, never after `Data` has been materialized.
- Verify before use. Media bytes reach the body, the decoder or a cache only
  after the seal and SHA-256 have been verified. Replay re-checks the
  reference and the decoder receipt.
- Code must check the audio opt-in on the same pinned descriptor it copies
  from, not by re-opening the path.
- Atomic visibility is promised. Durability across power loss is not; do not
  ask for it.

## Platform gating and evidence

- Capture code is gated with
  `#if os(macOS) || (os(iOS) && !targetEnvironment(macCatalyst))`. watchOS
  falls through to unavailable. Flag a claim, in code or docs, of watchOS
  support for this product.
- Simulator results, compile-only results and macOS callback measurements
  must keep their actual labels. Do not accept them as iOS device or physical
  capture evidence. Physical validation is pending issue #74.

## Intentional: do not flag

- `.empty` returned after `close()` while a participant is still registered.
  Callers keep polling.
- Dropping the newest chunk rather than the oldest. Counters that saturate.
  A `nil` value for `depth`.
- Manual `AudioBufferList` offset arithmetic in `PreparedCaptureTap`.
- Polling instead of wake-ups:
  - the `RetiredCaptureTap` 10 ms poll;
  - the 50 ms main-run-loop timer in `MacOSMicrophoneCapture`;
  - the idle pump sleep in `CaptureLifecycle`.

  The callback cannot signal.
- `IOSCaptureController` compiling on macOS, so that its policy tests run
  there.
- The internal test seams in `PCMTransfer` and `PreparedCaptureTap`.
- `try!` or a force unwrap that has an adjacent comment explaining why it
  cannot fail.
- Opening with `O_NONBLOCK|O_NOFOLLOW` and then checking `S_IFREG`. This
  deliberately refuses pipes and symlinks.
- Older public types (`AudioFileBatchFailure`, `AudioFileDecodingProvenance`)
  that carry a `localizedDescription` or URL. Report new code that persists or
  exports such values. Do not ask for those types to be rewritten in an
  unrelated PR.
