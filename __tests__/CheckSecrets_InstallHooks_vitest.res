// check-secrets install-hooks, run on small git repositories made for the test in the
// system's temporary folder: which folder of hooks it writes to, what it does to the
// two hook files and says of each, what --check answers, and what a commit and a push
// do in a new repository after it. The texts it writes have cases of their own
// (CheckSecrets_HookFiles_vitest), and so has all that a commit and a push can meet in
// the hooks (__tests__/hooks/test-hooks, a script of bash). The values planted are made
// up, and git gets an environment of the test's own.
open Vitest
open Expect
open TestLib_Repository

afterAll(cleanUp)

// The installer called without a process, in a folder, with the test's environment for
// git: how it ended, and its lines.
let installHooks = (folder, arguments) =>
  CheckSecrets_InstallHooks.run(~cwd=folder, ~arguments, ~environment=Some(environment(folder)))

// The values of a project at the top of a repository that has no .nvmrc and no lock
// file, as the repositories of these cases are.
let plain: CheckSecrets_HookFiles.project = {folder: "", node: "", install: "npm install"}

// Why nothing was done, None when something was.
let reason = ((outcome: CheckSecrets_InstallHooks.outcome, _)) =>
  switch outcome {
  | CouldNot(reason) => Some(reason)
  | InPlace | NotInPlace | Usage => None
  }

"check-secrets install-hooks, the arguments"->describe(() => {
  let parse = CheckSecrets_InstallHooks.parse
  "none: the two hook files are written"->test(() => {
    []->parse->expect->toEqual(Some({check: false, hooksDir: None}))
  })
  "--check: nothing is written"->test(() => {
    ["--check"]->parse->expect->toEqual(Some({check: true, hooksDir: None}))
  })
  "--hooks-dir and a folder, before or after --check"->test(() => {
    (
      ["--hooks-dir", ".githooks"]->parse,
      ["--check", "--hooks-dir", ".githooks"]->parse,
      ["--hooks-dir", ".githooks", "--check"]->parse,
    )
    ->expect
    ->toEqual((
      Some({check: false, hooksDir: Some(".githooks")}),
      Some({check: true, hooksDir: Some(".githooks")}),
      Some({check: true, hooksDir: Some(".githooks")}),
    ))
  })
  [
    ("--hooks-dir without a folder", ["--hooks-dir"]),
    ("--hooks-dir with an empty folder", ["--hooks-dir", ""]),
    ("--hooks-dir twice", ["--hooks-dir", "a", "--hooks-dir", "b"]),
    ("--check twice", ["--check", "--check"]),
    ("an option it does not know", ["--force"]),
    ("a folder without --hooks-dir", [".githooks"]),
  ]->Array.forEach(((mistake, arguments)) =>
    `refuses ${mistake}`->test(
      () => {
        arguments->parse->expect->toEqual(None)
      },
    )
  )
})

// The values are words of the hook's messages: what a person runs for the project's node
// and for its packages. They are read from the files of the project.
"check-secrets install-hooks, the project's values"->describe(() => {
  let projectIn = CheckSecrets_InstallHooks.projectIn
  // A folder with these files in it, each empty.
  let having = names => {
    let top = folder()
    names->Array.forEach(name => top->write(name, ""))
    top
  }
  "with nothing that says: no word for node, and npm for the packages"->test(() => {
    having([])->projectIn("")->expect->toEqual({folder: "", node: "", install: "npm install"})
  })
  "an .nvmrc: nvm use"->test(() => {
    (having([".nvmrc"])->projectIn("")).node->expect->toBe("nvm use")
  })
  CheckSecrets_InstallHooks.installers->Array.forEach(((lock, command)) =>
    `${lock}: ${command}`->test(
      () => {
        (having([lock])->projectIn("")).install->expect->toBe(command)
      },
    )
  )
  "the folder is the one it was run in, from the top of the repository"->test(() => {
    (having(["web/site/package.json"])->projectIn("web/site")).folder->expect->toBe("web/site")
  })
  "the files of the project's own folder count"->test(() => {
    having(["web/.nvmrc", "web/pnpm-lock.yaml"])
    ->projectIn("web")
    ->expect
    ->toEqual({folder: "web", node: "nvm use", install: "pnpm install"})
  })
  "and those of the folders above it, up to the top: a workspace has its lock file there"->test(
    () => {
      having([".nvmrc", "yarn.lock", "web/site/package.json"])
      ->projectIn("web/site")
      ->expect
      ->toEqual({folder: "web/site", node: "nvm use", install: "yarn install"})
    },
  )
  "the nearest lock file is the project's"->test(() => {
    (having(["package-lock.json", "web/yarn.lock"])->projectIn("web")).install
    ->expect
    ->toBe("yarn install")
  })
  "not one of a folder beside the project, or below it"->test(() => {
    (having(["other/yarn.lock", "web/site/yarn.lock"])->projectIn("web")).install
    ->expect
    ->toBe("npm install")
  })
})

