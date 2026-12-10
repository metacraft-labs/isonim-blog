"""Check the relative links of the repository's documentation.

Every relative link and image in README.md, AGENTS.md, docs/ and the shipped
themes' README files must name a file or directory of the repository, and a
`#fragment` must name a heading of the Markdown file it points to, with the
heading IDs GitHub gives them. External links (any URL with a scheme) are not
requested. Text inside fenced code blocks and code spans is not a link.

Usage: python3 scripts/check-doc-links.py [file.md ...]
Exits with status 1 and one line per broken link when any is found.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FENCE = re.compile(r"^\s*(`{3,}|~{3,})")
# [text](target) and ![alt](target), with an optional "title".
LINK = re.compile(r"!?\[(?:[^\[\]]|\[[^\[\]]*\])*\]\(\s*<?([^)\s>]+)>?(?:\s+\"[^\"]*\")?\s*\)")
CODE_SPAN = re.compile(r"(`+)(?:(?!\1).)+?\1")
HEADING = re.compile(r"^(#{1,6})\s+(.*?)\s*#*\s*$")


def default_files():
    files = [ROOT / "README.md", ROOT / "AGENTS.md"]
    files += sorted((ROOT / "docs").rglob("*.md"))
    files += sorted((ROOT / "themes").glob("*/README.md"))
    return [f for f in files if f.is_file()]


def prose_lines(text):
    """The lines of a Markdown file outside fenced code blocks, numbered."""
    fence = None
    for number, line in enumerate(text.splitlines(), 1):
        match = FENCE.match(line)
        if fence is None:
            if match:
                fence = match.group(1)
                continue
            yield number, line
        elif match and match.group(1)[0] == fence[0] and len(match.group(1)) >= len(fence):
            fence = None


def slug(heading):
    """GitHub's heading ID: markup removed, lower case, punctuation dropped,
    spaces turned into dashes."""
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading)
    text = text.replace("`", "").lower()
    text = re.sub(r"[^\w\- ]", "", text)
    return text.replace(" ", "-")


def anchors(path, cache={}):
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


def check(path):
    problems = []
    for number, line in prose_lines(path.read_text(encoding="utf-8")):
        for target in LINK.findall(CODE_SPAN.sub("", line)):
            if re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", target):
                continue  # an external URL or mailto:, not checked here
            file_part, _, fragment = target.partition("#")
            resolved = (path.parent / file_part).resolve() if file_part else path
            where = f"{path.relative_to(ROOT)}:{number}: {target}"
            if ROOT not in resolved.parents and resolved != ROOT:
                problems.append(f"{where}: leaves the repository")
            elif not resolved.exists():
                problems.append(f"{where}: no such file")
            elif fragment and resolved.suffix == ".md" and fragment not in anchors(resolved):
                problems.append(f"{where}: no heading with this ID")
    return problems


def main(arguments):
    files = [Path(a).resolve() for a in arguments] or default_files()
    problems = [problem for path in files for problem in check(path)]
    for problem in problems:
        print(problem)
    links = sum(len(LINK.findall(CODE_SPAN.sub("", line)))
                for path in files for _, line in prose_lines(path.read_text(encoding="utf-8")))
    print(f"Checked {links} links in {len(files)} files: {len(problems)} broken")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
