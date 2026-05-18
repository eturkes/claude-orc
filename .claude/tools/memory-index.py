#!/usr/bin/env python3
"""Regenerate .claude/memory/index.json from JSON frontmatter of every entry.

Idempotent: writes only if content changes. Safe to invoke from PostToolUse
on every Write/Edit. Zero non-stdlib dependencies.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

MEMORY_DIR = Path(__file__).resolve().parent.parent / "memory"
INDEX_FILE = MEMORY_DIR / "index.json"
SKIP_FILES = {"README.md", "TEMPLATE.md"}

FRONTMATTER_RE = re.compile(r"^<!--\s*(\{.*?\})\s*-->", re.DOTALL)
H1_RE = re.compile(r"^#\s+(.+?)\s*$", re.MULTILINE)
IMPORTANCE_RANK = {"high": 3, "medium": 2, "low": 1}


def parse_entry(path: Path) -> dict | None:
    text = path.read_text(encoding="utf-8")
    fm_match = FRONTMATTER_RE.match(text)
    if not fm_match:
        return None
    try:
        fm = json.loads(fm_match.group(1))
    except json.JSONDecodeError:
        return None
    title_match = H1_RE.search(text, fm_match.end())
    title = title_match.group(1).strip() if title_match else ""
    rel = path.relative_to(MEMORY_DIR)
    kind = rel.parts[0] if len(rel.parts) > 1 else ""
    return {
        "id": fm.get("id", ""),
        "kind": kind,
        "title": title,
        "tags": fm.get("tags", []),
        "applies-to": fm.get("applies-to", []),
        "importance": fm.get("importance", "medium"),
        "status": fm.get("status", "active"),
        "created": fm.get("created", ""),
        "supersedes": fm.get("supersedes", []),
        "file": str(rel),
    }


def main() -> int:
    if not MEMORY_DIR.is_dir():
        print(f"memory dir missing: {MEMORY_DIR}", file=sys.stderr)
        return 1

    entries: list[dict] = []
    for path in sorted(MEMORY_DIR.rglob("*.md")):
        if path.name in SKIP_FILES:
            continue
        entry = parse_entry(path)
        if entry is None:
            continue
        entries.append(entry)

    entries.sort(
        key=lambda e: (
            e["status"] != "active",
            -IMPORTANCE_RANK.get(e["importance"], 0),
            e["id"],
        )
    )

    new_content = json.dumps({"entries": entries}, indent=2) + "\n"
    if INDEX_FILE.exists() and INDEX_FILE.read_text(encoding="utf-8") == new_content:
        return 0
    INDEX_FILE.write_text(new_content, encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
