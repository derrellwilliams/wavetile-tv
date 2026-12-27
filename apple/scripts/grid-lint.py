#!/usr/bin/env python3
"""Flags literal sizes and spacing in Features/: views take them from `Theme` (spacing, grid, artwork).

Usage: apple/scripts/grid-lint.py [paths…]   (default: Packages/WavetileTVKit/Sources/Features)
Exits 1 when it finds any. A line that has to keep a number (it matches something the system draws,
or is an optical nudge) ends with `// grid-lint: allow`, ideally with the reason in parentheses.
Previews (from `#Preview` or `#if DEBUG` + `#Preview` to the end of the file) are skipped.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFAULT = ROOT / "Packages/WavetileTVKit/Sources/Features"

NUMBER = r"-?\d+(?:\.\d+)?"
PATTERNS = [
    # Labeled layout arguments: .frame(width: 28), spacing: 16, .offset(y: 4), Spacer(minLength: 10), size: 34
    re.compile(rf"\b(width|height|minWidth|minHeight|maxWidth|maxHeight|idealWidth|idealHeight|spacing|"
               rf"horizontalSpacing|verticalSpacing|minLength|cornerRadius|size|x|y)\s*:\s*({NUMBER})\b"),
    # .padding(12), .padding(.top, 12), .lineSpacing(6)
    re.compile(rf"\.(padding|lineSpacing)\(\s*(?:\.\w+\s*,\s*)?({NUMBER})\s*\)"),
    # .fixed(44) grid items
    re.compile(rf"\.fixed\(\s*({NUMBER})\s*\)"),
]
# 0 never needs a token (no space), and 1 is a hairline.
ALLOWED_VALUES = {"0", "0.0", "1"}


def findings(path):
    lines = path.read_text(encoding="utf-8").splitlines()
    for number, line in enumerate(lines, 1):
        stripped = line.strip()
        if stripped.startswith("#Preview") or (stripped == "#if DEBUG" and number < len(lines)
                                               and lines[number].strip().startswith("#Preview")):
            return
        if "grid-lint: allow" in line or stripped.startswith("//"):
            continue
        code = line.split("//", 1)[0]
        values = [m.group(m.lastindex) for p in PATTERNS for m in p.finditer(code)]
        # Fractions below 1 are proportions (anchors, scales), not sizes.
        if any(v.lstrip("-") not in ALLOWED_VALUES and abs(float(v)) >= 1 for v in values):
            yield number, stripped


def main():
    targets = [pathlib.Path(p) for p in sys.argv[1:]] or [DEFAULT]
    files = [f for t in targets for f in (sorted(t.rglob("*.swift")) if t.is_dir() else [t])]
    count = 0
    for file in files:
        for number, line in findings(file):
            count += 1
            print(f"{file.relative_to(ROOT) if file.is_relative_to(ROOT) else file}:{number}: {line}")
    if count:
        print(f"\n{count} literal size(s) or spacing value(s). Use Theme tokens (spacing, grid, artwork), "
              "or end the line with `// grid-lint: allow (reason)`.", file=sys.stderr)
        sys.exit(1)
    print(f"grid-lint: {len(files)} files, no literal sizes or spacing.")


if __name__ == "__main__":
    main()
