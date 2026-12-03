// The Discord card and the REST side: an open card offers its options as buttons, a settled one shows what became of it,
// and what the bot sends and gets back is said in words the owner can act on.
// Failure cases: an open card's options are not buttons; the recommended option is not the one that stands out; a settled
// card still shows buttons that count; what the card says does not say where it came from; a long option is cut in half.
// A request without the bot's token or User-Agent is refused; Discord's JSON error reaches the log as it is; a message
// that hit the rate limit is not lost but retried; a permission the bot lacks is named, not guessed.
import assert from "node:assert/strict";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { after, test } from "node:test";
import { renderCard } from "../plugins/discord/card.ts";
import { DiscordRest } from "../plugins/discord/rest.ts";
import type { Card } from "../host/channels.ts";

const calls: any[] = [];
const server = createServer((request, response) => {
  const chunks: Buffer[] = [];
  request.on("data", (chunk) => chunks.push(chunk));
  request.on("end", () => {
    const body = Buffer.concat(chunks).toString();
    const seen = { url: request.url!, method: request.method!, headers: request.headers, body };
    calls.push(seen);
    const posts = calls.filter((c) => c.url === "/channels/c1/messages" && c.method === "POST").length;
    if (seen.url === "/channels/c1/messages" && seen.method === "POST" && posts === 1) {
      response.writeHead(429, { "content-type": "application/json" });
      response.end(JSON.stringify({ code: 0, message: "You are being rate limited.", retry_after: 0.05 }));
      return;
    }
    if (seen.url === "/guilds/g1/channels" && seen.method === "POST") {
      response.writeHead(403, { "content-type": "application/json" });
      response.end(JSON.stringify({ code: 50013, message: "Missing Permissions" }));
      return;
    }
    response.writeHead(200, { "content-type": "application/json" });
    response.end(JSON.stringify({ id: "m1" }));
  });
});
await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
after(() => server.close());
const origin = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;

const base: Card = {
  id: 56,
  version: 2,
  ref: null,
  kind: "ask",
  state: "open",
  title: "要不要删",
  text: "占了 10 GB",
  options: ["删", "留着"],
  recommend: 1,
  choice: null,
  answer: null,
  result: null,
  link: null,
  rule: "巡检",
};

test("an open card offers its options as buttons, and the recommended one stands out", () => {
  const message = renderCard(base);
  const rows = message.components ?? [];
  assert.equal(rows.length, 1);
  const buttons = rows[0].components;
  assert.equal(buttons.length, 2);
  assert.deepEqual(
    buttons.map((b: any) => b.custom_id),
    ["c56:0", "c56:1"],
  );
  assert.equal(buttons[0].style, 2);
  assert.equal(buttons[1].style, 1, "what's recommended stands out");
  assert.equal(buttons[0].label, "删");
  assert.equal(message.embeds[0].title, "要不要删");
  assert.equal(message.embeds[0].description, "占了 10 GB");
});

test("a card says which rule or task it came from", () => {
  const said = renderCard(base).embeds[0];
  assert.equal(said.fields![0].name, "来源");
  assert.equal(said.fields![0].value, "巡检");
  assert.equal(
    renderCard({ ...base, rule: undefined }).embeds[0].fields,
    undefined,
    "the hub's own cards name no rule",
  );
});

test("a settled card shows what became of it and offers nothing to click", () => {
  const message = renderCard({ ...base, state: "decided", choice: 0 });
  assert.deepEqual(message.components, [], "a card that is answered has nothing left to click");
  assert.match(JSON.stringify(message.embeds), /你选了「删」，已记录/);
});

test("a long option is cut, not left to break the button", () => {
  const long = "x".repeat(200);
  const message = renderCard({ ...base, options: [long], recommend: null });
  assert.equal(message.components![0].components[0].label.length, 80);
});

test("a message goes out with the bot's token and a User-Agent Discord accepts", async () => {
  const rest = new DiscordRest({ token: "tok", base: origin });
  const sent = await rest.sendMessage("c1", { embeds: [{ title: "t" }] });
  assert.equal(sent.id, "m1");
  const call = calls.at(-1)!;
  assert.equal(call.method, "POST");
  assert.equal(call.url, "/channels/c1/messages");
  assert.equal(call.headers.authorization, "Bot tok");
  assert.match(String(call.headers["user-agent"]), /^DiscordBot /);
  assert.equal(call.headers["content-type"], "application/json");
  assert.deepEqual(JSON.parse(call.body), { embeds: [{ title: "t" }] });
});

