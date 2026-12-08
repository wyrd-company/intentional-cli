#!/usr/bin/env python3
"""Update the four Intentional pin values without reformatting the template."""

import argparse
import hashlib
import re
from pathlib import Path


def mapping(text, key, indent):
    """Find a block mapping in the template's two-space YAML layout."""
    prefix = " " * indent
    pattern = rf"^{prefix}{key}:[ \t]*\n(?P<body>(?:{prefix} +[^\n]*\n|\n)*)"
    matches = list(re.finditer(pattern, text, re.MULTILINE))
    if len(matches) != 1:
        raise ValueError(f"Expected one {key} mapping in template.yml")
    return matches[0].span("body")


def replace_values(text, indent, values):
    prefix = " " * indent
    scalar = r"""(?:"[^"\n]*"|'[^'\n]*'|[^"'#\s]+)"""
    for key, value in values.items():
        # Keep the pin value's spacing and any comment on the line.
        pattern = rf"^({prefix}{key}:[ \t]+)({scalar})(?=[ \t]*(?:#.*)?$)"

        def replacement(match):
            if match[2] in (value, f'"{value}"', f"'{value}'"):
                return match[0]
            return f'{match[1]}"{value}"'

        text, count = re.subn(pattern, replacement, text, flags=re.MULTILINE)
        if count != 1:
            raise ValueError(f"Expected one {key} value in the Intentional pin")
    return text


def update_pin(text, version, action_commit, archives):
    data_start, data_end = mapping(text, "data", 0)
    data = text[data_start:data_end]
    pin_start, pin_end = mapping(data, "intentional", 2)
    pin = data[pin_start:pin_end]
    if not re.search(r'^    repository: ["\']?wyrd-company/intentional-cli["\']?[ \t]*(?:#.*)?$', pin, re.MULTILINE):
        raise ValueError("The template pin must install wyrd-company/intentional-cli")

    digest_start, digest_end = mapping(pin, "sha256", 4)
    digests = {}
    for arch in ("linux-x86_64", "linux-arm64"):
        with (archives / f"intentional-{arch}.tar.gz").open("rb") as archive:
            digests[arch] = hashlib.file_digest(archive, "sha256").hexdigest()
    digest_block = replace_values(pin[digest_start:digest_end], 6, digests)
    pin = pin[:digest_start] + digest_block + pin[digest_end:]
    pin = replace_values(pin, 4, {"version": version, "action_sha": action_commit})
    data = data[:pin_start] + pin + data[pin_end:]
    bootstrap = re.search(r"^    bootstrap_repository[ \t]*:", pin, re.MULTILINE) is not None
    return text[:data_start] + data + text[data_end:], bootstrap


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("template", type=Path)
    parser.add_argument("version")
    parser.add_argument("action_commit")
    parser.add_argument("archives", type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:\+[0-9A-Za-z.-]+)?", args.version):
        parser.error("expected a stable Intentional version tag")
    if not re.fullmatch(r"[0-9a-f]{40}", args.action_commit):
        parser.error("expected a full Action commit SHA")

    try:
        text = args.template.read_text()
        updated, bootstrap = update_pin(text, args.version, args.action_commit, args.archives)
        if text != updated:
            args.template.write_text(updated)
        print("true" if bootstrap else "false")
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
