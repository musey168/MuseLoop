"""`python -m museloop` 的入口。

与 `museloop` 命令行入口等价，两者走同一套 Typer 应用。
"""

from __future__ import annotations

from museloop.cli.main import main

if __name__ == "__main__":
    main()
