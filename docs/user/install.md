---
title: Installation
order: 2
install: true
product: intentional
relationships:
  implements: intent-driven-polyglot-release
---

Intentional ships as a native executable named `intentional`. Homebrew and the
public npm launcher install matching GitHub Release binaries. Cargo builds the
native executable from the published Rust crates.

## Crate layout

The project is a Cargo workspace with two crates:

| Crate | Role |
| --- | --- |
| `intentional-core` | Library with the release and versioning logic. |
| `intentional-cli` | Binary package; installs the `intentional` executable. |

Install `intentional-cli`, not `intentional-core`, to get the command-line tool.

## Homebrew

```console
brew install wyrd-company/tools/intentional
```

## Cargo

```console
cargo install intentional-cli --locked
```

`--locked` builds against the crate's published lockfile. The minimum supported
Rust version is 1.88.

Cargo builds on DragonFly BSD also require a C compiler for `walkdir`.

## npm and npx

Install the public scoped launcher globally:

```console
npm install --global @wyrd-company/intentional
intentional --version
```

Or run it without a global installation:

```console
npx --yes @wyrd-company/intentional --version
```

The npm package does not contain a second implementation. During installation
it selects the matching archive from an immutable, attested Intentional GitHub
Release, downloads it, and verifies its SHA-256 checksum against the release
checksum evidence before installing the native executable. The launcher then
forwards arguments, standard streams, signals where the platform supports
them, and the native process exit status.

The npm launcher supports these released platform and architecture pairs:

| Operating system | Architecture |
| --- | --- |
| Linux | x64, arm64 |
| macOS | arm64 |
| Windows | x64 |

Use Cargo or a source build on other platforms.

## Linux GNU compatibility

The `intentional-linux-x86_64.tar.gz` and `intentional-linux-arm64.tar.gz`
archives are dynamically linked GNU/Linux position-independent executables.
Intentional builds both through pinned cross-rs 0.2.5 images whose annotated
tag object `f8151ae777290430cf2108efacf3976d9528500b` resolves to source commit
`88f49ff79e777bef6d3564531636ee4d3cc2f8d2`. Both image configs label
`org.opencontainers.image.revision=88f49ff79e777bef6d3564531636ee4d3cc2f8d2`,
version `v0.2.5`, and the cross repository source. The Dockerfiles are
`docker/Dockerfile.x86_64-unknown-linux-gnu` and
`docker/Dockerfile.aarch64-unknown-linux-gnu` at that commit.

The build containers use Ubuntu 16.04, which is end-of-life. Both registry
images are amd64-hosted cross-compilation containers; the aarch64 image
produces ARM64 targets and is not a native ARM64 build container. Their GNU
sysroots ship glibc 2.23. Release automation measures each binary and verifies
that its maximum required glibc symbol version is `GLIBC_2.18` or lower before
packaging. That symbol ceiling is the binary requirement; supported runtimes
must provide glibc at least at that version.

Supported GNU/Linux environments:

| Environment | Execution model |
| --- | --- |
| Ubuntu 22.04 LTS | native or containerized |
| Ubuntu 24.04 LTS | native or containerized |

Alpine Linux and other musl-only distributions are outside this GNU contract.
Use a supported Ubuntu release or build from source when the published GNU
archives do not match your environment.

Baseline refresh is deliberate and occurs when a Rust or compiler bump, image
deletion or registry unavailability, measured GLIBC symbol-ceiling drift, or
security or toolchain concerns require it. A replacement image must retain the
same-or-older compatibility sysroot and pass the full linux-gnu evidence
matrix; moving to the next cross tag alone is not sufficient without that proof.
The frozen end-of-life build base carries toolchain-provenance and no-rebuild
risk that each refresh must address explicitly.

## GitHub Release binaries

Each published GitHub Release is immutable and contains the native archives
listed above plus `SHA256SUMS`. GitHub's signed release attestation is the
independent identity authority for the tag and every archive digest.
`SHA256SUMS` provides portable verification inside that immutable record.

Find current releases in [intentional-cli releases].

