# SPDX-License-Identifier: Apache-2.0
# Copyright (c) Metacraft Labs Ltd.
"""Validate YAML front matter and provenance references in documentation.

Rules enforced:
- README.md, AGENTS.md and docs/contributors/*.md must contain NO YAML
  front matter.
- Every docs/users/*.md must carry YAML front matter with:
  - title (non-empty string)
  - kind in {tutorial, how-to, reference, explanation}
  - persona (non-empty string)
  - verifies (non-empty mapping with at least one entry)
- Every path under verifies.scenario, verifies.tests, verifies.files and
  verifies.benchmarks must resolve inside the repository to an existing file.
- Every entry under verifies.commands must match a real CLI subcommand
  (and valid flags) defined in src/isonim_blog/cli.nim.

Usage:
  python3 scripts/check-doc-provenance.py
  python3 scripts/check-doc-provenance.py --self-test
"""

import re
import shlex
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ALLOWED_KINDS = {"tutorial", "how-to", "reference", "explanation"}
PATH_VERIFY_KEYS = {"scenario", "tests", "files", "benchmarks"}
ALLOWED_VERIFY_KEYS = PATH_VERIFY_KEYS | {"commands"}


def parse_cli_commands(cli_path):
    """Extract {command_prefix: set_of_flags} from helpText in cli.nim."""
    text = cli_path.read_text(encoding="utf-8")
    match = re.search(r'const helpText\* = """(.*?)"""', text, re.S)
    if not match:
        raise ValueError(f"helpText not found in {cli_path}")
    help_text = match.group(1)

    # Join wrapped usage continuation lines into logical usage entries.
    usage_lines = []
    for raw in help_text.splitlines():
        stripped = raw.strip()
        if stripped.startswith("Usage:") or stripped.startswith("or:"):
            entry = stripped.split(":", 1)[1].strip()
            usage_lines.append(entry)
        elif usage_lines and raw.startswith(" ") and stripped.startswith("["):
            usage_lines[-1] += " " + stripped
        elif not stripped:
            break

    commands = {}
    for line in usage_lines:
        tokens = line.split()
        if not tokens or tokens[0] != "isonim-blog":
            continue
        cmd_parts = ["isonim-blog"]
        for tok in tokens[1:]:
            if tok.startswith("[") or tok.startswith("<") or tok.startswith('"'):
                break
            cmd_parts.append(tok)
        flags = set(re.findall(r"--[a-z0-9-]+", line))
        cmd = " ".join(cmd_parts)
        commands.setdefault(cmd, set()).update(flags)
    if "isonim-blog" in commands:
        commands["isonim-blog"].add("-h")
    return commands


def has_front_matter(text):
    lines = text.splitlines()
    return bool(lines) and lines[0].strip() == "---"


def unquote(value):
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in {"'", '"'}:
        return value[1:-1]
    return value


def parse_inline_list(value):
    inner = value.strip()[1:-1].strip()
    if not inner:
        return []
    return [unquote(part) for part in inner.split(",") if part.strip()]


def parse_front_matter(text):
    """Parse the repository's YAML front-matter subset without third-party packages."""
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return None
    end = None
    for idx in range(1, len(lines)):
        if lines[idx].strip() == "---":
            end = idx
            break
    if end is None:
        raise ValueError("unterminated YAML front matter")

    data = {}
    current_map_key = None
    current_list_target = None

    for raw in lines[1:end]:
        stripped = raw.strip()
        if not stripped or stripped.startswith("#"):
            continue
        indent = len(raw) - len(raw.lstrip(" "))
        if indent == 0:
            current_map_key = None
            current_list_target = None
            if ":" not in stripped:
                raise ValueError(f"invalid front-matter line: {raw}")
            key, _, rest = stripped.partition(":")
            key = key.strip()
            rest = rest.strip()
            if not rest:
                data[key] = {}
                current_map_key = key
            elif rest.startswith("[") and rest.endswith("]"):
                data[key] = parse_inline_list(rest)
            else:
                data[key] = unquote(rest)
        elif indent > 0 and current_map_key is not None:
            if stripped.startswith("- "):
                if current_list_target is None:
                    raise ValueError(f"unexpected list item: {raw}")
                current_list_target.append(unquote(stripped[2:]))
            else:
                if ":" not in stripped:
                    raise ValueError(f"invalid nested front-matter line: {raw}")
                subkey, _, rest = stripped.partition(":")
                subkey = subkey.strip()
                rest = rest.strip()
                parent = data[current_map_key]
                if not isinstance(parent, dict):
                    raise ValueError(f"expected mapping for {current_map_key}")
                if not rest:
                    parent[subkey] = []
                    current_list_target = parent[subkey]
                elif rest.startswith("[") and rest.endswith("]"):
                    parent[subkey] = parse_inline_list(rest)
                    current_list_target = None
                else:
                    parent[subkey] = unquote(rest)
                    current_list_target = None
        else:
            raise ValueError(f"unexpected indentation in front matter: {raw}")
    return data


