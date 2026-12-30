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
// CheckSecrets_Arguments_vitest; the search is called here. Where the env files are, in
// folders below the root, committed or not, and in the main worktree of a linked one, has
// its cases in CheckSecrets_Where_vitest. What makes the repositories and runs the
// command is shared with it: TestLib_Repository.
open Vitest
open Expect
open TestLib_Repository

afterAll(cleanUp)

// The test's environment with these variables added to it, or put in the place of its own.
let environmentWith = (home, variables) => {
  let all = environment(home)
  variables->Array.forEach(((name, value)) => all->Dict.set(name, value))
  all
}

// A command run to its end in a repository, with the test's environment and these
// variables. The status is None when the command did not start or a signal ended it.
let runUnder = (repository, command, args, variables): ran => {
  let result = NodeJs.ChildProcess.spawnSync(
    command,
    args,
    {cwd: repository, env: environmentWith(repository, variables)},
  )
  {
    status: result.status->Nullable.make->Nullable.toOption,
    stdout: result.stdout->NodeJs.Buffer.toString,
    stderr: result.stderr->NodeJs.Buffer.toString,
  }
}

// A file of the repository given as bytes, in whatever folder of it.
let writeBytes = (repository, name, bytes) => {
  let path = `${repository}/${name}`
  path->NodeJs.Path.dirname->NodeJs.Fs.mkdirSyncWith({recursive: true})
  path->NodeJs.Fs.writeFileSync(bytes)
}

let stageBytes = (repository, name, bytes) => {
  repository->writeBytes(name, bytes)
  repository->git(["add", name])
}

// The exit status of a command like check-secrets and the first word of what it printed,
// run with these variables beside the test's own.
let checkWithUnder = (repository, script, args, variables) => {
  let result = repository->runUnder(script, args, variables)
  {
    status: result.status,
    answer: result.stdout->String.split(":")->Array.get(0)->Option.getOr(""),
    output: result.stdout ++ result.stderr,
  }
}

// The answer of the command of this repository, run with these variables.
let answerUnder = (repository, args, variables) => {
  let {status, answer} = repository->checkWithUnder(script, args, variables)
  (status, answer)
}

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

