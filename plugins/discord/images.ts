// The pictures in a message: fetched from Discord and put on this machine, so the Agent can look at them.
// A picture that cannot be fetched is left out and said in the log: the words of the message still arrive.
import { mkdir, writeFile } from "node:fs/promises";
import path from "node:path";

/** How many pictures of one message are kept: more than this and the round carries more than it can use. */
const MAX_PICTURES = 4;

/** Discord's own limit for a file without Nitro; a bigger one is left alone rather than pulled down. */
const MAX_BYTES = 25 * 1024 * 1024;

const BY_NAME = /\.(png|jpe?g|gif|webp|bmp)$/i;

/** What the plugin needs to pull a picture down; the built-in fetch, replaced in tests. */
export type Fetch = (url: string) => Promise<Pick<Response, "ok" | "status" | "arrayBuffer">>;

/** The name a picture is saved under: its own, without the parts a path is made of. */
const safeName = (name: string, index: number) => {
  const clean = name.replace(/[/\\]/g, "_").replace(/^\.+/, "").trim().slice(0, 80);
  return clean && BY_NAME.test(clean) ? clean : `picture-${index + 1}.png`;
};

/** The pictures in a message, put on this machine: their paths, in the order they came. */
export async function savePictures(
  attachments: any[],
  options: { dir: string; fetch?: Fetch; log?: (line: string) => void },
): Promise<string[]> {
  const log = options.log ?? (() => {});
  const wanted = (attachments ?? []).filter(
    (one: any) => String(one?.content_type ?? "").startsWith("image/") || BY_NAME.test(String(one?.filename ?? "")),
  );
  const saved: string[] = [];
  for (const [index, file] of wanted.slice(0, MAX_PICTURES).entries()) {
    const url = String(file?.url ?? "");
    if (!url) continue;
    try {
      const response = await (options.fetch ?? fetch)(url);
      if (!response.ok) {
        log(`图没下下来（${response.status}）：${url}`);
        continue;
      }
      const bytes = new Uint8Array(await response.arrayBuffer());
      if (bytes.byteLength > MAX_BYTES) {
        log("图太大了，没存下来");
        continue;
      }
      await mkdir(options.dir, { recursive: true });
      const full = path.join(options.dir, safeName(String(file?.filename ?? ""), index));
      await writeFile(full, bytes);
      saved.push(full);
    } catch (error) {
      log(`图没存下来：${(error as Error).message}`);
    }
  }
  return saved;
}
