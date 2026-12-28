// The command, bin/check-secrets.mjs, run on small git repositories made for the test in
// the system's temporary folder, with made-up values planted in made-up env files (.env,
// .env.*). The tests run from the repository root, where the command is; they need git,
// and nothing of the user's git configuration: git gets an environment of the test's own,
// in the cases that run the command and in those that call the check. The command runs
// the build as it is in the working tree, the compiled files of src/: after a change of a
// source, `yarn build` comes before the tests, as for every test.
//
// The parts of the check have cases of their own, called without a process:
// CheckSecrets_Files_vitest (which files), CheckSecrets_Values_vitest (their values),
// CheckSecrets_Arguments_vitest; the search is called here.
open Vitest
open Expect

// The repository root.
let root = NodeJs.Process.process->NodeJs.Process.cwd

// The command, as a person runs it.
let script = `${root}/bin/check-secrets.mjs`

let secret = "made-up-secret-0123456789"

let environment = home =>
  Dict.fromArray([
    ("PATH", NodeJs.Process.process->NodeJs.Process.env->Dict.get("PATH")->Option.getOr("")),
    ("HOME", home),
    ("GIT_CONFIG_GLOBAL", "/dev/null"),
    ("GIT_CONFIG_NOSYSTEM", "1"),
  ])

let folders = []

afterAll(() =>
  folders->Array.forEach(folder =>
    folder->TestLib_NodeJsGaps.Fs.rmSync({recursive: true, force: true})
  )
)

let folder = () => {
  let folder = `${NodeJs.Os.tmpdir()}/check-secrets-`->TestLib_NodeJsGaps.Fs.mkdtempSync
  folders->Array.push(folder)
  folder
}

type ran = {status: option<int>, stdout: string, stderr: string}

// A command run to its end in a repository, with the test's environment. The output comes
// as buffers. The status is None when the command did not start or a signal ended it:
// Node gives null then, where the binding's type says int.
let run = (repository, command, args) => {
  let result = NodeJs.ChildProcess.spawnSync(
    command,
    args,
    {cwd: repository, env: environment(repository)},
  )
  {
    status: result.status->Nullable.make->Nullable.toOption,
    stdout: result.stdout->NodeJs.Buffer.toString,
    stderr: result.stderr->NodeJs.Buffer.toString,
  }
}

// The output of a git command that must succeed, trimmed.
let gitOutput = (repository, args) => {
  let result = repository->run("git", args)
  if result.status != Some(0) {
    JsError.throwWithMessage(`git ${args->Array.join(" ")}: ${result.stderr}`)
  }
  result.stdout->String.trim
}

let git = (repository, args) =>
  repository
  ->gitOutput(["-c", "user.name=Test", "-c", "user.email=test@example.invalid"]->Array.concat(args))
  ->ignore

let write = (repository, name, text) =>
  `${repository}/${name}`->NodeJs.Fs.writeFileSync(text->NodeJs.Buffer.fromString)

// A repository with one commit (a README) and the env files of these names and texts,
// which git ignores but for .env.example, as here.
let repositoryWith = envFiles => {
  let repository = folder()
  repository->git(["init", "-q", "-b", "main"])
  repository->write(".gitignore", ".env\n.env.*\n!.env.example\n")
  repository->write("README.md", "# a test\n")
  repository->git(["add", "-A"])
  repository->git(["commit", "-q", "-m", "first"])
  envFiles->Array.forEach(((name, text)) => repository->write(name, text))
  repository
}

// The same with a .env.local of this text, or with no env file.
let repositoryOf = envFile =>
  repositoryWith(envFile->Option.mapOr([], text => [(".env.local", text)]))

let repository = () => repositoryOf(Some(`KEY=${secret}\n`))