"check-secrets install-hooks, in a repository whose hooks are a folder of it"->describe(() => {
  "makes the two hook files, and says so of each"->test(() => {
    emptyRepository()
    ->installHooks([])
    ->expect
    ->toEqual((InPlace, [".githooks/pre-commit: created", ".githooks/pre-push: created"]))
  })
  "the files are the frame with the block, of the project's values"->test(() => {
    let repository = emptyRepository()
    repository->installHooks([])->ignore
    (repository->textOf(".githooks/pre-commit"), repository->textOf(".githooks/pre-push"))
    ->expect
    ->toEqual((
      CheckSecrets_HookFiles.whole(PreCommit, plain),
      CheckSecrets_HookFiles.whole(PrePush, plain),
    ))
  })
  "the files can be run: git passes over a hook that cannot"->test(() => {
    let repository = emptyRepository()
    repository->installHooks([])->ignore
    (repository->runs(".githooks/pre-commit"), repository->runs(".githooks/pre-push"))
    ->expect
    ->toEqual((true, true))
  })
  "a second run changes nothing, and says so"->test(() => {
    let repository = emptyRepository()
    repository->installHooks([])->ignore
    let before =
      repository->textOf(".githooks/pre-commit") ++ repository->textOf(".githooks/pre-push")
    (
      repository->installHooks([]),
      repository->textOf(".githooks/pre-commit") ++ repository->textOf(".githooks/pre-push") ==
        before,
    )
    ->expect
    ->toEqual((
      (InPlace, [".githooks/pre-commit: unchanged", ".githooks/pre-push: unchanged"]),
      true,
    ))
  })
  "commits nothing, stages nothing, and leaves core.hooksPath as it is"->test(() => {
    let repository = emptyRepository()
    repository->installHooks([])->ignore
    (
      repository->gitOutput(["status", "--porcelain", "--untracked-files=all"]),
      repository->gitOutput(["config", "core.hooksPath"]),
    )
    ->expect
    ->toEqual(("?? .githooks/pre-commit\n?? .githooks/pre-push\n?? .gitignore", ".githooks"))
  })
  // The project is the folder it is run in: its package.json is there, and its
  // node_modules.
  "run in a folder below the top, it fills in that folder"->test(() => {
    let repository = folder()
    repository->git(["init", "-q", "-b", "main"])
    repository->git(["config", "core.hooksPath", "web/hooks"])
    repository->write("web/.nvmrc", "22\n")
    repository->write("web/yarn.lock", "")
    repository->installIn("web")
    (
      `${repository}/web`->installHooks([]),
      repository
      ->textOf("web/hooks/pre-commit")
      ->String.split("\n")
      ->Array.filter(line => /^check_secrets_(folder|node|install)=/->RegExp.test(line)),
    )
    ->expect
    ->toEqual((
      (InPlace, ["web/hooks/pre-commit: created", "web/hooks/pre-push: created"]),
      [
        "check_secrets_folder='web'",
        "check_secrets_node='nvm use'",
        "check_secrets_install='yarn install'",
      ],
    ))
  })
  "a file of the frame with a step of the project's gets the block after that step"->test(() => {
    let repository = emptyRepository()
    repository->write(
      ".githooks/pre-commit",
      "#!/bin/bash\nstatus=0\n\n# >>> a step >>>\ntrue || status=1\n# <<< a step <<<\n\nexit \"${status}\"\n",
    )
    (
      repository->installHooks([]),
      repository
      ->textOf(".githooks/pre-commit")
      ->String.startsWith(
        "#!/bin/bash\nstatus=0\n\n# >>> a step >>>\ntrue || status=1\n# <<< a step <<<\n\n# >>> check-secrets >>>\n",
      ),
    )
    ->expect
    ->toEqual((
      (
        InPlace,
        [
          ".githooks/pre-commit: updated: the block is put before the last line",
          ".githooks/pre-push: created",
        ],
      ),
      true,
    ))
  })
  "a file with the block of other values gets the block written again"->test(() => {
    let repository = emptyRepository()
    repository->write(
      ".githooks/pre-push",
      CheckSecrets_HookFiles.whole(PrePush, {...plain, install: "yarn install"}),
    )
    (repository->installHooks([]), repository->textOf(".githooks/pre-push"))
    ->expect
    ->toEqual((
      (
        InPlace,
        [
          ".githooks/pre-commit: created",
          ".githooks/pre-push: updated: the block is written again",
        ],
      ),
      CheckSecrets_HookFiles.whole(PrePush, plain),
    ))
  })
  // A hook that cannot be run is passed over by git, without a word.
  "a file that has the block and cannot be run is made one that can"->test(() => {
    let repository = emptyRepository()
    repository->write(".githooks/pre-commit", CheckSecrets_HookFiles.whole(PreCommit, plain))
    (repository->installHooks([]), repository->runs(".githooks/pre-commit"))
    ->expect
    ->toEqual((
      (
        InPlace,
        [
          ".githooks/pre-commit: updated: the file is made executable, for git to run it",
          ".githooks/pre-push: created",
        ],
      ),
      true,
    ))
  })
  "a file of another shape is left as it is, and the other file is still written"->test(() => {
    let repository = emptyRepository()
    repository->write(".githooks/pre-commit", "#!/bin/sh\nexec a-tool run pre-commit\n")
    let (outcome, lines) = repository->installHooks([])
    (
      outcome,
      lines->Array.map(line => line->String.split("\n")->Array.get(0)->Option.getOr("")),
      repository->textOf(".githooks/pre-commit"),
    )
    ->expect
    ->toEqual((
      NotInPlace,
      [
        ".githooks/pre-commit: to be pasted by hand: it is not of the shape the block is put into: one line `status=0` at its top, with nothing but comments above it, and `exit \"${status}\"` as its last line. Where the block goes in such a file is not guessed at. It belongs at the top level of the file (in no function, and before anything that ends the hook: an `exec`, an `exit`), where `status` is what the hook exits with. A file of the shape the block is put into, with the block:",
        ".githooks/pre-push: created",
      ],
      "#!/bin/sh\nexec a-tool run pre-commit\n",
    ))
  })
  "what is to be pasted is printed: a whole file of the frame, with the block"->test(() => {
    let repository = emptyRepository()
    repository->write(".githooks/pre-push", "#!/bin/sh\nexec a-tool run pre-push\n")
    let (_, lines) = repository->installHooks([])
    lines
    ->Array.get(1)
    ->Option.getOr("")
    ->String.endsWith(
      `, below the block that reads the lines git gives for the refs of the push; that one is the first step of the hook, right below \`status=0\`, since a standard input can be read once. A file of the shape the block is put into, with the block:\n\n${CheckSecrets_HookFiles.whole(
          PrePush,
          plain,
        )}`,
    )
    ->expect
    ->toBe(true)
  })
  // The block of pre-push reads the lines of the push, once: it goes above the steps
  // the file has, and those lines are the installer's to keep as this version has them.
  "a pre-push file of the frame gets the block that reads the lines as its first step, and the other as its last"->test(
    () => {
      let repository = emptyRepository()
      repository->write(
        ".githooks/pre-push",
        "#!/bin/bash\nstatus=0\n\n# >>> a step >>>\ntrue || status=1\n# <<< a step <<<\n\nexit \"${status}\"\n",
      )
      let (outcome, lines) = repository->installHooks([])
      let text = repository->textOf(".githooks/pre-push")
      (
        outcome,
        lines->Array.get(1),
        text->String.startsWith(
          "#!/bin/bash\nstatus=0\n\n# >>> check-secrets, the lines of the push >>>\n",
        ),
        text->String.includes(
          "\n# <<< check-secrets, the lines of the push <<<\n\n# >>> a step >>>\ntrue || status=1\n# <<< a step <<<\n\n# >>> check-secrets >>>\n",
        ),
        text->String.endsWith("\n# <<< check-secrets <<<\n\nexit \"${status}\"\n"),
      )
      ->expect
      ->toEqual((
        InPlace,
        Some(
          ".githooks/pre-push: updated: the block is put before the last line, and the one that reads the lines of the push right below `status=0`",
        ),
        true,
        true,
        true,
      ))
    },
  )
  "lines of pre-push that read the push and were changed are written again with the block"->test(
    () => {
      let repository = emptyRepository()
      repository->installHooks([])->ignore
      repository->write(
        ".githooks/pre-push",
        repository
        ->textOf(".githooks/pre-push")
        ->String.replace("exec 3<&0;", "exec 3< /dev/null;"),
      )
      let checked = repository->installHooks(["--check"])
      let again = repository->installHooks([])
      (
        checked,
        again,
        repository->textOf(".githooks/pre-push") == CheckSecrets_HookFiles.whole(PrePush, plain),
      )
      ->expect
      ->toEqual((
        (
          NotInPlace,
          [
            ".githooks/pre-commit: the block is the one of this version",
            ".githooks/pre-push: the block is not the one this version writes for this project: run `check-secrets install-hooks`",
          ],
        ),
        (
          InPlace,
          [
            ".githooks/pre-commit: unchanged",
            ".githooks/pre-push: updated: the block is written again",
          ],
        ),
        true,
      ))
    },
  )
})

