// Where the env files are that the command reads: in folders below the repository root,
// committed or not, and, for a linked worktree, in the main worktree of its repository.
// The command, bin/check-secrets.mjs, is run on small git repositories made for the test
// (TestLib_Repository), with made-up values in made-up env files; the linked worktrees are
// made with `git worktree add`, and the hooks are run by git itself, with the environment
// it gives a hook. The tests run from the repository root, after a build, as those of
// CheckSecrets_vitest.
open Vitest
open Expect
open TestLib_Repository

afterAll(cleanUp)

let second = "made-up-second-9876543210"
let third = "made-up-third-5555555555"

// Not a secret: the value of an env file that is committed on purpose.
let known = "made-up-public-setting"

// What the command printed, trimmed, and how it ended.
let said = (repository, args) => {
  let {status, output} = repository->check(args)
  (status, output->String.trim)
}

// A repository with one commit: these files, and a .gitignore of this text. Then the env
// files of these names and texts are written, and left as they are.
let repositoryFrom = (~ignore, ~committed, ~written) => {
  let repository = folder()
  repository->git(["init", "-q", "-b", "main"])
  repository->write(".gitignore", ignore)
  repository->write("README.md", "# a test\n")
  committed->Array.forEach(((name, text)) => repository->write(name, text))
  repository->git(["add", "-A"])
  repository->git(["commit", "-q", "-m", "first"])
  written->Array.forEach(((name, text)) => repository->write(name, text))
  repository
}

