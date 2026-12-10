"""登记项生成与校验的入口。

用法（在仓库根跑）：

    python -m museloop.verify 生成          生成登记项骨架
    python -m museloop.verify 校验          校验登记项与规格表一一对应

 ``--覆盖`` 会把已有登记项一起重写（默认不动人工改过的验收命令）。
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from museloop.verify.generator import (
    GeneratorError,
    check_registry_fields,
    check_registry_matches_spec,
    generate_registry,
)

默认规格表 = Path("docs/功能规格-P0.md")
默认登记目录 = Path("features")


def main(argv: list[str] | None = None) -> int:
    解析器 = argparse.ArgumentParser(prog="python -m museloop.verify")
    解析器.add_argument("动作", choices=["生成", "校验"], help="生成登记项 / 校验一致性")
    解析器.add_argument("--规格表", default=str(默认规格表), help="功能规格表路径")
    解析器.add_argument("--登记目录", default=str(默认登记目录), help="功能注册表目录")
    解析器.add_argument("--覆盖", action="store_true", help="把已有登记项一起重写")
    参数 = 解析器.parse_args(argv)

    try:
        if 参数.动作 == "生成":
            数量 = generate_registry(
                Path(参数.规格表), Path(参数.登记目录), overwrite=参数.覆盖
            )
            print("新生成 {} 条登记项".format(数量))
        else:
            差异 = check_registry_matches_spec(Path(参数.规格表), Path(参数.登记目录))
            问题 = check_registry_fields(Path(参数.登记目录))
            if 差异 or 问题:
                if 差异:
                    print("登记项与规格表不一致：")
                    for 项 in 差异:
                        print("  {}".format(项))
                if 问题:
                    print("登记项不合规：")
                    for 项 in 问题:
                        print("  {}".format(项))
                return 1
            print("登记项与规格表一一对应，登记项全部合规")
    except GeneratorError as 错:
        print("出错：{}".format(错), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