// The installer and --check go by more than the block: by whether the hook reaches it,
// and exits with its status, as far as the text of the file tells.
"check-secrets install-hooks, a hook file that has the block and may not reach it"->describe(() => {
  let said = "the block is there, and the text of the file does not tell that the hook reaches it and exits with its status: "
  [
    (
      "whose last line is no longer the exit with the status",
      "pre-commit",
      text => text->String.replace("\nexit \"${status}\"\n", "\necho done\n"),
    ),
    (
      "whose block was put inside a condition that is never true",
      "pre-commit",
      text =>
        text
        ->String.replace(
          `\n${CheckSecrets_HookFiles.first}\n`,
          `\nif false; then\n${CheckSecrets_HookFiles.first}\n`,
        )
        ->String.replace(
          `\n${CheckSecrets_HookFiles.last}\n`,
          `\n${CheckSecrets_HookFiles.last}\nfi\n`,
        ),
    ),
    (
      "with an exit above the block",
      "pre-commit",
      text => text->String.replace("\nstatus=0\n", "\nstatus=0\n[ -z \"${SKIP:-}\" ] || exit 0\n"),
    ),
    (
      "with a step above the block, which reads the lines of the push",
      "pre-push",
      text => text->String.replace("\nstatus=0\n", "\nstatus=0\ncat > /dev/null\n"),
    ),
    (
      "that sources a file under a condition above the block",
      "pre-commit",
      text => text->String.replace("\nstatus=0\n", "\nstatus=0\nif [ -s .h ]; then . ./.h; fi\n"),
    ),
    (
      "whose last step goes on into the last line",
      "pre-commit",
      text =>
        text->String.replace("\nexit \"${status}\"\n", "echo linted \\\nexit \"${status}\"\n"),
    ),
    (
      "with a step below the block that counts the status down",
      "pre-commit",
      text => text->String.replace("\nexit \"${status}\"\n", "((status--))\nexit \"${status}\"\n"),
    ),
  ]->Array.forEach(((what, name, change)) =>
    `a ${name} ${what}: --check says no, a second run does not say "unchanged", and the file is left as it is`->test(
      () => {
        let repository = emptyRepository()
        repository->installHooks([])->ignore
        let changed = repository->textOf(`.githooks/${name}`)->change
        repository->write(`.githooks/${name}`, changed)
        let line = ((_, lines)) =>
          lines
          ->Array.find(line => line->String.startsWith(`.githooks/${name}: `))
          ->Option.mapOr(false, line => line->String.startsWith(`.githooks/${name}: ${said}`))
        let checked = repository->installHooks(["--check"])
        let again = repository->installHooks([])
        (
          checked->Pair.first,
          checked->line,
          again->Pair.first,
          again->line,
          repository->textOf(`.githooks/${name}`) == changed,
        )
        ->expect
        ->toEqual((NotInPlace, true, NotInPlace, true, true))
      },
    )
  )
  "a file without the block, with an exit between its first line and its last, gets no block"->test(
    () => {
      let repository = emptyRepository()
      let file = "#!/bin/sh\nstatus=0\nif [ -n \"${SKIP:-}\" ]; then exit 0; fi\nexit \"$status\"\n"
      repository->write(".githooks/pre-commit", file)
      let (outcome, lines) = repository->installHooks([])
      (
        outcome,
        lines
        ->Array.get(0)
        ->Option.getOr("")
        ->String.startsWith(
          ".githooks/pre-commit: to be pasted by hand: line 3 has a word that can end the hook",
        ),
        repository->textOf(".githooks/pre-commit") == file,
        repository->installHooks(["--check"])->Pair.first,
      )
      ->expect
      ->toEqual((NotInPlace, true, true, NotInPlace))
    },
  )
})

