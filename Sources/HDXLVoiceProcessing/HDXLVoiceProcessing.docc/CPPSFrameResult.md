# ``HDXLVoiceProcessing/CPPSFrameResult``

One smoothed prominence observation or its reason for being unavailable.

## Overview

Keep ``rawCPP`` if you want to compare the unsmoothed result at this
center. Smoothing changes the evidence behind a point. Use the timing
in ``context`` and the reported lookahead to place it on a source axis.
The time of delivery to your app can be much later.

Call ``measurementResult()`` for a scalar in decibels with a profile,
timing and explicit outcome. A smoothing edge or boundary extension adds
a partial coverage warning to an available estimate. Preserve that warning
when selecting points or summarizing a range.
