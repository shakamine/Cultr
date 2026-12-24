# Development and releases

Use `develop` for routine work, reviews, commits and pushes. Keep it between releases. Mark the next version with `-dev` in `src/transport.R` and the changelog during testing.

Check both the author and committer identities before publishing commits. Avoid email addresses generated from a machine's hostname.

Reserve `main` for verified releases. Only on an explicit release request, finalize the version and changelog on `develop`, verify the final build, fast-forward `main` to the tested commit and tag it `vX.Y.Z`. If the branches have diverged, integrate the changes from `main` into `develop` and retest first. Leave GitHub Releases optional.

Include routine roadmap additions with the next code change.

# Code review

Review Cultr as a small local or private-LAN logbook. Typically one operator records completed work on a group, either immediately or in a later batch.

For timing and concurrency findings, describe a plausible sequence of user actions, the visible consequence, and any required overlap between tabs, clients, or operators. Assess likelihood separately from impact. If an issue requires an unlikely overlap with no practical workflow, document it as an edge case and defer extra handling.

Favor readable fixes that preserve data consistency. Avoid adding coordination, caching, or other complexity solely for hypothetical scale.
