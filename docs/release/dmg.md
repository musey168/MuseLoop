# DMG 安装包：构建与校验

面向用户的安装包是 macOS 的 DMG：双击打开，左边是 `MuseLoop.app`，右边是 `Applications`，
中间是箭头与「drag to Applications」的提示，把 app 拖到 `Applications` 即完成安装。

本文件写清三件事：怎么构建、怎么校验、产物由哪个版本号与素材决定。

## 一、构建

前置：先出 `.app`，再包 DMG。

```bash
scripts/package-app.sh                 # -> .build/package/MuseLoop.app（ad-hoc 签名）
scripts/make-dmg.sh                    # -> .build/package/MuseLoop-<版本>.dmg
```

`scripts/make-dmg.sh` 也可以直接吃一个已有的 `.app`：

```bash
scripts/make-dmg.sh /path/to/MuseLoop.app
```

环境变量：

| 变量 | 作用 | 默认值 |
| --- | --- | --- |
| `MUSELOOP_APP_PATH` | 待打包的 `.app` | `.build/package/MuseLoop.app` |
| `MUSELOOP_DMG_DIR` | DMG 输出目录 | `.build/package` |
| `MUSELOOP_NO_BOOTSTRAP=1` | 不自动安装 `dmgbuild`，缺工具时退回朴素 DMG | 关 |

`dmgbuild` 装在仓库内的 `.build-tools/dmg/venv`，不污染系统 Python 环境。
拿不到 `dmgbuild` 时脚本会退回朴素 DMG：那种 DMG **没有安装窗口布局与背景**，
不能当成发布产物，只用于应急。脚本输出会明写「布局模式：plain」。

## 二、布局与背景的来源

布局常量与旧版 MuseLoop（`musey168/MuseLoop-old` 的 `frontend/scripts/build-mac-dmg.mjs`）逐项一致：

| 项 | 值 |
| --- | --- |
| 窗口 | 660 × 400 |
| 图标尺寸 | 128 |
| 图标文字尺寸 | 12 |
| `MuseLoop.app` 位置 | (170, 184) |
| `Applications` 位置 | (490, 184) |

旧版脚本原文收录在 `brand/assets/dmg/build-mac-dmg.mjs.reference`，只作参考，**不要在本仓库运行**：
它按旧版口径写，引用 `frontend/assets/…`、`makers/maker-dmg.ts`、`electron-builder` 等本仓库
不存在的路径与依赖。本仓库的实现是 `scripts/make-dmg.sh`（构建）与
`scripts/check-dmg-layout.mjs`（校验）。

背景素材在 `brand/assets/dmg/`：`background.png`（1x）、`background@2x.png`（2x）、`background.svg`。

**判定「与旧版一模一样」以 PNG 为准**：`background.png` 与 `background@2x.png` 与旧版
字节完全相同，是实际打进 DMG 的画面；`background.svg` 与旧版的差异只有注释文字
（本仓库把「怎么渲染」改成了「来源与不可重渲染的原因」），**不要按 SVG 字节比对判不合格**。

## 三、校验

对任意一个 DMG 校验安装窗口布局：

```bash
node scripts/check-dmg-layout.mjs .build/package/MuseLoop-0.1.0.dmg
# [dmg] layout ok: .../MuseLoop-0.1.0.dmg
```

校验项（只读挂载，验完自动卸载）：

- 卷内有 `MuseLoop.app`；`Applications` 是指向 `/Applications` 的符号链接；
- 有 `.VolumeIcon.icns`（卷图标）；
- 背景图恰好一张，且同时带 660×400 与 1320×800 两套（Retina 不糊）；
- `.DS_Store` 里两个图标的坐标恰为 (170, 184) 与 (490, 184)；
- 窗口大小 660×400，图标 128，图标文字 12，背景类型为图片。

`scripts/make-dmg.sh` 收尾时会自己跑一遍 `hdiutil verify`、挂载检查、`codesign --verify`
与这项布局校验，全绿才算构建完成。

## 四、产物名与版本号

DMG 文件名是 `MuseLoop-<版本>.dmg`。版本号取自 `app/packaging/Info.plist` 的
`CFBundleShortVersionString`；读不到时退回 App 自带的 `Info.plist`，再读不到用 `0.0.0`。

所以产物与 commit 的绑定关系是：

```bash
git rev-parse HEAD                    # 这次 DMG 由哪个 commit 构建
git log -1 --format=%h -- app/packaging/Info.plist   # 版本号最后改动在哪个 commit
```

发布时把这两行和 DMG 的 sha256 一起记进发版记录，产物才可追溯。

## 五、发给用户之前

1. `scripts/package-app.sh` 与 `scripts/make-dmg.sh` 都跑通，输出「布局模式：dmgbuild」；
2. `node scripts/check-dmg-layout.mjs <dmg>` 输出 `layout ok`；
3. 双击打开 DMG，确认左 app / 右 Applications / 中间箭头与提示都在；
4. 记录 commit、版本号、sha256。

未签名（ad-hoc）的 App 在别的 Mac 上打开会被 Gatekeeper 拦；对外分发需要走
Apple Developer ID 签名与公证，这一步不在本文档范围内。