test("a message that hit the rate limit is sent again", async () => {
  const rest = new DiscordRest({ token: "tok", base: origin });
  const sent = await rest.sendMessage("c1", { embeds: [] });
  assert.equal(sent.id, "m1");
  assert.equal(
    calls.filter((c) => c.url === "/channels/c1/messages" && c.method === "POST").length,
    3,
    "the first try was rate limited and the card went out on the second",
  );
});

test("a card that changed is edited where it is", async () => {
  const rest = new DiscordRest({ token: "tok", base: origin });
  await rest.editMessage("c1", "m1", { embeds: [{ title: "new" }] });
  const call = calls.at(-1)!;
  assert.equal(call.method, "PATCH");
  assert.equal(call.url, "/channels/c1/messages/m1");
});

test("Discord's own words never reach the log; the missing permission is named", async () => {
  const rest = new DiscordRest({ token: "tok", base: origin });
  await assert.rejects(
    () => rest.createChannel("g1", "决策", "p1"),
    (error: Error) => {
      assert.match(error.message, /MANAGE_CHANNELS/);
      assert.match(error.message, /权限/);
      assert.ok(!/Missing Permissions/.test(error.message), "Discord's English error is not what the owner reads");
      return true;
    },
  );
});

// The Gateway: the bot says who it is, keeps its connection alive, and hands the clicks over.
// Failure cases: the client never identifies, so Discord closes it; no heartbeat, so the connection dies silently; a
// click is not handed over; a dropped connection is not resumed, so the session is lost; a token Discord refuses is
// retried forever.
import { DiscordGateway, type SocketLike } from "../plugins/discord/gateway.ts";

class FakeSocket implements SocketLike {
  static made: FakeSocket[] = [];
  sent: any[] = [];
  closed: number | undefined;
  /** 1 is open, 0 is still connecting: a connecting socket refuses what is written to it. */
  readyState = 1;
  readonly url: string;
  private handlers: Record<string, ((event: any) => void)[]> = {};
  constructor(url: string) {
    this.url = url;
    FakeSocket.made.push(this);
  }
  send(data: string) {
    this.sent.push(JSON.parse(data));
  }
  close(code?: number) {
    this.closed = code;
    this.emit("close", { code });
  }
  addEventListener(type: string, handler: (event: any) => void) {
    (this.handlers[type] ??= []).push(handler);
  }
  emit(type: string, event: any) {
    for (const handler of this.handlers[type] ?? []) handler(event);
  }
  opened() {
    this.emit("open", {});
  }
  says(frame: any) {
    this.emit("message", { data: JSON.stringify(frame) });
  }
  /** The frames of one kind, in the order they went out. */
  frames(op: number) {
    return this.sent.filter((frame) => frame.op === op);
  }
}

test("the client identifies itself with the bot's token and the intents it needs", async () => {
  FakeSocket.made = [];
  const gateway = new DiscordGateway({ url: "wss://gateway.test", token: "tok", create: (url) => new FakeSocket(url) });
  const running = gateway.start(new AbortController().signal);
  await new Promise((resolve) => setTimeout(resolve, 10));
  const socket = FakeSocket.made[0];
  socket.opened();
  socket.says({ op: 10, d: { heartbeat_interval: 60_000 } });
  const identify = socket.frames(2)[0];
  assert.equal(identify.d.token, "tok");
  assert.equal(identify.d.intents, 0, "no intent is needed for clicks and slash commands");
  gateway.stop();
  await running;
});

