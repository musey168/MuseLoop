// Discord, as a channel: cards go out as messages with buttons, and a click on a button answers the card it belongs to.
//   "channels": { "discord": { "use": "discord", "key": "…" } } in config.json
//   "channels": { "discord": { "name": "Discord", "answerers": ["你的 Discord 用户编号"] } } in rules.json: who may answer.
// The bot's token is not in either file: it is a secret, kept in secrets.env as DISCORD_TOKEN.
// The gateway needs a proxy on a network that has one: Node's WebSocket only reads the proxy with --use-env-proxy
// (the installed service passes it), so a hand-started hub needs it too.
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type { Card, ChannelContext } from "../../host/channels.ts";
import { HOME } from "../../host/home.ts";
import { explainRules } from "../../cli/explain.ts";
import { readRuns, runsText } from "../../cli/runs.ts";
import { spendLines } from "../../cli/spend.ts";
import { formatWhy } from "../../cli/why.ts";
import { renderCard } from "./card.ts";
import { DiscordGateway } from "./gateway.ts";
import { savePictures, type Fetch } from "./images.ts";
import {
  Directory,
  parseProjects,
  projectByChannel,
  projectOf,
  targetOf,
  targetsOf,
  type Projects,
} from "./routing.ts";
import { DiscordRest } from "./rest.ts";

/** The intents that let the bot see what is written: guild messages, and their text. */
const GUILD_MESSAGES = 1 << 9;
const MESSAGE_CONTENT = 1 << 15;
const READ_MESSAGES = GUILD_MESSAGES | MESSAGE_CONTENT;

/** What the plugin needs from the outside, so a test can hand it its own. */
export type DiscordDeps = {
  rest: {
    sendMessage(channel: string, body: unknown): Promise<any>;
    editMessage(channel: string, message: string, body: unknown): Promise<any>;
    respond(interaction: string, token: string, body: unknown): Promise<any>;
    getChannel?(channel: string): Promise<any>;
    addReaction?(channel: string, message: string, emoji: string): Promise<any>;
  };
  gateway: {
    start(signal: AbortSignal): Promise<void>;
    on(type: string, handler: (data: any) => void): void;
    stop(): void;
  };
  /** The channel a card goes to, by the project it belongs to. */
  channelOf(card: Card): Promise<string>;
  /** Hands a task typed in Discord to the hub as an event; the rules take it from there. */
  emit(body: unknown): Promise<any>;
  /** The projects a task may name, so its card lands in that project's channel. */
  projects?: Projects;
  /** Who may hand over a task; empty means anyone in the server may. */
  answerers?: string[];
  /** The bot's own user id: a message that names it is addressed to it. */
  botId?: string;
  /** Pulls a picture Discord holds; the built-in fetch, replaced in tests. */
  fetch?: Fetch;
  /** Where pictures are put; this install's work folder, replaced in tests. */
  imageDir?: string;
};

const pause = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

/** A word for the one who asked, and for nobody else: a reply only they can see. */
const toThem = (content: string) => ({ type: 4, data: { content, flags: 64 } });

/** Discord's message limit: a long answer is cut with a mark, not refused. */
const LIMIT = 2000;
const cut = (text: string) => (text.length > LIMIT ? text.slice(0, LIMIT - 1) + "…" : text);

/** One option of a slash command, as text. */
function option(data: any, name: string): string {
  const given = data?.data?.options ?? [];
  return String(given.find((one: any) => one.name === name)?.value ?? "").trim();
}

/** The button says which card it answers: the card's number and the option's. */
const BUTTON = /^c(\d+):(\d+)$/;

