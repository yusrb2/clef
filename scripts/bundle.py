#!/usr/bin/env python3
"""Flattens clef's modular Chant sources into a single compilation unit for `chant build`.

Workaround for two Chant 1.1.0 loader/codegen bugs on multi-module imports:
1. `extern "C"` calls inside imported modules are mangled with `chant_task_mod_<alias>__`.
2. Record return signatures on tasks inside later imported modules emit `const char *`.

Individual modules in `src/` remain strictly checked with `chant check --strict`.
"""

from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
ORDER = [
    "src/term.chs",
    "src/buffer.chs",
    "src/syntax.chs",
    "src/edit_utils.chs",
    "src/tabs.chs",
    "src/palette.chs",
    "src/session.chs",
    "src/utf8.chs",
    "src/quickfix.chs",
    "src/selection.chs",
    "src/split.chs",
    "src/config.chs",
    "src/chs_index.chs",
    "src/complete.chs",
    "src/fmt.chs",
    "src/explorer.chs",
    "src/runner.chs",
    "src/async.chs",
    "src/grep.chs",
    "src/recovery.chs",
    "src/view.chs",
    "src/main.chs",
]
OUT = ROOT / "build" / "clef_bundle.chs"

ALIAS_RE = re.compile(r"\b(?:term|buffer|syntax|eu|tabs|pal|ses|u8|qfmod|selmod|splitmod|cfgmod|ixmod|cpmod|fmmod|exmod|rnmod|asmod|grmod|rvmod|view)\.")
IMPORT_RE = re.compile(r'^\s*import\s+"[^"]+"\s+as\s+\w+\s*$')


def main() -> None:
    OUT.parent.mkdir(parents=True, exist_ok=True)
    chunks: list[str] = [
        "# Auto-generated single-unit bundle from src/{term,buffer,view,main}.chs\n"
    ]
    for rel in ORDER:
        src = (ROOT / rel).read_text(encoding="utf-8")
        lines: list[str] = [f"\n# --- {rel} ---\n"]
        strip_aliases = rel in ("src/syntax.chs", "src/view.chs", "src/main.chs")
        for line in src.splitlines():
            if IMPORT_RE.match(line):
                continue
            if strip_aliases:
                line = ALIAS_RE.sub("", line)
            if line.startswith("pub "):
                line = line[4:]
            lines.append(line)
        chunks.append("\n".join(lines) + "\n")
    OUT.write_text("".join(chunks), encoding="utf-8")


if __name__ == "__main__":
    main()
