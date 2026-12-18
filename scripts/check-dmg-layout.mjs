#!/usr/bin/env node
// 校验 DMG 的安装窗口布局（图标坐标、窗口尺寸、背景图、卷图标）。
//
// 移植自旧版 MuseLoop（musey168/MuseLoop-old 的 frontend/scripts/build-mac-dmg.mjs，
// 源文件同时收录在 brand/assets/dmg/build-mac-dmg.mjs.reference）：校验逻辑与旧版逐条一致，
// 只去掉了旧版构建路径里对 electron-builder / app-builder-lib 的依赖，
// 这里只依赖 Node 内置模块，不引入任何 npm 包。
//
//   node scripts/check-dmg-layout.mjs <file.dmg>

import { execFile } from "node:child_process";
import { mkdtemp, readFile, readdir, readlink, realpath, rm, rmdir, stat, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";

const run = promisify(execFile);

export const APP_BUNDLE_NAME = "MuseLoop.app";

// 布局定义：与旧版 DMG_LAYOUT 完全一致（窗口 660x400、图标 128px、图标文字 12px、
// MuseLoop.app 在 (170,184)、Applications 在 (490,184)）。
export const DMG_LAYOUT = Object.freeze({
	window: Object.freeze({ width: 660, height: 400 }),
	iconSize: 128,
	iconTextSize: 12,
	app: Object.freeze({ x: 170, y: 184 }),
	applications: Object.freeze({ x: 490, y: 184 }),
});

function utf16be(text) {
	const buf = Buffer.alloc(text.length * 2);
	for (let i = 0; i < text.length; i++) buf.writeUInt16BE(text.charCodeAt(i), i * 2);
	return buf;
}

// A .DS_Store record is: filename length (u32 BE, in UTF-16 units), the
// filename in UTF-16BE, a four-char record code and a four-char type. Records
// never span B-tree nodes, so a byte search finds them whole.
function findRecord(store, filename, code, type) {
	const name = Buffer.alloc(4);
	name.writeUInt32BE(filename.length);
	const key = Buffer.concat([name, utf16be(filename), Buffer.from(code + type, "latin1")]);
	const at = store.indexOf(key);
	return at < 0 ? -1 : at + key.length;
}

// readDsStoreLayout extracts the records Finder uses to draw the window from a
// .DS_Store buffer: each item's icon position (Iloc), and the volume root's
// window settings (bwsp) and icon-view settings (icvp) as raw binary plists.
export function readDsStoreLayout(store, names) {
	const positions = {};
	for (const name of names) {
		const at = findRecord(store, name, "Iloc", "blob");
		// blob length (16), then x and y as u32 BE.
		if (at >= 0 && at + 12 <= store.length) positions[name] = { x: store.readUInt32BE(at + 4), y: store.readUInt32BE(at + 8) };
	}
	const blob = (code) => {
		const at = findRecord(store, ".", code, "blob");
		if (at < 0 || at + 4 > store.length) return null;
		const length = store.readUInt32BE(at);
		return store.subarray(at + 4, at + 4 + length);
	};
	return { positions, bwsp: blob("bwsp"), icvp: blob("icvp") };
}

async function plistToXml(buf) {
	const dir = await mkdtemp(path.join(tmpdir(), "ao-dmg-plist-"));
	try {
		const file = path.join(dir, "blob.plist");
		await writeFile(file, buf);
		// plutil's json converter rejects <data> values (icvp's backgroundImageAlias),
		// so read the XML form and pick out the scalar keys.
		const { stdout } = await run("plutil", ["-convert", "xml1", "-o", "-", file]);
		return stdout;
	} finally {
		await rm(dir, { recursive: true, force: true });
	}
}

function plistValue(xml, key) {
	const match = new RegExp(`<key>${key}</key>\\s*<(integer|real|string|true|false)\\s*/?>([^<]*)`).exec(xml);
	if (!match) return undefined;
	if (match[1] === "true" || match[1] === "false") return match[1] === "true";
	return match[1] === "string" ? match[2] : Number(match[2]);
}

// validateMountedLayout asserts the layout on a mounted volume and returns the
// list of problems (empty when the window is right).
export async function validateMountedLayout(volume) {
	const problems = [];
	const entries = new Set(await readdir(volume));
	if (!entries.has(APP_BUNDLE_NAME)) problems.push(`missing ${APP_BUNDLE_NAME}`);
	if (!entries.has("Applications")) problems.push("missing Applications link");
	else if ((await readlink(path.join(volume, "Applications")).catch(() => null)) !== "/Applications") {
		problems.push("Applications is not a symlink to /Applications");
	}
	if (!entries.has(".VolumeIcon.icns")) problems.push("missing .VolumeIcon.icns");
	// dmgbuild stores the picture as a hidden .background.<ext> at the volume
	// root; other dmg tools use a .background/ folder. Accept either, once.
	const image = /\.(tiff?|png)$/i;
	const backgrounds = [
		...[...entries].filter((f) => f.startsWith(".background.") && image.test(f)),
		...(entries.has(".background")
			? (await readdir(path.join(volume, ".background"))).filter((f) => image.test(f)).map((f) => `.background/${f}`)
			: []),
	];
	if (backgrounds.length !== 1) problems.push(`expected one background image, found ${backgrounds.length}`);
	else if (/\.tiff?$/i.test(backgrounds[0])) {
		// The @2x art merged in: without it Retina displays upscale the 1x image.
		// Both representations have to be there: the 1x for non-Retina screens,
		// the 2x for Retina ones.
		const { stdout } = await run("tiffutil", ["-info", path.join(volume, backgrounds[0])]);
		for (const [width, height] of [
			[DMG_LAYOUT.window.width, DMG_LAYOUT.window.height],
			[DMG_LAYOUT.window.width * 2, DMG_LAYOUT.window.height * 2],
		]) {
			const want = `Image Width: ${width} Image Length: ${height}`;
			if (!stdout.includes(want)) problems.push(`background has no ${width}x${height} representation`);
		}
	}
	if (!entries.has(".DS_Store")) {
		problems.push("missing .DS_Store (Finder will show the default window)");
		return problems;
	}

	const store = await readFile(path.join(volume, ".DS_Store"));
	const { positions, bwsp, icvp } = readDsStoreLayout(store, [APP_BUNDLE_NAME, "Applications"]);
	for (const [name, want] of [
		[APP_BUNDLE_NAME, DMG_LAYOUT.app],
		["Applications", DMG_LAYOUT.applications],
	]) {
		const got = positions[name];
		if (!got || got.x !== want.x || got.y !== want.y) {
			problems.push(`${name} icon at ${got ? `${got.x},${got.y}` : "no position"}, expected ${want.x},${want.y}`);
		}
	}
	if (!icvp) problems.push("no icon view settings (icvp) in .DS_Store");
	else {
		const xml = await plistToXml(icvp);
		// backgroundType 2 = picture.
		if (plistValue(xml, "backgroundType") !== 2) problems.push("icon view has no background picture");
		const iconSize = plistValue(xml, "iconSize");
		if (iconSize !== DMG_LAYOUT.iconSize) problems.push(`icon size ${iconSize}, expected ${DMG_LAYOUT.iconSize}`);
		const textSize = plistValue(xml, "textSize");
		if (textSize !== DMG_LAYOUT.iconTextSize) problems.push(`icon text size ${textSize}, expected ${DMG_LAYOUT.iconTextSize}`);
	}
	if (!bwsp) problems.push("no window settings (bwsp) in .DS_Store");
	else {
		const bounds = plistValue(await plistToXml(bwsp), "WindowBounds") ?? "";
		const size = /\{\{[-\d.]+, [-\d.]+\}, \{([\d.]+), ([\d.]+)\}\}/.exec(bounds);
		if (!size || Number(size[1]) !== DMG_LAYOUT.window.width || Number(size[2]) !== DMG_LAYOUT.window.height) {
			problems.push(`window bounds ${bounds || "missing"}, expected ${DMG_LAYOUT.window.width}x${DMG_LAYOUT.window.height}`);
		}
	}
	return problems;
}

// checkMacDmgLayout mounts a dmg read-only and hidden from Finder, asserts the
// install window layout, and always detaches. Throws listing every problem.
export async function checkMacDmgLayout(dmg) {
	const dmgPath = path.resolve(dmg);
	if (!(await stat(dmgPath).catch(() => null))?.isFile()) throw new Error(`${dmgPath} is not a file`);
	// realpath: hdiutil reports /private/var/..., not the /var/... tmpdir() gives.
	const mountRoot = await realpath(await mkdtemp(path.join(tmpdir(), "ao-dmg-check-")));
	const { stdout } = await run("hdiutil", [
		"attach",
		"-readonly",
		"-nobrowse",
		"-noautoopen",
		"-noverify",
		"-mountroot",
		mountRoot,
		dmgPath,
	]);
	// Detach by the whole-image device (first /dev/diskN line), so a mount this
	// code fails to locate is still never left attached.
	const device = /^(\/dev\/disk\d+)\s/m.exec(stdout)?.[1];
	const volume = stdout
		.split("\n")
		.map((line) => line.split("\t").at(-1)?.trim())
		.find((mount) => mount?.startsWith(`${mountRoot}/`));
	try {
		if (!volume) throw new Error(`could not find the mounted volume for ${dmgPath}:\n${stdout}`);
		const problems = await validateMountedLayout(volume);
		if (problems.length) {
			throw new Error(`${dmgPath} has no usable install window layout:\n  - ${problems.join("\n  - ")}`);
		}
		console.log(`[dmg] layout ok: ${dmgPath}`);
	} finally {
		const target = device ?? volume;
		if (target) {
			await run("hdiutil", ["detach", target, "-quiet"]).catch(() => run("hdiutil", ["detach", target, "-force", "-quiet"]));
		}
		await rmdir(mountRoot).catch(() => undefined);
	}
}

// fileURLToPath, not new URL(import.meta.url).pathname: the latter stays
// percent-encoded, so a repository path with a space or a non-ASCII character
// would never compare equal and the check would silently do nothing.
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
	try {
		const dmg = process.argv[2];
		if (!dmg) throw new Error("usage: check-dmg-layout.mjs <file.dmg>");
		await checkMacDmgLayout(dmg);
	} catch (error) {
		console.error(error instanceof Error ? error.message : error);
		process.exit(1);
	}
}
