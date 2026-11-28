# Which share sheet layout should the Mac app use?

Decided: 2026-11-28 · Case: c_38ab3ff0-7dae-4d97-851a-e7eba40298be

## Question and choice
How the Mac app's share sheet shows who answers and who decides. The rules come from docs/decisions/2026-11-28-team-asks-reviewers-and-rules.md.

Chosen: "C: B as common sheets". It is B (a role for each person) in the usual share sheet shape:
1. An "Add people by email" field with a role menu and an Invite button at the top.
2. "Who has access": the first row is "Only people invited" (sign-in, the default) or "Personal links", with a Change menu.
3. Simone (you) is the Owner. Each person has a role menu: "Can answer" or "Must review", and "Remove".
4. A "Decision needs" row shows only when two or more people have "Must review": "Both reviewers" or "All reviewers", or "Any one reviewer".
5. One line under the list says the rule in words. Example: "Claude waits until Ashiv and Marcel both pick." With no reviewer: "No one marked "Must review": the first pick from anyone decides."
6. Copy link at the bottom. After sharing, the same sheet shows "Live", "Stop sharing", and each person's status in their row: their pick and time, or a pulsing "Waiting for a pick".

## Why
- The operator leaned to B: "this looks more natural". The operator also asked to check other apps' share modals on Mobbin.
- Claude, Figma, Dropbox Dash, Perplexity, Coda and GitBook all use this shape: an invite field, people with a role menu, and Copy link at the bottom.
- GitBook reviewers work the same way: if you mark no one, everyone is asked.
- One sheet before and after sharing means less to build in SwiftUI than two layouts.

## Constraints
- If no one has "Must review", anyone on the list decides.
- A waiting reviewer pulses (1.4 s ring). Nothing else moves. Respect Reduce Motion.
- Keep the 440 px width, the light look and the tokens of the current sheet (ShareCaseView.swift).
- No em-dashes in UI copy.

## Ruled out
- A "Three questions": the sheet was taller, and the operator found B more natural.
- B as drawn first: it needed a different layout after sharing (a link card plus a reviews card).

## Comments
- "this looks more natural check on mobbin mcp how share modals are built in other apps maube", with a screenshot of Claude's "Share session" sheet.

## Open questions
- None for the layout. WAG-422 and WAG-424 are still open.

## Sources
- Prototype .scratch/share-sheet/ (variant common, not committed)
- Mobbin share modals: Claude (operator screenshot), Figma, Dropbox Dash, Perplexity, Coda, GitBook "Request review"
- apps/macos/Sources/Knock/Sharing/ShareCaseView.swift
