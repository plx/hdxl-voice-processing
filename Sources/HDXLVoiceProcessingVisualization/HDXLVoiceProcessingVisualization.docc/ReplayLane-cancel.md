# ``HDXLVoiceProcessingVisualization/ReplayLane/cancel(_:)``

Invalidate a matching pending request without disturbing its successor.

The host also cancels its analysis task. A delayed ``publish(_:)`` for a
request that is no longer pending returns false. Beginning another request
even for the same recipe establishes a new identity.
