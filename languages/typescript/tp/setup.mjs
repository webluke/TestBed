// Build step of the third-party variants (not a task source; it is not measured as code).
//
//   node setup.mjs <root> <srcdir> <out> <file>...
//
// Copies the task's source file(s), package.json and package-lock.json from the variant's source
// folder into {out}, then runs `npm ci` there. Every package comes from the lock file at its
// pinned version, so the install is reproducible, and it lands in {out}/node_modules: the
// artifact the harness measures is the program plus its dependencies, as it would be deployed.
// npm's download cache and Electron's runtime download cache live under <root>/build, so nothing
// is installed outside the project and a rebuild needs no network once the caches are warm.
// The electron package (45+) has no install script: its install.js fetches the runtime zip for
// this OS (checked against the package's pinned checksums.json) and unpacks it into
// node_modules/electron/dist, so it is run here after `npm ci`.

import { spawnSync } from "node:child_process";
import { copyFileSync, existsSync, realpathSync } from "node:fs";
import { delimiter, dirname, join, resolve } from "node:path";
import process from "node:process";

const [root, srcdir, out, ...files] = process.argv.slice(2).map((a, i) => (i < 3 ? resolve(a) : a));
for (const f of [...files, "package.json", "package-lock.json"]) copyFileSync(join(srcdir, f), join(out, f));

// npm's own entry script, next to the node binary that runs this file (Windows: <dir>/node_modules,
// Unix: <prefix>/lib/node_modules), else the target of the `npm` link on PATH (Homebrew installs npm
// apart from node). Running it with process.execPath avoids the npm.cmd shim.
const bin = dirname(process.execPath);
const onPath = (process.env.PATH ?? "").split(delimiter).map((d) => join(d, "npm")).filter(existsSync).map((f) => realpathSync(f));
const npmCli = [join(bin, "node_modules/npm/bin/npm-cli.js"), join(bin, "../lib/node_modules/npm/bin/npm-cli.js"), ...onPath]
  .find((f) => f.endsWith("npm-cli.js") && existsSync(f));
if (npmCli === undefined) throw new Error(`npm-cli.js not found next to ${process.execPath}`);

const env = { ...process.env, electron_config_cache: join(root, "build/electron-cache") };
const r = spawnSync(process.execPath, [npmCli, "ci", "--prefer-offline", "--no-audit", "--no-fund", "--loglevel=error", "--no-update-notifier",
  "--cache", join(root, "build/npm-cache")], { cwd: out, env, stdio: "inherit" });
if (r.status !== 0) process.exit(r.status ?? 1);

const electronInstall = join(out, "node_modules/electron/install.js");
if (existsSync(electronInstall)) {
  const e = spawnSync(process.execPath, [electronInstall], { cwd: out, env, stdio: "inherit" });
  process.exit(e.status ?? 1);
}
