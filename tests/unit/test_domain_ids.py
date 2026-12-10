"""标识符：32 字符十六进制短串。"""

from __future__ import annotations

from museloop.domain.ids import is_valid_id, new_id


def test_新标识符是三十二位十六进制() -> None:
    identifier = new_id()
    assert len(identifier) == 32
    assert is_valid_id(identifier)


def test_两个标识符不重样() -> None:
    assert new_id() != new_id()


def test_不合法标识符被识别() -> None:
    assert not is_valid_id("")
    assert not is_valid_id("xyz")
    assert not is_valid_id("a" * 31)
    assert not is_valid_id("g" * 32)
