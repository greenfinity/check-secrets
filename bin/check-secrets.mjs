#!/usr/bin/env node
// Is a secret of the git-ignored env files in what is about to be committed?
//
//   check-secrets                 the staged changes (run it before every commit)
//   check-secrets --tree          every tracked file as it is on disk, and the staged changes
//   check-secrets --commits A..B  the changes and messages of these commits, e.g. main..HEAD
//
//   check-secrets install-hooks   writes the hook files of a project, which ask the same
//                                 before every commit and every push; with --check it says
//                                 whether they are written (src/CheckSecrets_InstallHooks.res)
//
// The check is ReScript, in src/: CheckSecrets.res and the CheckSecrets_* modules, where
// what it looks for is described (which env files: CheckSecrets_Files.res). This is the
// command: it runs the compiled entry point of the check in a process of its own, and
// reads the status that process ends with. A released package holds the compiled files;
// a checkout of the package's repository has them after its build, and this never builds
// by itself.
//
// Only a status the check itself gives is an answer. Anything else node ends with is
// "could not look", with exit 2: 1 when it cannot load a module (an install that is not
// whole) or when something was thrown, and also 0, which is what a file that did nothing
// ends with.
//
//   exit 0  "no", or nothing was looked for
//   exit 1  "yes": a value is there
//   exit 2  it could not look. Never reported as "no".
//
// Of install-hooks: 0 when the hook files have the block, 1 when one has not, 2 when it
// could do nothing; the entry point gives it the statuses of "no" and of "yes" for the
// first two.
//
// This file is plain JavaScript and imports modules of Node only, so that it loads where
// the check cannot: it is the one that has to say so.
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { fileURLToPath } from "node:url";

const entry = fileURLToPath(new URL("../src/CheckSecrets_Main.res.mjs", import.meta.url));

// The statuses the entry point ends with for "no" and for "yes" (`no` and `yes` in
// src/CheckSecrets.res), and 2 for its own "could not look".
const no = 21;
const yes = 20;

const couldNotLook = (reason) => {
  console.error(`check-secrets: could not look: ${reason}`);
  return 2;
};

// The status of the command. The check writes its own lines: its output is not read here.
const run = () => {
  if (!existsSync(entry)) {
    return couldNotLook(
      "it is not built: the compiled check is missing beside the command (in a checkout of check-secrets: yarn build; in an installed package: install it again)",
    );
  }
  const check = spawnSync(process.execPath, [entry, ...process.argv.slice(2)], {
    stdio: "inherit",
  });
  if (check.error) {
    return couldNotLook(`node did not start the check (${check.error.code ?? "no code"})`);
  }
  switch (check.status) {
    case no:
      return 0;
    case yes:
      return 1;
    // The check's own "could not look": it has said why.
    case 2:
      return 2;
    // A signal ended the check: it has no status.
    case null:
      return couldNotLook(`the check was ended by ${check.signal}, which is no answer`);
    default:
      return couldNotLook(
        `the check ended with status ${check.status}, which is no answer (if node could not load it: install the dependencies again)`,
      );
  }
};

// Whatever is thrown here is no answer either.
let status;
try {
  status = run();
} catch (error) {
  status = couldNotLook(`the command failed (${error?.code ?? "no code"})`);
}
process.exitCode = status;