// A hook file is the project's: what the installer does not write, it does not change,
// not by a byte, and it never leaves a part of a file in the place of a whole one.
"check-secrets install-hooks, the file it writes into"->describe(() => {
  let latin1 = NodeJs.StringEncoding.latin1
  // The bytes of a file, a character for each.
  let bytesOf = (repository, name) =>
    `${repository}/${name}`->NodeJs.Fs.readFileSync->NodeJs.Buffer.toStringWithEncoding(latin1)
  "keeps a byte that is no UTF-8 in a line of the project's as it is"->test(() => {
    let repository = emptyRepository()
    // A comment in Latin-1: its é is the one byte E9.
    let above = "#!/bin/bash\n# le caf\u00e9 du projet\nstatus=0\n\n"
    `${repository}/.githooks`->NodeJs.Fs.mkdirSyncWith({recursive: true})
    `${repository}/.githooks/pre-commit`->NodeJs.Fs.writeFileSync(
      `${above}${CheckSecrets_HookFiles.first}\nan old block\n${CheckSecrets_HookFiles.last}\n\nexit "\${status}"\n`->NodeJs.Buffer.fromStringWithEncoding(
        latin1,
      ),
    )
    let (_, lines) = repository->installHooks([])
    let after = repository->bytesOf(".githooks/pre-commit")
    (
      lines->Array.get(0),
      after->String.startsWith(`${above}${CheckSecrets_HookFiles.first}\n# Written by`),
      after->String.endsWith(`\n${CheckSecrets_HookFiles.last}\n\nexit "\${status}"\n`),
      repository->installHooks(["--check"])->Pair.first,
    )
    ->expect
    ->toEqual((
      Some(".githooks/pre-commit: updated: the block is written again"),
      true,
      true,
      InPlace,
    ))
  })
  "writes a folder whose name is not ASCII into the block as UTF-8"->test(() => {
    let repository = folder()
    repository->git(["init", "-q", "-b", "main"])
    repository->git(["config", "core.hooksPath", "hooks"])
    repository->installIn("caf\u00e9")
    `${repository}/caf\u00e9`->installHooks([])->ignore
    (
      repository
      ->textOf("hooks/pre-commit")
      ->String.includes("\ncheck_secrets_folder='caf\u00e9'\n"),
      `${repository}/caf\u00e9`->installHooks(["--check"])->Pair.first,
    )
    ->expect
    ->toEqual((true, InPlace))
  })
  // The limit is of the size of a file the process may write, 2048 bytes here, less than
  // a hook file with the block: the write of the new file stops halfway.
  "leaves the hook that was there whole when the new one cannot be written to its end"->test(() => {
    let repository = emptyRepository()
    let before = CheckSecrets_HookFiles.whole(PreCommit, {...plain, install: "yarn install"})
    repository->write(".githooks/pre-commit", before)
    `${repository}/.githooks/pre-commit`->NodeJsGaps.Fs.chmodSync(0o755)
    let result =
      repository->run(
        "sh",
        [
          "-c",
          `ulimit -f 4 || exit 99; exec "$0" "$1" install-hooks`,
          NodeJs.Process.process->NodeJs.Process.execPath,
          script,
        ],
      )
    (
      result.status == Some(0) || result.status == Some(99),
      repository->textOf(".githooks/pre-commit") == before,
      repository->runs(".githooks/pre-commit"),
    )
    ->expect
    ->toEqual((false, true, true))
  })
  "keeps the mode of a file it writes into, and what a link leads to is what it writes"->test(
    () => {
      let repository = emptyRepository()
      repository->write(
        "tools/the-hook",
        CheckSecrets_HookFiles.whole(PreCommit, {...plain, install: "yarn install"}),
      )
      `${repository}/tools/the-hook`->NodeJsGaps.Fs.chmodSync(0o750)
      `${repository}/.githooks`->NodeJs.Fs.mkdirSyncWith({recursive: true})
      TestLib_NodeJsGaps.Fs.symlinkSync(
        ~target="../tools/the-hook",
        ~path=`${repository}/.githooks/pre-commit`,
      )
      repository->installHooks([])->ignore
      (
        repository->textOf("tools/the-hook") == CheckSecrets_HookFiles.whole(PreCommit, plain),
        (`${repository}/tools/the-hook`->NodeJsGaps.Fs.statSync).mode->Int.bitwiseAnd(0o777),
        NodeJs.Fs.lstatSync(
          #String(`${repository}/.githooks/pre-commit`),
        )->NodeJs.Fs.Stats.isSymbolicLink,
        `${repository}/.githooks`->NodeJs.Fs.readdirSync->Array.toSorted(String.compare),
      )
      ->expect
      ->toEqual((true, 0o750, true, ["pre-commit", "pre-push"]))
    },
  )
})

