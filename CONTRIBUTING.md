---
relationships:
  references:
    - semantic-versioning
    - pol-backward-compatibility
    - std-backward-compatibility
---

# Contributing to intentional-cli

## Reporting an issue

Use [GitHub Issues](https://github.com/wyrd-company/intentional-cli/issues) to report a bug in the CLI or its Action, or to propose a change. For a bug, include the `intentional --version` output, the command you ran, and what you expected to happen. Open an issue before changing the CLI's public release model, such as its configuration, Change Intent format, Release Model or tag records, so the change is agreed before it is built.

## Setting up

Use Rust 1.88 or later with Clippy and rustfmt, [Task](https://taskfile.dev/installation/), Node.js 22.23.4 or later, for the npm launcher's tests and wyrd.foo's manifest validator, which the docs check downloads at the commit the announcement workflow pins, and the tools `task check` runs: [actionlint](https://github.com/rhysd/actionlint), [ShellCheck](https://github.com/koalaman/shellcheck), [yq](https://github.com/mikefarah/yq), [uv](https://docs.astral.sh/uv/getting-started/installation/), which runs the rumdl and ryl versions pinned in `Taskfile.yml`, [ripgrep](https://github.com/BurntSushi/ripgrep) built with PCRE2, [gifsicle](https://www.lcdf.org/gifsicle/), Python 3 and Git. Regenerating the docs demo with `task docs:demo` also needs [VHS](https://github.com/charmbracelet/vhs).

```sh
git clone https://github.com/wyrd-company/intentional-cli.git
cd intentional-cli
task build
```

## Making a change

Create a branch from the branch your pull request will target and use [Conventional Commits](https://www.conventionalcommits.org/). In the pull request, describe the change, link the issue it serves and include the checks you ran. Keep the implementation, schemas, examples and documentation in agreement.

Every change an adopter can see needs a Change Intent under `.intentional/intents/`. Its bump states the highest Semantic Versioning (SemVer) impact across the complete change, not only the file being edited.

A change users can see, such as a new command, flag, configuration field or Action input, also needs a pull request to the user documentation in [wyrd-company/intentional.foo](https://github.com/wyrd-company/intentional.foo), under `docs/user/`. Product-level documents, such as the CLI concept, the jobs, the personas and the terms shared with Intentional Release, live in [wyrd-company/intentional](https://github.com/wyrd-company/intentional); change them there.

## Checking a change

Run `task check` before pushing; it is the local gate. Pull request CI runs `task docs:check`, `task lint`, the Rust and npm launcher tests and the release automation tests, and three checks that `task check` does not: the workspace tests on the minimum supported Rust version, `scripts/test-path-semantics.sh` on Windows and macOS with `INTENTIONAL_TEST_CASE_INSENSITIVE=1`, which asserts path behavior on case-insensitive filesystems, and `scripts/release/audit-homebrew-formula.sh`, which runs the rendered Homebrew formula through the `brew style`, `brew readall` and `brew audit` checks the tap runs on every push, for each release tag form, and checks the version Homebrew gives it on each platform; run it locally with `task release:homebrew-audit`, which needs [Homebrew](https://brew.sh/). Run `task --list` for the tasks it is made of, such as `task test`, `task lint` and `task docs:check`. To run one test, pass its name to Cargo:

```sh
task check
cargo test -p intentional-cli --test verify
```

`task self-check` runs `intentional check` and `status` here with the binary built from this checkout. `task docs:check` checks the README's demo, fails if user docs are added back under `docs/user/`, and checks that every relationship in a design document names a document, as [AGENTS.md](AGENTS.md) describes.

## Code review

Reviewers use [the semantic versioning design](docs/technical-designs/semantic-versioning.yml) to evaluate the command line, the Action's inputs and outputs, the published crate application programming interface (API), configuration, the Change Intent format, the Release Model, durable records, and verification behavior.

Classify required or incompatible config changes as major. Classify an optional capability as minor only when existing users must select it and omission preserves their behavior. Classify a correction within the existing contract as patch. Correct an understated Change Intent before acceptance.

Backward compatibility is a separate acceptance gate. Review against [the backward compatibility policy](docs/policies/pol-backward-compatibility.yml) and [standard](docs/standards/std-backward-compatibility.yml). A SemVer major identifies impact; it does not permit breaking the CLI's permanent compatibility promises.

## Public types in `intentional-core`

Close each new public struct or enum with `#[non_exhaustive]`, so that an added member is a minor change. A test enforces this and holds the list of types that are open on purpose; see [its README](crates/core/tests/closed_public_types/README.md).

## Published schemas

The Release Workspace, Release Plan, Tag Record, and Release Model schemas in `docs/specifications/` are part of the binary: `crates/core/build.rs` embeds them, and the links in `crates/core/schemas/` carry the same bytes into the packaged crate. Editing a schema changes what the CLI accepts and writes, so it follows the published schema stability rule in [the semantic versioning design](docs/technical-designs/semantic-versioning.yml).

## Releasing the CLI

This repository releases the CLI and its Action with the [standalone release chain][release-chain] from [wyrd-company/intentional-release](https://github.com/wyrd-company/intentional-release). A successful CI run on the default branch lets [the version workflow](.github/workflows/version.yml) apply pending Change Intents, update the workspace lockfile, and push the version commit and its annotated tags. It starts [the release workflow](.github/workflows/release.yml) at the version tag. Follow that run in GitHub Actions through builds, smoke tests, publication, and release hooks.

The chain builds the native archives once and stages them with the crates, npm launcher and platform tarballs, and Homebrew formula. When packing the npm platform packages, the build verifies each staged archive against `SHA256SUMS` before extracting its binary. It smoke tests the staged files before publishing: the npm smoke tests install the packed launcher and platform packages from a local registry, and an ordinary npm install fetches the matching platform binary via an optional dependency with no `postinstall` script or separate GitHub download. The Action smoke test uses the staged binary on `PATH`, and the chain updates the floating Action tag for stable CLI releases.

The CLI release also [verifies the published GitHub Release attestations](.github/workflows/verify-release-assets.yml).

Once the GitHub Release is published, the release hook `site` runs [the intentional.foo publisher](.github/workflows/publish-site.yml) at the version tag. It builds an artifact with the release's changelog section as its release notes, the whole `CHANGELOG.md`, and the JSON schemas in `docs/specifications/` at their `$id` paths, and calls intentional.foo's `publish-release.yml`, which opens a pull request on [wyrd-company/intentional.foo](https://github.com/wyrd-company/intentional.foo) to place them. Merging that pull request publishes them. The artifact leaves out `schemas/0.2/config`, which intentional.foo serves as the union of every definition released versions wrote under that address. A published schema never changes, so a changed schema needs a new `$id`. To check an artifact without opening a pull request, dispatch **Publish to intentional.foo** with `dry-run`, which is the default, or build it locally with `OUT=/tmp/site-artifact task release:site-artifact`, where `OUT` is a new or empty directory.

The release hook `wyrd-foo` runs [the wyrd.foo announcement](.github/workflows/publish-wyrd-foo.yml) at the same tag. It calls wyrd.foo's `publish-docs.yml` with `feature: false`, using the organization secrets `WYRD_TOOLS_DOCS_PUBLISHER_APP_ID` and `WYRD_TOOLS_DOCS_PUBLISHER_PRIVATE_KEY`. wyrd.foo reads [`docs/user/docs.yml`](docs/user/docs.yml), which lists intentional as an external product, with the tag's GitHub Release and `CHANGELOG.md`, and pushes the release and changelog to its `main`. On wyrd.foo, intentional keeps its catalog row and its `/tools/intentional` page, which links to intentional.foo and lists the releases, and its releases still reach `/releases`, `/releases.xml` and `/tools/intentional/releases`. Its docs and marketing pages are on intentional.foo; wyrd.foo's old `/docs/intentional/` addresses redirect there. Both hooks follow only the GitHub Release, so a failure in one does not hold up the other. To check the announcement without pushing, dispatch **Announce on wyrd.foo** with a version tag and `dry-run`, which is the default.

The release chain runs the CLI release this repository records in [`.github/actions/intentional/action.yml`](.github/actions/intentional/action.yml), as the commit of the CLI's Action with its release tag after it, like any adopter of the template: it runs a published release, not the workspace build. [Renovate](renovate.json) moves it within the template's compatibility line, through the preset the template writes in [`.github/intentional/renovate.json`](.github/intentional/renovate.json), and the chain checks the recorded release before it installs it. [The Intentional CLI](https://intentional.foo/docs/release/adopt/#the-intentional-cli) describes the checks and how to move the pin by hand. The release rehearsal runs on every pull request from a branch of this repository, Renovate's included, and installs the CLI through those checks, so a bad update fails before it merges. A fork's pull request is not rehearsed; the push that merges it is. A release that changes how tags are written is the exception: tag it with the workspace binary, as [Tag a release with the binary it releases](#tag-a-release-with-the-binary-it-releases) describes.

To continue a failed release, open its **Release** run in GitHub Actions and choose **Re-run failed jobs**. To give up on a release, dispatch [Abandon a release](.github/workflows/abandon.yml) with its version tag. See [Recover a release](https://intentional.foo/docs/release/recover-standalone/) for the recovery paths.

### Tag a release with the binary it releases

Sometimes the release being applied changes how tags are written, such as the tagger headers, so its tags must come from the binary built from the release commit, not from the published `intentional` that sealed the plan. Never create those tags with the installed older binary. Build the workspace binary and check the sealed plan with it; this runs `intentional tag --plan "$SEALED_PLAN" --dry-run` and changes nothing:

```console
SEALED_PLAN=/path/to/release-plan.json task self-release:verify
```

To create the annotated tags, run the guarded task. It makes the same build, version-agreement and sealed-plan checks, then runs `target/release/intentional tag --plan "$SEALED_PLAN"` without `--dry-run`:

```console
SEALED_PLAN=/path/to/release-plan.json CREATE_ACK=create-annotated-tag task self-release:tag
```

`CREATE_ACK` must be exactly `create-annotated-tag`. CI and routine checks run only `task self-release:verify` and `scripts/release/test-self-hosted-tag.sh`, never the create path.

### Setting up releases

A repository that releases the CLI this way needs the following, in addition to the setup the [release chain template][release-chain] describes.

1. Immutable releases enabled in the repository settings, so the workflow can verify the published archives.
2. The repository and its `release.yml` workflow registered as a trusted publisher on npmjs.com for `@wyrd-company/intentional`, `@wyrd-company/intentional-linux-x64`, `@wyrd-company/intentional-linux-arm64`, `@wyrd-company/intentional-darwin-arm64`, and `@wyrd-company/intentional-win32-x64` (each new npm package needs a one-time first-publish bootstrap before npmjs.com lets you configure Trusted Publishing) and on crates.io for `intentional-core` and `intentional-cli`. The called publish workflows exchange their GitHub identity for short-lived registry credentials. The crates.io workflow uses `rust-lang/crates-io-auth-action` for that exchange.
3. An SSH key with write access to the Homebrew tap the plan names (`wyrd-company/homebrew-tools`), stored as the organization secret `FORMULAE_PUBLISH_KEY` and shared with the repository. The Homebrew publish workflow pushes the formula with it, and every product that publishes to the tap can share the one organization secret.
4. The Client ID and a private key of the GitHub App installed on `wyrd-company/intentional.foo`, stored as the Actions secrets `INTENTIONAL_FOO_APP_CLIENT_ID` and `INTENTIONAL_FOO_APP_PRIVATE_KEY`, or as organization secrets of those names shared with the repository. The site hook passes them to the publisher. [The App's permissions](https://github.com/wyrd-company/intentional.foo/blob/db228939b0b2caa05f1dc727a86bd3c51f1e6d4b/docs/developer/publish-release.md#the-github-app)
5. The wyrd.foo publisher App's credentials, stored as the organization secrets `WYRD_TOOLS_DOCS_PUBLISHER_APP_ID` and `WYRD_TOOLS_DOCS_PUBLISHER_PRIVATE_KEY`, shared with the repository. The `wyrd-foo` hook passes them to wyrd.foo's `publish-docs.yml`, which uses them to push the announcement to wyrd.foo. The App must be installed on `wyrd-company/wyrd.foo` with **Contents** write access, and wyrd.foo's entry for the `intentional` product must name the publishing repository as its owner, because the publisher refuses updates from any other repository.

The [release chain plan](.github/intentional/plan.json) and the generated workflows come from the answers in `.toha.json`, which pins the template to a commit. To move to a newer template, name the new ref explicitly when you update or re-answer the [Toha template][release-chain], then commit the rendered files.

[release-chain]: https://github.com/wyrd-company/intentional-release#adopting-the-release-chain-template
