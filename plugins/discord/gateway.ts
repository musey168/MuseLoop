// The Gateway: one connection to Discord that carries the clicks back. It says who the bot is, keeps the connection
// alive with heartbeats, and hands a dropped connection back to where it was, so the session survives a bad network.
// The facts about the handshake, the heartbeat and the close codes are in docs/research/discord-platform.md.

/** What the client needs from a socket: the built-in WebSocket has all of it, and a test can have its own. */
export type SocketLike = {
  send(data: string): void;
  close(code?: number, reason?: string): void;
  addEventListener(type: string, handler: (event: any) => void): void;
};

export type GatewayOptions = {
  url: string;
  token: string;
  /** Clicks and slash commands need no intent at all; reading messages would. */
  intents?: number;
  create?: (url: string) => SocketLike;
  /** Waited before connecting again; replaced in tests so they don't wait. */
  wait?: (ms: number) => Promise<void>;
  log?: (line: string) => void;
};

/** Close codes Discord says are not worth trying again. */
const FATAL: Record<number, string> = {
  4004: "token 不对或已经过期，重新装一次机器人才行",
  4010: "这个 bot 需要分片",
  4012: "这个 API 版本 Discord 不认",
  4013: "这组 intents Discord 不认",
  4014: "这个 intent 是特权 intent，Discord 后台没开",
};

const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

export class DiscordGateway {
  private readonly options: GatewayOptions;
  private readonly handlers = new Map<string, ((data: any) => void)[]>();
  private readonly create: (url: string) => SocketLike;
  private readonly wait: (ms: number) => Promise<void>;
  private readonly log: (line: string) => void;
  private readonly intents: number;
  private socket?: SocketLike;
  private lastSeq: number | null = null;
  private sessionId: string | undefined;
  private resumeUrl: string | undefined;
  private acked = false;
  private halted = false;
  private readonly wakeups = new Set<() => void>();

  constructor(options: GatewayOptions) {
    this.options = options;
    this.create = options.create ?? ((url) => new WebSocket(url) as unknown as SocketLike);
    this.wait = options.wait ?? sleep;
    this.log = options.log ?? (() => {});
    this.intents = options.intents ?? 0;
  }

  /** What happens to an event of this kind: a click, a slash command, a ready. */
  on(type: string, handler: (data: any) => void) {
    const list = this.handlers.get(type) ?? [];
    list.push(handler);
    this.handlers.set(type, list);
  }

  /** Ends the connection for good: the plugin is stopping. */
  stop() {
    this.halted = true;
    for (const wake of this.wakeups) wake();
    this.wakeups.clear();
    this.socket?.close(1000, "stopped");
  }

  /** Keeps the connection up until the plugin is stopped. */
  async start(signal: AbortSignal) {
    let backoff = 1000;
    while (!signal.aborted && !this.halted) {
      try {
        await this.connect(signal);
        backoff = 1000;
      } catch (error) {
        this.log(`连不上 Discord：${error}`);
      }
      if (signal.aborted || this.halted) return;
      await this.wait(backoff);
      if (signal.aborted || this.halted) return;
      backoff = Math.min(backoff * 2, 30_000);
    }
  }

  /** One connection, until it closes. */
  private connect(signal: AbortSignal) {
    return new Promise<void>((resolve) => {
      const base = this.sessionId ? (this.resumeUrl ?? this.options.url) : this.options.url;
      const url = `${base}${base.includes("?") ? "&" : "?"}v=10&encoding=json`;
      const socket = this.create(url);
      this.socket = socket;
      socket.addEventListener("message", (event: any) => {
        try {
          void this.receive(String(event.data), socket);
        } catch (error) {
          this.log(`看不懂 Discord 的一条消息：${error}`);
        }
      });
      socket.addEventListener("error", (event: any) => {
        this.log(`Discord 连接出错：${event?.message ?? "不知道的原因"}`);
      });
      socket.addEventListener("close", (event: any) => {
        const code = Number(event?.code ?? 0);
        const fatal = FATAL[code];
        if (fatal) {
          this.log(`Discord 不让这个 bot 连了：${fatal}。`);
          this.halted = true;
        } else if (code) {
          this.log(`Discord 断了连接（${code}），一会儿再连。`);
        }
        resolve();
      });
      signal.addEventListener("abort", () => socket.close(1000, "stopped"));
    });
  }

  /** One frame from Discord. */
  private async receive(raw: string, socket: SocketLike) {
    const frame = JSON.parse(raw);
    switch (frame.op) {
      case 10: {
        // Hello: the heartbeat interval, and the first thing to say.
        const interval = Number(frame.d?.heartbeat_interval ?? 45_000);
        void this.heartbeat(interval, socket);
        this.send(
          this.sessionId
            ? { op: 6, d: { token: this.options.token, session_id: this.sessionId, seq: this.lastSeq } }
            : {
                op: 2,
                d: {
                  token: this.options.token,
                  properties: { os: process.platform, browser: "museloop", device: "museloop" },
                  intents: this.intents,
                },
              },
        );
        return;
      }
      case 11:
        this.acked = true;
        return;
      case 1:
        // Discord asks for a beat now.
        this.send({ op: 1, d: this.lastSeq });
        return;
      case 7:
        // Reconnect: the same session, on a new connection.
        this.socket?.close(4000, "reconnect");
        return;
      case 9:
        // Invalid Session: true means the session is still there, false means it is gone.
        if (!frame.d) {
          this.sessionId = undefined;
          this.resumeUrl = undefined;
          this.lastSeq = null;
        }
        this.socket?.close(4000, "invalid session");
        return;
      case 0: {
        if (typeof frame.s === "number") this.lastSeq = frame.s;
        if (frame.t === "READY") {
          this.sessionId = frame.d?.session_id;
          this.resumeUrl = frame.d?.resume_gateway_url;
          this.log("连上 Discord 了，点击和斜杠命令都能收到。");
        }
        for (const handler of this.handlers.get(frame.t) ?? []) handler(frame.d);
        return;
      }
      default:
        return;
    }
  }

  /** One beat, then one beat after that; a connection that stops answering is a dead connection. */
  private async heartbeat(interval: number, socket: SocketLike) {
    await this.pause(interval * Math.random());
    // A heartbeat belongs to the connection that asked for it: after a reconnect it must not write to the new one.
    while (!this.halted && this.socket === socket) {
      this.acked = false;
      this.send({ op: 1, d: this.lastSeq });
      await this.pause(interval);
      if (this.halted) return;
      if (!this.acked && this.socket === socket) {
        this.log("Discord 没有回应心跳，这条连接已经死了，重连一次。");
        this.socket?.close(4000, "no heartbeat ack");
        return;
      }
    }
  }

  private send(frame: unknown) {
    const socket = this.socket;
    if (!socket) return;
    // A socket that is still connecting refuses the write; the next connection says hello again.
    const state = (socket as { readyState?: number }).readyState;
    if (typeof state === "number" && state !== 1) return;
    socket.send(JSON.stringify(frame));
  }

  /** A wait that ends when the plugin stops, so a stopping bot doesn't wait out a long heartbeat. */
  private pause(ms: number) {
    return new Promise<void>((resolve) => {
      const wake = () => {
        clearTimeout(timer);
        resolve();
      };
      const timer = setTimeout(() => {
        this.wakeups.delete(wake);
        resolve();
      }, ms);
      this.wakeups.add(wake);
    });
  }
}
