// ---
// relationships:
//   validates: intent-driven-polyglot-release
// ---

"use strict";

const assert = require("node:assert/strict");
const { EventEmitter } = require("node:events");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");

const launcher = require("../bin/intentional.js");
const launcherPackage = require("../package.json");

function fakeProcess() {
  const processObject = new EventEmitter();
  processObject.exitCode = undefined;
  return processObject;
}

test("launcher resolves the matching platform package via Node module resolution", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "intentional-launcher-"));
  try {
    const launcherBin = path.join(root, "node_modules", "@wyrd-company", "intentional", "bin");
    const platformDir = path.join(root, "node_modules", "@wyrd-company", "intentional-linux-x64");
    fs.mkdirSync(launcherBin, { recursive: true });
    fs.mkdirSync(path.join(platformDir, "bin"), { recursive: true });
    fs.writeFileSync(
      path.join(platformDir, "package.json"),
      JSON.stringify({
        name: "@wyrd-company/intentional-linux-x64",
        version: launcherPackage.optionalDependencies["@wyrd-company/intentional-linux-x64"],
      }),
    );
    const expectedBinary = path.join(platformDir, "bin", "intentional");
    fs.writeFileSync(expectedBinary, "#!/bin/sh\n");

    const resolved = launcher.executablePath("linux", "x64", { directory: launcherBin });
    assert.equal(resolved, fs.realpathSync(expectedBinary));
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("launcher rejects an older hoisted platform package in a parent node_modules directory", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "intentional-launcher-ancestor-"));
  try {
    const parentPlatformDir = path.join(
      root,
      "node_modules",
      "@wyrd-company",
      "intentional-linux-x64",
    );
    fs.mkdirSync(path.join(parentPlatformDir, "bin"), { recursive: true });
    fs.writeFileSync(
      path.join(parentPlatformDir, "package.json"),
      JSON.stringify({ name: "@wyrd-company/intentional-linux-x64", version: "0.6.7" }),
    );
    fs.writeFileSync(path.join(parentPlatformDir, "bin", "intentional"), "#!/bin/sh\n");

    const nestedLauncherDir = path.join(
      root,
      "nested",
      "node_modules",
      "@wyrd-company",
      "intentional",
    );
    const nestedLauncherBin = path.join(nestedLauncherDir, "bin");
    fs.mkdirSync(nestedLauncherBin, { recursive: true });
    const nestedManifestPath = path.join(nestedLauncherDir, "package.json");
    fs.writeFileSync(
      nestedManifestPath,
      JSON.stringify({
        name: "@wyrd-company/intentional",
        version: "0.6.8",
        optionalDependencies: {
          "@wyrd-company/intentional-linux-x64": "0.6.8",
        },
      }),
    );

    const processObject = fakeProcess();
    const errors = [];
    const child = launcher.run([], {
      architecture: "x64",
      directory: nestedLauncherBin,
      error: (message) => errors.push(message),
      launcherManifestPath: nestedManifestPath,
      platform: "linux",
      processObject,
    });
    assert.equal(child, null);
    assert.equal(processObject.exitCode, 1);
    assert.match(errors[0], /@wyrd-company\/intentional-linux-x64@0\.6\.7/);
    assert.match(errors[0], /does not match expected @wyrd-company\/intentional-linux-x64@0\.6\.8/);
    assert.match(errors[0], /reinstall @wyrd-company\/intentional/);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("launcher fails non-zero with actionable output when the platform package is missing", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "intentional-launcher-missing-"));
  try {
    const processObject = fakeProcess();
    const errors = [];
    const child = launcher.run([], {
      architecture: "x64",
      directory: root,
      error: (message) => errors.push(message),
      platform: "linux",
      processObject,
    });
    assert.equal(child, null);
    assert.equal(processObject.exitCode, 1);
    assert.match(errors[0], /@wyrd-company\/intentional-linux-x64/);
    assert.match(errors[0], /reinstall @wyrd-company\/intentional/);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("launcher fails non-zero on unsupported platforms", () => {
  const processObject = fakeProcess();
  const errors = [];
  const child = launcher.run([], {
    architecture: "ia32",
    error: (message) => errors.push(message),
    platform: "freebsd",
    processObject,
  });
  assert.equal(child, null);
  assert.equal(processObject.exitCode, 1);
  assert.match(errors[0], /unsupported platform freebsd\/ia32/);
});

test("launcher fails non-zero when the resolved native executable is missing", () => {
  const processObject = fakeProcess();
  const errors = [];
  const child = launcher.run([], {
    binary: "/missing/intentional",
    error: (message) => errors.push(message),
    exists: () => false,
    processObject,
  });
  assert.equal(child, null);
  assert.equal(processObject.exitCode, 1);
  assert.match(errors[0], /reinstall @wyrd-company\/intentional/);
});

test("launcher forwards arguments and inherited standard streams", () => {
  const processObject = fakeProcess();
  const child = new EventEmitter();
  child.kill = () => true;
  let invocation;
  launcher.run(["status", "--json"], {
    binary: "/package/bin/intentional",
    exists: () => true,
    platform: "linux",
    processObject,
    spawn: (...args) => {
      invocation = args;
      return child;
    },
  });
  assert.deepEqual(invocation, [
    "/package/bin/intentional",
    ["status", "--json"],
    { argv0: "intentional", stdio: "inherit" },
  ]);
  child.emit("exit", 23, null);
  assert.equal(processObject.exitCode, 23);
});

test("launcher forwards supported signals and preserves signal exit status", () => {
  const processObject = fakeProcess();
  const child = new EventEmitter();
  const signals = [];
  child.kill = (signal) => signals.push(signal);
  launcher.run([], {
    binary: "/package/bin/intentional",
    exists: () => true,
    platform: "linux",
    processObject,
    spawn: () => child,
  });
  processObject.emit("SIGTERM");
  assert.deepEqual(signals, ["SIGTERM"]);
  child.emit("exit", null, "SIGTERM");
  assert.equal(processObject.exitCode, 143);
  assert.equal(processObject.listenerCount("SIGTERM"), 0);
});

test("launcher reports native spawn errors", () => {
  const processObject = fakeProcess();
  const errors = [];
  const child = new EventEmitter();
  child.kill = () => true;
  launcher.run([], {
    binary: "/package/bin/intentional.exe",
    error: (message) => errors.push(message),
    exists: () => true,
    platform: "win32",
    processObject,
    spawn: () => child,
  });
  child.emit("error", new Error("cannot execute"));
  assert.equal(processObject.exitCode, 1);
  assert.match(errors[0], /cannot execute/);
});