test("a heartbeat goes out on the interval Discord asked for", async () => {
  FakeSocket.made = [];
  const gateway = new DiscordGateway({ url: "wss://gateway.test", token: "tok", create: (url) => new FakeSocket(url) });
  const running = gateway.start(new AbortController().signal);
  await new Promise((resolve) => setTimeout(resolve, 10));
  const socket = FakeSocket.made[0];
  socket.opened();
  socket.says({ op: 10, d: { heartbeat_interval: 20 } });
  socket.says({ op: 0, t: "READY", s: 7, d: { session_id: "s1", resume_gateway_url: "wss://resume.test" } });
  await new Promise((resolve) => setTimeout(resolve, 60));
  const beats = socket.frames(1);
  assert.ok(beats.length >= 1, "the connection is kept alive");
  assert.equal(beats[0].d, 7, "the heartbeat carries the last sequence number");
  gateway.stop();
  await running;
});

test("a click reaches the handler", async () => {
  FakeSocket.made = [];
  const gateway = new DiscordGateway({ url: "wss://gateway.test", token: "tok", create: (url) => new FakeSocket(url) });
  const seen: any[] = [];
  gateway.on("INTERACTION_CREATE", (data) => seen.push(data));
  const running = gateway.start(new AbortController().signal);
  await new Promise((resolve) => setTimeout(resolve, 10));
  const socket = FakeSocket.made[0];
  socket.opened();
  socket.says({ op: 10, d: { heartbeat_interval: 60_000 } });
  socket.says({ op: 0, t: "INTERACTION_CREATE", s: 8, d: { type: 2, data: { custom_id: "c56:0" } } });
  assert.equal(seen.length, 1);
  assert.equal(seen[0].data.custom_id, "c56:0");
  gateway.stop();
  await running;
});

test("a dropped connection is resumed, not started over", async () => {
  FakeSocket.made = [];
  const gateway = new DiscordGateway({
    url: "wss://gateway.test",
    token: "tok",
    create: (url) => new FakeSocket(url),
    wait: async () => {},
  });
  const running = gateway.start(new AbortController().signal);
  await new Promise((resolve) => setTimeout(resolve, 10));
  const first = FakeSocket.made[0];
  first.opened();
  first.says({ op: 10, d: { heartbeat_interval: 60_000 } });
  first.says({ op: 0, t: "READY", s: 12, d: { session_id: "s1", resume_gateway_url: "wss://resume.test" } });
  first.says({ op: 0, t: "INTERACTION_CREATE", s: 13, d: { type: 2 } });
  first.close(4000);
  await new Promise((resolve) => setTimeout(resolve, 20));
  assert.equal(FakeSocket.made.length, 2, "the client connects again");
  FakeSocket.made[1].opened();
  FakeSocket.made[1].says({ op: 10, d: { heartbeat_interval: 60_000 } });
  const resume = FakeSocket.made[1].frames(6)[0];
  assert.ok(resume, "the session is resumed");
  assert.equal(resume.d.session_id, "s1");
  assert.equal(resume.d.seq, 13);
  gateway.stop();
  await running;
});

test("a token Discord refuses is not retried forever", async () => {
  FakeSocket.made = [];
  const said: string[] = [];
  const gateway = new DiscordGateway({
    url: "wss://gateway.test",
    token: "bad",
    create: (url) => new FakeSocket(url),
    wait: async () => {},
    log: (line) => said.push(line),
  });
  const running = gateway.start(new AbortController().signal);
  await new Promise((resolve) => setTimeout(resolve, 10));
  const socket = FakeSocket.made[0];
  socket.opened();
  socket.says({ op: 10, d: { heartbeat_interval: 60_000 } });
  socket.close(4004);
  await new Promise((resolve) => setTimeout(resolve, 30));
  assert.equal(FakeSocket.made.length, 1, "a refused token is not retried");
  assert.match(said.join("\n"), /token/);
  gateway.stop();
  await running;
});

test("a heartbeat of the old connection doesn't write to the new one", async () => {
  FakeSocket.made = [];
  const gateway = new DiscordGateway({
    url: "wss://gateway.test",
    token: "tok",
    create: (url) => new FakeSocket(url),
    wait: async () => {},
  });
  const running = gateway.start(new AbortController().signal);
  await new Promise((resolve) => setTimeout(resolve, 10));
  const first = FakeSocket.made[0];
  first.opened();
  first.says({ op: 10, d: { heartbeat_interval: 20 } });
  // Discord says every beat was heard, so the heartbeat of this connection keeps going.
  const heard = setInterval(() => first.says({ op: 11 }), 5);
  try {
    await new Promise((resolve) => setTimeout(resolve, 40));
    first.close(1006);
    await new Promise((resolve) => setTimeout(resolve, 40));
    const second = FakeSocket.made[1];
    assert.ok(second, "the client connects again");
    await new Promise((resolve) => setTimeout(resolve, 40));
    assert.equal(second.frames(1).length, 0, "the old heartbeat doesn't write to the new connection");
  } finally {
    clearInterval(heard);
    gateway.stop();
    await running;
  }
});

