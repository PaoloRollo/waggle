# Which layout fixes the back and forth on a decision?

Decided: 2026-12-01 · Case: c_202cb0a9-9023-44d9-a74b-dbfec0c2f736

## Question and choice
After the agent answers a comment, its answer sits in the Conversation tab, and the Decision tab can show the
same options with no sign of change. Which layout fixes this?

Chosen, with changes: "Reply on top". Keep the 3 tabs. The Decision tab opens with your comment and the agent's
full answer, then a "What changed" row. Options carry New or Same tags. When nothing changed, one line says
"Same choice as before". The operator's change: "more variants of reply on top".

## Why
- Operator (voice note, 1 Dec, transcribed locally): show the most relevant part in the choice itself, so you
  do not need to go to the chat. Often the agent answered a long comment and the answer is only in the chat.
- Operator (chat, 1 Dec): the Conversation tab is boring; Waggle sometimes returns the same decision with no
  change, and the explanation is in another tab.
- Agent: it fixes both problems and keeps the column the operator knows.

## Constraints
- The Decision tab shows the human's last comment and the agent's full answer to it, above the question.
- A changed or unchanged round is said in words, never left for the human to compare by eye.
- The Conversation tab stays for the full history.
- The design lives in OpenPencil (design/decision-back-and-forth.op). Dark and light looks both work.

## Ruled out
- "One thread" (merge Decision and Conversation into one column): a bigger change to the column, and long cases get long.

## Comments
- "more variants of reply on top": next round makes 3 to 4 variants of Reply on top in OpenPencil and sends them in Waggle.

## Open questions
- Which variant of Reply on top.

## Sources
- Case c_202cb0a9-9023-44d9-a74b-dbfec0c2f736
- design/decision-back-and-forth.op
- apps/macos/Sources/Knock/Review/AskColumnView.swift, ReviewColumnTabsView.swift (today's column)
