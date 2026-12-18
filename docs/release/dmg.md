# 分发：构建、校验、签名、公证、自动更新

这份文档讲清楚 MuseLoop 桌面 App 从「源码」到「用户能下载的 DMG」中间每一步怎么做、
怎么验、哪一步需要什么凭据、哪一步没凭据就跑不了。

相关：票 #82、选型依据 [ADR 0006](../adr/0006-sparkle-auto-update.md)。

## 0. 前置条件

| 事情 | 需要什么 | 没有会怎样 |
| --- | --- | --- |
| 编译 | Xcode Command Line Tools（`xcode-select -p`） | 编译不了 |
| 打 DMG | `dmgbuild`（脚本会自动装到 `.build-tools/dmg/venv`） | 退回朴素 DMG（没有窗口布局与背景） |
| 对外分发签名 | **Developer ID Application** 证书 | 只能 ad-hoc 签名，Gatekeeper 会拦，别的机器装不上 |
| 公证 | `xcrun notarytool`（本机 CLT 里就有 1.1.2）+ App Store Connect API key 或 keychain profile | 装的时候 Gatekeeper 会拦 |
| 自动更新 | appcast 的 https 托管地址 + EdDSA 密钥对 | App 里不写 `SUFeedURL`，就不做自动检查 |

本机（开发机）当前的状态：

```
$ security find-identity -v -p codesigning
  1) 1D31E775740DC18B678717D2E91B847B0F10F8E5 "Apple Development: caibin2001@icloud.com (AQ5FL8AS8Y)"
     1 valid identities found

$ xcode-select -p
/Library/Developer/CommandLineTools

$ xcrun notarytool --version
1.1.2 (41)

$ xcrun notarytool store-credentials museloop-notary --apple-id ... 
（没有存过任何公证凭据）
```

也就是说：**本机有 notarytool，但没有 Developer ID 证书，也没有公证凭据**，
所以本机做不了对外分发签名与公证。
本机可以做的是：编译、ad-hoc 签名、打 DMG、校验布局、校验签名结构、生成 appcast。

体检命令（只报缺什么，不动手）：

```bash
scripts/sign-and-notarize.sh --check-requirements
# [缺] Developer ID Application 签名身份（本机现有身份见下）
# [有] notarytool：/Library/Developer/CommandLineTools/usr/bin/notarytool
# [缺] 公证凭据（keychain profile 或 App Store Connect API key，二选一）
```

## 1. 构建

```bash
scripts/package-app.sh                 # 默认 .build/package/MuseLoop.app
scripts/package-app.sh --configuration debug --output-dir /tmp/out
```

这一步做四件事：

1. `swift build` 出可执行文件；
2. 组装 `MuseLoop.app`（可执行文件、资源 bundle、品牌图标、自带的 cao-server / hc）；
3. 嵌入 `Sparkle.framework` 到 `Contents/Frameworks/`，并给可执行文件补 rpath
   `@executable_path/../Frameworks`（framework 的 install name 是
   `@rpath/Sparkle.framework/Versions/B/Sparkle`，不补 rpath App 起不来）；
4. **写溯源信息**进 `Info.plist`：
   - `MUSELOOPGitCommit`：打包时 `git rev-parse HEAD` 的完整 40 位 commit；
   - `MUSELOOPGitDirty`：打包时工作区是否不干净（`true` 表示这个 commit 不完全等于产物）；
   - `MUSELOOPBuildTime`：打包时间（UTC，ISO-8601）；
   - `SUFeedURL`：只在传了 `MUSELOOP_APPCAST_URL` 时才写（见第 5 节）。

打包完可以直接问这个包是哪来的：

```bash
.build/package/MuseLoop.app/Contents/MacOS/MuseLoop --version
# MuseLoop 0.1.0 (com.musey.museloop)
# commit: 0123456789abcdef0123456789abcdef01234567
# built: 2026-12-18T07:30:00Z
```

`--self-check` 的 JSON 里也有同样的三个字段，方便脚本读。

## 2. 打 DMG

```bash
scripts/make-dmg.sh                       # 默认 .build/package/MuseLoop-<版本>.dmg
MUSELOOP_APP_PATH=... scripts/make-dmg.sh
```

布局与背景照旧 MuseLoop 素材（`brand/assets/dmg/`）：窗口 660x400、图标 128px、
图标文字 12px、`MuseLoop.app` 在 (170,184)、`Applications` 在 (490,184)。
脚本不依赖 Finder / AppleScript，CI 上能跑。

