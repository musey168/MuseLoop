// Discord's REST side, over the built-in fetch: no library, no dependency. Discord answers with JSON meant for a
// program, so every refusal is turned into a sentence the owner can act on: which permission is missing, where to open
// it. The rate limit is waited out rather than thrown away: a card that got limited is still a card somebody waits for.

export const DEFAULT_BASE = "https://discord.com/api/v10";

/** What each call needs from the bot's role, so a refusal can name it. */
const NEEDS = {
  send: "SEND_MESSAGES、EMBED_LINKS、VIEW_CHANNEL",
  read: "VIEW_CHANNEL、READ_MESSAGE_HISTORY",
  manage: "MANAGE_CHANNELS",
  commands: "USE_APPLICATION_COMMANDS",
  react: "ADD_REACTIONS",
} as const;

export type DiscordRestOptions = {
  token: string;
  base?: string;
  /** Replaced in tests; the real one is the built-in fetch. */
  fetch?: typeof fetch;
  /** Replaced in tests; the real one waits. */
  wait?: (ms: number) => Promise<void>;
};

export class DiscordError extends Error {
  readonly code: number;
  readonly status: number;
  constructor(status: number, code: number, message: string) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

export class DiscordRest {
  readonly base: string;
  private readonly token: string;
  private readonly send: typeof fetch;
  private readonly wait: (ms: number) => Promise<void>;

  constructor(options: DiscordRestOptions) {
    this.token = options.token;
    this.base = (options.base ?? DEFAULT_BASE).replace(/\/$/, "");
    this.send = options.fetch ?? fetch;
    this.wait = options.wait ?? sleep;
  }

  /** One request: the bot's name, the answer as JSON, and a refusal said in words the owner can act on. */
  async call<T = any>(method: string, path: string, body?: unknown, needs?: string): Promise<T> {
    const headers: Record<string, string> = {
      Authorization: `Bot ${this.token}`,
      "User-Agent": "DiscordBot (https://github.com/musey168/MuseLoop, 1.0)",
    };
    if (body !== undefined) headers["Content-Type"] = "application/json";
    for (let attempt = 0; ; attempt++) {
      let response: Response;
      try {
        response = await this.send(`${this.base}${path}`, {
          method,
          headers,
          ...(body === undefined ? {} : { body: JSON.stringify(body) }),
        });
      } catch (error) {
        // The network's own words: no route, refused, or a proxy that isn't there.
        const why = (error as any)?.cause?.message ?? (error as Error).message;
        throw new DiscordError(0, 0, `连不上 Discord（${path}）：${why}。这台机器可能需要代理。`);
      }
      const said = await response.text();
      let parsed: any = null;
      try {
        parsed = said ? JSON.parse(said) : null;
      } catch {
        parsed = null;
      }
      // A rate limit is not a refusal: wait what Discord says and send it again.
      if (response.status === 429) {
        const after = Number(parsed?.retry_after ?? response.headers.get("retry-after") ?? 1);
        if (attempt >= 4) throw new DiscordError(429, 0, `Discord 一直限流，等了 ${attempt} 次还是没过去，稍后再试。`);
        await this.wait(Math.max(0, after * 1000));
        continue;
      }
      if (!response.ok) throw this.refusal(response.status, parsed, needs);
      return parsed as T;
    }
  }

  /** Discord's refusal, said in Chinese, with the permission it wants named. */
  private refusal(status: number, body: any, needs?: string) {
    const code = typeof body?.code === "number" ? body.code : 0;
    if (code === 50013 || status === 403)
      return new DiscordError(
        status,
        code,
        `Discord 说这个机器人没有权限${needs ? `（要 ${needs}）` : ""}：在服务器设置的角色里给这个角色开上再试。`,
      );
    if (code === 10003) return new DiscordError(status, code, "Discord 说找不到这个频道，它多半已经被删了。");
    if (code === 10004) return new DiscordError(status, code, "Discord 说找不到这个服务器，机器人不在里面。");
    if (code === 10007 || code === 10008)
      return new DiscordError(status, code, "Discord 说找不到这个人，机器人可能没有这个服务器。");
    if (code === 50035) return new DiscordError(status, code, "Discord 说这条消息的格式不对。");
    if (status === 401) return new DiscordError(status, code, "Discord 说这个机器人的 token 不对或已经过期。");
    if (status === 404) return new DiscordError(status, code, "Discord 说找不到这个地址。");
    const said = typeof body?.message === "string" ? body.message : "";
    return new DiscordError(
      status,
      code,
      `Discord 拒绝了这次请求（${status}${code ? `/${code}` : ""}）${said ? `：${said}` : ""}。`,
    );
  }

  sendMessage(channel: string, body: unknown) {
    return this.call("POST", `/channels/${channel}/messages`, body, NEEDS.send);
  }

  editMessage(channel: string, message: string, body: unknown) {
    return this.call("PATCH", `/channels/${channel}/messages/${message}`, body, NEEDS.send);
  }

  listChannels(guild: string) {
    return this.call<any[]>("GET", `/guilds/${guild}/channels`, undefined, NEEDS.read);
  }

  /** One channel: its name is what says which project a message in it belongs to. */
  getChannel(channel: string) {
    return this.call<any>("GET", `/channels/${channel}`, undefined, NEEDS.read);
  }

  /** A mark on the message: the one who wrote it sees that it was taken in, without another word in the channel. */
  addReaction(channel: string, message: string, emoji: string) {
    return this.call(
      "PUT",
      `/channels/${channel}/messages/${message}/reactions/${encodeURIComponent(emoji)}/@me`,
      undefined,
      NEEDS.react,
    );
  }

  guilds() {
    return this.call<any[]>("GET", "/users/@me/guilds");
  }

  /** Discord has no endpoint of its own for a category: it is a channel of type 4. */
  createCategory(guild: string, name: string) {
    return this.call<any>("POST", `/guilds/${guild}/channels`, { name, type: 4 }, NEEDS.manage);
  }

  createChannel(guild: string, name: string, parent?: string) {
    return this.call<any>(
      "POST",
      `/guilds/${guild}/channels`,
      { name, type: 0, ...(parent ? { parent_id: parent } : {}) },
      NEEDS.manage,
    );
  }

  /** The application this bot belongs to: its id is what the interaction paths need. */
  application() {
    return this.call<any>("GET", "/oauth2/applications/@me");
  }

  /** Answers an interaction: the click that has to be answered within three seconds, or the message it changes. */
  respond(interaction: string, token: string, body: unknown) {
    return this.call("POST", `/interactions/${interaction}/${token}/callback`, body);
  }

  /** The slash commands a bot offers, registered for the whole server. */
  registerCommands(application: string, commands: unknown[]) {
    return this.call("PUT", `/applications/${application}/commands`, commands, NEEDS.commands);
  }
  /** The same commands in one server: they are there at once, where the global ones take a while to arrive. */
  registerGuildCommands(application: string, guild: string, commands: unknown[]) {
    return this.call("PUT", `/applications/${application}/guilds/${guild}/commands`, commands, NEEDS.commands);
  }
}
