// ---
// relationships:
//   validates: intent-driven-polyglot-release
// ---

"use strict";

const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const crypto = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");
const { pathToFileURL } = require("node:url");

const REPO_ROOT = path.resolve(__dirname, "../..");

function sha256(filePath) {
  return crypto.createHash("sha256").update(fs.readFileSync(filePath)).digest("hex");
}

function makeElfHeader(machine) {
  const buf = Buffer.alloc(64);
  buf.writeUInt32BE(0x7f454c46, 0);
  buf[4] = 2; // 64-bit
  buf[5] = 1; // little-endian
  buf.writeUInt16LE(machine, 18);
  return buf;
}

function makeMachOHeader(cpuType) {
  const buf = Buffer.alloc(64);
  buf.writeUInt32BE(0xcffaedfe, 0);
  buf.writeUInt32LE(cpuType, 4);
  return buf;
}

function makePeHeader(machine) {
  const buf = Buffer.alloc(128);
  buf.writeUInt16BE(0x4d5a, 0);
  buf.writeUInt32LE(64, 60);
  buf.writeUInt32BE(0x50450000, 64);
  buf.writeUInt16LE(machine, 68);
  return buf;
}

function createStagedReleaseFixtures(work, filesDir) {
  const fixtures = [
    {
      artifact: "intentional-linux-x86_64",
      format: "tar.gz",
      bytes: makeElfHeader(0x3e),
    },
    {
      artifact: "intentional-linux-arm64",
      format: "tar.gz",
      bytes: makeElfHeader(0xb7),
    },
    {
      artifact: "intentional-macos-arm64",
      format: "tar.gz",
      bytes: makeMachOHeader(0x0100000c),
    },
    {
      artifact: "intentional-windows-x86_64",
      format: "zip",
      bytes: makePeHeader(0x8664),
    },
  ];

  const checksumLines = [];
  for (const fixture of fixtures) {
    const binPath = path.join(
      work,
      fixture.format === "zip" ? `${fixture.artifact}.exe` : fixture.artifact,
    );
    fs.writeFileSync(binPath, fixture.bytes, { mode: 0o755 });
    const archiveName = `${fixture.artifact}.${fixture.format}`;
    const archivePath = path.join(filesDir, archiveName);
    execFileSync("python3", [
      path.join(REPO_ROOT, "scripts/release/package-archive.py"),
      "--artifact",
      fixture.artifact,
      "--binary",
      binPath,
      "--format",
      fixture.format,
      "--output",
      archivePath,
    ]);
    checksumLines.push(`${sha256(archivePath)}  ${archiveName}`);
  }
  const checksumsPath = path.join(filesDir, "SHA256SUMS");
  fs.writeFileSync(checksumsPath, `${checksumLines.join("\n")}\n`);
  return checksumsPath;
}

test("build-npm packs platform packages and launcher from staged release archives", { skip: process.platform === "win32" }, async () => {
  const { buildNpmPackages, PLATFORM_TARGETS } = await import(
    pathToFileURL(path.join(REPO_ROOT, "scripts/release/build-npm.mjs")).href
  );

  const work = fs.mkdtempSync(path.join(os.tmpdir(), "intentional-build-npm-test-"));
  try {
    const filesDir = path.join(work, "files");
    const outputDir = path.join(work, "out");
    fs.mkdirSync(filesDir, { recursive: true });
    createStagedReleaseFixtures(work, filesDir);

    const version = "0.6.7";
    const tarballs = buildNpmPackages({
      version,
      filesDirectory: filesDir,
      outputDirectory: outputDir,
      repoRoot: REPO_ROOT,
    });

    assert.equal(tarballs.length, PLATFORM_TARGETS.length + 1);

    for (const target of PLATFORM_TARGETS) {
      const tgzName = `${target.packageName.replace(/^@/, "").replace("/", "-")}-${version}.tgz`;
      const tgzPath = path.join(outputDir, tgzName);
      assert.equal(fs.existsSync(tgzPath), true, `missing ${tgzName}`);

      const extractDir = path.join(work, "extract", tgzName);
      fs.mkdirSync(extractDir, { recursive: true });
      execFileSync("tar", ["-xzpf", tgzPath, "-C", extractDir]);

      const manifest = JSON.parse(
        fs.readFileSync(path.join(extractDir, "package", "package.json"), "utf8"),
      );
      assert.equal(manifest.name, target.packageName);
      assert.equal(manifest.version, version);
      assert.deepEqual(manifest.os, target.os);
      assert.deepEqual(manifest.cpu, target.cpu);
      if (target.os.includes("linux")) {
        assert.deepEqual(manifest.libc, ["glibc"]);
      } else {
        assert.equal(manifest.libc, undefined);
      }
      assert.equal(manifest.scripts?.postinstall, undefined);

      const extractedBinary = path.join(extractDir, "package", ...target.binary.split("/"));
      assert.equal(fs.existsSync(extractedBinary), true);
      if (target.executable && process.platform !== "win32") {
        assert.notEqual(
          fs.statSync(extractedBinary).mode & 0o111,
          0,
          `${target.packageName} binary must be executable`,
        );
      }
    }

    const launcherTgz = path.join(outputDir, `wyrd-company-intentional-${version}.tgz`);
    assert.equal(fs.existsSync(launcherTgz), true);
    const launcherExtract = path.join(work, "extract", "launcher");
    fs.mkdirSync(launcherExtract, { recursive: true });
    execFileSync("tar", ["-xzpf", launcherTgz, "-C", launcherExtract]);

    const launcherManifest = JSON.parse(
      fs.readFileSync(path.join(launcherExtract, "package", "package.json"), "utf8"),
    );
    assert.equal(launcherManifest.name, "@wyrd-company/intentional");
    assert.equal(launcherManifest.version, version);
    assert.equal(launcherManifest.scripts?.postinstall, undefined);
    assert.deepEqual(
      launcherManifest.optionalDependencies,
      Object.fromEntries(PLATFORM_TARGETS.map((target) => [target.packageName, version])),
    );
  } finally {
    fs.rmSync(work, { recursive: true, force: true });
  }
});

test("build-npm rejects an archive whose SHA-256 checksum does not match SHA256SUMS", { skip: process.platform === "win32" }, async () => {
  const { buildNpmPackages } = await import(
    pathToFileURL(path.join(REPO_ROOT, "scripts/release/build-npm.mjs")).href
  );

  const work = fs.mkdtempSync(path.join(os.tmpdir(), "intentional-build-npm-bad-sum-"));
  try {
    const filesDir = path.join(work, "files");
    const outputDir = path.join(work, "out");
    fs.mkdirSync(filesDir, { recursive: true });
    const checksumsPath = createStagedReleaseFixtures(work, filesDir);

    const original = fs.readFileSync(checksumsPath, "utf8");
    const tampered = original.replace(
      /^([a-f0-9]{64})  intentional-linux-x86_64\.tar\.gz$/m,
      (_, digest) => `${digest.startsWith("0") ? "1" : "0"}${digest.slice(1)}  intentional-linux-x86_64.tar.gz`,
    );
    assert.notEqual(tampered, original);
    fs.writeFileSync(checksumsPath, tampered);

    assert.throws(
      () =>
        buildNpmPackages({
          version: "0.6.7",
          filesDirectory: filesDir,
          outputDirectory: outputDir,
          repoRoot: REPO_ROOT,
        }),
      /SHA-256 mismatch for intentional-linux-x86_64\.tar\.gz/,
    );
  } finally {
    fs.rmSync(work, { recursive: true, force: true });
  }
});
