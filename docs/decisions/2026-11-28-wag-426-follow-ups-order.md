# Start the two WAG-426 follow-ups now?

Decided: 2026-11-28 · Case: c_944b7c56-40d5-4448-be9e-e51240974e2b

## Question and choice
WAG-426 is merged (PR #37). When and in what order do WAG-427 (bring back "Anyone with the link") and WAG-428 (change access after sharing) start? Chosen: "Both, in order": "Start WAG-427 now, then WAG-428 after its review".

## Why
- WAG-427 is small and settles how reviewers work on an open link.
- WAG-428 then builds on the final access menu.
- Both change the share sheet, so they cannot run side by side.

## Constraints
- WAG-428 starts only after the operator reviews WAG-427.
- One writer per worktree; each task uses its own story worktree on origin/main.

## Ruled out
- "WAG-428 first": its Change menu would be built before the menu has its third choice.
- "Not now": the operator wants both built now.

## Comments
none

## Open questions
- From docs/decisions/2026-11-28-wag-426-review.md: are "Must review" reviewers offered on an open-link share? WAG-427 settles it.

## Sources
- Case c_944b7c56-40d5-4448-be9e-e51240974e2b
- docs/decisions/2026-11-28-wag-426-review.md
- ~/.fleet/state/tasks/WAG-427.md, WAG-428.md
