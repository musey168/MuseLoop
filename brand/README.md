# MuseLoop 小恐龙品牌素材包 · 校正版

## 素材
- `mascot-original.png` — 唯一确认的原始小恐龙主视觉，1024×1024。
- `mascot-cutout.png` — 由原图抠掉浅色背景和脚下地面阴影得到的透明底版本，521×728（按角色原始比例），用于界面内吉祥物、托盘图标和 Logo 的角色底图。
- `app-icon-source.jpg` — 应用图标与 favicon 的母版（白熊云朵，940×940），与应用图标以外的角色素材无关。
- `assets/logos/` — 小恐龙 + MuseLoop / Agent 主标志、反白 SVG 与 PNG 锁定版。
- `assets/icons/` — 应用图标与 favicon（来自 `app-icon-source.jpg`）和头像（来自角色母版）的 SVG 母版、PNG 多尺寸、ICO 与 PWA manifest。
- `assets/social/` — 1200×630 分享卡 SVG 源文件和可直接发布的 PNG。
- `assets/scenes/` — 欢迎页、提示页、空状态图；均使用同一张原图，不改变姿势。
- `assets/tray/coffee-cup.png` — 托盘图标里的咖啡杯（Lucide Coffee，ISC，见 `coffee-cup.LICENSE`）。
- `assets/mascot-tokens.json` — 品牌颜色和尺寸说明。
- `mascot-guidelines.md` — 角色使用和未完成项说明。

## 重要
不包含由文字重新生成的动作图；上一版角色不一致的动作图片已撤下。本包中的 Logo SVG 使用原始 PNG 角色图，文字保持可编辑，不应称作全矢量 Logo。主图背景已烘焙在图像中，不是透明底；需要透明底时用 `mascot-cutout.png`。动作角色素材需要用原图参考编辑或统一 3D 模型制作，未经确认的生成变体不进入正式包。

## 使用
图标 PNG 已按 `assets/icons/icon-sizes.json` 列出的尺寸导出。将同一目录下的 SVG、PNG、ICO 与 `site.webmanifest` 一并保留；社交平台可直接使用 PNG，SVG 作为可编辑源文件。发布前请再检查各 App Store/系统模板的安全区和蒙版规则，并完成商标检索。

## 重新导出
SVG 把图片以 base64 data URI 内嵌（角色图 `data:image/png;base64,...`，应用图标与 favicon 的照片 `data:image/jpeg;base64,...`），因此任何工具都能直接渲染，不依赖相对路径。用 `rsvg-convert` 从 SVG 重新导出各尺寸：

```sh
rsvg-convert -w 1024 -h 1024 assets/icons/museloop-app-icon.svg -o assets/icons/museloop-app-icon-1024.png
rsvg-convert -w 1600 -h 463 assets/logos/museloop-mascot-logo.svg -o assets/logos/museloop-lockup.png
rsvg-convert -w 1200 -h 630 assets/social/museloop-social-card.svg -o assets/social/museloop-social-card-1200x630.png
```

角色图本身改动后（换了 `mascot-original.png`），需要先重建内嵌图与所有 PNG，步骤见 `build.sh`：

```sh
./build.sh
```

`build.sh` 第一步重新生成 `mascot-cutout.png`：先用 4% 泛洪抠掉浅色背景，再在画面下半部分按「蓝度」
（蓝色通道减红色通道）把仍然连到底边的地面和脚下阴影清掉。4% 是背景泛洪的上限，再高会漏进角色手里
那张白卡片；地面判定用 0.27 的蓝度阈值，只清从底边连通出去的部分，角色脚趾上的高光因此不会被误删。

应用图标用 `app-icon-source.jpg`：照片在画板里内缩 40/512 并切圆角，四周留出安全区，macOS 和 Windows 上都不会贴边。favicon 裁到熊头，16 px 下仍能看出轮廓。

托盘图标（菜单栏模板图，黑色 + alpha）由同一张角色图的剪影生成，咖啡杯取自 `assets/tray/coffee-cup.png`（Lucide，ISC）：

```sh
./build-tray.sh ../../../frontend/assets
```
