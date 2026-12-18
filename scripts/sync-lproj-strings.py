#!/usr/bin/env python3
"""从 String Catalog 生成各语言的 .lproj/Localizable.strings。

Xcode 会把 .xcstrings 编译成 .lproj，SwiftPM 的资源处理不会（它只是原样拷贝），
所以打包用的 .strings 由这个脚本从同一份目录生成，两边永远一致。
.lproj 放在 Resources/ 下：Resources 是 copy 进包里的，目录名的大小写不会被改，
CFBundle 也认这个位置（bundle/Resources/<语言>.lproj）。
用法：python3 scripts/sync-lproj-strings.py
"""
import json, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(ROOT, 'app', 'Sources', 'MuseLoopKit', 'Localization', 'Localizable.xcstrings')
OUT_DIR = os.path.join(ROOT, 'app', 'Sources', 'MuseLoopKit', 'Resources')

# 目录里的语言 -> 目录里的语言标识
LANGUAGES = {'zh-Hans': 'zh-Hans', 'en': 'en-US'}


def escape(value):
    out = value.replace('\\', '\\\\').replace('"', '\\"')
    out = out.replace(chr(10), '\\n').replace(chr(9), '\\t')
    return out


def main():
    with open(CATALOG, encoding='utf-8') as fh:
        catalog = json.load(fh)
    strings = catalog.get('strings', {})
    for directory_name, language in LANGUAGES.items():
        directory = os.path.join(OUT_DIR, directory_name + '.lproj')
        os.makedirs(directory, exist_ok=True)
        lines = ['/* 由 scripts/sync-lproj-strings.py 从 Localizable.xcstrings 生成，别手改。 */', '']
        for key in sorted(strings):
            localized = strings[key].get('localizations', {}).get(language, {})
            value = localized.get('stringUnit', {}).get('value', '')
            lines.append('/* %s */' % key.replace('*/', '* /'))
            lines.append('"%s" = "%s";' % (escape(key), escape(value)))
        path = os.path.join(directory, 'Localizable.strings')
        with open(path, 'w', encoding='utf-8') as fh:
            fh.write(chr(10).join(lines) + chr(10))
        print('wrote', path, len(strings), 'entries')


main()
