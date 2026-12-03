// A card as Discord sees it: one embed for the words, one button per option while it is still open, nothing to click
// once it is settled. The button carries the card's number and the option's, so a click says which card it answers.
import type { Card } from "../../host/channels.ts";

/** Discord's own limits, so a card that fits the hub still fits the message. */
const TITLE = 256;
const DESCRIPTION = 4096;
const LABEL = 80;
const VALUE = 1024;

const COLOR = { open: 0x3b82f6, decided: 0xf59e0b, done: 0x22c55e, closed: 0x6b7280 } as const;

const cut = (text: string, max: number) => (text.length > max ? text.slice(0, max - 1) + "…" : text);

/** A card as Discord takes it: the words, and the people who may answer. */
export type DiscordCard = {
  content?: string;
  allowed_mentions?: { parse: string[] };
  embeds: any[];
  components: any[];
};

/** What became of the card, in one line: what was picked, and what came of it. */
export function outcomeOf(card: Card) {
  const chosen = card.choice === null ? card.answer : card.options[card.choice];
  if (card.state === "decided") return `你选了「${chosen ?? ""}」，已记录，等待处理。`;
  if (card.state === "done") return `你选了「${chosen ?? ""}」。${card.result ? `已执行：${card.result}` : "已执行。"}`;
  if (card.state === "closed" && card.kind === "ask") return `不用决定了：${card.result ?? ""}`;
  return card.state === "closed" && card.result ? card.result : null;
}

/** One card, as a message: the words in an embed, the options as buttons while there's still something to pick.
 * The people who may answer are named at the top of it: without that, a phone that only hears @mentions hears
 * nothing at all, and the card looks like it never arrived. */
export function renderCard(card: Card, answerers: string[] = []): DiscordCard {
  const outcome = outcomeOf(card);
  const fields =
    card.rule && card.rule !== card.title ? [{ name: "来源", value: cut(card.rule, VALUE), inline: true }] : [];
  const named = answerers
    .filter(Boolean)
    .map((one) => `<@${one}>`)
    .join(" ");
  const embeds = [
    {
      title: cut(card.title, TITLE),
      description: card.text ? cut(card.text, DESCRIPTION) : "",
      ...(fields.length ? { fields } : {}),
      color: COLOR[card.state],
      ...(outcome ? { footer: { text: cut(outcome, VALUE) } } : {}),
    },
  ];
  const body: DiscordCard = {
    // Only the people are named, never @everyone or @here: what a card says is the Agent's words.
    ...(named ? { content: named, allowed_mentions: { parse: ["users"] } } : {}),
    embeds,
    components: [],
  };
  // Discord keeps what an edit leaves out, so a settled card says so with an empty list: the buttons go away.
  if (card.state !== "open") return { ...body, components: [] };
  const buttons = card.options.map((option, index) => ({
    type: 2,
    style: index === card.recommend ? 1 : 2,
    label: cut(option, LABEL),
    custom_id: `c${card.id}:${index}`,
  }));
  const rows: any[] = [{ type: 1, components: buttons }];
  // A channel that only sends words gets the card page instead, as a link of its own.
  if (card.link) rows.push({ type: 1, components: [{ type: 2, style: 5, label: "在卡片页回答", url: card.link }] });
  return { ...body, components: rows };
}