脚本自带校验：`hdiutil verify`、挂载后 `codesign --verify`、
以及 `node scripts/check-dmg-layout.mjs`（校验 .DS_Store 里的图标坐标、窗口尺寸、
背景图 1x/2x、卷图标）。

## 3. 校验（不签名也能跑的检查）

```bash
scripts/verify-distribution.sh --app .build/package/MuseLoop.app \
                               --dmg .build/package/MuseLoop-0.1.0.dmg
```

逐条真跑并打印结果：

| 检查 | 命令 | 期望 |
| --- | --- | --- |
| 签名结构 | `codesign --verify --strict --deep` | 通过 |
| 签名身份 | `codesign -dv --verbose=4` | `Authority=Developer ID Application: ...` |
| Gatekeeper | `spctl -a -t exec --verbose=4` | 通过 |
| 公证票据 | `xcrun stapler validate` | `The staple and validate action worked!` |
| 溯源 | `Info.plist` + `--version` | commit 是 40 位十六进制，两边一致 |
| 自动更新 | `Contents/Frameworks/Sparkle.framework`、`--updater-check` | framework 在，自检能跑 |
| DMG | `hdiutil verify` | 通过 |
| DMG 布局 | `node scripts/check-dmg-layout.mjs` | `layout ok` |
| DMG 内 App | 挂载后 `codesign --verify` + `spctl` | 通过 |

任何一条不过，脚本退出码是 1，并在最后列清楚哪几条没过。

## 4. 签名与公证

```bash
# 4.1 签名（Developer ID + hardened runtime + 时间戳）
scripts/sign-and-notarize.sh --app .build/package/MuseLoop.app

# 4.2 只签名，先不公证
scripts/sign-and-notarize.sh --app .build/package/MuseLoop.app --sign-only
```

签名顺序是「先里后外」：Sparkle 里的 `Downloader.xpc` / `Installer.xpc` / `Updater.app`
→ `Sparkle.framework` → App 自带的 daemon 可执行文件 → App 本体。
每一步都用 `--options runtime --timestamp`。

公证凭据二选一：

```bash
# a) keychain profile（推荐，存一次就够）
xcrun notarytool store-credentials museloop-notary \
  --apple-id <apple id> --team-id <team id> --password <app 专用密码>
export MUSELOOP_NOTARY_PROFILE=museloop-notary

# b) App Store Connect API key
export MUSELOOP_NOTARY_KEY=/path/to/Auth_XXXX.p8
MUSELOOP_NOTARY_KEY_ID=XXXX MUSELOOP_NOTARY_ISSUER=yyyy
```

公证 + 装订流程：

```bash
scripts/sign-and-notarize.sh --app .build/package/MuseLoop.app   # 签名 + 提交公证 + staple
scripts/make-dmg.sh                                             # 用装订好的 App 打 DMG
scripts/sign-and-notarize.sh --dmg .build/package/MuseLoop-0.1.0.dmg  # DMG 也要公证 + 装订
```

顺序不能反：DMG 是只读镜像，装订不进去，所以先把 App 装订好再打 DMG；
DMG 自己也要单独公证并装订（Gatekeeper 检查的是用户真正下载的那个文件）。

**本机跑不了这一步**：没有 Developer ID 证书，也没有公证凭据（notarytool 本身是有的，1.1.2）。
脚本会明确报出缺什么并退出（退出码 3 = 缺身份，4 = 缺凭据或工具），不会假装通过。
本机的实际输出：

```
$ scripts/sign-and-notarize.sh --app .build/package/MuseLoop.app
错误：本机没有 Developer ID Application 签名身份，无法做对外分发签名。
      本机现有的代码签名身份：
          1) 1D31E775740DC18B678717D2E91B847B0F10F8E5 "Apple Development: caibin2001@icloud.com (AQ5FL8AS8Y)"
             1 valid identities found
（退出码 3）
```

## 5. 自动更新（Sparkle 2）

选型、许可与集成方式见 [ADR 0006](../adr/0006-sparkle-auto-update.md)。
要点：

- 依赖：Sparkle 2.11.0（MIT），`app/Package.swift` 里以官方二进制 target 引入；
- App 侧配置：`SUFeedURL`（appcast 地址）+ `SUPublicEDKey`（EdDSA 公钥，已写在
  `app/packaging/Info.plist`）+ `SURequireSignedFeed=true`（appcast 必须带签名）；
