"""静态目录的 SPA 回退：页面路径回 index.html，资源路径仍然 404。"""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

import museloop.api.main as main
from museloop.api.main import app

client = TestClient(app, base_url="http://localhost")

pytestmark = pytest.mark.skipif(
    not (main.WEB_DIST / "index.html").exists(),
    reason="前端未构建（src/museloop/web_ui/ 里没有 index.html），跳过",
)


def test_unknown_page_path_serves_the_app_shell():
    """规格里的页面路径（`/agents`、`/tasks` 等）直接 GET 也要给前端壳子。"""
    for path in (
        "/agents",
        "/tasks",
        "/goals",
        "/evidence",
        "/diffs",
        "/features",
        "/skills",
        "/settings",
        "/sessions/abc123/terminals/tid1",
    ):
        resp = client.get(path)
        assert resp.status_code == 200, path
        assert "text/html" in resp.headers["content-type"], path
        assert "<div id=\"root\">" in resp.text, path


def test_missing_asset_still_404s():
    """带扩展名的路径不回退，缺资源仍然是 404，浏览器才不会把 HTML 当脚本加载。"""
    resp = client.get("/assets/does-not-exist.js")
    assert resp.status_code == 404


def test_api_route_still_answers_with_json():
    """回退只管静态目录，接口路由照旧。

    `/flows` 是接口路径（返回流程列表），`/sessions/{name}` 是会话接口：
    同一个路径上接口优先于页面壳子，前端也要靠这两个接口取数据。
    """
    resp = client.get("/flows")
    assert resp.status_code == 200
    assert "application/json" in resp.headers["content-type"]

    resp = client.get("/sessions/no-such-session")
    assert resp.status_code == 404
    assert "application/json" in resp.headers["content-type"]
