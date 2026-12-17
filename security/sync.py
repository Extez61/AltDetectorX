#!/usr/bin/env python3
"""Copies the ADX-SECURITY region of the standalone security check scripts into the main scripts.

Run from the repository root after editing security/SecurityCheck.ps1 or security/security-check.sh:
    python3 security/sync.py          # update the main scripts
    python3 security/sync.py --check  # exit 1 if they are out of date
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PAIRS = [
    # source, target, region start, region end, anchor (insert before it when the target has no region yet)
    ('security/SecurityCheck.ps1', 'AltDetectorX.ps1', '#region ADX-SECURITY', '#endregion ADX-SECURITY', '$script:OrigPriority = $null'),
    ('security/security-check.sh', 'linux/altdetectorx.sh', '# region ADX-SECURITY', '# endregion ADX-SECURITY', 'write_report() {'),
]


def read(p):
    return (ROOT / p).read_text(encoding='utf-8-sig')


def region(text, start, end):
    m = re.search(re.escape(start) + r'.*?' + re.escape(end), text, re.S)
    if not m:
        raise SystemExit(f'region {start!r} not found')
    return m.group(0)


def main():
    check = '--check' in sys.argv
    stale = False
    for src, dst, start, end, anchor in PAIRS:
        block = region(read(src), start, end)
        target = read(dst)
        if start in target:
            new = target.replace(region(target, start, end), block)
        else:
            if target.count(anchor) != 1:
                raise SystemExit(f'anchor {anchor!r} not unique in {dst}')
            new = target.replace(anchor, block + '\n\n' + anchor)
        if new != target:
            stale = True
            if not check:
                with open(ROOT / dst, 'w', encoding='utf-8', newline='') as f:
                    f.write(new)
                print(f'updated {dst}')
        else:
            print(f'{dst} is up to date')
    if check and stale:
        print('main scripts are out of date: run python3 security/sync.py')
        sys.exit(1)


if __name__ == '__main__':
    main()