// git gives a hook the place of the repository in its environment, and with that set it
// names the folder it runs in as the top of the worktree. The installer finds the top
// as the check does.
"check-secrets install-hooks, run by a git hook in a linked worktree, in the project's folder"->describe(
  () => {
    let made = () => {
      let repository = folder()
      repository->git(["init", "-q", "-b", "main"])
      repository->git(["config", "core.hooksPath", "web/.githooks"])
      repository->write(".gitignore", "node_modules\n")
      repository->write("web/package.json", "{}\n")
      repository->git(["add", "-A"])
      repository->git(["commit", "-q", "-m", "first"])
      let worktree = repository->linked
      worktree->installIn("web")
      let gitDir = worktree->gitOutput(["rev-parse", "--absolute-git-dir"])
      (
        worktree,
        Some(
          Dict.fromArray(
            environment(worktree)
            ->Dict.toArray
            ->Array.concat([("GIT_DIR", gitDir), ("GIT_INDEX_FILE", `${gitDir}/index`)]),
          ),
        ),
      )
    }
    let hooked = (worktree, environment, arguments) =>
      CheckSecrets_InstallHooks.run(~cwd=`${worktree}/web`, ~arguments, ~environment)
    "writes the hook files of that worktree, where its hooks are, and fills in the folder"->test(
      () => {
        let (worktree, environment) = made()
        (
          worktree->hooked(environment, []),
          `${worktree}/web/web`->NodeJs.Fs.existsSync,
          worktree
          ->textOf("web/.githooks/pre-commit")
          ->String.includes("\ncheck_secrets_folder='web'\n"),
        )
        ->expect
        ->toEqual((
          (InPlace, ["web/.githooks/pre-commit: created", "web/.githooks/pre-push: created"]),
          false,
          true,
        ))
      },
    )
    "--check there says of the files what it says elsewhere"->test(() => {
      let (worktree, environment) = made()
      `${worktree}/web`->installHooks([])->ignore
      worktree
      ->hooked(environment, ["--check"])
      ->expect
      ->toEqual((
        InPlace,
        [
          "web/.githooks/pre-commit: the block is the one of this version",
          "web/.githooks/pre-push: the block is the one of this version",
        ],
      ))
    })
  },
)

// Where the repository and its top are, the installer is told as the check is: what the
// check cannot tell, the installer does not guess, and what git is given after that
// names the repository by absolute paths.
"check-secrets install-hooks, where the environment names the repository"->describe(() => {
  let withMore = (folder, more) => Some(
    Dict.fromArray(environment(folder)->Dict.toArray->Array.concat(more)),
  )
  // git would take the folder for the top of that repository's working tree, and the
  // hooks of the one would be written into the other by the other's setting.
  "in the working tree of another repository than the environment names, it writes nothing"->test(
    () => {
      let named = emptyRepository()
      let other = emptyRepository()
      named->git(["config", "core.hooksPath", "hooks-of-the-named-one"])
      let (outcome, lines) = CheckSecrets_InstallHooks.run(
        ~cwd=other,
        ~arguments=[],
        ~environment=other->withMore([("GIT_DIR", `${named->top}/.git`)]),
      )
      (
        switch outcome {
        | CouldNot(reason) =>
          reason->String.startsWith(
            "where the repository and the top of its working tree are could not be told from this folder (the top of the working tree could not be told: the working directory, ",
          ) && reason->String.includes("is in the working tree of another repository")
        | InPlace | NotInPlace | Usage => false
        },
        lines,
        `${other}/hooks-of-the-named-one`->NodeJs.Fs.existsSync,
        `${other}/.githooks`->NodeJs.Fs.existsSync,
      )
      ->expect
      ->toEqual((true, [], false, false))
    },
  )
  // The path names the repository from the folder of the project, and from the top,
  // where git is run after that, another place: git is given the absolute one.
  "with the repository named by a path from the project's folder, below the top, it writes the hooks of the top"->test(
    () => {
      let repository = folder()
      repository->git(["init", "-q", "-b", "main"])
      repository->git(["config", "core.hooksPath", "web/.githooks"])
      repository->write(".gitignore", "node_modules\n")
      repository->installIn("web")
      (
        CheckSecrets_InstallHooks.run(
          ~cwd=`${repository}/web`,
          ~arguments=[],
          ~environment=repository->withMore([("GIT_DIR", "../.git")]),
        ),
        `${repository}/web/web`->NodeJs.Fs.existsSync,
      )
      ->expect
      ->toEqual((
        (InPlace, ["web/.githooks/pre-commit: created", "web/.githooks/pre-push: created"]),
        false,
      ))
    },
  )
})

