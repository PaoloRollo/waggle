# Which Reply on top variant do we build?

Decided: 2026-12-01 · Case: c_f7115f05-60b7-4aa6-94ce-06f83fcfecfc · Follows: c_202cb0a9 (docs/decisions/2026-12-01-decision-back-and-forth.md)

## Question and choice
Four variants of Reply on top were shown. Which one do we build for a round where the agent changed something?

Chosen: "Short reply, changes inline". The Decision tab opens with a reply card: your last comment and the agent's
answer, each cut to 2 lines, and a "Read all · N changes" link. Each changed option shows the old words struck
through, an arrow, and the new words. Options that did not change carry a Same tag.

Variant 4 ("Nothing changed, say it loud") goes with this choice for a round where nothing changed: a banner says
"Same choice as before", quotes your question, shows the answer, and has "Pick an option" and "Keep talking". The
options fold to one line.

## Why
- Operator (voice note and chat, 1 Dec): the answer to a long comment is only in the chat, and Waggle sometimes
  returns the same decision with no change.
- Agent: this variant shows both the answer and what changed, and the question stays high in a 400 px column.

## Constraints
- The reply card shows the human's last comment and the agent's answer, 2 lines each. "Read all" opens the full text in place.
- A changed option shows old and new text in place. An unchanged option says Same.
- A round with no change uses the banner from variant 4, never the reply card.
- The Conversation tab stays for the full history.
- Dark and light looks both work. No em-dashes in UI copy.

## Ruled out
- "Side by side": 2 lines cut a long answer, and the cards are narrow in a 400 px column.
- "Answer on the option": an answer that changes no option has no place.

## Comments
- None.

## Open questions
- Where the "old text" comes from: the previous round's option label, or a field the agent sends.

## Sources
- Case c_f7115f05-60b7-4aa6-94ce-06f83fcfecfc
- design/decision-back-and-forth.op, page "Reply on top variants"
- docs/decisions/2026-12-01-decision-back-and-forth.md

## Tasks
1. Reply card in the Decision tab (from Constraints line 1). Done when: after a human comment and an agent update,
   the Decision tab shows both, 2 lines each, above the question; "Read all" expands them in place.
2. Inline option diff (line 2). Done when: an option whose label or detail differs from the last round shows the
   old text struck through and the new text; an unchanged option shows a Same tag.
3. Nothing-changed banner (line 3). Done when: an update whose options equal the last round shows the banner with
   the question, the answer, "Pick an option" and "Keep talking", and the options fold to one line.
4. Tests for each state, in light and dark looks (line 5).
