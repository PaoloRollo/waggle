import { createHash } from "node:crypto";

// A fake Waggle relay for tests and evidence runs (WAG-387). It listens on localhost only and keeps
// cases in memory. No test calls the real app.waggle.so.

export interface FakeRelayCall {
  method: string;
  path: string;
  auth: string | null;
  body: Record<string, unknown> | null;
}

interface FakeCase {
  id: string;
  title: string;
  mode: string;
  emails: string[];
  hash: string;
  // The last `ask` the owner sent (on create or with a round), as the page would show it.
  ask: unknown;
  rounds: { seq: number; label: string; entry: string; files: { path: string; body_base64: string }[]; content: string; ask: unknown }[];
  // WAG-394: the decision, closed comments.
  status: "open" | "decided";
  decided: unknown;
  commentsClosed: boolean;
  comments: Record<string, unknown>[];
  // WAG-420: who may answer, the personal links (token to name) and the answers, as the relay keeps them.
  answerMode: "signed_in" | "personal_link";
  people: Map<string, string>;
  answers: Record<string, unknown>[];
  // WAG-426: the people who must review (lower-case email or name) and the rule. None = the first answer decides.
  reviewers: string[];
  rule: "all" | "any";
  requestId: string | null;
  ownerEmail: string;
  deviceLabel: string;
  createdAt: number;
}

interface FakeDevice {
  token: string;
  email: string;
  label: string;
  revoked: boolean;
}

function f_bad(files: { path: string }[]): string {
  return files.find((f) => f.path.split("/").some((p) => p === ".."))!.path;
}

export class FakeRelay {
  calls: FakeRelayCall[] = [];
  cases = new Map<string, FakeCase>();
  // When set, every call answers with this status.
  failWith: number | null = null;
  // When set, a call it returns a status for answers with that status (a per-case failure).
  failWhen: ((call: FakeRelayCall) => number | null) | null = null;
  // Words the relay puts in a failure body ({"error": ...}). Null: an empty body, as a gateway sends.
  failError: string | null = null;
  // Accounts (WAG-392). Devices by token; device codes by code.
  devices = new Map<string, FakeDevice>();
  deviceCodes = new Map<string, { user_code: string; label: string; email: string | null; collected: boolean; expired: boolean }>();
  // When true, the first poll of a device code is approved at once, as <autoApproveEmail>. For tests.
  autoApprove = false;
  autoApproveEmail = "ada@example.test";
  // When true, POST /api/cases answers 429 with a plain text.
  rateLimitCases = false;
  // When set, share and PATCH answers carry these invite counts instead of "all sent".
  invites: { sent: number; failed: number; limited: number } | null = null;
  private nextDevice = 1;
  private server: ReturnType<typeof Bun.serve>;
  private nextCase = 1;

  constructor() {
    this.server = Bun.serve({ port: 0, hostname: "127.0.0.1", fetch: (req) => this.handle(req) });
  }

  get baseUrl(): string {
    return `http://127.0.0.1:${this.server.port}`;
  }

  stop(): void {
    this.server.stop(true);
  }

  // Makes a signed-in device directly (skips the flow). Returns its token.
  issueToken(email = "ada@example.test", label = "Test Mac"): string {
    const token = `dev_${this.nextDevice++}_${Math.random().toString(36).slice(2, 12)}`;
    this.devices.set(token, { token, email, label, revoked: false });
    return token;
  }

  // The person approves a code in the browser.
  approve(userCode: string, email = "ada@example.test"): void {
    for (const d of this.deviceCodes.values()) if (d.user_code === userCode) d.email = email;
  }

