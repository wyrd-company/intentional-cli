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

Run `task check` before pushing; it is the local gate. Pull request CI runs `task docs:check`, `task lint`, the Rust and npm launcher tests and the release automation tests, and two checks that `task check` does not: the workspace tests on the minimum supported Rust version, and `scripts/test-path-semantics.sh` on Windows and macOS with `INTENTIONAL_TEST_CASE_INSENSITIVE=1`, which asserts path behavior on case-insensitive filesystems. Run `task --list` for the tasks it is made of, such as `task test`, `task lint` and `task docs:check`. To run one test, pass its name to Cargo:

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

This repository releases the CLI and its Action with the [Tracked release chain][release-chain] from [wyrd-company/intentional-release](https://github.com/wyrd-company/intentional-release), which documents the chain and the Intentional Release service. A successful CI run on the default branch lets [the version workflow](.github/workflows/version.yml) apply pending Change Intents, update the workspace lockfile, and push the version commit and its annotated tags. Follow the Intentional Release check on the tagged commit to see which steps are running or waiting.

The chain builds the native archives once and stages them with the crates, npm tarball, and Homebrew formula. It smoke tests the staged files before publishing. The npm smoke tests set `INTENTIONAL_RELEASE_FILES` so the packed launcher installs from the staged archives. An ordinary npm install downloads the matching version from GitHub Releases. The Action smoke test uses the staged binary on `PATH`, and the chain updates the floating Action tag for stable CLI releases.

The CLI release also [verifies the published GitHub Release attestations](.github/workflows/verify-release-assets.yml).

Once the GitHub Release is published, the release hook `site` runs [the intentional.foo publisher](.github/workflows/publish-site.yml) at the version tag. It builds an artifact with the release's changelog section as its release notes, the whole `CHANGELOG.md`, and the JSON schemas in `docs/specifications/` at their `$id` paths, and calls intentional.foo's `publish-release.yml`, which opens a pull request on [wyrd-company/intentional.foo](https://github.com/wyrd-company/intentional.foo) to place them. Merging that pull request publishes them. The artifact leaves out `schemas/0.2/config`, which intentional.foo serves as the union of every definition released versions wrote under that address. A published schema never changes, so a changed schema needs a new `$id`. To check an artifact without opening a pull request, dispatch **Publish to intentional.foo** with `dry-run`, which is the default, or build it locally with `OUT=/tmp/site-artifact task release:site-artifact`, where `OUT` is a new or empty directory.

The release hook `wyrd-foo` runs [the wyrd.foo announcement](.github/workflows/publish-wyrd-foo.yml) at the same tag. It calls wyrd.foo's `publish-docs.yml` with `feature: false`, using the organization secrets `WYRD_TOOLS_DOCS_PUBLISHER_APP_ID` and `WYRD_TOOLS_DOCS_PUBLISHER_PRIVATE_KEY`. wyrd.foo reads [`docs/user/docs.yml`](docs/user/docs.yml), which lists intentional as an external product, with the tag's GitHub Release and `CHANGELOG.md`, and pushes the release and changelog to its `main`. On wyrd.foo, intentional keeps its catalog row and its `/tools/intentional` page, which links to intentional.foo and lists the releases, and its releases still reach `/releases`, `/releases.xml` and `/tools/intentional/releases`. Its docs and marketing pages are on intentional.foo; wyrd.foo's old `/docs/intentional/` addresses redirect there. Both hooks follow only the GitHub Release, so a failure in one does not hold up the other. To check the announcement without pushing, dispatch **Announce on wyrd.foo** with a version tag and `dry-run`, which is the default.

To continue a failed Tracked release step, use **Retry** on the Intentional Release check. That's the only way to authorize another attempt. If you rerun the step directly in GitHub Actions or dispatch its workflow by hand, dispatch verification stops the job before it does release work and marks the job as failed. A release hook is the exception: if a hook fails after its verification succeeded, **Re-run failed jobs** reuses that verification, skips the hook job, and the run ends green. The hook did no work on that re-run, so a green re-run is not a sign the hook finished. Use **Abandon** on the check if the release should stop.

After a stable CLI release's publication targets are serving the release, [the template pin hook](.github/workflows/run-template-pin.yml) opens a pull request against the default branch of `wyrd-company/intentional-release`. It pins the version tag, that tag's commit, and the SHA-256 digests of both Linux archives after verifying them against the published GitHub Release. The hook skips prereleases. When `data.intentional.bootstrap_repository` is still present, the hook opens a draft with instructions to remove the field before merging. Apply that edit after the final retry, since Retry rebuilds the automation branch from the current default branch. Because of the most-recent-push rule below, once you push that edit someone other than you must approve the pull request before it can merge.

A failed pin hook leaves the Intentional release incomplete after publication. Later CLI releases can wait behind it. Use **Retry** on the Intentional Release check after fixing the cause, or **Abandon** to stop tracking the incomplete release. A newer CLI release can also supersede it.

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

### Before the first release from this repository

1. In `wyrd-company/intentional`, use **Abandon** on the Intentional Release check for the draft `0.6.2` release. Stop the old release chain there. Do not archive or freeze that repository: it stays live as the product documents repository, and its releases up to `0.6.1` and their tags stay published so existing downloads and the npm installer keep working. Finish these steps before the first cut here so only this repository publishes `0.6.2`. Once the old chain is stopped, switch the crates.io and npm trusted publishers to the new repository, and retire the old chain's Homebrew deploy key. [Code changes carried over from the old repository](https://github.com/wyrd-company/intentional-cli/pull/17)
2. In `wyrd-company/intentional-cli`, store the Client ID and a private key of the GitHub App installed on `wyrd-company/intentional.foo` as the Actions secrets `INTENTIONAL_FOO_APP_CLIENT_ID` and `INTENTIONAL_FOO_APP_PRIVATE_KEY`, or share organization secrets of those names with this repository. The site hook passes them to the publisher. [The App's permissions](https://github.com/wyrd-company/intentional.foo/blob/ac2f6013db887446a89d9491780fd0d39396c85e/docs/developer/publish-release.md#the-github-app)
3. Merge the intentional.foo pull requests that add its `publish-release.yml` workflow: [wyrd-company/intentional.foo#17](https://github.com/wyrd-company/intentional.foo/pull/17) and the stack below it. Then, in a pull request here, move the pin on `publish-release.yml` in [the intentional.foo publisher](.github/workflows/publish-site.yml), and the App permissions link in step 2, from `ac2f601` to the merged commit on intentional.foo's `main`. Until then, the site hook calls the unmerged workflow, which places files on an intentional.foo `main` that lacks the site's schema routing, so the GitHub Release publishes but the site publish fails.
4. Merge [wyrd-company/wyrd.foo#118](https://github.com/wyrd-company/wyrd.foo/pull/118) and wait for the minor release that follows it, expected `v2.6.0`, which moves `v2` so it accepts an external product. Then, in a pull request here, move the pin on wyrd.foo's `publish-docs.yml` in [the wyrd.foo announcement](.github/workflows/publish-wyrd-foo.yml) from #118's head, `d536717`, to that release's commit.
5. When step 1 has stopped the old release chain and intentional.foo is live, so that wyrd.foo's `pnpm check:external intentional` passes, merge [wyrd-company/wyrd.foo#119](https://github.com/wyrd-company/wyrd.foo/pull/119). It makes `wyrd-company/intentional-cli` the owner of the `intentional` key on wyrd.foo. Until it merges, wyrd.foo refuses this repository's announcement with `key intentional is owned by wyrd-company/intentional; wyrd-company/intentional-cli cannot publish it`, so make no release from here before then.
6. Enable immutable releases in `wyrd-company/intentional-cli` so the workflow can verify the published archives. Install a GitHub App on `wyrd-company/intentional-release` with **Contents** and **Pull requests** read and write access. On that repository's `main`, require pull requests, at least one approving review, and **Require approval of the most recent reviewable push**. Keep the App off the bypass list. GitHub requires someone other than the most recent pusher to approve that push before the PR can merge under these rules. [GitHub branch rules](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets#require-a-pull-request-before-merging)
7. In `wyrd-company/intentional-cli`, create the Actions environment `release-template-pin`. In **Deployment branches and tags**, choose **Selected branches and tags** and add only a **Tag** rule for version tags, such as `[0-9]*.[0-9]*.[0-9]*` for the CLI's unprefixed version tags. Add the operator under **Required reviewers**. Set the environment variable `RELEASE_TEMPLATE_PIN_APP_CLIENT_ID` and store the App's private key as the environment secret `RELEASE_TEMPLATE_PIN_APP_PRIVATE_KEY`. Anyone with write access can create a matching tag and start the hook. The environment job waits for the operator to approve before it can read the key, unless an administrator bypasses the environment protection rules. [GitHub environment protection rules](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments#deployment-protection-rules)
8. In `wyrd-company/intentional-cli`, enable **Restrict updates**, **Restrict deletions**, and **Block force pushes** in an active tag ruleset covering every tag the environment admits. These rules prevent writers without bypass permissions from moving or deleting existing matching tags. [GitHub tag rules](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets#restrict-updates)

The [release chain plan](.github/intentional/plan.json) and the generated workflows come from the answers in `.toha.json`, which pins the template to a commit. To move to a newer template, name the new ref explicitly when you update or re-answer the [Toha template][release-chain], then commit the rendered files.

[release-chain]: https://github.com/wyrd-company/intentional-release#adopting-the-release-chain-template
