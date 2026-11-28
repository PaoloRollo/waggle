import { env } from "cloudflare:workers";
import { describe, expect, it } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { newUser } from "./helpers";

// WAG-426: the owner names reviewers ("Must review") and the rule that makes the decision.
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

type Review = { rule: string; state: string; reviewers: { key: string; name: string; pick: { answer_id: string; option: string | null; created_at: number } | null }[]; deciding_answer_id: string | null } | null;

async function newCase(over: Record<string, unknown>) {
  const key = "owner-key-" + crypto.randomUUID();
  const me = await newUser(call, E);
  const res = await call("/api/cases", {
    method: "POST",
    headers: me.bearer,
    body: JSON.stringify({ title: "Name", owner_key_hash: await sha256Hex(key), ask: ASK, mode: "link", answer_mode: "personal_link", people: ["Ashiv", "Marcel", "Andrea"], ...over }),
  });
  expect(res.status).toBe(201);
  const c = (await res.json()) as { id: string; links: { name: string; url: string }[] };
  const auth = { authorization: `Bearer ${key}` };
  const round = await call(`/api/cases/${c.id}/rounds`, { method: "POST", headers: auth, body: JSON.stringify({ entry: "index.html", files: [{ path: "index.html", body_base64: btoa("<p>Hi</p>") }], ask: ASK }) });
  expect(round.status).toBe(201);
  const cookies: Record<string, string> = {};
  for (const l of c.links) {
    const r = await call(l.url.slice(APP.length), { headers: { origin: APP } });
    cookies[l.name] = cookieOf(r);
  }
  return { id: c.id, auth, me, cookies };
}
type TheCase = Awaited<ReturnType<typeof newCase>>;

const pick = (c: TheCase, who: string, option: string) => call(`/api/cases/${c.id}/answers`, { method: "POST", headers: page(c.cookies[who]), body: JSON.stringify({ option }) });
const fetched = async (c: TheCase) => (await (await call(`/api/cases/${c.id}/comments`, { headers: c.auth })).json()) as { answers: { id: string }[]; review: Review };

