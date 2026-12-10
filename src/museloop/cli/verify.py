"""验收命令（P0-096~P0-098、P0-092）。

独立模块，给 T03 的 ``cli/main.py`` 用 ``add_typer()`` 挂上去用：

    from museloop.cli.verify import app
    app.add_typer(verify_app, name="verify")

命令表见 ``docs/规格-接口.md`` 1.14：

* ``museloop verify feature <编号>``  跑一条功能的验收
* ``museloop verify all``             跑全部登记功能
* ``museloop verify status [<编号>]``  看每条功能的状态与最近一次结果
* ``museloop verify tree``            打印验证树：依赖 → 契约 → 用例

退出码就是结论：0 是通过，非 0 是失败。
"""

from __future__ import annotations

import sqlite3
from contextlib import contextmanager
from pathlib import Path

import typer

from museloop.verify.context import DEFAULT_REGISTRY_DIR, build_service
from museloop.verify.registry import RegistryError
from museloop.verify.service import VerifyError
from museloop.verify.tree import build_tree, render_tree

app = typer.Typer(
    help="验收：跑一条功能、跑全部、看状态、打印验证树",
    no_args_is_help=True,
)


@contextmanager
def _服务(登记目录: Path, 库路径: Path | None, 规格表: Path | None = None):
    """组装验收服务。没给库路径就只在内存里跑，不落库。"""
    连接 = None
    try:
        if 库路径 is not None and Path(库路径).is_file():
            连接 = _打开库(Path(库路径))
        yield build_service(登记目录, 连接, spec_path=规格表)
    finally:
        if 连接 is not None:
            连接.close()


def _打开库(路径: Path) -> sqlite3.Connection:
    """打开状态库。T02 的 ``open_db`` 还没并进来时用自己的连法。"""
    try:
        from museloop.adapters.db.connection import open_db

        return open_db(路径)
    except ModuleNotFoundError:
        连接 = sqlite3.connect(str(路径), isolation_level=None)
        连接.row_factory = sqlite3.Row
        return 连接


