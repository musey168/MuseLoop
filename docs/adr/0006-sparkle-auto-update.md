# 自动更新用 Sparkle 2，不自研更新通道

## Context

票 #82 要把 MuseLoop 提到「可对外分发」的水准，其中一条是自动更新。
自研更新通道要自己解决：appcast 协议、更新包签名、防降级、防篡改、
下载与断点、差量更新、装完替换 App 并重启、权限与用户提示、失败兜底。
这一整套是成熟开源项目 Sparkle 做了十几年的事，自研等于重新踩一遍它的坑。

选型要核实三件事，不能靠印象：许可能不能商用分发、能不能进 SwiftPM 工程、
集成方式（尤其是本仓库这种没有 Xcode 工程的 SwiftPM 可执行包）怎么落地。

## Decision

1. **采用 Sparkle 2，锁 2.11.0**（MIT 许可，可商用分发）。
   - 许可原文：`LICENSE`（MIT，Copyright (c) 2006-2013 Andy Matuschak 等，见仓库根目录），
     对应本仓库引入的版本是 `2.11.0`（`git ls-remote --tags https://github.com/sparkle-project/Sparkle`）。
   - Sparkle 2 要求 appcast 与更新包用 EdDSA（ed25519）签名，
     App 侧要写 `SUPublicEDKey`；这条是硬要求，密钥管理见下。
2. **依赖形式：官方 SwiftPM 二进制 target**。
   Sparkle 仓库根的 `Package.swift`（tag `2.11.0`）就是一个 `binaryTarget`，
   指向 `https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip`，
   带 sha256 校验。本仓库 `app/Package.swift` 直接 `.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0")`。
   该 zip 里除了 `Sparkle.xcframework`，还带官方命令行工具 `bin/generate_appcast`、
   `bin/sign_update`、`bin/generate_keys`（`scripts/publish-appcast.sh` 用它们生成并签名 appcast）。
3. **嵌入方式**：本仓库没有 Xcode 工程，SwiftPM 不会把 framework 塞进 .app，
   所以 `scripts/package-app.sh` 手工把 `Sparkle.framework` 复制进 `Contents/Frameworks/`，
   并给可执行文件补 rpath `@executable_path/../Frameworks`
   （framework 的 install name 是 `@rpath/Sparkle.framework/Versions/B/Sparkle`，见
   `otool -D Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/Sparkle`）。
   Sparkle 2 的 XPC 服务（`Downloader.xpc`、`Installer.xpc`）与 `Updater.app` 都在 framework 内部，
   复制 framework 即一起带走；签名时按「先 XPC 服务、再 framework、最后 App」的顺序签。
4. **更新源地址与公钥**：
   - `SUFeedURL`：appcast 地址，由打包时 `MUSELOOP_APPCAST_URL` 指定；不指定就不写这个键，
     App 也就不会自动检查更新（本地开发包不该弹更新窗）。
   - `SUPublicEDKey`：EdDSA 公钥，写在 `app/packaging/Info.plist`（公钥可以进仓库）。
   - `SURequireSignedFeed=true`：appcast 必须带 EdDSA 签名，否则不认这条更新通道
     （Sparkle 2 的开关，见 `generate_appcast/ArchiveItem.swift` 里读 `SURequireSignedFeedKey` 的逻辑）。
   - 私钥由 `scripts/sparkle-keygen.swift` 生成，用 CryptoKit 生成 ed25519 密钥对，
     私钥是 64 字节 raw 的 base64（与 `sign_update --ed-key-file` 认的格式一致），
     存在仓库外的 `~/.config/museloop/sparkle/EdDSA.key`（权限 600），不进 git。
     换发布机就要重新生成并同步更新 `Info.plist` 里的公钥。
5. **不自研的部分**：appcast 生成、EdDSA 签名与校验、差量更新、安装与重启，全交给 Sparkle。
   本仓库只做三件事：把 Sparkle 接起来、给用户一个「检查更新」入口、写发布流程文档。

## Considered Options

- **自研更新通道**：更新包签名、防降级、安装替换这几件事自己写，
  出错就是「用户装不上更新」这种最伤信任的问题。弃用。
- **Sparkle 1（1.x）**：DSA 签名老一套，Sparkle 官方已不推荐，且 2.x 才有
  `SPUStandardUpdaterController` 这套可编程接口。弃用。
- **不用框架，只在 App 里提示「有新版本，请到官网下载」**：
  用户还得自己找链接、比对版本、手动替换，最少也要一个「版本查询 + 下载页」的服务，
  仍然是自己写更新逻辑，且体验差。弃用。
- **Homebrew Cask / Mac App Store**：分发渠道不同，Mac App Store 要求沙盒与审核，
  与现在的非沙盒 App 形态冲突；Homebrew Cask 不能管已安装 App 自己的升级。都不采用。

## Consequences

- App 包多一个 framework（约 6 MB，含 XPC 服务与 Updater.app），启动时多一个 dyld 依赖；
  `scripts/package-app.sh` 必须保证 framework 被复制进 `Contents/Frameworks`，否则 App 起不来，
  `scripts/verify-distribution.sh` 会检查这一项。
- 引入一个第三方依赖，`docs/dependencies.md` 与 ADR 0004 的
  「除终端渲染外不引第三方库」需要按本 ADR 更新（自动更新属于「不自研」的成熟方案范畴）。
- 自动更新真正跑起来还需要：Developer ID 签名 + 公证 + 一个放 appcast 的 https 站点。
  本机没有 Developer ID 与公证凭据，所以本票只做到「代码与流程就绪、真跑通打包与校验」，
  公证与线上更新验证在有凭据的机器上补（见 docs/release/dmg.md）。
