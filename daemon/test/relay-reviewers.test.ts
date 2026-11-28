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

// WAG-426: reviewers and the rule. (Copy of the WAG-420 setup.) WAG-420: a person answers on the shared page. The answer comes from the relay over the same fetch as the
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

describe("reviewers and the rule that makes the decision (WAG-426)", () => {
  test("with All reviewers the agent stays asleep after the first review and wakes after the second", async () => {
    const { store, relay, relayId, inbox, rpc, caseId, client } = await setup({ ...personal, reviewers: ["Ada", "Bo"], decision_rule: "all" });
    expect(store.getRelayShare(caseId)!.reviewers).toEqual(["ada", "bo"]);

    expect(relay.answer(relayId, { token: relay.tokenOf(relayId, "Ada") }, { option: "Compact", at: 100 })).toBe(201);
    await rpc.request("sharing.refresh", { case_id: caseId });
    expect(store.getCase(caseId)!.replies).toHaveLength(0);
    expect(store.getCase(caseId)!.case.status).toBe("needs_you");
    await quiet(inbox);
    expect(textOf(await client.callTool({ name: "waggle_check", arguments: { case_id: caseId } }))).toContain("pending");
    const mid = (await rpc.request("sharing.get", { case_id: caseId })).result as { review: { state: string; reviewers: { name: string; option: string | null }[] } };
    expect(mid.review.state).toBe("pending");
    expect(mid.review.reviewers.map((r) => [r.name, r.option])).toEqual([["Ada", "Compact"], ["Bo", null]]);

    expect(relay.answer(relayId, { token: relay.tokenOf(relayId, "Bo") }, { option: "Compact", at: 200 })).toBe(201);
    await rpc.request("sharing.refresh", { case_id: caseId });
    const detail = store.getCase(caseId)!;
    expect(detail.replies).toHaveLength(1);
    expect(detail.replies[0]!.choice).toBe("a");
    expect(detail.case.status).not.toBe("needs_you");
    await until(() => inbox.connections.length === 1 && inbox.connections[0]!.length === 2);
    expect(textOf(await client.callTool({ name: "waggle_check", arguments: { case_id: caseId } }))).toContain("Choice: a (Compact)");
  });

  test("with All reviewers and the same option the agent reads every reviewer's name, pick and note", async () => {
    const { relay, relayId, rpc, caseId, client } = await setup({ ...personal, reviewers: ["Ada", "Bo"], decision_rule: "all" });
    relay.answer(relayId, { token: relay.tokenOf(relayId, "Ada") }, { option: "Compact", body: "but fix the typo", at: 100 });
    relay.answer(relayId, { token: relay.tokenOf(relayId, "Bo") }, { option: "Compact", at: 200 });
    await rpc.request("sharing.refresh", { case_id: caseId });
    const text = textOf(await client.callTool({ name: "waggle_check", arguments: { case_id: caseId } }));
    expect(text).toContain("Choice: a (Compact)");
    expect(text).toContain("Ada: Compact. but fix the typo");
    expect(text).toContain("Bo: Compact");
  });

  test("with Any one reviewer the first review decides, and a pick from someone who is not a reviewer does not count", async () => {
    const { store, relay, relayId, rpc, caseId } = await setup({ ...personal, reviewers: ["Ada", "Bo"], decision_rule: "any" });
    relay.answer(relayId, { token: relay.tokenOf(relayId, "Cy") }, { option: "Detailed", at: 50 });
    await rpc.request("sharing.refresh", { case_id: caseId });
    expect(store.getCase(caseId)!.replies).toHaveLength(0);
    relay.answer(relayId, { token: relay.tokenOf(relayId, "Bo") }, { option: "Compact", at: 100 });
    await rpc.request("sharing.refresh", { case_id: caseId });
    const replies = store.getCase(caseId)!.replies;
    expect(replies).toHaveLength(1);
    expect(replies[0]!.answered_by?.name).toBe("Bo");
  });

  test("with All reviewers and different picks the case stays with the owner as Reviewers disagree, and the agent does not wake", async () => {
    const { store, relay, relayId, inbox, rpc, caseId } = await setup({ ...personal, reviewers: ["Ada", "Bo"], decision_rule: "all" });
    relay.answer(relayId, { token: relay.tokenOf(relayId, "Ada") }, { option: "Compact", at: 100 });
    relay.answer(relayId, { token: relay.tokenOf(relayId, "Bo") }, { option: "Detailed", at: 200 });
    await rpc.request("sharing.refresh", { case_id: caseId });
    expect(store.getCase(caseId)!.replies).toHaveLength(0);
    expect(store.getCase(caseId)!.case.status).toBe("needs_you");
    await quiet(inbox);
    const state = (await rpc.request("sharing.get", { case_id: caseId })).result as { review: { state: string; reviewers: { name: string; option: string | null }[] }; answers: { author_name: string; decided: boolean }[] };
    expect(state.review.state).toBe("disagree");
    expect(state.review.reviewers.map((r) => [r.name, r.option])).toEqual([["Ada", "Compact"], ["Bo", "Detailed"]]);
    expect(state.answers.map((a) => [a.author_name, a.decided])).toEqual([["Ada", false], ["Bo", false]]);
    // The owner can still decide in the app.
    await rpc.request("reply.submit", { case_id: caseId, idempotency_key: "app-1", choice: "b", intent: "decision", comments: [], captures: [] });
    expect(store.getCase(caseId)!.replies).toHaveLength(1);
  });

  test("with no reviewer the first pick decides, as in WAG-420", async () => {
    const { store, relay, relayId, rpc, caseId } = await setup(personal);
    relay.answer(relayId, { token: relay.tokenOf(relayId, "Ada") }, { option: "Compact", at: 100 });
    await rpc.request("sharing.refresh", { case_id: caseId });
    expect(store.getCase(caseId)!.replies).toHaveLength(1);
    const state = (await rpc.request("sharing.get", { case_id: caseId })).result as { review: { state: string } };
    expect(state.review.state).toBe("none");
  });

  test("an older relay that sends no verdict keeps the first answer decides", async () => {
    const { store, relay, relayId, rpc, caseId } = await setup({ ...personal, reviewers: ["Ada", "Bo"], decision_rule: "all" });
    relay.dropVerdict = true;
    relay.answer(relayId, { token: relay.tokenOf(relayId, "Ada") }, { option: "Compact", at: 100 });
    await rpc.request("sharing.refresh", { case_id: caseId });
    expect(store.getCase(caseId)!.replies).toHaveLength(1);
  });
});
