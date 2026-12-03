// A task typed in Discord goes into the hub as an event, and the rules take it from there: the text is what the Agent
// reads, the project decides which rule takes it and which channel its card lands in. A picture in a message is put
// on this machine, so the Agent can look at it.
// Failure cases: a task with no text is refused instead of dispatched; a task the hub does not take is said so; a
// message with a picture is dropped because it has no words; the picture is never on this machine; a picture that
// cannot be fetched takes the message with it.
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { serve, type DiscordDeps } from "../plugins/discord/channel.ts";
import type { ChannelContext } from "../host/channels.ts";

function harness() {
  const events: any[] = [];
  const answers: any[] = [];
  const cards: any[] = [];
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
        return { card: cards.shift() ?? null };
      },
      delivered: async () => {},
      failed: async () => {},
      answer: async () => ({ changed: true }),
      event: async () => ({ event: 1 }),
    },
    owner: {
      state: async () => ({
        cards: [{ id: 7, title: "要不要删" }],
        totals: { running: 1, queued: 2, doneToday: 3 },
        spending: {
          today: { rounds: 1, tokens: 1000, cached: 0, cost: 0.02, missingTokens: 0, missingCost: 0 },
          week: { rounds: 2, tokens: 2000, cached: 0, cost: 0.04, missingTokens: 0, missingCost: 0 },
        },
      }),
      why: async () => [],
      ruleRuns: async () => ({ runs: [] }),
      pause: async () => ({ ok: true }),
      resume: async () => ({ ok: true }),
      run: async () => ({ run: 9 }),
    },
    options: {},
    log: () => {},
    signal: controller.signal,
  };
  return { events, answers, cards, handlers, deps, context, controller, say: (body: any) => body?.data?.content ?? "" };
}

/** Waits for what the interaction should cause: the machine is busy at times, so a fixed wait is not enough. */
async function until(what: () => boolean) {
  for (let i = 0; i < 100 && !what(); i++) await new Promise((resolve) => setTimeout(resolve, 20));
  return what();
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
  const came = await until(() => events.length > 0);
  controller.abort();
  await running;
  assert.ok(came, "the interaction had its effect");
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
  const came = await until(() => events.length > 0);
  controller.abort();
  await running;
  assert.ok(came, "the interaction had its effect");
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
  const came = await until(() => answers.length > 0);
  controller.abort();
  await running;
  assert.ok(came, "the interaction had its effect");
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
  const came = await until(() => answers.length > 0);
  controller.abort();
  await running;
  assert.ok(came, "the interaction had its effect");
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
  const came = await until(() => events.length > 0);
  controller.abort();
  await running;
  assert.ok(came, "the interaction had its effect");
  assert.equal(events.length, 1);
});

test("a message in a project's chat channel is work for the Agent", async () => {
  const { events, handlers, deps, context, controller } = harness();
  deps.rest.getChannel = async () => ({ name: "museloop·对话" });
  deps.projects = {
    default: { channel: "早报" },
    projects: { "MuseLoop 对话": { channel: "museloop·对话", type: "museloop", chat: true } },
  };
  const running = serve(context, deps);
  handlers["MESSAGE_CREATE"]?.({
    id: "m1",
    channel_id: "c1",
    author: { id: "1209790755359686667" },
    content: "把 CI 挂掉的那两个 job 看看",
  });
  const came = await until(() => events.length > 0);
  controller.abort();
  await running;
  assert.ok(came, "the interaction had its effect");
  assert.equal(events[0].type, "chat.museloop", "the channel says which project it is");
  assert.equal(events[0].detail, "把 CI 挂掉的那两个 job 看看");
});

test("a message that names the bot is work for it, wherever it is written", async () => {
  const { events, handlers, deps, context, controller } = harness();
  deps.botId = "1577944773082218507";
  deps.rest.getChannel = async () => ({ name: "随手问" });
  const running = serve(context, deps);
  handlers["MESSAGE_CREATE"]?.({
    id: "m2",
    channel_id: "c2",
    author: { id: "1209790755359686667" },
    content: "<@1577944773082218507> 看看今天的 CI",
    mentions: [{ id: "1577944773082218507" }],
  });
  const came = await until(() => events.length > 0);
  controller.abort();
  await running;
  assert.ok(came, "the interaction had its effect");
  assert.equal(events[0].type, "chat");
  assert.match(events[0].detail, /看看今天的 CI/);
});