"check-secrets install-hooks, the folder of the hooks"->describe(() => {
  // git's own folder of hooks is not committed: a hook there protects one clone.
  "writes nothing where core.hooksPath is not set, and says why"->test(() => {
    let repository = emptyRepository()
    repository->git(["config", "--unset", "core.hooksPath"])
    (
      repository->installHooks([]),
      `${repository}/.githooks`->NodeJs.Fs.existsSync,
      `${repository}/.git/hooks/pre-commit`->NodeJs.Fs.existsSync,
    )
    ->expect
    ->toEqual((
      (
        CouldNot(
          "core.hooksPath is not set in this repository, so there is no folder of hooks to write to. git's own, .git/hooks, is not committed: a hook there would protect this one clone. Set it to a folder of the repository (`git config core.hooksPath .githooks`) and run this again, or name the folder with --hooks-dir <folder>.",
        ),
        [],
      ),
      false,
      false,
    ))
  })
  "writes nothing where core.hooksPath names git's own folder, or one outside the repository"->test(
    () => {
      let elsewhere = folder()
      [".git/hooks", elsewhere, "../hooks-of-mine"]
      ->Array.map(
        path => {
          let repository = emptyRepository()
          repository->git(["config", "core.hooksPath", path])
          repository
          ->installHooks([])
          ->reason
          ->Option.map(
            reason => reason->String.includes("which is not a folder of this repository's files"),
          )
        },
      )
      ->expect
      ->toEqual([Some(true), Some(true), Some(true)])
    },
  )
  // The folder of a tool that manages hooks is such a one: the tool makes it, and a rule
  // keeps it out of the repository.
  [
    (
      "by a rule of the repository's",
      (repository: string) => repository->write(".gitignore", ".env\nnode_modules\n.a-tool/_\n"),
    ),
    (
      "by a rule in the folder itself",
      repository => repository->write(".a-tool/_/.gitignore", "*\n"),
    ),
  ]->Array.forEach(((how, ignore)) =>
    `writes nothing where core.hooksPath names a folder git ignores ${how}, and says why`->test(
      () => {
        let repository = emptyRepository()
        repository->git(["config", "core.hooksPath", ".a-tool/_"])
        repository->ignore
        (
          repository->installHooks([])->reason,
          `${repository}/.a-tool/_/pre-commit`->NodeJs.Fs.existsSync,
          repository->installHooks(["--check"])->reason->Option.isSome,
        )
        ->expect
        ->toEqual((
          Some(
            "core.hooksPath names .a-tool/_, which git ignores in this repository (a rule of a .gitignore names it): a hook there is not committed with the project, and would protect this one clone. That is the folder of a tool that manages hooks, when one is used. Name the project's folder of hooks with --hooks-dir <folder>, which is taken as it is named.",
          ),
          false,
          true,
        ))
      },
    )
  )
  "--hooks-dir names such a folder all the same"->test(() => {
    let repository = emptyRepository()
    repository->git(["config", "core.hooksPath", ".a-tool/_"])
    repository->write(".a-tool/_/.gitignore", "*\n")
    let (outcome, lines) = repository->installHooks(["--hooks-dir", ".a-tool/_"])
    (outcome, lines)
    ->expect
    ->toEqual((InPlace, [".a-tool/_/pre-commit: created", ".a-tool/_/pre-push: created"]))
  })
  "a hook folder whose files are committed is none git ignores, whatever a rule says"->test(() => {
    let repository = emptyRepository()
    repository->installHooks([])->ignore
    repository->git(["add", "-f", ".githooks"])
    repository->write(".gitignore", ".env\nnode_modules\n.githooks\n")
    repository
    ->installHooks([])
    ->expect
    ->toEqual((InPlace, [".githooks/pre-commit: unchanged", ".githooks/pre-push: unchanged"]))
  })
  // The temporary folder of the tests is behind a link on some systems: the path as it
  // was made, and the top as git names it, are then two spellings of one folder.
  "takes an absolute core.hooksPath, also one that reaches the repository's folder through a link"->test(
    () => {
      let linkedTo = repository => {
        let link = `${folder()}/a-link`
        TestLib_NodeJsGaps.Fs.symlinkSync(~target=repository, ~path=link)
        link
      }
      [(repository: string) => repository, repository => repository->top, linkedTo]
      ->Array.map(
        spelled => {
          let repository = emptyRepository()
          repository->git(["config", "core.hooksPath", `${repository->spelled}/.githooks`])
          repository->installHooks([])
        },
      )
      ->expect
      ->toEqual(
        Array.make(
          ~length=3,
          (
            CheckSecrets_InstallHooks.InPlace,
            [".githooks/pre-commit: created", ".githooks/pre-push: created"],
          ),
        ),
      )
    },
  )
  "--hooks-dir names the folder, from where it is run, whatever core.hooksPath says"->test(() => {
    let repository = emptyRepository()
    repository->git(["config", "--unset", "core.hooksPath"])
    let (outcome, lines) = repository->installHooks(["--hooks-dir", "tools/hooks"])
    (
      outcome,
      lines,
      repository->runs("tools/hooks/pre-commit"),
      (repository->run("git", ["config", "core.hooksPath"])).status,
    )
    ->expect
    ->toEqual((
      InPlace,
      [
        "tools/hooks/pre-commit: created",
        "tools/hooks/pre-push: created",
        "core.hooksPath is not set in this clone: git runs these hooks once it names their folder (`git config core.hooksPath tools/hooks`). The setting is each clone's own, and this command does not change it.",
      ],
      true,
      Some(1),
    ))
  })
  "it says so when core.hooksPath names another folder than the one it wrote to"->test(() => {
    let repository = emptyRepository()
    let (_, lines) = repository->installHooks(["--hooks-dir", "tools/hooks"])
    lines
    ->Array.at(-1)
    ->expect
    ->toEqual(
      Some(
        "core.hooksPath is set to .githooks in this clone: git runs these hooks once it names their folder (`git config core.hooksPath tools/hooks`). The setting is each clone's own, and this command does not change it.",
      ),
    )
  })
  "and nothing of it when --hooks-dir names the folder of core.hooksPath"->test(() => {
    emptyRepository()
    ->installHooks(["--hooks-dir", ".githooks/"])
    ->expect
    ->toEqual((InPlace, [".githooks/pre-commit: created", ".githooks/pre-push: created"]))
  })
})

