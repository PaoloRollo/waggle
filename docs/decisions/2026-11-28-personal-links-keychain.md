# Where does Waggle keep personal links?

Decided: 2026-11-28 · Case: c_edebc1ad-3c7c-485e-a779-561204cdd1cb

## Question and choice
WAG-420 kept each personal link only in daemon memory, so after a restart the owner could not copy a link again. Where should Waggle keep them?

Chosen: "Keep in the Keychain". Store each personal link in the macOS Keychain, next to the case owner key. Copy link works after a restart.

## Why
- AGENTS.md: sharing secrets (each shared case's owner key) live in the Keychain.
- A link the owner cannot copy again brings back the "which link is current?" problem from the research.

## Constraints
- Links never go in knock.db or a log.
- The relay still keeps only a hash of each token.
- Stop sharing or delete removes the case's links from the Keychain.

## Ruled out
- "Keep in memory only": after a restart, Copy link is gone; the owner must stop sharing and share again.
- "New link on demand": a link already sent in Slack stops working.

## Comments
- none

## Open questions
- none

## Sources
- Case c_edebc1ad
- /Users/limone/.fleet/state/runs/WAG-420.report.md (Choices 1)
- AGENTS.md (Rules: secrets)
