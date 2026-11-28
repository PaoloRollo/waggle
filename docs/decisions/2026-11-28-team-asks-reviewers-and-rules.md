# How do teammates answer a shared ask, and who decides?

Decided: 2026-11-28 · Case: c_e63fdc73-9fbb-4338-abfd-3fe46ebe7296

## Question and choice
Four calls set how a teammate (Ashiv, Marcel, Andrea) answers a shared Waggle ask, so that answers land in the case and not in Slack.

1. Sign-in. Chosen: "Both, picked at share time". Simone picks for each share: "Signed-in people" (default) or "Anyone with Ashiv's personal link".
2. The page of open asks. Chosen: "app.waggle.so/me". The operator: "it shows all the asks assigned to that person (and should be logged in)".
3. Who decides. The operator: "it should work like a github PR, where there's a reviewer or there can be many reviews, but the person sharing the link can decide the rules for approving a decision or requirement to hear from a person". Chosen: "Anyone, or selected persons". At share time Simone sets who can decide: anyone who can open the case, or only the persons Simone names. With several selected persons, chosen: "Simone sets it per share" ("all of them" or "any one of them").
4. A changed mind. Chosen: "Version 2, same case". Version 2 on the same page and link. Earlier picks go stale, and Waggle asks the reviewers again.

## Why
- The person who shares sets the rules for each ask, as in a GitHub PR: a quick copy check and a clinical sign-off need different rules (operator).
- /me behind sign-in: one link for everyone, and it shows only the asks assigned to the person who is signed in (operator).
- Version 2 on the same case keeps one link per question. Two links bring back the "is it the same link?" problem from the research.
- Personal links reuse the link mode that already exists for comments. Signed-in stays the default, because clinical sign-off needs to know who answered.

## Constraints
- A review never overwrites another review. Each review shows the name and the time.
- The case stays open, and the agent stays asleep, until the rule set for that share is met.
- With "all of them" and different picks, the case goes back to Simone as "Reviewers disagree", with each pick.
- /me always needs sign-in. An ask answered by personal link still shows on /me for that person after sign-in.
- One case keeps one link through all its versions. Old versions fold below the current one with what changed.
- An answered case's old link shows that it is closed and points to /me.
- Settled sharing decisions stay (accounts = email link + Google; delete stops sharing).

## Ruled out
- Waggle account only: one sign-in step even for a quick ask.
- Personal link only: a forwarded link answers as Ashiv for every ask.
- app.waggle.so/<handle>: the operator chose /me behind sign-in.
- "The first answer always wins" and "Simone can always overwrite": replaced by rules set per share.
- "All selected persons" or "one of them" as a fixed rule: Simone sets it per share.
- A new case that replaces the old one: two links for one question.

## Comments
- "can this include also artifacts?" on the phone ask: added an artifact card that opens full screen on a phone, with comment pins.
- "what's the desktop version?" on the URL bar: added a Phone / Desktop switch. On a computer the artifact is large on the left and the options are on the right, as on the shared case page today.
- "can we allow both options at share time?": made sign-in a choice in the share sheet.

## Open questions
- Labels and layout of the reviewer and rule controls in the share sheet (to draw next).
- WAG-422: keep answered pages forever or close them after N days.
- WAG-424: include markdown artifact text in the plain-text case, or only the names.

## Sources
- Case c_e63fdc73-9fbb-4338-abfd-3fe46ebe7296 (prototype "Team flow", .scratch/team-asks/, not committed)
- relay/src/page.ts (the shared case page)
- Operator research "How we share review artifacts: patterns, use cases, friction" (28 Nov 2026)
- Fleet tasks WAG-420 to WAG-425 (~/.fleet/state/tasks/)
