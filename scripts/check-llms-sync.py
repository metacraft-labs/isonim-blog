# SPDX-License-Identifier: Apache-2.0
# Copyright (c) Metacraft Labs Ltd.
"""Verify synchronisation between src/isonim_blog/cli.nim, llms.txt, llms-full.txt and README.md.

Checks:
- llms.txt exists, starts with `# isonim-blog`, has a `>` summary line, and
  stays strictly under 2,500 tokens (len(text) / 4 < 2500).
- Every CLI subcommand and flag declared in src/isonim_blog/cli.nim's
  helpText appears in both llms.txt and llms-full.txt, and every Usage line
  of helpText matches llms-full.txt verbatim.
- No undocumented `--flag` appears on an `isonim-blog ...` line in llms.txt
  or llms-full.txt.
- llms.txt, llms-full.txt and README.md link every docs/users/*.md page,
  README.md links llms.txt and llms-full.txt, and every relative Markdown
  link in llms.txt and llms-full.txt resolves in the repository.

Usage:
  python3 scripts/check-llms-sync.py
  python3 scripts/check-llms-sync.py --self-test
"""

import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOKEN_LIMIT = 2500
LINK = re.compile(
    r"!?\[(?:[^\[\]]|\[[^\[\]]*\])*\]\(\s*<?([^)\s>]+)>?(?:\s+\"[^\"]*\")?\s*\)"
)
CODE_SPAN = re.compile(r"(`+)(?:(?!\1).)+?\1")


def extract_cli_contract(cli_path):
    """Return (usage_lines, subcommands, flags) from src/isonim_blog/cli.nim."""
    text = cli_path.read_text(encoding="utf-8")
    match = re.search(r'const helpText\* = """(.*?)"""', text, re.S)
    if not match:
        raise ValueError(f"helpText not found in {cli_path}")
    help_text = match.group(1)

    raw_usage_lines = []
    logical_lines = []
    for raw in help_text.splitlines():
        stripped = raw.strip()
        if stripped.startswith("Usage:") or stripped.startswith("or:"):
            raw_usage_lines.append(raw)
            logical_lines.append(stripped.split(":", 1)[1].strip())
        elif logical_lines and raw.startswith(" ") and stripped.startswith("["):
            raw_usage_lines.append(raw)
            logical_lines[-1] += " " + stripped
        elif not stripped:
            break

    subcommands = []
    flags = set()
    for line in logical_lines:
        flags.update(re.findall(r"--[a-z0-9-]+", line))
        tokens = line.split()
        if len(tokens) < 2 or tokens[0] != "isonim-blog":
            continue
        parts = []
        for tok in tokens[1:]:
            if tok.startswith("[") or tok.startswith("<") or tok.startswith('"'):
                break
            parts.append(tok)
        if parts:
            subcommands.append(" ".join(parts))
    return raw_usage_lines, subcommands, flags


def check_links_in_file(path, root):
    problems = []
    for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        for target in LINK.findall(CODE_SPAN.sub("", line)):
            if re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", target):
                continue
            file_part, _, _ = target.partition("#")
            resolved = (path.parent / file_part).resolve() if file_part else path
            if root not in resolved.parents and resolved != root:
                problems.append(f"{path.relative_to(root)}:{lineno}: link leaves repo: {target}")
            elif not resolved.exists():
                problems.append(f"{path.relative_to(root)}:{lineno}: broken link: {target}")
    return problems


def check_unknown_cli_flags(text, rel_name, valid_flags):
    problems = []
    for lineno, line in enumerate(text.splitlines(), 1):
        if "isonim-blog " not in line:
            continue
        for seg in re.findall(r"isonim-blog [^`\n]+", line):
            for flag in re.findall(r"--[a-z0-9-]+", seg):
                if flag not in valid_flags:
                    problems.append(
                        f"{rel_name}:{lineno}: undocumented CLI flag {flag!r}"
                    )
    return problems


