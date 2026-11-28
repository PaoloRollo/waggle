import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { newUser, webSignIn } from "./helpers";

// WAG-420: a teammate answers a shared ask on the page. The answer waits on the relay until the Mac fetches it.
const E = env as unknown as Env;
const APP = E.APP_ORIGIN;

function call(path: string, init: RequestInit & { origin?: string } = {}): Promise<Response> {
  const headers = new Headers(init.headers);
  if (init.body && !headers.has("content-type")) headers.set("content-type", "application/json");
  return worker.fetch(new Request((init.origin ?? APP) + path, { ...init, headers }), E);
}
const page = (cookie?: string) => ({ origin: APP, ...(cookie ? { cookie } : {}) });
const cookieOf = (res: Response) => (res.headers.get("set-cookie") ?? "").split(";")[0];

const ASK = { need: "Which name?", options: [{ title: "Waggle", label: "Waggle it is", recommended: true }, { title: "Knock", label: "Keep Knock" }] };

async function newCase(over: Record<string, unknown> = {}) {
  const key = "owner-key-" + crypto.randomUUID();
  const me = await newUser(call, E);
  const res = await call("/api/cases", {
    method: "POST",
    headers: me.bearer,
    body: JSON.stringify({ title: "Name", owner_key_hash: await sha256Hex(key), ask: ASK, ...over }),
  });
  expect(res.status).toBe(201);
  const c = (await res.json()) as { id: string; answer_mode: string; links?: { name: string; url: string }[] };
  const auth = { authorization: `Bearer ${key}` };
  const round = await call(`/api/cases/${c.id}/rounds`, {
    method: "POST",
    headers: auth,
    body: JSON.stringify({ entry: "index.html", files: [{ path: "index.html", body_base64: btoa("<p>Hi</p>") }], ask: over.ask ?? ASK }),
  });
  expect(round.status).toBe(201);
  return { ...c, key, me, auth };
}

async function openPersonalLink(url: string): Promise<string> {
  const res = await call(url.slice(APP.length), { headers: { origin: APP } });
  expect(res.status).toBe(303);
  return cookieOf(res);
}

const answer = (id: string, cookie: string, b: Record<string, unknown>) => call(`/api/cases/${id}/answers`, { method: "POST", headers: page(cookie), body: JSON.stringify(b) });
const owned = async (c: { id: string; auth: Record<string, string> }) =>
  (await (await call(`/api/cases/${c.id}/comments`, { headers: c.auth })).json()) as { answers: { id: string; option: string | null; body: string | null; author_kind: string; author_name: string; created_at: number; items?: { item_id: string; option: string | null; body: string | null }[] | null }[] };

