// ---
// relationships:
//   validates: intent-driven-polyglot-release
// ---

"use strict";

const assert = require("node:assert/strict");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");
const test = require("node:test");

const EXPECTED_PLATFORM_PACKAGES = [
  "@wyrd-company/intentional-linux-x64",
  "@wyrd-company/intentional-linux-arm64",
  "@wyrd-company/intentional-darwin-arm64",
  "@wyrd-company/intentional-win32-x64",
];

test("npm pack contains only the public launcher contract without postinstall", () => {
  const packageRoot = path.resolve(__dirname, "..");
  const metadata = require(path.join(packageRoot, "package.json"));
  assert.equal(metadata.name, "@wyrd-company/intentional");
  assert.equal(metadata.license, "Apache-2.0");
  assert.equal(metadata.repository.url, "git+https://github.com/wyrd-company/intentional-cli.git");
  assert.equal(metadata.homepage, "https://github.com/wyrd-company/intentional-cli#readme");
  assert.equal(metadata.bugs.url, "https://github.com/wyrd-company/intentional-cli/issues");
  assert.equal(metadata.engines.node, ">=18");
  assert.deepEqual(metadata.bin, { intentional: "bin/intentional.js" });
  assert.equal(metadata.scripts?.postinstall, undefined);
  assert.deepEqual(
    metadata.optionalDependencies,
    Object.fromEntries(EXPECTED_PLATFORM_PACKAGES.map((name) => [name, metadata.version])),
  );
  assert.deepEqual(metadata.publishConfig, {
    access: "public",
    registry: "https://registry.npmjs.org",
  });
  const result = spawnSync(
    process.platform === "win32" ? "npm.cmd" : "npm",
    ["pack", "--dry-run", "--json", "--ignore-scripts", `--userconfig=${os.devNull}`],
    { cwd: packageRoot, encoding: "utf8", shell: process.platform === "win32" },
  );
  assert.equal(result.status, 0, result.stderr);
  const [packed] = JSON.parse(result.stdout);
  assert.equal(packed.name, "@wyrd-company/intentional");
  assert.deepEqual(
    packed.files.map((file) => file.path).sort(),
    ["LICENSE", "README.md", "bin/intentional.js", "package.json"],
  );
});
