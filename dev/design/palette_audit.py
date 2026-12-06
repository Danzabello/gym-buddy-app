#!/usr/bin/env python3
"""Palette audit (method of dev/design/p3_2e_audit.md).

Counts, per file in lib/ (minus the raw-hex exception paths), palette
Colors.x expressions, white/black expressions, Color(0x...) literals and emoji
glyphs in string literals. Comment-only lines are skipped.
Usage: python3 dev/design/palette_audit.py [file ...]
"""
import pathlib
import re
import sys

EXCLUDE = (
    'lib/theme/', 'lib/widgets/avatars/', 'onboarding_theme.dart',
    'weekly_plan_dialog.dart', 'streak_sort.dart', 'clay_die.dart',
    'google_sign_in_section.dart',
)
PALETTE = re.compile(
    r'Colors\.(red|green|orange|blue|amber|grey|yellow|purple|pink|deepOrange)'
    r'(?:Accent)?\b')
WB = re.compile(r'Colors\.(white|black)\d*\b')
HEX = re.compile(r'Color\(0x[0-9A-Fa-f]{8}\)')
EMOJI = re.compile('[\U0001F300-\U0001FAFF☀-➿⭐⬆⬇]')


def scan(path):
    pal = wb = hx = emo = 0
    for line in path.read_text().splitlines():
        code = line.split('//', 1)[0]
        if not code.strip():
            continue
        pal += len(PALETTE.findall(code))
        wb += len(WB.findall(code))
        hx += len(HEX.findall(code))
        emo += len(EMOJI.findall(code))
    return pal, wb, hx, emo


def main():
    files = [pathlib.Path(a) for a in sys.argv[1:]] or sorted(
        p for p in pathlib.Path('lib').rglob('*.dart')
        if not any(e in str(p) for e in EXCLUDE))
    tot = [0, 0, 0, 0]
    print(f'{"file":60} pal  w/b  hex  emoji')
    for f in files:
        r = scan(f)
        tot = [a + b for a, b in zip(tot, r)]
        if any(r):
            print(f'{str(f):60} {r[0]:3}  {r[1]:3}  {r[2]:3}  {r[3]:3}')
    print(f'{"TOTAL (" + str(len(files)) + " files)":60} '
          f'{tot[0]:3}  {tot[1]:3}  {tot[2]:3}  {tot[3]:3}')


if __name__ == '__main__':
    main()
