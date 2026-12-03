# How should Waggle make clear who "I" and "you" are in an ask?

Decided: 2026-12-03 · Case: c_fac6fa8a-e9b4-47b8-abe6-49949ccb2819

## Question and choice
Agents write options in the first person ("I run the commands. You check each result."), and the app also said
"Why I recommend it". The operator could not tell if "I" was the agent or the operator.

Chosen: "In asks, "you" is always the human and the agent is named, never "I". The guide gets this rule, the
daemon warns when a title or label uses I, me or my, and the app says "Why the agent recommends it"."

## Why
- Operator: "it's always difficult to understand what I and You are referring to if me or the agent".
- Agent: the guide alone does not reach every agent. The warning makes the agent fix its text before the human
  sees it, and the app copy must follow the same rule.

## Constraints
- "You" is the human everywhere in Waggle: app copy, guide and asks.
- The warning never rejects an ask, like the other ask warnings.
- The warning checks option titles and labels only, in waggle_ask and in waggle_update items.

## Ruled out
- "Guide rule only": agents that skip the guide still write "I", and the app still said "Why I recommend it".
- "Who-does-it badge": a protocol change, and the text can still say "I".

## Comments
- None.

## Open questions
- None.

## Sources
- Case c_fac6fa8a-e9b4-47b8-abe6-49949ccb2819
- apps/macos/Sources/Knock/Composer/CalmOption.swift (CalmNoteView.title)
- daemon/src/guide/writing-an-ask.md, daemon/src/guide/ste100.ts

## Tasks
1. Guide rule (from Question and choice: "The guide gets this rule").
   Criteria: writing-an-ask.md says "you" is the human, names the agent, and has a WRONG and right example.
2. Daemon warning (from Question and choice: "the daemon warns when a title or label uses I, me or my").
   Criteria: waggle_ask and waggle_update return the warning for I, me, my and contractions; words like "image"
   or "mine-sweeper" do not warn; tests cover both.
3. App copy (from Question and choice: "the app says "Why the agent recommends it"").
   Criteria: no "Why I recommend it" left in the app; the app tests pass.