export async function serve({ hub, owner, options, log, signal }: ChannelContext, deps: DiscordDeps) {
  const sent = new Map<number, { card: Card; channel: string; message: string }>();
  /** The name of a channel, once: Discord's event gives its id, the name says which project it is. */
  const names = new Map<string, string>();
  deps.gateway.on("INTERACTION_CREATE", (data) => {
    void interact(data).catch((error) => log(`click not handled: ${error}`));
  });
  deps.gateway.on("MESSAGE_CREATE", (data) => {
    void said(data).catch((error) => log(`message not handled: ${error}`));
  });
  const listening = deps.gateway.start(signal);
  try {
    while (!signal.aborted) {
      let card: Card | null;
      try {
        ({ card } = await hub.nextCard(50));
      } catch (error) {
        log(`couldn't reach the hub: ${error}`);
        await pause(10_000);
        continue;
      }
      if (!card) continue;
      try {
        const known = sent.get(card.id);
        const body = renderCard(card, deps.answerers ?? []);
        if (known) {
          // The card is already in the channel: change it where it is.
          await deps.rest.editMessage(known.channel, known.message, body);
          await hub.delivered(card.id, card.version, known.message);
          sent.set(card.id, { ...known, card });
        } else {
          const channel = await deps.channelOf(card);
          // A card sent before the plugin restarted still carries its message number: change that one.
          const before = card.ref;
          if (before) {
            try {
              await deps.rest.editMessage(channel, before, body);
              await hub.delivered(card.id, card.version, before);
              sent.set(card.id, { card, channel, message: before });
              continue;
            } catch (error) {
              log(`card ${card.id}: 改不了原来那条（${error}），重发一条。`);
            }
          }
          const message = await deps.rest.sendMessage(channel, body);
          const id = String(message.id);
          sent.set(card.id, { card, channel, message: id });
          await hub.delivered(card.id, card.version, id);
        }
      } catch (error) {
        log(`card ${card.id} not sent: ${error}`);
        await hub.failed(card.id, card.version, String(error)).catch(() => {});
      }
    }
  } finally {
    deps.gateway.stop();
    await listening;
  }

  /** A click, or a slash command. */
  async function interact(data: any) {
    const name = data?.type === 2 ? String(data.data?.name ?? "") : "";
    if (name === "pending") return pending(data);
    if (name === "task") return task(data);
    if (name === "status") return status(data);
    if (name === "runs") return runs(data);
    if (name === "why") return why(data);
    if (name === "rules") return rules(data);
    if (name === "pause") return pauseRule(data);
    if (name === "resume") return resumeRule(data);
    if (name === "run") return runRule(data);
    if (data?.type !== 3) return;
    const found = BUTTON.exec(String(data.data?.custom_id ?? ""));
    if (!found) return;
    const cardId = Number(found[1]);
    const choice = Number(found[2]);
    const known = sent.get(cardId);
    const who = String(data.member?.user?.id ?? data.user?.id ?? "");
    if (!known) {
      await deps.rest.respond(data.id, data.token, toThem("这张卡片不是这个 bot 发的。"));
      return;
    }
    let answer: { changed: boolean; state?: string };
    try {
      answer = await hub.answer(cardId, { choice, by: who, ref: known.message });
    } catch (error) {
      // The hub is the one that says who may answer and whether this card was already answered.
      log(`card ${cardId}: 中台没记上（${(error as Error).message}）`);
      await deps.rest.respond(data.id, data.token, toThem(`这张卡片没有记上：${(error as Error).message}`));
      return;
    }
    if (!answer.changed) {
      await deps.rest.respond(data.id, data.token, toThem("这张卡片已经拍过板了。"));
      return;
    }
    const state = (answer.state as Card["state"]) ?? "decided";
    const settled = renderCard({ ...known.card, state, choice }, deps.answerers ?? []);
    sent.set(cardId, { ...known, card: { ...known.card, state, choice } });
    // The buttons go with it: Discord keeps what an update leaves out.
    await deps.rest.respond(data.id, data.token, {
      type: 7,
      data: { embeds: settled.embeds, components: settled.components },
    });
    log(`card ${cardId}: answered by ${who}`);
  }

  /** The cards still waiting for an answer. */
  async function pending(data: any) {
    const open = [...sent.values()].filter((one) => one.card.state === "open");
    const said = open.length
      ? open
          .map((one) => `#${one.card.id} ${one.card.title}${one.card.rule ? `（来源：${one.card.rule}）` : ""}`)
          .join("\n")
      : "现在没有等你拍板的卡片。";
    await deps.rest.respond(data.id, data.token, toThem(said));
  }

  /** A task typed in Discord: it goes into the hub as an event, and the rules decide who does it. */
  async function task(data: any) {
    const given = data.data?.options ?? [];
    const text = String(given.find((one: any) => one.name === "text")?.value ?? "").trim();
    if (!text) {
      await deps.rest.respond(data.id, data.token, toThem("要写清楚要做什么。"));
      return;
    }
    const asked = String(given.find((one: any) => one.name === "project")?.value ?? "").trim();
    const who = String(data.member?.user?.id ?? data.user?.id ?? "");
    if (deps.answerers?.length && !deps.answerers.includes(who)) {
      await deps.rest.respond(data.id, data.token, toThem("这条命令只有你能用。"));
      return;
    }
    const project = projectOf(deps.projects ?? {}, asked);
    const body = {
      id: `discord:${data.id}`,
      type: project ? `task.${project.type}` : "task",
      subject: `discord-${data.id}`,
      summary: text.slice(0, 200),
      detail: text.slice(0, 4000),
    };
    try {
      await deps.emit(body);
    } catch (error) {
      log(`task not sent: ${error}`);
      await deps.rest.respond(data.id, data.token, toThem(`这件事没能派出去：${(error as Error).message}`));
      return;
    }
    await deps.rest.respond(
      data.id,
      data.token,
      toThem(project ? `收到，交给 Codex 干 ${project.name} 的活。` : "收到，交给 Codex 干活。"),
    );
  }

  /** What waits for the owner, what is going on, and what it has cost: the state of the hub. */
  async function status(data: any) {
    if (!owner) return deps.rest.respond(data.id, data.token, toThem("这台机器没有本人的密钥，这个命令用不了。"));
    const state = await owner.state();
    const cards = state?.cards ?? [];
    const totals = state?.totals ?? {};
    const lines = [
      `等你拍板 ${cards.length} 张${cards.length ? "：" + cards.map((one: any) => `#${one.id} ${one.title}`).join("；") : ""}`,
      `在跑 ${totals.running ?? 0} · 排队 ${totals.queued ?? 0} · 今天做完 ${totals.doneToday ?? 0}`,
      ...(state?.spending ? spendLines(state.spending) : []),
    ];
    await deps.rest.respond(data.id, data.token, toThem(lines.join("\n")));
  }

  /** The rounds that are done: the same list the command line shows. */
  async function runs(data: any) {
    if (!owner) return deps.rest.respond(data.id, data.token, toThem("这台机器没有本人的密钥，这个命令用不了。"));
    const rule = option(data, "rule");
    const found = await readRuns(owner, rule);
    const text = runsText(found, { rule, color: false, columns: 70 });
    await deps.rest.respond(data.id, data.token, toThem(cut(text)));
  }

  /** One round's timeline: what set it off, who took it, what came of it. */
  async function why(data: any) {
    if (!owner) return deps.rest.respond(data.id, data.token, toThem("这台机器没有本人的密钥，这个命令用不了。"));
    const id = Number(option(data, "id"));
    if (!Number.isInteger(id) || id < 1) {
      await deps.rest.respond(data.id, data.token, toThem("要写第几轮：一个正整数。"));
      return;
    }
    const facts = await owner.why(id);
    await deps.rest.respond(data.id, data.token, toThem(cut(formatWhy(id, facts))));
  }

  /** The rules as this machine runs them, and when each one comes next. */
  async function rules(data: any) {
    const text = readRules(options);
    const lines = explainRules(text).map((one) => one.replace(/\s+/g, " ").trim());
    await deps.rest.respond(data.id, data.token, toThem(cut(lines.join("\n"))));
  }

  /** Stops a rule from running; the moment passes and nothing is queued. */
  async function pauseRule(data: any) {
    if (!owner) return deps.rest.respond(data.id, data.token, toThem("这台机器没有本人的密钥，这个命令用不了。"));
    const rule = option(data, "rule");
    if (!rule) return deps.rest.respond(data.id, data.token, toThem("要写哪条规则。"));
    const answer = await owner.pause(rule, { reason: "在 Discord 里暂停" });
    await deps.rest.respond(
      data.id,
      data.token,
      toThem(`「${rule}」暂停了：${(answer as any)?.ok === false ? "中台没答应" : "到点不跑，来事件也不接"}`),
    );
  }

  /** Lets a paused rule run again, and says what was missed while it was paused. */
  async function resumeRule(data: any) {
    if (!owner) return deps.rest.respond(data.id, data.token, toThem("这台机器没有本人的密钥，这个命令用不了。"));
    const rule = option(data, "rule");
    if (!rule) return deps.rest.respond(data.id, data.token, toThem("要写哪条规则。"));
    const answer = (await owner.resume(rule)) as any;
    const skipped = answer?.skipped ?? answer?.resumed?.skipped;
    await deps.rest.respond(
      data.id,
      data.token,
      toThem(`「${rule}」恢复了${skipped?.count ? `，暂停期间跳过 ${skipped.count} 条事件，要补跑就补跑` : ""}`),
    );
  }

  /** Runs a rule right now, the way the command line does. */
  async function runRule(data: any) {
    if (!owner) return deps.rest.respond(data.id, data.token, toThem("这台机器没有本人的密钥，这个命令用不了。"));
    const rule = option(data, "rule");
    if (!rule) return deps.rest.respond(data.id, data.token, toThem("要写哪条规则。"));
    const answer = (await owner.run(rule, { reason: "在 Discord 里手动触发" })) as any;
    await deps.rest.respond(data.id, data.token, toThem(`「${rule}」排上了：第 ${answer?.run ?? "?"} 轮。`));
  }

  /** A message written in the server: in a project's chat channel, or naming the bot, it is work for the Agent. */
  async function said(data: any) {
    if (data?.author?.bot) return; // bots do not talk to bots
    const text = String(data.content ?? "").trim();
    const who = String(data.author?.id ?? "");
    if (deps.answerers?.length && !deps.answerers.includes(who)) return;
    const channel = await channelName(data.channel_id);
    const project = channel ? projectByChannel(deps.projects ?? {}, channel) : undefined;
    const named = (data.mentions ?? []).some((one: any) => String(one?.id ?? "") === String(deps.botId ?? ""));
    if (!named && !project?.target.chat) return;
    // The pictures are put on this machine, so the Agent can look at them; a message with only a picture is work too.
    const pictures = await savePictures(data.attachments ?? [], {
      dir: join(deps.imageDir ?? join(HOME, "work", "images"), String(data.id ?? "")),
      fetch: deps.fetch,
      log,
    });
    if (!text && !pictures.length) return;
    const detail = [text, ...pictures.map((file) => `图片：${file}`)].join("\n");
    const type = project?.target.type ? `chat.${project.target.type}` : "chat";
    const body = {
      id: `discord:msg:${data.id}`,
      type,
      subject: `discord-${data.id}`,
      summary: text.slice(0, 200) || "（一张图）",
      detail: detail.slice(0, 4000),
    };
    try {
      await deps.emit(body);
      // The answer takes a while; a mark on the message says it was taken in, so nobody waits in the dark.
      await deps.rest.addReaction?.(String(data.channel_id), String(data.id), "👌");
      log(`message ${data.id}: ${type}`);
    } catch (error) {
      log(`message ${data.id} not sent: ${error}`);
    }
  }

  async function channelName(id: string): Promise<string | undefined> {
    if (!id) return undefined;
    const known = names.get(id);
    if (known) return known;
    try {
      const channel = await deps.rest.getChannel?.(id);
      const name = String(channel?.name ?? "");
      if (name) names.set(id, name);
      return name || undefined;
    } catch {
      return undefined;
    }
  }
}

