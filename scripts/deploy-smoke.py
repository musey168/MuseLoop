#!/usr/bin/env python3
"""部署冒烟测试：把后端每条路由打一遍，输出「路由 / 方法 / 状态码」表格并汇总失败。

用法：
    python scripts/deploy-smoke.py --base-url http://127.0.0.1:8000
    python scripts/deploy-smoke.py --base-url http://127.0.0.1:8000 --start

判定标准：拿到任何 HTTP 响应就算通过（200/404/422 都说明路由活着）；
连接失败、超时、5xx 才算失败。

请求怎么打：
  - 路径里的 {参数} 换成不存在的占位值，写操作应回 404/400/422，不碰真实数据
  - 写操作发空 JSON 体，缺必填字段应回 422
  - 没有路径参数的 DELETE 整表删除类接口跳过，不发

静态资源：
   Web 界面挂在 / 上，不在 openapi.json 里。冒烟测额外打一次 / 和
   /favicon.svg，确认前端产物真的挂上了，而不是只剩一个空壳 API。

--start 会自己起一个服务再测：默认用临时状态目录，不碰真实的
~/.aws/cli-agent-orchestrator，测完自动关掉。
"""

import argparse
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unicodedata
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import urlsplit

REPO_ROOT = Path(__file__).resolve().parent.parent

SKIP_METHODS = {"HEAD", "OPTIONS", "TRACE"}
PLACEHOLDER = "smoke-nonexistent"
REQUEST_TIMEOUT = 10

# 本机服务，不走系统代理
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def display_width(text: str) -> int:
    """终端显示宽度：汉字与全角符号占两列。"""
    return sum(2 if unicodedata.east_asian_width(ch) in "WF" else 1 for ch in text)


def pad(text: str, width: int) -> str:
    """按显示宽度右侧补空格。"""
    return text + " " * max(0, width - display_width(text))


def fetch(base: str, path: str, method: str, body: bytes | None):
    """打一个请求，返回 (状态码, 说明)。状态码为 None 表示连不上。"""
    request = urllib.request.Request(
        base + path,
        data=body,
        method=method,
        headers={"Content-Type": "application/json"} if body else {},
    )
    try:
        with OPENER.open(request, timeout=REQUEST_TIMEOUT) as response:
            return response.status, ""
    except urllib.error.HTTPError as error:
        return error.code, ""
    except urllib.error.URLError as error:
        return None, f"连接失败：{error.reason}"
    except Exception as error:  # 超时、连接重置等
        return None, f"{type(error).__name__}：{error}"


def read_health(base: str):
    """读 /health，返回 (状态码, 解析后的 JSON 或 None)。"""
    code, _ = fetch(base, "/health", "GET", None)
    if code != 200:
        return code, None
    try:
        with OPENER.open(base + "/health", timeout=REQUEST_TIMEOUT) as response:
            return code, json.loads(response.read().decode("utf-8"))
    except Exception:
        return code, None


def check_static(base: str):
    """检查 Web 界面静态产物，返回 [(路径, 状态码, 说明)]。"""
    rows = []
    for path, expect_type in (("/", "text/html"), ("/favicon.svg", "image/svg")):
        request = urllib.request.Request(base + path, method="GET")
        try:
            with OPENER.open(request, timeout=REQUEST_TIMEOUT) as response:
                code = response.status
                content_type = response.headers.get("Content-Type", "")
        except urllib.error.HTTPError as error:
            code = error.code
            content_type = error.headers.get("Content-Type", "") if error.headers else ""
        except Exception as error:
            rows.append((path, None, f"连接失败：{error}"))
            continue
        if code == 200 and expect_type in content_type:
            rows.append((path, code, "通过"))
        elif code == 200:
            rows.append((path, code, f"失败（类型不对：{content_type}）"))
        else:
            rows.append((path, code, "失败"))
    return rows


def collect_routes(base: str):
    """从 /openapi.json 取出 (方法, 路径, 实际路径, 跳过原因)。"""
    with OPENER.open(base + "/openapi.json", timeout=REQUEST_TIMEOUT) as response:
        spec = json.load(response)

    routes = []
    for path, methods in spec.get("paths", {}).items():
        has_param = "{" in path
        concrete = re.sub(r"\{[^}]+\}", PLACEHOLDER, path)
        for method in methods:
            method = method.upper()
            if method in SKIP_METHODS:
                continue
            skip_reason = ""
            if method == "DELETE" and not has_param:
                skip_reason = "整表删除，跳过"
            routes.append((method, path, concrete, skip_reason))
    routes.sort(key=lambda item: (item[1], item[0]))
    return routes


def print_table(rows):
    """打印「路由 / 方法 / 状态码 / 结果」表格。"""
    headers = ["路由", "方法", "状态码", "结果"]
    body = []
    for method, path, code, note in rows:
        if code is None:
            body.append((path, method, "—", note or "失败"))
        elif code == "跳过":
            body.append((path, method, "—", note))
        elif code == 503 and path.startswith("/fleet/"):
            # 没配集群时 fleet 接口就是回 503，属预期状态，不算失败
            body.append((path, method, str(code), "通过（未配集群）"))
        else:
            body.append((path, method, str(code), "通过" if code < 500 else "失败"))

    widths = [max(display_width(headers[i]), *(display_width(row[i]) for row in body)) for i in range(4)]
    print("  ".join(headers[i].ljust(widths[i]) for i in range(4)))
    print("  ".join("-" * widths[i] for i in range(4)))
    for row in body:
        print("  ".join(pad(row[i], widths[i]) for i in range(4)))


