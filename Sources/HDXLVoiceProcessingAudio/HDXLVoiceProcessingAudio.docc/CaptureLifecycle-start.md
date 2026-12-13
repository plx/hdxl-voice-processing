# ``HDXLVoiceProcessingAudio/CaptureLifecycle/start(intent:request:buffering:workerLimits:lease:calibration:analysis:)``

Start one authorized operation using a still-current host intent.

## Overview

Call ``prepareStart()`` on the main actor before suspending to ask for
permission. Confirm authorization and foreground intent after the prompt.
On iOS, supply a fresh lease for the active host session. Build analysis
for the observed input format within the supplied worker limits.

If intent changes, call ``stop()`` to invalidate pending starts and
suppress stale events. Await ``finish()`` and inspect failures before
releasing host resources or trying again. The host owns audio-session
policy and responds to route changes and interruptions.
