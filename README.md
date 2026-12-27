---
relationships:
  implements: intent-driven-polyglot-release
---

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/user/assets/logo-dark.svg">
    <img src="docs/user/assets/logo.svg" alt="intentional logo" width="160">
  </picture>
</p>

# intentional

`intentional` is an intent-driven polyglot release and versioning CLI. Pending intent files determine what changes, annotated Git tags record what was released, and manifests are format-preserving projections of that state.

The tool supports npm, Cargo, Pub, PEP 621 Python projects, MSBuild projects, Go modules, Dev Container Features and Templates, and arbitrary JSON, TOML, and YAML version fields. It writes release state in the working tree and creates annotated tags.

![intentional writing the Release Model, recording a Change Intent and previewing the next release](docs/assets/demo.gif)

## Install

With Homebrew:

```console
brew tap wyrd-company/tools
brew install intentional
```

With Cargo:

```console
cargo install intentional-cli --locked
```

With npm:

```console
npm install --global @wyrd-company/intentional
```

Or run the scoped package without a global installation:

```console
npx --yes @wyrd-company/intentional --version
```

The release build verifies the archives from the matching immutable, attested [GitHub Release](https://github.com/wyrd-company/intentional-cli/releases) against `SHA256SUMS` and packs them into platform-specific npm packages. Your package manager installs the matching binary via an optional dependency with no `postinstall` script and no separate GitHub download. It supports Linux x64 and arm64 (glibc), macOS arm64, and Windows x64. GitHub Releases also publish those archives and `SHA256SUMS` for direct installation. Other platforms can build from source with `cargo install --path crates/cli --locked`.

In a GitHub Actions workflow, check out the repository with its tags, then run the Action. It installs `intentional` on Linux x64 and arm64 runners and runs one of its commands, `check` by default, in a repository `intentional init` has set up:

```yaml
- uses: actions/checkout@v7
  with:
    fetch-depth: 0
- uses: wyrd-company/intentional@0.6.1
  with:
    command: check
```

Releases up to `0.6.1` are [tagged in wyrd-company/intentional](https://github.com/wyrd-company/intentional/tags), as above. For a later release, use `wyrd-company/intentional-cli@<release-tag>` with a tag from [this repository's releases](https://github.com/wyrd-company/intentional-cli/releases).

The minimum supported Rust version is 1.88. The library crate is `intentional-core`; the binary package is `intentional-cli` and installs the `intentional` executable.

## Get started

Run `intentional init` in a Git repository. Resolve the generated candidates, rerun initialization, and verify current-version authority. Then declare changes with intents, apply a release plan, commit, and tag.

- [Get started](https://intentional.foo/docs/cli/get-started/): install `intentional`, declare a first change, and release it.
- [Initialization](https://intentional.foo/docs/cli/initialization/): candidate resolution examples, already released repositories, Go baselines, and Changesets adoption.
- [Usage](https://intentional.foo/docs/cli/usage/): intents, graduation to 1.0.0, release plans, tags, build versions, and prerelease channels.
- [Configuration](https://intentional.foo/docs/cli/config/): release units, projections, tag templates, version interpretation, the `contract-1` upgrade, dependency propagation, and release groups.
- [Installation](https://intentional.foo/docs/cli/install/) and [platforms](https://intentional.foo/docs/cli/platforms/): every way to install, binary verification, and Linux GNU compatibility.
- [Release automation](https://intentional.foo/docs/cli/release-automation/): the GitHub Action's commands, inputs, and outputs.
- [Overview](https://intentional.foo/docs/cli/overview/): the release model and supported ecosystems.

Print the complete agent workflow guide embedded in your installed version:

```console
intentional skill
```

The output is a valid `SKILL.md` that can be installed in an agent's skill directory.
