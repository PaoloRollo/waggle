# Is the built "Reply on top" ready to commit?

Decided: 2026-12-01 · Case: c_837c265c-a9b4-45ec-aff0-d268170d99be · Follows: c_f7115f05 (docs/decisions/2026-12-01-reply-on-top-variant.md)

## Question and choice
Review the "Reply on top" build in the Decision tab: the reply card, the change tags on options, and the
"Same choice as before" banner.

Chosen: "Approve. Commit on a branch and open a pull request."

## Why
- Operator: approved the light and dark renders and the write-up, with no comments.
- Agent: all 3 tasks of the variant record match the design in both looks, and the tests pass.

## Constraints
- The daemon sends `Case.prior_options`, the set right before the newest (docs/protocol-mvp.md). Older apps ignore it.
- Options match the last round by id first, then by title.
- A round with no change shows the banner, never the reply card. A revision after the reply counts as a change.
- No em-dashes in UI copy.

## Ruled out
- "Request changes": the operator did not ask for any.

## Comments
- None.

## Open questions
- A change only to an option's description shows "Changed" with no old text. Only a title change shows the old title struck through.

## Sources
- Case c_837c265c-a9b4-45ec-aff0-d268170d99be
- docs/decisions/2026-12-01-reply-on-top-variant.md
- apps/macos/Sources/Knock/Queue/RoundNews.swift, RoundNewsViews.swift
- apps/macos/Tests/KnockTests/ReplyOnTopTests.swift, ReplyOnTopRenderTests.swift

## Tasks
1. Commit and open the pull request (from Question and choice: "Commit on a branch and open a pull request").
   Criteria: signed commits on `feat/reply-on-top`, the code plus the 3 records, no screenshots; a PR to
   waggle-so/waggle with the summary and the test results; not merged.
2. Optional later: show the old description struck through too (from Open questions, line 1).
   Criteria: a description-only change shows the old text in place; a test covers it.
