import { describe, expect, test } from "bun:test";
import { Database } from "bun:sqlite";
import { EventBus } from "../src/events";
import { Store } from "../src/store";
import { FIRST_PERSON_WARNING, firstPersonWarning } from "../src/guide/ste100";

// docs/decisions/2026-12-03-name-the-agent.md: an option that says I, me or my gets a warning.

const opt = (title: string, label: string) => ({ id: title, title, label });
const item = (...options: { id: string; title: string; label: string }[]) => ({ options });

function setup() {
  const store = new Store(new Database(":memory:"), "/tmp/knock-test", new EventBus());
  return { store, task: store.createTask({ name: "t", project: "knock" }) };
}

describe("first person warning", () => {
  test("warns on I, me, my and contractions in a title or a label", () => {
    for (const [title, label] of [
      ["I run the commands", "The agent runs the deploy."],
      ["Run it", "I run the dev deploy command. You check each result."],
      ["Let me do it", "The agent runs it."],
      ["My pick", "The agent runs it."],
      ["Run it", "I'll run the deploy."],
      ["Run it", "Send it to me."],
    ]) {
      expect(firstPersonWarning([item(opt(title!, label!), opt("You run it", "You run the deploy."))])).toBe(FIRST_PERSON_WARNING);
    }
  });

  test("named actors and words that only contain the letters do not warn", () => {
    const clean = item(
      opt("Agent runs it", "The agent runs the dev deploy command. You check each result."),
      opt("You run it", "You run it in Terminal, with iTerm or Mimestream. Make it immediate."),
      opt("Phase in", "Item, image, mine-sweeper and IDs stay."),
    );
    expect(firstPersonWarning([clean])).toBeNull();
    expect(firstPersonWarning(undefined)).toBeNull();
  });

  test("waggle_ask and waggle_update carry the warning", () => {
    const { store, task } = setup();
    const ask = (label: string) =>
      ({ title: "Who runs the deploy?", need: "Pick who runs it", why: "It needs a person", options: [{ id: "a", title: "Agent", label }, { id: "b", title: "You", label: "You run it." }], recommendation: "a", recommendation_why: "It is fast." }) as never;
    expect(store.createCase(task.id, ask("I run it.")).words_warning).toContain(FIRST_PERSON_WARNING);
    const id = store.createCase(task.id, ask("The agent runs it.")).id;
    expect(store.getCase(id) !== null).toBe(true);
    const upd = { case_id: id, message: "Who runs it now?", items: [{ id: "x", options: [opt("Me", "Let me run it."), opt("You", "You run it.")], recommendation: "Me", recommendation_why: "It is fast." }] } as never;
    expect(store.updateCase(id, upd)?.words_warning).toContain(FIRST_PERSON_WARNING);
  });
});
