import { afterEach, describe, expect, test } from "bun:test";
import { Database } from "bun:sqlite";
import { mkdirSync } from "node:fs";
import { join } from "node:path";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { RelaySharing } from "../src/connectors/relay";
import { MemorySecretStore } from "../src/connectors/secrets";
import { EventBus } from "../src/events";
import type { RpcServer } from "../src/server";
import { startRpcServer } from "../src/server";
import { Store } from "../src/store";
import pkg from "../package.json" with { type: "json" };
import { FakeRelay } from "./fake-relay";
import { rmrf, rpcConnect, tmpHome, type RpcClient } from "./helpers";

// WAG-420: a person answers on the shared page. The answer comes from the relay over the same fetch as the
// comments, becomes a reply on the case with who answered, and wakes the agent like an answer in the app.
// Fake inbox and fake relay on localhost, a temporary KNOCK_HOME: no real service.

const TOKEN = "tok-SECRET-0123456789";
process.env.KNOCK_AUTO_NUDGE_MS = "50";

const question = {
  kind: "question",
  title: "Pick a layout",
  need: "Pick a layout",
  why: "I cannot decide",
  recommendation: "a",
  recommendation_why: "It is the default",
  options: [
    { id: "a", label: "Compact" },
    { id: "b", label: "Detailed" },
  ],
};

const homes: string[] = [];
const servers: RpcServer[] = [];
const clients: Client[] = [];
const transports: StdioClientTransport[] = [];
const rpcs: RpcClient[] = [];
const stops: (() => void)[] = [];

afterEach(async () => {
  for (const t of transports.splice(0)) await t.close().catch(() => {});
  for (const c of clients.splice(0)) await c.close().catch(() => {});
  for (const c of rpcs.splice(0)) c.close();
  for (const s of stops.splice(0)) s();
  for (const s of servers.splice(0)) {
    try {
      s.stop();
    } catch {
      // Already stopped.
    }
  }
  for (const h of homes.splice(0)) rmrf(h);
});

function fakeInbox(dir: string) {
  const path = join(dir, "inbox.sock");
  const connections: string[][] = [];
  const server = Bun.listen<{ index: number; buffer: string }>({
    unix: path,
    socket: {
      open(socket) {
        connections.push([]);
        socket.data = { index: connections.length - 1, buffer: "" };
      },
      data(socket, data) {
        socket.data.buffer += data.toString("utf8");
        let nl: number;
        while ((nl = socket.data.buffer.indexOf("\n")) >= 0) {
          connections[socket.data.index]!.push(socket.data.buffer.slice(0, nl));
          socket.data.buffer = socket.data.buffer.slice(nl + 1);
        }
      },
      close() {},
      error() {},
    },
  });
  stops.push(() => server.stop(true));
  return { path, connections };
}