// Which values the search found: a "yes" has to tell each of them.
"check-secrets, the values the search found"->describe(() => {
  let foundAfter = steps => {
    let search = CheckSecrets_Searcher.make([
      "other-made-up-value",
      secret,
      "a-third-made-up-value",
    ])
    steps->Array.forEach(step => step(search))
    search.found()
  }
  "are none where no value is"->test(() => {
    foundAfter([feed("nothing of a value", ...)])->expect->toEqual([])
  })
  "are each value that was in a piece, once, in the order they were found"->test(() => {
    foundAfter([
      feed(`+${secret} and ${secret}`, ...),
      feed("nothing", ...),
      feed(`+other-made-up-value, ${secret}`, ...),
    ])
    ->expect
    ->toEqual([secret, "other-made-up-value"])
  })
  "have a value that was cut in two by the end of a piece"->test(() => {
    foundAfter([feed("+a-third-made", ...), feed("-up-value;", ...)])
    ->expect
    ->toEqual(["a-third-made-up-value"])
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
  // The staged changes are searched as a whole diff, its removed lines too: the commit
  // that takes a value out is answered "yes" as well.
  "says yes to the staged change that takes a value out of a tracked file"->test(() => {
    let repository = repository()
    repository->commit("config.js", `const key = "${secret}";\n`)
    repository->stage("config.js", `const key = "taken out";\n`)
    repository->answer([])->expect->toEqual((Some(1), "yes"))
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
// parser: the two differ on an unquoted `#` inside a value or at its start, which the
// shell hands to a program whole and the parser takes for the start of a comment; and on
// a line that the shell ends before the line does, at a `;`.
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
  // The parser reads no value at all of these lines.
  let hashFirst = "#made-up-0123456789"
  "finds an unquoted value that starts with a #, as the shell reads it"->test(() => {
    `KEY=${hashFirst}\n`->staged(hashFirst)->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds a value that starts with a # and has a comment after it"->test(() => {
    `KEY=${hashFirst} # a made-up account\n`
    ->staged(hashFirst)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  // The parser's value is the text up to the end of the line, which the staged file has
  // not: it holds the value alone.
  "finds the value of a line that the shell ends at a ; before the line ends"->test(() => {
    `KEY=${secret}; OTHER=1\n`->staged(secret)->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds the value that a second command of a line sets"->test(() => {
    `OTHER=1; KEY=${secret}\n`->staged(secret)->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds the value of a line that goes on with export after a ;"->test(() => {
    `KEY=${secret}; export KEY\n`->staged(secret)->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds the value that a line sets after a command which sets nothing"->test(() => {
    `A=first-made-up; export A; KEY=${secret}\n`
    ->staged(secret)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  // The staged file has no quote before the value, which a part of the line has.
  "finds a quoted value with a space and a # in it that follows a ;"->test(() => {
    let repository = repositoryOf(Some(`OTHER=1; KEY="made up # secret-0123"\n`))
    repository->stage("notes.txt", "the key is made up # secret-0123 today\n")
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds the second of two values that one export sets"->test(() => {
    `export A="first-made-up" KEY="${secret}"\n`
    ->staged(secret)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  "finds the second of two quoted values of a line with a && between them"->test(() => {
    `A="first-made-up" && KEY="${secret}"\n`
    ->staged(secret)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  "finds a value that declare sets, after another command of the line"->test(() => {
    `A=first-made-up; declare -x KEY=${secret}\n`
    ->staged(secret)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  "finds a value that is set with its output sent away"->test(() => {
    `KEY=${secret} >/dev/null\n`->staged(secret)->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds a value that is set inside an if"->test(() => {
    `if true; then KEY=${secret}; fi\n`
    ->staged(secret)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  "finds a value written with $'…', its \\n read as line ends"->test(() => {
    let repository = repositoryOf(
      Some(`KEY=$'made-up-first-line-0123\\nmade-up-second-line-4567'\n`),
    )
    repository->stage("key.txt", "made-up-first-line-0123\nmade-up-second-line-4567\n")
    repository->answer([])->expect->toEqual((Some(1), "yes"))
  })
  "finds the value of a line that goes on after a &&"->test(() => {
    `KEY=${secret} && export KEY\n`->staged(secret)->answer([])->expect->toEqual((Some(1), "yes"))
  })
  // A line of an example file, with a note in the place of the value: no reader has the
  // note for a value, and the file that holds the line is tracked.
  "does not look for a comment that follows the equals sign"->test(() => {
    `KEY=# get one from the dashboard\n`
    ->staged("# get one from the dashboard")
    ->answer([])
    ->expect
    ->toEqual((Some(0), "nothing was looked for"))
  })
  "says no with --tree to an env file that is a copy of a tracked example file"->test(() => {
    let example = `KEY=# get one from the dashboard\nOTHER=${secret}\n`
    let repository = repositoryOf(Some(example))
    repository->write(".env.example", example->String.replace(secret, ""))
    repository->git(["add", ".env.example"])
    repository->git(["commit", "-q", "-m", "an example file"])
    repository->answer(["--tree"])->expect->toEqual((Some(0), "no"))
  })
  // The parser gives the last value of a variable that is set twice: a key that was
  // replaced, the old one left above the new.
  "finds the first value of a variable that is set twice"->test(() => {
    `KEY="${secret}"\nKEY="another-made-up-value"\n`
    ->staged(secret)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  "reads a line of five thousand commands, and the lines after it"->test(() => {
    `LONG=${"a=1;"->String.repeat(5000)}\nKEY=${secret}\n`
    ->staged(secret)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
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
    // A link that leads nowhere in the file's place.
    repository->dangling(".env.test.local")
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

// The values are looked for as the bytes they are in UTF-8. Of an env file in another
// encoding they cannot be told: read as UTF-8 all the same, it gives values that no other
// file holds, and a "no" that says nothing. So the check says that it could not look.
"check-secrets, an env file that is no UTF-8 text"->describe(() => {
  let latin1 = text => text->NodeJs.Buffer.fromStringWithEncoding(NodeJs.StringEncoding.latin1)
  let utf16 = text => text->NodeJs.Buffer.fromStringWithEncoding(NodeJs.StringEncoding.utf16le)
  let littleEndianMark = NodeJs.Buffer.fromArray([0xff, 0xfe])
  let bigEndianMark = NodeJs.Buffer.fromArray([0xfe, 0xff])
  // A value with a character outside ASCII.
  let accented = "made-up-s\u00e9cret-0123456789"
  // A repository with a .env.local of these bytes, and a staged file of those.
  let staged = (envFile, bytes) => {
    let repository = repositoryOf(None)
    repository->writeBytes(".env.local", envFile)
    repository->stageBytes("config.js", bytes)
    repository
  }
  // How the command ended, whether it printed a "no", and whether it named the file.
  let said = (repository, args) => {
    let {status, output} = repository->check(args)
    (
      status,
      output->String.includes("no:"),
      output->String.includes(".env.local is not UTF-8 text: its line 1 has"),
    )
  }
  let couldNotLook = (Some(2), false, true)

  "exits 2 for a file in Latin-1, though the staged file holds the same bytes"->test(() => {
    `KEY=${accented}\n`
    ->latin1
    ->staged(`const key = "${accented}";\n`->latin1)
    ->said([])
    ->expect
    ->toEqual(couldNotLook)
  })
  "exits 2 for a file in UTF-16 with a byte order mark"->test(() => {
    NodeJs.Buffer.concat([littleEndianMark, `KEY=${secret}\n`->utf16])
    ->staged(`const key = "${secret}";\n`->NodeJs.Buffer.fromString)
    ->said([])
    ->expect
    ->toEqual(couldNotLook)
  })
  "exits 2 for a file in UTF-16 without a byte order mark"->test(() => {
    `KEY=${secret}\n`
    ->utf16
    ->staged(`const key = "${secret}";\n`->NodeJs.Buffer.fromString)
    ->said([])
    ->expect
    ->toEqual(couldNotLook)
  })
  "exits 2 for a file in big-endian UTF-16"->test(() => {
    NodeJs.Buffer.concat([bigEndianMark, `KEY=${secret}\n`->utf16->NodeJs.Buffer.swap16])
    ->staged(`const key = "${secret}";\n`->NodeJs.Buffer.fromString)
    ->said([])
    ->expect
    ->toEqual(couldNotLook)
  })
  "exits 2 for a UTF-16 file when the staged file is in UTF-16 too"->test(() => {
    `KEY=${secret}\n`
    ->utf16
    ->staged(`const key = "${secret}";\n`->utf16)
    ->said([])
    ->expect
    ->toEqual(couldNotLook)
  })
  [("--tree", ["--tree"]), ("--commits", ["--commits", "HEAD"])]->Array.forEach(((mode, args)) =>
    `exits 2 for such a file with ${mode} too`->test(
      () => {
        `KEY=${secret}\n`
        ->utf16
        ->staged(`const key = "${secret}";\n`->NodeJs.Buffer.fromString)
        ->said(args)
        ->expect
        ->toEqual(couldNotLook)
      },
    )
  )
  "exits 2 when one env file is no UTF-8 text, though another is"->test(() => {
    let repository =
      `KEY=${accented}\n`->latin1->staged(`const key = "another";\n`->NodeJs.Buffer.fromString)
    repository->write(".env", `OTHER=${secret}\n`)
    repository->said([])->expect->toEqual(couldNotLook)
  })
  "exits 2 for a file with a NUL byte in it"->test(() => {
    `KEY=${secret}\u0000\n`
    ->NodeJs.Buffer.fromString
    ->staged(`const key = "${secret}";\n`->NodeJs.Buffer.fromString)
    ->said([])
    ->expect
    ->toEqual(couldNotLook)
  })
  "finds a value with a character outside ASCII of a file in UTF-8"->test(() => {
    `KEY=${accented}\n`
    ->NodeJs.Buffer.fromString
    ->staged(`const key = "${accented}";\n`->NodeJs.Buffer.fromString)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
  })
  "says no to that value staged in Latin-1: those are other bytes"->test(() => {
    `KEY=${accented}\n`
    ->NodeJs.Buffer.fromString
    ->staged(`const key = "${accented}";\n`->latin1)
    ->answer([])
    ->expect
    ->toEqual((Some(0), "no"))
  })
  "reads a file in UTF-8 that starts with a byte order mark"->test(() => {
    `\uFEFFKEY=${secret}\n`
    ->NodeJs.Buffer.fromString
    ->staged(`const key = "${secret}";\n`->NodeJs.Buffer.fromString)
    ->answer([])
    ->expect
    ->toEqual((Some(1), "yes"))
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

  // A file's name is bytes for git and for the system, and not always valid UTF-8. Not
  // every system can hold such a file: macOS refuses to make one. Where it cannot be
  // made, the case is passed over, and said to be.
  let oddName = folder =>
    NodeJs.Buffer.concat([
      `${folder}/made-up-`->NodeJs.Buffer.fromString,
      NodeJs.Buffer.fromArray([0xff, 0xfe]),
      ".txt"->NodeJs.Buffer.fromString,
    ])
  let holdsOddNames = try {
    folder()->oddName->TestLib_NodeJsGaps.Fs.writeFileAtSync(""->NodeJs.Buffer.fromString)
    true
  } catch {
  | JsExn(_) => false
  }
  let inOddName = () => {
    let repository = repository()
    repository
    ->oddName
    ->TestLib_NodeJsGaps.Fs.writeFileAtSync(
      `the key is ${secret} today\n`->NodeJs.Buffer.fromString,
    )
    repository->git(["add", "-A"])
    repository->git(["commit", "-q", "-m", "a file with a name that is not UTF-8"])
    repository->answer(["--tree"])->expect->toEqual((Some(1), "yes"))
  }
  let name = "finds a value in a tracked file whose name is not valid UTF-8"
  if holdsOddNames {
    name->test(inOddName)
  } else {
    name->Skip.test(inOddName)
  }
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

// What git shows is not left to the git configuration of the person who runs the check,
// nor to the variables of their environment: the check asks git for all it reads. Each
// setting here hides a part of the commits from a plain `git log -p`.
"check-secrets, whatever the git configuration of the person who runs it"->describe(() => {
  // A configuration of the person's own, the file GIT_CONFIG_GLOBAL names, of these lines.
  let configured = lines => {
    let path = `${folder()}/gitconfig`
    path->NodeJs.Fs.writeFileSync(`${lines->Array.join("\n")}\n`->NodeJs.Buffer.fromString)
    [("GIT_CONFIG_GLOBAL", path)]
  }
  // The same settings given by the environment, which goes before a file.
  let inEnvironment = settings =>
    [("GIT_CONFIG_COUNT", settings->Array.length->Int.toString)]->Array.concat(
      settings->Array.flatMapWithIndex(((name, value), index) => [
        (`GIT_CONFIG_KEY_${index->Int.toString}`, name),
        (`GIT_CONFIG_VALUE_${index->Int.toString}`, value),
      ]),
    )
  // Every setting found that takes something away from what git shows, or puts
  // something into it, and the variables that do the same.
  let everything = () => {
    let attributes = `${folder()}/attributes`
    attributes->NodeJs.Fs.writeFileSync("* diff=hidden\n*.txt -diff\n"->NodeJs.Buffer.fromString)
    configured([
      "[format]",
      "\tpretty = oneline",
      "[log]",
      "\tshowRoot = false",
      "\tdiffMerges = off",
      "\tshowSignature = true",
      "\tfollow = true",
      "\tdecorate = full",
      "\tabbrevCommit = true",
      "[i18n]",
      "\tlogOutputEncoding = UTF-16",
      "[diff]",
      "\texternal = true",
      "\tnoprefix = true",
      "\trelative = true",
      "\trenames = copies",
      "\tcontext = 0",
      "\tinterHunkContext = 0",
      "\tsuppressBlankEmpty = true",
      "\tsubmodule = log",
      "\tignoreSubmodules = all",
      "\talgorithm = histogram",
      "\tcolorMoved = zebra",
      "\twsErrorHighlight = all",
      `[diff "hidden"]`,
      "\ttextconv = true",
      "\tbinary = true",
      "\tcommand = true",
      "[color]",
      "\tui = always",
      "\tdiff = always",
      "[core]",
      "\tquotePath = true",
      "\tpager = false",
      "\tbigFileThreshold = 1",
      `\tattributesFile = ${attributes}`,
    ])->Array.concat([
      ("GIT_EXTERNAL_DIFF", "true"),
      ("GIT_DIFF_OPTS", "-u0"),
      ("GIT_PAGER", "false"),
      ("PAGER", "false"),
      ("GIT_PAGER_IN_USE", "true"),
    ])
  }

  // Each a repository and the range whose commits hold a value: in the body of a commit
  // message, in the root commit, in what a merge commit itself brought.
  let inMessage = () => {
    let repository = repository()
    repository->git([
      "commit",
      "-q",
      "--allow-empty",
      "-m",
      "a change",
      "-m",
      `the key is ${secret} today`,
    ])
    (repository, "HEAD~1..HEAD")
  }
  let inRoot = () => {
    let repository = folder()
    repository->git(["init", "-q", "-b", "main"])
    repository->write(".gitignore", ".env\n.env.*\n!.env.example\n")
    repository->write("config.js", `const key = "${secret}";\n`)
    repository->git(["add", "-A"])
    repository->git(["commit", "-q", "-m", "first"])
    repository->write(".env.local", `KEY=${secret}\n`)
    (repository, "HEAD")
  }
  let inMerge = () => {
    let repository = repository()
    repository->git(["checkout", "-q", "-b", "side"])
    repository->commit("side.txt", "side\n")
    repository->git(["checkout", "-q", "main"])
    repository->commit("main.txt", "main\n")
    repository->git(["merge", "-q", "--no-ff", "--no-commit", "side"])
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository->git(["commit", "-q", "-m", "merge side"])
    (repository, "HEAD~1..HEAD")
  }
  let found = ((repository, range), variables) =>
    repository->answerUnder(["--commits", range], variables)
  let yes = (Some(1), "yes")

  "finds a value in the body of a commit message with format.pretty set to oneline"->test(() => {
    inMessage()->found(configured(["[format]", "\tpretty = oneline"]))->expect->toEqual(yes)
  })
  "finds a value in a commit message with i18n.logOutputEncoding set to UTF-16"->test(() => {
    inMessage()
    ->found(configured(["[i18n]", "\tlogOutputEncoding = UTF-16"]))
    ->expect
    ->toEqual(yes)
  })
  "finds a value in the root commit with log.showRoot set to false"->test(() => {
    inRoot()->found(configured(["[log]", "\tshowRoot = false"]))->expect->toEqual(yes)
  })
  "finds a value that a merge commit itself brought with log.diffMerges set to off"->test(() => {
    inMerge()->found(configured(["[log]", "\tdiffMerges = off"]))->expect->toEqual(yes)
  })
  "finds the three when the environment gives the same settings"->test(() => {
    let variables = inEnvironment([
      ("format.pretty", "oneline"),
      ("log.showRoot", "false"),
      ("log.diffMerges", "off"),
    ])
    [inMessage(), inRoot(), inMerge()]
    ->Array.map(repository => repository->found(variables))
    ->expect
    ->toEqual([yes, yes, yes])
  })
  "finds the three with every such setting and variable at once"->test(() => {
    let variables = everything()
    [inMessage(), inRoot(), inMerge()]
    ->Array.map(repository => repository->found(variables))
    ->expect
    ->toEqual([yes, yes, yes])
  })
  "finds a staged value with every such setting and variable at once"->test(() => {
    let repository = repository()
    repository->stage("notes.txt", `the key is ${secret} today\n`)
    repository->answerUnder([], everything())->expect->toEqual(yes)
  })
  "finds a value in the tracked files with every such setting and variable at once"->test(() => {
    let repository = repository()
    repository->commit("notes.txt", `the key is ${secret} today\n`)
    repository->answerUnder(["--tree"], everything())->expect->toEqual(yes)
  })
  // A replace ref shows another commit in the place of the one that is there, and that
  // would be pushed: here the commit before it, which holds no value.
  "finds a value in a commit that a replace ref hides from git log"->test(() => {
    let repository = repository()
    repository->commit("config.js", `const key = "${secret}";\n`)
    repository->git(["replace", "HEAD", "HEAD~1"])
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual(yes)
  })
  // A graft gives a commit another parent than it has: here the last commit gets the
  // first one, so that the commit between them, which brought the value, is in no range.
  // It is in what would be pushed all the same.
  "finds a value in a commit that a graft takes out of the range"->test(() => {
    let repository = repository()
    let first = repository->gitOutput(["rev-parse", "HEAD"])
    repository->commit("config.js", `const key = "${secret}";\n`)
    repository->commit("config.js", `const key = "taken out";\n`)
    let last = repository->gitOutput(["rev-parse", "HEAD"])
    `${repository}/.git/info`->NodeJs.Fs.mkdirSyncWith({recursive: true})
    repository->write(".git/info/grafts", `${last} ${first}\n`)
    repository->answer(["--commits", `${first}..HEAD`])->expect->toEqual(yes)
  })
  // A commit says which encoding its message is in, and git reads it so. With
  // i18n.commitEncoding set, every commit says Latin-1, whatever was typed.
  let accented = "made-up-s\u00e9cret-0123456789"
  let withMessage = bytes => {
    let repository = repositoryOf(Some(`KEY=${accented}\n`))
    repository->git(["config", "i18n.commitEncoding", "ISO-8859-1"])
    let message = `${folder()}/message`
    message->NodeJs.Fs.writeFileSync(bytes)
    repository->git(["commit", "-q", "--allow-empty", "-F", message])
    repository
  }
  "finds a value in a message that is stored in UTF-8 in a commit that says Latin-1"->test(() => {
    withMessage(`the key is ${accented} today\n`->NodeJs.Buffer.fromString)
    ->answer(["--commits", "HEAD~1..HEAD"])
    ->expect
    ->toEqual(yes)
  })
  "finds it in the same commit when the configuration no longer says Latin-1"->test(() => {
    let repository = withMessage(`the key is ${accented} today\n`->NodeJs.Buffer.fromString)
    repository->git(["config", "--unset", "i18n.commitEncoding"])
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual(yes)
  })
  "finds a value in a message that is stored in Latin-1, as the commit says"->test(() => {
    withMessage(
      `the key is ${accented} today\n`->NodeJs.Buffer.fromStringWithEncoding(
        NodeJs.StringEncoding.latin1,
      ),
    )
    ->answer(["--commits", "HEAD~1..HEAD"])
    ->expect
    ->toEqual(yes)
  })
  // The commits are read as they are stored too, and a stored commit names its tree and
  // its parents by their ids: no text of the commit. An env file that holds the id of a
  // deployed commit must not stop the push of the commits made on top of it.
  let onTopOf = id => {
    let repository = repositoryOf(None)
    repository->write(".env.local", `DEPLOYED=${repository->gitOutput(["rev-parse", id])}\n`)
    repository->git(["commit", "-q", "--allow-empty", "-m", "a commit on top"])
    repository
  }
  "says no to the id of a commit's parent, which is no part of its message"->test(() => {
    onTopOf("HEAD")->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual((Some(0), "no"))
  })
  // The same of the time a commit was made at, which a build may write into an env file.
  "says no to the time a commit was made at"->test(() => {
    let repository = repositoryOf(None)
    repository->git(["commit", "-q", "--allow-empty", "-m", "a commit"])
    repository->write(
      ".env.local",
      `BUILT_AT=${repository->gitOutput(["log", "-1", "--format=%ct"])}\n`,
    )
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual((Some(0), "no"))
  })
  "says no to the id of a commit's tree"->test(() => {
    onTopOf("HEAD^{tree}")
    ->answer(["--commits", "HEAD~1..HEAD"])
    ->expect
    ->toEqual((Some(0), "no"))
  })
  // git is run in the top folder, of which the whole repository is the folder: a diff
  // of one folder alone would leave the rest of the repository out (diff.relative).
  "finds a staged value outside the folder it is run in with diff.relative set"->test(() => {
    let repository = repository()
    `${repository}/app`->NodeJs.Fs.mkdirSync
    repository->stage("config.js", `const key = "${secret}";\n`)
    let {status, answer} =
      `${repository}/app`->checkWithUnder(script, [], configured(["[diff]", "\trelative = true"]))
    (status, answer)->expect->toEqual(yes)
  })
  // git is given the place of a file of grafts by the check, and says a word about such
  // files before the reason of a failure: the reason is what the check hands on.
  "says why git failed, and not the first word git wrote"->test(() => {
    let repository = repository()
    repository->commit("config.js", `const key = "another";\n`)
    let {status, output} =
      repository->checkWithUnder(
        script,
        ["--commits", "HEAD~1..HEAD"],
        configured(["[diff]", "\torderFile = /a-made-up-folder/no-such-file"]),
      )
    (
      status,
      output->String.includes("hint:"),
      output->String.includes("/a-made-up-folder/no-such-file"),
    )
    ->expect
    ->toEqual((Some(2), false, true))
  })
  // git shows the name of a file with its bytes outside ASCII written as numbers, unless
  // it is told not to (core.quotePath).
  "finds a value with a character outside ASCII in the name of a staged file"->test(() => {
    let accented = "made-up-s\u00e9cret-0123456789"
    let repository = repositoryOf(Some(`KEY=${accented}\n`))
    repository->stage(`${accented}.txt`, "a file\n")
    repository->answer([])->expect->toEqual(yes)
  })
})

// A diff has a mark before every line: a value of several lines is not in it as it
// stands. It is found in the two files the diff is of, the old one and the new one.
"check-secrets, a value of several lines"->describe(() => {
  let lines = Array.fromInitializer(~length=12, index =>
    `made-up-line-${(index + 1)->Int.toString}-of-twelve`
  )
  let block = lines->Array.join("\n")
  let withBlock = () => repositoryOf(Some(`KEY="${block}"\n`))
  // The block with one of its lines another.
  let changed = lines->Array.mapWithIndex((line, index) => index == 6 ? "another line" : line)
  let yes = (Some(1), "yes")

  "finds it in a staged file"->test(() => {
    let repository = withBlock()
    repository->stage("key.txt", `${block}\n`)
    repository->answer([])->expect->toEqual(yes)
  })
  "finds it in a staged file between other lines, and not at the start of its first line"->test(
    () => {
      let repository = withBlock()
      repository->stage(
        "config.js",
        `const first = 1;\nconst key = \`${block}\`;\nconst last = 2;\n`,
      )
      repository->answer([])->expect->toEqual(yes)
    },
  )
  "finds it in the changes of a commit"->test(() => {
    let repository = withBlock()
    repository->commit("key.txt", `${block}\n`)
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual(yes)
  })
  "finds it in the message of a commit"->test(() => {
    let repository = withBlock()
    repository->git(["commit", "-q", "--allow-empty", "-m", "a change", "-m", block])
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual(yes)
  })
  "finds it in a staged file that does not end with a line end"->test(() => {
    let repository = withBlock()
    repository->stage("key.txt", block)
    repository->answer([])->expect->toEqual(yes)
  })
  // The env file gives the line ends as \n inside double quotes, as a key often is kept.
  "finds a value whose line ends are written as \\n in the env file"->test(() => {
    let repository = repositoryOf(Some(`KEY="${lines->Array.join("\\n")}"\n`))
    repository->stage("key.txt", `${block}\n`)
    repository->answer([])->expect->toEqual(yes)
  })
  "finds it in a staged file with CRLF line ends"->test(() => {
    let repository = withBlock()
    repository->stage("key.txt", `${lines->Array.join("\r\n")}\r\n`)
    repository->answer([])->expect->toEqual(yes)
  })
  "finds it in a tracked file with CRLF line ends"->test(() => {
    let repository = repositoryOf(None)
    repository->commit("key.txt", `${lines->Array.join("\r\n")}\r\n`)
    repository->write(".env.local", `KEY="${block}"\n`)
    repository->answer(["--tree"])->expect->toEqual(yes)
  })
  // The change is of one line, in the middle: the value is whole in the new file only
  // with the unchanged lines around the change, more of them than git shows by itself.
  "finds it when a staged change of one line makes it whole"->test(() => {
    let repository = withBlock()
    repository->commit("key.txt", `${changed->Array.join("\n")}\n`)
    repository->stage("key.txt", `${block}\n`)
    repository->answer([])->expect->toEqual(yes)
  })
  "finds it when a commit's change of one line makes it whole"->test(() => {
    let repository = withBlock()
    repository->commit("key.txt", `${changed->Array.join("\n")}\n`)
    repository->commit("key.txt", `${block}\n`)
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual(yes)
  })
  // The commit that takes a value out is answered "yes", as for a value of one line.
  "says yes to the staged change of one line that breaks it"->test(() => {
    let repository = repositoryOf(None)
    repository->commit("key.txt", `${block}\n`)
    repository->write(".env.local", `KEY="${block}"\n`)
    repository->stage("key.txt", `${changed->Array.join("\n")}\n`)
    repository->answer([])->expect->toEqual(yes)
  })
  // An unchanged empty line has no mark with diff.suppressBlankEmpty, colours put their
  // codes between a mark and its line, and the number of unchanged lines git shows is
  // the configuration's (diff.context) and the environment's (GIT_DIFF_OPTS): none of
  // them is left to those.
  "finds a value with an empty line in it, whatever the configuration says of a diff"->test(() => {
    let spaced = lines->Array.mapWithIndex((line, index) => index == 3 ? "" : line)
    let repository = repositoryOf(Some(`KEY="${spaced->Array.join("\n")}"\n`))
    repository->commit(
      "key.txt",
      `${spaced
        ->Array.mapWithIndex((line, index) => index == 6 ? "another line" : line)
        ->Array.join("\n")}\n`,
    )
    repository->stage("key.txt", `${spaced->Array.join("\n")}\n`)
    let path = `${folder()}/gitconfig`
    path->NodeJs.Fs.writeFileSync(
      "[diff]\n\tsuppressBlankEmpty = true\n\tcontext = 0\n[color]\n\tui = always\n"->NodeJs.Buffer.fromString,
    )
    repository
    ->answerUnder([], [("GIT_CONFIG_GLOBAL", path), ("GIT_DIFF_OPTS", "-u0")])
    ->expect
    ->toEqual(yes)
  })
  // The marks are taken off the lines of each file apart: a removed line and an added
  // one are next to each other in the diff, and in no file.
  "says no when a removed line and an added one would make it up together"->test(() => {
    let repository = repositoryOf(Some(`KEY="made-up-first-line-0123\nmade-up-second-line-4567"\n`))
    repository->commit("key.txt", "made-up-first-line-0123\nlast\n")
    repository->stage("key.txt", "made-up-second-line-4567\nlast\n")
    repository->answer([])->expect->toEqual((Some(0), "no"))
  })
  "says no when its lines are the end of one staged file and the start of the next"->test(() => {
    let repository = repositoryOf(Some(`KEY="made-up-first-line-0123\nmade-up-second-line-4567"\n`))
    repository->stage("a.txt", "made-up-first-line-0123\n")
    repository->stage("b.txt", "made-up-second-line-4567\n")
    repository->answer([])->expect->toEqual((Some(0), "no"))
  })
  // A key that was replaced, the old one left above the new in the env file.
  "finds the first value of a variable that is set twice"->test(() => {
    let old = lines->Array.map(line => `old-${line}`)->Array.join("\n")
    let repository = repositoryOf(Some(`KEY="${old}"\nKEY="${block}"\n`))
    repository->stage("key.txt", `${old}\n`)
    repository->answer([])->expect->toEqual(yes)
  })
  "finds the first value of such a variable when its line ends are written as \\n"->test(() => {
    let old = lines->Array.map(line => `old-${line}`)
    let repository = repositoryOf(
      Some(`KEY="${old->Array.join("\\n")}"\nKEY="${lines->Array.join("\\n")}"\n`),
    )
    repository->stage("key.txt", `${old->Array.join("\n")}\n`)
    repository->answer([])->expect->toEqual(yes)
  })
  "finds a value whose line ends are written as \\r\\n in the env file"->test(() => {
    let repository = repositoryOf(Some(`KEY="${lines->Array.join("\\r\\n")}"\n`))
    repository->stage("key.txt", `${lines->Array.join("\r\n")}\r\n`)
    repository->answer([])->expect->toEqual(yes)
  })
  // The value of several lines has git show more unchanged lines around a change. A
  // value of one line that stands among them is no part of the change: it is looked for
  // in the three lines around a change, as without the long value.
  let manifest = changed =>
    Array.fromInitializer(~length=40, index =>
      switch index {
      | 1 => ` "name": "a-made-up-application",`
      | index if index == changed => "a changed line"
      | index => `line ${index->Int.toString}`
      }
    )->Array.join("\n") ++ "\n"
  let withName = () => {
    let repository = repositoryOf(Some(`KEY="${block}"\nNAME=a-made-up-application\n`))
    repository->commit("manifest.json", manifest(-1))
    repository
  }
  "says no to a value of one line that stands far from a staged change"->test(() => {
    let repository = withName()
    repository->stage("manifest.json", manifest(9))
    repository->answer([])->expect->toEqual((Some(0), "no"))
  })
  "says no to it in the changes of a commit too"->test(() => {
    let repository = withName()
    repository->commit("manifest.json", manifest(9))
    repository->answer(["--commits", "HEAD~1..HEAD"])->expect->toEqual((Some(0), "no"))
  })
  "says yes to it within the three lines around a staged change, as ever"->test(() => {
    let repository = withName()
    repository->stage("manifest.json", manifest(4))
    repository->answer([])->expect->toEqual(yes)
  })
  // In single quotes the two characters \r before a line end are those two characters,
  // to every reader.
  let escaped = "made-up-first-line-0123\\r\nmade-up-second-line-4567"
  "finds in a tracked file a value that has the two characters \\r before a line end"->test(() => {
    let repository = repositoryOf(None)
    repository->commit("key.txt", `${escaped}\n`)
    repository->write(".env.local", `KEY='${escaped}'\n`)
    repository->answer(["--tree"])->expect->toEqual(yes)
  })
  "finds such a value in a staged file"->test(() => {
    let repository = repositoryOf(Some(`KEY='${escaped}'\n`))
    repository->stage("key.txt", `${escaped}\n`)
    repository->answer([])->expect->toEqual(yes)
  })
  "says no to a staged file that holds only a part of it"->test(() => {
    let repository = withBlock()
    repository->stage("key.txt", `${lines->Array.slice(~start=0, ~end=11)->Array.join("\n")}\n`)
    repository->answer([])->expect->toEqual((Some(0), "no"))
  })
})

// git runs a hook at the top of the working tree. For the hooks of a linked worktree it
// sets GIT_DIR too, and with that alone git takes whatever folder it is run in for the
// top: a hook that changes into a folder below the top has the check ask git from there.
"check-secrets, as a hook that changes into a folder below the top"->describe(() => {
  // A repository whose pre-commit hook runs the command in the folder app, and a linked
  // worktree of it. Each has a .env.local at its top, and a file with the value staged.
  let hooked = () => {
    let main = repository()
    let linked = `${folder()}/linked`
    main->git(["worktree", "add", "-q", "-b", "side", linked])
    linked->write(".env.local", `KEY=${secret}\n`)
    let hook = `${main}/.git/hooks/pre-commit`
    `${main}/.git/hooks`->NodeJs.Fs.mkdirSyncWith({recursive: true})
    hook->NodeJs.Fs.writeFileSyncWith(
      `#!/bin/sh\ncd app && exec "${script}"\n`->NodeJs.Buffer.fromString,
      {mode: 0o755},
    )
    [main, linked]->Array.forEach(tree => {
      `${tree}/app`->NodeJs.Fs.mkdirSync
      tree->stage("app/config.js", `const key = "${secret}";\n`)
    })
    (main, linked)
  }
  // Whether git made the commit, and whether the check said its "yes".
  let committing = tree => {
    let result =
      tree->run(
        "git",
        [
          "-c",
          "user.name=Test",
          "-c",
          "user.email=test@example.invalid",
          "commit",
          "-q",
          "-m",
          "x",
        ],
      )
    (
      result.status == Some(0),
      (result.stdout ++ result.stderr)->String.includes("yes: a value of .env.local"),
    )
  }
  "stops the commit in a linked worktree"->test(() => {
    let (_, linked) = hooked()
    linked->committing->expect->toEqual((false, true))
  })
  "stops the commit in the main working tree"->test(() => {
    let (main, _) = hooked()
    main->committing->expect->toEqual((false, true))
  })
  // git names the index to the hooks of the main working tree by a path from the top
  // (.git/index, or the index it made for a commit of some paths only). A hook that
  // names the repository itself and changes folder has git take that folder for the
  // top, and the index is not there: git reads an empty one, without a word.
  let exporting = (tree, mode) =>
    `${tree}/.git/hooks/pre-commit`->NodeJs.Fs.writeFileSyncWith(
      `#!/bin/sh\nexport GIT_DIR=$(git rev-parse --absolute-git-dir)\ncd app && exec "${script}" ${mode}\n`->NodeJs.Buffer.fromString,
      {mode: 0o755},
    )
  let commitWith = (tree, args) => {
    let result =
      tree->run(
        "git",
        [
          "-c",
          "user.name=Test",
          "-c",
          "user.email=test@example.invalid",
          "commit",
          "-q",
          "-m",
          "x",
        ]->Array.concat(args),
      )
    (
      result.status == Some(0),
      (result.stdout ++ result.stderr)->String.includes("yes: a value of .env.local"),
    )
  }
  "stops the commit when the hook names the repository itself before it changes folder"->test(
    () => {
      let (main, _) = hooked()
      main->exporting("")
      main->commitWith([])->expect->toEqual((false, true))
    },
  )
  // The file with the value is new: it is in the index, and in no commit.
  "stops it with --tree too, which lists the files of the index"->test(() => {
    let (main, _) = hooked()
    main->exporting("--tree")
    main->commitWith([])->expect->toEqual((false, true))
  })
  "stops the commit of one path, for which git names an index of its own"->test(() => {
    let (main, _) = hooked()
    main->exporting("")
    main->commitWith(["--", "app/config.js"])->expect->toEqual((false, true))
  })
  "stops a commit of all changed files, the value in one that was not staged"->test(() => {
    let repository = repository()
    `${repository}/app`->NodeJs.Fs.mkdirSync
    `${repository}/.git/hooks`->NodeJs.Fs.mkdirSyncWith({recursive: true})
    repository->write("app/config.js", `const key = "another";\n`)
    repository->git(["add", "-A"])
    repository->git(["commit", "-q", "-m", "a tracked file"])
    repository->write("app/config.js", `const key = "${secret}";\n`)
    repository->exporting("")
    repository->commitWith(["-a"])->expect->toEqual((false, true))
  })
  "stops the commit in a linked worktree with such a hook too"->test(() => {
    let (main, linked) = hooked()
    main->exporting("")
    linked->commitWith([])->expect->toEqual((false, true))
  })
  // git run with --git-dir and --work-tree gives its hooks GIT_WORK_TREE as `.`, which
  // names the top only as long as the hook stays there.
  "stops the commit of a git that was given --git-dir and --work-tree"->test(() => {
    let (main, _) = hooked()
    let result =
      folder()->run(
        "git",
        [
          `--git-dir=${main}/.git`,
          `--work-tree=${main}`,
          "-c",
          "user.name=Test",
          "-c",
          "user.email=test@example.invalid",
          "commit",
          "-q",
          "-m",
          "x",
        ],
      )
    (
      result.status == Some(0),
      (result.stdout ++ result.stderr)->String.includes("yes: a value of .env.local"),
    )
    ->expect
    ->toEqual((false, true))
  })
})

// The files of a folder kept in a repository that is somewhere else, as the settings of a
// home folder are kept: every git command names the repository and the folder
// (--git-dir, --work-tree), and git gives a hook the folder as a dot.
"check-secrets, as a hook of a repository kept apart from its working tree"->describe(() => {
  // The folder, with an env file at its top and one in a package; the repository, with a
  // pre-commit hook of these shell lines.
  let kept = hookLines => {
    let tree = folder()
    let repository = `${folder()}/repository.git`
    tree->git(["init", "-q", "-b", "main", "--separate-git-dir", repository])
    `${tree}/.git`->NodeJs.Fs.unlinkSync
    let git = args =>
      tree->gitOutput(
        [`--git-dir=${repository}`, `--work-tree=${tree}`]
        ->Array.concat(identity)
        ->Array.concat(args),
      )
    tree->write(".gitignore", ".env*\n")
    tree->write("packages/app/index.js", "export {};\n")
    git(["add", "-A"])->ignore
    git(["commit", "-q", "-m", "first"])->ignore
    tree->write(".env.local", `KEY=${secret}\n`)
    tree->write("packages/app/.env.local", "OTHER=another-made-up-value\n")
    `${repository}/hooks`->NodeJs.Fs.mkdirSyncWith({recursive: true})
    `${repository}/hooks/pre-commit`->NodeJs.Fs.writeFileSyncWith(
      `#!/bin/sh\n${hookLines}\n`->NodeJs.Buffer.fromString,
      {mode: 0o755},
    )
    (tree, repository, git)
  }
  // A commit tried from another folder, as with an alias of git that names the two:
  // whether git made it, and whether the hook said this.
  let committing = ((tree, repository, _), args, words) => {
    let result = folder()->run(
      "git",
      [`--git-dir=${repository}`, `--work-tree=${tree}`]
      ->Array.concat(identity)
      ->Array.concat(["commit", "-q", "-m", "x"])
      ->Array.concat(args),
    )
    (result.status == Some(0), (result.stdout ++ result.stderr)->String.includes(words))
  }
  let run = `exec "${NodeJs.Process.process->NodeJs.Process.execPath}" "${script}"`
  let withValue = ((tree, _, git) as kept) => {
    tree->write("config.js", `const key = "${secret}";\n`)
    git(["add", "config.js"])->ignore
    kept
  }
  let withAnother = ((tree, _, git) as kept) => {
    tree->write("config.js", `const key = "another";\n`)
    git(["add", "config.js"])->ignore
    kept
  }
  "stops the commit of a value when the hook stays at the top"->test(() => {
    kept(run)
    ->withValue
    ->committing([], "yes: a value of .env.local, packages/app/.env.local")
    ->expect
    ->toEqual((false, true))
  })
  "lets a commit without a value through when the hook stays at the top"->test(() => {
    kept(run)
    ->withAnother
    ->committing([], "no: no value of .env.local, packages/app/.env.local")
    ->expect
    ->toEqual((true, true))
  })
  "lets a commit of all changed files through there, with a tracked file deleted"->test(() => {
    let (tree, _, _) as kept = kept(run)
    `${tree}/packages/app/index.js`->NodeJs.Fs.unlinkSync
    tree->write(".gitignore", ".env*\nmore\n")
    kept
    ->committing(["-a"], "no: no value of .env.local, packages/app/.env.local")
    ->expect
    ->toEqual((true, true))
  })
  // In the package the env file of the top is not among those that would be read: the
  // value that is staged is the top's.
  "stops the commit, and gives no answer, when the hook has changed into a package folder"->test(
    () => {
      kept(`cd packages/app && ${run}`)
      ->withValue
      ->committing([], "could not look: the top of the working tree could not be told")
      ->expect
      ->toEqual((false, true))
    },
  )
  "gives no no there for a commit without a value either"->test(() => {
    let (made, said) =
      kept(`cd packages/app && ${run}`)->withAnother->committing([], "no: no value")
    (made, said)->expect->toEqual((false, false))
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
    // A link that leads nowhere in the file's place.
    repository->dangling(".env.local")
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
  "names the env file that is no UTF-8 text, and says what to do"->testPromise(async () => {
    let repository = staged(secret)
    repository->writeBytes(
      ".env.test.local",
      NodeJs.Buffer.fromArray([0xff, 0xfe, 0x4b, 0x00, 0x3d, 0x00]),
    )
    (await repository->answerIn([]))
    ->expect
    ->toEqual(
      CouldNotLook(
        ".env.test.local is not UTF-8 text: its line 1 has bytes that are no UTF-8, or a NUL byte, as a file in UTF-16 has. Its values cannot be read as they are: save the file as UTF-8",
      ),
    )
  })

  // GIT_DIR in git's environment, as git itself sets it for the hooks of a linked
  // worktree, and as a person sets it.
  let answerWith = (cwd, variables) =>
    CheckSecrets.answer(~cwd, ~arguments=[], ~environment=Some(environmentWith(cwd, variables)))
  // A linked worktree with a .env.local at its top and a value staged below it; and the
  // repository of that worktree, as git names it.
  let linked = () => {
    let main = repositoryOf(None)
    let linked = `${folder()}/linked`
    main->git(["worktree", "add", "-q", "-b", "side", linked])
    linked->write(".env.local", `KEY=${secret}\n`)
    `${linked}/app`->NodeJs.Fs.mkdirSync
    linked->stage("app/config.js", `const key = "${secret}";\n`)
    (linked, linked->gitOutput(["rev-parse", "--absolute-git-dir"]))
  }
  "finds the top of a linked worktree from a folder below it, with GIT_DIR set"->testPromise(
    async () => {
      let (linked, gitDir) = linked()
      (await `${linked}/app`->answerWith([("GIT_DIR", gitDir)]))
      ->expect
      ->toEqual(Yes({files: ".env.local", what: "the staged changes"}))
    },
  )
  "answers at the top of a linked worktree with GIT_DIR set"->testPromise(async () => {
    let (linked, gitDir) = linked()
    (await linked->answerWith([("GIT_DIR", gitDir)]))
    ->expect
    ->toEqual(Yes({files: ".env.local", what: "the staged changes"}))
  })
  "could not look from a folder outside the linked worktree GIT_DIR names"->testPromise(
    async () => {
      let (_, gitDir) = linked()
      let answer = await folder()->answerWith([("GIT_DIR", gitDir)])
      switch answer {
      | CouldNotLook(reason) =>
        reason->String.startsWith("the top of the working tree could not be told")
      | _ => false
      }
      ->expect
      ->toBe(true)
    },
  )
  // A repository kept apart from its working tree, which GIT_DIR names: the working
  // directory is the top, as git says.
  "takes the working directory for the top when GIT_DIR names a repository kept elsewhere"->testPromise(
    async () => {
      let repository = staged(secret)
      let apart = `${folder()}/repository.git`
      NodeJs.Fs.renameSync(~from=`${repository}/.git`, ~to_=apart)
      (await repository->answerWith([("GIT_DIR", apart)]))
      ->expect
      ->toEqual(Yes({files: ".env.local", what: "the staged changes"}))
    },
  )
  // A path that GIT_DIR names from the working directory names another one from any
  // other folder: git is asked where the check was started.
  let inner = () => {
    let outer = repositoryOf(None)
    let inner = `${outer}/inner`
    inner->NodeJs.Fs.mkdirSync
    inner->git(["init", "-q", "-b", "main"])
    `${inner}/app`->NodeJs.Fs.mkdirSync
    inner->write(".gitignore", ".env*\n")
    inner->write(".env.local", `KEY=${secret}\n`)
    inner->stage("config.js", `const key = "${secret}";\n`)
    inner
  }
  let yes = CheckSecrets.Yes({files: ".env.local", what: "the staged changes"})
  "answers for the repository a relative GIT_DIR names, and not the one around it"->testPromise(
    async () => {
      (await `${inner()}/app`->answerWith([("GIT_DIR", "../.git")]))->expect->toEqual(yes)
    },
  )
  "answers with a relative GIT_DIR in a repository that has none around it"->testPromise(
    async () => {
      let repository = staged(secret)
      `${repository}/app`->NodeJs.Fs.mkdirSync
      (await `${repository}/app`->answerWith([("GIT_DIR", "../.git")]))->expect->toEqual(yes)
    },
  )
  // git lists the files of the folder it is run in: it is asked for those of the top.
  let inTree = variables => {
    let repository = repository()
    `${repository}/app`->NodeJs.Fs.mkdirSync
    repository->commit("app/notes.txt", "notes\n")
    repository->commit("config.js", `const key = "${secret}";\n`)
    CheckSecrets.answer(
      ~cwd=`${repository}/app`,
      ~arguments=["--tree"],
      ~environment=Some(environmentWith(repository, variables)),
    )
  }
  let inFiles = CheckSecrets.Yes({
    files: ".env.local",
    what: "the tracked files and the staged changes",
  })
  "reads the tracked files of the whole repository with --tree, from a folder below the top"->testPromise(
    async () => {
      (await inTree([]))->expect->toEqual(inFiles)
    },
  )
  "reads them from there with a relative GIT_DIR too"->testPromise(async () => {
    (await inTree([("GIT_DIR", "../.git")]))->expect->toEqual(inFiles)
  })
  // The index git is told by a path from the top, in a folder below the top.
  let below = () => {
    let repository = staged(secret)
    `${repository}/app`->NodeJs.Fs.mkdirSync
    repository
  }
  "reads an index named by a path from the top, with GIT_WORK_TREE a dot"->testPromise(async () => {
    (await `${below()}/app`->answerWith([("GIT_WORK_TREE", "."), ("GIT_INDEX_FILE", ".git/index")]))
    ->expect
    ->toEqual(yes)
  })
  "reads it with GIT_DIR set"->testPromise(async () => {
    let repository = below()

    (
      await `${repository}/app`->answerWith([
        ("GIT_DIR", `${repository}/.git`),
        ("GIT_INDEX_FILE", ".git/index"),
      ])
    )
    ->expect
    ->toEqual(yes)
  })
  "reads it with nothing else set"->testPromise(async () => {
    (await `${below()}/app`->answerWith([("GIT_INDEX_FILE", ".git/index")]))->expect->toEqual(yes)
  })
  "reads another index than the repository's own, by an absolute path"->testPromise(async () => {
    let repository = repository()
    let other = `${folder()}/index`
    // The staged value is in the other index only.
    repository->write("notes.txt", `the key is ${secret} today\n`)
    repository->runUnder("git", ["add", "--", "notes.txt"], [("GIT_INDEX_FILE", other)])->ignore
    (await repository->answerWith([("GIT_INDEX_FILE", other)]))->expect->toEqual(yes)
  })
  // A path that is not absolute may be meant from the working directory, from where git
  // reads it when it takes that folder for the top, or from the top of the working tree,
  // from where git names it for a hook. It is taken when it can mean one file only.
  "reads an index named by a path from the working directory, where there is none from the top"->testPromise(
    async () => {
      (
        await `${below()}/app`->answerWith([
          ("GIT_DIR", "../.git"),
          ("GIT_INDEX_FILE", "../.git/index"),
        ])
      )
      ->expect
      ->toEqual(yes)
    },
  )
  "reads an index that is the same file from both folders"->testPromise(async () => {
    (await below()->answerWith([("GIT_DIR", ".git"), ("GIT_INDEX_FILE", ".git/index")]))
    ->expect
    ->toEqual(yes)
  })
  // The repository inside another one: from the working directory the path names its
  // own index, with the value staged, and from its top the index of the outer one.
  [("the staged changes", []), ("--tree", ["--tree"])]->Array.forEach(((mode, arguments)) =>
    `could not look, for ${mode}, when the path names one index from the working directory and another from the top`->testPromise(
      async () => {
        let inner = inner()
        let answer = await CheckSecrets.answer(
          ~cwd=`${inner}/app`,
          ~arguments,
          ~environment=Some(
            environmentWith(inner, [("GIT_DIR", "../.git"), ("GIT_INDEX_FILE", "../.git/index")]),
          ),
        )
        switch answer {
        | CouldNotLook(reason) =>
          reason->String.startsWith(
            "the index that GIT_INDEX_FILE names (../.git/index) could be two files",
          )
        | _ => false
        }
        ->expect
        ->toBe(true)
      },
    )
  )
  // git reads an index that is not there as an empty one.
  let reasonOf = answer =>
    switch answer {
    | CheckSecrets.CouldNotLook(reason) => reason
    | _ => "an answer"
    }
  "could not look when the index that is named is not there"->testPromise(async () => {
    (await below()->answerWith([("GIT_INDEX_FILE", "no-such-folder/index")]))
    ->reasonOf
    ->String.startsWith("the index that GIT_INDEX_FILE names (no-such-folder/index) is not there")
    ->expect
    ->toBe(true)
  })
  "could not look when it is named by an absolute path and is not there"->testPromise(async () => {
    (await below()->answerWith([("GIT_INDEX_FILE", `${folder()}/index`)]))
    ->reasonOf
    ->String.startsWith("the index that GIT_INDEX_FILE names")
    ->expect
    ->toBe(true)
  })
  // The other paths git takes from its environment: from which folder one that is not
  // absolute is meant, nothing says.
  [
    ("GIT_OBJECT_DIRECTORY", ".git/objects"),
    ("GIT_COMMON_DIR", ".git"),
    (
      "GIT_ALTERNATE_OBJECT_DIRECTORIES",
      `/an-absolute-folder${NodeJs.Path.delimiter}a-folder/objects`,
    ),
    ("GIT_SHALLOW_FILE", ".git/shallow"),
    ("GIT_CONFIG_GLOBAL", "gitconfig"),
  ]->Array.forEach(((name, path)) =>
    `could not look when ${name} names a path that is not absolute`->testPromise(
      async () => {
        (await below()->answerWith([(name, path)]))
        ->reasonOf
        ->String.startsWith(`${name} names a path that is not absolute`)
        ->expect
        ->toBe(true)
      },
    )
  )
  "answers when such a variable names an absolute path"->testPromise(async () => {
    let repository = below()

    (
      await `${repository}/app`->answerWith([
        ("GIT_OBJECT_DIRECTORY", `${repository}/.git/objects`),
      ])
    )
    ->expect
    ->toEqual(yes)
  })
  // What git gives the hooks of a command that was given --work-tree.
  "finds the top from a folder below it when GIT_WORK_TREE is a dot"->testPromise(async () => {
    let repository = staged(secret)
    `${repository}/app`->NodeJs.Fs.mkdirSync

    (
      await `${repository}/app`->answerWith([
        ("GIT_DIR", `${repository}/.git`),
        ("GIT_WORK_TREE", "."),
      ])
    )
    ->expect
    ->toEqual(yes)
  })
  "could not look in a linked worktree when GIT_DIR names the main repository"->testPromise(
    async () => {
      let (linked, _) = linked()
      let main = linked->gitOutput(["rev-parse", "--path-format=absolute", "--git-common-dir"])
      let answer = await `${linked}/app`->answerWith([("GIT_DIR", main)])
      switch answer {
      | CouldNotLook(reason) =>
        reason->String.startsWith("the top of the working tree could not be told")
      | _ => false
      }
      ->expect
      ->toBe(true)
    },
  )
  // A repository kept apart from its working tree, with nothing in the tree that leads to
  // it (the files of a home folder, kept so): git takes the folder it is asked in for
  // the top, and what tells whether it is the top is the index, whose files are there
  // as it has them at the top only.
  let apart = () => {
    let repository = repositoryOf(None)
    repository->write(".gitignore", ".env*\n")
    repository->write("app/index.js", "export {};\n")
    repository->git(["add", "-A"])
    repository->git(["commit", "-q", "-m", "a folder"])
    repository->write(".env.local", `KEY=${secret}\n`)
    repository->stage("config.js", `const key = "${secret}";\n`)
    let apart = `${folder()}/repository.git`
    NodeJs.Fs.renameSync(~from=`${repository}/.git`, ~to_=apart)
    (repository, apart)
  }
  let topNotTold = answer =>
    switch answer {
    | CheckSecrets.CouldNotLook(reason) =>
      reason->String.startsWith(
        "the top of the working tree could not be told: git does not find the repository that GIT_DIR names",
      )
    | _ => false
    }
  "could not look in a folder below the top of a repository kept elsewhere"->testPromise(
    async () => {
      let (repository, apart) = apart()
      (await `${repository}/app`->answerWith([("GIT_DIR", apart)]))->topNotTold->expect->toBe(true)
    },
  )
  // An env file below the folder is no sign that the folder is the top: the top's env
  // file, with the value that is staged, is not among those that would be read.
  "could not look there when the folder has an env file of its own"->testPromise(async () => {
    let (repository, apart) = apart()
    repository->write("app/.env.local", "OTHER=another-made-up-value\n")
    (await `${repository}/app`->answerWith([("GIT_DIR", apart), ("GIT_WORK_TREE", ".")]))
    ->topNotTold
    ->expect
    ->toBe(true)
  })
  // A file of the same name and content at the same path below the folder is not the
  // file the index took down.
  "could not look there when the folder has files with the names and the content of the top's"->testPromise(
    async () => {
      let (repository, apart) = apart()
      repository->write("app/README.md", "# a test\n")
      repository->write("app/.gitignore", ".env*\n")
      repository->write("app/app/index.js", "export {};\n")
      (await `${repository}/app`->answerWith([("GIT_DIR", apart)]))->topNotTold->expect->toBe(true)
    },
  )
  "answers at the top of such a repository"->testPromise(async () => {
    let (repository, apart) = apart()
    (await repository->answerWith([("GIT_DIR", apart)]))->expect->toEqual(yes)
  })
  "answers at the top with the working tree named by a dot, as git names it to a hook"->testPromise(
    async () => {
      let (repository, apart) = apart()
      (await repository->answerWith([("GIT_DIR", apart), ("GIT_WORK_TREE", ".")]))
      ->expect
      ->toEqual(yes)
    },
  )
  // Not every file of the index has to be there: one that is as the index has it is
  // enough.
  "answers at the top when tracked files are deleted, changed or not checked out"->testPromise(
    async () => {
      let (repository, apart) = apart()
      let git = args =>
        repository
        ->runUnder("git", args, [("GIT_DIR", apart), ("GIT_WORK_TREE", repository)])
        ->ignore
      git(["update-index", "--skip-worktree", "app/index.js"])
      `${repository}/app/index.js`->NodeJs.Fs.unlinkSync
      `${repository}/README.md`->NodeJs.Fs.unlinkSync
      repository->write(".gitignore", ".env*\nmore\n")
      (await repository->answerWith([("GIT_DIR", apart)]))->expect->toEqual(yes)
    },
  )
  "says that nothing was looked for at the top of such a repository that has no env file"->testPromise(
    async () => {
      let (repository, apart) = apart()
      `${repository}/.env.local`->NodeJs.Fs.unlinkSync
      (await repository->answerWith([("GIT_DIR", apart)]))
      ->expect
      ->toEqual(NothingLookedFor(CheckSecrets_Files.noneIn(repository->NodeJsGaps.Fs.realpathSync)))
    },
  )
  // No file of the index is as the index has it: nothing says that this is the top.
  "could not look at the top when every tracked file was changed since the index was written"->testPromise(
    async () => {
      let (repository, apart) = apart()
      ["README.md", ".gitignore", "app/index.js", "config.js"]->Array.forEach(
        name => repository->write(name, "changed\n"),
      )
      (await repository->answerWith([("GIT_DIR", apart)]))->topNotTold->expect->toBe(true)
    },
  )
  // A git that is run in a folder below the top with the same environment, as a hook
  // does that changes folder and asks for the status, takes a file it finds there at a
  // path of the index, with the same content, for the index's own, and writes it down
  // so: that file is then in the folder as the index has it. The other files of the
  // index are still at the top as the index has them.
  "could not look below the top after git was run there and took a file of the same content for the index's"->testPromise(
    async () => {
      let (repository, apart) = apart()
      repository->write("app/README.md", "# a test\n")
      let variables = [("GIT_DIR", apart), ("GIT_WORK_TREE", ".")]
      `${repository}/app`->runUnder("git", ["status"], variables)->ignore
      (await `${repository}/app`->answerWith(variables))->topNotTold->expect->toBe(true)
    },
  )
  "git has then written that file down as the index's: it is not among those that are changed there"->test(
    () => {
      let (repository, apart) = apart()
      repository->write("app/README.md", "# a test\n")
      let variables = [("GIT_DIR", apart), ("GIT_WORK_TREE", ".")]
      `${repository}/app`->runUnder("git", ["status"], variables)->ignore

      (`${repository}/app`->runUnder("git", ["diff-files", "--name-only"], variables)).stdout
      ->String.split("\n")
      ->Array.includes("README.md")
      ->expect
      ->toBe(false)
    },
  )
  // A second name of a tracked file below the top is the very file the index took down.
  "could not look below the top when a file there is a hard link of a tracked file at the same path"->testPromise(
    async () => {
      let (repository, apart) = apart()
      TestLib_NodeJsGaps.Fs.linkSync(
        ~existingPath=`${repository}/README.md`,
        ~newPath=`${repository}/app/README.md`,
      )
      (await `${repository}/app`->answerWith([("GIT_DIR", apart)]))->topNotTold->expect->toBe(true)
    },
  )
  // git leaves a file it could not look at out of those it reports as changed, with a
  // word on its standard error, and ends with 0.
  "could not look when git could not look at a file of the index in the folder"->testPromise(
    async () => {
      let (repository, apart) = apart()
      TestLib_NodeJsGaps.Fs.symlinkSync(~target="app", ~path=`${repository}/app/app`)
      (await `${repository}/app`->answerWith([("GIT_DIR", apart)]))
      ->reasonOf
      ->String.startsWith("git diff-files could not look at every file")
      ->expect
      ->toBe(true)
    },
  )

  // git names the repository to a hook at the top by a path from there (.git). A hook
  // that has changed into a repository inside the working tree, a clone or a submodule,
  // has the same path name that inner repository, while the working tree it is given is
  // the outer one.
  let nested = () => {
    let outer = staged(secret)
    let nest = `${outer}/nest`
    nest->NodeJs.Fs.mkdirSync
    nest->git(["init", "-q", "-b", "main"])
    nest->write("a.txt", "nothing\n")
    nest->git(["add", "a.txt"])
    nest->git(["commit", "-q", "-m", "inside"])
    `${outer}/app`->NodeJs.Fs.mkdirSync
    outer
  }
  "could not look when a GIT_DIR that is no absolute path names another repository from the working directory than from the working tree"->testPromise(
    async () => {
      let outer = nested()
      let answer = await `${outer}/nest`->answerWith([
        ("GIT_DIR", ".git"),
        ("GIT_WORK_TREE", outer),
      ])
      answer
      ->reasonOf
      ->String.startsWith("the repository that GIT_DIR names (.git) could be two")
      ->expect
      ->toBe(true)
    },
  )
  "could not look so for the commits of a range either"->testPromise(async () => {
    let outer = nested()
    outer->git(["commit", "-q", "-m", "with the value"])
    let answer = await CheckSecrets.answer(
      ~cwd=`${outer}/nest`,
      ~arguments=["--commits", "HEAD"],
      ~environment=Some(environmentWith(outer, [("GIT_DIR", ".git"), ("GIT_WORK_TREE", outer)])),
    )
    answer
    ->reasonOf
    ->String.startsWith("the repository that GIT_DIR names (.git) could be two")
    ->expect
    ->toBe(true)
  })
  "answers when such a GIT_DIR names one repository only"->testPromise(async () => {
    let outer = nested()
    (await `${outer}/app`->answerWith([("GIT_DIR", "../.git"), ("GIT_WORK_TREE", outer)]))
    ->expect
    ->toEqual(yes)
  })
  // With the working tree named and no GIT_DIR, git finds the repository from the
  // working directory: inside the clone, the clone's.
  "could not look when the working tree GIT_WORK_TREE names is that of another repository than the one of the working directory"->testPromise(
    async () => {
      let outer = nested()
      (await `${outer}/nest`->answerWith([("GIT_WORK_TREE", outer)]))
      ->reasonOf
      ->String.startsWith("the working tree that GIT_WORK_TREE names")
      ->expect
      ->toBe(true)
    },
  )
  "answers with the working tree named and no GIT_DIR in a folder of the repository itself"->testPromise(
    async () => {
      let outer = nested()
      (await `${outer}/app`->answerWith([("GIT_WORK_TREE", outer)]))->expect->toEqual(yes)
    },
  )
  "takes git's word for the top when GIT_WORK_TREE is set beside GIT_DIR"->testPromise(async () => {
    let (linked, gitDir) = linked()
    (await folder()->answerWith([("GIT_DIR", gitDir), ("GIT_WORK_TREE", linked)]))
    ->expect
    ->toEqual(Yes({files: ".env.local", what: "the staged changes"}))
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
    ->toEqual((
      2,
      "usage: check-secrets [--tree | --commits <range>]\n       check-secrets install-hooks [--check] [--hooks-dir <folder>]",
    ))
  })
})

// What keeps the status of a "yes" when something is thrown that nothing catches, or when
// the process has nothing left to do before it came to its end: a process of node that
// loads the compiled check, calls the guard, and does what the guard is there for. That
// the check calls the guard is shown by the command itself, with its output closed
// (CheckSecrets_Report_vitest): what a process is told of a closed output is an error
// nobody takes, and without the guard that ends it with another status.
"check-secrets, what keeps the status of a yes"->describe(() => {
  // How a process of node ended that ran this code, and what it wrote as errors.
  let ended = code => {
    let result =
      root->run(
        NodeJs.Process.process->NodeJs.Process.execPath,
        [
          "--input-type=module",
          "-e",
          `const check = await import(${JSON.stringifyAny(
              `${root}/src/CheckSecrets.res.mjs`,
            )->Option.getOr("")});\n${code}`,
        ],
      )
    (result.status, result.stderr)
  }
  "what is thrown and not caught ends the process with the status of the answer, and no word"->test(
    () => {
      ended(
        `check.endAs(${CheckSecrets.yes->Int.toString});
setTimeout(() => { throw new Error("made up"); }, 0);`,
      )
      ->expect
      ->toEqual((Some(CheckSecrets.yes), ""))
    },
  )
  // Node ends a process that waits for what never comes with a status of its own, 13.
  "a process with nothing left to do ends with the status of the answer"->test(() => {
    ended(
      `check.endAs(${CheckSecrets.yes->Int.toString});
await new Promise(() => {});`,
    )
    ->expect
    ->toEqual((Some(CheckSecrets.yes), ""))
  })
})