@app.command("feature")
def 跑一条(
    编号: str = typer.Argument(..., help="功能编号，形如 P0-095"),
    登记目录: Path = typer.Option(DEFAULT_REGISTRY_DIR, "--登记目录", help="功能注册表目录"),
    库路径: Path = typer.Option(None, "--库路径", help="状态库路径，给了就回写状态"),
    规格表: Path = typer.Option("docs/功能规格-P0.md", "--规格表", help="功能规格表，取所属域"),
) -> None:
    """跑一条功能的验收。退出码 0 是通过，非 0 是失败。"""
    try:
        with _服务(登记目录, 库路径, 规格表) as 服务:
            结论 = 服务.run_feature(编号)
    except (RegistryError, VerifyError) as 错:
        typer.secho("跑不了：{}".format(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    颜色 = typer.colors.GREEN if 结论.status == "通过" else typer.colors.RED
    typer.secho("{}：{}（退出码 {}，耗时 {} 毫秒）".format(
        结论.code, 结论.status, 结论.exit_code, 结论.duration_ms
    ), fg=颜色)
    if 结论.reason:
        typer.secho("原因：{}".format(结论.reason), fg=typer.colors.RED)
    if 结论.exit_code != 0:
        raise typer.Exit(code=1)


@app.command("all")
def 跑全部(
    登记目录: Path = typer.Option(DEFAULT_REGISTRY_DIR, "--登记目录", help="功能注册表目录"),
    库路径: Path = typer.Option(None, "--库路径", help="状态库路径，给了就回写状态"),
    规格表: Path = typer.Option("docs/功能规格-P0.md", "--规格表", help="功能规格表，取所属域"),
) -> None:
    """跑全部已登记功能，输出通过/失败清单。"""
    try:
        with _服务(登记目录, 库路径, 规格表) as 服务:
            汇总 = 服务.run_all()
    except RegistryError as 错:
        typer.secho("跑不了：{}".format(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    if 汇总.total == 0:
        typer.secho("还没有登记任何功能", fg=typer.colors.YELLOW)
        return

    typer.secho("验收总表：共 {} 条，通过 {} 条，失败 {} 条".format(
        汇总.total, 汇总.passed, 汇总.failed
    ), bold=True)
    for 结论 in 汇总.results:
        颜色 = typer.colors.GREEN if 结论.status == "通过" else typer.colors.RED
        typer.secho("  {} {}（退出码 {}）".format(
            结论.code, 结论.status, 结论.exit_code
        ), fg=颜色)
        if 结论.reason:
            typer.secho("      原因：{}".format(结论.reason), fg=typer.colors.RED)

    if not 汇总.ok:
        raise typer.Exit(code=1)


@app.command("status")
def 查状态(
    编号: str = typer.Argument(None, help="功能编号，不给就列全部"),
    登记目录: Path = typer.Option(DEFAULT_REGISTRY_DIR, "--登记目录", help="功能注册表目录"),
    库路径: Path = typer.Option(None, "--库路径", help="状态库路径，给了就读回写状态"),
    规格表: Path = typer.Option("docs/功能规格-P0.md", "--规格表", help="功能规格表，取所属域"),
) -> None:
    """看每条功能的状态与最近一次结果。"""
    try:
        with _服务(登记目录, 库路径, 规格表) as 服务:
            状态表 = 服务.status()
    except RegistryError as 错:
        typer.secho("读不了：{}".format(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    if 编号:
        状态表 = [项 for 项 in 状态表 if 项.code == 编号]
        if not 状态表:
            typer.secho("功能 {} 没登记过".format(编号), fg=typer.colors.RED, err=True)
            raise typer.Exit(code=1)

    if not 状态表:
        typer.secho("还没有登记任何功能", fg=typer.colors.YELLOW)
        return

    for 项 in 状态表:
        颜色 = {
            "通过": typer.colors.GREEN,
            "失败": typer.colors.RED,
        }.get(项.status, typer.colors.YELLOW)
        行 = "{}  {}  退出码 {}".format(项.code, 项.status, 项.exit_code)
        if 项.last_run_at:
            行 += "  最近运行 {}".format(项.last_run_at)
        typer.secho(行, fg=颜色)
        if 项.reason:
            typer.secho("    原因：{}".format(项.reason), fg=typer.colors.RED)


@app.command("test")
def 跑测试(
    项目根: Path = typer.Option(".", "--项目根", help="项目根目录"),
    产物目录: Path = typer.Option(None, "--产物目录", help="产物目录，默认写在项目根下"),
    不覆盖率: bool = typer.Option(False, "--不覆盖率", help="不产出覆盖率"),
) -> None:
    """按测试目录分片跑 pytest，产出失败上下文与覆盖率（P0-091）。"""
    from museloop.verify.workflow import TestWorkflow

    工作流 = TestWorkflow(
        project_root=项目根,
        output_dir=产物目录,
        coverage=not 不覆盖率,
    )
    结果表 = 工作流.run()
    if not 结果表:
        typer.secho("没有测试文件", fg=typer.colors.YELLOW)
        return

    for 结果 in 结果表:
        颜色 = typer.colors.GREEN if 结果.exit_code == 0 else typer.colors.RED
        覆盖率 = "" if 结果.coverage is None else "，覆盖率 {:.0f}%".format(结果.coverage)
        typer.secho("{} {}（{} 个用例{}）".format(
            结果.name,
            "通过" if 结果.exit_code == 0 else "失败",
            len(结果.tests),
            覆盖率,
        ), fg=颜色)
        for 用例 in 结果.failed_tests:
            typer.secho("    失败用例：{}".format(用例), fg=typer.colors.RED)

    typer.echo("产物：{}".format(工作流.output_dir))
    if any(结果.exit_code != 0 for 结果 in 结果表):
        raise typer.Exit(code=1)


@app.command("tree")
def 验证树(
    登记目录: Path = typer.Option(DEFAULT_REGISTRY_DIR, "--登记目录", help="功能注册表目录"),
    契约目录: Path = typer.Option("tests/contract", "--契约目录", help="契约文件目录"),
) -> None:
    """打印验证树：依赖 → 契约 → 用例。"""
    try:
        from museloop.verify.registry import load_registry

        功能表 = {
            项.code: {"验收命令": 项.acceptance_command, "依赖": list(项.dependencies)}
            for 项 in load_registry(登记目录)
        }
    except RegistryError as 错:
        typer.secho("读不了：{}".format(错), fg=typer.colors.RED, err=True)
        raise typer.Exit(code=1)

    typer.echo(render_tree(build_tree(features=功能表, contract_dir=契约目录)))


if __name__ == "__main__":
    app()
