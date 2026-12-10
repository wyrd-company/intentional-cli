#!/usr/bin/env python3
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---
"""Check that every relationship in a design document names a document that exists.

A document's slug is its filename without `.yml`. Each slug listed under the `relationships` of a design document in `docs/`, or in the front matter of a root Markdown file, must be either the slug of a design document in `docs/`, or a document in another Intentional repository, written with that document's URL as the end-of-line comment of that relationship value:

    realizes: intentional-cli  # https://github.com/wyrd-company/intentional/blob/main/concepts/intentional-cli.yml

A relationship list is block style, one item per line, so each item can carry its own URL comment; a flow-style list such as `[a, b]` fails. A relationship list may not be empty or name the same slug twice.

The check parses YAML with ruamel.yaml, which keeps each node's comments, and reads the comment that ruamel attaches to each value on that value's own line. It reads this repository only and does not fetch the URLs.

Usage: check-relationships.py [ROOT], where ROOT defaults to the repository root.
       check-relationships.py --self-test, which runs the fixtures in scripts/fixtures/relationships/.
"""

import re
import sys
from pathlib import Path

from ruamel.yaml import YAML
from ruamel.yaml.comments import CommentedMap, CommentedSeq

OTHER_REPO_URL = re.compile(r"https://github\.com/wyrd-company/[a-z0-9.-]+/blob/main/(?:[a-z-]+/)+(?P<slug>[a-z0-9-]+)\.yml")
ROOT_MARKDOWN = ["README.md", "CONTRIBUTING.md", "AGENTS.md"]
SCRIPTS = Path(__file__).resolve().parent


def front_matter(text: str) -> str:
    """The YAML front matter of a Markdown file, or an empty document."""
    lines = text.splitlines(keepends=True)
    if not lines or lines[0].rstrip("\r\n") != "---":
        return ""
    for end, line in enumerate(lines[1:], start=1):
        if line.rstrip("\r\n") == "---":
            return "".join(lines[1:end])
    return ""


def end_of_line_comment(token_list, index: int, line: int) -> str | None:
    """The text of the comment ruamel holds at `index` for a node on `line`, if that comment starts on the same line."""
    if not token_list or len(token_list) <= index or token_list[index] is None:
        return None
    token = token_list[index]
    # ruamel folds following blank lines and standalone comments into this token; only its first line is the node's own comment.
    if token.start_mark.line != line or not token.value.startswith("#"):
        return None
    return token.value.splitlines()[0].lstrip("#").strip()


def names_url(comment: str | None, slug: str) -> bool:
    match = OTHER_REPO_URL.fullmatch(comment or "")
    return match is not None and match["slug"] == slug


def relationship_values(relationships: CommentedMap):
    """Yield (relationship, slug, end-of-line comment, position) for every value under `relationships`."""
    for name, value in relationships.items():
        if isinstance(value, CommentedSeq):
            for index, slug in enumerate(value):
                line, _ = value.lc.item(index)
                yield name, slug, end_of_line_comment(value.ca.items.get(index), 0, line), index
        else:
            line, _ = relationships.lc.value(name)
            yield name, value, end_of_line_comment(relationships.ca.items.get(name), 2, line), None


def check(root: Path) -> list[str]:
    yaml = YAML(typ="rt")
    docs = sorted(p for p in (root / "docs").rglob("*.yml") if "fixtures" not in p.relative_to(root).parts and p.parent.name != "user")
    slugs = {p.stem for p in docs}
    sources = [(p, False) for p in docs] + [(root / name, True) for name in ROOT_MARKDOWN if (root / name).is_file()]
    failures = []
    for path, is_markdown in sources:
        text = path.read_text(encoding="utf-8")
        document = yaml.load(front_matter(text) if is_markdown else text)
        relationships = document.get("relationships") if isinstance(document, CommentedMap) else None
        if not isinstance(relationships, CommentedMap):
            continue
        empty = [name for name, value in relationships.items() if value is None or (isinstance(value, CommentedSeq) and not value)]
        for name in empty:
            failures.append(f"{path.relative_to(root)}: {name}: names no document; remove the relationship or list its documents")
        flow = [name for name, value in relationships.items() if name not in empty and isinstance(value, CommentedSeq) and value.fa.flow_style()]
        for name in flow:
            failures.append(f"{path.relative_to(root)}: {name}: relationship lists must be block style, one item per line with any URL comment on the item's line")
        seen = set()
        for name, slug, comment, index in relationship_values(relationships):
            if name in flow or name in empty:
                continue
            where = f"{path.relative_to(root)}: {name} {slug}"
            if index is not None:
                if (name, slug) in seen:
                    failures.append(f"{where}: listed more than once")
                    continue
                seen.add((name, slug))
            if slug in slugs or names_url(comment, slug):
                continue
            failures.append(f"{where}: no document in docs/ has this slug, and no URL comment on this value names it")
    return failures


def self_test() -> int:
    """Run check() on each fixture and compare its failures with the fixture's expected.txt."""
    fixtures = SCRIPTS / "fixtures" / "relationships"
    problems = []
    for fixture in sorted(p for p in fixtures.iterdir() if p.is_dir()):
        expected = (fixture / "expected.txt").read_text(encoding="utf-8").splitlines()
        actual = check(fixture)
        if actual != expected:
            problems.append(f"{fixture.name}: expected {expected}, got {actual}")
    for problem in problems:
        print(problem, file=sys.stderr)
    print(f"Relationship check fixtures: {len(problems)} unexpected results")
    return 1 if problems else 0


def main() -> int:
    if sys.argv[1:] == ["--self-test"]:
        return self_test()
    root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else SCRIPTS.parent
    failures = check(root)
    for failure in failures:
        print(failure, file=sys.stderr)
    print(f"{len(failures)} unresolved relationships")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
