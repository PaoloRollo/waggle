// WAG-426: who decides a shared ask, and the rule. The relay knows who answered (a signed-in email or a personal link
// name), so the relay checks the rule and says the result. The Mac wakes the agent only when the relay says "met".
import type { Env } from "./env";

export type DecisionRule = "all" | "any";
export type ReviewState = "none" | "pending" | "met" | "disagree";

export type ReviewPick = { answer_id: string; option: string | null; body: string | null; items: { item_id: string; option: string | null; body: string | null }[] | null; created_at: number };
export type Review = {
  rule: DecisionRule;
  state: ReviewState;
  reviewers: { key: string; name: string; pick: ReviewPick | null }[];
  // The answer that makes the reply on the Mac. Null until the rule is met.
  deciding_answer_id: string | null;
};

type AnswerRow = {
  id: string;
  round_seq: number;
  option: string | null;
  body: string | null;
  items: string | null;
  author_kind: string;
  author_name: string;
  author_email: string | null;
  created_at: number;
};

export function answerKey(a: { author_kind: string; author_name: string; author_email: string | null }): string {
  return (a.author_kind === "member" && a.author_email ? a.author_email : a.author_name).toLowerCase();
}

function itemsOf(v: string | null): ReviewPick["items"] {
  try {
    const x = v ? JSON.parse(v) : null;
    return Array.isArray(x) ? x : null;
  } catch {
    return null;
  }
}

// Two picks agree when the options agree (item by item for several items). A reply with no option agrees only with the same words.
function sameThing(a: ReviewPick, b: ReviewPick): boolean {
  const sig = (p: ReviewPick) =>
    JSON.stringify(
      p.items
        ? [...p.items].sort((x, y) => (x.item_id < y.item_id ? -1 : 1)).map((i) => [i.item_id, i.option?.toLowerCase() ?? null, i.option ? null : (i.body ?? "").trim().toLowerCase()])
        : [p.option?.toLowerCase() ?? null, p.option ? null : (p.body ?? "").trim().toLowerCase()],
    );
  return sig(a) === sig(b);
}

// The pure rule. `reviewers` are the people who must review. `answers` are all answers of the case, oldest first.
// Only the answers of the current round count, and the first answer of each reviewer.
export function evaluate(rule: DecisionRule, reviewers: { key: string; name: string }[], answers: AnswerRow[], round: number): Review | null {
  if (reviewers.length === 0) return null;
  const keys = reviewers.map((r) => r.key);
  const picks = new Map<string, ReviewPick>();
  for (const a of answers) {
    const k = answerKey(a);
    if (a.round_seq !== round || !keys.includes(k) || picks.has(k)) continue;
    picks.set(k, { answer_id: a.id, option: a.option, body: a.body, items: itemsOf(a.items), created_at: a.created_at });
  }
  const list = reviewers.map((r) => ({ key: r.key, name: r.name, pick: picks.get(r.key) ?? null }));
  const given = list.flatMap((r) => (r.pick ? [r.pick] : []));
  const by = (x: ReviewPick, y: ReviewPick) => x.created_at - y.created_at || (x.answer_id < y.answer_id ? -1 : 1);
  let state: ReviewState = "pending";
  let deciding: string | null = null;
  if (rule === "any" || reviewers.length === 1) {
    if (given.length > 0) {
      state = "met";
      deciding = [...given].sort(by)[0].answer_id;
    }
  } else if (given.length === reviewers.length) {
    if (given.every((p) => sameThing(p, given[0]))) {
      state = "met";
      // The pick that completed the set decides: it is the one that makes the reply.
      deciding = [...given].sort(by)[given.length - 1].answer_id;
    } else state = "disagree";
  }
  return { rule, state, reviewers: list, deciding_answer_id: deciding };
}

// The state of the rule for one case. Null when the case has no reviewer (WAG-420: the first answer decides).
export async function reviewOf(env: Env, caseId: string, rule: DecisionRule | null | undefined): Promise<Review | null> {
  const keys = (await env.DB.prepare("SELECT key, name FROM case_reviewers WHERE case_id = ? ORDER BY rowid").bind(caseId).all<{ key: string; name: string }>()).results;
  if (keys.length === 0) return null;
  const answers = (await env.DB.prepare("SELECT id, round_seq, option, body, items, author_kind, author_name, author_email, created_at FROM answers WHERE case_id = ? ORDER BY created_at, id").bind(caseId).all<AnswerRow>()).results;
  const round = (await env.DB.prepare("SELECT MAX(seq) AS seq FROM rounds WHERE case_id = ?").bind(caseId).first<{ seq: number | null }>())?.seq ?? 0;
  return evaluate(rule ?? "all", keys, answers, round);
}
