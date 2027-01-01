---
relationships:
  references:
    - semantic-versioning
    - compatibility-and-migration
    - std-backward-compatibility
---

# intentional-cli

The `intentional` command line tool and its GitHub Action. `intentional` is an intent-driven polyglot release and versioning CLI, written in Rust: Change Intents say what changes, annotated Git tags record what was released, and manifests are format-preserving projections of that state. The Action in `action.yml` installs the CLI in a workflow and runs one of its commands.

## Glossary

Terms the CLI and Intentional Release share are defined in the product repository, [wyrd-company/intentional](https://github.com/wyrd-company/intentional):

- [Release](https://github.com/wyrd-company/intentional/blob/main/terms/release.yml): a set of release units of a repository released together, each at its own new version, identified by the repository and the release's version tag.
- [Release unit](https://github.com/wyrd-company/intentional/blob/main/terms/release-unit.yml): one thing a repository versions and releases together, with one version, changelog and primary tag.
- [Change intent](https://github.com/wyrd-company/intentional/blob/main/terms/change-intent.yml): a file, one for each change, naming the release units it affects, its significance and its changelog text.
- [Release model](https://github.com/wyrd-company/intentional/blob/main/terms/release-model.yml): the committed description of a repository's release units that release processes read.
- [Tag record](https://github.com/wyrd-company/intentional/blob/main/terms/tag-record.yml): the message of an annotated tag Intentional creates, which makes a release verifiable from Git alone.

Terms only the CLI uses are defined by its specifications:

- [Release workspace](docs/specifications/release-workspace.yml): the release configuration in `.intentional/config.yml`, which owns the release units and their projections.
- [Release plan](docs/specifications/release-plan.yml): the canonical, digest-sealed description of the next release that `intentional plan` emits and `apply` and `tag` consume.
- [Initialization plan](docs/specifications/initialization-plan.yml): the reviewed candidates and resolutions `intentional init` reconciles into a release workspace.

## Orient

```tree
.
├── crates/
│   ├── core/                     # intentional-core: the release domain, ecosystem adapters and the embedded schemas
│   └── cli/                      # intentional-cli: the `intentional` binary; skills/intentional/SKILL.md is the guide `intentional skill` prints
├── action.yml                    # The GitHub Action
├── npm/                          # The @wyrd-company/intentional launcher that resolves its platform-specific optional dependency
├── docs/
│   ├── domain-models/            # The CLI's domain model
│   ├── specifications/           # Public formats and the command line; the *.schema.yml files are built into the binary
│   ├── technical-designs/        # How the CLI is built, and how its version follows its public surfaces
│   ├── decisions/                # Decision records
│   ├── policies/ and standards/  # Backward compatibility
│   ├── assets/                   # The demo the README shows, recorded by docs/demo.tape
│   └── user/                     # Only the wyrd.foo manifest, docs.yml, and the logos it lists, which the README also shows
├── scripts/release/              # The checks and helpers this repository's release chain runs
├── .intentional/                 # This repository's own release configuration, intents and Release Model
└── .github/intentional/plan.json # The release chain plan, rendered from the template pinned in .toha.json
```

- Checks: `task check` is the local gate; run it before handoff. CI also runs the path tests on case-insensitive Windows and macOS filesystems. [CONTRIBUTING.md](CONTRIBUTING.md) has setup, review and releasing.
- Run `task self-check` to check this repository with the binary built from this checkout. The ambient `intentional` on `PATH` is a released version and does not know unreleased configuration.
- Product-level documents live in [wyrd-company/intentional](https://github.com/wyrd-company/intentional): the CLI concept, the jobs, the personas and the shared terms. Change them there, not here.
- A relationship slug names a design document in `docs/`. A relationship to a document in another repository carries that document's URL as a line comment, as the product repository does; `task docs:check` fails on any other slug. The CLI concept is the one such target today:

  ```yaml
  realizes: intentional-cli  # https://github.com/wyrd-company/intentional/blob/main/concepts/intentional-cli.yml
  ```

  Write relationship lists in block style, one item per line, with the URL comment on the item's line; the check rejects flow-style lists such as `[a, b]`.

- `release-model` names both [a technical design](docs/technical-designs/release-model.yml) and [a specification](docs/specifications/release-model.yml). Relationships to it here mean the technical design. The product term of the same name is never a bare-slug target.
- The release system, the Intentional Release service and the release chain template, lives in [wyrd-company/intentional-release](https://github.com/wyrd-company/intentional-release).
- `docs/user/` holds only `docs.yml` and images under `docs/user/assets/`, because wyrd.foo's publisher reads its manifest from that path alone. It announces intentional on wyrd.foo as an external product: releases and changelog, linking out to intentional.foo. Never add a page there. `task docs:check` fails on any other file or symbolic link, and runs wyrd.foo's own validator on the manifest at the commit `publish-wyrd-foo.yml` pins, so move that pin and the manifest together.
- A change users can see needs a matching pull request in [wyrd-company/intentional.foo](https://github.com/wyrd-company/intentional.foo), under `docs/user/`, which holds all user documentation; when adding or changing user-visible capabilities, also check whether the marketing pages (`src/pages/index.astro`, `src/lib/home-content.ts`, `src/components/site/data.ts`, `src/lib/product-markdown.ts`, `src/lib/site.ts`, and the embedded terminal demo recording at `public/brand/demo.webm`, `public/brand/demo.mp4`, and `public/brand/demo-poster.webp`) need updates.
- Every change an adopter can see needs a Change Intent under `.intentional/intents/`.
- Each CLI release opens a pull request on intentional.foo with its release notes, changelog and the schemas in `docs/specifications/` (the `site` release hook, `publish-site.yml`). intentional.foo never replaces a published schema, so a schema change needs a new `$id`.
- `docs/` is the source of truth for behavior not yet implemented. Write design and specification documents as present-tense statements of what the CLI is.
- Do not hand-edit `.intentional/release-model.json`, Release Plans, `CHANGELOG.md` or `Cargo.lock`. Change their source or run the command that owns them.

## Code review

Review every change against [the semantic versioning design](docs/technical-designs/semantic-versioning.yml). List the public surfaces it touches before accepting its Change Intent: the command line, the Action's inputs and outputs, the published crate API, configuration, Change Intents, the Release Model, durable records, and verification behavior. The Change Intent records the highest Semantic Versioning impact among them.

Apply [the backward compatibility policy](docs/policies/pol-backward-compatibility.yml) and [standard](docs/standards/std-backward-compatibility.yml) as a separate gate. A correct major classification does not waive permanent record verification, migration, schema retention, or binary retention promises.