def is_failure(path: str, status) -> bool:
    """连不上、超时、5xx 算失败；未配集群时 fleet 接口回 503 属预期。"""
    if status is None:
        return True
    if status == 503 and path.startswith("/fleet/"):
        return False
    return status >= 500


def resolve_commands():
    """返回 (init 命令, server 命令, 附加环境变量)。

    包名重命名（src/museloop）落地后走 museloop-* 入口脚本，
    还没落地就退回源码目录直接跑模块。
    """
    probe = subprocess.run(
        ["uv", "run", "python", "-c", "import museloop"],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
    )
    if probe.returncode == 0:
        return (
            ["uv", "run", "museloop", "init"],
            ["uv", "run", "museloop-server"],
            {},
        )
    src = REPO_ROOT / "src"
    if (src / "cli_agent_orchestrator").is_dir():
        env = dict(os.environ)
        env["PYTHONPATH"] = str(src) + (
            os.pathsep + env["PYTHONPATH"] if env.get("PYTHONPATH") else ""
        )
        return (
            ["uv", "run", "python", "-m", "cli_agent_orchestrator.cli.main", "init"],
            ["uv", "run", "python", "-m", "cli_agent_orchestrator.api.main"],
            env,
        )
    raise SystemExit("找不到 museloop 包：src/museloop 与 src/cli_agent_orchestrator 都不存在")


def free_port() -> int:
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


class StartedServer:
    """--start 模式：临时状态目录 + 自己起服务，测完收拾干净。"""

    def __init__(self, host: str, port: int):
        self.host = host
        self.port = port
        self.home = Path(tempfile.mkdtemp(prefix="museloop-smoke-"))
        self.log_path = self.home / "serve.log"
        self.process = None
        self.env = {}
        self.log = None

    def start(self):
        init_cmd, serve_cmd, extra_env = resolve_commands()
        self.env = dict(os.environ)
        self.env["CAO_HOME_DIR"] = str(self.home)
        self.env.update(extra_env)

        print(f"==> 初始化临时状态目录 {self.home}")
        init = subprocess.run(
            init_cmd, cwd=REPO_ROOT, env=self.env, capture_output=True, text=True
        )
        if init.returncode != 0:
            raise SystemExit(f"初始化失败：\n{init.stdout}\n{init.stderr}")

        print(f"==> 启动服务 --host {self.host} --port {self.port}")
        self.log = self.log_path.open("w")
        self.process = subprocess.Popen(
            serve_cmd + ["--host", self.host, "--port", str(self.port)],
            cwd=REPO_ROOT,
            env=self.env,
            stdout=self.log,
            stderr=subprocess.STDOUT,
        )

        base = f"http://{self.host}:{self.port}"
        for _ in range(60):
            if self.process.poll() is not None:
                raise SystemExit(f"服务起不来，日志：\n{self.log_path.read_text()[-2000:]}")
            code, _ = fetch(base, "/health", "GET", None)
            if code == 200:
                print("==> 服务就绪")
                return
            time.sleep(1)
        raise SystemExit(f"60 秒内 /health 没返回 200，日志：\n{self.log_path.read_text()[-2000:]}")

    def stop(self):
        if self.process and self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.process.kill()
        if self.log:
            self.log.close()
        shutil.rmtree(self.home, ignore_errors=True)


def main() -> int:
    parser = argparse.ArgumentParser(description="museloop 部署冒烟测试")
    parser.add_argument("--base-url", default="http://127.0.0.1:8000", help="服务地址")
    parser.add_argument("--start", action="store_true", help="自动起一个服务再测，测完关掉")
    parser.add_argument("--host", default=None, help="--start 时的监听地址")
    parser.add_argument("--port", type=int, default=None, help="--start 时的监听端口")
    args = parser.parse_args()

    base = args.base_url.rstrip("/")
    server = None
    try:
        if args.start:
            parsed = urlsplit(base)
            host = args.host or parsed.hostname or "127.0.0.1"
            port = args.port or parsed.port or free_port()
            if host not in ("127.0.0.1", "localhost", "::1"):
                print(f"--start 只能在本机起服务，{host} 不行", file=sys.stderr)
                return 2
            server = StartedServer(host, port)
            server.start()
            base = f"http://{host}:{port}"

        print(f"==> 目标 {base}")
        code, health = read_health(base)
        if code != 200:
            print(f"/health 返回 {code}，服务没起来", file=sys.stderr)
            return 1
        print("==> 服务健康：" + json.dumps(health, ensure_ascii=False) if health else "==> 服务健康")

        routes = collect_routes(base)
        print(f"==> /openapi.json 列出 {len(routes)} 条路由")
        rows = []
        failed = []
        for path, code, note in check_static(base):
            rows.append(("GET", path, code, note))
            if code != 200:
                failed.append(("GET", path, code, note))
        for method, path, concrete, skip_reason in routes:
            if skip_reason:
                rows.append((method, path, "跳过", skip_reason))
                continue
            body = b"{}" if method in ("POST", "PUT", "PATCH") else None
            status, note = fetch(base, concrete, method, body)
            rows.append((method, path, status, note))
            if is_failure(path, status):
                failed.append((method, path, status, note))

        print()
        print_table(rows)

        passed = len(rows) - len(failed)
        print(f"\n合计 {len(rows)} 条，{passed} 条通过，{len(failed)} 条失败")
        if failed:
            print("\n失败明细：")
            for method, path, status, note in failed:
                print(f"  {method} {path} -> {status if status is not None else '连不上'} {note}")
            return 1
        return 0
    finally:
        if server:
            server.stop()


if __name__ == "__main__":
    sys.exit(main())
