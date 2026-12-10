"""领域层：实体、值对象、领域错误。

纯逻辑，不碰 IO。术语口径见仓库根目录 ``GLOSSARY.md``。
"""

from museloop.domain.errors import MuseloopError
from museloop.domain.ids import is_valid_id, new_id
from museloop.domain.time import now_ms

__all__ = ["MuseloopError", "is_valid_id", "new_id", "now_ms"]