- 用户入口：菜单栏「检查更新…」，走 Sparkle 标准 UI。

### 5.1 密钥

```bash
# 生成 EdDSA 密钥对（私钥在仓库外，权限 600）
swift scripts/sparkle-keygen.swift --out ~/.config/museloop/sparkle/EdDSA.key
# 私钥：/Users/csb/.config/museloop/sparkle/EdDSA.key（权限 600，不进仓库）
# 公钥（写进 Info.plist 的 SUPublicEDKey）：
#   ntWGAFY+fcvZrR/bZGlHESFCwjJ3IM40wJ2ga2fU29k=
```

公钥可以进仓库，私钥不行。换发布机必须重新生成，并把新公钥同步到
`app/packaging/Info.plist`，否则老 App 认不了新 appcast 的签名。

### 5.2 生成 appcast

```bash
scripts/publish-appcast.sh \
  --artifact .build/package/MuseLoop-0.1.0.dmg \
  --updates-dir .build/updates \
  --base-url https://<appcast 站点>/museloop/
```

产出 `.build/updates/appcast.xml`（已用 EdDSA 私钥签名），
并用 `sign_update --verify` 自验签名通过。
把 `appcast.xml` 与更新包传到那个 https 站点即可。

`SURequireSignedFeed=true` 时 appcast 本身也必须签名，否则 App 端不认这条更新通道；
`scripts/publish-appcast.sh` 在生成后统一再签一次（`generate_appcast` 复用旧 appcast 时不会重新签名）。

### 5.3 打包时指定更新源

```bash
MUSELOOP_APPCAST_URL=https://<appcast 站点>/museloop/appcast.xml \
  scripts/package-app.sh
```

不传这个变量就不写 `SUFeedURL`，App 也就不会自动检查更新
（本地开发包没有更新源，不该弹更新窗）。

## 6. 兜底（出问题怎么办）

| 情况 | 现象 | 处理 |
| --- | --- | --- |
| 用户打不开 App，说「无法验证开发者」 | 没签名，或签名不是 Developer ID | 用 Developer ID 重新签；开发机自用可以右键打开 |
| Gatekeeper 说「已损坏，无法打开」 | 签了但没公证 | `scripts/sign-and-notarize.sh --app ...` 走公证 + 装订 |
| 装完提示「无法打开，因为无法验证开发者」 | 公证了但没装订票据 | `xcrun stapler staple <app 或 dmg>`，装订后重新签名 |
| App 里没有「检查更新…」或点了没反应 | Info.plist 缺 `SUFeedURL` / `SUPublicEDKey` | 打包时给 `MUSELOOP_APPCAST_URL`；公钥检查 `app/packaging/Info.plist` |
| Sparkle 报「应用配置有问题」 | appcast 签名公钥与 App 里的公钥不一致 | 确认 `SUPublicEDKey` 与签名用的是同一把私钥 |
| 出现新版本但装不上 | 新版本没公证 | 新版本必须先签名 + 公证 + 装订，再生成 appcast |
| 打包后 App 起不来，日志说找不到 Sparkle | `Contents/Frameworks/Sparkle.framework` 没复制进去，或可执行文件缺 rpath | 重跑 `scripts/package-app.sh`；用 `otool -l` 看 rpath 是否有 `@executable_path/../Frameworks` |
| 不知道线上那个包是哪来的 | 没写溯源 | `--version` 与 `Info.plist` 里的 `MUSELOOPGitCommit` / `MUSELOOPBuildTime` 就是为此存在的 |

## 7. 一条龙（发布机上）

```bash
set -euo pipefail
export MUSELOOP_SIGN_IDENTITY='Developer ID Application: X (TEAMID)'
export MUSELOOP_NOTARY_PROFILE=museloop-notary
export MUSELOOP_APPCAST_URL=https://<appcast 站点>/museloop/appcast.xml

scripts/package-app.sh
scripts/sign-and-notarize.sh --app .build/package/MuseLoop.app
scripts/make-dmg.sh
scripts/sign-and-notarize.sh --dmg .build/package/MuseLoop-0.1.0.dmg
scripts/verify-distribution.sh --app .build/package/MuseLoop.app \
                               --dmg .build/package/MuseLoop-0.1.0.dmg
scripts/publish-appcast.sh --artifact .build/package/MuseLoop-0.1.0.dmg \
                            --updates-dir .build/updates \
                            --base-url https://<appcast 站点>/museloop/
```
