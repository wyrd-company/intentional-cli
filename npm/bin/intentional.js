#!/usr/bin/env node
// ---
// relationships:
//   implements: intent-driven-polyglot-release
// ---

"use strict";

const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawn } = require("node:child_process");

const FORWARDED_SIGNALS = ["SIGINT", "SIGTERM", "SIGHUP"];

const PLATFORM_PACKAGES = Object.freeze({
  "linux/x64": {
    packageName: "@wyrd-company/intentional-linux-x64",
    binary: "bin/intentional",
  },
  "linux/arm64": {
    packageName: "@wyrd-company/intentional-linux-arm64",
    binary: "bin/intentional",
  },
  "darwin/arm64": {
    packageName: "@wyrd-company/intentional-darwin-arm64",
    binary: "bin/intentional",
  },
  "win32/x64": {
    packageName: "@wyrd-company/intentional-win32-x64",
    binary: "bin/intentional.exe",
  },
});

function selectPlatformPackage(platform = process.platform, architecture = process.arch) {
  const key = `${platform}/${architecture}`;
  const target = PLATFORM_PACKAGES[key];
  if (!target) {
    throw new Error(
      `unsupported platform ${key}; install intentional-cli with Cargo or build Intentional from source`,
    );
  }
  return target;
}

function readManifest(manifestPath) {
  let raw;
  try {
    raw = fs.readFileSync(manifestPath, "utf8");
  } catch {
    throw new Error(
      `unable to read package manifest at ${manifestPath}; reinstall @wyrd-company/intentional with optional dependencies enabled or install intentional-cli with Cargo`,
    );
  }
  try {
    return JSON.parse(raw);
  } catch {
    throw new Error(
      `invalid package manifest at ${manifestPath}; reinstall @wyrd-company/intentional with optional dependencies enabled or install intentional-cli with Cargo`,
    );
  }
}

function executablePath(
  platform = process.platform,
  architecture = process.arch,
  options = {},
) {
  const target = selectPlatformPackage(platform, architecture);
  const directory = options.directory || __dirname;
  const resolve = options.resolve || require.resolve;
  const launcherManifestPath =
    options.launcherManifestPath || path.resolve(__dirname, "..", "package.json");
  const launcherManifest = readManifest(launcherManifestPath);
  const expectedVersion = launcherManifest.optionalDependencies?.[target.packageName];
  if (typeof expectedVersion !== "string" || expectedVersion.length === 0) {
    throw new Error(
      `launcher manifest at ${launcherManifestPath} is missing optionalDependencies pin for ${target.packageName}; reinstall @wyrd-company/intentional or install intentional-cli with Cargo`,
    );
  }

  let manifestPath;
  try {
    manifestPath = resolve(`${target.packageName}/package.json`, {
      paths: [directory],
    });
  } catch {
    throw new Error(
      `platform package ${target.packageName}@${expectedVersion} is not installed; reinstall @wyrd-company/intentional with optional dependencies enabled or install intentional-cli with Cargo`,
    );
  }

  const resolvedManifest = readManifest(manifestPath);
  if (
    resolvedManifest.name !== target.packageName ||
    resolvedManifest.version !== expectedVersion
  ) {
    throw new Error(
      `resolved platform package ${resolvedManifest.name || "<unknown>"}@${resolvedManifest.version || "<unknown>"} at ${manifestPath} does not match expected ${target.packageName}@${expectedVersion}; reinstall @wyrd-company/intentional with optional dependencies enabled or install intentional-cli with Cargo`,
    );
  }

  return path.join(path.dirname(manifestPath), ...target.binary.split("/"));
}

function run(argv = process.argv.slice(2), options = {}) {
  const processObject = options.processObject || process;
  const errorLog = options.error || console.error;
  const exists = options.exists || fs.existsSync;
  const spawnProcess = options.spawn || spawn;

  let binary = options.binary;
  if (!binary) {
    try {
      binary = executablePath(options.platform, options.architecture, {
        directory: options.directory,
        launcherManifestPath: options.launcherManifestPath,
        resolve: options.resolve,
      });
    } catch (error) {
      errorLog(`intentional: ${error.message}`);
      processObject.exitCode = 1;
      return null;
    }
  }

  if (!exists(binary)) {
    errorLog(
      `intentional: native executable is missing at ${binary}; reinstall @wyrd-company/intentional or install intentional-cli with Cargo`,
    );
    processObject.exitCode = 1;
    return null;
  }

  const child = spawnProcess(binary, argv, { argv0: "intentional", stdio: "inherit" });
  const handlers = new Map();
  const cleanup = () => {
    for (const [signal, handler] of handlers) {
      processObject.removeListener(signal, handler);
    }
  };

  if ((options.platform || process.platform) !== "win32") {
    for (const signal of FORWARDED_SIGNALS) {
      const handler = () => child.kill(signal);
      handlers.set(signal, handler);
      processObject.on(signal, handler);
    }
  }

  child.once("error", (error) => {
    cleanup();
    errorLog(`intentional: ${error.message}`);
    processObject.exitCode = 1;
  });
  child.once("exit", (code, signal) => {
    cleanup();
    if (signal) {
      const number = os.constants.signals[signal];
      processObject.exitCode = number ? 128 + number : 1;
    } else {
      processObject.exitCode = code ?? 1;
    }
  });
  return child;
}

if (require.main === module) {
  run();
}

module.exports = {
  FORWARDED_SIGNALS,
  PLATFORM_PACKAGES,
  executablePath,
  run,
  selectPlatformPackage,
};
