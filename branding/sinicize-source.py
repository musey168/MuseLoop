#!/usr/bin/env python3
"""把 CAO 源码里的界面文案替换为中文（源码级 i18n）。

用法：
    python3 sinicize-source.py <cao-source-dir> [--dict i18n-dict.json]

做三件事：
  1. 通用替换：JSX 文本节点 + 白名单属性（title/label/placeholder/aria-label 等），
     整段精确匹配 i18n-dict.json 才替换，不动结构、不动代码标识符。
  2. 显式补丁：跨节点拼接或含代码的文案（模板前缀、后端异常消息等），逐条精确替换。
  3. 品牌：APP_TITLE / 页面标题 / 标记的 aria-label 改成 MuseLoop。

跟上游：上游源码更新后，重新拉取源码并重跑本脚本即可（同一份字典）。
"""
import argparse
import json
import os
import re
import sys

ATTRS = ("title", "label", "placeholder", "aria-label", "description", "heading",
         "emptyText", "helperText", "message", "text", "tooltip",
         "confirmLabel", "cancelLabel", "subtitle", "footer", "summary")

# 显式补丁：{相对路径: [(旧, 新), ...]}
PATCHES = {
    "web/src/App.tsx": [
        ('<h1 className="text-lg font-bold text-white">CLI Agent Orchestrator</h1>',
         '<h1 className="text-lg font-bold text-white">MuseLoop</h1>'),
    ],
    "web/src/components/CaoMark.tsx": [
        ('aria-label="CLI Agent Orchestrator"', 'aria-label="MuseLoop"'),
    ],
    "web/index.html": [
        ("<title>CLI Agent Orchestrator</title>", "<title>MuseLoop</title>"),
        ('<html lang="en">', '<html lang="zh-CN">'),
    ],
    # 模板前缀：后端 detail 拼在后面，字典无法整段匹配
    "web/src/components/FleetWorkers.tsx": [
        ("`No fleet reachable: ${e?.detail || 'no broker configured'}`",
         "`集群不可达：${e?.detail || '未配置 broker'}`"),
    ],
    "web/src/components/ProfilesPanel.tsx": [
        ("Also defined in: {duplicatedIn.join(', ')}. The <span className=\"font-mono\">{row.source}</span> copy is what loads.",
         "同时定义于：{duplicatedIn.join('、')}。实际加载的是 <span className=\"font-mono\">{row.source}</span> 副本。"),
        ("<span title={`Also defined in: ${row.duplicated_in.join(', ')}`}>",
         "<span title={`同时定义于：${row.duplicated_in.join('、')}`}>"),
    ],
    "web/src/components/SettingsPanel.tsx": [
        ("{dupCount} profile name{dupCount === 1 ? '' : 's'} defined in more than one enabled\n"
         "            directory — the first-scanned one wins. Disable a directory to change which is active.",
         "{dupCount} 个档案名称在多个已启用目录中都有定义 —— 先扫描到的那个生效。停用某个目录可改变生效的是哪一个。"),
        ("Only needed when the cao-server runs with authentication. The token is sent as{' '}",
         "仅当 cao-server 启用鉴权时才需要。令牌会作为{' '}"),
        ("on every request and on the\n"
         "        terminal WebSocket handshake. It is kept for this browser tab only (sessionStorage) and\n"
         "        discarded when the tab closes. You can also open the UI as{' '}",
         "随每个请求以及终端 WebSocket 握手一起发送。它只为当前浏览器标签页保留（sessionStorage），标签页关闭即丢弃。你也可以用如下地址打开界面来设置：{' '}"),
    ],
    # 后端：集群未配置时的异常消息（同时改掉依赖它的判断，保持行为一致）
    "src/cli_agent_orchestrator/utils/fleet.py": [
        ('f"No fleet configured. Set {ELASTIC_BROKER_URL_ENV} and "\n'
         '                f"{ELASTIC_BROKER_TOKEN_ENV} to point at your fleet\'s worker broker "\n'
         '                "(port-forward it first if you are outside the cluster). These "\n'
         '                "commands do not create a fleet: deploy one with its own manifests "\n'
         '                "first, e.g. examples/cao-clusters/kubernetes/eks/deploy.sh."',
         'f"尚未配置集群。请设置 {ELASTIC_BROKER_URL_ENV} 与 "\n'
         '                f"{ELASTIC_BROKER_TOKEN_ENV}，指向你集群的 worker broker "\n'
         '                "（若你在集群外，请先做端口转发）。这些命令不会创建集群："\n'
         '                "请先用它自己的清单部署一个，例如 "\n'
         '                "examples/cao-clusters/kubernetes/eks/deploy.sh。"'),
    ],
    "src/cli_agent_orchestrator/api/main.py": [
        ('no_fleet = "No fleet configured" in e.format_message()',
         'no_fleet = "尚未配置集群" in e.format_message()'),
    ],
}

JSX_TEXT = re.compile(r">([^<>{}]+)<", re.S)
ATTR_RE = re.compile(r"\b(" + "|".join(ATTRS) + r')="([^"]{1,400})"')


def norm(s: str) -> str:
    return " ".join(s.split())


def apply_generic(text: str, d: dict, stats: dict) -> str:
    def jsx(m):
        raw = m.group(1)
        key = norm(raw)
        if key and key in d:
            stats["jsx"] += 1
            lead = raw[: len(raw) - len(raw.lstrip())]
            trail = raw[len(raw.rstrip()):]
            return ">" + lead + d[key] + trail + "<"
        return m.group(0)

    def attr(m):
        name, val = m.group(1), m.group(2)
        key = norm(val)
        if key in d:
            stats["attr"] += 1
            return f'{name}="{d[key]}"'
        return m.group(0)

    text = JSX_TEXT.sub(jsx, text)
    text = ATTR_RE.sub(attr, text)
    return text


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("root")
    ap.add_argument("--dict", default=os.path.join(os.path.dirname(__file__), "i18n-dict.json"))
    args = ap.parse_args()

    d = json.load(open(args.dict, encoding="utf-8"))
    root = args.root
    stats = {"jsx": 0, "attr": 0, "patch": 0, "patch_miss": 0, "files": 0}

    # 1) 显式补丁
    for rel, pairs in PATCHES.items():
        p = os.path.join(root, rel)
        if not os.path.exists(p):
            print(f"  ! 缺少文件 {rel}", file=sys.stderr)
            stats["patch_miss"] += len(pairs)
            continue
        s = open(p, encoding="utf-8").read()
        for old, new in pairs:
            if old in s:
                s = s.replace(old, new, 1)
                stats["patch"] += 1
            else:
                print(f"  ! 补丁未命中 {rel}: {old[:60]!r}", file=sys.stderr)
                stats["patch_miss"] += 1
        open(p, "w", encoding="utf-8").write(s)

    # 2) 通用替换（前端源码，跳过测试）
    for dirpath, dirnames, filenames in os.walk(os.path.join(root, "web", "src")):
        dirnames[:] = [x for x in dirnames if x not in ("test", "node_modules", "__snapshots__")]
        for fn in filenames:
            if not fn.endswith((".tsx", ".ts")):
                continue
            p = os.path.join(dirpath, fn)
            s = open(p, encoding="utf-8").read()
            before = (stats["jsx"], stats["attr"])
            out = apply_generic(s, d, stats)
            if (stats["jsx"], stats["attr"]) != before:
                open(p, "w", encoding="utf-8").write(out)
                stats["files"] += 1

    print(json.dumps(stats, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
