"""配置读写、旧格式迁移、配置目录、环境变量托管（P0-100、P0-105、P0-108、P1-060、P1-062）。

单元层：纯逻辑。配置文件与环境变量文件都落在 pytest 的临时目录里。
"""

from __future__ import annotations

import json

import pytest

from museloop.adapters.config.catalog import all_config_items, find_config_item
from museloop.adapters.config.env import (
    EnvError,
    build_child_env,
    read_env,
    set_env,
    unset_env,
    validate_key,
    write_env,
)
from museloop.adapters.config.profiles import (
    ProfileError,
    install_profile,
    list_profiles,
)
from museloop.adapters.config.store import (
    ConfigError,
    ConfigStore,
    config_availability,
    migrate_legacy_config,
    read_config,
    write_config,
)
from museloop.paths import state_paths

pytestmark = pytest.mark.unit


@pytest.fixture()
def 配置目录(tmp_path):
    """一个空的状态根目录。"""
    paths = state_paths(tmp_path / "状态")
    paths.ensure_dirs()
    return paths


# --- P0-100：读写本地配置 ---


def test_改一项配置后能读出同样的值(配置目录):
    store = ConfigStore(配置目录)

    store.set("服务端口", "9999")

    assert store.get("服务端口") == "9999"


def test_配置落盘后换个存储对象还能读到(配置目录):
    """改完重启仍生效：每次读都从磁盘读，不缓存在内存里。"""
    ConfigStore(配置目录).set("终端后端", "herdr-core")

    另一个 = ConfigStore(配置目录)

    assert 另一个.get("终端后端") == "herdr-core"


def test_没设过的配置项给出目录里的默认值(配置目录):
    store = ConfigStore(配置目录)

    assert store.get("服务主机") == "127.0.0.1"


def test_读一个不存在的配置项报错(配置目录):
    store = ConfigStore(配置目录)

    with pytest.raises(ConfigError) as 错:
        store.get("没有这一项")

    assert "没有这一项配置" in str(错.value)


def test_改一个不存在的配置项报错(配置目录):
    store = ConfigStore(配置目录)

    with pytest.raises(ConfigError):
        store.set("没有这一项", "值")


def test_配置项取值不合法时校验能看出来(配置目录):
    store = ConfigStore(配置目录)

    问题 = store.validate({"服务端口": "不是数字"})

    assert 问题
    assert "服务端口" in 问题[0]


def test_布尔与JSON类型的配置项按类型校验(配置目录):
    store = ConfigStore(配置目录)

    assert store.validate({"断网开关": "true"}) == []
    assert store.validate({"偏好": '{"主题": "暗"}'}) == []
    assert store.validate({"偏好": "不是 JSON"}) != []


def test_配置文件不是合法JSON时报错(配置目录):
    配置目录.settings_file.write_text("{ 这不是 JSON", encoding="utf-8")

    with pytest.raises(ConfigError) as 错:
        read_config(配置目录)

    assert "JSON" in str(错.value)


def test_配置文件顶层不是对象时报错(配置目录):
    配置目录.settings_file.write_text("[1, 2, 3]", encoding="utf-8")

    with pytest.raises(ConfigError):
        read_config(配置目录)


def test_写配置时不合法的值写不进去(配置目录):
    store = ConfigStore(配置目录)

    with pytest.raises(ConfigError):
        store.write({"服务端口": "不是数字"})

    assert not 配置目录.settings_file.exists()


# --- P0-105：统一配置文件与旧格式迁移 ---


def test_旧格式配置文件能被迁移读入(配置目录):
    """旧文件是英文键名，迁进来变成统一配置项的名字。"""
    配置目录.legacy_settings_file.write_text(
        json.dumps({"host": "0.0.0.0", "port": 9123, "backend": "herdr-core"}),
        encoding="utf-8",
    )

    迁移了, 说明 = migrate_legacy_config(配置目录)

    assert 迁移了 is True
    assert 说明
    读出来的 = read_config(配置目录)
    assert 读出来的["服务主机"] == "0.0.0.0"
    assert 读出来的["服务端口"] == 9123
    assert 读出来的["终端后端"] == "herdr-core"


def test_迁移后旧文件保留在原地(配置目录):
    配置目录.legacy_settings_file.write_text(
        json.dumps({"port": 9123}), encoding="utf-8"
    )

    migrate_legacy_config(配置目录)

    assert 配置目录.legacy_settings_file.exists()


def test_没有旧文件时不报迁移(配置目录):
    迁移了, 说明 = migrate_legacy_config(配置目录)

    assert 迁移了 is False


def test_旧文件读不出来时明说原因(配置目录):
    配置目录.legacy_settings_file.write_text("{ 坏了", encoding="utf-8")

    迁移了, 说明 = migrate_legacy_config(配置目录)

    assert 迁移了 is False
    assert 说明


def test_旧文件里的值不合法时中止迁移(配置目录):
    配置目录.legacy_settings_file.write_text(
        json.dumps({"port": "不是数字"}), encoding="utf-8"
    )

    迁移了, 说明 = migrate_legacy_config(配置目录)

    assert 迁移了 is False
    assert any("迁移中止" in 条 for 条 in 说明)


def test_迁移不覆盖新配置里已经改过的值(配置目录):
    write_config(配置目录, {"服务端口": "8000"})
    配置目录.legacy_settings_file.write_text(
        json.dumps({"port": 9123}), encoding="utf-8"
    )

    migrate_legacy_config(配置目录)

    assert read_config(配置目录)["服务端口"] == "8000"


# --- P0-108：类型化配置目录 ---


