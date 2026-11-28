# What goes in the plain-text case for another Claude?

Decided: 2026-11-28 · Case: c_f7af265f-969a-4dea-aa59-2dbdb053c1c7

## Question and choice
The plain-text version of a shared case lets a teammate's Claude read it. Include the text of markdown artifacts, or only their names? (WAG-424)

Chosen: "Markdown text, names for the rest". Include the full text of markdown artifacts. Prototypes and images show as a name and a link to the page.

## Why
- Marcel: "My Claude can't grab it". The write-up is what a teammate's Claude needs to help.
- The same people can already open the page, so nothing new is exposed.

## Constraints
- The plain-text version has the same access rule as the page.
- HTML bundles, screenshots and diagrams show as a name and a link only.

## Ruled out
- "Only names": the other Claude misses the write-up behind the options.
- "All text, also HTML": prototype text without the layout is often confusing.

## Comments
- none

## Open questions
- none

## Sources
- Case c_f7af265f
- Operator research, 28 Nov 2026 (Marcel, 24 Nov quote)
- ~/.fleet/state/tasks/WAG-424.md
