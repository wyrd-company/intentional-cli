#!/usr/bin/env node
// ---
// relationships:
//   implements: intent-driven-polyglot-release
// ---

import { execFileSync } from "node:child_process";
import { createHash, timingSafeEqual } from "node:crypto";
import {
  chmodSync,
  copyFileSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { devNull, tmpdir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const MAX_EXECUTABLE_BYTES = 128 * 1024 * 1024;

export const PLATFORM_TARGETS = Object.freeze([
  {
    packageName: "@wyrd-company/intentional-linux-x64",
    description: "Linux x64 binary for @wyrd-company/intentional.",
    os: ["linux"],
    cpu: ["x64"],
    libc: ["glibc"],
    archive: "intentional-linux-x86_64.tar.gz",
    member: "intentional-linux-x86_64/intentional",
    binary: "bin/intentional",
    executable: true,
  },
  {
    packageName: "@wyrd-company/intentional-linux-arm64",
    description: "Linux arm64 binary for @wyrd-company/intentional.",
    os: ["linux"],
    cpu: ["arm64"],
    libc: ["glibc"],
    archive: "intentional-linux-arm64.tar.gz",
    member: "intentional-linux-arm64/intentional",
    binary: "bin/intentional",
    executable: true,
  },
  {
    packageName: "@wyrd-company/intentional-darwin-arm64",
    description: "macOS arm64 binary for @wyrd-company/intentional.",
    os: ["darwin"],
    cpu: ["arm64"],
    archive: "intentional-macos-arm64.tar.gz",
    member: "intentional-macos-arm64/intentional",
    binary: "bin/intentional",
    executable: true,
  },
  {
    packageName: "@wyrd-company/intentional-win32-x64",
    description: "Windows x64 binary for @wyrd-company/intentional.",
    os: ["win32"],
    cpu: ["x64"],
    archive: "intentional-windows-x86_64.zip",
    member: "intentional-windows-x86_64/intentional.exe",
    binary: "bin/intentional.exe",
    executable: false,
  },
]);

export function parseChecksums(contents) {
  const checksums = new Map();
  for (const line of contents.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (!trimmed) continue;
    const match = /^([a-fA-F0-9]{64})\s+\*?(.+)$/.exec(trimmed);
    if (!match) {
      throw new Error(`invalid SHA256SUMS line: ${trimmed}`);
    }
    const [, digest, file] = match;
    if (checksums.has(file)) {
      throw new Error(`SHA256SUMS lists ${file} more than once`);
    }
    checksums.set(file, digest.toLowerCase());
  }
  return checksums;
}

function verifyArchiveChecksum(archivePath, expectedHex) {
  const actualHex = createHash("sha256")
    .update(readFileSync(archivePath))
    .digest("hex");
  const actual = Buffer.from(actualHex, "utf8");
  const expected = Buffer.from(expectedHex, "utf8");
  if (actual.length !== expected.length || !timingSafeEqual(actual, expected)) {
    throw new Error(`SHA-256 mismatch for ${basename(archivePath)}`);
  }
}

function extractArchiveMember(archivePath, member) {
  let contents;
  if (archivePath.endsWith(".tar.gz") || archivePath.endsWith(".tgz")) {
    contents = execFileSync("tar", ["-xOzf", archivePath, member], {
      maxBuffer: MAX_EXECUTABLE_BYTES,
    });
  } else if (archivePath.endsWith(".zip")) {
    contents = execFileSync(
      "python3",
      [
        "-c",
        "import sys, zipfile; z = zipfile.ZipFile(sys.argv[1]); sys.stdout.buffer.write(z.read(sys.argv[2]))",
        archivePath,
        member,
      ],
      { maxBuffer: MAX_EXECUTABLE_BYTES },
    );
  } else {
    throw new Error(`unsupported archive format: ${archivePath}`);
  }
  if (!Buffer.isBuffer(contents) || contents.length === 0) {
    throw new Error(`archive member ${member} in ${basename(archivePath)} is empty`);
  }
  return contents;
}

function npmPack(packageDir, outputDirectory) {
  const npm = process.platform === "win32" ? "npm.cmd" : "npm";
  execFileSync(
    npm,
    [
      "pack",
      "--pack-destination",
      outputDirectory,
      "--ignore-scripts",
      `--userconfig=${devNull}`,
    ],
    {
      cwd: packageDir,
      stdio: "inherit",
      shell: process.platform === "win32",
    },
  );
}

function tarballName(packageName, version) {
  return `${packageName.replace(/^@/, "").replace("/", "-")}-${version}.tgz`;
}

export function buildNpmPackages({
  version,
  filesDirectory,
  outputDirectory,
  repoRoot = REPO_ROOT,
}) {
  if (!version) {
    throw new Error("version is required");
  }
  if (!filesDirectory) {
    throw new Error("files-directory is required");
  }
  if (!outputDirectory) {
    throw new Error("output-directory is required");
  }

  const resolvedFiles = resolve(filesDirectory);
  const resolvedOutput = resolve(outputDirectory);
  const launcherSource = join(repoRoot, "npm");
  const launcherManifest = JSON.parse(
    readFileSync(join(launcherSource, "package.json"), "utf8"),
  );

  const checksumsPath = join(resolvedFiles, "SHA256SUMS");
  if (!existsSync(checksumsPath)) {
    throw new Error(`missing SHA256SUMS in ${resolvedFiles}`);
  }
  const checksums = parseChecksums(readFileSync(checksumsPath, "utf8"));

  mkdirSync(resolvedOutput, { recursive: true });
  const stageRoot = mkdtempSync(join(tmpdir(), "intentional-build-npm-"));

  try {
    const packedTarballs = [];

    for (const target of PLATFORM_TARGETS) {
      const expectedChecksum = checksums.get(target.archive);
      if (!expectedChecksum) {
        throw new Error(`SHA256SUMS does not contain an entry for ${target.archive}`);
      }
      const archivePath = join(resolvedFiles, target.archive);
      if (!existsSync(archivePath)) {
        throw new Error(`missing release archive ${target.archive} in ${resolvedFiles}`);
      }
      verifyArchiveChecksum(archivePath, expectedChecksum);

      const bytes = extractArchiveMember(archivePath, target.member);
      const pkgDir = join(stageRoot, target.packageName.replace(/^@/, "").replace("/", "-"));
      const binaryPath = join(pkgDir, ...target.binary.split("/"));
      mkdirSync(dirname(binaryPath), { recursive: true });
      writeFileSync(binaryPath, bytes, { mode: target.executable ? 0o755 : 0o644 });
      if (target.executable && process.platform !== "win32") {
        chmodSync(binaryPath, 0o755);
      }

      copyFileSync(join(launcherSource, "LICENSE"), join(pkgDir, "LICENSE"));
      writeFileSync(
        join(pkgDir, "README.md"),
        `# ${target.packageName}\n\n${target.description}\n\nInstall \`@wyrd-company/intentional\` instead of installing this platform package directly.\n`,
      );

      const platformManifest = {
        name: target.packageName,
        version,
        description: target.description,
        homepage: launcherManifest.homepage,
        repository: launcherManifest.repository,
        bugs: launcherManifest.bugs,
        license: launcherManifest.license,
        os: target.os,
        cpu: target.cpu,
        ...(target.libc ? { libc: target.libc } : {}),
        files: ["LICENSE", "README.md", target.binary],
        publishConfig: launcherManifest.publishConfig,
      };
      writeFileSync(
        join(pkgDir, "package.json"),
        `${JSON.stringify(platformManifest, null, 2)}\n`,
      );

      npmPack(pkgDir, resolvedOutput);
      const tgz = join(resolvedOutput, tarballName(target.packageName, version));
      if (!existsSync(tgz)) {
        throw new Error(`npm pack did not produce ${basename(tgz)}`);
      }
      packedTarballs.push(tgz);
    }

    const launcherDir = join(stageRoot, "launcher");
    mkdirSync(join(launcherDir, "bin"), { recursive: true });
    copyFileSync(join(launcherSource, "LICENSE"), join(launcherDir, "LICENSE"));
    copyFileSync(join(launcherSource, "README.md"), join(launcherDir, "README.md"));
    copyFileSync(
      join(launcherSource, "bin", "intentional.js"),
      join(launcherDir, "bin", "intentional.js"),
    );
    if (process.platform !== "win32") {
      chmodSync(join(launcherDir, "bin", "intentional.js"), 0o755);
    }

    const stagedLauncherManifest = {
      ...launcherManifest,
      version,
      optionalDependencies: Object.fromEntries(
        PLATFORM_TARGETS.map((target) => [target.packageName, version]),
      ),
    };
    if (stagedLauncherManifest.scripts?.postinstall) {
      throw new Error("launcher package.json must not define a postinstall script");
    }
    writeFileSync(
      join(launcherDir, "package.json"),
      `${JSON.stringify(stagedLauncherManifest, null, 2)}\n`,
    );

    npmPack(launcherDir, resolvedOutput);
    const launcherTgz = join(resolvedOutput, tarballName(launcherManifest.name, version));
    if (!existsSync(launcherTgz)) {
      throw new Error(`npm pack did not produce ${basename(launcherTgz)}`);
    }
    packedTarballs.push(launcherTgz);

    return packedTarballs;
  } finally {
    rmSync(stageRoot, { recursive: true, force: true });
  }
}

function parseArgs(argv) {
  const options = {};
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--version") {
      options.version = argv[++i];
    } else if (arg === "--files-directory") {
      options.filesDirectory = argv[++i];
    } else if (arg === "--output-directory") {
      options.outputDirectory = argv[++i];
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  return options;
}

if (resolve(process.argv[1] || "") === fileURLToPath(import.meta.url)) {
  try {
    const tarballs = buildNpmPackages(parseArgs(process.argv.slice(2)));
    for (const file of tarballs) {
      console.log(`packed ${basename(file)}`);
    }
  } catch (error) {
    console.error(`build-npm: ${error.message}`);
    process.exitCode = 1;
  }
}