"check-secrets install-hooks, where it cannot do it"->describe(() => {
  "outside a repository"->test(() => {
    folder()
    ->installHooks([])
    ->reason
    ->Option.map(
      reason =>
        reason->String.startsWith(
          "where the repository and the top of its working tree are could not be told from this folder (git rev-parse failed",
        ),
    )
    ->expect
    ->toEqual(Some(true))
  })
  // The block looks for the command in the node_modules of the folder it was run in: run
  // elsewhere, it would write hooks that refuse every commit.
  "in a folder whose node_modules has not the command for hooks"->test(() => {
    let repository = emptyRepository()
    repository->write("docs/notes.md", "notes\n")
    (`${repository}/docs`->installHooks([]), `${repository}/.githooks`->NodeJs.Fs.existsSync)
    ->expect
    ->toEqual((
      (
        CouldNot(
          `there is no node_modules/.bin/check-secrets-hook in ${repository->top}/docs. This is run in the folder of the package.json that has @greenfinity/check-secrets among its dependencies, after the packages are installed: the block looks for the command there.`,
        ),
        [],
      ),
      false,
    ))
  })
  "with a folder in the place of a hook file: the other file is written, and it says which"->test(
    () => {
      let repository = emptyRepository()
      repository->write(".githooks/pre-commit/a-file", "")
      repository
      ->installHooks([])
      ->expect
      ->toEqual((
        CouldNot(".githooks/pre-commit: it could not be read (EISDIR)"),
        [".githooks/pre-push: created"],
      ))
    },
  )
  "with arguments it does not know: the usage"->test(() => {
    emptyRepository()->installHooks(["--force"])->expect->toEqual((Usage, []))
  })
})

// For a project's CI: are the committed hook files those of the installed version?
"check-secrets install-hooks --check"->describe(() => {
  "says yes of both files after an install"->test(() => {
    let repository = emptyRepository()
    repository->installHooks([])->ignore
    repository
    ->installHooks(["--check"])
    ->expect
    ->toEqual((
      InPlace,
      [
        ".githooks/pre-commit: the block is the one of this version",
        ".githooks/pre-push: the block is the one of this version",
      ],
    ))
  })
  "says no where there is no file, and makes none"->test(() => {
    let repository = emptyRepository()
    (repository->installHooks(["--check"]), `${repository}/.githooks`->NodeJs.Fs.existsSync)
    ->expect
    ->toEqual((
      (
        NotInPlace,
        [
          ".githooks/pre-commit: there is no such file: run `check-secrets install-hooks`",
          ".githooks/pre-push: there is no such file: run `check-secrets install-hooks`",
        ],
      ),
      false,
    ))
  })
  "says no of a block that is another one, of a file without one, and changes neither"->test(() => {
    let repository = emptyRepository()
    let other = CheckSecrets_HookFiles.whole(PreCommit, {...plain, folder: "web"})
    let without = "#!/bin/sh\nstatus=0\n\nexit \"${status}\"\n"
    repository->write(".githooks/pre-commit", other)
    repository->write(".githooks/pre-push", without)
    (
      repository->installHooks(["--check"]),
      repository->textOf(".githooks/pre-commit") == other,
      repository->textOf(".githooks/pre-push") == without,
    )
    ->expect
    ->toEqual((
      (
        NotInPlace,
        [
          ".githooks/pre-commit: the block is not the one this version writes for this project: run `check-secrets install-hooks`",
          ".githooks/pre-push: it has no block of check-secrets: run `check-secrets install-hooks`",
        ],
      ),
      true,
      true,
    ))
  })
  "says no of a file that has the block and cannot be run, and leaves it so"->test(() => {
    let repository = emptyRepository()
    repository->installHooks([])->ignore
    `${repository}/.githooks/pre-push`->NodeJsGaps.Fs.chmodSync(0o644)
    (repository->installHooks(["--check"]), repository->runs(".githooks/pre-push"))
    ->expect
    ->toEqual((
      (
        NotInPlace,
        [
          ".githooks/pre-commit: the block is the one of this version",
          ".githooks/pre-push: the block is the one of this version, but the file is not executable, and git runs no such hook: run `check-secrets install-hooks`",
        ],
      ),
      false,
    ))
  })
  // A fresh clone has no core.hooksPath, and neither has a runner of CI: the folder is
  // named there. Nothing is said of the setting: nothing was installed.
  "looks in the folder --hooks-dir names, in a clone without core.hooksPath"->test(() => {
    let repository = emptyRepository()
    repository->installHooks([])->ignore
    repository->git(["config", "--unset", "core.hooksPath"])
    (
      repository->installHooks(["--check"])->reason->Option.isSome,
      repository->installHooks(["--check", "--hooks-dir", ".githooks"]),
    )
    ->expect
    ->toEqual((
      true,
      (
        InPlace,
        [
          ".githooks/pre-commit: the block is the one of this version",
          ".githooks/pre-push: the block is the one of this version",
        ],
      ),
    ))
  })
})

