import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { newUser, webSignIn } from "./helpers";

// WAG-428: the owner changes who has access on a live share, and removes a person, without a new case id.
const E = env as unknown as Env;
const APP = E.APP_ORIGIN;

function call(path: string, init: RequestInit = {}): Promise<Response> {
  const headers = new Headers(init.headers);
  if (init.body && !headers.has("content-type")) headers.set("content-type", "application/json");
  return worker.fetch(new Request(APP + path, { ...init, headers }), E);
}
const page = (cookie: string) => ({ origin: APP, cookie });
const cookieOf = (res: Response) => (res.headers.get("set-cookie") ?? "").split(";")[0];

const ASK = { need: "Which name?", options: [{ title: "Waggle", label: "Waggle it is" }, { title: "Knock", label: "Keep Knock" }] };
type Review = { state: string; reviewers: { key: string; pick: { option: string | null } | null }[]; deciding_answer_id: string | null } | null;
type Links = { name: string; url: string }[];

async function newCase(over: Record<string, unknown>) {
  const key = "owner-key-" + crypto.randomUUID();
  const me = await newUser(call, E);
  const res = await call("/api/cases", {
    method: "POST",
    headers: me.bearer,
    body: JSON.stringify({ title: "Name", owner_key_hash: await sha256Hex(key), ask: ASK, mode: "link", answer_mode: "personal_link", people: ["Ashiv", "Marcel", "Andrea"], ...over }),
  });
  expect(res.status).toBe(201);
  const c = (await res.json()) as { id: string; links?: Links };
  const auth = { authorization: `Bearer ${key}` };
  const round = await call(`/api/cases/${c.id}/rounds`, { method: "POST", headers: auth, body: JSON.stringify({ entry: "index.html", files: [{ path: "index.html", body_base64: btoa("<p>Hi</p>") }], ask: ASK }) });
  expect(round.status).toBe(201);
  return { id: c.id, auth, links: c.links ?? [] };
}
type TheCase = Awaited<ReturnType<typeof newCase>>;

const open = async (url: string) => cookieOf(await call(url.slice(APP.length), { headers: { origin: APP } }));
const patch = (c: TheCase, body: Record<string, unknown>) => call(`/api/cases/${c.id}`, { method: "PATCH", headers: c.auth, body: JSON.stringify(body) });
const answer = (c: TheCase, cookie: string, option: string) => call(`/api/cases/${c.id}/answers`, { method: "POST", headers: page(cookie), body: JSON.stringify({ option }) });
const fetched = async (c: TheCase) => (await (await call(`/api/cases/${c.id}/comments`, { headers: c.auth })).json()) as { answers: { author_name: string }[]; review: Review };