// Takes the content of a file away from under git: the object of that revision
// (":name" for the staged one, "HEAD:name" for the committed one) is deleted, so that a
// command which has to show the content fails, while one that only walks commits works.
let loseContent = (repository, revision) => {
  let object = repository->gitOutput(["rev-parse", revision])
  `${repository}/.git/objects/${object->String.slice(~start=0, ~end=2)}/${object->String.slice(
      ~start=2,
    )}`->NodeJs.Fs.unlinkSync
}

// The same for a staged file, whose content git would otherwise take from the file on
// disk as long as that is unchanged: the file goes too.
let loseStaged = (repository, name) => {
  repository->loseContent(`:${name}`)
  `${repository}/${name}`->NodeJs.Fs.unlinkSync
}

let stage = (repository, name, text) => {
  repository->write(name, text)
  repository->git(["add", name])
}

let commit = (repository, name, text) => {
  repository->stage(name, text)
  repository->git(["commit", "-q", "-m", `add ${name}`])
}

type outcome = {status: option<int>, answer: string, output: string}

// The exit status of a command like check-secrets and the first word of what it printed.
let checkWith = (repository, script, args) => {
  let result = repository->run(script, args)
  {
    status: result.status,
    answer: result.stdout->String.split(":")->Array.get(0)->Option.getOr(""),
    output: result.stdout ++ result.stderr,
  }
}

// The same of the command of this repository.
let check = (repository, args) => repository->checkWith(script, args)

let answer = (repository, args) => {
  let {status, answer} = repository->check(args)
  (status, answer)
}

// The search of the check itself, piece by piece as git's output arrives.
let hitAfter = steps => {
  let search = CheckSecrets_Searcher.make(["other-made-up-value", secret])
  steps->Array.forEach(step => step(search))
  search.hit()
}

let feed = (text, search: CheckSecrets_Searcher.t) => search.feed(text->NodeJs.Buffer.fromString)

"check-secrets, the search"->describe(() => {
  "finds a value inside one piece"->test(() => {
    hitAfter([feed(`+const key = "${secret}";`, ...)])->expect->toBe(true)
  })
  "finds a value cut in two by the end of a piece"->test(() => {
    hitAfter([feed("+const key = made-up-sec", ...), feed("ret-0123456789;", ...)])
    ->expect
    ->toBe(true)
  })
  "finds a value cut into three pieces"->test(() => {
    hitAfter([feed("made-up-", ...), feed("secret-", ...), feed("0123456789", ...)])
    ->expect
    ->toBe(true)
  })
  "does not join the end of one file with the start of the next"->test(() => {
    hitAfter([
      feed("made-up-sec", ...),
      (search: CheckSecrets_Searcher.t) => search.cut(),
      feed("ret-0123456789", ...),
    ])
    ->expect
    ->toBe(false)
  })
  "finds nothing in pieces that hold no value"->test(() => {
    hitAfter([feed("made-up-", ...), feed("but-not-the-", ...), feed("secret", ...)])
    ->expect
    ->toBe(false)
  })
})