test("nothing is written to a socket that is still connecting", async () => {
  FakeSocket.made = [];
  const gateway = new DiscordGateway({ url: "wss://gateway.test", token: "tok", create: (url) => new FakeSocket(url) });
  const running = gateway.start(new AbortController().signal);
  await new Promise((resolve) => setTimeout(resolve, 10));
  const socket = FakeSocket.made[0];
  socket.opened();
  socket.readyState = 0;
  socket.says({ op: 10, d: { heartbeat_interval: 60_000 } });
  assert.equal(socket.sent.length, 0, "the client waits for the connection to be open");
  gateway.stop();
  await running;
});

// The channel itself: a card goes out to its channel, a change to it is edited where it is, and a click answers the card
// it belongs to.
// Failure cases: a card is sent but not reported; a card that changed opens a second message; a card that can't go out is
// not reported as failed; a click answers without saying who clicked or which message it was on; a click the hub refuses
// is swallowed; the cards still waiting are not listed.
import { channelOf, serve } from "../plugins/discord/channel.ts";

function fakeDeps(cards: (Card | null)[]) {
  const delivered: any[] = [];
  const failed: any[] = [];
  const answers: any[] = [];
  const sent: any[] = [];
  const edited: any[] = [];
  const responses: any[] = [];
  const handlers: Record<string, (data: any) => void> = {};
  const queue = [...cards];
  const hub = {
    // The real hub holds the request open; without that wait this would spin.
    nextCard: async () => {
      if (!queue.length) {
        await new Promise((resolve) => setTimeout(resolve, 5));
        return { card: null };
      }
      return { card: queue.shift() };
    },
    delivered: async (id: number, version: number, ref: string | null) => {
      delivered.push({ id, version, ref });
    },
    failed: async (id: number, version: number, error: string) => {
      failed.push({ id, version, error });
    },
    answer: async (id: number, body: any) => {
      answers.push({ id, body });
      return { changed: true, state: "decided" };
    },
  };
  const rest = {
    sendMessage: async (channel: string, body: unknown) => {
      sent.push({ channel, body });
      return { id: "m1" };
    },
    editMessage: async (channel: string, message: string, body: unknown) => {
      edited.push({ channel, message, body });
    },
    respond: async (interaction: string, token: string, body: unknown) => {
      responses.push({ interaction, token, body });
    },
  };
  const gateway = {
    start: (signal: AbortSignal) => new Promise<void>((resolve) => signal.addEventListener("abort", () => resolve())),
    on: (type: string, handler: (data: any) => void) => {
      handlers[type] = handler;
    },
    stop: () => {},
  };
  const channels: string[] = [];
  const deps = {
    rest,
    gateway,
    channelOf: async (card: Card) => {
      channels.push(card.tags?.join(",") ?? "");
      return "chan-1";
    },
  };
  return { hub, deps, delivered, failed, answers, sent, edited, responses, handlers, channels };
}

async function running(deps: any, hub: any) {
  const controller = new AbortController();
  const log: string[] = [];
  const served = serve({ hub, options: {}, log: (line) => log.push(line), signal: controller.signal }, deps);
  await new Promise((resolve) => setTimeout(resolve, 20));
  return { served, controller, log };
}

test("a card goes out to its channel and is reported", async () => {
  const fake = fakeDeps([base]);
  const { served, controller } = await running(fake.deps, fake.hub);
  assert.equal(fake.sent.length, 1);
  assert.equal(fake.sent[0].channel, "chan-1");
  assert.deepEqual(fake.delivered, [{ id: 56, version: 2, ref: "m1" }]);
  controller.abort();
  await served;
});

