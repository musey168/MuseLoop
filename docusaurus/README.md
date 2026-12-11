# museloop 文档站

本目录是 museloop 的文档站，基于 [Docusaurus](https://docusaurus.io/) 构建。

站点通过 GitHub Pages 部署到 https://musey168.github.io/museloop/。

## 本地开发

```bash
cd docusaurus
npm install
npm run start
```

这会在 `http://localhost:3000/museloop/` 启动本地开发服务器，支持热重载。

## 构建

```bash
npm run build
```

这会把静态内容生成到 `build` 目录。

## 依赖安全

用 npm 10+ 和 `npm ci` 安装已提交的依赖图，并应用它的本地安全补丁。不要禁用安装脚本：
`postinstall` 会执行 `patch-package --patch-dir ../patches --error-on-fail`。
`npm run build` 在组装课程和站点之前会先跑 `npm run test:dependencies`；更新依赖时
也可以单独跑同样的检查。

相关的依赖安全控制包括：

- **`braces`** 通过私有本地 `braces-compat` 适配器解析到公开发布的第三方 MIT
  分叉版本 `@dieub/braces-depth-guard@3.0.3-pn.3`，该分叉版本与 Web UI 和
  MCP Apps 工具链共用。未改动的分叉版本 tarball
  [已随仓库分发](../vendor/README.md)，因此全新安装不依赖它所在 registry 的可用性。
  适配器只做重新导出；请保留 `.npmrc` 的 `install-links=false` 设置，并在安装项目时
  包含 `braces-compat/` 和 `../vendor/`。它替换了受影响的原版实现，同时保留带引号和
  转义模式的行为，并把解析与递归 AST 深度限制在 100（或更低的 `maxDepth`）。
  `chokidar` 和 `micromatch` 都在现有的 `braces` 导入下解析到该分叉版本。
  [`../patches/@dieub+braces-depth-guard+3.0.3-pn.3.patch`](../patches/@dieub+braces-depth-guard+3.0.3-pn.3.patch)
  保留了我们额外加的对无环祖先遍历的深度限制；该分叉版本本身已拒绝父级环。
  这不是上游官方修复版，也不是扫描器豁免。来源与出处的核验、精确版本要求，
  以及恢复到官方发布的条件，见 [SECURITY.md](../SECURITY.md#local-dependency-mitigations)。
- **`http-cache-semantics`** 要求 `^4.3.0`，超出了目前记录的受影响范围
  [GHSA-ch52-4w7c-c8xp](https://github.com/advisories/GHSA-ch52-4w7c-c8xp)。
  该公告对 `max-stale` 的解读
  [维护者有异议](https://github.com/kornelski/http-cache-semantics/issues/56#issuecomment-5975759591)；
  本次升级并不声称改变这一行为。相关检查保留了 private/no-store 响应不落盘、
  允许复用过期的 public 响应，并覆盖该版本更严格的通配符 `Vary` 处理。
- **`postcss-selector-parser`** 在 v6 和 v7 两个消费方版本范围内都要求 `^7.1.6`。
  v6 这条线没有针对 CVE-2026-104844 的修复版本。检查项覆盖选择器序列化与类遍历的
  回归，以及与现有 PostCSS 插件的整站构建兼容性。
- **`shell-quote`** 要求 `^1.11.0` 以修复
  [GHSA-pqg4-j6r4-53mv](https://github.com/advisories/GHSA-pqg4-j6r4-53mv)
  （CVE-2026-102422）。它在注释标记之后的参数中拒绝行终止符。测试覆盖
  `launch-editor` 解析到的依赖，包括已解析的注释和不相邻的参数，同时保留注释之前的
  普通引号与多行参数行为。
- **`tinypool`** 固定为 `2.1.2`，该版本修复了 CVE-2026-104848 和
  CVE-2026-104849。Docusaurus 仍然请求 v1；v2 支持 Node 20 和 Node 22+，
  与经过测试的站点工具链一致。依赖测试套件覆盖 worker 创建、任务执行、清理，
  以及 Docusaurus 消费的 worker 数据与状态布局。在 Docusaurus 自行选用修复版本之前，
  请保留这个覆盖。
- **`websocket-driver`** 被覆盖为 `^0.8.1`（实际解析到 `0.8.3`），
  修复了 CVE-2026-140001 到 CVE-2026-140005。`sockjs` 的最新版本 0.3.24
  仍然声明 `^0.7.4`。`webpack-dev-server` 只在设置 `webSocketServer: 'sockjs'`
  时才加载 `sockjs`，因此默认开发服务器用的是 `ws`。直接针对 `sockjs` 的 echo 检查
  （裸端点与 SockJS 帧端点、大帧、分片帧和空帧）在 `0.8.3` 上与在 `0.7.5` 上表现一致。
  在 `sockjs` 允许 `0.8.x` 之前，请保留这个覆盖。

lockfile 里还包含以下依赖的上游安全版本：`source-map-js`（`1.2.2`）、
`compression`（`1.8.2`）、`proxy-addr`（`2.0.8`）、`joi`（`17.13.8`）、
`cross-spawn`（`7.1.2`）、`http-proxy-middleware`（`2.0.12`）和
`ws`（`7.5.14`、`8.23.1`）。Source-map 的回归检查覆盖常规映射、非法偏移，
以及直接与嵌套聚合的行数上限。要更新所有受影响的工具链，而不是只更新某个
Dependabot PR 里点名的 lockfile。

这些依赖属于文档站的构建/开发工具链；GitHub Pages 托管的是构建产物静态站点。
这里没有屏蔽任何告警。

仓库的 [Dependency Security 门禁](../SECURITY.md#full-dependency-gate)
会在每次 PR/`main` 的 CI 运行以及每周对完整的锁定依赖图做审计。它把已安装缓解措施的
验证结果与尚未处理的公告分开报告。改动随仓库分发的归档、共享补丁或 braces 测试，
也会触发文档站构建。

## 添加文档

1. 按现有目录结构往 `docs/` 里添加 markdown 文件
2. 新增页面时更新 `sidebars.ts`
3. 运行 `npm run build` 验证没有断链
4. 提交 PR —— 变更合并到 `main` 后站点会自动部署

## 添加博客文章

文章放在 `blog/` 下，每篇文章一个目录（`blog/YYYY-MM-DD-short-slug/index.md`）。
作者和标签来自注册表，而不是自由格式的 front matter：作者不在 `blog/authors.yml`、
标签不在 `blog/tags.yml`，或文章缺少 `{/* truncate */}` 标记，构建都会失败。

完整流程和风格规则见[写博客](../CONTRIBUTING.md#writing-a-blog-post)。

## 在 fork 上部署

`Docs site` 工作流（`.github/workflows/gh-pages.yml`）在拉取请求时始终构建站点，
并在推送到 `main` 时构建，以便你能拿到构建信号；但默认只有在上游仓库
（`musey168/museloop`）上才会**部署**到 GitHub Pages。在 fork 上，`deploy` job
会被跳过 —— 这样可以避免工作流因为 `Error: Failed to create deployment
... 404` 而失败（`actions/deploy-pages` 报错是因为大多数 fork 没有启用
GitHub Pages）。

如果你维护着某个 fork，并希望它发布自己的文档站，需要显式开启：

1. 在你的 fork 里进入 **Settings → Pages**，把 **Source** 设为 **GitHub
   Actions**。
2. 进入 **Settings → Secrets and variables → Actions → Variables**，添加一个
   名为 `DEPLOY_DOCS_PAGES` 的仓库变量，值为 `true`。
3. 推送到 `main`（或重新运行工作流）。此时 `deploy` job 会运行并发布到
   `https://<your-username>.github.io/museloop/`。

不做上面两步，就让 `DEPLOY_DOCS_PAGES` 保持未设置（或 `false`），这样 deploy job
保持禁用，工作流也不会在你的 fork 上失败。

## 目录结构

```
docusaurus/
├── docs/                  # Markdown documentation content
│   ├── intro.md
│   ├── getting-started/
│   ├── core-concepts/
│   ├── patterns/
│   ├── features/
│   ├── guides/
│   └── reference/
├── blog/                  # Blog posts, one directory per post
│   ├── authors.yml        # Registry of blog authors (enforced at build time)
│   └── tags.yml           # Registry of blog tags (enforced at build time)
├── course-src/            # Interactive course sources (assembled into static/)
│   ├── build.sh           # Concatenates each course into a single page
│   ├── shared/            # styles.css + main.js shared by both courses
│   ├── fundamentals/      # _base.html, _footer.html, modules/
│   └── advanced/          # _base.html, _footer.html, modules/
├── src/                   # Custom React components and pages
├── static/                # Static assets, plus the generated courses
├── docusaurus.config.ts   # Main site configuration
└── sidebars.ts            # Sidebar navigation structure
```

## 交互式课程

`course-src/` 下的两门课程是纯 HTML，由 `course-src/build.sh` 组装成
`static/course/`、`static/course-advanced/` 和 `static/course-assets/`。
产物在 gitignore 中，并由 `prebuild` 和 `prestart` npm 脚本自动重建，所以要改
`course-src/` 里的源文件，永远不要改组装出来的页面。

不做整站构建、只想重建课程：

```bash
npm run build-courses
```

## 品牌素材

`static/img/` 里放的是 logo。这个标记是一只小恐龙，尾巴卷成一个环：环对应名字里的
loop，头则是跑在环里的智能体。`museloop-mark.svg` 是标准几何图形。

| 文件 | 用途 |
| --- | --- |
| `museloop-mark.svg` | 亮色模式下的导航栏 |
| `museloop-mark-dark.svg` | 暗色模式下的导航栏 |
| `favicon.svg` | `favicon.ico` 的源文件 |
| `favicon.ico` | `docusaurus.config.ts` 里的 `favicon`，以及 Web 仪表盘 |
| `museloop-social-card.svg` | 下方卡片的源文件 |
| `museloop-social-card.png` | `themeConfig.image` 和 GitHub 仓库社交预览 |
| `museloop-lockup.svg` | 亮色组合图的源文件 |
| `museloop-lockup-dark.svg` | 暗色组合图的源文件 |
| `museloop-lockup.png` / `museloop-lockup-dark.png` | `src/pages/index.tsx` 里首页的主视觉标题，由 `ThemedImage` 切换 |

这套几何图形有三份拷贝：`museloop-mark.svg`（标准）、
`museloop-mark-dark.svg` 和 `web/src/components/MuseloopMark.tsx`。最后一份是内联的，
而不是作为资源加载，因为在 32px 下这个图标比加载它所需的 HTTP 请求还小，而进入
Python wheel 的只有仪表盘的构建产物（pyproject.toml 里的 `src/museloop/web_ui/**`）
—— 把 logo 排除在资源管线之外，就少一个需要随包分发、可能丢失的文件。

之所以有暗色变体，是因为暗色模式下导航栏被画成纯黑（见 `src/css/custom.css`
里的导航栏背景覆盖），而亮色变体的翠绿在那里只有 3.4:1，离 WCAG 对图形对象 3:1
的下限太近，在 32px 下不够舒适。暗色文件换成 emerald 400（在黑底上是 10.8:1），
其他一概不动。

`favicon.svg` 复用与标记相同的几何图形，只是去掉鼻孔和嘴：在 16px 下这两个细节都
看不出来，保留只会让文件看起来比实际渲染的更复杂。

卡片以 PNG 提交，因为 GitHub 的社交预览和 `og:image` 的消费方都不接受 SVG。
它只承载名称和标语，不带仓库 URL：作为预览时 URL 会出现在它所指向的页面上，
而在展开（unfurl）时链接本身就是被展开的内容。改完源文件要重新生成卡片 —— 文字基线
是按标记的墨水框量出来的，所以改动字号或标记的 transform 后要重新检查居中：

```bash
cd static/img
rsvg-convert -w 1280 -h 640 museloop-social-card.svg -o museloop-social-card.png
```

`favicon.ico` 是三种尺寸（16/32/48）的容器，由 `favicon.svg` 打包而成，光靠
`rsvg-convert` 写不出来。在仓库根目录用下面的命令重建：

```bash
python3 scripts/build_favicon.py
```

该脚本还会写出 `web/public/favicon.ico` 和 `web/public/favicon.svg`。
Web 仪表盘需要自己的副本，因为 Vite 只发布 `web/public/` 下的内容，Docusaurus 只发布
`docusaurus/static/` 下的内容，两边都不能指向对方的文件。要跑脚本，不要手工改任何
一份副本，这样两份就不会走样。

组合图把标记和文字标志放在一起，是唯一完整展示 logo 的素材。它以 PNG 发布，原因
和卡片一样，但还有一个更关键的理由：文字标志是活的 `<text>`，页面上放 SVG 会用每位
*访问者*恰好装了的字体来渲染，logo 就会因机器而异。在作者侧栅格化能把它固定下来。

### 品牌字体

文字标志用的是 **Inter Bold**，组合图和社交卡片都是。Inter 不是任何平台上的系统
字体，所以必须先安装，才能重新生成任何含文字的素材。没有它，`rsvg-convert` 会静默
回退到 Arial，写出一个看起来不对、却没有任何报错提示的文件。

Inter 采用 SIL Open Font License。可以系统级安装，也可以只作用于这一条命令：

```bash
curl -sLo /tmp/inter.zip https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip
mkdir -p /tmp/interfonts/fonts
unzip -jo /tmp/inter.zip 'extras/ttf/Inter-Bold.ttf' 'extras/ttf/Inter-Regular.ttf' \
  -d /tmp/interfonts/fonts
export XDG_DATA_HOME=/tmp/interfonts     # fontconfig reads $XDG_DATA_HOME/fonts
fc-match Inter:bold                      # must print Inter-Bold.ttf, not a fallback
```

然后把两个组合图变体一起重新生成：

```bash
cd static/img
rsvg-convert -w 1800 museloop-lockup.svg -o museloop-lockup.png
rsvg-convert -w 1800 museloop-lockup-dark.svg -o museloop-lockup-dark.png
```

1800px 宽覆盖了 3x 下 600px 的展示宽度。viewBox 被裁到美术稿的墨水框，这样主视觉才能
居中而不带多余的边距，高度则由宽高比推得 —— 在这个宽度下是 490px。如果改了字号或
标记的缩放比例，要重新裁 viewBox，别靠肉眼估：先渲染出来，用 ImageMagick 裁掉多余
部分，再把像素框换算回 viewBox 单位。