def check_command(entry, commands):
    tokens = shlex.split(entry)
    if not tokens or tokens[0] != "isonim-blog":
        return f"command must start with 'isonim-blog': {entry!r}"
    # If the second token is a subcommand word (not a flag), do not fall back
    # to bare 'isonim-blog': it must match a real subcommand of length >= 2.
    min_len = 2 if (len(tokens) >= 2 and not tokens[1].startswith("-")) else 1
    matched = None
    for length in range(len(tokens), min_len - 1, -1):
        candidate = " ".join(tokens[:length])
        if candidate in commands:
            matched = (candidate, tokens[length:])
            break
    if matched is None:
        return f"unknown CLI command: {entry!r}"
    cmd, rest = matched
    allowed_flags = commands[cmd]
    for tok in rest:
        if tok.startswith("-") and tok not in allowed_flags:
            return f"unknown flag {tok!r} for command {cmd!r}"
    return None


def check_repo(root=ROOT):
    problems = []
    cli_path = root / "src/isonim_blog/cli.nim"
    if not cli_path.is_file():
        return [f"missing CLI definition: {cli_path}"]
    commands = parse_cli_commands(cli_path)

    # 1. Plain Markdown files must NOT carry YAML front matter.
    plain_files = [root / "README.md", root / "AGENTS.md"]
    contrib_dir = root / "docs/contributors"
    if contrib_dir.is_dir():
        plain_files += sorted(contrib_dir.glob("*.md"))
    for path in plain_files:
        if not path.is_file():
            continue
        if has_front_matter(path.read_text(encoding="utf-8")):
            problems.append(
                f"{path.relative_to(root)}: must not have YAML front matter"
            )

    # 2. Every docs/users/*.md must have valid front matter + resolvable verifies.
    user_docs = sorted((root / "docs/users").glob("*.md"))
    if not user_docs:
        problems.append("no user documentation files found under docs/users/")
        return problems

    for path in user_docs:
        rel = path.relative_to(root)
        text = path.read_text(encoding="utf-8")
        try:
            fm = parse_front_matter(text)
        except ValueError as err:
            problems.append(f"{rel}: {err}")
            continue
        if fm is None:
            problems.append(f"{rel}: missing YAML front matter")
            continue

        title = fm.get("title")
        if not isinstance(title, str) or not title.strip():
            problems.append(f"{rel}: missing or empty 'title'")

        kind = fm.get("kind")
        if kind not in ALLOWED_KINDS:
            problems.append(
                f"{rel}: 'kind' must be one of {sorted(ALLOWED_KINDS)}, got {kind!r}"
            )

        persona = fm.get("persona")
        if not isinstance(persona, str) or not persona.strip():
            problems.append(f"{rel}: missing or empty 'persona'")

        verifies = fm.get("verifies")
        if not isinstance(verifies, dict) or not verifies:
            problems.append(f"{rel}: missing or empty 'verifies' mapping")
            continue

        entries = 0
        for key, value in verifies.items():
            if key not in ALLOWED_VERIFY_KEYS:
                problems.append(f"{rel}: unknown verifies key {key!r}")
                continue
            items = [value] if isinstance(value, str) else value
            if not isinstance(items, list) or not items:
                problems.append(f"{rel}: verifies.{key} must be non-empty")
                continue
            for item in items:
                entries += 1
                if key in PATH_VERIFY_KEYS:
                    resolved = (root / item).resolve()
                    if root not in resolved.parents and resolved != root:
                        problems.append(
                            f"{rel}: verifies.{key} path leaves repo: {item}"
                        )
                    elif not resolved.exists():
                        problems.append(
                            f"{rel}: verifies.{key} path does not exist: {item}"
                        )
                elif key == "commands":
                    err = check_command(item, commands)
                    if err:
                        problems.append(f"{rel}: verifies.commands: {err}")
        if entries == 0:
            problems.append(f"{rel}: verifies must declare at least one entry")

    return problems


