#!/usr/bin/env python3
"""Parses every Swift file with the tree-sitter Swift grammar.

This is a syntax check, not a type check: it catches unbalanced braces,
broken string literals and malformed declarations, which is what can be
verified without Xcode. Exit code 1 when any file has a parse error.

Usage:
    python Tools/check_swift_syntax.py
"""

import os
import sys

try:
    import tree_sitter
    import tree_sitter_swift
except ImportError:
    print("tree-sitter is not installed: pip install tree_sitter tree_sitter_swift")
    sys.exit(2)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_DIR = os.path.join(ROOT, "AidokuWatch")


def is_known_empty_tuple_quirk(node, source):
    """The tree-sitter Swift grammar flags the empty tuple `()`.

    It reports a missing `!` right after `(` when a closure or call returns
    `()`. That is a grammar limitation, not a source error, so it is skipped
    here (documented in docs/TESTING.md).
    """
    if not node.is_missing or node.type != "!":
        return False
    before = source[max(0, node.start_byte - 1):node.start_byte]
    after = source[node.start_byte:node.start_byte + 1]
    return before == b"(" and after == b")"


def parse_errors(node, source):
    """Yields ERROR nodes and real MISSING nodes (empty-tuple quirk excluded)."""
    if node.type == "ERROR" or (node.is_missing and not is_known_empty_tuple_quirk(node, source)):
        yield node
        return
    for child in node.children:
        yield from parse_errors(child, source)


def main():
    language = tree_sitter.Language(tree_sitter_swift.language())
    parser = tree_sitter.Parser(language)

    files = []
    for dirpath, dirnames, filenames in os.walk(APP_DIR):
        dirnames.sort()
        for name in sorted(filenames):
            if name.endswith(".swift"):
                files.append(os.path.join(dirpath, name))

    failed = 0
    for path in files:
        with open(path, "rb") as handle:
            source = handle.read()
        tree = parser.parse(source)
        errors = list(parse_errors(tree.root_node, source))
        if errors:
            failed += 1
            rel = os.path.relpath(path, ROOT)
            for node in errors[:5]:
                row, column = node.start_point
                print(f"{rel}:{row + 1}:{column + 1}: {node.type}"
                      + (" (missing)" if node.is_missing else ""))
                snippet = source[node.start_byte:node.end_byte][:80]
                print("    " + snippet.decode("utf-8", "replace").replace("\n", "\\n"))

    if failed:
        print(f"FAIL: {failed}/{len(files)} files have parse errors")
        return 1
    print(f"OK: {len(files)} Swift files parsed with no syntax errors")
    return 0


if __name__ == "__main__":
    sys.exit(main())
