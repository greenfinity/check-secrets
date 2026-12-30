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
        ".githooks/pre-commit: to be pasted by hand: it is not of the shape the block is put into: one line `status=0` near its top, and `exit \"${status}\"` as its last line. Where the block goes in such a file is not guessed at. It belongs at the top level of the file (in no function, and before anything that ends the hook: an `exec`, an `exit`), where `status` is what the hook exits with. A file of the shape the block is put into, with the block:",
        ".githooks/pre-push: created",
      ],
      "#!/bin/sh\nexec a-tool run pre-commit\n",
    ))
  })
  "what is to be pasted is printed: a whole file of the frame, with the block"->test(() => {
    let repository = emptyRepository()
    repository->write(".githooks/pre-push", "#!/bin/sh\nstatus=0\n\nexit \"${status}\"\n")
    let (_, lines) = repository->installHooks([])
    lines
    ->Array.get(1)
    ->Option.getOr("")
    ->String.endsWith(
      `, after the lines that read the refs of the push. A file of the shape the block is put into, with the block:\n\n${CheckSecrets_HookFiles.whole(
          PrePush,
          plain,
        )}`,
    )
    ->expect
    ->toBe(true)
  })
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
    ->Option.map(reason => reason->String.startsWith("this is no worktree of a git repository ("))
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