// A monorepo: no env file at its root, two in a package folder some levels down, one in
// another folder of the root. git ignores all three.
"check-secrets, env files in folders below the repository root"->describe(() => {
  let monorepo = () =>
    repositoryWith([
      ("web/packages/site/.env.local", `KEY=${secret}\n`),
      ("web/packages/site/.env.production.local", `KEY=${second}\n`),
      ("service/.env", `KEY=${third}\n`),
    ])
  let named = "service/.env, web/packages/site/.env.local, web/packages/site/.env.production.local"

  "finds in the staged changes a value of an env file in a package folder"->test(() => {
    let repository = monorepo()
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds in the tracked files a value of a second env file of that folder"->test(() => {
    let repository = monorepo()
    repository->commit("config.js", `const key = "${second}";\n`)
    repository->answer(["--tree"])->expect->toEqual((Some(1), "yes"))
  })
  "finds in a range of commits a value of an env file in another folder of the root"->test(() => {
    let repository = monorepo()
    repository->commit("config.js", `const key = "${third}";\n`)
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual((Some(1), "yes"))
  })
  "names the files it read by their paths from the root"->test(() => {
    let repository = monorepo()
    repository->stage("config.js", `const key = "another";\n`)
    repository
    ->said([])
    ->expect
    ->toEqual((Some(0), `no: no value of ${named} is in the staged changes`))
  })
  // yarn runs a script in the folder of its package.json, which may be below the root.
  "reads the env files of the whole repository when it is run in a package folder"->test(() => {
    let repository = monorepo()
    repository->stage("service/config.py", `key = "${secret}"\n`)
    `${repository}/service`->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "names them from the root when it is run in a package folder"->test(() => {
    let repository = monorepo()
    repository->stage("service/config.py", `key = "another"\n`)
    `${repository}/service`
    ->said([])
    ->expect
    ->toEqual((Some(0), `no: no value of ${named} is in the staged changes`))
  })
  "reads an env file in a folder that has no tracked file yet"->test(() => {
    let repository = repositoryWith([("packages/new/.env.local", `KEY=${secret}\n`)])
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "does not read .env.example in a package folder"->test(() => {
    let repository = repositoryWith([("packages/web/.env.example", `KEY=${secret}\n`)])
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(0), "nothing was looked for"))
  })
  // What is in such a folder was installed or built: a package that ships an env file, a
  // build that copies a committed one.
  "does not look into a folder git ignores as a whole, node_modules for one"->test(() => {
    let repository = repositoryFrom(
      ~ignore=".env\n.env.*\nnode_modules/\n",
      ~committed=[],
      ~written=[("node_modules/a-package/.env", `KEY=${secret}\n`)],
    )
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(0), "nothing was looked for"))
  })
  // The same folder, kept out of git by a rule that names its env files and not the folder
  // itself: git lists them one by one.
  "reads an env file that a rule ignores by its name, in a folder of nothing else"->test(() => {
    let repository = repositoryFrom(
      ~ignore=".a-tool/.env*\n",
      ~committed=[],
      ~written=[(".a-tool/.env.production.local", `KEY=${secret}\n`)],
    )
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "does not read one in a folder of its own that is ignored as a whole"->test(() => {
    let repository = repositoryFrom(
      ~ignore=".a-tool/\n",
      ~committed=[],
      ~written=[(".a-tool/.env.production.local", `KEY=${secret}\n`)],
    )
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(0), "nothing was looked for"))
  })
  "exits 2 when an env file in a package folder cannot be read"->test(() => {
    let repository = monorepo()
    repository->stage("config.js", `const key = "another";\n`)
    // A folder in the file's place.
    `${repository}/service/.env.local`->NodeJs.Fs.mkdirSync
    let {status, output} = repository->check([])
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
})

// A repository that commits the env files of its modes on purpose, and keeps out of git
// the local ones only.
"check-secrets, an env file that is committed is no secret"->describe(() => {
  let committing = (~written) =>
    repositoryFrom(
      ~ignore=".env*.local\n",
      ~committed=[
        (".env.development", `SETTING=${known}-development\n`),
        (".env.production", `SETTING=${known}-production\n`),
        (".env.test", `SETTING=${known}-test\n`),
        ("packages/web/.env.production", `SETTING=${known}-web\n`),
      ],
      ~written,
    )

  // Their values are in the tracked files by definition: in the env files themselves.
  "says that nothing was looked for when every env file is committed"->test(() => {
    committing(~written=[])
    ->answer(["--tree"])
    ->expect
    ->toEqual((Some(0), "nothing was looked for"))
  })
  "says no for the tracked files, and names the one env file that is not committed"->test(() => {
    committing(~written=[(".env.local", `KEY=${secret}\n`)])
    ->said(["--tree"])
    ->expect
    ->toEqual((
      Some(0),
      "no: no value of .env.local is in the tracked files and the staged changes",
    ))
  })
  "still finds in the tracked files a value of the one that is not committed"->test(() => {
    let repository = committing(~written=[("packages/web/.env.local", `KEY=${secret}\n`)])
    repository->commit("config.js", `const key = "${secret}";\n`)
    repository->answer(["--tree"])->expect->toEqual((Some(1), "yes"))
  })
  "says no to staged changes that hold a value of a committed env file"->test(() => {
    let repository = committing(~written=[(".env.local", `KEY=${secret}\n`)])
    repository->stage("config.js", `const setting = "${known}-production";\n`)
    repository->answer([])->expect->toEqual((Some(0), "no"))
  })
  "says no to a commit that changes a committed env file"->test(() => {
    let repository = committing(~written=[(".env.local", `KEY=${secret}\n`)])
    repository->commit(".env.production", `SETTING=${known}-changed\n`)
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual((Some(0), "no"))
  })
  "does not read an env file that is committed though a rule ignores it"->test(() => {
    let repository = repositoryFrom(~ignore=".env\n.env.*\n", ~committed=[], ~written=[])
    repository->write(".env.production", `SETTING=${known}-production\n`)
    repository->git(["add", "-f", ".env.production"])
    repository->git(["commit", "-q", "-m", "an env file, on purpose"])
    repository->answer(["--tree"])->expect->toEqual((Some(0), "nothing was looked for"))
  })
  "says in its reason that a committed env file is not read"->test(() => {
    let repository = committing(~written=[])
    repository
    ->said([])
    ->expect
    ->toEqual((
      Some(0),
      `nothing was looked for: there is no .env or .env.* to read in ${repository->top} (.env.example is not read, nor an env file that is committed)`,
    ))
  })

  // Not committed yet: the commit that would bring an env file in is the one to stop.
  "reads an env file that is staged for its first commit, against the rule that ignores it"->test(
    () => {
      let repository = repository()
      repository->git(["add", "-f", ".env.local"])
      repository->answer([])->expect->toEqual((Some(1), "yes"))
    },
  )
  "reads an env file that no rule ignores, staged with all the rest"->test(() => {
    let repository = repositoryFrom(
      ~ignore="node_modules/\n",
      ~committed=[],
      ~written=[(".env.local", `KEY=${secret}\n`)],
    )
    repository->git(["add", "-A"])
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "reads an env file that no rule ignores, before it is added"->test(() => {
    let repository = repositoryFrom(
      ~ignore="node_modules/\n",
      ~committed=[],
      ~written=[(".env.local", `KEY=${secret}\n`)],
    )
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
})

// A linked worktree (git worktree add) is a second checkout of the tracked files: the env
// files, which git ignores, are in the main worktree only.
"check-secrets in a linked worktree"->describe(() => {
  // The main worktree, with an env file at its root and one in a package folder.
  let main = () =>
    repositoryWith([
      (".env.local", `KEY=${secret}\n`),
      ("packages/web/.env.local", `KEY=${second}\n`),
    ])
  let ofMain = main => `.env.local, packages/web/.env.local of the main worktree (${main->top})`

  "finds in the staged changes a value of the main worktree's .env.local"->test(() => {
    let worktree = main()->linked
    worktree->stage("config.js", `const key = "${secret}";\n`)
    worktree->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds a value of an env file in a package folder of the main worktree"->test(() => {
    let worktree = main()->linked
    worktree->stage("config.js", `const key = "${second}";\n`)
    worktree->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds one in the tracked files of the linked worktree"->test(() => {
    let worktree = main()->linked
    worktree->commit("config.js", `const key = "${secret}";\n`)
    worktree->answer(["--tree"])->expect->toEqual((Some(1), "yes"))
  })
  "finds one in the commits of the linked worktree's branch"->test(() => {
    let worktree = main()->linked
    worktree->commit("config.js", `const key = "${second}";\n`)
    worktree->answer(["--commits", "main..HEAD"])->expect->toEqual((Some(1), "yes"))
  })
  "names the files it read as the main worktree's, with where that is"->test(() => {
    let main = main()
    let worktree = main->linked
    worktree->stage("config.js", `const key = "another";\n`)
    worktree
    ->said([])
    ->expect
    ->toEqual((Some(0), `no: no value of ${main->ofMain} is in the staged changes`))
  })
  "names them so in a yes"->test(() => {
    let main = main()
    let worktree = main->linked
    worktree->stage("config.js", `const key = "${secret}";\n`)
    worktree
    ->said([])
    ->expect
    ->toEqual((
      Some(1),
      `yes: a value of ${main->ofMain} is in the staged changes. Do not commit or push it; take it out first.`,
    ))
  })
  "finds them when it is run in a folder below the top of the linked worktree"->test(() => {
    let worktree = main()->linked
    worktree->stage("packages/web/config.js", `const key = "${secret}";\n`)
    `${worktree}/packages/web`->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "reads an env file of the linked worktree itself as well"->test(() => {
    let worktree = main()->linked
    worktree->write(".env.test.local", `KEY=${third}\n`)
    worktree->stage("config.js", `const key = "${third}";\n`)
    worktree->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "names the files of the two worktrees apart"->test(() => {
    let main = main()
    let worktree = main->linked
    worktree->write(".env.test.local", `KEY=${third}\n`)
    worktree->stage("config.js", `const key = "another";\n`)
    worktree
    ->said([])
    ->expect
    ->toEqual((
      Some(0),
      `no: no value of .env.test.local of this worktree and ${main->ofMain} is in the staged changes`,
    ))
  })
  "says where it found no env file: in neither worktree"->test(() => {
    let main = repositoryOf(None)
    let worktree = main->linked
    worktree
    ->said([])
    ->expect
    ->toEqual((
      Some(0),
      `nothing was looked for: there is no .env or .env.* to read in ${worktree->top}, nor in the main worktree ${main->top} (.env.example is not read, nor an env file that is committed)`,
    ))
  })
  "reads a linked worktree that is in a folder of the main worktree"->test(() => {
    let main = main()
    let worktree = `${main}/.worktrees/side`
    main->git(["worktree", "add", "-q", "-b", "side", worktree])
    worktree->stage("config.js", `const key = "${second}";\n`)
    worktree->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "answers in the main worktree as before, linked worktrees or not"->test(() => {
    let main = main()
    let worktree = main->linked
    worktree->write(".env.test.local", `KEY=${third}\n`)
    main->stage("config.js", `const key = "another";\n`)
    main
    ->said([])
    ->expect
    ->toEqual((
      Some(0),
      "no: no value of .env.local, packages/web/.env.local is in the staged changes",
    ))
  })

  // No main worktree to read, or none that can be found.
  "exits 2 when the main worktree cannot be found, as with a git folder kept elsewhere"->test(
    () => {
      let main = folder()
      main->git(["init", "-q", "-b", "main", "--separate-git-dir", `${folder()}/repository.git`])
      main->write(".gitignore", ".env\n.env.*\n")
      main->git(["add", "-A"])
      main->git(["commit", "-q", "-m", "first"])
      main->write(".env.local", `KEY=${secret}\n`)
      let worktree = main->linked
      worktree->stage("config.js", `const key = "${secret}";\n`)
      let {status, output} = worktree->check([])
      (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
    },
  )
  // The linked worktree no longer finds its repository: git itself fails there.
  "exits 2 when the main worktree was moved away"->test(() => {
    let main = main()
    let worktree = main->linked
    worktree->stage("config.js", `const key = "${secret}";\n`)
    NodeJs.Fs.renameSync(~from=main, ~to_=`${main}-moved`)
    let {status, output} = worktree->check([])
    NodeJs.Fs.renameSync(~from=`${main}-moved`, ~to_=main)
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
  "reads the worktree's own env files only when the repository is bare and has no main worktree"->test(
    () => {
      let bare = `${folder()}/bare.git`
      repositoryOf(None)->git(["clone", "-q", "--bare", ".", bare])
      let worktree = bare->linked
      worktree->write(".env.local", `KEY=${secret}\n`)
      worktree->stage("config.js", `const key = "another";\n`)
      worktree
      ->said([])
      ->expect
      ->toEqual((Some(0), "no: no value of .env.local is in the staged changes"))
    },
  )
})

// git gives a hook the place of the repository in its environment: in a linked worktree
// GIT_DIR and GIT_INDEX_FILE name that worktree's git folder and its index. The hooks here
// are run by git, for a commit a person would make.
"check-secrets as a pre-commit hook in a linked worktree"->describe(() => {
  let main = () => {
    let main = repositoryWith([
      (".env.local", `KEY=${secret}\n`),
      ("packages/web/.env.local", `KEY=${second}\n`),
    ])
    main->commit("packages/web/index.js", "export {};\n")
    main
  }
  // How git ended, whether the hook said yes, and the commits of the branch after it: 2
  // before the commit that is tried.
  let outcome = ({status, said, commits}: committed) => (
    status,
    said->String.includes(
      "yes: a value of .env.local, packages/web/.env.local of the main worktree",
    ),
    commits,
  )

  "stops the commit of a value of the main worktree's env file"->test(() => {
    let main = main()
    main->hook(hooked)
    let worktree = main->linked
    worktree->stage("config.js", `const key = "${secret}";\n`)
    worktree->tryCommit([])->outcome->expect->toEqual((Some(1), true, "2"))
  })
  "lets a commit without a value through, and says what it looked for"->test(() => {
    let main = main()
    main->hook(hooked)
    let worktree = main->linked
    worktree->stage("config.js", `const key = "another";\n`)
    let {status, said, commits} = worktree->tryCommit([])
    (
      status,
      said->String.includes(
        `no: no value of .env.local, packages/web/.env.local of the main worktree (${main->top}) is in the staged changes`,
      ),
      commits,
    )
    ->expect
    ->toEqual((Some(0), true, "3"))
  })
  // git commit -a commits from an index of its own, which it names to the hook.
  "stops a commit -a of a value that was not staged"->test(() => {
    let main = main()
    main->hook(hooked)
    let worktree = main->linked
    worktree->write("packages/web/index.js", `export const key = "${second}";\n`)
    worktree->tryCommit(["-a"])->outcome->expect->toEqual((Some(1), true, "2"))
  })
  // The package.json of a monorepo may be below the root: its hook changes into that
  // folder before it runs a script there. git then takes that folder for the top of the
  // worktree, as long as the hook's GIT_DIR is all it goes by.
  "stops the commit when the hook has changed into a package folder"->test(() => {
    let main = main()
    main->hook(`cd packages/web && ${hooked}`)
    let worktree = main->linked
    worktree->stage("config.js", `const key = "${secret}";\n`)
    worktree->tryCommit([])->outcome->expect->toEqual((Some(1), true, "2"))
  })
  "reads the tracked files from the top when such a hook runs --tree"->test(() => {
    let main = main()
    let worktree = main->linked
    // Committed before there is a hook: the value is in a tracked file at the root.
    worktree->commit("config.js", `const key = "${secret}";\n`)
    main->hook(`cd packages/web && ${hooked} --tree`)
    worktree->stage("notes.txt", "nothing\n")
    worktree->tryCommit([])->outcome->expect->toEqual((Some(1), true, "3"))
  })
  "stops the commit made from a folder below the top of the linked worktree"->test(() => {
    let main = main()
    main->hook(hooked)
    let worktree = main->linked
    worktree->stage("config.js", `const key = "${second}";\n`)
    `${worktree}/packages/web`->tryCommit([])->outcome->expect->toEqual((Some(1), true, "2"))
  })
  // The index a hook is given is the linked worktree's: the main worktree's env files are
  // listed with the main worktree's own.
  "reads an env file of the main worktree whose name the linked worktree's branch has committed"->test(
    () => {
      let main = repositoryWith([(".env.production", `KEY=${secret}\n`)])
      let worktree = main->linked
      worktree->write(".env.production", `SETTING=${known}\n`)
      worktree->git(["add", "-f", ".env.production"])
      worktree->git(["commit", "-q", "-m", "an env file, on purpose"])
      main->hook(hooked)
      worktree->stage("config.js", `const key = "${secret}";\n`)
      let {status, said, commits} = worktree->tryCommit([])
      (
        status,
        said->String.includes("yes: a value of .env.production of the main worktree"),
        commits,
      )
      ->expect
      ->toEqual((Some(1), true, "2"))
    },
  )
  "stops the commit in the main worktree too, where the env files are its own"->test(() => {
    let main = main()
    main->hook(`cd packages/web && ${hooked}`)
    main->stage("config.js", `const key = "${secret}";\n`)
    let {status, said, commits} = main->tryCommit([])
    (
      status,
      said->String.includes("yes: a value of .env.local, packages/web/.env.local is in"),
      commits,
    )
    ->expect
    ->toEqual((Some(1), true, "2"))
  })
})

// The check called as a function, with the environment a hook has in a linked worktree:
// GIT_DIR names the worktree's git folder, and nothing names its top.
"check-secrets, the top of a linked worktree under a hook's GIT_DIR"->describe(() => {
  let hookEnvironment = worktree =>
    environment(worktree)
    ->Dict.toArray
    ->Array.concat([("GIT_DIR", worktree->gitOutput(["rev-parse", "--absolute-git-dir"]))])
    ->Dict.fromArray
    ->Some
  "is found from a folder below it, and named where no env file is"->testPromise(async () => {
    let main = repositoryOf(None)
    main->commit("packages/web/index.js", "export {};\n")
    let worktree = main->linked

    (
      await CheckSecrets.answer(
        ~cwd=`${worktree}/packages/web`,
        ~arguments=[],
        ~environment=worktree->hookEnvironment,
      )
    )
    ->expect
    ->toEqual(NothingLookedFor(CheckSecrets_Files.noneIn(worktree->top, ~main=main->top)))
  })
  // A GIT_DIR that names another repository than the one of the folder is a person's own
  // setting: git's answer under it stands.
  "is the folder itself when GIT_DIR names a repository the folder is not in"->testPromise(
    async () => {
      let other = repositoryOf(None)
      let outside = folder()

      (
        await CheckSecrets.answer(
          ~cwd=outside,
          ~arguments=[],
          ~environment=environment(outside)
          ->Dict.toArray
          ->Array.concat([("GIT_DIR", `${other}/.git`)])
          ->Dict.fromArray
          ->Some,
        )
      )
      ->expect
      ->toEqual(NothingLookedFor(CheckSecrets_Files.noneIn(outside->NodeJsGaps.Fs.realpathSync)))
    },
  )
})

// The lines and the exits of 0.1.0, for the repository it was made for: the env files at
// the root, git ignores them, none is committed.
"check-secrets, env files at the root and none committed: answered as by 0.1.0"->describe(() => {
  let rooted = () =>
    repositoryWith([(".env", `KEY=${second}\n`), (".env.local", `KEY=${secret}\n`)])
  let advice = "Do not commit or push it; take it out first."
  [
    (
      "yes for the staged changes",
      [],
      repository => repository->stage("config.js", `const key = "${secret}";\n`),
      (Some(1), `yes: a value of .env, .env.local is in the staged changes. ${advice}`),
    ),
    (
      "no for the staged changes",
      [],
      repository => repository->stage("config.js", `const key = "another";\n`),
      (Some(0), "no: no value of .env, .env.local is in the staged changes"),
    ),
    (
      "yes for the tracked files",
      ["--tree"],
      repository => repository->commit("config.js", `const key = "${second}";\n`),
      (
        Some(1),
        `yes: a value of .env, .env.local is in the tracked files and the staged changes. ${advice}`,
      ),
    ),
    (
      "no for the tracked files",
      ["--tree"],
      repository => repository->commit("config.js", `const key = "another";\n`),
      (Some(0), "no: no value of .env, .env.local is in the tracked files and the staged changes"),
    ),
    (
      "yes for a range of commits",
      ["--commits", "HEAD~1..HEAD"],
      repository => repository->commit("config.js", `const key = "${secret}";\n`),
      (Some(1), `yes: a value of .env, .env.local is in the 1 commit of HEAD~1..HEAD. ${advice}`),
    ),
    (
      "no for a range of commits",
      ["--commits", "HEAD~1..HEAD"],
      repository => repository->commit("config.js", `const key = "another";\n`),
      (Some(0), "no: no value of .env, .env.local is in the 1 commit of HEAD~1..HEAD"),
    ),
  ]->Array.forEach(((answer, args, change, expected)) =>
    `${answer}: the same line and exit`->test(
      () => {
        let repository = rooted()
        repository->change
        repository->said(args)->expect->toEqual(expected)
      },
    )
  )
  "nothing was looked for where no value is long enough: the same line and exit"->test(() => {
    repositoryWith([(".env.local", "PORT=8080\n")])
    ->said([])
    ->expect
    ->toEqual((
      Some(0),
      "nothing was looked for: there is no value of 8 characters or more in .env.local",
    ))
  })
})
