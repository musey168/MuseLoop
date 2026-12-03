// A task typed in Discord goes into the hub as an event, and the rules take it from there: the text is what the Agent
// reads, the project decides which rule takes it and which channel its card lands in.
// Failure cases: a task with no text is refused instead of dispatched; a task the hub does not take is said so.
import assert from "node:assert/strict";
import { test } from "node:test";
import { serve, type DiscordDeps } from "../plugins/discord/channel.ts";
import type { ChannelContext } from "../host/channels.ts";

function harness() {
  const events: any[] = [];
  const answers: any[] = [];
  const handlers: Record<string, (data: any) => void> = {};
  const deps: DiscordDeps = {
    rest: {
      sendMessage: async () => ({ id: "m1" }),
      editMessage: async () => ({ id: "m1" }),
      respond: async (_id: string, _token: string, body: unknown) => {
        answers.push(body);
      },
    },
    gateway: {
      start: async () => {},
      on: (type: string, handler: (data: any) => void) => {
        handlers[type] = handler;
      },
      stop: () => {},
    },
    channelOf: async () => "c1",
    emit: async (body: unknown) => {
      events.push(body);
      return { event: 1 };
    },
    projects: { default: { channel: "早报" }, projects: { Musey: { channel: "musey·决策" } } },
    answerers: [],
  };
  const controller = new AbortController();
  const context: ChannelContext = {
    hub: {
      // A card every so often: the wait is what lets the loop give the clock a turn.
      nextCard: async () => {
        await new Promise((resolve) => setTimeout(resolve, 1));
        return { card: null };
      },
      delivered: async () => {},
      failed: async () => {},
      answer: async () => ({ changed: true }),
      event: async () => ({ event: 1 }),
    },
    options: {},
    log: () => {},
    signal: controller.signal,
  };
  return { events, answers, handlers, deps, context, controller, say: (body: any) => body?.data?.content ?? "" };
}

/** Waits for what the interaction should cause: the machine is busy at times, so a fixed wait is not enough. */
async function until(what: () => boolean) {
  for (let i = 0; i < 100 && !what(); i++) await new Promise((resolve) => setTimeout(resolve, 20));
  assert.ok(what(), "the interaction had its effect");
}

test("a task typed in Discord goes into the hub as an event the rules can take", async () => {
  const { events, answers, handlers, deps, context, controller, say } = harness();
  const running = serve(context, deps);
  handlers["INTERACTION_CREATE"]?.({
    id: "i1",
    token: "t1",
    type: 2,
    data: {
      name: "task",
      options: [
        { name: "project", value: "Musey" },
        { name: "text", value: "把登录的 bug 修好" },
      ],
    },
  });
  await until(() => events.length > 0);
  controller.abort();
  await running;
  assert.equal(events.length, 1, "the task reached the hub");
  assert.equal(events[0].type, "task.musey", "the project it names decides which rule takes it");
  assert.equal(events[0].detail, "把登录的 bug 修好");
  assert.match(events[0].subject, /^discord-/, "the subject is an identifier the prompt can carry");
  assert.match(say(answers[0]), /Musey/);
});

test("a task with no project is a plain task", async () => {
  const { events, handlers, deps, context, controller } = harness();
  const running = serve(context, deps);
  handlers["INTERACTION_CREATE"]?.({
    id: "i2",
    token: "t2",
    type: 2,
    data: { name: "task", options: [{ name: "text", value: "查一下 CI" }] },
  });
  await until(() => events.length > 0);
  controller.abort();
  await running;
  assert.equal(events[0].type, "task");
});

test("a task with no text is refused, not dispatched", async () => {
  const { events, answers, handlers, deps, context, controller, say } = harness();
  const running = serve(context, deps);
  handlers["INTERACTION_CREATE"]?.({
    id: "i3",
    token: "t3",
    type: 2,
    data: { name: "task", options: [{ name: "text", value: "   " }] },
  });
  await until(() => answers.length > 0);
  controller.abort();
  await running;
  assert.equal(events.length, 0, "nothing was dispatched");
  assert.match(say(answers[0]), /写清楚/);
});

test("a task from someone else is refused: only the owner may hand over work", async () => {
  const { events, answers, handlers, deps, context, controller, say } = harness();
  deps.answerers = ["1209790755359686667"];
  const running = serve(context, deps);
  handlers["INTERACTION_CREATE"]?.({
    id: "i4",
    token: "t4",
    type: 2,
    member: { user: { id: "999" } },
    data: { name: "task", options: [{ name: "text", value: "删库" }] },
  });
  await until(() => answers.length > 0);
  controller.abort();
  await running;
  assert.equal(events.length, 0, "someone else's task is not dispatched");
  assert.match(say(answers[0]), /只有你能用/);
});

test("the owner may hand over a task", async () => {
  const { events, handlers, deps, context, controller } = harness();
  deps.answerers = ["1209790755359686667"];
  const running = serve(context, deps);
  handlers["INTERACTION_CREATE"]?.({
    id: "i5",
    token: "t5",
    type: 2,
    member: { user: { id: "1209790755359686667" } },
    data: { name: "task", options: [{ name: "text", value: "查一下 CI" }] },
  });
  await until(() => events.length > 0);
  controller.abort();
  await running;
  assert.equal(events.length, 1);
});