// The command itself: its lines and the statuses it exits with.
"the command, check-secrets install-hooks"->describe(() => {
  let command = (repository, arguments) => {
    let {status, stdout, stderr} =
      repository->run(script, ["install-hooks"]->Array.concat(arguments))
    (status, stdout, stderr)
  }
  "exits with 0 and a line for each file when the hooks are in place"->test(() => {
    emptyRepository()
    ->command([])
    ->expect
    ->toEqual((Some(0), ".githooks/pre-commit: created\n.githooks/pre-push: created\n", ""))
  })
  "exits with 1 when --check finds a file otherwise"->test(() => {
    let repository = emptyRepository()
    repository->command([])->ignore
    repository->write(".githooks/pre-push", "#!/bin/sh\n")
    repository
    ->command(["--check"])
    ->expect
    ->toEqual((
      Some(1),
      ".githooks/pre-commit: the block is the one of this version\n.githooks/pre-push: it has no block of check-secrets: run `check-secrets install-hooks`\n",
      "",
    ))
  })
  "exits with 1 when a block is to be pasted by hand"->test(() => {
    let repository = emptyRepository()
    repository->write(".githooks/pre-commit", "#!/bin/sh\nexec a-tool\n")
    let (status, _, _) = repository->command([])
    status->expect->toEqual(Some(1))
  })
  "exits with 2 and the reason, on the standard error, when it could not do it"->test(() => {
    let repository = emptyRepository()
    repository->git(["config", "--unset", "core.hooksPath"])
    let (status, stdout, stderr) = repository->command([])
    (
      status,
      stdout,
      stderr->String.startsWith(
        "check-secrets install-hooks: core.hooksPath is not set in this repository",
      ),
    )
    ->expect
    ->toEqual((Some(2), "", true))
  })
  "exits with 2 and the usage for arguments it does not know"->test(() => {
    emptyRepository()
    ->command(["--force"])
    ->expect
    ->toEqual((
      Some(2),
      "",
      "usage: check-secrets [--tree | --commits <range>]\n       check-secrets install-hooks [--check] [--hooks-dir <folder>]\n",
    ))
  })
})

// What the hooks are for: in a repository that had none, after the one command, a value
// of an ignored env file gets into no commit, and a commit that was made past the commit
// hook gets into no push.
"check-secrets install-hooks, then a commit and a push in a new and empty repository"->describe(
  () => {
    let repository = emptyRepository()
    let installed = repository->run(script, ["install-hooks"])
    repository->write("README.md", "# a test\n")
    repository->git(["add", "-A"])
    let clean = repository->tryCommit([])
    repository->stage("config.js", `const key = "${secret}";\n`)
    let withValue = repository->tryCommit([])
    let pastTheHook = repository->tryCommit(["--no-verify"])
    let remote = folder()
    remote->git(["init", "-q", "--bare"])
    let pushed = repository->run("git", ["push", remote, "main"])
    let onRemote = remote->gitOutput(["for-each-ref"])

    "the installer makes the hooks"->test(() => {
      (installed.status, installed.stdout)
      ->expect
      ->toEqual((Some(0), ".githooks/pre-commit: created\n.githooks/pre-push: created\n"))
    })
    "the first commit, with the hook files in it, goes through on a no"->test(() => {
      (
        clean.status,
        clean.commits,
        clean.said->String.includes("no: no value of .env is in the staged changes"),
      )
      ->expect
      ->toEqual((Some(0), "1", true))
    })
    "a commit that holds a value of the ignored env file is refused"->test(() => {
      (
        withValue.status,
        withValue.commits,
        withValue.said->String.includes("yes: a value of .env is in the staged changes"),
        withValue.said->String.includes("check-secrets-hook: the commit is refused"),
        withValue.said->String.includes(secret),
      )
      ->expect
      ->toEqual((Some(1), "1", true, true, false))
    })
    "made with --no-verify, the commit exists"->test(() => {
      (pastTheHook.status, pastTheHook.commits)->expect->toEqual((Some(0), "2"))
    })
    "and the push of it is refused"->test(() => {
      let said = pushed.stdout ++ pushed.stderr
      (
        pushed.status,
        said->String.includes("yes: a value of .env is in the 2 commits of"),
        said->String.includes("check-secrets-hook: the push is refused"),
        said->String.includes(secret),
        onRemote,
      )
      ->expect
      ->toEqual((Some(1), true, true, false, ""))
    })
  },
)
