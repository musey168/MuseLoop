# 内置依赖归档

## 受控 braces 分支

`dieub-braces-depth-guard-3.0.3-pn.3.tgz` 是 `@dieub/braces-depth-guard@3.0.3-pn.3`
未经改动的已发布归档，供文档站点、Web 界面与 MCP Apps 使用。把这份字节收进仓库管理，
是为了避免安装时硬依赖第三方作者持续在 npm 上发布。

- 原始[注册表 tarball](https://registry.npmjs.org/@dieub/braces-depth-guard/-/braces-depth-guard-3.0.3-pn.3.tgz)。
- 不可变的[源提交 `305a2e4bfe324bb53c336c1b03387ee1251c926f`](https://github.com/dieub/braces-depth-guard/tree/305a2e4bfe324bb53c336c1b03387ee1251c926f)；
  归档里的十个文件都与该提交一致。
- 许可证：**MIT**。原始版权声明与许可证保留在归档内的 `package/LICENSE`。
- 原始注册表的 SHA-512 完整性值，三份 npm 锁文件里都保留着：

  ```text
  sha512-QY+Uq4s42STyIMPoRkBuUZfYyvz0uZuwuUburLwMx5N+lWqnHHaBxcKPtgKVKjTyFnS1q4ivKu9Wxi4VG7FE9Q==
  ```

获取该归档用的是：

```bash
npm pack @dieub/braces-depth-guard@3.0.3-pn.3 --ignore-scripts --pack-destination vendor
```

安装用的是本地归档，不是上面这条命令，也不是注册表 URL。不要重新打包、不要编辑、
也不要改名这个包的元数据。安装之后仍然会打现有的
[`patch-package` 补丁](../patches/@dieub+braces-depth-guard+3.0.3-pn.3.patch)。
确要更换归档时，用 npm 重新生成受影响的锁文件，并核对包身份、许可证、完整性、
扫描器覆盖范围与全部使用方。

需要恢复时，从与锁文件相同的可信仓库修订里取回这份受版本管理的归档。不要换成
另一个注册表标签，也不要在同一个版本号下造出另一个 tarball。上游公告的局限、
具体的人工复核检查点与最终替换策略见
[SECURITY.md](../SECURITY.md#受控-fork-的维护)。

## 受控 picomatch 回移

`museloop-picomatch-guard-4.0.7-museloop.3.tgz` 基于**官方 npm `picomatch@4.0.7`
归档**构建，对应 [标签 `4.0.7`（提交 `6bb40679`）](https://github.com/micromatch/picomatch/tree/6bb40679c218cefba5d4e9662408c5fdf699a8bb)。
它保留原有的 MIT 许可证与版权声明。除 `lib/parse.js` 外，没有任何运行时源文件与
正式发布版不同。包的元数据标明这是私有回移，不是上游修复。

[完整补丁](picomatch-4.0.7.patch)回移了
[`3ab5a762` 那份 MIT 许可修复](https://github.com/ryotsu-kankichi/secured-picomatch/commit/3ab5a7627d480259e3d9ca67fbc14c125d374f0e)
里的三处单分支门禁改动，并把正式版的检查扩展到带引号、多字符、以及 Unicode
大小写不敏感的字面量备选分支。星号门禁用的是通配符展开后的字符范围，
分隔符字符类与单字符转义同样按这个范围算。它不包含那个分支尚未发布的
括号取反、globstar 与 POSIX 标点改动。安装与构建的任何一步都不会去下载这个分支。

要复现该归档，在 Linux 上从本检出的根目录执行：

```bash
set -eu
vendor="$PWD/vendor"
work=$(mktemp -d)
cd "$work"
curl -fsSLo upstream.tgz https://registry.npmjs.org/picomatch/-/picomatch-4.0.7.tgz
echo 'a9c26ef3c436216a89b030f9dbd24a31dc069bf76f2275b81ef427470887f49b62849bf318eb1c0ed1c4df1d6904a794393cac43c91598b9c9da426eef285c18  upstream.tgz' | sha512sum -c -
tar -xzf upstream.tgz
cd package
git apply -p1 "$vendor/picomatch-4.0.7.patch"
corepack npm@10.9.4 pack --ignore-scripts --pack-destination "$work"
cmp "$work/museloop-picomatch-guard-4.0.7-museloop.3.tgz" "$vendor/museloop-picomatch-guard-4.0.7-museloop.3.tgz"
```

四份锁文件里记录着该归档的 SHA-512。给旧版 Windows 调用方用的 postinstall 补丁
不在这份归档里。门禁行为与上游监控见
[SECURITY.md](../SECURITY.md#受控-picomatch-解析器)。