  // WAG-420: a person answers on the page with a personal link (token) or as a signed-in account (email). Same
  // rules as the relay: the case must be open and the person allowed. Returns the status the relay would send.
  answer(caseId: string, who: { token?: string; email?: string }, a: { option?: string; body?: string; at?: number; items?: { item_id: string; option?: string | null; body?: string | null }[] }): number {
    const c = this.cases.get(caseId);
    if (!c) return 404;
    if (c.status === "decided") return 409;
    if (a.items === undefined && a.option === undefined && (a.body ?? "").trim() === "") return 400;
    let name: string | undefined;
    let kind: "member" | "person" = "person";
    if (c.answerMode === "personal_link") name = who.token ? c.people.get(who.token) : undefined;
    else if (who.email && c.emails.includes(who.email)) {
      name = who.email.split("@")[0];
      kind = "member";
    }
    if (!name) return 403;
    // As the relay: a reviewer picks once on a round.
    const key = (kind === "member" ? (who.email ?? name) : name).toLowerCase();
    if (c.reviewers.includes(key) && c.answers.some((x) => (x.author_kind === "member" ? String(x.author_email) : String(x.author_name)).toLowerCase() === key)) return 409;
    c.answers.push({
      id: `a${c.answers.length + 1}x${Math.random().toString(36).slice(2, 6)}`,
      round_seq: c.rounds[c.rounds.length - 1]?.seq ?? 1,
      option: a.option ?? null,
      body: a.body ?? null,
      items: a.items ?? null,
      author_kind: kind,
      author_name: name,
      author_email: kind === "member" ? (who.email ?? null) : null,
      created_at: a.at ?? Date.now(),
    });
    return 201;
  }

  // The verdict of the rule, as the relay says it (the real rule is tested in relay/test/reviewers.test.ts).
  // Test hook: answer like a relay from before WAG-426, with no verdict.
  dropVerdict = false;

  private review(c: FakeCase): Record<string, unknown> {
    if (c.reviewers.length === 0) return { rule: c.rule, state: "none", reviewers: [], deciding_answer_id: null };
    const keyOf = (a: Record<string, unknown>) => (a.author_kind === "member" ? String(a.author_email) : String(a.author_name)).toLowerCase();
    const sorted = [...c.answers].sort((a, b) => (a.created_at as number) - (b.created_at as number));
    const picks = c.reviewers.map((k) => sorted.find((a) => keyOf(a) === k) ?? null);
    const given = picks.filter((p): p is Record<string, unknown> => p !== null);
    let state = "pending";
    let deciding: string | null = null;
    if (c.rule === "any" || c.reviewers.length === 1) {
      if (given.length > 0) [state, deciding] = ["met", String(given[0]!.id)];
    } else if (given.length === c.reviewers.length) {
      if (given.every((p) => p.option === given[0]!.option)) [state, deciding] = ["met", String(given[given.length - 1]!.id)];
      else state = "disagree";
    }
    return { rule: c.rule, state, reviewers: c.reviewers.map((k, i) => ({ key: k, name: [...c.people.values()].find((n) => n.toLowerCase() === k) ?? k.split("@")[0], pick: picks[i] ? { answer_id: picks[i]!.id, option: picks[i]!.option, body: picks[i]!.body, created_at: picks[i]!.created_at } : null })), deciding_answer_id: deciding };
  }

  // The newest ask the daemon sent for a case: the last round's, else the case's.
  askOf(caseId: string): unknown {
    const c = this.cases.get(caseId);
    return c?.rounds[c.rounds.length - 1]?.ask ?? c?.ask;
  }

  // The personal link of a name, as the daemon was given it.
  tokenOf(caseId: string, name: string): string | undefined {
    for (const [token, n] of this.cases.get(caseId)?.people ?? []) if (n.toLowerCase() === name.toLowerCase()) return token;
    return undefined;
  }

  // A guest's comment, as the relay's GET /comments returns it.
  addComment(caseId: string, c: Partial<Record<string, unknown>> & { id: string; created_at: number }): void {
    this.cases.get(caseId)!.comments.push({
      round_seq: 1,
      path: "index.md",
      quote: null,
      prefix: null,
      suffix: null,
      box: null,
      body: "Looks good",
      author_kind: "guest",
      author_name: "Ada",
      ...c,
    });
  }

  // A new link for each name replaces the old link of that name, as the relay does.
  private linksFor(c: FakeCase, names: string[]): { name: string; url: string }[] {
    return names.map((name) => {
      for (const [t, n] of c.people) if (n.toLowerCase() === name.toLowerCase()) c.people.delete(t);
      const token = `tok_${Math.random().toString(36).slice(2, 14)}`;
      c.people.set(token, name);
      return { name, url: `https://app.example.test/p/${c.id}/${token}` };
    });
  }