/** The channel a card goes to: the one its project keeps, or the default one when that one can't be made. */
export async function channelOf(
  directory: Directory,
  projects: Projects,
  card: Card,
  log: (line: string) => void,
): Promise<string> {
  const target = targetOf(projects, card.tags) ?? targetOf(projects, []);
  if (!target) throw new Error("项目清单里没有这张卡片该去的频道");
  try {
    return await directory.channelOf(target);
  } catch (error) {
    // Without the permission to make a channel, the card still goes out: it lands in the default one.
    const fallback = targetOf(projects, []);
    if (!fallback || fallback === target) throw error;
    log(`频道「${target.channel}」用不了（${error}），卡片改发到「${fallback.channel}」。`);
    return directory.channelOf(fallback);
  }
}

export default async function discord(context: ChannelContext) {
  const { options, log, signal } = context;
  const name = typeof options.tokenEnv === "string" ? options.tokenEnv : "DISCORD_TOKEN";
  const token = process.env[name] ?? "";
  if (!token) throw new Error(`Discord 通道要 bot 的 token：在 secrets.env 里写 ${name}=…，改完重启中台`);
  const rest = new DiscordRest({ token });
  const guild = String(options.guild ?? "");
  if (!guild) throw new Error("Discord 通道要写明服务器：config.json 里 channels.discord.guild 写服务器名或编号");
  const projects = readProjects(options);
  const answerers = readAnswerers(options);
  const sourceKey = typeof options.sourceKey === "string" ? options.sourceKey : "";
  if (!sourceKey) log("这个通道没有来源密钥（config.json 里 channels.discord.sourceKey），在 Discord 里派不了活。");
  const guildId = await guildOf(rest, guild);
  const directory = new Directory(rest, guildId);
  // The list of projects is made once, at startup: a card that finds its channel already there is sent straight away.
  for (const target of targetsOf(projects)) {
    try {
      await directory.channelOf(target);
    } catch (error) {
      log(`建不了频道「${target.channel}」：${error}`);
    }
  }
  const gateway = new DiscordGateway({
    url: typeof options.gateway === "string" ? options.gateway : "wss://gateway.discord.gg",
    token,
    intents: options.readMessages === true ? READ_MESSAGES : 0,
    log,
  });
  // The slash commands: what waits for the owner, what is going on, and the doors onto the hub itself.
  // They are registered in this server only: there they are there at once, and nowhere else they are twice.
  const commands = [
    { name: "pending", description: "列出还没拍板的卡片" },
    {
      name: "task",
      description: "给 Codex 派一件事",
      options: [
        { name: "text", description: "要 Codex 做的事", type: 3, required: true },
        { name: "project", description: "项目：Musey、MuseLoop 或 杂项；不写就是杂项", type: 3, required: false },
      ],
    },
    { name: "status", description: "中台现在什么样：等你几张卡、在跑几轮、花了多少" },
    {
      name: "runs",
      description: "最近做完的轮次",
      options: [{ name: "rule", description: "只看某条规则", type: 3, required: false }],
    },
    {
      name: "why",
      description: "某一轮的时间线",
      options: [{ name: "id", description: "第几轮", type: 3, required: true }],
    },
    { name: "rules", description: "生效的规则和下次定时" },
    {
      name: "pause",
      description: "暂停一条规则",
      options: [{ name: "rule", description: "规则名", type: 3, required: true }],
    },
    {
      name: "resume",
      description: "恢复一条规则",
      options: [{ name: "rule", description: "规则名", type: 3, required: true }],
    },
    {
      name: "run",
      description: "立即跑一轮某条规则",
      options: [{ name: "rule", description: "规则名", type: 3, required: true }],
    },
  ];
  let botId = "";
  try {
    const application = await rest.application();
    await rest.registerGuildCommands(application.id, guildId, commands);
    botId = String(application.id);
  } catch (error) {
    log(`斜杠命令没注册上：${error}`);
  }
  await serve(context, {
    rest,
    gateway,
    channelOf: (card) => channelOf(directory, projects, card, log),
    emit: (body) => context.hub.event(body, sourceKey || undefined),
    projects,
    answerers,
    botId,
  });
}

