# ``HDXLVoiceProcessingVisualization/ReplayWorkspace/select(_:on:)``

Set or clear a selection in the source coordinates of one lane.

- Parameters:
  - source: A nonempty interval inside the clip, or nil to clear.
  - side: The lane whose source defines the selection.

With linked takes, the workspace projects from the original interval
when alignment changes. Review ``differences`` before presenting a
comparison. Two equal durations can cover different tasks or include
very different amounts of usable voice.