describe("answers on the page", () => {
  it("a personal link lets a guest pick an option, and the Mac fetches it with the name", async () => {
    const c = await newCase({ answer_mode: "personal_link", people: ["Ashiv", "Marcel"] });
    expect(c.answer_mode).toBe("personal_link");
    expect(c.links?.map((l) => l.name)).toEqual(["Ashiv", "Marcel"]);
    const cookie = await openPersonalLink(c.links![0].url);

    const state = (await (await call(`/api/cases/${c.id}/state`, { headers: { cookie } })).json()) as { viewer: { name: string; personal: boolean; can_answer: boolean }; answer_mode: string };
    expect(state.viewer).toMatchObject({ name: "Ashiv", personal: true, can_answer: true });
    expect(state.answer_mode).toBe("personal_link");

    const res = await answer(c.id, cookie, { option: "Waggle" });
    expect(res.status).toBe(201);
    const fetched = await owned(c);
    expect(fetched.answers).toHaveLength(1);
    expect(fetched.answers[0]).toMatchObject({ option: "Waggle", author_kind: "person", author_name: "Ashiv" });
  });

  it("keeps a second answer next to the first one", async () => {
    const c = await newCase({ answer_mode: "personal_link", people: ["Ashiv", "Marcel"] });
    const a = await openPersonalLink(c.links![0].url);
    const m = await openPersonalLink(c.links![1].url);
    expect((await answer(c.id, a, { option: "Waggle" })).status).toBe(201);
    expect((await answer(c.id, m, { option: "Knock", body: "I like the old name" })).status).toBe(201);
    const { answers } = await owned(c);
    expect(answers.map((x) => [x.author_name, x.option])).toEqual([["Ashiv", "Waggle"], ["Marcel", "Knock"]]);
    expect(answers[1].body).toBe("I like the old name");
  });

  it("takes a written reply with no option, and refuses an empty answer or an option that is not offered", async () => {
    const c = await newCase({ answer_mode: "personal_link", people: ["Ashiv"] });
    const cookie = await openPersonalLink(c.links![0].url);
    expect((await answer(c.id, cookie, {})).status).toBe(400);
    expect((await answer(c.id, cookie, { option: "Nope" })).status).toBe(400);
    expect((await answer(c.id, cookie, { body: "Neither. Call it Hive." })).status).toBe(201);
  });

  it("does not let a guest who only typed a name answer", async () => {
    const c = await newCase({ answer_mode: "personal_link", people: ["Ashiv"] });
    const join = await call(`/api/cases/${c.id}/guest`, { method: "POST", headers: page(), body: JSON.stringify({ name: "Stranger" }) });
    const res = await answer(c.id, cookieOf(join), { option: "Waggle" });
    expect(res.status).toBe(403);
    expect((await owned(c)).answers).toHaveLength(0);
  });

  it("in the default mode only a signed-in invited person answers, under the account name", async () => {
    const c = await newCase({ mode: "emails", emails: ["ana@example.com"] });
    expect(c.answer_mode).toBe("signed_in");
    const cookie = await webSignIn(call, E, "ana@example.com");
    const state = (await (await call(`/api/cases/${c.id}/state`, { headers: { cookie } })).json()) as { viewer: { can_answer: boolean } };
    expect(state.viewer.can_answer).toBe(true);
    expect((await answer(c.id, cookie, { option: "Knock" })).status).toBe(201);
    const { answers } = await owned(c);
    expect(answers[0]).toMatchObject({ option: "Knock", author_kind: "member", author_name: "ana@example.com" });

    const other = await webSignIn(call, E, "bob@example.com");
    expect((await answer(c.id, other, { option: "Knock" })).status).toBe(403);
  });

  it("refuses an answer once the owner decided, and stops a replaced personal link", async () => {
    const c = await newCase({ answer_mode: "personal_link", people: ["Ashiv"] });
    const old = c.links![0].url;
    const cookie = await openPersonalLink(old);
    const again = await call(`/api/cases/${c.id}`, { method: "PATCH", headers: c.auth, body: JSON.stringify({ people: ["Ashiv"] }) });
    expect(again.status).toBe(200);
    const stale = await call(old.slice(APP.length), { headers: { origin: APP } });
    expect(stale.status).toBe(410);
    const decided = await call(`/api/cases/${c.id}`, { method: "PATCH", headers: c.auth, body: JSON.stringify({ status: "decided", decided: { options: ["Waggle"] } }) });
    expect(decided.status).toBe(200);
    expect((await answer(c.id, cookie, { option: "Waggle" })).status).toBe(409);
  });

  it("F0: a link case in the default mode lets any signed-in person who opens it answer", async () => {
    const c = await newCase({ mode: "link" });
    expect(c.answer_mode).toBe("signed_in");
    const cookie = await webSignIn(call, E, "viewer@example.com");
    const state = (await (await call(`/api/cases/${c.id}/state`, { headers: { cookie } })).json()) as { viewer: { can_answer: boolean } };
    expect(state.viewer.can_answer).toBe(true);
    expect((await answer(c.id, cookie, { option: "Waggle" })).status).toBe(201);
    // A guest who only typed a name still cannot answer.
    const join = await call(`/api/cases/${c.id}/guest`, { method: "POST", headers: page(), body: JSON.stringify({ name: "Stranger" }) });
    expect((await answer(c.id, cookieOf(join), { option: "Waggle" })).status).toBe(403);
  });

  it("F1: a typed name cannot be the name of a person with a personal link", async () => {
    const c = await newCase({ answer_mode: "personal_link", people: ["Ashiv"] });
    for (const name of ["Ashiv", "ashiv", "ASHIV"]) {
      const res = await call(`/api/cases/${c.id}/guest`, { method: "POST", headers: page(), body: JSON.stringify({ name }) });
      expect(res.status).toBe(400);
    }
    const ok = await call(`/api/cases/${c.id}/guest`, { method: "POST", headers: page(), body: JSON.stringify({ name: "Someone else" }) });
    expect(ok.status).toBe(200);
  });

  it("F4: the answer limit of a personal link does not reset when the link is opened again", async () => {
    const c = await newCase({ answer_mode: "personal_link", people: ["Ashiv"] });
    const limit = 20;
    let cookie = await openPersonalLink(c.links![0].url);
    for (let i = 0; i < limit; i++) expect((await answer(c.id, cookie, { body: `reply ${i}` })).status).toBe(201);
    expect((await answer(c.id, cookie, { body: "one more" })).status).toBe(429);
    cookie = await openPersonalLink(c.links![0].url);
    expect((await answer(c.id, cookie, { body: "again" })).status).toBe(429);
  });

  it("F3: a case with several items shows each item and takes one answer for all of them", async () => {
    const MULTI = {
      need: "Two decisions",
      items: [
        { id: "name", need: "Which name?", recommendation: "Pick Waggle", options: [{ title: "Waggle", label: "Waggle it is", recommended: true }, { title: "Knock", label: "Keep Knock" }] },
        { id: "when", need: "When do we ship?", options: [{ title: "Monday", label: "Ship on Monday" }, { title: "Friday", label: "Ship on Friday" }] },
      ],
    };
    const c = await newCase({ answer_mode: "personal_link", people: ["Ashiv"], ask: MULTI });
    const cookie = await openPersonalLink(c.links![0].url);
    const state = (await (await call(`/api/cases/${c.id}/state`, { headers: { cookie } })).json()) as { ask: { items: { id: string; need: string; recommendation?: string; options: { title: string }[] }[] } };
    expect(state.ask.items.map((i) => i.id)).toEqual(["name", "when"]);
    expect(state.ask.items[0]).toMatchObject({ need: "Which name?", recommendation: "Pick Waggle" });
    expect(state.ask.items[1].options.map((o) => o.title)).toEqual(["Monday", "Friday"]);

    // Every open item needs an answer, and an option must be one of that item's options.
    expect((await answer(c.id, cookie, { option: "Waggle" })).status).toBe(400);
    expect((await answer(c.id, cookie, { items: [{ item_id: "name", option: "Waggle" }] })).status).toBe(400);
    expect((await answer(c.id, cookie, { items: [{ item_id: "name", option: "Monday" }, { item_id: "when", option: "Friday" }] })).status).toBe(400);
    expect((await answer(c.id, cookie, { items: [{ item_id: "name", option: "Waggle" }, { item_id: "other", option: "Friday" }] })).status).toBe(400);

    const ok = await answer(c.id, cookie, { items: [{ item_id: "name", option: "Waggle" }, { item_id: "when", body: "Friday, after QA" }] });
    expect(ok.status).toBe(201);
    const { answers } = await owned(c);
    expect(answers).toHaveLength(1);
    expect(answers[0].items).toEqual([{ item_id: "name", option: "Waggle", body: null }, { item_id: "when", option: null, body: "Friday, after QA" }]);
  });

  it("refuses an answer from another origin", async () => {
    const c = await newCase({ answer_mode: "personal_link", people: ["Ashiv"] });
    const cookie = await openPersonalLink(c.links![0].url);
    const res = await call(`/api/cases/${c.id}/answers`, { method: "POST", headers: { origin: "https://evil.example", cookie }, body: JSON.stringify({ option: "Waggle" }) });
    expect(res.status).toBe(403);
  });
});