def check_repo(root=ROOT):
    problems = []
    cli_path = root / "src/isonim_blog/cli.nim"
    llms_path = root / "llms.txt"
    full_path = root / "llms-full.txt"
    readme_path = root / "README.md"

    for required in [cli_path, llms_path, full_path, readme_path]:
        if not required.is_file():
            problems.append(f"missing required file: {required.relative_to(root)}")
    if problems:
        return problems

    raw_usage_lines, subcommands, flags = extract_cli_contract(cli_path)
    llms_text = llms_path.read_text(encoding="utf-8")
    full_text = full_path.read_text(encoding="utf-8")
    readme_text = readme_path.read_text(encoding="utf-8")

    # 1. llms.txt structure and token budget (< 2,500 tokens = chars / 4).
    llms_lines = llms_text.splitlines()
    if not llms_lines or llms_lines[0].strip() != "# isonim-blog":
        problems.append("llms.txt: must start with '# isonim-blog'")
    if not any(line.startswith("> ") for line in llms_lines[:6]):
        problems.append("llms.txt: must include a '>' one-sentence summary near the top")
    est_tokens = len(llms_text) / 4.0
    if est_tokens >= TOKEN_LIMIT:
        problems.append(
            f"llms.txt: estimated {est_tokens:.1f} tokens ({len(llms_text)} chars) "
            f"exceeds limit of {TOKEN_LIMIT} tokens"
        )

    # 2. Full CLI subcommand + flag coverage in llms.txt and llms-full.txt.
    for name, text in [("llms.txt", llms_text), ("llms-full.txt", full_text)]:
        for subcmd in subcommands:
            if f"isonim-blog {subcmd}" not in text:
                problems.append(f"{name}: missing CLI subcommand 'isonim-blog {subcmd}'")
        for flag in sorted(flags):
            if flag not in text:
                problems.append(f"{name}: missing CLI flag {flag!r}")
        problems.extend(check_unknown_cli_flags(text, name, flags))

    # Exact Usage block in llms-full.txt matches cli.nim.
    for usage_line in raw_usage_lines:
        if usage_line not in full_text:
            problems.append(f"llms-full.txt: missing Usage line from cli.nim: {usage_line}")

    # 3. Every docs/users/*.md must be linked from llms.txt, llms-full.txt and README.md.
    user_docs = sorted((root / "docs/users").glob("*.md"))
    if not user_docs:
        problems.append("no docs/users/*.md files found")
    for doc in user_docs:
        rel = doc.relative_to(root).as_posix()
        for name, text in [
            ("llms.txt", llms_text),
            ("llms-full.txt", full_text),
            ("README.md", readme_text),
        ]:
            if f"({rel})" not in text:
                problems.append(f"{name}: missing link to {rel}")

    if "(llms-full.txt)" not in llms_text:
        problems.append("llms.txt: missing link to llms-full.txt")
    if "(llms.txt)" not in readme_text:
        problems.append("README.md: missing link to llms.txt")
    if "(llms-full.txt)" not in readme_text:
        problems.append("README.md: missing link to llms-full.txt")

    # 4. Every relative Markdown link in llms.txt and llms-full.txt resolves.
    problems.extend(check_links_in_file(llms_path, root))
    problems.extend(check_links_in_file(full_path, root))
    return problems


def self_test():
    def stage_copy(base):
        (base / "src/isonim_blog").mkdir(parents=True)
        (base / "docs/users").mkdir(parents=True)
        for rel in ["src/isonim_blog/cli.nim", "llms.txt", "llms-full.txt", "README.md"]:
            (base / rel).write_text((ROOT / rel).read_text(encoding="utf-8"), encoding="utf-8")
        for doc in (ROOT / "docs/users").glob("*.md"):
            (base / "docs/users" / doc.name).write_text("# doc\n", encoding="utf-8")

    with tempfile.TemporaryDirectory(prefix="check-llms-sync-") as tmp:
        root = Path(tmp).resolve()
        stage_copy(root)
        assert check_repo(root) == [], f"clean copy failed: {check_repo(root)}"

        # Negative control 1: llms.txt over 2,500 tokens (>= 10,000 chars)
        orig_llms = (root / "llms.txt").read_text(encoding="utf-8")
        (root / "llms.txt").write_text(orig_llms + ("x" * 10000), encoding="utf-8")
        probs = check_repo(root)
        assert any("exceeds limit" in p for p in probs), f"expected token limit failure: {probs}"
        (root / "llms.txt").write_text(orig_llms, encoding="utf-8")

        # Negative control 2: missing subcommand
        (root / "llms.txt").write_text(
            orig_llms.replace("isonim-blog theme eject", "isonim-blog theme-removed"),
            encoding="utf-8",
        )
        probs = check_repo(root)
        assert any("isonim-blog theme eject" in p for p in probs), f"expected missing cmd: {probs}"
        (root / "llms.txt").write_text(orig_llms, encoding="utf-8")

        # Negative control 3: missing flag
        (root / "llms.txt").write_text(
            orig_llms.replace("--incremental", ""), encoding="utf-8"
        )
        probs = check_repo(root)
        assert any("--incremental" in p for p in probs), f"expected missing flag: {probs}"
        (root / "llms.txt").write_text(orig_llms, encoding="utf-8")

        # Negative control 4: broken link
        (root / "llms.txt").write_text(
            orig_llms + "\n- [Ghost](docs/users/ghost.md)\n", encoding="utf-8"
        )
        probs = check_repo(root)
        assert any("broken link" in p for p in probs), f"expected broken link: {probs}"
        (root / "llms.txt").write_text(orig_llms, encoding="utf-8")

        # Negative control 5: invented CLI flag
        (root / "llms.txt").write_text(
            orig_llms + "\n`isonim-blog build --magic-flag`\n", encoding="utf-8"
        )
        probs = check_repo(root)
        assert any("undocumented CLI flag" in p for p in probs), f"expected bad flag: {probs}"

    print("check-llms-sync self-test passed (5 negative controls)")
    return 0


def main(arguments):
    if arguments == ["--self-test"]:
        return self_test()
    if arguments:
        print("Usage: check-llms-sync.py [--self-test]", file=sys.stderr)
        return 2
    problems = check_repo(ROOT)
    for problem in problems:
        print(problem)
    llms_chars = len((ROOT / "llms.txt").read_text(encoding="utf-8"))
    print(
        f"Checked llms sync (llms.txt: {llms_chars} chars / {llms_chars / 4:.0f} est. tokens): "
        f"{len(problems)} issues"
    )
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
