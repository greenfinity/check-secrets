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

// The same of a "yes": its first line, and below it the lines that say which value is
// meant and where it is (CheckSecrets_Report), as these cases expect them.
let yes = (line, told) => (Some(1), [line]->Array.concat(told)->Array.join("\n"))

// The value of the KEY of this env file, in the first line of a staged config.js: what
// most of the cases here stage.
let keyStaged = file => [`  the value of KEY in ${file}:`, "    staged: config.js, line 1"]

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
  // A folder git ignores as a whole is named by git once, and not walked through: the env
  // files directly in it are read, and nothing deeper. What is deeper was installed or
  // built: a package that ships an env file, a build that copies a committed one.
  "reads an env file directly in a folder that git ignores as a whole"->test(() => {
    let repository = repositoryFrom(
      ~ignore=".a-tool/\n",
      ~committed=[],
      ~written=[(".a-tool/.env.production.local", `KEY=${secret}\n`)],
    )
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository
    ->said([])
    ->expect
    ->toEqual(
      yes(
        "yes: a value of .a-tool/.env.production.local is in the staged changes. Do not commit or push it; take it out first.",
        ".a-tool/.env.production.local"->keyStaged,
      ),
    )
  })
  "does not look deeper into such a folder, node_modules for one"->test(() => {
    let repository = repositoryFrom(
      ~ignore=".env\n.env.*\nnode_modules/\n",
      ~committed=[],
      ~written=[("node_modules/a-package/.env", `KEY=${secret}\n`)],
    )
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(0), "nothing was looked for"))
  })
  "does not look a folder down in a folder of a tool that is ignored as a whole"->test(() => {
    let repository = repositoryFrom(
      ~ignore=".a-tool/\n",
      ~committed=[],
      ~written=[(".a-tool/output/.env.production.local", `KEY=${secret}\n`)],
    )
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(0), "nothing was looked for"))
  })
  // The same folder, kept out of git by a rule that names its env files and not the folder
  // itself: git lists them one by one, at any depth.
  "reads an env file that a rule ignores by its name, a folder down in such a folder"->test(() => {
    let repository = repositoryFrom(
      ~ignore=".a-tool/**/.env*\n",
      ~committed=[],
      ~written=[(".a-tool/output/.env.production.local", `KEY=${secret}\n`)],
    )
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "exits 2 when an env file in a package folder cannot be read"->test(() => {
    let repository = monorepo()
    repository->stage("config.js", `const key = "another";\n`)
    // A link that leads nowhere in the file's place.
    repository->dangling("service/.env.local")
    let {status, output} = repository->check([])
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
  // git ends its list with 0 and a warning when it cannot open a folder: what is in that
  // folder is then not in the list.
  "exits 2 when git cannot open a folder of the repository"->test(() => {
    let repository = repositoryWith([("closed/.env", `KEY=${secret}\n`)])
    repository->stage("config.js", `const key = "${secret}";\n`)
    `${repository}/closed`->TestLib_NodeJsGaps.Fs.chmodSync(0o000)
    let {status, output} = repository->check([])
    `${repository}/closed`->TestLib_NodeJsGaps.Fs.chmodSync(0o755)
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
})

// A folder is no env file, whatever its name: a Python virtualenv is often called .env.
"check-secrets, a folder with the name of an env file"->describe(() => {
  let virtualenv = written =>
    repositoryFrom(
      ~ignore=".env\n.env.*\n",
      ~committed=[],
      ~written=[
        (".env/pyvenv.cfg", "home = /usr/bin\n"),
        ("service/.env/pyvenv.cfg", "home = /usr/bin\n"),
      ]->Array.concat(written),
    )
  "is passed over at the root and below it, and the env files are read"->test(() => {
    let repository = virtualenv([("web/.env.local", `KEY=${secret}\n`)])
    repository->stage("config.js", `const key = "another";\n`)
    repository
    ->said([])
    ->expect
    ->toEqual((Some(0), "no: no value of web/.env.local is in the staged changes"))
  })
  "is nothing to look for when there is no env file beside it"->test(() => {
    virtualenv([])->answer([])->expect->toEqual((Some(0), "nothing was looked for"))
  })
  "is passed over when it is only a link to a folder"->test(() => {
    let repository = virtualenv([("web/.env.local", `KEY=${secret}\n`)])
    TestLib_NodeJsGaps.Fs.symlinkSync(
      ~target=`${repository}/service`,
      ~path=`${repository}/web/.env.development.local`,
    )
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
})

// Some tools keep the .env of a project as a named pipe, and write the secrets into it for
// whoever reads it. git lists no pipe, so the top folder is looked into for one.
"check-secrets, an .env that is a named pipe at the root"->describe(() => {
  "is read, and its value found in the staged changes"->test(() => {
    let repository = repositoryOf(None)
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository
    ->checkPiped(~pipe=`${repository}/.env`, ~text=`KEY=${secret}\n`, [])
    ->expect
    ->toEqual(
      yes(
        "yes: a value of .env is in the staged changes. Do not commit or push it; take it out first.",
        ".env"->keyStaged,
      ),
    )
  })
  "is read at the root of the main worktree from a linked one"->test(() => {
    let main = repositoryOf(None)
    let worktree = main->linked
    worktree->stage("config.js", `const key = "${secret}";\n`)
    worktree
    ->checkPiped(~pipe=`${main}/.env`, ~text=`KEY=${secret}\n`, [])
    ->expect
    ->toEqual(
      yes(
        `yes: a value of .env of the main worktree (${main->top}) is in the staged changes. Do not commit or push it; take it out first.`,
        ".env of the main worktree"->keyStaged,
      ),
    )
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
  "says nothing of a committed env file whose folder is renamed: it is no new file"->test(() => {
    let repository = committing(~written=[])
    repository->git(["mv", "packages/web", "packages/site"])
    repository->answer([])->expect->toEqual((Some(0), "nothing was looked for"))
  })
  // Renamed and changed, the staged file is not the one the last commit has: it is read
  // as a new one, whole.
  "takes a renamed env file for a new one when it was changed as well"->test(() => {
    let repository = committing(~written=[])
    repository->git(["mv", "packages/web", "packages/site"])
    repository->stage(
      "packages/site/.env.production",
      `SETTING=${known}-web\nOTHER=${known}-other\n`,
    )
    repository
    ->said([])
    ->expect
    ->toEqual(
      yes(
        "yes: a value of packages/site/.env.production is in the staged changes. Do not commit or push it; take it out first.",
        [
          "  the value of OTHER in packages/site/.env.production:",
          "    staged: packages/site/.env.production, line 2",
          "  the value of SETTING in packages/site/.env.production:",
          "    staged: packages/site/.env.production, line 1",
          "    staged: packages/web/.env.production, line 1 of the version before: the change takes it out",
        ],
      ),
    )
  })
  "says in its reason that a committed env file is not read"->test(() => {
    let repository = committing(~written=[])
    repository
    ->said([])
    ->expect
    ->toEqual((
      Some(0),
      `nothing was looked for: there is no .env or .env.* to read in ${repository->top} (.env.example is not read, nor what is committed of an env file that no rule ignores)`,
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
  // git add -N: in the index with nothing of its text, and in no list of files that are
  // not tracked.
  "reads an env file that is only marked to be added, against the rule that ignores it"->test(
    () => {
      let repository = repository()
      repository->git(["add", "-N", "-f", ".env.local"])
      repository->stage("config.js", `const key = "${secret}";\n`)
      repository->answer([])->expect->toEqual((Some(1), "yes"))
    },
  )
  "reads an env file that is only marked to be added, where no rule ignores it"->test(() => {
    let repository = repositoryFrom(
      ~ignore="node_modules/\n",
      ~committed=[],
      ~written=[(".env.local", `KEY=${secret}\n`)],
    )
    repository->git(["add", "-N", ".env.local"])
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  // What a commit takes is the staged version, whatever the file on disk was changed to.
  "finds the value that was staged with a new env file and then taken out on disk"->test(() => {
    let repository = repositoryFrom(
      ~ignore="node_modules/\n",
      ~committed=[],
      ~written=[(".env.local", `KEY=${secret}\n`)],
    )
    repository->git(["add", ".env.local"])
    repository->write(".env.local", `KEY=${second}\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
})

// An env file that is tracked although a rule ignores it was added against the rule: a
// mistake by definition, committed or not. It is read whole, in every mode.
"check-secrets, an env file that is committed against the rule that ignores it"->describe(() => {
  // The .env.local of the repository, added by force and committed past the hook.
  let mistaken = () => {
    let repository = repository()
    repository->git(["add", "-f", ".env.local"])
    repository->git(["commit", "-q", "--no-verify", "-m", "an env file, by mistake"])
    repository
  }
  "is a yes for the commits that brought it in, before a push"->test(() => {
    let repository = mistaken()
    repository
    ->said(["--commits", "HEAD~1..HEAD"])
    ->expect
    ->toEqual(
      yes(
        "yes: a value of .env.local is in the 1 commit of HEAD~1..HEAD. Do not commit or push it; take it out first.",
        [
          "  the value of KEY in .env.local:",
          `    commit ${repository->short("HEAD")}: .env.local, line 1`,
        ],
      ),
    )
  })
  "is a yes for the tracked files"->test(() => {
    mistaken()->answer(["--tree"])->expect->toEqual((Some(1), "yes"))
  })
  "is a yes for staged changes that copy its value"->test(() => {
    let repository = mistaken()
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "is read in the version the index has when the file is gone from disk"->test(() => {
    let repository = mistaken()
    `${repository}/.env.local`->NodeJs.Fs.unlinkSync
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
})

// Of an env file that is committed on purpose, what its committed version does not have
// is not committed: a key filled in on disk in the place of a placeholder.
"check-secrets, a key filled into an env file that is committed"->describe(() => {
  // A committed .env with a placeholder, and then the key in its place on disk.
  let filled = () => {
    let repository = repositoryFrom(
      ~ignore=".env*.local\n",
      ~committed=[(".env", `SETTING=${known}\nKEY=a-placeholder-for-the-key\n`)],
      ~written=[(".env", `SETTING=${known}\nKEY=${secret}\n`)],
    )
    repository->commit("config.js", "export {};\n")
    repository
  }
  let advice = "Do not commit or push it; take it out first."
  "is a yes for the commit that would take the env file as it is on disk"->test(() => {
    let repository = filled()
    repository->git(["add", ".env"])
    repository
    ->said([])
    ->expect
    ->toEqual(
      yes(
        `yes: a value of .env (its changes) is in the staged changes. ${advice}`,
        ["  the value of KEY in .env (its changes):", "    staged: .env, line 2"],
      ),
    )
  })
  "is a yes for another staged file that holds the key"->test(() => {
    let repository = filled()
    repository->stage("config.js", `export const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "is a yes for a tracked file that holds the key"->test(() => {
    let repository = filled()
    repository->write("config.js", `export const key = "${secret}";\n`)
    repository->answer(["--tree"])->expect->toEqual((Some(1), "yes"))
  })
  "is a yes when the key is staged and the file on disk has the placeholder again"->test(() => {
    let repository = filled()
    repository->git(["add", ".env"])
    repository->write(".env", `SETTING=${known}\nKEY=a-placeholder-for-the-key\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "is not looked for with the values the committed version has"->test(() => {
    let repository = filled()
    repository->stage("config.js", `export const setting = "${known}";\n`)
    repository
    ->said([])
    ->expect
    ->toEqual((Some(0), "no: no value of .env (its changes) is in the staged changes"))
  })
  // What is left of the file beside its short change is what is committed of it.
  "is nothing to look for when the changes of the file hold no value of 8 characters"->test(() => {
    let repository = filled()
    repository->write(".env", `SETTING=${known}\nKEY=a-placeholder-for-the-key\nPORT=8080\n`)
    repository
    ->said([])
    ->expect
    ->toEqual((
      Some(0),
      "nothing was looked for: there is no value of 8 characters or more in .env (its changes) that is not committed in an env file",
    ))
  })
  // git commit -a commits the file as it is on disk, from an index of its own.
  "stops a commit -a of the env file, as a pre-commit hook"->test(() => {
    let repository = filled()
    repository->hook(hooked)
    let {status, said, commits} = repository->tryCommit(["-a"])
    (status, said->String.includes("yes: a value of .env (its changes) is in"), commits)
    ->expect
    ->toEqual((Some(1), true, "2"))
  })
  "is read of the main worktree's committed env file from a linked worktree"->test(() => {
    let main = filled()
    let worktree = main->linked
    worktree->stage("config.js", `export const key = "${secret}";\n`)
    worktree
    ->said([])
    ->expect
    ->toEqual(
      yes(
        `yes: a value of .env (its changes) of the main worktree (${main->top}) is in the staged changes. ${advice}`,
        ".env (its changes) of the main worktree"->keyStaged,
      ),
    )
  })
})

// git can be told to take a file for unchanged, and then says so whatever is in it. What
// is not committed of a committed env file is found by its values, not by asking git.
"check-secrets, a key in a committed env file that git takes for unchanged"->describe(() => {
  // A committed .env with a placeholder, the key in its place on disk, and the key in a
  // staged file.
  let filledWith = (~ignore=".env*.local\n", committed) => {
    let repository = repositoryFrom(
      ~ignore,
      ~committed=[(".env", `SETTING=${known}\nKEY=a-placeholder-for-the-key\n`)]->Array.concat(
        committed,
      ),
      ~written=[(".env", `SETTING=${known}\nKEY=${secret}\n`)],
    )
    repository
  }
  let withKeyStaged = repository => {
    repository->stage("config.js", `export const key = "${secret}";\n`)
    repository
  }
  let found = yes(
    "yes: a value of .env (its changes) is in the staged changes. Do not commit or push it; take it out first.",
    ".env (its changes)"->keyStaged,
  )
  "is found in a file that is marked to be skipped"->test(() => {
    let repository = filledWith([])
    repository->git(["update-index", "--skip-worktree", ".env"])
    repository->withKeyStaged->said([])->expect->toEqual(found)
  })
  "is found in a file that is marked as unchanged"->test(() => {
    let repository = filledWith([])
    repository->git(["update-index", "--assume-unchanged", ".env"])
    repository->withKeyStaged->said([])->expect->toEqual(found)
  })
  "is found in the main worktree's skipped file from a linked worktree"->test(() => {
    let main = filledWith([])
    main->git(["update-index", "--skip-worktree", ".env"])
    main
    ->linked
    ->withKeyStaged
    ->said([])
    ->expect
    ->toEqual(
      yes(
        `yes: a value of .env (its changes) of the main worktree (${main->top}) is in the staged changes. Do not commit or push it; take it out first.`,
        ".env (its changes) of the main worktree"->keyStaged,
      ),
    )
  })
  // A filter: git stores another text than the one on disk, and takes the file for
  // unchanged. What a reader of the repository has is the stored text; the values that
  // are plain only on disk are the secrets.
  "is found in a file git stores through a filter, plain on disk only"->test(() => {
    let repository = repositoryFrom(~ignore=".env*.local\n", ~committed=[], ~written=[])
    repository->git(["config", "filter.hidden.clean", "tr a-z b-za"])
    repository->git(["config", "filter.hidden.smudge", "tr b-za a-z"])
    repository->write(".gitattributes", ".env filter=hidden\n")
    repository->write(".env", `KEY=${secret}\n`)
    repository->git(["add", ".gitattributes", ".env"])
    repository->git(["commit", "-q", "-m", "an env file, stored through a filter"])
    repository->withKeyStaged->said([])->expect->toEqual(found)
  })
  // A committed link: what git has is where the link leads, not what is there.
  "is found in a file outside the repository that a committed link leads to"->test(() => {
    let repository = repositoryFrom(~ignore=".env*.local\n", ~committed=[], ~written=[])
    let outside = `${folder()}/kept-elsewhere.env`
    outside->NodeJs.Fs.writeFileSync(`KEY=${secret}\n`->NodeJs.Buffer.fromString)
    TestLib_NodeJsGaps.Fs.symlinkSync(~target=outside, ~path=`${repository}/.env`)
    repository->git(["add", ".env"])
    repository->git(["commit", "-q", "-m", "a link to an env file"])
    repository->withKeyStaged->said([])->expect->toEqual(found)
  })
  // What cannot be compared is no "no". The folder can be listed and nothing in it can be
  // read: git says nothing of it.
  "exits 2 when the committed env file cannot be read on disk"->test(() => {
    let repository = filledWith([("closed/.env.production", `SETTING=${known}-closed\n`)])
    repository->stage("config.js", `export const key = "another";\n`)
    `${repository}/closed`->TestLib_NodeJsGaps.Fs.chmodSync(0o444)
    let {status, output} = repository->check([])
    `${repository}/closed`->TestLib_NodeJsGaps.Fs.chmodSync(0o755)
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
  "exits 2 when the staged version of an env file cannot be read"->test(() => {
    let repository = repository()
    repository->commit("config.js", `const key = "another";\n`)
    repository->git(["add", "-f", ".env.local"])
    // The object of the staged file is taken away from under git; the commits of the
    // range do not have it, and are read all the same.
    let object = repository->gitOutput(["rev-parse", ":.env.local"])
    `${repository}/.git/objects/${object->String.slice(~start=0, ~end=2)}/${object->String.slice(
        ~start=2,
      )}`->NodeJs.Fs.unlinkSync
    let {status, output} = repository->check(["--commits", "HEAD~1..HEAD"])
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
})

// A folder git ignores as a whole is looked into for env files, one look. What is found
// there may be no secret of this repository.
"check-secrets, an env file directly in a folder that git ignores as a whole"->describe(() => {
  // A repository that commits .env.production on purpose, and a build that copied it
  // into the top of its output.
  let built = copy =>
    repositoryFrom(
      ~ignore=".env*.local\ndist/\n",
      ~committed=[(".env.production", `SETTING=${known}-production\n`)],
      ~written=[("dist/.env.production", copy)],
    )
  "is not read for the values that are committed on purpose: a build's copy"->test(() => {
    built(`SETTING=${known}-production\n`)
    ->answer(["--tree"])
    ->expect
    ->toEqual((Some(0), "nothing was looked for"))
  })
  "is read for a value that no committed env file has"->test(() => {
    let repository = built(`SETTING=${known}-production\nKEY=${secret}\n`)
    repository->commit("config.js", `const key = "${secret}";\n`)
    repository
    ->said(["--tree"])
    ->expect
    ->toEqual(
      yes(
        "yes: a value of dist/.env.production is in the tracked files and the staged changes. Do not commit or push it; take it out first.",
        ["  the value of KEY in dist/.env.production:", "    config.js, line 1"],
      ),
    )
  })
  "is not looked for with the committed values it has beside such a value"->test(() => {
    let repository = built(`SETTING=${known}-production\nKEY=${secret}\n`)
    repository
    ->said(["--tree"])
    ->expect
    ->toEqual((
      Some(0),
      "no: no value of dist/.env.production is in the tracked files and the staged changes",
    ))
  })
  // A linked worktree kept in an ignored folder of the main one: a repository of its own
  // as far as its env files go, which commits what it will.
  let withWorktreeInside = () => {
    let main = repositoryFrom(~ignore=".env*.local\nside/\n", ~committed=[], ~written=[])
    let side = `${main}/side`
    main->git(["worktree", "add", "-q", "-b", "side", side])
    side->commit(".env.production", `SETTING=${known}-production\n`)
    (main, side)
  }
  "is not read when the folder is a worktree of its own: in the main worktree"->test(() => {
    let (main, _) = withWorktreeInside()
    main->answer(["--tree"])->expect->toEqual((Some(0), "nothing was looked for"))
  })
  "is not read when the folder is a worktree of its own: in that worktree"->test(() => {
    let (_, side) = withWorktreeInside()
    side->answer(["--tree"])->expect->toEqual((Some(0), "nothing was looked for"))
  })
  // Not this person's to read, the data of a container for one: git does not open the
  // folder either, and the check goes on.
  "is passed over when the folder cannot be opened"->test(() => {
    let repository = repositoryFrom(
      ~ignore=".env\n.env.*\nclosed/\n",
      ~committed=[],
      ~written=[("closed/.env", `KEY=${secret}\n`), (".env.local", `KEY=${second}\n`)],
    )
    repository->stage("config.js", `const key = "another";\n`)
    `${repository}/closed`->TestLib_NodeJsGaps.Fs.chmodSync(0o000)
    let answered = repository->said([])
    `${repository}/closed`->TestLib_NodeJsGaps.Fs.chmodSync(0o755)
    answered->expect->toEqual((Some(0), "no: no value of .env.local is in the staged changes"))
  })
})

// The values an env file has in the last commit that is committed on purpose are
// published: in the repository for all to see, and no secret in whichever env file they
// stand as well.
"check-secrets, a value that a committed env file has"->describe(() => {
  // A repository that commits .env.development on purpose, with a setting in it; then
  // the env files of these names and texts, which git ignores.
  let shared = `${known}-shared-with-all`
  let sharing = written =>
    repositoryFrom(
      ~ignore=".env*.local\n",
      ~committed=[(".env.development", `URL=${shared}\n`)],
      ~written,
    )
  "is not looked for of a git-ignored env file that repeats it"->test(() => {
    sharing([(".env.local", `URL=${shared}\nKEY=${secret}\n`)])
    ->said(["--tree"])
    ->expect
    ->toEqual((
      Some(0),
      "no: no value of .env.local is in the tracked files and the staged changes",
    ))
  })
  "is not looked for in a commit that changes its line"->test(() => {
    let repository = sharing([(".env.local", `URL=${shared}\nKEY=${secret}\n`)])
    repository->commit(".env.development", `URL=${shared}\nMODE=development\n`)
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual((Some(0), "no"))
  })
  "leaves the other values of that env file to be found"->test(() => {
    let repository = sharing([(".env.local", `URL=${shared}\nKEY=${secret}\n`)])
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "is nothing to look for when it is all the env files have, and the reason says so"->test(() => {
    sharing([(".env.local", `URL=${shared}\n`)])
    ->said(["--tree"])
    ->expect
    ->toEqual((
      Some(0),
      "nothing was looked for: there is no value of 8 characters or more in .env.local that is not committed in an env file",
    ))
  })
  // A committed link to another committed env file: git has where the link leads, and
  // the values behind it are those of the other file.
  "is not looked for behind a committed link to the env file that has it"->test(() => {
    let repository = sharing([])
    repository->write("packages/web/index.js", "export {};\n")
    TestLib_NodeJsGaps.Fs.symlinkSync(
      ~target="../../.env.development",
      ~path=`${repository}/packages/web/.env.development`,
    )
    repository->git(["add", "-A"])
    repository->git(["commit", "-q", "-m", "a link to the env file"])
    repository->answer(["--tree"])->expect->toEqual((Some(0), "nothing was looked for"))
  })
  // Published is what the last commit has, and nothing that is on its way into one.
  "is looked for while it is only staged into the committed env file"->test(() => {
    let repository = sharing([(".env.local", `KEY=${secret}\n`)])
    repository->stage(".env.development", `URL=${shared}\nKEY=${secret}\n`)
    repository
    ->said([])
    ->expect
    ->toEqual(
      yes(
        "yes: a value of .env.development (its changes), .env.local is in the staged changes. Do not commit or push it; take it out first.",
        [
          "  the value of KEY in .env.development (its changes), of KEY in .env.local:",
          "    staged: .env.development, line 2",
        ],
      ),
    )
  })
  // An env file that was committed against the rule that ignores it publishes nothing:
  // what it had in the last commit is still a secret, here in another env file.
  "is looked for when the env file that has it was committed by mistake"->test(() => {
    let repository = repositoryFrom(
      ~ignore=".env\n.env.*\n",
      ~committed=[],
      ~written=[(".env.local", `KEY=${secret}\n`), ("service/.env", `KEY=${secret}\n`)],
    )
    repository->git(["add", "-f", ".env.local"])
    repository->git(["commit", "-q", "--no-verify", "-m", "an env file, by mistake"])
    // Taken out of the mistaken file since, and staged so.
    repository->write(".env.local", "KEY=a-placeholder-for-the-key\n")
    repository->git(["add", "-f", ".env.local"])
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository
    ->said([])
    ->expect
    ->toEqual(
      yes(
        "yes: a value of .env.local, service/.env is in the staged changes. Do not commit or push it; take it out first.",
        [
          // The placeholder that was staged into the mistaken file is a value of it too.
          "  the value of KEY in .env.local:",
          "    staged: .env.local, line 1",
          "  the value of KEY in service/.env:",
          "    staged: .env.local, line 1 of the version before: the change takes it out",
          "    staged: config.js, line 1",
        ],
      ),
    )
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
    ->toEqual(
      yes(
        `yes: a value of ${main->ofMain} is in the staged changes. Do not commit or push it; take it out first.`,
        ".env.local of the main worktree"->keyStaged,
      ),
    )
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
      `nothing was looked for: there is no .env or .env.* to read in ${worktree->top}, nor in the main worktree ${main->top} (.env.example is not read, nor what is committed of an env file that no rule ignores)`,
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

  // What git cannot list of the main worktree is no "no" in the linked one.
  "exits 2 when the index of the main worktree cannot be read"->test(() => {
    let main = main()
    let worktree = main->linked
    worktree->stage("config.js", `const key = "another";\n`)
    `${main}/.git/index`->NodeJs.Fs.writeFileSync("not an index"->NodeJs.Buffer.fromString)
    let {status, output} = worktree->check([])
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
  "exits 2 when git cannot open a folder of the main worktree"->test(() => {
    let main = main()
    main->write("closed/.env", `KEY=${third}\n`)
    let worktree = main->linked
    worktree->stage("config.js", `const key = "another";\n`)
    `${main}/closed`->TestLib_NodeJsGaps.Fs.chmodSync(0o000)
    let {status, output} = worktree->check([])
    `${main}/closed`->TestLib_NodeJsGaps.Fs.chmodSync(0o755)
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
  // The git folder of a submodule is in the repository above it, and that folder is what
  // git lists as the first worktree; the checkout of the submodule is its main worktree.
  "reads the checkout of a submodule from a linked worktree of the submodule"->test(() => {
    let above = folder()
    above->git(["init", "-q", "-b", "main"])
    above->git([
      "-c",
      "protocol.file.allow=always",
      "submodule",
      "--quiet",
      "add",
      repositoryOf(None),
      "module",
    ])
    above->git(["commit", "-q", "-m", "with a submodule"])
    let main = `${above}/module`
    main->write(".env.local", `KEY=${secret}\n`)
    let worktree = main->linked
    worktree->stage("config.js", `const key = "${secret}";\n`)
    worktree
    ->said([])
    ->expect
    ->toEqual(
      yes(
        `yes: a value of .env.local of the main worktree (${main->top}) is in the staged changes. Do not commit or push it; take it out first.`,
        ".env.local of the main worktree"->keyStaged,
      ),
    )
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
      // On purpose: the branch takes the file out of the rule that ignores it.
      worktree->write(".gitignore", ".env\n.env.*\n!.env.example\n!.env.production\n")
      worktree->write(".env.production", `SETTING=${known}\n`)
      worktree->git(["add", ".gitignore", ".env.production"])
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
  // A GIT_DIR that names another repository than the one the folder is in: git takes the
  // folder itself for the top of that repository's working tree, wherever it is. Whether
  // it is, nothing says, and a hook that changed folder gets here too: the check does not
  // say that there was nothing to look for, but that it could not look.
  "cannot be told when GIT_DIR names another repository than the folder's own"->testPromise(
    async () => {
      let other = repositoryOf(None)
      let here = repositoryOf(None)
      here->write("packages/web/index.js", "export {};\n")
      let below = `${here}/packages/web`
      let answer = await CheckSecrets.answer(
        ~cwd=below,
        ~arguments=[],
        ~environment=environment(below)
        ->Dict.toArray
        ->Array.concat([("GIT_DIR", `${other}/.git`)])
        ->Dict.fromArray
        ->Some,
      )
      switch answer {
      | CouldNotLook(reason) =>
        reason->String.startsWith("the top of the working tree could not be told")
      | _ => false
      }
      ->expect
      ->toBe(true)
    },
  )
})

// git itself names the variables of the environment that are tied to one repository, and
// those that carry configuration are among them (GIT_CONFIG_COUNT with its keys and
// values, GIT_CONFIG_PARAMETERS). The main worktree is asked without the first kind and
// with the second: a container sets safe.directory so, without which git refuses there.
"check-secrets, the configuration of the environment in the main worktree"->describe(() => {
  // Here the configuration names a file of ignore rules that ignores a folder as a whole,
  // so that the env file deep in it is not read: without the configuration it is only
  // untracked, and read.
  "is kept: a rule it brings is followed there"->testPromise(async () => {
    let main = repositoryFrom(
      ~ignore="node_modules/\n",
      ~committed=[],
      ~written=[("kept/deep/.env", `KEY=${secret}\n`)],
    )
    let rules = `${folder()}/rules`
    rules->NodeJs.Fs.writeFileSync("kept/\n"->NodeJs.Buffer.fromString)
    let worktree = main->linked
    worktree->stage("config.js", `const key = "${secret}";\n`)

    (
      await CheckSecrets.answer(
        ~cwd=worktree,
        ~arguments=[],
        ~environment=environment(worktree)
        ->Dict.toArray
        ->Array.concat([
          ("GIT_CONFIG_COUNT", "1"),
          ("GIT_CONFIG_KEY_0", "core.excludesFile"),
          ("GIT_CONFIG_VALUE_0", rules),
        ])
        ->Dict.fromArray
        ->Some,
      )
    )
    ->expect
    ->toEqual(NothingLookedFor(CheckSecrets_Files.noneIn(worktree->top, ~main=main->top)))
  })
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
      _ =>
        yes(
          `yes: a value of .env, .env.local is in the staged changes. ${advice}`,
          ".env.local"->keyStaged,
        ),
    ),
    (
      "no for the staged changes",
      [],
      repository => repository->stage("config.js", `const key = "another";\n`),
      _ => (Some(0), "no: no value of .env, .env.local is in the staged changes"),
    ),
    (
      "yes for the tracked files",
      ["--tree"],
      repository => repository->commit("config.js", `const key = "${second}";\n`),
      _ =>
        yes(
          `yes: a value of .env, .env.local is in the tracked files and the staged changes. ${advice}`,
          ["  the value of KEY in .env:", "    config.js, line 1"],
        ),
    ),
    (
      "no for the tracked files",
      ["--tree"],
      repository => repository->commit("config.js", `const key = "another";\n`),
      _ => (
        Some(0),
        "no: no value of .env, .env.local is in the tracked files and the staged changes",
      ),
    ),
    (
      "yes for a range of commits",
      ["--commits", "HEAD~1..HEAD"],
      repository => repository->commit("config.js", `const key = "${secret}";\n`),
      repository =>
        yes(
          `yes: a value of .env, .env.local is in the 1 commit of HEAD~1..HEAD. ${advice}`,
          [
            "  the value of KEY in .env.local:",
            `    commit ${repository->short("HEAD")}: config.js, line 1`,
          ],
        ),
    ),
    (
      "no for a range of commits",
      ["--commits", "HEAD~1..HEAD"],
      repository => repository->commit("config.js", `const key = "another";\n`),
      _ => (Some(0), "no: no value of .env, .env.local is in the 1 commit of HEAD~1..HEAD"),
    ),
  ]->Array.forEach(((answer, args, change, expected)) =>
    `${answer}: the same line and exit`->test(
      () => {
        let repository = rooted()
        repository->change
        repository->said(args)->expect->toEqual(repository->expected)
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

// How an env file is read does not depend on where it is: one in a folder below the root,
// and one of the main worktree read from a linked worktree, is read as the one at the
// root is (CheckSecrets_Values): by the parser, line by line and as a shell reads it, a
// value of several lines among them, and as UTF-8 text only.
"check-secrets, an env file below the root or of the main worktree, read as any env file"->describe(
  () => {
    let first = "made-up-first-line-0123"
    let last = "made-up-second-line-4567"
    // Three env texts with a value that only one reading gives, and what is staged of it:
    // a value that begins with a #, one the shell ends at a ;, one of several lines.
    let readings = [
      ("a value that begins with a #", "KEY=#made-up-0123456789\n", "#made-up-0123456789"),
      ("the value a line sets after a ;", `OTHER=1; KEY=${secret}\n`, secret),
      ("a value of several lines", `KEY="${first}\n${last}"\n`, `${first}\n${last}`),
    ]
    readings->Array.forEach(((reading, envFile, value)) => {
      `finds ${reading} of an env file in a package folder`->test(
        () => {
          let repository = repositoryWith([("packages/web/.env.local", envFile)])
          repository->stage("notes.txt", `the key is ${value} today\n`)
          repository->answer([])->expect->toEqual((Some(1), "yes"))
        },
      )
      `finds ${reading} of the main worktree's env file, from a linked worktree`->test(
        () => {
          let worktree = repositoryWith([(".env.local", envFile)])->linked
          worktree->stage("notes.txt", `the key is ${value} today\n`)
          worktree->answer([])->expect->toEqual((Some(1), "yes"))
        },
      )
    })
    "finds a value of several lines of the main worktree's env file in a commit of the linked worktree's branch"->test(
      () => {
        let worktree = repositoryWith([(".env.local", `KEY="${first}\n${last}"\n`)])->linked
        worktree->commit("key.txt", `${first}\n${last}\n`)
        worktree->answer(["--commits", "main..HEAD"])->expect->toEqual((Some(1), "yes"))
      },
    )
    // What git shows of the commits is asked of it whatever the configuration says, in a
    // linked worktree as anywhere.
    "finds a value of the main worktree's env file in a commit message of a linked worktree, with format.pretty set to oneline"->test(
      () => {
        let main = repository()
        let worktree = main->linked
        worktree->git([
          "commit",
          "-q",
          "--allow-empty",
          "-m",
          "a change",
          "-m",
          `the key is ${secret}`,
        ])
        main->git(["config", "format.pretty", "oneline"])
        worktree->answer(["--commits", "main..HEAD"])->expect->toEqual((Some(1), "yes"))
      },
    )

    // An env file in Latin-1, with a value that has a character outside ASCII.
    let latin1 =
      `KEY=made-up-s\u00e9cret-0123456789\n`->NodeJs.Buffer.fromStringWithEncoding(
        NodeJs.StringEncoding.latin1,
      )
    let writeBytes = (repository, name, bytes) => {
      repository->write(name, "")
      `${repository}/${name}`->NodeJs.Fs.writeFileSync(bytes)
    }
    // How the command ended, whether it printed a "no", and whether it said this.
    let ended = (repository, args, words) => {
      let {status, output} = repository->check(args)
      (status, output->String.includes("no:"), output->String.includes(words))
    }
    "exits 2 for an env file in a package folder that is no UTF-8 text, and names it"->test(() => {
      let repository = repository()
      repository->writeBytes("packages/web/.env.local", latin1)
      repository->stage("config.js", `const key = "another";\n`)
      repository
      ->ended([], "packages/web/.env.local is not UTF-8 text: its line 1 has")
      ->expect
      ->toEqual((Some(2), false, true))
    })
    "exits 2 in a linked worktree for such an env file of the main worktree, and says whose it is"->test(
      () => {
        let main = repositoryOf(None)
        main->writeBytes(".env.local", latin1)
        let worktree = main->linked
        worktree->stage("config.js", `const key = "another";\n`)
        worktree
        ->ended(
          [],
          `in the main worktree ${main->top}: .env.local is not UTF-8 text: its line 1 has`,
        )
        ->expect
        ->toEqual((Some(2), false, true))
      },
    )
    // The versions git has of a tracked env file are not a person's to save as UTF-8: the
    // committed one is what it is until the next commit, and git may store a file
    // through a filter. They are read as the text their bytes give, and the run goes on.
    "goes on when the committed version of an env file is no UTF-8 text, and the one on disk was saved as UTF-8"->test(
      () => {
        let repository = repositoryFrom(~ignore="node_modules/\n", ~committed=[], ~written=[])
        repository->writeBytes(
          ".env.development",
          `# K\u00e9sz\nNAME=a-placeholder-1\n`->NodeJs.Buffer.fromStringWithEncoding(
            NodeJs.StringEncoding.latin1,
          ),
        )
        repository->git(["add", ".env.development"])
        repository->git(["commit", "-q", "-m", "an env file in Latin-1"])
        // The commit that repairs it.
        repository->stage(".env.development", `# K\u00e9sz\nNAME=a-placeholder-1\n`)
        repository
        ->said([])
        ->expect
        ->toEqual((
          Some(0),
          `nothing was looked for: ${CheckSecrets_Files.noneIn(repository->top)}`,
        ))
      },
    )
    // A filter whose output is no text, as a tool that encrypts a file in the repository
    // has it: what git stores of the env file begins with a NUL byte and has bytes that
    // are no UTF-8 after it. On disk the file is plain.
    let encrypted = () => {
      let repository = repositoryFrom(~ignore="node_modules/\n", ~committed=[], ~written=[])
      let clean = `${folder()}/clean`
      clean->NodeJs.Fs.writeFileSync(
        `#!/bin/sh\nprintf '\\000ENCRYPTED\\000'\nLC_ALL=C tr 'a-zA-Z0-9' '\\200-\\275'\n`->NodeJs.Buffer.fromString,
      )
      clean->TestLib_NodeJsGaps.Fs.chmodSync(0o755)
      repository->git(["config", "filter.encrypted.clean", clean])
      repository->write(".gitattributes", ".env filter=encrypted\n")
      repository->write(".env", `KEY=${secret}\n`)
      repository->git(["add", ".gitattributes", ".env"])
      repository->git(["commit", "-q", "-m", "an env file, stored encrypted"])
      repository
    }
    "answers no for an env file that git stores encrypted, plain on disk, when its value is not staged"->test(
      () => {
        let repository = encrypted()
        repository->stage("config.js", `const key = "another";\n`)
        repository
        ->said([])
        ->expect
        ->toEqual((Some(0), "no: no value of .env (its changes) is in the staged changes"))
      },
    )
    "finds the plain value of an env file that git stores encrypted"->test(() => {
      let repository = encrypted()
      repository->stage("config.js", `const key = "${secret}";\n`)
      repository->answer([])->expect->toEqual((Some(1), "yes"))
    })
    // The commit that brings the encrypted file in: the last commit does not have it
    // yet, and git stores it through a filter.
    "goes on for an env file that is staged for its first commit and stored through such a filter"->test(
      () => {
        let repository = repositoryFrom(~ignore="node_modules/\n", ~committed=[], ~written=[])
        let clean = `${folder()}/clean`
        clean->NodeJs.Fs.writeFileSync(
          `#!/bin/sh\nprintf '\\000ENCRYPTED\\000'\nLC_ALL=C tr 'a-zA-Z0-9' '\\200-\\275'\n`->NodeJs.Buffer.fromString,
        )
        clean->TestLib_NodeJsGaps.Fs.chmodSync(0o755)
        repository->git(["config", "filter.encrypted.clean", clean])
        repository->write(".gitattributes", ".env.production filter=encrypted\n")
        repository->write(".env.production", `KEY=${secret}\n`)
        repository->git(["add", ".gitattributes", ".env.production"])
        repository
        ->said([])
        ->expect
        ->toEqual((Some(0), "no: no value of .env.production is in the staged changes"))
      },
    )
    // A staged version that is no UTF-8 text, that the last commit does not have and that
    // no filter stores: a commit would take it, and its values cannot be told. The file
    // on disk was saved as UTF-8, as the message about it said, and not staged again.
    let stagedInLatin1 = () => {
      let repository = repositoryFrom(~ignore=".env.local\n", ~committed=[], ~written=[])
      repository->writeBytes(".env.local", latin1)
      repository->git(["add", "-f", ".env.local"])
      repository->write(".env.local", `KEY=made-up-s\u00e9cret-0123456789\n`)
      repository
    }
    "exits 2 for an env file that is staged in another encoding, though it was saved as UTF-8 since"->test(
      () => {
        stagedInLatin1()
        ->ended([], "the staged .env.local is not UTF-8 text: its line 1 has")
        ->expect
        ->toEqual((Some(2), false, true))
      },
    )
    "answers once the file is staged again"->test(() => {
      let repository = stagedInLatin1()
      repository->git(["add", "-f", ".env.local"])
      repository->answer([])->expect->toEqual((Some(1), "yes"))
    })
    // What is committed already is not a commit's to take: the run goes on.
    "goes on when the last commit has that staged version"->test(() => {
      let repository = stagedInLatin1()
      repository->git(["commit", "-q", "-m", "an env file in Latin-1"])
      repository->stage("config.js", `const key = "another";\n`)
      repository
      ->said([])
      ->expect
      ->toEqual((Some(0), "no: no value of .env.local is in the staged changes"))
    })
    "what git stores of that file is no UTF-8 text"->test(() => {
      let result = NodeJs.ChildProcess.spawnSync(
        "git",
        ["cat-file", "blob", "HEAD:.env"],
        {cwd: encrypted(), env: environment(folder())},
      )
      result.stdout->CheckSecrets_Values.textOf->Result.isError->expect->toBe(true)
    })

    // git checks a file out with other line ends than it stores (core.autocrlf, the eol
    // attribute): a value of several lines of a committed env file is on disk with CRLF,
    // and is the committed value all the same.
    let cert = "CERT=\"made-up-line-one\nmade-up-line-two\"\nPORT=3000\n"
    "takes a committed value of several lines that is on disk with CRLF line ends for the committed one"->test(
      () => {
        let repository = repositoryFrom(
          ~ignore=".env.local\n",
          ~committed=[(".env.development", cert)],
          ~written=[(".env.development", cert->String.replaceAll("\n", "\r\n"))],
        )
        repository
        ->said(["--tree"])
        ->expect
        ->toEqual((
          Some(0),
          `nothing was looked for: ${CheckSecrets_Files.noneIn(repository->top)}`,
        ))
      },
    )
    "leaves it out of a git-ignored env file that repeats it with CRLF line ends"->test(() => {
      let repository = repositoryFrom(
        ~ignore=".env.local\n",
        ~committed=[(".env.development", cert)],
        ~written=[(".env.local", "CERT=\"made-up-line-one\r\nmade-up-line-two\"\r\n")],
      )
      repository->stage("cert.pem", "made-up-line-one\nmade-up-line-two\n")
      repository
      ->said([])
      ->expect
      ->toEqual((
        Some(0),
        "nothing was looked for: there is no value of 8 characters or more in .env.local that is not committed in an env file",
      ))
    })
    // A line that goes on in the next after a backslash: with CRLF on disk it is the
    // same value to a shell.
    "takes a committed value that goes on after a backslash, on disk with CRLF, for the committed one"->test(
      () => {
        let continued = "KEY=made-up-first-\\\nhalf-and-second\n"
        let repository = repositoryFrom(
          ~ignore=".env.local\n",
          ~committed=[(".env.development", continued)],
          ~written=[(".env.development", continued->String.replaceAll("\n", "\r\n"))],
        )
        repository
        ->said(["--tree"])
        ->expect
        ->toEqual((
          Some(0),
          `nothing was looked for: ${CheckSecrets_Files.noneIn(repository->top)}`,
        ))
      },
    )

    // A value that an env file committed on purpose has is published, in whichever reading
    // it has it: the part of a line that a shell takes for a value of its own is in the
    // repository with the line.
    "leaves out of a git-ignored env file a value that a committed one has as a shell reads it"->test(
      () => {
        let repository = repositoryFrom(
          ~ignore=".env.local\n",
          ~committed=[(".env.development", `SETTINGS=first=1; NAME=${known}\n`)],
          ~written=[(".env.local", `NAME=${known}\n`)],
        )
        repository
        ->said([])
        ->expect
        ->toEqual((
          Some(0),
          "nothing was looked for: there is no value of 8 characters or more in .env.local that is not committed in an env file",
        ))
      },
    )
  },
)
