#!/usr/bin/env python3
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---
"""Check that every relationship in a design document names a document that exists.

A document's slug is its filename without `.yml`. Each slug listed under the `relationships` of a design document in `docs/`, or in the front matter of a root Markdown file, must be either the slug of a design document in `docs/`, or a document in another Intentional repository, written with that document's URL as a line comment:

    realizes: intentional-cli  # https://github.com/wyrd-company/intentional/blob/main/concepts/intentional-cli.yml

The check reads this repository only. It does not fetch the URLs. It uses yq to parse YAML.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

OTHER_REPO_URL = r"https://github\.com/wyrd-company/[a-z0-9.-]+/blob/main/(?:[a-z-]+/)+{slug}\.yml"
ROOT_MARKDOWN = ["README.md", "CONTRIBUTING.md", "AGENTS.md"]


def load(path: Path, front_matter: bool) -> dict:
    args = ["yq", "-o=json"] + (["--front-matter=extract"] if front_matter else []) + [".", str(path)]
    out = subprocess.run(args, check=True, capture_output=True, text=True).stdout
    data = json.loads(out) if out.strip() else None
    return data if isinstance(data, dict) else {}


def has_url(text: str, slug: str) -> bool:
    url = OTHER_REPO_URL.format(slug=re.escape(slug))
    pattern = rf"^[ \t]*(?:-[ \t]*|[a-z-]+:[ \t]*){re.escape(slug)}[ \t]+#[ \t]*{url}[ \t]*$"
    return re.search(pattern, text, re.MULTILINE) is not None


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    docs = sorted(p for p in (root / "docs").rglob("*.yml") if "fixtures" not in p.parts and p.parent.name != "user")
    slugs = {p.stem for p in docs}
    sources = [(p, False) for p in docs] + [(root / name, True) for name in ROOT_MARKDOWN]
    failures = []
    for path, front_matter in sources:
        text = path.read_text(encoding="utf-8")
        relationships = load(path, front_matter).get("relationships") or {}
        for name, targets in relationships.items():
            for target in targets if isinstance(targets, list) else [targets]:
                if target in slugs or has_url(text, target):
                    continue
                failures.append(f"{path.relative_to(root)}: {name} {target}: no document in docs/ has this slug, and no URL comment names it")
    for failure in failures:
        print(failure, file=sys.stderr)
    print(f"{len(sources)} documents, {len(failures)} unresolved relationships")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