test("a card that changed is edited where it is, not sent again", async () => {
  const fake = fakeDeps([base, { ...base, version: 3, state: "decided", choice: 0 }]);
  const { served, controller } = await running(fake.deps, fake.hub);
  assert.equal(fake.sent.length, 1, "the card goes out once");
  assert.equal(fake.edited.length, 1, "the change is edited in place");
  assert.equal(fake.edited[0].message, "m1");
  assert.deepEqual(
    fake.delivered.map((one) => one.ref),
    ["m1", "m1"],
  );
  controller.abort();
  await served;
});

test("a card that can't go out is reported as failed", async () => {
  const fake = fakeDeps([base]);
  fake.deps.rest.sendMessage = async () => {
    throw new Error("Discord 说这个机器人没有权限");
  };
  const { served, controller, log } = await running(fake.deps, fake.hub);
  assert.equal(fake.failed.length, 1);
  assert.match(fake.failed[0].error, /没有权限/);
  assert.equal(fake.delivered.length, 0);
  assert.ok(log.some((line) => line.includes("card 56")));
  controller.abort();
  await served;
});

test("a click answers the card, saying who clicked and which message it was on", async () => {
  const fake = fakeDeps([base]);
  const { served, controller } = await running(fake.deps, fake.hub);
  fake.handlers.INTERACTION_CREATE({
    id: "i1",
    token: "t1",
    type: 3,
    data: { custom_id: "c56:0" },
    member: { user: { id: "u1" } },
    message: { id: "m1" },
  });
  await new Promise((resolve) => setTimeout(resolve, 20));
  assert.deepEqual(fake.answers, [{ id: 56, body: { choice: 0, by: "u1", ref: "m1" } }]);
  assert.equal(fake.responses.length, 1);
  assert.equal(fake.responses[0].body.type, 7, "the card itself turns into what became of it");
  controller.abort();
  await served;
});

test("a click the hub refuses is answered with the reason, and only the clicker sees it", async () => {
  const fake = fakeDeps([base]);
  fake.hub.answer = async () => {
    throw new Error("回答的人不在这个通道的名单里");
  };
  const { served, controller } = await running(fake.deps, fake.hub);
  fake.handlers.INTERACTION_CREATE({
    id: "i1",
    token: "t1",
    type: 3,
    data: { custom_id: "c56:0" },
    member: { user: { id: "u1" } },
    message: { id: "m1" },
  });
  await new Promise((resolve) => setTimeout(resolve, 20));
  assert.equal(fake.answers.length, 0);
  assert.equal(fake.responses[0].body.type, 4);
  assert.equal(fake.responses[0].body.data.flags, 64, "only the clicker sees it");
  assert.match(fake.responses[0].body.data.content, /名单/);
  controller.abort();
  await served;
});

