#!/usr/bin/env python3
"""Apply ThinkBuddy's display-name replacement before an APK build.

The engine, protocols and upstream attribution keep their technical names. Only
user-facing localisation strings carrying the old app brand are changed.
"""

from __future__ import annotations

import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPLACEMENTS = (
    ("DSH Go", "ThinkBuddy"),
    ("手机上的 DSH", "手机上的 ThinkBuddy"),
)


def targets(root: Path = ROOT) -> list[Path]:
    l10n = root / "app/lib/l10n"
    paths = list((l10n / "parts").glob("*.arb"))
    paths.extend(l10n.glob("app_*.arb"))
    paths.extend((l10n / "gen").glob("*.dart"))
    return sorted(path for path in paths if path.is_file())


def rewritten(text: str) -> str:
    for old, new in REPLACEMENTS:
        text = text.replace(old, new)
    return text


def main() -> int:
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="fail if a target still contains the old display brand")
    mode.add_argument("--apply", action="store_true", help="rewrite target files in place")
    args = parser.parse_args()

    changed = 0
    stale = []
    for path in targets():
        original = path.read_bytes().decode("utf-8")
        updated = rewritten(original)
        if updated == original:
            continue
        changed += 1
        if args.apply:
            path.write_bytes(updated.encode("utf-8"))
        else:
            stale.append(path.relative_to(ROOT).as_posix())

    if args.check:
        if stale:
            print("ThinkBuddy rebrand required for:")
            print("\n".join(stale))
            return 1
        print("ThinkBuddy display-name replacement is complete.")
        return 0

    if args.apply:
        print(f"ThinkBuddy rebrand applied to {changed} files.")
        return 0

    parser.print_help()
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
