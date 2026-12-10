#!/usr/bin/env python3
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---
"""Check that every relationship in a design document names a document that exists.

A document's slug is its filename without `.yml`. Each slug listed under the `relationships` of a design document in `docs/`, or in the front matter of a root Markdown file, must be either the slug of a design document in `docs/`, or a document in another Intentional repository, written with that document's URL as a line comment on the relationship's own line:

    realizes: intentional-cli  # https://github.com/wyrd-company/intentional/blob/main/concepts/intentional-cli.yml

The check reads this repository only. It does not fetch the URLs. It uses yq to parse YAML.

Usage: check-relationships.py [ROOT], where ROOT defaults to the repository root.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

OTHER_REPO_URL = r"https://github\.com/wyrd-company/[a-z0-9.-]+/blob/main/(?:[a-z-]+/)+(?P<url_slug>[a-z0-9-]+)\.yml"
ROOT_MARKDOWN = ["README.md", "CONTRIBUTING.md", "AGENTS.md"]
KEY_LINE = re.compile(r"^  (?P<name>[a-z-]+):[ \t]*(?P<rest>.*)$")
ITEM_LINE = re.compile(r"^    -[ \t]*(?P<rest>.*)$")
VALUE = re.compile(rf"^(?P<slug>[a-z0-9-]+)[ \t]+#[ \t]*{OTHER_REPO_URL}[ \t]*$")


def load(path: Path, front_matter: bool) -> dict:
    args = ["yq", "-o=json"] + (["--front-matter=extract"] if front_matter else []) + [".", str(path)]
    out = subprocess.run(args, check=True, capture_output=True, text=True).stdout
    data = json.loads(out) if out.strip() else None
    return data if isinstance(data, dict) else {}


def yaml_text(text: str, front_matter: bool) -> list[str]:
    """The lines of the YAML document: the whole file, or only a Markdown file's front matter."""
    lines = text.splitlines()
    if not front_matter:
        return lines
    if not lines or lines[0] != "---":
        return []
    end = lines.index("---", 1) if "---" in lines[1:] else len(lines)
    return lines[1:end]


def urls_on_relationship_lines(lines: list[str]) -> set[tuple[str, str]]:
    """Each (relationship, slug) in the top-level `relationships` block whose own line carries a URL for that slug."""
    found = set()
    inside = False
    name = None
    for line in lines:
        if line == "relationships:":
            inside = True
            continue
        if not inside:
            continue
        if line and not line.startswith(" "):
            break
        key = KEY_LINE.match(line)
        item = ITEM_LINE.match(line)
        if key:
            name, rest = key["name"], key["rest"]
        elif item and name:
            rest = item["rest"]
        else:
            continue
        value = VALUE.match(rest)
        if value and value["slug"] == value["url_slug"]:
            found.add((name, value["slug"]))
    return found


def main() -> int:
    root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent
    docs = sorted(p for p in (root / "docs").rglob("*.yml") if "fixtures" not in p.relative_to(root).parts and p.parent.name != "user")
    slugs = {p.stem for p in docs}
    sources = [(p, False) for p in docs] + [(root / name, True) for name in ROOT_MARKDOWN if (root / name).is_file()]
    failures = []
    for path, front_matter in sources:
        text = path.read_text(encoding="utf-8")
        with_url = urls_on_relationship_lines(yaml_text(text, front_matter))
        relationships = load(path, front_matter).get("relationships") or {}
        for name, targets in relationships.items():
            for target in targets if isinstance(targets, list) else [targets]:
                if target in slugs or (name, target) in with_url:
                    continue
                failures.append(f"{path.relative_to(root)}: {name} {target}: no document in docs/ has this slug, and no URL comment on its line names it")
    for failure in failures:
        print(failure, file=sys.stderr)
    print(f"{len(sources)} documents, {len(failures)} unresolved relationships")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