  private async handle(req: Request): Promise<Response> {
    const url = new URL(req.url);
    const text = req.method === "GET" || req.method === "DELETE" ? "" : await req.text();
    const body = text ? (JSON.parse(text) as Record<string, unknown>) : null;
    const auth = req.headers.get("authorization");
    this.calls.push({ method: req.method, path: url.pathname + url.search, auth, body });
    const json = (v: unknown, status = 200) => Response.json(v, { status });
    if (this.failWith !== null) return json(this.failError ? { error: this.failError } : {}, this.failWith);
    const failed = this.failWhen?.(this.calls[this.calls.length - 1]!) ?? null;
    if (failed !== null) return json(this.failError ? { error: this.failError } : {}, failed);

    const bearer = auth?.replace(/^Bearer /, "") ?? "";
    const device = [...this.devices.values()].find((d) => d.token === bearer && !d.revoked) ?? null;

    if (req.method === "POST" && url.pathname === "/api/auth/device") {
      const label = typeof body?.label === "string" ? body.label.trim() : "";
      if (label === "" || label.length > 80) return json({ error: "label is missing or too long" }, 400);
      const code = `code_${this.deviceCodes.size + 1}_${Math.random().toString(36).slice(2, 10)}`;
      const userCode = `WXYZ-${String(2000 + this.deviceCodes.size)}`;
      this.deviceCodes.set(code, { user_code: userCode, label, email: null, collected: false, expired: false });
      return json({ device_code: code, user_code: userCode, verify_url: `https://app.example.test/connect?code=${userCode}`, expires_in: 600, interval: 2 }, 201);
    }
    if (req.method === "POST" && url.pathname === "/api/auth/device/poll") {
      const dc = typeof body?.device_code === "string" ? this.deviceCodes.get(body.device_code) : undefined;
      if (!dc || dc.collected || dc.expired) return json({ error: "That code ran out" }, 410);
      if (this.autoApprove && dc.email === null) dc.email = this.autoApproveEmail;
      if (dc.email === null) return json({ status: "pending" });
      dc.collected = true;
      const token = this.issueToken(dc.email, dc.label);
      return json({ status: "approved", device_token: token, email: dc.email });
    }
    if (url.pathname === "/api/me" && req.method === "GET") {
      if (!device) return json({ error: "Sign in to Waggle first.", code: "invalid_token" }, 401);
      return json({ email: device.email, name: device.email.split("@")[0] });
    }
    if (url.pathname === "/api/me/device" && req.method === "DELETE") {
      if (!device) return json({ error: "Sign in to Waggle first.", code: "invalid_token" }, 401);
      device.revoked = true;
      return json({ revoked: true });
    }
    if (url.pathname === "/api/me/cases" && req.method === "GET") {
      if (!device) return json({ error: "Sign in to Waggle first.", code: "invalid_token" }, 401);
      const cases = [...this.cases.values()]
        .filter((x) => x.ownerEmail === device.email)
        .sort((a, b) => b.createdAt - a.createdAt)
        .map((x) => ({
          id: x.id,
          title: x.title,
          url: `https://app.example.test/d/${x.id}`,
          mode: x.mode,
          created_at: x.createdAt,
          comment_count: x.comments.length,
          device_label: x.deviceLabel,
        }));
      return json({ cases });
    }

    // The rest refuses what the real relay (relay/src/index.ts) refuses, so a test cannot pass here
    // and fail in production. Keep the limits in step with the relay.
    if (req.method === "POST" && url.pathname === "/api/cases") {
      if (!device) return json({ error: "Sign in to Waggle first.", code: "invalid_token" }, 401);
      if (this.rateLimitCases) return json({ error: "You have shared too many cases today. Try again tomorrow." }, 429);
      const title = typeof body?.title === "string" ? body.title.trim() : "";
      if (title === "") return json({ error: "title is missing" }, 400);
      if (title.length > 160) return json({ error: "title is longer than 160 characters" }, 400);
      const mode = body?.mode ?? "link";
      if (mode !== "link" && mode !== "emails") return json({ error: 'mode is "link" or "emails"' }, 400);
      if (!/^[0-9a-f]{64}$/.test(String(body?.owner_key_hash))) return json({ error: "owner_key_hash is a SHA-256 hex digest" }, 400);
      const emails = Array.isArray(body?.emails) ? (body.emails as unknown[]) : [];
      if (mode === "emails" && emails.length === 0) return json({ error: "List at least one email" }, 400);
      if (emails.length > 50) return json({ error: "50 emails at most" }, 400);
      for (const e of emails) {
        if (typeof e !== "string" || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e)) return json({ error: `${String(e)} is not an email address` }, 400);
      }
      const answerMode = body?.answer_mode ?? "signed_in";
      if (answerMode !== "signed_in" && answerMode !== "personal_link") return json({ error: 'answer_mode is "signed_in" or "personal_link"' }, 400);
      const names = Array.isArray(body?.people) ? (body.people as unknown[]).filter((n): n is string => typeof n === "string") : [];
      if (answerMode === "personal_link" && mode !== "link") return json({ error: 'Personal links need mode "link"' }, 400);
      if (answerMode === "personal_link" && names.length === 0) return json({ error: "List at least one person" }, 400);
      const requestId = typeof body?.request_id === "string" ? body.request_id : null;
      if (requestId) {
        const same = [...this.cases.values()].find((x) => x.hash === body?.owner_key_hash && x.requestId === requestId);
        if (same) return json({ id: same.id, url: `https://app.example.test/d/${same.id}` }, 200);
      }
      const id = `c${this.nextCase++}x${Math.random().toString(36).slice(2, 8)}`;
      this.cases.set(id, {
        id,
        title: String(body?.title),
        mode: String(body?.mode),
        emails: (body?.emails as string[]) ?? [],
        hash: String(body?.owner_key_hash),
        ask: body?.ask ?? null,
        status: "open",
        decided: null,
        commentsClosed: false,
        rounds: [],
        comments: [],
        answerMode,
        people: new Map(),
        answers: [],
        reviewers: Array.isArray(body?.reviewers) ? (body.reviewers as unknown[]).map((r) => String(r).toLowerCase()) : [],
        rule: body?.decision_rule === "any" ? "any" : "all",
        requestId,
        ownerEmail: device.email,
        deviceLabel: device.label,
        createdAt: Date.now(),
      });
      const made = this.cases.get(id)!;
      const links = answerMode === "personal_link" ? this.linksFor(made, names) : undefined;
      return json({ id, url: `https://app.example.test/d/${id}`, answer_mode: answerMode, ...(links ? { links } : {}), invites: this.invites ?? { sent: mode === "emails" ? emails.length : 0, failed: 0, limited: 0 } }, 201);
    }
    const rm = url.pathname.match(/^\/api\/cases\/([a-z0-9]+)\/comments\/([A-Za-z0-9_-]+)\/(resolve|reopen)$/);
    const m = rm ? ([rm[0], rm[1], "/resolve"] as RegExpMatchArray) : url.pathname.match(/^\/api\/cases\/([a-z0-9]+)(\/[a-z-]+)?$/);
    const c = m ? this.cases.get(m[1]!) : undefined;
    if (!m || !c) return json({ error: "Not found" }, 404);
    const keyOk = createHash("sha256").update(bearer).digest("hex") === c.hash;
    const deviceOk = device !== null && device.email === c.ownerEmail;
    // As the relay: a token that is no device and no owner key is invalid_token; a valid device of another account is not.
    if (!keyOk && !deviceOk) return device ? json({ error: "Owner access needed" }, 401) : json({ error: "Owner access needed", code: "invalid_token" }, 401);
    const action = m[2] ?? "";
    if (rm && req.method === "POST") {
      const row = c.comments.find((x) => x.id === rm[2]);
      if (!row) return json({ error: "No such comment" }, 404);
      const root = row.parent_id ? c.comments.find((x) => x.id === row.parent_id)! : row;
      root.resolved_at = rm[3] === "resolve" ? Date.now() : null;
      root.resolved_by = rm[3] === "resolve" ? "Owner" : null;
      return json({ comment: { id: root.id, resolved_at: root.resolved_at, resolved_by: root.resolved_by } });
    }
    if (req.method === "POST" && action === "/comments") {
      if (c.commentsClosed) return json({ error: "Comments are closed." }, 403);
      if (body?.author_kind !== "owner" && body?.author_kind !== "agent") return json({ error: 'author_kind is "owner" or "agent"' }, 400);
      // WAG-397: an owner comment with no parent starts a thread on a round. The real relay must accept this too.
      if (body?.parent_id === undefined || body?.parent_id === null) {
        if (body?.author_kind !== "owner") return json({ error: "parent_id is missing" }, 400);
        if (typeof body?.body !== "string" || body.body.trim() === "") return json({ error: "comment is missing" }, 400);
        const top = {
          id: `t${c.comments.length + 1}x${Math.random().toString(36).slice(2, 6)}`,
          round_seq: body.round_seq,
          path: null,
          quote: null,
          prefix: null,
          suffix: null,
          box: null,
          body: body.body,
          author_kind: "owner",
          author_name: "Ada",
          author_email: null,
          created_at: Date.now(),
          parent_id: null,
          resolved_at: null,
          resolved_by: null,
        };
        c.comments.push(top);
        return json({ comment: top }, 201);
      }
      const parent = c.comments.find((x) => x.id === body?.parent_id);
      if (!parent) return json({ error: "No such comment" }, 400);
      const root = parent.parent_id ? c.comments.find((x) => x.id === parent.parent_id)! : parent;
      if (typeof body?.body !== "string" || body.body.trim() === "") return json({ error: "comment is missing" }, 400);
      const comment = {
        id: `r${c.comments.length + 1}x${Math.random().toString(36).slice(2, 6)}`,
        round_seq: root.round_seq,
        path: root.path,
        quote: null,
        prefix: null,
        suffix: null,
        box: null,
        body: body.body,
        author_kind: body.author_kind,
        author_name: body.author_kind === "agent" ? "Agent" : "Ada",
        author_email: null,
        created_at: Date.now(),
        parent_id: root.id,
        resolved_at: null,
        resolved_by: null,
      };
      c.comments.push(comment);
      return json({ comment }, 201);
    }
    if (req.method === "PATCH" && action === "") {
      if (body?.status !== undefined && body.status !== "open" && body.status !== "decided") return json({ error: 'status is "open" or "decided"' }, 400);
      if (body?.comments_closed !== undefined && typeof body.comments_closed !== "boolean") return json({ error: "comments_closed must be true or false" }, 400);
      if (body?.ask !== undefined && (typeof body.ask !== "object" || body.ask === null || typeof (body.ask as { need?: unknown }).need !== "string")) return json({ error: "ask.need is missing" }, 400);
      if (body?.mode === undefined && body?.emails === undefined) {
        // Not the audience: the ask, the decision, closed comments.
        if (body?.ask !== undefined) {
          c.ask = body.ask;
          // As the relay: null changes no round, a number names one, else the last round.
          const target = body.round_seq === null ? undefined : typeof body.round_seq === "number" ? c.rounds.find((r) => r.seq === body.round_seq) : c.rounds[c.rounds.length - 1];
          if (target) target.ask = body.ask;
          c.status = "open";
          c.decided = null;
        }
        if (body?.status === "decided") {
          c.status = "decided";
          c.decided = body.decided ?? null;
        } else if (body?.status === "open") {
          c.status = "open";
          c.decided = null;
        }
        if (typeof body?.comments_closed === "boolean") c.commentsClosed = body.comments_closed;
        return json({ id: c.id, status: c.status, comments_closed: c.commentsClosed });
      }
      const mode = body?.mode ?? c.mode;
      if (mode !== "link" && mode !== "emails") return json({ error: 'mode is "link" or "emails"' }, 400);
      const emails = Array.isArray(body?.emails) ? (body.emails as unknown[]) : mode === "emails" ? c.emails : [];
      if (mode === "emails" && c.mode !== "emails" && emails.length === 0) return json({ error: "List at least one email" }, 400);
      if (emails.length > 50) return json({ error: "50 emails at most" }, 400);
      for (const e of emails) {
        if (typeof e !== "string" || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e)) return json({ error: `${String(e)} is not an email address` }, 400);
      }
      const answerMode = body?.answer_mode ?? c.answerMode;
      if (answerMode !== "signed_in" && answerMode !== "personal_link") return json({ error: 'answer_mode is "signed_in" or "personal_link"' }, 400);
      if (answerMode === "personal_link" && mode !== "link") return json({ error: 'Personal links need mode "link"' }, 400);
      c.mode = String(mode);
      c.emails = mode === "emails" ? (emails as string[]) : [];
      c.answerMode = answerMode;
      if (Array.isArray(body?.reviewers)) c.reviewers = (body.reviewers as unknown[]).map((r) => String(r).toLowerCase());
      if (body?.decision_rule === "any" || body?.decision_rule === "all") c.rule = body.decision_rule;
      if (answerMode === "signed_in") c.people.clear();
      // WAG-428: cancel one personal link: the token stops, as in the relay.
      if (Array.isArray(body?.remove_people)) {
        const gone = (body.remove_people as unknown[]).map((n) => String(n).toLowerCase());
        for (const [t, n] of c.people) if (gone.includes(n.toLowerCase())) c.people.delete(t);
      }
      const links = answerMode === "personal_link" && Array.isArray(body?.people) ? this.linksFor(c, (body.people as unknown[]).filter((n): n is string => typeof n === "string")) : undefined;
      return json({ id: c.id, mode: c.mode, answer_mode: c.answerMode, ...(links ? { links } : {}), emails: c.emails, invited: c.emails.length, invites: this.invites ?? { sent: c.emails.length, failed: 0, limited: 0 } });
    }
    if (req.method === "POST" && action === "/owner-link") return json({ url: `https://app.example.test/d/${c.id}?owner=one-time-${c.id}` });
    if (req.method === "DELETE" && action === "") {
      this.cases.delete(c.id);
      return json({ deleted: true });
    }
    if (req.method === "POST" && action === "/rounds") {
      if (body?.label !== undefined && typeof body.label !== "string") return json({ error: "label must be text" }, 400);
      if (typeof body?.label === "string" && body.label.length > 120) return json({ error: "label is longer than 120 characters" }, 400);
      if (typeof body?.entry !== "string" || body.entry.trim() === "") return json({ error: "entry is missing" }, 400);
      const files = body?.files as { path: string; body_base64: string }[] | undefined;
      if (!Array.isArray(files) || files.length === 0) return json({ error: "files are missing" }, 400);
      if (files.length > 200) return json({ error: "200 files at most" }, 400);
      let total = 0;
      for (const f of files) {
        if (typeof f?.path !== "string" || typeof f.body_base64 !== "string") return json({ error: "Each file needs a path and body_base64" }, 400);
        if (f.body_base64.length > 1_400_000) return json({ error: `${f.path} is over 1 MB` }, 413);
        total += f.body_base64.length;
      }
      if (total > 20_000_000) return json({ error: "The round is over 15 MB" }, 413);
      if (files.some((f) => f.path.split("/").some((p) => p === ".."))) return json({ error: `That path is not allowed: ${f_bad(files)}` }, 400);
      const content = createHash("sha1").update(JSON.stringify(files.map((f) => [f.path, f.body_base64]).sort())).digest("hex");
      if (body?.ask !== undefined) c.ask = body.ask;
      const again = c.rounds.find((r) => r.content === content);
      if (again) {
        if (body?.ask !== undefined) again.ask = body.ask;
        return json({ seq: again.seq, commit: `commit${again.seq}` });
      }
      const seq = c.rounds.length + 1;
      c.rounds.push({ seq, label: typeof body?.label === "string" ? body.label : "", entry: String(body?.entry), files, content, ask: body?.ask ?? null });
      if (body?.ask !== undefined) {
        c.status = "open";
        c.decided = null;
      }
      return json({ seq, commit: `commit${seq}` }, 201);
    }
    if (req.method === "POST" && action === "/answers") {
      const token = req.headers.get("x-person-link") ?? undefined;
      const status = this.answer(c.id, { token, email: typeof body?.as_email === "string" ? body.as_email : undefined }, { option: typeof body?.option === "string" ? body.option : undefined, body: typeof body?.body === "string" ? body.body : undefined });
      return json(status === 201 ? { answer: c.answers[c.answers.length - 1] } : { error: "Not allowed" }, status);
    }
    if (req.method === "GET" && action === "/comments") {
      // The cursor is (created_at, id), as in the relay. Without `after` it is the time alone, strictly later.
      const since = Number(url.searchParams.get("since") ?? 0) || 0;
      const after = url.searchParams.get("after");
      const rows = c.comments
        .filter((x) => {
          const at = x.created_at as number;
          return after === null ? at > since : at > since || (at === since && String(x.id) > after);
        })
        .sort((a, b) => (a.created_at as number) - (b.created_at as number) || (String(a.id) < String(b.id) ? -1 : 1));
      return json({
        comments: rows,
        // As the relay: every answer comes each time, the daemon keeps each once.
        answers: [...c.answers].sort((a, b) => (a.created_at as number) - (b.created_at as number) || (String(a.id) < String(b.id) ? -1 : 1)),
        ...(this.dropVerdict ? {} : { review: this.review(c) }),
        resolved: c.comments.filter((x) => x.resolved_at).map((x) => ({ id: x.id, resolved_at: x.resolved_at, resolved_by: x.resolved_by })),
        case: { status: c.status, comments_closed: c.commentsClosed },
      });
    }
    return json({ error: "Not found" }, 404);
  }
}
