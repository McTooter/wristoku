#!/usr/bin/env python3
"""Semantic checks for AidokuWatch.xcodeproj/project.pbxproj.

A pbxproj can look well-formed and still be broken: dangling object IDs, or
file references that no group ever lists (Xcode then resolves them against
the project root and the build fails with "Build input files cannot be
found"). This script catches both without needing Xcode.

Usage:
    python Tools/check_project_refs.py
"""

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PBXPROJ = os.path.join(ROOT, "AidokuWatch.xcodeproj", "project.pbxproj")

ID = re.compile(r"\b[0-9A-F]{24}\b")
DEFINITION = re.compile(r"^\t\t([0-9A-F]{24})\b[^=]*= \{", re.MULTILINE)


def main():
    with open(PBXPROJ, encoding="utf-8") as handle:
        text = handle.read()

    definitions = set(DEFINITION.findall(text))
    referenced = set(ID.findall(text))
    problems = []

    missing = sorted(referenced - definitions)
    for object_id in missing:
        problems.append(f"referenced but never defined: {object_id}")

    # Every PBXFileReference must be listed as a child of some group,
    # otherwise Xcode resolves it against the project root.
    file_refs = set(re.findall(
        r"^\t\t([0-9A-F]{24}) /\* [^*]+ \*/ = \{isa = PBXFileReference;", text, re.MULTILINE))
    group_children = set()
    for body in re.findall(r"isa = PBXGroup;(.*?)\n\t\t\};", text, re.DOTALL):
        children = re.search(r"children = \((.*?)\);", body, re.DOTALL)
        if children:
            group_children.update(ID.findall(children.group(1)))
    for object_id in sorted(file_refs - group_children):
        problems.append(f"file reference not attached to any group: {object_id}")

    if problems:
        for problem in problems:
            print("FAIL:", problem)
        return 1
    print(f"OK: {len(definitions)} objects, every reference resolves and every file is grouped")
    return 0


if __name__ == "__main__":
    sys.exit(main())