async function setup(share: Record<string, unknown>, ask: Record<string, unknown> = question) {
  const home = tmpHome();
  homes.push(home);
  const cwd = join(home, "work");
  mkdirSync(cwd, { recursive: true });
  const relay = new FakeRelay();
  stops.push(() => relay.stop());
  const bus = new EventBus();
  const store = new Store(new Database(join(home, "knock.db")), home, bus);
  const secrets = new MemorySecretStore();
  secrets.set("relay-device", relay.issueToken());
  const sharing = new RelaySharing({ store, bus, secrets, baseUrl: relay.baseUrl, pollMs: 3_600_000, log: () => {} });
  sharing.start();
  stops.push(() => sharing.stop());
  servers.push(startRpcServer({ socketPath: join(home, "knock.sock"), store, bus, version: pkg.version, relay: sharing }));
  const inbox = fakeInbox(home);
  const transport = new StdioClientTransport({
    command: process.execPath,
    args: [join(import.meta.dir, "..", "src", "index.ts"), "mcp"],
    env: {
      KNOCK_HOME: home,
      CLAUDE_CODE_SESSION_ID: "sess-answer",
      KNOCK_ASK_WAIT_MS: "400",
      CLAUDE_CODE_MESSAGING_SOCKET: inbox.path,
      CLAUDE_CODE_MESSAGING_TOKEN: TOKEN,
      KNOCK_SHIM_TEST_PARENT_EXE: "/fake/claude/versions/2.1.285",
    },
    cwd,
    stderr: "pipe",
  });
  const client = new Client({ name: "knock-test", version: "0.0.0" }, { capabilities: {} });
  await client.connect(transport);
  transports.push(transport);
  clients.push(client);
  const asked = await client.callTool({ name: "waggle_ask", arguments: ask });
  const caseId = textOf(asked).match(/case_id":"(c_[^"]+)"/)![1]!;
  const rpc = await rpcConnect(join(home, "knock.sock"));
  rpcs.push(rpc);
  await rpc.request("sharing.set_enabled", { enabled: true });
  const shared = await rpc.request("sharing.start", { case_id: caseId, ...share });
  expect(shared.error).toBeUndefined();
  return { store, bus, secrets, home, relay, inbox, client, rpc, caseId, shared, relayId: store.getRelayShare(caseId)!.relay_id };
}

function textOf(result: Awaited<ReturnType<Client["callTool"]>>): string {
  if (!("content" in result)) return "";
  return (result.content as { type: string; text?: string }[])
    .filter((c) => c.type === "text")
    .map((c) => c.text ?? "")
    .join("\n");
}

async function until(fn: () => boolean, ms = 5000): Promise<void> {
  const start = Date.now();
  while (!fn()) {
    if (Date.now() - start > ms) throw new Error("condition not met in time");
    await new Promise((r) => setTimeout(r, 20));
  }
}

const personal = { mode: "link", answer_mode: "personal_link", people: ["Ada", "Bo"] };

describe("a guest answer from the shared page", () => {
  test("a personal-link pick becomes a reply on the case, says who answered, and wakes the agent", async () => {
    const { store, relay, relayId, inbox, rpc, caseId, client, shared } = await setup(personal);
    // The links come back once, in memory, one per name.
    const share = (shared.result as { share: { answer_mode: string; links: { name: string; url: string }[] } }).share;
    expect(share.answer_mode).toBe("personal_link");
    expect(share.links.map((l) => l.name)).toEqual(["Ada", "Bo"]);
    expect(share.links[0]!.url).toContain(`/p/${relayId}/`);
    expect(store.listRelayShares()[0]!.answer_mode).toBe("personal_link");

    expect(relay.answer(relayId, { token: relay.tokenOf(relayId, "Ada") }, { option: "Compact" })).toBe(201);
    await rpc.request("sharing.refresh", { case_id: caseId });

    const detail = store.getCase(caseId)!;
    expect(detail.replies).toHaveLength(1);
    const reply = detail.replies[0]!;
    expect(reply.choice).toBe("a");
    expect(reply.outcome).toBe("decide");
    expect(reply.answered_by).toEqual({ name: "Ada", kind: "person" });
    expect(detail.case.status).not.toBe("needs_you");

    // The agent wakes as for an answer in the app, and waggle_check says who answered.
    await until(() => inbox.connections.length === 1 && inbox.connections[0]!.length === 2);
    expect(JSON.parse(inbox.connections[0]![1]!).message.content).toBe(
      `Waggle: the human answered "Pick a layout". Call waggle_check with case_id ${caseId} now.`,
    );
    const text = textOf(await client.callTool({ name: "waggle_check", arguments: { case_id: caseId } }));
    expect(text).toContain("Choice: a (Compact)");
    expect(text).toContain("Answered by: Ada (personal link");
  });

  test("a written reply is kept as the message, and a second answer never overwrites the first", async () => {
    const { store, relay, relayId, rpc, caseId } = await setup(personal);
    const ada = relay.tokenOf(relayId, "Ada");
    const bo = relay.tokenOf(relayId, "Bo");
    relay.answer(relayId, { token: ada }, { body: "Go compact, but keep the table", at: 100 });
    relay.answer(relayId, { token: bo }, { option: "Detailed", at: 200 });
    await rpc.request("sharing.refresh", { case_id: caseId });
    await rpc.request("sharing.refresh", { case_id: caseId });

    const replies = store.getCase(caseId)!.replies;
    expect(replies).toHaveLength(1);
    expect(replies[0]!.message).toBe("Go compact, but keep the table");
    expect(replies[0]!.choice).toBeUndefined();
    expect(replies[0]!.answered_by?.name).toBe("Ada");

    // Both answers are kept with name and time; only the first made the reply.
    const state = (await rpc.request("sharing.get", { case_id: caseId })).result as {
      answers: { author_name: string; option: string | null; body: string | null; created_at: string; decided: boolean }[];
    };
    expect(state.answers.map((a) => [a.author_name, a.option, a.decided])).toEqual([
      ["Ada", null, true],
      ["Bo", "Detailed", false],
    ]);
    expect(state.answers.every((a) => Number.isFinite(Date.parse(a.created_at)))).toBe(true);
  });

  test("a signed-in answer shows the account name; Only people invited is the default", async () => {
    const { store, relay, relayId, rpc, caseId, shared } = await setup({ mode: "emails", emails: ["bo@example.test"] });
    expect((shared.result as { share: { answer_mode: string } }).share.answer_mode).toBe("signed_in");
    // A person who is not on the list is refused by the relay, so nothing reaches the daemon.
    expect(relay.answer(relayId, { email: "eve@example.test" }, { option: "Detailed" })).toBe(403);
    expect(relay.answer(relayId, { email: "bo@example.test" }, { option: "Detailed" })).toBe(201);
    await rpc.request("sharing.refresh", { case_id: caseId });
    const reply = store.getCase(caseId)!.replies[0]!;
    expect(reply.choice).toBe("b");
    expect(reply.answered_by).toEqual({ name: "bo", kind: "member", email: "bo@example.test" });
  });

  test("the ordinary reply path is unchanged: an answer in the app has no answered_by", async () => {
    const { store, rpc, caseId } = await setup({ mode: "link" });
    await rpc.request("reply.submit", { case_id: caseId, idempotency_key: "app-1", choice: "a", intent: "decision", comments: [], captures: [] });
    expect(store.getCase(caseId)!.replies[0]!.answered_by).toBeUndefined();
  });
});

const multi = {
  kind: "question",
  title: "Two decisions",
  need: "Two decisions",
  why: "I cannot decide",
  items: [
    { id: "layout", question: "Which layout?", options: [{ id: "a", label: "Compact", title: "Compact" }, { id: "b", label: "Detailed", title: "Detailed" }], recommendation: "a", recommendation_why: "It is the default" },
    { id: "when", question: "When do we ship?", options: [{ id: "mon", label: "Ship on Monday", title: "Monday" }, { id: "fri", label: "Ship on Friday", title: "Friday" }] },
  ],
};

describe("a shared case with several items", () => {
  test("the relay gets each item, and one page answer fills item_answers like an answer in the app", async () => {
    const { store, relay, relayId, rpc, caseId } = await setup(personal, multi);
    const sent = relay.askOf(relayId) as { items?: { id: string; need: string; recommendation?: string; options?: { title: string }[] }[] } | undefined;
    expect(sent?.items?.map((i) => i.id)).toEqual(["layout", "when"]);
    expect(sent?.items?.[0]).toMatchObject({ need: "Which layout?", recommendation: "It is the default" });
    expect(sent?.items?.[1]?.options?.map((o) => o.title)).toEqual(["Monday", "Friday"]);

    const ada = relay.tokenOf(relayId, "Ada");
    expect(relay.answer(relayId, { token: ada }, { items: [{ item_id: "layout", option: "Detailed" }, { item_id: "when", option: "Friday", body: "after QA" }] })).toBe(201);
    await rpc.request("sharing.refresh", { case_id: caseId });

    const reply = store.getCase(caseId)!.replies[0]!;
    expect(reply.outcome).toBe("decide");
    expect(reply.answered_by).toEqual({ name: "Ada", kind: "person" });
    expect(reply.item_answers).toEqual([
      { item_id: "layout", choice: "b" },
      { item_id: "when", choice: "fri", note: "after QA" },
    ]);
    const state = (await rpc.request("sharing.get", { case_id: caseId })).result as { answers: { body: string | null; decided: boolean }[] };
    expect(state.answers[0]!.decided).toBe(true);
    expect(state.answers[0]!.body).toBe("Which layout?: Detailed; When do we ship?: Friday. after QA");
  });

  test("a single ask sends no items", async () => {
    const { relay, relayId } = await setup(personal);
    expect((relay.askOf(relayId) as { items?: unknown }).items).toBeUndefined();
  });
});

describe("personal links in the Keychain", () => {
  test("Copy link still works after a restart, and the links are not in knock.db", async () => {
    const { store, bus, secrets, relay, home, rpc, caseId, shared, relayId } = await setup(personal);
    const links = (shared.result as { share: { links: { name: string; url: string }[] } }).share.links;
    expect(links).toHaveLength(2);
    // The links sit in the (fake) Keychain, next to the owner key, and nowhere else.
    expect(secrets.get(`relay-links.${relayId}`)).toContain(links[0]!.url);
    for (const file of [join(home, "knock.db")]) {
      expect(new TextDecoder("latin1").decode(await Bun.file(file).arrayBuffer())).not.toContain(links[0]!.url);
    }
    // A new daemon on the same database and the same Keychain.
    const again = new RelaySharing({ store, bus, secrets, baseUrl: relay.baseUrl, pollMs: 3_600_000, log: () => {} });
    stops.push(() => again.stop());
    expect(again.state(caseId).share?.links).toEqual(links);
    await rpc.request("sharing.refresh", { case_id: caseId });
  });

  test("Stop sharing removes the links from the Keychain", async () => {
    const { secrets, rpc, caseId, relayId } = await setup(personal);
    expect(secrets.get(`relay-links.${relayId}`)).not.toBeNull();
    const res = await rpc.request("sharing.stop", { case_id: caseId });
    expect(res.error).toBeUndefined();
    expect(secrets.get(`relay-links.${relayId}`)).toBeNull();
    expect(secrets.get(`relay-owner.${relayId}`)).toBeNull();
  });
});