test("a message from someone else is not work for the Agent", async () => {
  const { events, handlers, deps, context, controller } = harness();
  deps.answerers = ["1209790755359686667"];
  deps.rest.getChannel = async () => ({ name: "museloop·对话" });
  deps.projects = {
    default: { channel: "早报" },
    projects: { "MuseLoop 对话": { channel: "museloop·对话", type: "museloop", chat: true } },
  };
  const running = serve(context, deps);
  handlers["MESSAGE_CREATE"]?.({
    id: "m3",
    channel_id: "c1",
    author: { id: "999" },
    content: "把生产环境的数据删了",
  });
  await new Promise((resolve) => setTimeout(resolve, 60));
  controller.abort();
  await running;
  assert.equal(events.length, 0, "only the owner may hand over work");
});

test("the bot's own messages are not work for the Agent", async () => {
  const { events, handlers, deps, context, controller } = harness();
  deps.rest.getChannel = async () => ({ name: "museloop·对话" });
  deps.projects = {
    default: { channel: "早报" },
    projects: { "MuseLoop 对话": { channel: "museloop·对话", type: "museloop", chat: true } },
  };
  const running = serve(context, deps);
  handlers["MESSAGE_CREATE"]?.({
    id: "m4",
    channel_id: "c1",
    author: { id: "1577944773082218507", bot: true },
    content: "做完了",
  });
  await new Promise((resolve) => setTimeout(resolve, 60));
  controller.abort();
  await running;
  assert.equal(events.length, 0);
});

