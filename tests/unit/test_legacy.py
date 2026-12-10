"""遗留代码校验的测试（P1-054）。

验收条对到测试名：

- P1-054「含遗留符号的差异被判失败」
  → ``test_含遗留符号的差异被判失败``、
    ``test_干净差异通过校验``、
    ``test_差异里的删除行不算遗留``、
    ``test_删掉的符号不在新增行里就算真删了``
"""

from __future__ import annotations

from museloop.core.invariants.legacy import (
    LegacySymbol,
    find_legacy_symbols,
    parse_unified_diff,
    verify_retired,
)

# 已退役的符号清单：这些名字声称已经删掉了，不许再冒出来
退役符号 = [
    LegacySymbol(name="old_dispatch", retired_in="v0.3", note="旧的派工实现"),
    LegacySymbol(name="LegacyStore", retired_in="v0.4", note="旧的存储实现"),
]

差异文本 = """diff --git a/src/museloop/core/派工.py b/src/museloop/core/派工.py
index 1234567..89abcde 100644
--- a/src/museloop/core/派工.py
+++ b/src/museloop/core/派工.py
@@ -10,6 +10,7 @@ def 派工(计划):
     票 = 建票(计划)
+    记录 = old_dispatch(票)
     return 票
"""


def test_含遗留符号的差异被判失败() -> None:
    发现 = verify_retired(差异文本, 退役符号)
    assert len(发现) == 1
    assert 发现[0].symbol == "old_dispatch"
    assert 发现[0].path == "src/museloop/core/派工.py"
    assert 发现[0].line_number == 11


def test_干净差异通过校验() -> None:
    干净 = """diff --git a/src/museloop/core/派工.py b/src/museloop/core/派工.py
--- a/src/museloop/core/派工.py
+++ b/src/museloop/core/派工.py
@@ -10,6 +10,7 @@ def 派工(计划):
     票 = 建票(计划)
+    记录 = 新派工(票)
     return 票
"""
    assert verify_retired(干净, 退役符号) == []


def test_差异里的删除行不算遗留() -> None:
    """把符号删掉的那一行是 ``-`` 开头，不算复现。"""
    只删 = """diff --git a/src/museloop/core/派工.py b/src/museloop/core/派工.py
--- a/src/museloop/core/派工.py
+++ b/src/museloop/core/派工.py
@@ -10,6 +10,5 @@ def 派工(计划):
-    记录 = old_dispatch(票)
     票 = 建票(计划)
     return 票
"""
    assert verify_retired(只删, 退役符号) == []


def test_删掉的符号不在新增行里就算真删了() -> None:
    """本票验收的正题：声称删掉的符号，差异里查不到。"""
    差异 = """diff --git a/src/museloop/core/旧存储.py b/src/museloop/core/旧存储.py
--- a/src/museloop/core/旧存储.py
+++ /dev/null
@@ -1,5 +0,0 @@
-class LegacyStore:
-    pass
"""
    assert verify_retired(差异, 退役符号) == []


def test_解析差异能拿到新增行与行号() -> None:
    文件列表 = parse_unified_diff(差异文本)
    assert len(文件列表) == 1
    assert 文件列表[0].path == "src/museloop/core/派工.py"
    assert 文件列表[0].added_lines == [(11, "    记录 = old_dispatch(票)")]


def test_多个退役符号都能被认出来() -> None:
    差异 = """diff --git a/a.py b/a.py
--- a/a.py
+++ b/a.py
@@ -1,2 +1,3 @@
 x = 1
+y = LegacyStore()
"""
    发现 = find_legacy_symbols(parse_unified_diff(差异), 退役符号)
    assert [item.symbol for item in 发现] == ["LegacyStore"]


def test_符号只作为子串出现不算复现() -> None:
    """``old_dispatch`` 与 ``old_dispatcher`` 是两个符号，不该误报。"""
    差异 = """diff --git a/a.py b/a.py
--- a/a.py
+++ b/a.py
@@ -1,2 +1,3 @@
 x = 1
+y = old_dispatcher(1)
"""
    assert verify_retired(差异, 退役符号) == []


def test_发现能转成中文字典() -> None:
    发现 = verify_retired(差异文本, 退役符号)
    字典 = 发现[0]
    assert 字典.symbol == "old_dispatch"
    assert 字典.path.endswith("派工.py")
    assert 字典.line_number == 11
