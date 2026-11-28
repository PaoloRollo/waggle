# How long do answered shared pages stay?

Decided: 2026-11-28 · Case: c_4b4f14ad-0da4-424a-bddb-d396ebfa6fa8

## Question and choice
After a shared case is answered, does its page stay readable, or does it go away after some days? (WAG-422)

Chosen: "Keep, read only". The answered page stays for as long as the case exists. It is read only, with a banner: "Answered. See your open asks" (link to /me). Delete in the app still stops sharing.

## Why
- Teammates reread answers from old Slack links.
- Delete already stops sharing, so Simone can still remove a page.
- Nothing to schedule on the relay.

## Constraints
- An answered page accepts no new picks, replies or comments.
- The banner links to /me.
- Delete in the app stops sharing (settled sharing decision).

## Ruled out
- "Close after 30 days": a link in an old Slack thread stops showing the answer, and the relay needs a cleanup job.
- "Close at once": a teammate cannot reread what they answered.

## Comments
- none

## Open questions
- none

## Sources
- Case c_4b4f14ad
- docs/decisions/2026-11-28-team-asks-reviewers-and-rules.md (Constraints: old link shows closed and points to /me)
- ~/.fleet/state/tasks/WAG-422.md
