# ``HDXLVoiceProcessingAudio``

Read Apple audio files or feed measurements from a foreground microphone session.

## Overview

Choose file analysis for repeatable input. For native capture, your app
owns permission, signing, lifecycle and audio policy. Attach a single
analysis worker to an observed, supported format. Handle changed routes,
gaps and cancellation before presenting another reading.

## Topics

### Own input and delivery

- ``CaptureLifecycle``
- ``CaptureRequest``
- ``CaptureBuffering``
- ``CaptureResultSnapshot``
- ``CaptureLifecycleEvent``
- ``CaptureLifecycleCompletion``
- ``IOSCaptureHostLease``
- ``SystemMicrophoneAuthorization``

### Work with existing files

- ``PreparedAudioFileSchedule``
- ``ReplayAudioAsset``
