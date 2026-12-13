# ``HDXLVoiceProcessingAudio``

Read Apple audio files or feed measurements from a foreground microphone session.

## Overview

Choose file analysis for repeatable input. For native capture, your app
owns permission, signing, lifecycle and audio policy. Attach a single
analysis worker to an observed, supported format. Handle changed routes,
gaps and cancellation before presenting another reading.

Use the shared lifecycle when you want integrated analysis and delivery.
The individual native adapters are platform specific. Choose
``MacOSMicrophoneCapture`` on macOS and ``IOSMicrophoneCapture`` on iOS.
See the [ownership review](https://github.com/plx/hdxl-voice-processing/blob/main/Documentation/API/Ownership.md)
for callback scope, control isolation and cleanup.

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

### Work with one native platform

- ``MacOSMicrophoneCapture``
- ``IOSMicrophoneCapture``

### Work with existing files

- ``PreparedAudioFileSchedule``
- ``ReplayAudioAsset``