describe("cancel one personal link", () => {
  it("a removed person cannot answer, comment or open the case again, and the others still can", async () => {
    const c = await newCase({});
    const link = (n: string) => c.links.find((l) => l.name === n)!.url;
    const ashiv = await open(link("Ashiv"));
    const marcel = await open(link("Marcel"));
    const res = await patch(c, { remove_people: ["ashiv"] });
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({ id: c.id, removed_people: ["ashiv"] });
    // The old link no longer opens the case.
    expect((await call(link("Ashiv").slice(APP.length), { headers: { origin: APP } })).status).toBe(410);
    // The session that link made is gone too: no answer, no comment, no page.
    expect([401, 403, 404]).toContain((await answer(c, ashiv, "Waggle")).status);
    const note = await call(`/api/cases/${c.id}/comments`, { method: "POST", headers: page(ashiv), body: JSON.stringify({ round_seq: 1, body: "Still here?" }) });
    expect([401, 403, 404]).toContain(note.status);
    const state = (await (await call(`/api/cases/${c.id}/state`, { headers: { cookie: ashiv } })).json()) as { viewer: { can_answer?: boolean } | null };
    expect(state.viewer?.can_answer ?? false).toBe(false);
    // Another person keeps the access they had, and the case keeps its id.
    expect((await answer(c, marcel, "Waggle")).status).toBe(201);
  });

  it("a name with an accented capital letter is cancelled too (SQLite lower() is ASCII only)", async () => {
    const c = await newCase({ people: ["Émile", "Bob"] });
    const url = c.links.find((l) => l.name === "Émile")!.url;
    const emile = await open(url);
    expect((await patch(c, { remove_people: ["émile"] })).status).toBe(200);
    expect((await call(url.slice(APP.length), { headers: { origin: APP } })).status).toBe(410);
    expect([401, 403, 404]).toContain((await answer(c, emile, "Waggle")).status);
  });

  it("a name that has no link is ignored, and a person cannot get a link and lose it in one change", async () => {
    const c = await newCase({});
    expect((await patch(c, { remove_people: ["Nobody"] })).status).toBe(200);
    expect((await patch(c, { people: ["Ashiv"], remove_people: ["Ashiv"] })).status).toBe(400);
  });

  it("only a case with personal links has a link to cancel", async () => {
    const c = await newCase({ answer_mode: "signed_in", people: undefined });
    expect((await patch(c, { remove_people: ["Ashiv"] })).status).toBe(400);
  });

  it("the picks of a removed person stay, with the name", async () => {
    const c = await newCase({});
    const cookie = await open(c.links[0].url);
    expect((await answer(c, cookie, "Waggle")).status).toBe(201);
    await patch(c, { remove_people: [c.links[0].name] });
    expect((await fetched(c)).answers.map((a) => a.author_name)).toEqual([c.links[0].name]);
  });

  it("removing the last waiting reviewer meets the rule", async () => {
    const c = await newCase({ reviewers: ["Ashiv", "Marcel"], decision_rule: "all" });
    const ashiv = await open(c.links.find((l) => l.name === "Ashiv")!.url);
    expect((await answer(c, ashiv, "Waggle")).status).toBe(201);
    expect((await fetched(c)).review!.state).toBe("pending");
    const res = await patch(c, { remove_people: ["Marcel"] });
    expect(res.status).toBe(200);
    const got = await fetched(c);
    expect(got.review!.state).toBe("met");
    expect(got.review!.reviewers.map((r) => r.key)).toEqual(["ashiv"]);
    expect(got.review!.deciding_answer_id).toBeTruthy();
  });

  it("removing a reviewer who picked drops the pick from the count, and keeps the pick", async () => {
    const c = await newCase({ reviewers: ["Ashiv", "Marcel"], decision_rule: "all" });
    const ashiv = await open(c.links.find((l) => l.name === "Ashiv")!.url);
    await answer(c, ashiv, "Waggle");
    await patch(c, { remove_people: ["Ashiv"] });
    const got = await fetched(c);
    expect(got.review!.state).toBe("pending");
    expect(got.review!.reviewers.map((r) => r.key)).toEqual(["marcel"]);
    expect(got.answers).toHaveLength(1);
  });
});

describe("remove a signed-in person", () => {
  it("a removed person can no longer answer, and the pick made before stays", async () => {
    const c = await newCase({ mode: "emails", emails: ["ana@example.com", "bo@example.com"], answer_mode: undefined, people: undefined });
    const ana = await webSignIn(call, E, "ana@example.com");
    const bo = await webSignIn(call, E, "bo@example.com");
    expect((await answer(c, bo, "Knock")).status).toBe(201);
    const res = await patch(c, { mode: "emails", emails: ["bo@example.com"] });
    expect(res.status).toBe(200);
    expect([401, 403, 404]).toContain((await answer(c, ana, "Waggle")).status);
    const state = await call(`/api/cases/${c.id}/state`, { headers: { cookie: ana } });
    expect([401, 403, 404]).toContain(state.status);
    expect((await fetched(c)).answers).toHaveLength(1);
  });

  it("removing the last waiting reviewer meets the rule", async () => {
    const c = await newCase({ mode: "emails", emails: ["ana@example.com", "bo@example.com"], answer_mode: undefined, people: undefined, reviewers: ["ana@example.com", "bo@example.com"], decision_rule: "all" });
    const bo = await webSignIn(call, E, "bo@example.com");
    expect((await answer(c, bo, "Knock")).status).toBe(201);
    expect((await fetched(c)).review!.state).toBe("pending");
    expect((await patch(c, { mode: "emails", emails: ["bo@example.com"] })).status).toBe(200);
    const got = await fetched(c);
    expect(got.review!.state).toBe("met");
    expect(got.review!.reviewers.map((r) => r.key)).toEqual(["bo@example.com"]);
  });
});