def self_test():
    real_cli = ROOT / "src/isonim_blog/cli.nim"
    cli_text = real_cli.read_text(encoding="utf-8")

    def make_repo(base):
        (base / "src/isonim_blog").mkdir(parents=True)
        (base / "src/isonim_blog/cli.nim").write_text(cli_text, encoding="utf-8")
        (base / "docs/users").mkdir(parents=True)
        (base / "docs/contributors").mkdir(parents=True)
        (base / "tests").mkdir(parents=True)
        (base / "tests/test_ok.nim").write_text("# ok\n", encoding="utf-8")
        (base / "README.md").write_text("# Repo\n", encoding="utf-8")
        (base / "AGENTS.md").write_text("# Agents\n", encoding="utf-8")
        (base / "docs/contributors/development.md").write_text(
            "# Dev\n", encoding="utf-8"
        )
        (base / "docs/users/guide.md").write_text(
            "---\n"
            "title: Guide\n"
            "kind: how-to\n"
            "persona: blog-author\n"
            "verifies:\n"
            "  scenario: tests/test_ok.nim\n"
            "  commands:\n"
            "    - isonim-blog build --drafts\n"
            "  tests:\n"
            "    - tests/test_ok.nim\n"
            "---\n\n# Guide\n",
            encoding="utf-8",
        )

    with tempfile.TemporaryDirectory(prefix="check-doc-provenance-") as tmp:
        root = Path(tmp).resolve()
        make_repo(root)
        assert check_repo(root) == [], "valid synthetic repo failed"

        # Negative control 1: broken verifies.tests reference
        (root / "docs/users/guide.md").write_text(
            "---\ntitle: Guide\nkind: how-to\npersona: blog-author\nverifies:\n"
            "  tests:\n    - tests/does_not_exist.nim\n---\n\n# Guide\n",
            encoding="utf-8",
        )
        probs = check_repo(root)
        assert probs and "does not exist" in probs[0], f"expected missing path: {probs}"

        # Negative control 2: unknown CLI command
        (root / "docs/users/guide.md").write_text(
            "---\ntitle: Guide\nkind: how-to\npersona: blog-author\nverifies:\n"
            "  commands:\n    - isonim-blog deploy-magic\n---\n\n# Guide\n",
            encoding="utf-8",
        )
        probs = check_repo(root)
        assert probs and "unknown CLI command" in probs[0], f"expected bad cmd: {probs}"

        # Negative control 3: invalid kind
        (root / "docs/users/guide.md").write_text(
            "---\ntitle: Guide\nkind: blogpost\npersona: blog-author\nverifies:\n"
            "  tests:\n    - tests/test_ok.nim\n---\n\n# Guide\n",
            encoding="utf-8",
        )
        probs = check_repo(root)
        assert probs and "'kind'" in probs[0], f"expected bad kind: {probs}"

        # Negative control 4: missing front matter on docs/users/*.md
        (root / "docs/users/guide.md").write_text("# No front matter\n", encoding="utf-8")
        probs = check_repo(root)
        assert probs and "missing YAML front matter" in probs[0]

        # Negative control 5: front matter on README.md or docs/contributors/*.md
        (root / "docs/users/guide.md").write_text(
            "---\ntitle: Guide\nkind: reference\npersona: blog-author\nverifies:\n"
            "  tests:\n    - tests/test_ok.nim\n---\n\n# Guide\n",
            encoding="utf-8",
        )
        (root / "README.md").write_text("---\ntitle: Bad\n---\n\n# Repo\n", encoding="utf-8")
        (root / "docs/contributors/development.md").write_text(
            "---\ntitle: Bad\n---\n\n# Dev\n", encoding="utf-8"
        )
        probs = check_repo(root)
        assert len(probs) == 2 and all("must not have YAML front matter" in p for p in probs)

    print("check-doc-provenance self-test passed (5 negative controls)")
    return 0


def main(arguments):
    if arguments == ["--self-test"]:
        return self_test()
    if arguments:
        print("Usage: check-doc-provenance.py [--self-test]", file=sys.stderr)
        return 2
    problems = check_repo(ROOT)
    for problem in problems:
        print(problem)
    user_count = len(list((ROOT / "docs/users").glob("*.md")))
    print(f"Checked provenance on {user_count} user docs: {len(problems)} issues")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
