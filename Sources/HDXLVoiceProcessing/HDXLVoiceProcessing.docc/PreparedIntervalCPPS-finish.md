# ``HDXLVoiceProcessing/PreparedIntervalCPPS/finish(emit:)``

Analyze a complete interval and deliver its frames synchronously.

- Parameter emit: A callback that can read the result and intermediate
  arrays for this frame during the call.
- Returns: A strict summary of the declared interval.

Append all declared samples before finishing. Perform this work on an
analysis worker. Keep each value result you need and make an owned copy of
any curves you intend to display later. Avoid calling the same processor
from the callback.

A short, correctly supplied recording can yield insufficient data.
An incomplete append sequence instead throws an error.