describe("change the access on a live share", () => {
  it("goes through all three choices and back, on one case id", async () => {
    const c = await newCase({ mode: "emails", emails: ["ana@example.com"], answer_mode: undefined, people: undefined });
    // Only people invited -> Personal links: a new link for each person.
    let res = await patch(c, { mode: "link", emails: [], answer_mode: "personal_link", people: ["Ashiv", "Marcel"] });
    expect(res.status).toBe(200);
    const made = (await res.json()) as { id: string; links: Links };
    expect(made.id).toBe(c.id);
    const ashiv = await open(made.links[0].url);
    expect((await answer(c, ashiv, "Waggle")).status).toBe(201);
    // Personal links -> Anyone with the link: every personal link stops, the pick stays.
    res = await patch(c, { mode: "link", answer_mode: "signed_in", reviewers: [] });
    expect(res.status).toBe(200);
    expect((await call(made.links[0].url.slice(APP.length), { headers: { origin: APP } })).status).toBe(410);
    expect([401, 403, 404]).toContain((await answer(c, ashiv, "Knock")).status);
    const anyone = await webSignIn(call, E, "cy@example.com");
    expect((await answer(c, anyone, "Waggle")).status).toBe(201);
    // Anyone with the link -> Only people invited.
    expect((await patch(c, { mode: "emails", emails: ["ana@example.com"] })).status).toBe(200);
    expect([401, 403, 404]).toContain((await answer(c, anyone, "Waggle")).status);
    expect((await fetched(c)).answers.map((a) => a.author_name).length).toBe(2);
  });
});

describe("an empty list on a live share", () => {
  it("emails mode accepts an empty list, the share stays live, and only the owner can answer or open it", async () => {
    const c = await newCase({ mode: "emails", emails: ["ana@example.com"], answer_mode: undefined, people: undefined });
    const ana = await webSignIn(call, E, "ana@example.com");
    const res = await patch(c, { mode: "emails", emails: [] });
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({ id: c.id, mode: "emails", emails: [] });
    expect([401, 403, 404]).toContain((await answer(c, ana, "Waggle")).status);
    expect([401, 403, 404]).toContain((await call(`/api/cases/${c.id}/state`, { headers: { cookie: ana } })).status);
    const owner = await call(`/api/cases/${c.id}/comments`, { headers: c.auth });
    expect(owner.status).toBe(200);
  });

  it("a new case in emails mode still needs one email", async () => {
    const me = await newUser(call, E);
    const res = await call("/api/cases", { method: "POST", headers: me.bearer, body: JSON.stringify({ title: "Name", owner_key_hash: await sha256Hex("k-" + crypto.randomUUID()), ask: ASK, mode: "emails", emails: [] }) });
    expect(res.status).toBe(400);
  });

  it("personal links accept the removal of the last person, and the picks stay", async () => {
    const c = await newCase({ people: ["Ashiv"] });
    const ashiv = await open(c.links[0].url);
    expect((await answer(c, ashiv, "Waggle")).status).toBe(201);
    expect((await patch(c, { remove_people: ["Ashiv"] })).status).toBe(200);
    expect([401, 403, 404]).toContain((await answer(c, ashiv, "Knock")).status);
    expect((await fetched(c)).answers).toHaveLength(1);
  });
});
