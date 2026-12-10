#!/usr/bin/env python3
# ---
# relationships:
#   publishes: intent-driven-polyglot-release
# ---
"""Build the artifact intentional.foo's publish-release workflow places on the site.

The artifact holds the release notes, the CLI's changelog, and the JSON schemas the CLI ships, laid out as wyrd-company/intentional.foo's docs/developer/publish-release.md describes:

    release-notes.md   the release's changelog section, without its heading
    CHANGELOG.md       the CLI's whole generated changelog
    schemas/<path>     each docs/specifications/*.schema.yml as JSON, at its $id path under https://intentional.foo/schemas/

Usage:
    OUT must not exist, or be an empty directory.

    build-site-artifact.py OUT --tag TAG   for a release: TAG is the CLI's version tag, and the date is the tag's tagger date in UTC
    build-site-artifact.py OUT --latest    for a dry run before any tag: the newest changelog section, dated by HEAD's commit

It prints version=... and date=... lines, and appends them to $GITHUB_OUTPUT when that is set. It uses yq to read YAML.
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SITE_SCHEMAS = "https://intentional.foo/schemas/"
# A SemVer version without build metadata, as the site's workflow accepts.
VERSION = re.compile(r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$")
# intentional.foo serves 0.2/config as the union of the definitions released versions wrote under that address, so the site owns that file and a release must not replace it.
SITE_OWNED = {"0.2/config"}


def git(*args: str) -> str:
    return subprocess.run(["git", "-C", str(ROOT), *args], check=True, capture_output=True, text=True, env={**os.environ, "TZ": "UTC"}).stdout.strip()


def changelog_section(changelog: str, version: str) -> str:
    """The body of the `## version` section, without its heading."""
    lines = changelog.splitlines()
    try:
        start = lines.index(f"## {version}") + 1
    except ValueError:
        raise SystemExit(f"CHANGELOG.md has no ## {version} section") from None
    end = next((i for i in range(start, len(lines)) if lines[i].startswith("## ")), len(lines))
    body = "\n".join(lines[start:end]).strip()
    if not body:
        raise SystemExit(f"CHANGELOG.md's ## {version} section is empty")
    return body + "\n"


def schemas(out: Path) -> list[str]:
    placed = []
    for source in sorted((ROOT / "docs" / "specifications").glob("*.schema.yml")):
        document = json.loads(subprocess.run(["yq", "-o=json", ".", str(source)], check=True, capture_output=True, text=True).stdout)
        schema_id = document.get("$id", "")
        if not schema_id.startswith(SITE_SCHEMAS):
            raise SystemExit(f"{source.name}: $id {schema_id!r} is not under {SITE_SCHEMAS}")
        relative = schema_id[len(SITE_SCHEMAS):]
        if relative in SITE_OWNED:
            continue
        target = out / "schemas" / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        # The bytes intentional.foo serves: two-space JSON with a final newline. A published schema never changes, so these must match byte for byte.
        target.write_text(json.dumps(document, indent=2, ensure_ascii=False) + "\n", "utf-8")
        placed.append(relative)
    return placed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("out", type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--tag")
    mode.add_argument("--latest", action="store_true")
    args = parser.parse_args()

    changelog = (ROOT / "CHANGELOG.md").read_text("utf-8")
    if args.tag:
        version = args.tag
        if git("cat-file", "-t", f"refs/tags/{version}") != "tag":
            raise SystemExit(f"{version} is not an annotated tag")
        date = git("for-each-ref", "--format=%(taggerdate:format-local:%Y-%m-%d)", f"refs/tags/{version}")
    else:
        version = next((line[3:] for line in changelog.splitlines() if line.startswith("## ")), "")
        date = git("log", "-1", "--format=%cd", "--date=format-local:%Y-%m-%d", "HEAD")
    if not VERSION.match(version):
        raise SystemExit(f"{version!r} is not a SemVer version without build metadata")

    # Never clear a directory: OUT must be new or empty, so a wrong path cannot delete anything.
    if args.out.exists() and (not args.out.is_dir() or any(args.out.iterdir())):
        raise SystemExit(f"{args.out} exists and is not an empty directory; choose a new path")
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "release-notes.md").write_text(changelog_section(changelog, version), "utf-8")
    shutil.copyfile(ROOT / "CHANGELOG.md", args.out / "CHANGELOG.md")
    placed = schemas(args.out)

    outputs = f"version={version}\ndate={date}\n"
    print(outputs + "schemas=" + ",".join(placed))
    if os.environ.get("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as handle:
            handle.write(outputs)
    return 0


if __name__ == "__main__":
    sys.exit(main())
