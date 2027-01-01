#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Reusable static safety & architecture audit for McFiles (runs on Linux & macOS)."""
import pathlib
import re
import sys
from collections import defaultdict

ROOT = pathlib.Path(__file__).resolve().parent.parent


def main() -> int:
    swift_files = sorted(ROOT.rglob("*.swift"))
    issues: list[str] = []
    public_types: dict[str, list[str]] = defaultdict(list)
    total_lines = 0

    for path in swift_files:
        rel = str(path.relative_to(ROOT))
        text = path.read_text(encoding="utf-8")
        lines = text.splitlines()
        total_lines += len(lines)

        if path.name != "Package.swift":
            if not lines or "SPDX-License-Identifier: MIT" not in lines[0]:
                issues.append(f"MISSING SPDX HEADER: {rel}")

        for lineno, line in enumerate(lines, 1):
            stripped = line.strip()
            if stripped.startswith("//") or stripped.startswith("*"):
                continue
            if re.search(r"\b(ObservableObject|@Published)\b", stripped):
                issues.append(f"LEGACY OBSERVABLE {rel}:{lineno}: {stripped}")
            if ".foregroundColor(" in stripped:
                issues.append(f"LEGACY foregroundColor {rel}:{lineno}: {stripped}")
            if re.search(r'("/bin/sh"|"/bin/bash"|(?<!\.)\bsystem\(|\bpopen\()', stripped):
                issues.append(f"UNSAFE SHELL EXEC {rel}:{lineno}: {stripped}")
            if re.search(r"\b(try!|as!)\b", stripped):
                issues.append(f"FORCE TRY/CAST {rel}:{lineno}: {stripped}")
            if "fatalError(" in stripped and not rel.startswith("Tests/"):
                issues.append(f"FATAL ERROR {rel}:{lineno}: {stripped}")

        ifs = len(re.findall(r"^\s*#if\b", text, re.M))
        endifs = len(re.findall(r"^\s*#endif\b", text, re.M))
        if ifs != endifs:
            issues.append(f"UNBALANCED #if/#endif ({ifs}/{endifs}): {rel}")

        if rel.startswith("Sources/"):
            mod = rel.split("/")[1]
            for match in re.finditer(
                r"^\s*public\s+(?:final\s+)?(?:struct|enum|class|actor|protocol)\s+([A-Za-z_][A-Za-z0-9_]*)",
                text,
                re.M,
            ):
                public_types[match.group(1)].append(mod)

            if "Process(" in text and "#if os(macOS)" not in text:
                issues.append(f"UNGUARDED Process( IN SHARED MODULE: {rel}")

            if mod != "McFilesUI":
                for forbidden in (
                    "import SwiftUI",
                    "import AppKit",
                    "import UIKit",
                    "import DiskArbitration",
                    "import FSKit",
                ):
                    if forbidden in text:
                        issues.append(f"LAYER LEAK ({forbidden}) IN {rel}")

        if rel.startswith(("Sources/", "Apps/")):
            for lineno, line in enumerate(lines, 1):
                stripped = line.strip()
                if stripped.startswith("//") or stripped.startswith("*"):
                    continue
                for m in re.finditer(r'"([^"]*McFiles[^"]*)"', line):
                    val = m.group(1)
                    if any(x in val for x in ("_mcfiles", "io.mcfiles", "McFilesMac", "McFilesiOS", "mcfiles-")):
                        continue
                    issues.append(f"BRANDING DRIFT {rel}:{lineno}: {val}")

        if rel.startswith("Tests/"):
            if "import XCTest" not in text and "import Testing" not in text:
                issues.append(f"TEST FILE MISSING XCTest/Testing IMPORT: {rel}")

    collisions = {k: v for k, v in public_types.items() if len(set(v)) > 1}
    for name, mods in sorted(collisions.items()):
        issues.append(f"CROSS-MODULE TYPE COLLISION: {name} -> {mods}")

    print(
        f"McManager static audit: {len(swift_files)} Swift files, "
        f"{total_lines:,} lines, {len(public_types)} public types, "
        f"{len(collisions)} collisions, {len(issues)} issues"
    )
    for item in issues:
        print(f"  [!] {item}")

    return 1 if issues else 0


if __name__ == "__main__":
    sys.exit(main())
