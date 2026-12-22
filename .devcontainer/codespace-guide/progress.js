// Escolhe o primeiro passo pendente da configuração ou as instruções do app, só com a configuração local.
"use strict";

const fs = require("fs");
const os = require("os");
const path = require("path");

const ENV_KEYS = ["JF_URL", "JF_HOST", "JFROG_CLI_BUILD_PROJECT", "JF_OIDC_PROVIDER", "GH_REPO"];

const HEADINGS = {
  start: /^##\s.*GitHub Codespaces\s*$/,
  env: /^###\s+Preencha o `\.env`/,
  github: /^###\s+Entre no GitHub/,
  jfrog: /^###\s+Entre na JFrog/,
  docker: /^###\s+Entre no Docker/,
  done: /^###\s+Rodar e editar o app/,
};

function readText(file) {
  try {
    return fs.readFileSync(file, "utf8");
  } catch (error) {
    if (error.code !== "ENOENT") {
      console.warn(`Could not read ${path.basename(file)} (${error.code}); treating this step as pending.`);
    }
    return null;
  }
}

function parseDotenv(text) {
  const values = {};
  for (const raw of text.split(/\r?\n/)) {
    const m = raw.match(/^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$/);
    if (!m || !ENV_KEYS.includes(m[1])) continue;
    let value = m[2];
    const quoted = value.match(/^(["'])(.*)\1$/);
    value = quoted ? quoted[2] : value.replace(/\s+#.*$/, "");
    values[m[1]] = value;
  }
  return values;
}

function githubDone(env, home) {
  if (env.GH_TOKEN) return true;
  const dir = env.GH_CONFIG_DIR || path.join(env.XDG_CONFIG_HOME || path.join(home, ".config"), "gh");
  return /^github\.com:/m.test(readText(path.join(dir, "hosts.yml")) ?? "");
}

function jfrogDone(env, home) {
  const dir = env.JFROG_CLI_HOME_DIR || path.join(home, ".jfrog");
  return /"serverId"\s*:\s*"[^"]+"/.test(readText(path.join(dir, "jfrog-cli.conf.v6")) ?? "");
}

function dockerDone(env, home, host) {
  const dir = env.DOCKER_CONFIG || path.join(home, ".docker");
  let config;
  try {
    config = JSON.parse(readText(path.join(dir, "config.json")) ?? "{}");
  } catch (error) {
    if (!(error instanceof SyntaxError)) throw error;
    console.warn("Invalid Docker config.json; treating Docker setup as pending.");
    return false;
  }
  const normalize = (h) => h.replace(/^https?:\/\//, "").replace(/\/.*$/, "").toLowerCase();
  return Object.keys(config?.auths ?? {}).some((key) => normalize(key) === normalize(host));
}

// Retorna { step, heading, missing }; step é start, env, github, jfrog, docker ou done.
function nextStep(root, env = process.env, home = os.homedir()) {
  const step = (id, missing = []) => ({ step: id, heading: HEADINGS[id], missing });
  const text = readText(path.join(root, ".env"));
  if (text === null) return step("start");
  const dotenv = parseDotenv(text);
  const missing = ENV_KEYS.filter((key) => !dotenv[key]);
  if (missing.length > 0) return step("env", missing);
  if (!githubDone(env, home)) return step("github");
  if (!jfrogDone(env, home)) return step("jfrog");
  if (!dockerDone(env, home, dotenv.JF_HOST)) return step("docker");
  return step("done");
}

module.exports = { nextStep, HEADINGS };