/** The server the bot is in, by its number or by its name. */
async function guildOf(rest: DiscordRest, guild: string) {
  if (/^\d+$/.test(guild)) return guild;
  const guilds = await rest.guilds();
  const found = guilds.find((one: any) => one.name === guild);
  if (!found) throw new Error(`Discord 里没有服务器「${guild}」`);
  return String(found.id);
}

/** The project list: where each project's cards go, and where a card with no project goes. */
function readProjects(options: Record<string, unknown>): Projects {
  const home = process.env.MUSELOOP_HOME ?? join(homedir(), ".museloop");
  const file = typeof options.projects === "string" ? options.projects : join(home, "discord-projects.json");
  try {
    return parseProjects(readFileSync(file, "utf8"));
  } catch (error) {
    throw new Error(`读不到项目清单 ${file}：${(error as Error).message}`);
  }
}

/** Who may answer cards, and so who may hand over a task: the same list, in rules.json. */
function readAnswerers(options: Record<string, unknown>): string[] {
  const home = process.env.MUSELOOP_HOME ?? join(homedir(), ".museloop");
  const file = typeof options.rules === "string" ? options.rules : join(home, "rules.json");
  try {
    const rules = JSON.parse(readFileSync(file, "utf8"));
    const answerers = rules?.channels?.discord?.answerers;
    return Array.isArray(answerers) ? answerers.filter((one: any) => typeof one === "string") : [];
  } catch {
    return [];
  }
}

/** The rules as this machine wrote them: the same file the command line reads. */
function readRules(options: Record<string, unknown>): string {
  const home = process.env.MUSELOOP_HOME ?? join(homedir(), ".museloop");
  const file = typeof options.rules === "string" ? options.rules : join(home, "rules.json");
  return readFileSync(file, "utf8");
}
