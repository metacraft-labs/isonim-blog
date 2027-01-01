# SPDX-License-Identifier: Apache-2.0
# Copyright (c) Metacraft Labs Ltd.
"""Check the relative links of the repository's documentation.

Every relative link and image in README.md, AGENTS.md, docs/ and the shipped
themes' README files must name a file or directory of the repository, and a
`#fragment` must name a heading of the Markdown file it points to, with the
heading IDs GitHub gives them. External links (any URL with a scheme) are not
requested. Leading YAML front matter, fenced code blocks and code spans are
ignored.

Usage:
  python3 scripts/check-doc-links.py [file.md ...]
  python3 scripts/check-doc-links.py --self-test
Exits with status 1 and one line per broken link when any is found.
"""

import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FENCE = re.compile(r"^\s*(`{3,}|~{3,})")
# [text](target) and ![alt](target), with an optional "title".
LINK = re.compile(
    r"!?\[(?:[^\[\]]|\[[^\[\]]*\])*\]\(\s*<?([^)\s>]+)>?(?:\s+\"[^\"]*\")?\s*\)"
)
CODE_SPAN = re.compile(r"(`+)(?:(?!\1).)+?\1")
HEADING = re.compile(r"^(#{1,6})\s+(.*?)\s*#*\s*$")


def default_files(root=ROOT):
    files = [root / "README.md", root / "AGENTS.md"]
    files += sorted((root / "docs").rglob("*.md"))
    files += sorted((root / "themes").glob("*/README.md"))
    return [f for f in files if f.is_file()]


def prose_lines(text):
    """The lines of a Markdown file outside YAML front matter and fenced code blocks."""
    lines = text.splitlines()
    start = 0
    if lines and lines[0].strip() == "---":
        for idx in range(1, len(lines)):
            if lines[idx].strip() == "---":
                start = idx + 1
                break
    fence = None
    for number, line in enumerate(lines[start:], start + 1):
        match = FENCE.match(line)
        if fence is None:
            if match:
                fence = match.group(1)
                continue
            yield number, line
        elif (
            match
            and match.group(1)[0] == fence[0]
            and len(match.group(1)) >= len(fence)
        ):
            fence = None


def slug(heading):
    """GitHub's heading ID: markup removed, lower case, punctuation dropped,
    spaces turned into dashes."""
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading)
    text = text.replace("`", "").lower()
    text = re.sub(r"[^\w\- ]", "", text)
    return text.replace(" ", "-")


def anchors(path, cache=None):
    if cache is None:
        cache = {}
    if path not in cache:
        seen, ids = {}, set()
        for _, line in prose_lines(path.read_text(encoding="utf-8")):
            match = HEADING.match(line)
            if not match:
                continue
            base = slug(match.group(2))
            count = seen.get(base, 0)
            seen[base] = count + 1
            ids.add(base if count == 0 else f"{base}-{count}")
        cache[path] = ids
    return cache[path]


def check(path, root=ROOT, cache=None):
    if cache is None:
        cache = {}
    problems = []
    for number, line in prose_lines(path.read_text(encoding="utf-8")):
        for target in LINK.findall(CODE_SPAN.sub("", line)):
            if re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", target):
                continue  # an external URL or mailto:, not checked here
            file_part, _, fragment = target.partition("#")
            resolved = (path.parent / file_part).resolve() if file_part else path
            where = f"{path.relative_to(root)}:{number}: {target}"
            if root not in resolved.parents and resolved != root:
                problems.append(f"{where}: leaves the repository")
            elif not resolved.exists():
                problems.append(f"{where}: no such file")
            elif (
                fragment
                and resolved.suffix == ".md"
                and fragment not in anchors(resolved, cache)
            ):
                problems.append(f"{where}: no heading with this ID")
    return problems


def self_test():
    with tempfile.TemporaryDirectory(prefix="check-doc-links-") as tmp:
        root = Path(tmp).resolve()
        (root / "target.md").write_text(
            "---\ntitle: Target\n# [fake](missing.md)\n---\n\n# Target Heading\n",
            encoding="utf-8",
        )
        ok_doc = root / "ok.md"
        ok_doc.write_text(
            "---\ntitle: Ok\nverifies:\n  note: '[ignored](nope.md)'\n---\n\n"
            "# Intro\n\nSee [Target](target.md#target-heading).\n",
            encoding="utf-8",
        )
        assert check(ok_doc, root=root) == [], "valid doc with front matter failed"

        bad_file = root / "bad-file.md"
        bad_file.write_text("See [Missing](missing.md).\n", encoding="utf-8")
        missing_problems = check(bad_file, root=root)
        assert len(missing_problems) == 1 and "no such file" in missing_problems[0]

        bad_anchor = root / "bad-anchor.md"
        bad_anchor.write_text("See [Bad](target.md#no-such-heading).\n", encoding="utf-8")
        anchor_problems = check(bad_anchor, root=root)
        assert len(anchor_problems) == 1 and "no heading with this ID" in anchor_problems[0]

    print("check-doc-links self-test passed (front matter + 2 negative controls)")
    return 0


def main(arguments):
    if arguments == ["--self-test"]:
        return self_test()
    files = [Path(a).resolve() for a in arguments] or default_files()
    cache = {}
    problems = [problem for path in files for problem in check(path, ROOT, cache)]
    for problem in problems:
        print(problem)
    links = sum(
        len(LINK.findall(CODE_SPAN.sub("", line)))
        for path in files
        for _, line in prose_lines(path.read_text(encoding="utf-8"))
    )
    print(f"Checked {links} links in {len(files)} files: {len(problems)} broken")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