def test_配置目录能列出全部条目(配置目录):
    条目 = all_config_items()

    assert 条目
    for 条 in 条目:
        assert 条.key
        assert 条.type
        assert 条.description


def test_配置目录能按名字查一项():
    条 = find_config_item("终端后端")

    assert 条 is not None
    assert 条.type == "文本"
    assert 条.default == "herdr-core"


def test_配置目录里查不到的名字返回空():
    assert find_config_item("没有这一项") is None


def test_列配置时每一项都说明可用性(配置目录):
    条目 = config_availability(配置目录)

    assert len(条目) == len(all_config_items())
    for 键, 值, 说明 in 条目:
        assert 说明 in {"可用"} or 说明.startswith("不可用")


def test_配置值不合法时列配置标成不可用(配置目录):
    # 手改配置文件绕过写入校验：值不合法时列配置要标出来。
    配置目录.settings_file.write_text(
        json.dumps({"服务端口": "不是数字"}, ensure_ascii=False), encoding="utf-8"
    )

    条目 = dict((键, 说明) for 键, _, 说明 in config_availability(配置目录))

    assert 条目["服务端口"].startswith("不可用")


# --- P1-060：托管给编程助手的环境变量 ---


def test_写入的环境变量能读回来(配置目录):
    set_env(配置目录, "HTTP_PROXY", "http://127.0.0.1:7897")

    assert read_env(配置目录) == {"HTTP_PROXY": "http://127.0.0.1:7897"}


def test_写环境变量会保留别的变量(配置目录):
    set_env(配置目录, "A", "1")
    set_env(配置目录, "B", "2")

    assert read_env(配置目录) == {"A": "1", "B": "2"}


def test_删环境变量能删掉(配置目录):
    set_env(配置目录, "A", "1")

    删掉了 = unset_env(配置目录, "A")

    assert 删掉了 is True
    assert read_env(配置目录) == {}


def test_删不存在的环境变量说明没删掉(配置目录):
    assert unset_env(配置目录, "没有这个") is False


def test_环境变量名不合法被拒(配置目录):
    with pytest.raises(EnvError):
        set_env(配置目录, "带横线的名字", "值")


def test_环境变量名不能以数字开头():
    with pytest.raises(EnvError):
        validate_key("1ABC")


def test_环境变量名不能为空():
    with pytest.raises(EnvError):
        validate_key("")


def test_拼给子进程的环境带上托管的变量(配置目录):
    """被拉起的编程助手进程里能读到托管变量（P1-060 的写入侧）。"""
    set_env(配置目录, "MUSELOOP_MANAGED", "值在这")

    环境 = build_child_env(配置目录, base_env={"PATH": "/usr/bin"})

    assert 环境["MUSELOOP_MANAGED"] == "值在这"
    assert 环境["PATH"] == "/usr/bin"


def test_宿主已有的同名变量不被覆盖(配置目录):
    set_env(配置目录, "PATH", "/托管的")

    环境 = build_child_env(配置目录, base_env={"PATH": "/宿主的"})

    assert 环境["PATH"] == "/宿主的"


def test_整体写环境变量会覆盖旧内容(配置目录):
    set_env(配置目录, "OLD_VAR", "旧值")

    write_env(配置目录, {"NEW_VAR": "新值"})

    assert read_env(配置目录) == {"NEW_VAR": "新值"}


# --- P1-062：目录与偏好设置读写 ---


def test_改完设置再读值一致(conn):
    """改完设置再读，值必须一致。"""
    from museloop.adapters.config.settings import read_setting, write_setting

    write_setting(conn, "主题", "暗")
    write_setting(conn, "主题", "亮")

    assert read_setting(conn, "主题") == "亮"


def test_没设过的设置读出来是空(conn):
    from museloop.adapters.config.settings import read_setting

    assert read_setting(conn, "没有这个设置") is None


def test_读设置能给出默认值(conn):
    from museloop.adapters.config.settings import read_setting

    assert read_setting(conn, "没有这个设置", default="默认值") == "默认值"


def test_偏好能整体写整体读(conn):
    from museloop.adapters.config.settings import read_preferences, write_preferences

    write_preferences(conn, {"主题": "暗"})

    assert read_preferences(conn) == {"主题": "暗"}


def test_删设置能删掉(conn):
    from museloop.adapters.config.settings import delete_setting, write_setting

    write_setting(conn, "主题", "暗")

    assert delete_setting(conn, "主题") is True
    assert delete_setting(conn, "主题") is False


# --- 配置档（安装与列表，P0-102 / P1-061 的纯逻辑侧） ---


def test_装完配置档能在列表里看到(tmp_path, 配置目录):
    源 = tmp_path / "审查.json"
    源.write_text(
        json.dumps({"name": "审查", "version": "1", "category": "代码"}),
        encoding="utf-8",
    )

    install_profile(配置目录, str(源))

    列表 = list_profiles(配置目录)
    assert [p.name for p in 列表] == ["审查"]
    assert 列表[0].available is True


def test_配置档缺必填字段会被指出(tmp_path, 配置目录):
    源 = tmp_path / "残缺.json"
    源.write_text(json.dumps({"name": "残缺"}), encoding="utf-8")

    装好的 = install_profile(配置目录, str(源))

    assert 装好的.available is False
    assert any("version" in 条 for 条 in 装好的.invalid_fields)


def test_配置档路径不存在时报错(配置目录):
    with pytest.raises(ProfileError):
        install_profile(配置目录, "/根本不存在/配置档.json")


def test_配置档不是合法JSON时报错(tmp_path, 配置目录):
    源 = tmp_path / "坏.json"
    源.write_text("{ 坏了", encoding="utf-8")

    with pytest.raises(ProfileError):
        install_profile(配置目录, str(源))