test("the cards still waiting for an answer are listed", async () => {
  const fake = fakeDeps([base]);
  const { served, controller } = await running(fake.deps, fake.hub);
  fake.handlers.INTERACTION_CREATE({ id: "i2", token: "t2", type: 2, data: { name: "pending" } });
  await new Promise((resolve) => setTimeout(resolve, 20));
  assert.match(fake.responses[0].body.data.content, /#56 要不要删/);
  assert.match(fake.responses[0].body.data.content, /来源：巡检/, "the list says where each card came from");
  controller.abort();
  await served;
});

test("a card sent before the restart is edited where it is, not sent again", async () => {
  const fake = fakeDeps([{ ...base, ref: "m999" }]);
  const { served, controller } = await running(fake.deps, fake.hub);
  assert.equal(fake.sent.length, 0, "the card is not sent a second time");
  assert.equal(fake.edited.length, 1);
  assert.equal(fake.edited[0].message, "m999");
  assert.deepEqual(fake.delivered, [{ id: 56, version: 2, ref: "m999" }]);
  controller.abort();
  await served;
});

test("the buttons go away when the card is answered", async () => {
  const fake = fakeDeps([base]);
  const { served, controller } = await running(fake.deps, fake.hub);
  fake.handlers.INTERACTION_CREATE({
    id: "i1",
    token: "t1",
    type: 3,
    data: { custom_id: "c56:0" },
    member: { user: { id: "u1" } },
    message: { id: "m1" },
  });
  await new Promise((resolve) => setTimeout(resolve, 20));
  assert.deepEqual(fake.responses[0].body.data.components, [], "the message keeps nothing to click");
  controller.abort();
  await served;
});

test("the hub's refusal goes into the log", async () => {
  const fake = fakeDeps([base]);
  fake.hub.answer = async () => {
    throw new Error("回答的人不在这个通道的名单里");
  };
  const { served, controller, log } = await running(fake.deps, fake.hub);
  fake.handlers.INTERACTION_CREATE({
    id: "i1",
    token: "t1",
    type: 3,
    data: { custom_id: "c56:0" },
    member: { user: { id: "u1" } },
    message: { id: "m1" },
  });
  await new Promise((resolve) => setTimeout(resolve, 20));
  assert.ok(
    log.some((line) => line.includes("名单")),
    "the reason is in the log, not only in the answer",
  );
  controller.abort();
  await served;
});

test("a project channel that can't be made falls back to the default one", async () => {
  const projects = parseProjects(
    JSON.stringify({ default: { channel: "早报" }, projects: { Musey: { channel: "决策" } } }),
  );
  const asked: string[] = [];
  const directory = {
    channelOf: async (target: { channel: string }) => {
      asked.push(target.channel);
      if (target.channel === "决策") throw new Error("没有 MANAGE_CHANNELS 的权限");
      return "chan-default";
    },
  } as any;
  const said: string[] = [];
  const channel = await channelOf(directory, projects, { ...base, tags: ["Musey"] }, (line) => said.push(line));
  assert.equal(channel, "chan-default", "the card still goes out");
  assert.ok(
    said.some((line) => line.includes("决策")),
    "the reason is said",
  );
});

// Where a card goes: the project it belongs to, and the channel that project keeps its cards in.
// Failure cases: a card with no project goes nowhere; a project's name is matched by what it is, not how it is written;
// a channel that is already there is made a second time; a category that is missing holds nothing.
import { Directory, parseProjects, targetOf } from "../plugins/discord/routing.ts";

test("a card goes to the channel of the project its tags name", () => {
  const projects = parseProjects(
    JSON.stringify({
      default: { channel: "早报" },
      projects: { Musey: { category: "Musey", channel: "决策" }, MuseLoop: { category: "MuseLoop", channel: "决策" } },
    }),
  );
  assert.deepEqual(targetOf(projects, ["MuseLoop"]), { category: "MuseLoop", channel: "决策" });
  assert.deepEqual(
    targetOf(projects, ["museloop"]),
    { category: "MuseLoop", channel: "决策" },
    "the name is matched, not the spelling",
  );
  assert.deepEqual(
    targetOf(projects, ["别的项目"]),
    { channel: "早报" },
    "a card with no project goes to the default channel",
  );
  assert.deepEqual(targetOf(projects, undefined), { channel: "早报" });
});

test("a project list that says nothing is refused", () => {
  assert.throws(() => parseProjects("{}"), /没有 default/);
  assert.throws(() => parseProjects("not json"), /不是 JSON/);
  assert.throws(() => parseProjects(JSON.stringify({ projects: { Musey: { category: "Musey" } } })), /少了 channel/);
});

test("a channel that is already there is used, and one that is missing is made", async () => {
  const made: any[] = [];
  const rest = {
    listChannels: async () => [
      { id: "cat1", type: 4, name: "Musey" },
      { id: "ch1", type: 0, name: "决策", parent_id: "cat1" },
    ],
    createCategory: async (_guild: string, name: string) => {
      made.push({ kind: "category", name });
      return { id: "cat2" };
    },
    createChannel: async (_guild: string, name: string, parent?: string) => {
      made.push({ kind: "channel", name, parent });
      return { id: "ch2" };
    },
  } as any;
  const directory = new Directory(rest, "g1");
  assert.equal(
    await directory.channelOf({ category: "Musey", channel: "决策" }),
    "ch1",
    "the channel that is there is used",
  );
  assert.equal(await directory.channelOf({ category: "MuseLoop", channel: "决策" }), "ch2", "a missing one is made");
  assert.deepEqual(made, [
    { kind: "category", name: "MuseLoop" },
    { kind: "channel", name: "决策", parent: "cat2" },
  ]);
});