"check-secrets, the staged changes"->describe(() => {
  "says yes to a staged file that holds a value"->test(() => {
    let repository = repository()
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "says no when the staged changes hold none"->test(() => {
    let repository = repository()
    repository->stage("config.js", `const key = "another";\n`)
    repository->answer([])->expect->toEqual((Some(0), "no"))
  })
  "does not look at a file that is not staged"->test(() => {
    let repository = repository()
    repository->write("notes.txt", secret)
    repository->answer([])->expect->toEqual((Some(0), "no"))
  })
  "finds a value in a staged file git takes for binary"->test(() => {
    let repository = repository()
    repository->stage("blob.bin", `\u0000\u0001${secret}\u0000`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds a value deep in a large staged file"->test(() => {
    let repository = repository()
    repository->stage(
      "large.txt",
      `${"x"->String.repeat(65530)}${secret}${"y"->String.repeat(200000)}\n`,
    )
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "prints neither the value nor the line that holds it"->test(() => {
    let repository = repository()
    repository->stage("config.js", `const key = "${secret}";\n`)
    let {output} = repository->check([])
    (output->String.includes(secret), output->String.includes("const key"))
    ->expect
    ->toEqual((false, false))
  })
})

"check-secrets reads an env file as Node reads one"->describe(() => {
  [
    ("a plain line", `KEY=${secret}\n`),
    ("a comment after the value", `KEY=${secret} # a made-up account\n`),
    ("export", `export KEY=${secret}\n`),
    ("spaces around the equals sign", `KEY = ${secret}\n`),
    ("CRLF line ends", `OTHER=1\r\nKEY=${secret}\r\n`),
    ("double quotes", `KEY="${secret}"\n`),
    ("single quotes", `KEY='${secret}'\n`),
    ("an indented line", `  KEY=${secret}\n`),
    (
      "a second variable of another name",
      `SERVICE_API_KEY=other-made-up-value\nSERVICE_TEST_API_KEY=${secret}\n`,
    ),
  ]->Array.forEach(((form, envFile)) =>
    `finds in a tracked file the value of ${form}`->test(
      () => {
        let repository = repositoryOf(Some(envFile))
        repository->commit("notes.txt", `the key is ${secret} today\n`)
        repository->answer(["--tree"])->expect->toEqual((Some(1), "yes"))
      },
    )
  )
})

// A script that sources an env file reads it with the shell, check-secrets with Node's
// parser: the two differ on an unquoted `#` inside a value, which the shell hands to a
// program whole and the parser takes for the start of a comment.
"check-secrets, a value the shell reads otherwise than Node's parser"->describe(() => {
  // The part before the `#` has fewer than 8 characters: the parser's value alone is not
  // looked for at all.
  let hashed = "abcd#made-up-0123456789"
  let staged = (envFile, text) => {
    let repository = repositoryOf(Some(envFile))
    repository->stage("config.js", `const key = "${text}";\n`)
    repository
  }
  "finds a value with a # in it, whole as the shell gives it to a program"->test(() => {
    `KEY=${hashed}\n`->staged(hashed)->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds it after export and with spaces after it"->test(() => {
    `export KEY=${hashed}  \n`->staged(hashed)->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds a quoted value with a # in it"->test(() => {
    `KEY='${hashed}'\n`->staged(hashed)->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds a value with a # in it that has a comment after it"->test(() => {
    `KEY=${hashed} # a made-up account\n`
    ->staged(hashed)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  "does not look for the comment of a line that sets no value"->test(() => {
    `KEY= # the key of a made-up account\n`
    ->staged("# the key of a made-up account")
    ->answer([])
    ->expect
    ->toEqual((Some(0), "nothing was looked for"))
  })
  "does not look for a short value with its comment"->test(() => {
    `PORT=8080 # the port\n`
    ->staged("8080 # the port")
    ->answer([])
    ->expect
    ->toEqual((Some(0), "nothing was looked for"))
  })
  "looks for nothing of a line that is a comment"->test(() => {
    `# KEY=${hashed}\n`
    ->staged(hashed)
    ->answer([])
    ->expect
    ->toEqual((Some(0), "nothing was looked for"))
  })
})

"check-secrets, every env file but .env.example"->describe(() => {
  let other = "other-made-up-secret-9876543210"
  let staged = (envFiles, text) => {
    let repository = repositoryWith(envFiles)
    repository->stage("config.js", `const key = "${text}";\n`)
    repository
  }
  "finds a value of .env.test.local when there is no .env.local"->test(() => {
    [(".env.test.local", `KEY=${secret}\n`)]
    ->staged(secret)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  "finds a value of .env.development.local beside a .env.local"->test(() => {
    [(".env.local", `KEY=${other}\n`), (".env.development.local", `KEY=${secret}\n`)]
    ->staged(secret)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  "finds a value of .env.local beside a .env.test.local"->test(() => {
    [(".env.local", `KEY=${secret}\n`), (".env.test.local", `KEY=${other}\n`)]
    ->staged(secret)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  "finds a value of a local file of any NODE_ENV"->test(() => {
    [(".env.staging.local", `KEY=${secret}\n`)]
    ->staged(secret)
    ->answer(["--tree"])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  "names the files it read in a no"->test(() => {
    let {status, output} =
      [(".env.local", `KEY=${secret}\n`), (".env.test.local", `KEY=${other}\n`)]
      ->staged("another")
      ->check([])
    (status, output->String.trim)
    ->expect
    ->toEqual((Some(0), "no: no value of .env.local, .env.test.local is in the staged changes"))
  })
  "finds a value of .env"->test(() => {
    [(".env", `KEY=${secret}\n`)]->staged(secret)->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds a value of .env.development"->test(() => {
    [(".env.development", `KEY=${secret}\n`)]
    ->staged(secret)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  "does not read .env.example, the one that is committed"->test(() => {
    [(".env.example", `KEY=${secret}\n`)]
    ->staged(secret)
    ->answer([])
    ->expect
    ->toEqual((Some(0), "nothing was looked for"))
  })
  "exits 2 when one of the files cannot be read, though another can"->test(() => {
    let repository = [(".env.local", `KEY=${secret}\n`)]->staged("another")
    // A folder in the file's place.
    `${repository}/.env.test.local`->NodeJs.Fs.mkdirSync
    let {status, output} = repository->check([])
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
  "says that nothing was looked for when no file has a value of 8 characters"->test(() => {
    [(".env.local", "DEBUG=1\n"), (".env.test.local", "PORT=8080\n")]
    ->staged("another")
    ->answer([])
    ->expect
    ->toEqual((Some(0), "nothing was looked for"))
  })
})

"check-secrets --tree"->describe(() => {
  "says no for tracked files that hold no value"->test(() => {
    let repository = repository()
    repository->commit("config.js", `const key = "another";\n`)
    repository->answer(["--tree"])->expect->toEqual((Some(0), "no"))
  })
  "looks at the staged changes too"->test(() => {
    let repository = repository()
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->write("config.js", `const key = "taken out on disk only";\n`)
    repository->answer(["--tree"])->expect->toEqual((Some(1), "yes"))
  })
  "goes on past a tracked file that is deleted on disk"->test(() => {
    let repository = repository()
    repository->commit("config.js", `const key = "${secret}";\n`)
    `${repository}/README.md`->NodeJs.Fs.unlinkSync
    repository->answer(["--tree"])->expect->toEqual((Some(1), "yes"))
  })
})

"check-secrets --commits"->describe(() => {
  "says yes for a commit that brought a value"->test(() => {
    let repository = repository()
    repository->commit("config.js", `const key = "${secret}";\n`)
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual((Some(1), "yes"))
  })
  "says yes for a value a later commit took out again"->test(() => {
    let repository = repository()
    repository->commit("config.js", `const key = "${secret}";\n`)
    repository->commit("config.js", `const key = "taken out";\n`)
    repository->answer(["--commits", "HEAD~2..HEAD"])->expect->toEqual((Some(1), "yes"))
  })
  "says no for commits without a value, and counts them"->test(() => {
    let repository = repository()
    repository->commit("config.js", `const key = "another";\n`)
    let {status, output} = repository->check(["--commits", "HEAD~1..HEAD"])
    (status, output->String.trim)
    ->expect
    ->toEqual((Some(0), "no: no value of .env.local is in the 1 commit of HEAD~1..HEAD"))
  })
})

"check-secrets, renames and merges"->describe(() => {
  // A file that holds a value is committed; the question is what a later change shows.
  let renamed = () => {
    let repository = repository()
    repository->commit("config.js", `const key = "${secret}";\n`)
    repository->git(["mv", "config.js", "settings.js"])
    repository
  }
  "says yes to a staged rename of a file that holds a value"->test(() => {
    renamed()->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "says yes for a commit that only renames a file that holds a value"->test(() => {
    let repository = renamed()
    repository->git(["commit", "-q", "-m", "rename"])
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual((Some(1), "yes"))
  })
  "says yes for a value that a merge commit itself brought"->test(() => {
    let repository = repository()
    repository->git(["checkout", "-q", "-b", "side"])
    repository->commit("side.txt", "side\n")
    repository->git(["checkout", "-q", "main"])
    repository->commit("main.txt", "main\n")
    repository->git(["merge", "-q", "--no-ff", "--no-commit", "side"])
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->git(["commit", "-q", "-m", "merge side"])
    // The merge and the commit of the side branch; neither parent holds the value.
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual((Some(1), "yes"))
  })
})

"check-secrets never says no when git fails while it looks"->describe(() => {
  "exits 2 when git cannot show the staged changes"->test(() => {
    let repository = repository()
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->loseStaged("config.js")
    let {status, output} = repository->check([])
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
  "exits 2 for --tree when git cannot show the staged changes"->test(() => {
    let repository = repository()
    repository->stage("config.js", `const key = "another";\n`)
    repository->loseStaged("config.js")
    let {status, output} = repository->check(["--tree"])
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
  "exits 2 when git cannot show the changes of a commit"->test(() => {
    let repository = repository()
    repository->commit("config.js", `const key = "${secret}";\n`)
    repository->loseContent("HEAD:config.js")
    let {status, output} = repository->check(["--commits", "HEAD~1..HEAD"])
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
})

"check-secrets never says no when it could not look"->describe(() => {
  // The value is committed in each: a "no" would be wrong.
  let withValue = () => {
    let repository = repository()
    repository->commit("config.js", `const key = "${secret}";\n`)
    repository
  }
  [
    ("a range with a mistyped name", ["--commits", "HEAD~1..HAED"]),
    ("a range that names no commit", ["--commits", "HEAD..HEAD"]),
    ("a range that is missing", ["--commits"]),
    ("an option it does not know", ["--all"]),
    ("an argument too many", ["--tree", "main"]),
  ]->Array.forEach(((mistake, args)) =>
    `exits 2 and prints no answer for ${mistake}`->test(
      () => {
        let {status, output} = withValue()->check(args)
        (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
      },
    )
  )
  "exits 2 outside a git repository"->test(() => {
    let outside = folder()
    outside->write(".env.local", `KEY=${secret}\n`)
    let {status, output} = outside->check([])
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
  "exits 2 when .env.local cannot be read"->test(() => {
    let repository = repositoryOf(None)
    // A folder in the file's place.
    `${repository}/.env.local`->NodeJs.Fs.mkdirSync
    let {status, output} = repository->check([])
    (status, output->String.includes("no:"))->expect->toEqual((Some(2), false))
  })
})

"check-secrets with nothing to look for"->describe(() => {
  "says so, and not no, when there is no env file"->test(() => {
    repositoryOf(None)->answer([])->expect->toEqual((Some(0), "nothing was looked for"))
  })
  "says so when .env.local has no value of 8 characters"->test(() => {
    repositoryOf(Some("DEBUG=1\nPORT=8080\n"))
    ->answer([])
    ->expect
    ->toEqual((Some(0), "nothing was looked for"))
  })
})

// The command itself, bin/check-secrets.mjs: it runs the compiled entry point in a
// process of its own, and hands on only what the check itself answered. Tried on a copy
// of the command and of src/ as it is here, in a folder of its own, so that the files the
// other tests run are never touched.
"check-secrets, the command and what it takes for an answer"->describe(() => {
  let sources = copy => `${copy}/src`
  let entry = copy => `${copy->sources}/CheckSecrets_Main.res.mjs`
  let compiled = copy =>
    copy->sources->NodeJs.Fs.readdirSync->Array.filter(name => name->String.endsWith(".res.mjs"))

  // The copy: bin/check-secrets.mjs and src/, the sources and the compiled files, as a
  // package holds them. Its node_modules is a link to the one here, for what the compiled
  // files import.
  let whole = () => {
    let copy = folder()
    `${copy}/bin`->NodeJs.Fs.mkdirSync
    script->TestLib_NodeJsGaps.Fs.cpSync(`${copy}/bin/check-secrets.mjs`, {recursive: false})
    `${root}/src`->TestLib_NodeJsGaps.Fs.cpSync(copy->sources, {recursive: true})
    TestLib_NodeJsGaps.Fs.symlinkSync(~target=`${root}/node_modules`, ~path=`${copy}/node_modules`)
    copy
  }
  // The copy with this JavaScript in the place of the compiled entry point.
  let endingWith = text => {
    let copy = whole()
    copy->entry->NodeJs.Fs.writeFileSync(text->NodeJs.Buffer.fromString)
    copy
  }
  let command = copy => `${copy}/bin/check-secrets.mjs`
  // What the command said and how it ended.
  let said = (repository, copy, args) => {
    let {status, output} = repository->checkWith(copy->command, args)
    (status, output->String.trim)
  }
  // The same, of what it said the last line only: node's own words may stand above it.
  let ended = (repository, copy, args) => {
    let (status, output) = repository->said(copy, args)
    (status, output->String.split("\n")->Array.at(-1)->Option.getOr(""))
  }
  // A repository whose staged changes hold a value: "no" would be wrong, and so would
  // silence.
  let withValue = () => {
    let repository = repository()
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository
  }
  let noAnswer = status => (
    Some(2),
    `check-secrets: could not look: the check ended with status ${status->Int.toString}, which is no answer (if node could not load it: install the dependencies again)`,
  )
  let notBuilt = (
    Some(2),
    "check-secrets: could not look: it is not built: the compiled check is missing beside the command (in a checkout of check-secrets: yarn build; in an installed package: install it again)",
  )

  "answers yes, with exit 1, from a copy of the package"->test(() => {
    let {status, answer} = withValue()->checkWith(whole()->command, [])
    (status, answer)->expect->toEqual((Some(1), "yes"))
  })
  "answers no, with exit 0, from such a copy"->test(() => {
    let {status, answer} = repository()->checkWith(whole()->command, [])
    (status, answer)->expect->toEqual((Some(0), "no"))
  })
  // An install puts a link to the command in node_modules/.bin: the check is found beside
  // the file the link leads to, not beside the link.
  "answers through a link to the command, as an install makes one"->test(() => {
    let copy = whole()
    let link = `${folder()}/check-secrets`
    TestLib_NodeJsGaps.Fs.symlinkSync(~target=copy->command, ~path=link)
    let {status, answer} = withValue()->checkWith(link, [])
    (status, answer)->expect->toEqual((Some(1), "yes"))
  })
  "hands on the check's own could not look, and adds no line to it"->test(() => {
    withValue()
    ->said(whole(), ["--commits", "HEAD..HEAD"])
    ->expect
    ->toEqual((Some(2), "check-secrets: could not look: the range HEAD..HEAD names no commit"))
  })

  // A checkout before its build, or a package that is not whole.
  "exits 2 and says that it is not built when the compiled entry point is missing"->test(() => {
    let copy = whole()
    copy->entry->NodeJs.Fs.unlinkSync
    withValue()->said(copy, [])->expect->toEqual(notBuilt)
  })
  "says the same for --tree and for --commits"->test(() => {
    let copy = whole()
    copy->entry->NodeJs.Fs.unlinkSync
    [["--tree"], ["--commits", "HEAD~1..HEAD"]]
    ->Array.map(args => withValue()->said(copy, args))
    ->Array.every(result => result == notBuilt)
    ->expect
    ->toBe(true)
  })
  "does not build by itself: it compiles nothing when a compiled file is missing"->test(() => {
    let copy = whole()
    copy->compiled->Array.forEach(name => `${copy->sources}/${name}`->NodeJs.Fs.unlinkSync)
    withValue()->said(copy, [])->ignore
    copy->compiled->expect->toEqual([])
  })

  // A status of the entry point that is no answer of the check. node ends with 1 when it
  // cannot load a module and when something was thrown: 1 is "yes" only from the command.
  "exits 2 when node cannot load what the check imports, as in an install that is not whole"->test(
    () => {
      let copy = whole()
      `${copy}/node_modules`->NodeJs.Fs.unlinkSync
      withValue()->ended(copy, [])->expect->toEqual(noAnswer(1))
    },
  )
  "exits 2 when a compiled module beside the entry point is missing"->test(() => {
    let copy = whole()
    `${copy->sources}/CheckSecrets_Values.res.mjs`->NodeJs.Fs.unlinkSync
    withValue()->ended(copy, [])->expect->toEqual(noAnswer(1))
  })
  "exits 2 when something was thrown in the check"->test(() => {
    withValue()
    ->ended(endingWith(`throw new Error("made up");\n`), [])
    ->expect
    ->toEqual(noAnswer(1))
  })
  "exits 2 for a status the check never gives"->test(() => {
    withValue()->said(endingWith(`process.exitCode = 7;\n`), [])->expect->toEqual(noAnswer(7))
  })
  // 0 is what node ends with when the file did nothing: it is "no" only from the command.
  "exits 2 for a compiled entry point that is empty, and ends with 0 without an answer"->test(
    () => {
      withValue()->said(endingWith(""), [])->expect->toEqual(noAnswer(0))
    },
  )
  "exits 2 for a compiled entry point that is cut off after what it imports"->test(() => {
    let copy = whole()
    let imports =
      copy
      ->entry
      ->NodeJs.Fs.readFileSync
      ->NodeJs.Buffer.toString
      ->String.split("\n")
      ->Array.filter(line => line->String.startsWith("import "))
      ->Array.join("\n")
    copy->entry->NodeJs.Fs.writeFileSync(imports->NodeJs.Buffer.fromString)
    withValue()->said(copy, [])->expect->toEqual(noAnswer(0))
  })
  // A signal ended the check: node gives no status at all.
  "exits 2 when the check was ended by a signal"->test(() => {
    withValue()
    ->said(endingWith(`process.kill(process.pid, "SIGKILL");\n`), [])
    ->expect
    ->toEqual((
      Some(2),
      "check-secrets: could not look: the check was ended by SIGKILL, which is no answer",
    ))
  })
  "turns the check's status for yes into 1"->test(() => {
    let {status} =
      withValue()->checkWith(
        endingWith(`process.exitCode = ${CheckSecrets.yes->Int.toString};\n`)->command,
        [],
      )
    status->expect->toEqual(Some(1))
  })
  "turns the check's status for no into 0"->test(() => {
    let {status} =
      withValue()->checkWith(
        endingWith(`process.exitCode = ${CheckSecrets.no->Int.toString};\n`)->command,
        [],
      )
    status->expect->toEqual(Some(0))
  })
})

// The check called as a function, without a process of its own: the answer as a value.
// git gets the environment the cases above give the command, and nothing of the test
// run's: not the user's git configuration, not the language git answers in, not a GIT_DIR.
"check-secrets, called without a process"->describe(() => {
  let answerIn = (repository, arguments) =>
    CheckSecrets.answer(~cwd=repository, ~arguments, ~environment=Some(environment(repository)))
  let staged = text => {
    let repository = repository()
    repository->stage("config.js", `const key = "${text}";\n`)
    repository
  }
  "answers yes for a staged value"->testPromise(async () => {
    (await staged(secret)->answerIn([]))
    ->expect
    ->toEqual(Yes({files: ".env.local", what: "the staged changes"}))
  })
  "answers no for staged changes without one"->testPromise(async () => {
    (await staged("another")->answerIn([]))
    ->expect
    ->toEqual(No({files: ".env.local", what: "the staged changes"}))
  })
  "answers for the tracked files and the staged changes with --tree"->testPromise(async () => {
    let repository = repository()
    repository->commit("config.js", `const key = "${secret}";\n`)
    (await repository->answerIn(["--tree"]))
    ->expect
    ->toEqual(Yes({files: ".env.local", what: "the tracked files and the staged changes"}))
  })
  "counts the commits of a range"->testPromise(async () => {
    let repository = repository()
    repository->commit("config.js", `const key = "another";\n`)
    repository->commit("config.js", `const key = "a third";\n`)
    (await repository->answerIn(["--commits", "HEAD~2..HEAD"]))
    ->expect
    ->toEqual(No({files: ".env.local", what: "the 2 commits of HEAD~2..HEAD"}))
  })
  "could not look at a range that names no commit"->testPromise(async () => {
    (await staged(secret)->answerIn(["--commits", "HEAD..HEAD"]))
    ->expect
    ->toEqual(CouldNotLook("the range HEAD..HEAD names no commit"))
  })
  "could not look outside a git repository, and says what git said"->testPromise(async () => {
    let answer = await folder()->answerIn([])
    switch answer {
    | CouldNotLook(reason) => reason->String.startsWith("git rev-parse failed: fatal: not a git")
    | _ => false
    }
    ->expect
    ->toBe(true)
  })
  "names the root where it found no env file"->testPromise(async () => {
    let repository = repositoryOf(None)
    // The root as git names it: the temporary folder is behind a link on macOS.
    let top = repository->gitOutput(["rev-parse", "--show-toplevel"])
    (await repository->answerIn([]))
    ->expect
    ->toEqual(NothingLookedFor(top->CheckSecrets_Files.noneIn))
  })
  "says which files have no value long enough"->testPromise(async () => {
    (await repositoryOf(Some("PORT=8080\n"))->answerIn([]))
    ->expect
    ->toEqual(NothingLookedFor("there is no value of 8 characters or more in .env.local"))
  })
  "answers with the usage for arguments it does not know"->testPromise(async () => {
    (await staged(secret)->answerIn(["--all"]))->expect->toEqual(Usage)
  })
})

// The status is that of the check's own process, the compiled entry point: the command
// turns the one for "yes" into 1 and the one for "no" into 0 (the cases of the command
// above).
"check-secrets, an answer's line and the status its process ends with"->describe(() => {
  let said = (answer: CheckSecrets.answer) => (
    answer->CheckSecrets.status,
    answer->CheckSecrets.line,
  )
  "no is a status of its own, 21, and not the 0 node ends with when nothing ran"->test(() => {
    No({files: ".env.local", what: "the staged changes"})
    ->said
    ->expect
    ->toEqual((21, "no: no value of .env.local is in the staged changes"))
  })
  "yes is a status of its own, 20, and not the 1 node ends with when it fails"->test(() => {
    Yes({files: ".env, .env.local", what: "the 3 commits of main..HEAD"})
    ->said
    ->expect
    ->toEqual((
      20,
      "yes: a value of .env, .env.local is in the 3 commits of main..HEAD. Do not commit or push it; take it out first.",
    ))
  })
  "nothing was looked for has the status of no, and another line"->test(() => {
    NothingLookedFor("there is no value of 8 characters or more in .env.local")
    ->said
    ->expect
    ->toEqual((
      21,
      "nothing was looked for: there is no value of 8 characters or more in .env.local",
    ))
  })
  "could not look is 2"->test(() => {
    CouldNotLook("the range HEAD..HEAD names no commit")
    ->said
    ->expect
    ->toEqual((2, "check-secrets: could not look: the range HEAD..HEAD names no commit"))
  })
  "wrong arguments are 2, with the usage"->test(() => {
    Usage
    ->said
    ->expect
    ->toEqual((2, "usage: check-secrets [--tree | --commits <range>]"))
  })
})
