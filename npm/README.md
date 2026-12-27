---
relationships:
  implements: intent-driven-polyglot-release
---

# @wyrd-company/intentional

This package installs the native `intentional` executable through platform-specific optional dependencies built from the matching [`wyrd-company/intentional-cli`](https://github.com/wyrd-company/intentional-cli/releases) release.

```console
npm install --global @wyrd-company/intentional
intentional --version
```

Run it without a global installation:

```console
npx --yes @wyrd-company/intentional --version
```

The package has no `postinstall` script, so it installs cleanly with `npm`, `npx`, and `pnpm` without running lifecycle scripts or making a separate GitHub download at install time.

Supported platforms are Linux x64 and arm64 (glibc), macOS arm64, and Windows x64. Install the `intentional-cli` crate with Cargo or build from source on other platforms.

Licensed under Apache-2.0.
