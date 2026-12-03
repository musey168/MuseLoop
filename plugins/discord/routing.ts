// Where a card goes: the project it belongs to, and the channel that project keeps its cards in. Discord has no
// folders, so a category is a channel of type 4; a channel that is already there is used as it is, and one that is
// missing is made.
import type { DiscordRest } from "./rest.ts";

export type Target = {
  category?: string;
  channel: string; /** The event type this project answers to, when its name is not ASCII. */
  type?: string;
  /** A channel the owner talks to the Agent in: what is written there is work for it. */
  chat?: boolean;
};
export type Projects = { default?: Target; projects?: Record<string, Target> };

/** The project's channel for a card: the first tag that names a project, or the default one. */
export function targetOf(projects: Projects, tags?: string[]) {
  for (const tag of tags ?? []) {
    const name = Object.keys(projects.projects ?? {}).find((key) => key.toLowerCase() === tag.toLowerCase());
    if (name) return projects.projects![name];
  }
  return projects.default;
}

/** Every channel in the list: the default one and each project's. */
export function targetsOf(projects: Projects): Target[] {
  const all = [projects.default, ...Object.values(projects.projects ?? {})];
  return all.filter((one): one is Target => Boolean(one));
}

const target = (value: any, where: string): Target => {
  if (!value || typeof value !== "object") throw new Error(`${where} 要写成 { category, channel }`);
  const channel = value.channel;
  if (typeof channel !== "string" || !channel.trim()) throw new Error(`${where} 少了 channel`);
  const category = value.category;
  if (category !== undefined && (typeof category !== "string" || !category.trim()))
    throw new Error(`${where} 的 category 要么不写，要么写文字`);
  const type = value.type;
  if (type !== undefined && (typeof type !== "string" || !/^[a-z][a-z0-9-]*$/.test(type)))
    throw new Error(`${where} 的 type 要么不写，要么写小写字母、数字和 -`);
  const chat = value.chat;
  if (chat !== undefined && typeof chat !== "boolean")
    throw new Error(`${where} 的 chat 要么不写，要么写 true 或 false`);
  return {
    channel: channel.trim(),
    ...(category ? { category: category.trim() } : {}),
    ...(type ? { type } : {}),
    ...(chat ? { chat: true } : {}),
  };
};

/** The project list, as written: which project keeps its cards where, and where a card with no project goes. */
export function parseProjects(text: string): Projects {
  let parsed: any;
  try {
    parsed = JSON.parse(text);
  } catch (error) {
    throw new Error(`项目清单不是 JSON：${(error as Error).message}`);
  }
  if (!parsed || typeof parsed !== "object") throw new Error("项目清单要是一个对象");
  const projects: Projects = {};
  if (parsed.default) projects.default = target(parsed.default, "项目清单的 default");
  for (const [name, value] of Object.entries(parsed.projects ?? {})) {
    projects.projects ??= {};
    projects.projects[name] = target(value, `项目 ${name}`);
  }
  if (!projects.default && !Object.keys(projects.projects ?? {}).length)
    throw new Error("项目清单里没有 default，也没有项目");
  return projects;
}

/** The project a task names, and the event type it answers to: the name in ASCII, or the one the list gives. */
export function projectOf(projects: Projects, asked: string): { name: string; type: string } | undefined {
  const name = Object.keys(projects.projects ?? {}).find((key) => key.toLowerCase() === asked.toLowerCase());
  if (!name) return undefined;
  const target = projects.projects![name];
  const type =
    target.type ??
    name
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, "-")
      .replace(/^-|-$/g, "");
  return type ? { name, type } : undefined;
}

/** The project a channel belongs to, by the channel's name: Discord gives an id, the list gives the names. */
export function projectByChannel(projects: Projects, channel: string): { name: string; target: Target } | undefined {
  const wanted = channel.toLowerCase();
  for (const [name, target] of Object.entries(projects.projects ?? {})) {
    if (target.channel.toLowerCase() === wanted) return { name, target };
  }
  return undefined;
}

/** The channels of one server, and the making of the ones that are missing. */
export class Directory {
  private readonly found = new Map<string, string>();
  private readonly rest: DiscordRest;
  private readonly guild: string;
  constructor(rest: DiscordRest, guild: string) {
    this.rest = rest;
    this.guild = guild;
  }

  /** The id of the channel a card goes to, made if it isn't there yet. */
  async channelOf(target: Target) {
    const key = `${target.category ?? ""}/${target.channel}`;
    const known = this.found.get(key);
    if (known) return known;
    const channels = await this.rest.listChannels(this.guild);
    let parent: string | undefined;
    if (target.category) {
      const category = channels.find((c: any) => c.type === 4 && c.name === target.category);
      parent = category?.id;
      if (!parent) {
        const made = await this.rest.createCategory(this.guild, target.category);
        parent = made.id;
      }
    }
    const channel = channels.find(
      (c: any) => c.type === 0 && c.name === target.channel && (c.parent_id ?? undefined) === parent,
    );
    const id = channel?.id ?? (await this.rest.createChannel(this.guild, target.channel, parent)).id;
    this.found.set(key, id);
    return id;
  }
}