describe("who decides, and the rule", () => {
  it("anyone: with no reviewer the first pick decides, as in WAG-420", async () => {
    const c = await newCase({});
    expect((await pick(c, "Ashiv", "Waggle")).status).toBe(201);
    const got = await fetched(c);
    expect(got.review).toMatchObject({ state: "none" });
    expect(got.answers).toHaveLength(1);
  });

  it("selected + all: the case stays pending after the first reviewer, and is met when both pick the same", async () => {
    const c = await newCase({ reviewers: ["Ashiv", "Marcel"], decision_rule: "all" });
    expect((await pick(c, "Ashiv", "Waggle")).status).toBe(201);
    let r = (await fetched(c)).review!;
    expect(r.state).toBe("pending");
    expect(r.rule).toBe("all");
    expect(r.reviewers.map((x) => [x.name, x.pick?.option ?? null])).toEqual([["Ashiv", "Waggle"], ["Marcel", null]]);
    expect(r.deciding_answer_id).toBeNull();
    expect((await pick(c, "Marcel", "Waggle")).status).toBe(201);
    r = (await fetched(c)).review!;
    expect(r.state).toBe("met");
    expect(r.deciding_answer_id).toBeTruthy();
    expect(r.reviewers.every((x) => x.pick !== null)).toBe(true);
  });

  it("selected + all: different picks mean the reviewers disagree, and every pick is kept", async () => {
    const c = await newCase({ reviewers: ["Ashiv", "Marcel"], decision_rule: "all" });
    await pick(c, "Ashiv", "Waggle");
    await pick(c, "Marcel", "Knock");
    const got = await fetched(c);
    expect(got.review!.state).toBe("disagree");
    expect(got.review!.deciding_answer_id).toBeNull();
    expect(got.review!.reviewers.map((x) => x.pick?.option)).toEqual(["Waggle", "Knock"]);
    expect(got.answers).toHaveLength(2);
  });

  it("selected + any: the first reviewer pick decides", async () => {
    const c = await newCase({ reviewers: ["Ashiv", "Marcel"], decision_rule: "any" });
    expect((await fetched(c)).review!.state).toBe("pending");
    await pick(c, "Marcel", "Knock");
    const r = (await fetched(c)).review!;
    expect(r.state).toBe("met");
    expect(r.reviewers.find((x) => x.name === "Marcel")!.pick!.answer_id).toBe(r.deciding_answer_id);
  });

  it("a pick from a person who is not a reviewer is kept and does not count", async () => {
    const c = await newCase({ reviewers: ["Ashiv", "Marcel"], decision_rule: "any" });
    expect((await pick(c, "Andrea", "Knock")).status).toBe(201);
    const got = await fetched(c);
    expect(got.answers).toHaveLength(1);
    expect(got.review!.state).toBe("pending");
  });

  it("a review never overwrites another: a second pick by the same reviewer is refused", async () => {
    const c = await newCase({ reviewers: ["Ashiv", "Marcel"], decision_rule: "all" });
    expect((await pick(c, "Ashiv", "Waggle")).status).toBe(201);
    expect((await pick(c, "Ashiv", "Knock")).status).toBe(409);
    const got = await fetched(c);
    expect(got.answers).toHaveLength(1);
    expect(got.review!.reviewers[0].pick!.option).toBe("Waggle");
  });

  it("the page state tells a reviewer who still has to pick", async () => {
    const c = await newCase({ reviewers: ["Ashiv", "Marcel"], decision_rule: "all" });
    await pick(c, "Ashiv", "Waggle");
    const s = (await (await call(`/api/cases/${c.id}/state`, { headers: { cookie: c.cookies.Ashiv } })).json()) as { viewer: { can_answer: boolean }; review: Review };
    expect(s.review!.state).toBe("pending");
    expect(s.viewer.can_answer).toBe(false);
  });

  it("the page tells a person who is not a reviewer that only the reviewers decide", async () => {
    const c = await newCase({ reviewers: ["Ashiv", "Marcel"], decision_rule: "all" });
    const read = async (who: string) => (await (await call(`/api/cases/${c.id}/state`, { headers: { cookie: c.cookies[who] } })).json()) as { viewer: { can_answer: boolean }; review: { viewer_decides: boolean; reviewers: { name: string; picked: boolean }[] } };
    const andrea = await read("Andrea");
    expect(andrea.viewer.can_answer).toBe(true);
    expect(andrea.review.viewer_decides).toBe(false);
    expect(andrea.review.reviewers.map((r) => r.name)).toEqual(["Ashiv", "Marcel"]);
    expect((await read("Ashiv")).review.viewer_decides).toBe(true);
    // The page says it in plain words, with no em-dash.
    const html = await (await call(`/d/${c.id}`, { headers: { cookie: c.cookies.Andrea } })).text();
    expect(html).toContain("this one. Your pick is kept as a comment for them.");
    expect(html).not.toContain("\u2014");
  });

  it("a reviewer must be on the list of people", async () => {
    const key = "k-" + crypto.randomUUID();
    const me = await newUser(call, E);
    const res = await call("/api/cases", { method: "POST", headers: me.bearer, body: JSON.stringify({ title: "x", owner_key_hash: await sha256Hex(key), mode: "link", answer_mode: "personal_link", people: ["Ashiv"], reviewers: ["Nobody"] }) });
    expect(res.status).toBe(400);
  });

  it("the owner changes the rule with a patch", async () => {
    const c = await newCase({ reviewers: ["Ashiv", "Marcel"], decision_rule: "all" });
    const res = await call(`/api/cases/${c.id}`, { method: "PATCH", headers: c.auth, body: JSON.stringify({ decision_rule: "any" }) });
    expect(res.status).toBe(200);
    await pick(c, "Marcel", "Knock");
    expect((await fetched(c)).review!.state).toBe("met");
  });
});