test("/status tells the owner what waits for them and what it cost", async () => {
  const { answers, handlers, deps, context, controller, say } = harness();
  const running = serve(context, deps);
  handlers["INTERACTION_CREATE"]?.({ id: "s1", token: "t", type: 2, data: { name: "status" } });
  const came = await until(() => answers.length > 0);
  controller.abort();
  await running;
  assert.ok(came, "the interaction had its effect");
  const said = say(answers[0]);
  assert.match(said, /等你拍板 1 张/);
  assert.match(said, /#7 要不要删/);
  assert.match(said, /今天做完 3/);
});

test("/run starts a rule right away", async () => {
  const { answers, handlers, deps, context, controller, say } = harness();
  const running = serve(context, deps);
  handlers["INTERACTION_CREATE"]?.({
    id: "r1",
    token: "t",
    type: 2,
    data: { name: "run", options: [{ name: "rule", value: "早报" }] },
  });
  const came = await until(() => answers.length > 0);
  controller.abort();
  await running;
  assert.ok(came, "the interaction had its effect");
  assert.match(say(answers[0]), /「早报」排上了：第 9 轮/);
});

test("a card names the people who may answer, so a phone that only hears mentions hears it", async () => {
  const { events, cards, handlers, deps, context, controller } = harness();
  deps.answerers = ["1209790755359686667"];
  deps.rest.getChannel = async () => ({ name: "museloop·对话" });
  deps.projects = {
    default: { channel: "早报" },
    projects: { "MuseLoop 对话": { channel: "museloop·对话", type: "museloop", chat: true } },
  };
  cards.push({
    id: 12,
    kind: "fyi",
    title: "CI 跑完了",
    text: "两个 job 挂了",
    options: [],
    recommend: 0,
    state: "open",
    choice: null,
    answer: null,
    result: null,
    rule: "Discord 对话：MuseLoop",
    tags: ["MuseLoop 对话"],
    link: "",
    version: 1,
  });
  const sent: any[] = [];
  deps.rest.sendMessage = async (_channel: string, body: unknown) => {
    sent.push(body);
    return { id: "m9" };
  };
  const running = serve(context, deps);
  handlers["MESSAGE_CREATE"]?.({
    id: "m9",
    channel_id: "c1",
    author: { id: "1209790755359686667" },
    content: "看看 CI",
  });
  await until(() => events.length > 0);
  await until(() => sent.length > 0);
  controller.abort();
  await running;
  const card = sent[0];
  assert.ok(card, "the card was sent");
  assert.equal(card.content, "<@1209790755359686667>", "the card names who may answer");
  assert.deepEqual(card.allowed_mentions, { parse: ["users"] }, "only people are named, never @everyone");
});

test("a message that was taken in gets a mark, so nobody waits in the dark", async () => {
  const { events, handlers, deps, context, controller } = harness();
  deps.rest.getChannel = async () => ({ name: "museloop·对话" });
  deps.projects = {
    default: { channel: "早报" },
    projects: { "MuseLoop 对话": { channel: "museloop·对话", type: "museloop", chat: true } },
  };
  const marks: string[] = [];
  deps.rest.addReaction = async (_channel: string, message: string, emoji: string) => {
    marks.push(`${message}:${emoji}`);
    return {};
  };
  const running = serve(context, deps);
  handlers["MESSAGE_CREATE"]?.({
    id: "m10",
    channel_id: "c1",
    author: { id: "1209790755359686667" },
    content: "看看 CI",
  });
  await until(() => events.length > 0);
  await until(() => marks.length > 0);
  controller.abort();
  await running;
  assert.deepEqual(marks, ["m10:👌"]);
});

test("a picture in a message reaches the Agent, and the picture is on this machine", async () => {
  const { events, handlers, deps, context, controller } = harness();
  deps.imageDir = mkdtempSync(join(tmpdir(), "museloop-images-"));
  deps.fetch = async () => new Response(new Uint8Array([1, 2, 3]), { status: 200 });
  deps.rest.getChannel = async () => ({ name: "museloop·对话" });
  deps.projects = {
    default: { channel: "早报" },
    projects: { "MuseLoop 对话": { channel: "museloop·对话", type: "museloop", chat: true } },
  };
  const running = serve(context, deps);
  handlers["MESSAGE_CREATE"]?.({
    id: "m11",
    channel_id: "c1",
    author: { id: "1209790755359686667" },
    content: "这张图有问题吗",
    attachments: [
      { id: "a1", filename: "shot.png", content_type: "image/png", url: "https://cdn.discordapp.com/a1/shot.png" },
    ],
  });
  const came = await until(() => events.length > 0);
  controller.abort();
  await running;
  assert.ok(came, "the message had its effect");
  assert.match(events[0].detail, /shot\.png/, "the detail says which picture it is");
  const file = events[0].detail.match(/图片：(\S+)/)?.[1];
  assert.ok(file, "the detail says where the picture is");
  assert.equal(readFileSync(file).length, 3, "the picture is on this machine");
});

test("a message with only a picture is still work", async () => {
  const { events, handlers, deps, context, controller } = harness();
  deps.imageDir = mkdtempSync(join(tmpdir(), "museloop-images-"));
  deps.fetch = async () => new Response(new Uint8Array([1]), { status: 200 });
  deps.rest.getChannel = async () => ({ name: "museloop·对话" });
  deps.projects = {
    default: { channel: "早报" },
    projects: { "MuseLoop 对话": { channel: "museloop·对话", type: "museloop", chat: true } },
  };
  const running = serve(context, deps);
  handlers["MESSAGE_CREATE"]?.({
    id: "m12",
    channel_id: "c1",
    author: { id: "1209790755359686667" },
    content: "",
    attachments: [
      { id: "a2", filename: "only.png", content_type: "image/png", url: "https://cdn.discordapp.com/a2/only.png" },
    ],
  });
  const came = await until(() => events.length > 0);
  controller.abort();
  await running;
  assert.ok(came, "a picture with no words is still work");
  assert.match(events[0].detail, /only\.png/);
});

test("a picture that cannot be fetched does not take the message with it", async () => {
  const { events, handlers, deps, context, controller } = harness();
  deps.imageDir = mkdtempSync(join(tmpdir(), "museloop-images-"));
  deps.fetch = async () => new Response("", { status: 404 });
  deps.rest.getChannel = async () => ({ name: "museloop·对话" });
  deps.projects = {
    default: { channel: "早报" },
    projects: { "MuseLoop 对话": { channel: "museloop·对话", type: "museloop", chat: true } },
  };
  const running = serve(context, deps);
  handlers["MESSAGE_CREATE"]?.({
    id: "m13",
    channel_id: "c1",
    author: { id: "1209790755359686667" },
    content: "这张图有问题吗",
    attachments: [
      { id: "a3", filename: "gone.png", content_type: "image/png", url: "https://cdn.discordapp.com/a3/gone.png" },
    ],
  });
  const came = await until(() => events.length > 0);
  controller.abort();
  await running;
  assert.ok(came, "the message still had its effect");
  assert.equal(events[0].detail, "这张图有问题吗", "the words are still there");
});