For releases through `0.6.1`, use the [original repository's releases].

Download both from the same bare-SemVer release, verify the attestation and
archive before extraction, and place the `intentional` executable on your
`PATH`. The archive names are:

- `intentional-linux-x86_64.tar.gz`
- `intentional-linux-arm64.tar.gz`
- `intentional-macos-arm64.tar.gz`
- `intentional-windows-x86_64.zip`

Use this path when a package manager is unavailable or when an installation
harness needs the native release artifact directly.

Use GitHub CLI 2.96 or later. Replace `<release-tag>` with the release tag.

```bash
release='<release-tag>'
asset=intentional-linux-x86_64.tar.gz
gh release verify "$release" --repo wyrd-company/intentional-cli
gh release download "$release" \
  --repo wyrd-company/intentional-cli \
  --pattern "$asset" \
  --pattern SHA256SUMS
gh release verify-asset "$release" "$asset" \
  --repo wyrd-company/intentional-cli
sha256sum --check --ignore-missing SHA256SUMS
```

`gh release verify` prints the stable per-asset digests from GitHub's signed
attestation. `gh release verify-asset` binds the downloaded bytes to that
specific release rather than trusting a checksum file as an independent
authority. The npm launcher does not query GitHub's attestation API; its
checksum trust derives from the immutable release that binds the archive and
`SHA256SUMS`. The fresh-runner commands above additionally expose and verify
GitHub's independently signed proof.

## GitHub Actions

Use a tag from [intentional-cli releases]. Omit the `v` prefix.

For a version published before the move, keep the original Action reference.

```yaml
- uses: wyrd-company/intentional-cli@<release-tag>
  with:
    command: check
```

| `intentional-version` | Binary version |
| --- | --- |
| Omitted | The Intentional version of the Action ref you use. |
| A release tag without a `v` prefix | The specified release in `wyrd-company/intentional-cli`. |
| `latest` | The latest GitHub Release. The Action always downloads it. |

`archive-sha256` is optional. Use 64 hexadecimal characters in either case.

| Runner | Archive to get the selected version's SHA-256 digest from |
| --- | --- |
| Linux x64 | `intentional-linux-x86_64.tar.gz` |
| Linux arm64 | `intentional-linux-arm64.tar.gz` |

- With a digest, the Action always downloads the archive and checks it.
- A mismatch stops the Action before installation or command execution.
- Up to 5 retries can start within 2 minutes of the first download attempt.
- Each download attempt stops after 5 minutes.
- Without a digest, the default or pin reuses an exact version match on `PATH`.
- Downloads without a digest are checked against the release's `SHA256SUMS`.

To pin the archive, pass the digest for the runner's architecture:

```yaml
- uses: wyrd-company/intentional-cli@<release-tag>
  with:
    command: check
    archive-sha256: ${{ runner.arch == 'ARM64' && '<arm64>' || '<x64>' }}
```

Use the digest with a fixed version: the default or a pin.

With `latest`, the Action fails once a newer release ships.

The Action runs on Linux x64 and arm64. Omitting `command` runs `check`.

The Action does not publish packages or orchestrate the rest of your release.

### Install without running a command

Set `command` to `none` to install Intentional on `PATH` for later steps.

An explicit empty `command` is an error.

Install-only mode leaves `plan` and `changed` empty.

It reads `intentional-version` and `archive-sha256` during installation.

It ignores command options and `working-directory`.

```yaml
- uses: wyrd-company/intentional-cli@<release-tag>
  with:
    command: none
- run: intentional --version
```

## From source

Clone the [CLI repository] and build with Task or Cargo from the checkout.

```console
git clone https://github.com/wyrd-company/intentional-cli.git
cd intentional-cli
task build
cargo run --bin intentional -- --help
```

To install the binary from a local checkout:

```console
cargo install --path crates/cli --locked
```

## Verify

```console
intentional --version
```

The command prints the installed version and confirms that `intentional` is on
your `PATH`.

[CLI repository]: https://github.com/wyrd-company/intentional-cli
[intentional-cli releases]: https://github.com/wyrd-company/intentional-cli/releases
[original repository's releases]: https://github.com/wyrd-company/intentional/releases
