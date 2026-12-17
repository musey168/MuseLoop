# MuseLoop 小恐龙素材规范 · 校正版

## 唯一角色母版
`mascot-original.png` 是唯一已确认角色图：1024×1024 RGB 图像。其识别特征为蓝紫色圆润幼龙、大圆头、短吻、黑亮眼、小背刺、短肢体、浅色卡片与蓝色闪电。后续正式素材应以这张原图裁切、排版、缩放，不再混入文生图另造的姿势。

## 当前交付文件
- `mascot-original.png`：原版主视觉。
- `mascot-cutout.png`：抠掉浅色背景的透明底版本，界面内使用时用这一份。
- `assets/logos/museloop-mascot-logo.svg`：主标志；角色图 + MuseLoop / Agent 字标。
- `assets/logos/museloop-mascot-logo-reverse.svg`：蓝底反白字标。
- `assets/icons/museloop-app-icon.svg` 及同名 PNG 尺寸组：App 图标母版和平台尺寸。
- `assets/icons/museloop-avatar.svg`、PNG 尺寸组：整张原图缩放并做圆形遮罩，避免切掉角色或纸卡。
- `assets/icons/museloop-favicon.svg`、PNG 尺寸组和 ICO：由完整原图等比例缩放，保留角色全貌。
- `assets/social/`：1200×630 社交分享卡 SVG 与 PNG。
- `assets/scenes/`：欢迎页、提示页、空状态图；全部复用同一张原图，未生成新姿势。
- `assets/mascot-tokens.json`：颜色和画板尺寸。

## 视觉使用
原图和 PNG 尺寸系列都保留同一只恐龙，不更改颜色、比例、材质或表情。Logo SVG 内的角色是原始 PNG 的嵌入图像（base64 data URI），字标为可编辑文字；角色本身不是矢量路径。应用图标、头像、favicon 保留原图浅色背景，`mascot-cutout.png` 才是不带背景的透明底版本。

## 未完成项与质量边界
本包不含新的动作图或动画。要保证新动作仍是同一只恐龙，必须基于原图做参考图编辑，或提供可用的 3D 模型/已批准动作参考；仅以文字生成相似恐龙不符合品牌一致性要求。当前图标的像素尺寸已导出，但发布到商店前仍需按目标平台检查安全区、掩模与对比度；品牌名和图形仍需完成商标检索。
