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

// WAG-428: change the access of a live share and remove a person. (Copy of the WAG-426 setup.) WAG-420: a person answers on the shared page. The answer comes from the relay over the same fetch as the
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

const personal = { mode: "link", answer_mode: "personal_link", people: ["Ada", "Bo", "Cy"] };

async function quiet(inbox: { connections: string[][] }): Promise<void> {
  // The agent got no message: polls for a while and checks that nothing came.
  await new Promise((r) => setTimeout(r, 400));
  expect(inbox.connections.flat().filter((l) => l.includes("the human answered"))).toHaveLength(0);
}


const linksIn = (secrets: MemorySecretStore, relayId: string): string[] => {
  const raw = secrets.get(`relay-links.${relayId}`);
  return raw ? (JSON.parse(raw) as { name: string }[]).map((l) => l.name) : [];
};
const wakes = (inbox: { connections: string[][] }) => inbox.connections.flat().filter((l) => l.includes("the human answered")).length;

describe("change who has access on a live share (WAG-428)", () => {
  test("removing the last waiting reviewer meets the rule once: the reply is made and the agent wakes once", async () => {
    const { store, relay, relayId, inbox, rpc, caseId, secrets } = await setup({ ...personal, reviewers: ["Ada", "Bo"], decision_rule: "all" });
    relay.answer(relayId, { token: relay.tokenOf(relayId, "Ada") }, { option: "Compact", at: 100 });
    await rpc.request("sharing.refresh", { case_id: caseId });
    expect(store.getCase(caseId)!.replies).toHaveLength(0);
    expect(linksIn(secrets, relayId).sort()).toEqual(["Ada", "Bo", "Cy"]);

    const done = await rpc.request("sharing.update", { case_id: caseId, mode: "link", remove_people: ["Bo"] });
    expect(done.error).toBeUndefined();
    // The update itself checks the rule again: no wait for the next poll.
    const detail = store.getCase(caseId)!;
    expect(detail.replies).toHaveLength(1);
    expect(detail.replies[0]!.answered_by?.name).toBe("Ada");
    expect(store.getRelayShare(caseId)!.reviewers).toEqual(["ada"]);
    await until(() => wakes(inbox) === 1);
    await rpc.request("sharing.refresh", { case_id: caseId });
    expect(store.getCase(caseId)!.replies).toHaveLength(1);
    expect(wakes(inbox)).toBe(1);
    // The link of Bo is gone from the relay and from the Keychain. The others stay.
    expect(relay.tokenOf(relayId, "Bo")).toBeUndefined();
    expect(linksIn(secrets, relayId).sort()).toEqual(["Ada", "Cy"]);
    const state = (await rpc.request("sharing.get", { case_id: caseId })).result as { share: { links: { name: string }[] }; answers: { author_name: string }[] };
    expect(state.share.links.map((l) => l.name).sort()).toEqual(["Ada", "Cy"]);
    expect(state.answers.map((a) => a.author_name)).toEqual(["Ada"]);
  });

  test("removing a signed-in reviewer who has not picked meets the rule, and the case keeps its one url", async () => {
    const { store, relay, relayId, rpc, caseId } = await setup({ mode: "emails", emails: ["ana@example.com", "bo@example.com"], reviewers: ["ana@example.com", "bo@example.com"], decision_rule: "all" });
    const url = store.getRelayShare(caseId)!.url;
    expect(relay.answer(relayId, { email: "ana@example.com" }, { option: "Compact", at: 100 })).toBe(201);
    await rpc.request("sharing.refresh", { case_id: caseId });
    expect(store.getCase(caseId)!.replies).toHaveLength(0);
    const done = await rpc.request("sharing.update", { case_id: caseId, mode: "emails", emails: ["ana@example.com"] });
    expect(done.error).toBeUndefined();
    expect(store.getCase(caseId)!.replies).toHaveLength(1);
    expect(store.getRelayShare(caseId)!.url).toBe(url);
    expect(store.getRelayShare(caseId)!.relay_id).toBe(relayId);
  });

  test("a removed reviewer who picked leaves the count and the pick stays with the name", async () => {
    const { store, relay, relayId, rpc, caseId } = await setup({ ...personal, reviewers: ["Ada", "Bo"], decision_rule: "all" });
    relay.answer(relayId, { token: relay.tokenOf(relayId, "Ada") }, { option: "Compact", at: 100 });
    await rpc.request("sharing.refresh", { case_id: caseId });
    const r3 = await rpc.request("sharing.update", { case_id: caseId, mode: "link", remove_people: ["Ada"] });
    expect(r3.error).toBeUndefined();
    expect(store.getCase(caseId)!.replies).toHaveLength(0);
    const state = (await rpc.request("sharing.get", { case_id: caseId })).result as { answers: { author_name: string }[]; review: { state: string; reviewers: { name: string }[] } };
    expect(state.answers.map((a) => a.author_name)).toEqual(["Ada"]);
    expect(state.review.state).toBe("pending");
    expect(state.review.reviewers.map((r) => r.name)).toEqual(["Bo"]);
  });

  test("going to Personal links keeps a new link for each person in the Keychain, and going away deletes them", async () => {
    const { store, relay, relayId, rpc, caseId, secrets } = await setup({ mode: "emails", emails: ["ana@example.com"] });
    expect(linksIn(secrets, relayId)).toEqual([]);
    const to = await rpc.request("sharing.update", { case_id: caseId, mode: "link", answer_mode: "personal_link", people: ["Ada", "Bo"] });
    expect(to.error).toBeUndefined();
    expect(linksIn(secrets, relayId).sort()).toEqual(["Ada", "Bo"]);
    expect(store.getRelayShare(caseId)!.answer_mode).toBe("personal_link");
    // A pick made on a link stays after the switch.
    relay.answer(relayId, { token: relay.tokenOf(relayId, "Ada") }, { option: "Detailed", at: 100 });
    await rpc.request("sharing.refresh", { case_id: caseId });
    const away = await rpc.request("sharing.update", { case_id: caseId, mode: "link", answer_mode: "signed_in" });
    expect(away.error).toBeUndefined();
    expect(linksIn(secrets, relayId)).toEqual([]);
    expect(relay.tokenOf(relayId, "Ada")).toBeUndefined();
    const state = (await rpc.request("sharing.get", { case_id: caseId })).result as { share: { links?: unknown[] }; answers: { author_name: string }[] };
    expect(state.share.links ?? []).toEqual([]);
    expect(state.answers.map((a) => a.author_name)).toEqual(["Ada"]);
  });

  test("only a share with personal links has a link to cancel", async () => {
    const { rpc, caseId } = await setup({ mode: "link" });
    const res = await rpc.request("sharing.update", { case_id: caseId, mode: "link", remove_people: ["Ada"] });
    expect(res.error).toBeDefined();
  });
});
