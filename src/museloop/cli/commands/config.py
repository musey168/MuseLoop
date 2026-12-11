"""CLI Agent Orchestrator 的配置命令（issue #357）。"""

import json

import click

from museloop.services.config_service import ConfigService
from museloop.services.settings_service import SettingsUnreadableError


def _coerce(value: str):
    """尽量把命令行字符串转成 bool/int/float/JSON 列表。"""
    if value.lower() in ("true", "false"):
        return value.lower() == "true"
    try:
        return int(value)
    except ValueError:
        pass
    try:
        return float(value)
    except ValueError:
        pass
    if value.startswith("[") or value.startswith("{"):
        try:
            return json.loads(value)
        except ValueError:
            pass
    return value


@click.group()
def config():
    """查看和编辑统一的 MUSELOOP 配置（settings.json）。"""


@config.command(name="get")
@click.argument("key")
def get_cmd(key):
    """取点号分隔的配置项 KEY 解析后的值，例如 terminal.backend。"""
    value = ConfigService.get(key)
    click.echo(json.dumps(value))


_ENV_ONLY_SECTIONS = ("network.", "auth.")


@config.command(name="set")
@click.argument("key")
@click.argument("value")
def set_cmd(key, value):
    """把配置项 KEY 设为 VALUE，并写入 settings.json。"""
    try:
        result = ConfigService.set(key, _coerce(value))
    except SettingsUnreadableError as exc:
        # settings.json 存在但读不出或解析不了，写入方因此拒绝在未知内容上覆盖它那一个
        # 键（GH #737）。这里明确说明并以非零码退出：以前只在没人看得到的级别告警，
        # 回显新值，然后以 0 退出，同时把文件里其它配置段删掉了。
        raise click.ClickException(
            f"{exc}\n"
            f"未写入任何内容 —— {ConfigService.path()} 保持原样。"
            "请修好该文件（或先挪走）后重试。"
        )
    except (ValueError, KeyError) as exc:
        # settings_service 的 setter 对非法键或越界值（如 memory.flush_threshold）
        # 会抛 ValueError/KeyError。这里给干净的 CLI 错误，而不是未处理的 traceback。
        raise click.ClickException(str(exc))
    except OSError as exc:
        raise click.ClickException(f"保存配置失败：{exc}")
    click.echo(json.dumps(result))
    if key.startswith(_ENV_ONLY_SECTIONS):
        click.echo(
            f"警告：'{key}' 已保存但暂时不影响运行时 —— "
            "实际读取的只有它对应的 MUSELOOP_* 环境变量（见 docs/configuration.md）。",
            err=True,
        )


@config.command(name="list")
def list_cmd():
    """列出所有已知配置项及其解析后的值。"""
    for key, value in ConfigService.list_all().items():
        click.echo(f"{key} = {json.dumps(value)}")


@config.command(name="path")
def path_cmd():
    """打印统一配置文件 settings.json 的绝对路径。"""
    click.echo(str(ConfigService.path()))
