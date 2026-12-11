#!/usr/bin/env node
'use strict';

// Apply release-only configuration to the checked-out HarmonyOS working copy.
// The source files in the repository are never changed by a normal/debug build.

const fs = require('node:fs');
const path = require('node:path');

const SEMVER = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-((?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)(?:\.(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*))*))?(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$/;
const MAX_VERSION_CODE = 2147483647;
const VERSION_CODE_OFFSET = 1000000;

function requiredEnvironment(name) {
  const value = process.env[name];
  if (typeof value !== 'string' || value.length === 0) {
    throw new Error(`Required environment variable ${name} is missing.`);
  }
  return value;
}

function nativePath(value) {
  let result = value;
  if (process.platform === 'win32') {
    const gitBashDrive = /^\/([A-Za-z])\/(.*)$/.exec(result);
    const cygdrive = /^\/cygdrive\/([A-Za-z])\/(.*)$/.exec(result);
    if (gitBashDrive) {
      result = `${gitBashDrive[1].toUpperCase()}:/${gitBashDrive[2]}`;
    } else if (cygdrive) {
      result = `${cygdrive[1].toUpperCase()}:/${cygdrive[2]}`;
    }
  }
  const resolved = path.resolve(result);
  const info = fs.statSync(resolved, { throwIfNoEntry: false });
  if (!info || !info.isFile() || info.size === 0) {
    throw new Error(`Signing material is missing or empty: ${resolved}`);
  }
  // DevEco accepts forward slashes on Windows as well as on macOS.
  return resolved.replace(/\\/g, '/');
}

function replaceOnce(source, pattern, label, replacement) {
  const matches = [...source.matchAll(new RegExp(pattern.source, `${pattern.flags}g`))];
  if (matches.length !== 1) {
    throw new Error(`Expected exactly one ${label} in the HarmonyOS configuration; found ${matches.length}.`);
  }
  return source.replace(pattern, replacement);
}

function writeAtomically(filename, contents) {
  const temporary = path.join(path.dirname(filename), `.${path.basename(filename)}.${process.pid}.beta-tmp`);
  try {
    fs.writeFileSync(temporary, contents, { encoding: 'utf8', mode: 0o600 });
    fs.renameSync(temporary, filename);
  } finally {
    if (fs.existsSync(temporary)) {
      fs.rmSync(temporary, { force: true });
    }
  }
}

function main() {
  const versionName = requiredEnvironment('BETA_VERSION');
  if (!SEMVER.test(versionName)) {
    throw new Error("BETA_VERSION must be a strict semantic version without a leading 'v'.");
  }
  const buildNumberText = requiredEnvironment('BETA_BUILD_NUMBER');
  if (!/^[1-9]\d*$/.test(buildNumberText)) {
    throw new Error('BETA_BUILD_NUMBER must be a positive integer.');
  }
  const buildNumber = Number(buildNumberText);
  const versionCode = VERSION_CODE_OFFSET + buildNumber;
  if (!Number.isSafeInteger(versionCode) || versionCode > MAX_VERSION_CODE) {
    throw new Error(`BETA_BUILD_NUMBER produces a versionCode above ${MAX_VERSION_CODE}.`);
  }

  const material = {
    certpath: nativePath(requiredEnvironment('HARMONY_BETA_CERT_CHAIN_FILE')),
    storePassword: requiredEnvironment('HARMONY_BETA_STORE_PASSWORD'),
    keyAlias: requiredEnvironment('HARMONY_BETA_KEY_ALIAS'),
    keyPassword: requiredEnvironment('HARMONY_BETA_KEY_PASSWORD'),
    profile: nativePath(requiredEnvironment('HARMONY_BETA_PROFILE_FILE')),
    signAlg: 'SHA256withECDSA',
    storeFile: nativePath(requiredEnvironment('HARMONY_BETA_STORE_FILE')),
  };
  const project = path.resolve(
    process.env.HARMONY_PROJECT_DIR || path.join(__dirname, '..', '..', 'TogetherKeepHarmony'),
  );
  const appFile = path.join(project, 'AppScope', 'app.json5');
  const profileFile = path.join(project, 'build-profile.json5');

  let app = fs.readFileSync(appFile, 'utf8');
  app = replaceOnce(
    app,
    /((?:["']?)versionCode(?:["']?)\s*:\s*)\d+/,
    'app versionCode',
    (_match, prefix) => `${prefix}${versionCode}`,
  );
  app = replaceOnce(
    app,
    /((?:["']?)versionName(?:["']?)\s*:\s*)"(?:\\.|[^"\\])*"/,
    'app versionName',
    (_match, prefix) => `${prefix}${JSON.stringify(versionName)}`,
  );

  let profile = fs.readFileSync(profileFile, 'utf8');
  if (/(?:["']?)signingConfigs(?:["']?)\s*:/.test(profile)) {
    throw new Error('The working copy already contains signingConfigs; refusing to merge release credentials implicitly.');
  }
  const signingConfig = {
    name: 'beta',
    type: 'HarmonyOS',
    material,
  };
  profile = replaceOnce(
    profile,
    /((?:["']?)app(?:["']?)\s*:\s*\{)/,
    'app object',
    (_match, prefix) => `${prefix}\n    "signingConfigs": ${JSON.stringify([signingConfig], null, 2).replace(/\n/g, '\n    ')},`,
  );

  const productStart = /((?:["']?)products(?:["']?)\s*:\s*\[\s*\{)/;
  const productMatch = productStart.exec(profile);
  if (!productMatch) {
    throw new Error('Could not locate the default HarmonyOS product object.');
  }
  const followingObject = profile.slice(productMatch.index, productMatch.index + 2000);
  if (!/(?:["']?)name(?:["']?)\s*:\s*(["'])default\1/.test(followingObject)) {
    throw new Error('The first HarmonyOS product is not the expected default product.');
  }
  profile = profile.replace(
    productStart,
    (_match, prefix) => `${prefix}\n        "signingConfig": "beta",`,
  );

  writeAtomically(appFile, app);
  writeAtomically(profileFile, profile);
  console.log(`Prepared HarmonyOS release ${versionName} (${versionCode}) with the beta signing configuration.`);
}

try {
  main();
} catch (error) {
  console.error(`prepare-harmony-release: ${error.message}`);
  process.exitCode = 1;
}
