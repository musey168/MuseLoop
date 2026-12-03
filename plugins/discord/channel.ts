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
import { renderCard } from "./card.ts";
import { DiscordGateway } from "./gateway.ts";
import { Directory, parseProjects, targetOf, targetsOf, type Projects } from "./routing.ts";
import { DiscordRest } from "./rest.ts";

/** What the plugin needs from the outside, so a test can hand it its own. */
export type DiscordDeps = {
  rest: {
    sendMessage(channel: string, body: unknown): Promise<any>;
    editMessage(channel: string, message: string, body: unknown): Promise<any>;
    respond(interaction: string, token: string, body: unknown): Promise<any>;
  };
  gateway: {
    start(signal: AbortSignal): Promise<void>;
    on(type: string, handler: (data: any) => void): void;
    stop(): void;
  };
  /** The channel a card goes to, by the project it belongs to. */
  channelOf(card: Card): Promise<string>;
};

const pause = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

/** A word for the one who asked, and for nobody else: a reply only they can see. */
const toThem = (content: string) => ({ type: 4, data: { content, flags: 64 } });

/** The button says which card it answers: the card's number and the option's. */
const BUTTON = /^c(\d+):(\d+)$/;

export async function serve({ hub, options, log, signal }: ChannelContext, deps: DiscordDeps) {
  const sent = new Map<number, { card: Card; channel: string; message: string }>();
  deps.gateway.on("INTERACTION_CREATE", (data) => {
    void interact(data).catch((error) => log(`click not handled: ${error}`));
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
        const body = renderCard(card);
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
    if (data?.type === 2 && data.data?.name === "pending") return pending(data);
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
    const settled = renderCard({ ...known.card, state, choice });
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
  const directory = new Directory(rest, await guildOf(rest, guild));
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
    log,
  });
  // The slash command that lists the open cards; without it the cards still go out, this one only says they exist.
  try {
    const application = await rest.application();
    await rest.registerCommands(application.id, [{ name: "pending", description: "列出还没拍板的卡片" }]);
  } catch (error) {
    log(`斜杠命令没注册上：${error}`);
  }
  await serve(context, {
    rest,
    gateway,
    channelOf: (card) => channelOf(directory, projects, card, log),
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
