# Code review

Review Cultr as a small local or private-LAN logbook. Typically one operator records completed work on a group, either immediately or in a later batch.

For timing and concurrency findings, describe a plausible sequence of user actions, the visible consequence, and any required overlap between tabs, clients, or operators. Assess likelihood separately from impact. If an issue requires an unlikely overlap with no practical workflow, document it as an edge case and defer extra handling.

Favor readable fixes that preserve data consistency. Avoid adding coordination, caching, or other complexity solely for hypothetical scale.
