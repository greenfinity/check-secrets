// What a "yes" says below its first line: which value is meant, by the env file and the
// variable that has it, and where it is. The command, bin/check-secrets.mjs, is run on
// small git repositories made for the test (TestLib_Repository), with made-up values in
// made-up env files; the cases of the lines themselves call CheckSecrets_Report without a
// process. The tests run from the repository root, after a build, as those of
// CheckSecrets_vitest.
//
// In every case that runs the command the whole output is compared, or it is asked that no
// value is in it: the lines name files, variables and commits, and never a value.
open Vitest
open Expect
open TestLib_Repository

afterAll(cleanUp)

let second = "made-up-second-9876543210"
let third = "made-up-third-5555555555"

let advice = "Do not commit or push it; take it out first."

// How the command ended, and what it printed on either output, line by line.
let told = (repository, args) => {
  let {status, output} = repository->check(args)
  (status, output->String.trim->String.split("\n"))
}

// These files in one commit, made past any hook.
let commitAll = (repository, files, ~message="some files") => {
  files->Array.forEach(((name, text)) => repository->stage(name, text))
  repository->git(["commit", "-q", "--no-verify", "-m", message])
}

// One of the three things the command looks at: how files get there, the arguments, what
// the first line calls it, and what stands before a place of it.
type mode = {
  name: string,
  publish: (string, array<(string, string)>) => array<string>,
  what: string,
  from: string => string,
}

let stagedMode = {
  name: "the staged changes",
  publish: (repository, files) => {
    files->Array.forEach(((name, text)) => repository->stage(name, text))
    []
  },
  what: "the staged changes",
  from: _ => "staged: ",
}

let treeMode = {
  name: "--tree",
  publish: (repository, files) => {
    repository->commitAll(files)
    ["--tree"]
  },
  what: "the tracked files and the staged changes",
  from: _ => "",
}

let commitsMode = {
  name: "--commits",
  publish: (repository, files) => {
    repository->commitAll(files)
    ["--commits", "HEAD~1..HEAD"]
  },
  what: "the 1 commit of HEAD~1..HEAD",
  from: repository => `commit ${repository->short("HEAD")}: `,
}

// The first line of a "yes" for these env files, as 0.1.0 printed it.
let first = (files, {what}) => `yes: a value of ${files} is in ${what}. ${advice}`

[stagedMode, treeMode, commitsMode]->Array.forEach(mode =>
  `check-secrets, what a yes tells of ${mode.name}`->describe(() => {
    "one value: the variable and the env file that have it, the file and the line it is in"->test(
      () => {
        let repository = repository()
        let args =
          repository->mode.publish([("config.js", `const first = 1;\nconst key = "${secret}";\n`)])
        repository
        ->told(args)
        ->expect
        ->toEqual((
          Some(1),
          [
            ".env.local"->first(mode),
            "  the value of KEY in .env.local:",
            `    ${repository->mode.from}config.js, line 2`,
          ],
        ))
      },
    )
    "a value of two variables and of two env files: each is named, the places once"->test(
      () => {
        let repository = repositoryWith([
          (".env.local", `KEY=${secret}\nCOPY="${secret}"\n`),
          ("service/.env", `export SERVICE_KEY=${secret}\n`),
        ])
        let args = repository->mode.publish([("config.js", `const key = "${secret}";\n`)])
        repository
        ->told(args)
        ->expect
        ->toEqual((
          Some(1),
          [
            ".env.local, service/.env"->first(mode),
            "  the value of COPY, KEY in .env.local, of SERVICE_KEY in service/.env:",
            `    ${repository->mode.from}config.js, line 1`,
          ],
        ))
      },
    )
    "two values: each with its variable and its places, by the names of the variables"->test(
      () => {
        let repository = repositoryOf(Some(`SECOND=${second}\nFIRST=${secret}\nTHIRD=${third}\n`))
        let args =
          repository->mode.publish([
            ("a.txt", `the second is ${second}\n`),
            ("b.txt", `nothing\nnothing\nthe first is ${secret}\n`),
          ])
        repository
        ->told(args)
        ->expect
        ->toEqual((
          Some(1),
          [
            ".env.local"->first(mode),
            "  the value of FIRST in .env.local:",
            `    ${repository->mode.from}b.txt, line 3`,
            "  the value of SECOND in .env.local:",
            `    ${repository->mode.from}a.txt, line 1`,
          ],
        ))
      },
    )
    "a value on many lines of several files: the first ten places, and the others counted"->test(
      () => {
        let repository = repository()
        let args =
          repository->mode.publish([
            ("a1.txt", `nothing\n${secret}\n`),
            ("a2.txt", `${secret}\nnothing\n${secret}\n`),
            ("many.txt", `the key is ${secret}\n`->String.repeat(12)),
          ])
        let from = repository->mode.from
        repository
        ->told(args)
        ->expect
        ->toEqual((
          Some(1),
          [
            ".env.local"->first(mode),
            "  the value of KEY in .env.local:",
            `    ${from}a1.txt, line 2`,
            `    ${from}a2.txt, lines 1, 3`,
            `    ${from}many.txt, lines 1, 2, 3, 4, 5, 6, 7`,
            // Of a range of commits the places are those of one commit, which is named.
            mode.name == "--commits"
              ? `    and 5 more in ${from->String.slice(~start=0, ~end=-2)}`
              : "    and 5 more",
          ],
        ))
      },
    )
    "never a value, nor the line of a file or of an env file that holds one"->test(
      () => {
        let repository = repositoryWith([
          (".env.local", `KEY=${secret}\nSECOND = "${second}" # a made-up account\n`),
          ("service/.env", `SERVICE_KEY=${secret}\n`),
        ])
        let args =
          repository->mode.publish([
            ("config.js", `const key = "${secret}";\n`->String.repeat(15)),
            ("docs/notes.md", `the second is ${second}, the first ${secret}\n`),
          ])
        let {output} = repository->check(args)
        [secret, second, "const key", "the second is", "a made-up account"]
        ->Array.filter(text => output->String.includes(text))
        ->expect
        ->toEqual([])
      },
    )
    "the first line and the exit as before: the lines that tell it come after them"->test(
      () => {
        let repository = repository()
        let args = repository->mode.publish([("config.js", `const key = "${secret}";\n`)])
        let (status, lines) = repository->told(args)
        (status, lines->Array.get(0), lines->Array.length > 1)
        ->expect
        ->toEqual((
          Some(1),
          Some(CheckSecrets.Yes({files: ".env.local", what: mode.what})->CheckSecrets.line),
          true,
        ))
      },
    )
    "a file by its name as it is, with spaces, brackets and letters outside ASCII in it"->test(
      () => {
        let repository = repository()
        let name = `docs/a folder [x]/notes (1) "café" & {more}.md`
        let args = repository->mode.publish([(name, `nothing\n${secret}\n`)])
        repository
        ->told(args)
        ->expect
        ->toEqual((
          Some(1),
          [
            ".env.local"->first(mode),
            "  the value of KEY in .env.local:",
            `    ${repository->mode.from}${name}, line 2`,
          ],
        ))
      },
    )
    "the same lines when it is run a second time: their order is no accident"->test(
      () => {
        let repository = repositoryOf(Some(`B=${second}\nA=${secret}\nC=${third}\n`))
        let args =
          repository->mode.publish([
            ("z.txt", `${third}\n${secret}\n${second}\n`),
            ("a.txt", `${second}\n${third}\n${secret}\n`),
          ])
        repository->told(args)->expect->toEqual(repository->told(args))
      },
    )
    "nothing below the line of a no"->test(
      () => {
        let repository = repository()
        let args = repository->mode.publish([("config.js", `const key = "another";\n`)])
        repository
        ->told(args)
        ->expect
        ->toEqual((Some(0), [`no: no value of .env.local is in ${mode.what}`]))
      },
    )
  })
)

"check-secrets, what a yes tells of a change that is staged"->describe(() => {
  // A committed file with the value in its first line and in a line near its end, and a
  // change of a line between them: git shows the first as the heading of the change, and
  // the other beside it.
  let settings = change => {
    let repository = repository()
    let text = line =>
      [`key="${secret}"`]
      ->Array.concat(Array.fromInitializer(~length=10, index => `  line ${index->Int.toString}`))
      ->Array.concat([line, `near="${secret}"`, "  last"])
      ->Array.join("\n")
    repository->commitAll([("settings.sh", text("  before"))])
    repository->stage("settings.sh", text(change))
    repository
  }
  "a line the change leaves as it is, and the heading git gives the change"->test(() => {
    settings("  after")
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    staged: settings.sh, a line above line 9, not changed: git shows it as the heading of a change",
        "    staged: settings.sh, line 13, not changed: git shows it beside a change",
      ],
    ))
  })
  "a line the change takes out, by its number in the version before"->test(() => {
    let repository = repository()
    repository->commitAll([("config.js", `const first = 1;\nconst key = "${secret}";\n`)])
    repository->stage("config.js", "const first = 1;\n")
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    staged: config.js, line 2 of the version before: the change takes it out",
      ],
    ))
  })
  "lines of several kinds in one file, each kind on a line of its own"->test(() => {
    let repository = repository()
    repository->commitAll([("config.js", `old ${secret}\nold ${secret}\nkept ${secret}\n`)])
    repository->stage("config.js", `new ${secret}\nkept ${secret}\n`)
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    staged: config.js, lines 1, 2 of the version before: the change takes them out",
        "    staged: config.js, line 1",
        "    staged: config.js, line 2, not changed: git shows it beside a change",
      ],
    ))
  })
  // The second look reads the names of the files out of what git writes, and asks for
  // them in git's own form, whatever the repository's configuration says.
  [
    ("diff.noprefix", "true"),
    ("diff.mnemonicPrefix", "true"),
    ("core.quotePath", "false"),
  ]->Array.forEach(((setting, value)) =>
    `the name of the file with ${setting} set in the configuration`->test(
      () => {
        let repository = repository()
        repository->git(["config", setting, value])
        repository->stage("src/café/config.js", `const key = "${secret}";\n`)
        repository
        ->told([])
        ->expect
        ->toEqual((
          Some(1),
          [
            `yes: a value of .env.local is in the staged changes. ${advice}`,
            "  the value of KEY in .env.local:",
            "    staged: src/café/config.js, line 1",
          ],
        ))
      },
    )
  )
  "the lines of a file whose own lines look like those git writes"->test(() => {
    let repository = repository()
    repository->commitAll([("notes.txt", "-- a/not-a-name\ncommit 1234567\n")])
    repository->stage(
      "notes.txt",
      `++ b/not-a-name\ndiff --git a/neither b/neither\ncommit 1234567\n@@ -1,9 +1,9 @@\n${secret}\n`,
    )
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    staged: notes.txt, line 5",
      ],
    ))
  })
})

"check-secrets, what a yes tells of the tracked files"->describe(() => {
  "a file that is tracked and staged: the place on disk, then the staged one"->test(() => {
    let repository = repository()
    repository->commitAll([("config.js", `const key = "${secret}";\n`)])
    repository->stage("config.js", `const first = 1;\nconst key = "${secret}";\n`)
    repository
    ->told(["--tree"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the tracked files and the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    config.js, line 2",
        "    staged: config.js, line 2, not changed: git shows it beside a change",
      ],
    ))
  })
  "a value of several lines, by the line it starts in"->test(() => {
    let repository = repositoryOf(Some(`KEY="made-up first line\nmade-up second line"\n`))
    repository->commitAll([
      ("key.txt", "nothing\nthe key: made-up first line\nmade-up second line, and more\n"),
    ])
    repository
    ->told(["--tree"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the tracked files and the staged changes. ${advice}`,
        // No name of a file that has a value of several lines is told.
        "  the value of line 1 in .env.local:",
        "    key.txt, line 2",
      ],
    ))
  })
  "the files in the order of their names, the lines of each in theirs"->test(() => {
    let repository = repository()
    repository->commitAll([
      ("z/last.txt", `${secret}\n`),
      ("a/first.txt", `nothing\n${secret}\n${secret}\n`),
      ("m.txt", `${secret}\n`),
    ])
    repository
    ->told(["--tree"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the tracked files and the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    a/first.txt, lines 2, 3",
        "    m.txt, line 1",
        "    z/last.txt, line 1",
      ],
    ))
  })
})

"check-secrets, what a yes tells of a range of commits"->describe(() => {
  // Three commits: the first brings the value in, the second changes the line after it,
  // the third takes it out.
  let history = () => {
    let repository = repository()
    repository->commitAll([("config.js", `const first = 1;\nconst key = "${secret}";\nlast\n`)])
    repository->commitAll([("config.js", `const first = 1;\nconst key = "${secret}";\nthe last\n`)])
    repository->commitAll([("config.js", "const first = 1;\nthe last\n")])
    repository
  }
  "the first commit that has the value, the oldest, and the others counted"->test(() => {
    let repository = history()
    repository
    ->told(["--commits", "HEAD~3..HEAD"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 3 commits of HEAD~3..HEAD. ${advice}`,
        "  the value of KEY in .env.local:",
        `    commit ${repository->short("HEAD~2")}: config.js, line 2`,
        "    and 2 other commits of the range",
      ],
    ))
  })
  "a commit that has the value only beside its change"->test(() => {
    let repository = history()
    repository
    ->told(["--commits", "HEAD~2..HEAD~1"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 1 commit of HEAD~2..HEAD~1. ${advice}`,
        "  the value of KEY in .env.local:",
        `    commit ${repository->short(
            "HEAD~1",
          )}: config.js, line 2, not changed: git shows it beside a change`,
      ],
    ))
  })
  "a commit that takes the value out"->test(() => {
    let repository = history()
    repository
    ->told(["--commits", "HEAD~1..HEAD"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 1 commit of HEAD~1..HEAD. ${advice}`,
        "  the value of KEY in .env.local:",
        `    commit ${repository->short(
            "HEAD",
          )}: config.js, line 2 of the version before: the change takes it out`,
      ],
    ))
  })
  "the message of a commit, and the lines above it"->test(() => {
    let repository = repositoryOf(Some(`KEY=${secret}\nADMIN=test@example.invalid\n`))
    repository->commitAll(
      [("config.js", "const first = 1;\n")],
      ~message=`a key, ${secret}, for the made-up account`,
    )
    let commit = repository->short("HEAD")
    repository
    ->told(["--commits", "HEAD~1..HEAD"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 1 commit of HEAD~1..HEAD. ${advice}`,
        "  the value of ADMIN in .env.local:",
        `    commit ${commit}: the lines above its message (the author, the date)`,
        "  the value of KEY in .env.local:",
        `    commit ${commit}: its message`,
      ],
    ))
  })
  // git shows a merge once for each of its parents; it is one commit.
  "a merge as one commit, and the commit of the branch before it"->test(() => {
    let repository = repository()
    repository->git(["checkout", "-q", "-b", "side"])
    repository->commitAll([("side.txt", `${secret}\n`)])
    let side = repository->short("HEAD")
    repository->git(["checkout", "-q", "main"])
    repository->commitAll([("main.txt", "nothing\n")])
    repository->git(["merge", "-q", "--no-edit", "side"])
    repository
    ->told(["--commits", "HEAD~1..HEAD"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 2 commits of HEAD~1..HEAD. ${advice}`,
        "  the value of KEY in .env.local:",
        `    commit ${side}: side.txt, line 1`,
        "    and 1 other commit of the range",
      ],
    ))
  })
  "the commits in git's own form, whatever format the configuration sets for a log"->test(() => {
    let repository = repository()
    repository->commitAll([("config.js", `const key = "${secret}";\n`)])
    repository->git(["config", "format.pretty", "format:%s"])
    repository
    ->told(["--commits", "HEAD~1..HEAD"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 1 commit of HEAD~1..HEAD. ${advice}`,
        "  the value of KEY in .env.local:",
        `    commit ${repository->short("HEAD")}: config.js, line 1`,
      ],
    ))
  })
})

"check-secrets, the names of files a yes shows and those it does not"->describe(() => {
  // The value is in the name itself: showing the name would show the value.
  "not the name of a file that has the value in it"->test(() => {
    let repository = repository()
    repository->stage(`keys/${secret}.txt`, "nothing\n")
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    staged: the name of a file, which is not shown",
      ],
    ))
  })
  // A setting that is no secret, the path of a folder, is in the names of the very files a
  // person has to look at. Those names are committed: showing them publishes nothing.
  "the name of a committed file as it is, though another value is in it"->test(() => {
    let repository = repositoryOf(Some(`KEY=${secret}\nUPLOADS=made-up/uploads\n`))
    repository->commitAll([("made-up/uploads/list.txt", `nothing\n${secret}\n`)])
    repository
    ->told(["--tree"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the tracked files and the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    made-up/uploads/list.txt, line 2",
      ],
    ))
  })
  // The staged changes are read with the names of their files: the folder's path is a
  // "yes" of its own there, as before, and is told as the name of a file.
  "the name of a committed file in the staged changes, and not where the name is the place"->test(
    () => {
      let repository = repositoryOf(Some(`KEY=${secret}\nUPLOADS=made-up/uploads\n`))
      repository->commitAll([("made-up/uploads/list.txt", "nothing\n")])
      repository->stage("made-up/uploads/list.txt", `nothing\n${secret}\n`)
      repository
      ->told([])
      ->expect
      ->toEqual((
        Some(1),
        [
          `yes: a value of .env.local is in the staged changes. ${advice}`,
          "  the value of KEY in .env.local:",
          "    staged: made-up/uploads/list.txt, line 2",
          "  the value of UPLOADS in .env.local:",
          "    staged: the name of a file, which is not shown",
        ],
      ))
    },
  )
  // A name that is not committed yet is on its way out with the change: a value in it is
  // not published, and the name is not shown.
  "not the name of a file the staged changes bring in, when a value is in it"->test(() => {
    let repository = repositoryOf(Some(`KEY=${secret}\nUPLOADS=made-up/uploads\n`))
    repository->stage("made-up/uploads/new.txt", `${secret}\n`)
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    staged: a file whose name is not shown: it is not committed already, and has 8 characters or more in common with the value of UPLOADS in .env.local, line 1",
        "  the value of UPLOADS in .env.local:",
        "    staged: the name of a file, which is not shown",
      ],
    ))
  })
  "the name of a file the staged changes bring in, when it has nothing in common with a value"->test(
    () => {
      let repository = repositoryOf(Some(`KEY=${secret}\nUPLOADS=made-up/uploads\n`))
      repository->stage("other/new.txt", `${secret}\n`)
      repository
      ->told([])
      ->expect
      ->toEqual((
        Some(1),
        [
          `yes: a value of .env.local is in the staged changes. ${advice}`,
          "  the value of KEY in .env.local:",
          "    staged: other/new.txt, line 1",
        ],
      ))
    },
  )
})

// A file named after a value: the name is the value but for a folder and an ending, and
// whoever reads the name can guess it. Whether the name is shown goes by whether it is
// committed, not by how much of it the value is: a committed name is in the repository
// with the value in it, and the lines add nothing to it, since they never say that a
// value is in a name they show, nor which part. A name that is not committed is never
// shown with a value in it, however little of it the value is.
"check-secrets, a file named after a value"->describe(() => {
  let name = `keys/${secret}.txt`
  let values = () => repositoryOf(Some(`KEY=${secret}\nOTHER=${second}\n`))
  let unnamed = "a file whose name is not shown: it is not committed already, and has 8 characters or more in common with the value of KEY in .env.local, line 1"
  "is shown by its name when it is committed: the name is in the repository already"->test(() => {
    let repository = values()
    repository->commitAll([(name, `${second}\n`)])
    repository
    ->told(["--tree"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the tracked files and the staged changes. ${advice}`,
        "  the value of OTHER in .env.local:",
        `    ${name}, line 1`,
      ],
    ))
  })
  "is not shown by its name while it is only staged, and the value is nowhere in the output"->test(
    () => {
      let repository = values()
      repository->stage(name, `${second}\n`)
      let {status, output} = repository->check([])
      (status, output->String.trim->String.split("\n"), output->String.includes(secret))
      ->expect
      ->toEqual((
        Some(1),
        [
          `yes: a value of .env.local is in the staged changes. ${advice}`,
          "  the value of KEY in .env.local:",
          "    staged: the name of a file, which is not shown",
          "  the value of OTHER in .env.local:",
          `    staged: ${unnamed}`,
        ],
        false,
      ))
    },
  )
  "is not shown as a tracked file either, while the last commit has no file of that name"->test(
    () => {
      let repository = values()
      repository->stage(name, `${second}\n`)
      let {status, output} = repository->check(["--tree"])
      (status, output->String.trim->String.split("\n"), output->String.includes(secret))
      ->expect
      ->toEqual((
        Some(1),
        [
          `yes: a value of .env.local is in the tracked files and the staged changes. ${advice}`,
          "  the value of KEY in .env.local:",
          "    staged: the name of a file, which is not shown",
          "  the value of OTHER in .env.local:",
          `    ${unnamed}`,
          `    staged: ${unnamed}`,
        ],
        false,
      ))
    },
  )
  // git add -N: tracked, in no commit, and not in the staged changes.
  "is not shown when it is only marked to be added"->test(() => {
    let repository = values()
    repository->write(name, `${second}\n`)
    repository->git(["add", "-N", name])
    let {status, output} = repository->check(["--tree"])
    (status, output->String.trim->String.split("\n"), output->String.includes(secret))
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the tracked files and the staged changes. ${advice}`,
        "  the value of OTHER in .env.local:",
        `    ${unnamed}`,
      ],
      false,
    ))
  })
  // Two commits: the first brings the file in, the second puts another value into it.
  let history = () => {
    let repository = values()
    repository->commitAll([(name, "nothing\n")])
    repository->commitAll([(name, `${second}\n`)])
    repository
  }
  "is not shown in a commit of the range that brought it in, nor in a later one"->test(() => {
    let repository = history()
    let {status, output} = repository->check(["--commits", "HEAD~2..HEAD"])
    (status, output->String.trim->String.split("\n"), output->String.includes(secret))
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 2 commits of HEAD~2..HEAD. ${advice}`,
        "  the value of KEY in .env.local:",
        `    commit ${repository->short("HEAD~1")}: the name of a file, which is not shown`,
        "    and 1 other commit of the range",
        "  the value of OTHER in .env.local:",
        `    commit ${repository->short("HEAD")}: ${unnamed}`,
      ],
      false,
    ))
  })
  "is shown in a commit of a range that begins after the commit that brought it in"->test(() => {
    let repository = history()
    let commit = repository->short("HEAD")
    repository
    ->told(["--commits", "HEAD~1..HEAD"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 1 commit of HEAD~1..HEAD. ${advice}`,
        "  the value of KEY in .env.local:",
        `    commit ${commit}: the name of a file, which is not shown`,
        "  the value of OTHER in .env.local:",
        `    commit ${commit}: ${name}, line 1`,
      ],
    ))
  })
})

"check-secrets, what else a yes shows of a name, and what it does not"->describe(() => {
  "not the name of a variable that another variable has as its value"->test(() => {
    let repository = repositoryOf(Some(`POINTER=LONG_VARIABLE\nLONG_VARIABLE_NAME=${secret}\n`))
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of line 2 in .env.local:",
        "    staged: config.js, line 1",
      ],
    ))
  })
  "the number of the line, where a line of an env file has no plain name before its ="->test(() => {
    let repository = repositoryOf(Some(`PORT=8080\nmade-up words: here=${secret}\n`))
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of line 2 in .env.local:",
        "    staged: config.js, line 1",
      ],
    ))
  })
  // The text before the = of such a line is a piece of the value of KEY.
  "the number of the line, for a line inside a value of several lines"->test(() => {
    let repository = repositoryOf(Some(`KEY="made-up first\nmade_up_inner=${secret}\nlast"\n`))
    repository->stage("config.js", `const key = "${secret}";\n`)
    let (status, lines) = repository->told([])
    (status, lines, lines->Array.some(line => line->String.includes("made_up_inner")))
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of line 2 in .env.local:",
        "    staged: config.js, line 1",
      ],
      false,
    ))
  })
  "a character that would end the line, in the name of a file, as a question mark"->test(() => {
    let repository = repository()
    repository->commitAll([("a\ttab\nand a line end.txt", `${secret}\n`)])
    repository
    ->told(["--tree"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the tracked files and the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    a?tab?and a line end.txt, line 1",
      ],
    ))
  })
  "the env files of the main worktree as its own, and those of a linked one beside them"->test(
    () => {
      let main = repository()
      let worktree = main->linked
      worktree->write(".env.test.local", `OWN=${second}\nKEY=${secret}\n`)
      worktree->stage("config.txt", `one ${secret}\ntwo ${second}\n`)
      worktree
      ->told([])
      ->expect
      ->toEqual((
        Some(1),
        [
          `yes: a value of .env.test.local of this worktree and .env.local of the main worktree (${main->top}) is in the staged changes. ${advice}`,
          "  the value of KEY in .env.test.local, of KEY in .env.local of the main worktree:",
          "    staged: config.txt, line 1",
          "  the value of OWN in .env.test.local:",
          "    staged: config.txt, line 2",
        ],
      ))
    },
  )
  "a committed env file of which the changes were read, as the first line names it"->test(() => {
    let repository = repositoryOf(None)
    repository->write(".gitignore", ".env*.local\n")
    repository->commitAll([(".env", "KEY=a-placeholder-for-the-key\n")])
    repository->write(".env", `KEY=${secret}\n`)
    repository->stage("config.js", `const key = "${secret}";\n`)
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env (its changes) is in the staged changes. ${advice}`,
        "  the value of KEY in .env (its changes):",
        "    staged: config.js, line 1",
      ],
    ))
  })
})

// What reads the first line may read no further: the status is that of the answer.
"check-secrets, a yes whose first line only is read"->describe(() => {
  "ends as a yes when the reader takes the first line and closes"->test(() => {
    let repository = repository()
    repository->stage("config.js", `const key = "${secret}";\n`)
    let result =
      repository->run(
        "sh",
        [
          "-c",
          `{ "$@"; echo "ended with $?" >&2; } | head -n 1`,
          "sh",
          NodeJs.Process.process->NodeJs.Process.execPath,
          script,
        ],
      )
    (result.stdout->String.trim, result.stderr->String.trim)
    ->expect
    ->toEqual((`yes: a value of .env.local is in the staged changes. ${advice}`, "ended with 1"))
  })
})

// How the command ended, what it printed line by line, and whether this text is in it.
let shown = (repository, args, text) => {
  let {status, output} = repository->check(args)
  (status, output->String.trim->String.split("\n"), output->String.includes(text))
}

// Whether a name is committed already is asked of git, of that very name: it is not read
// out of what a diff or a log happens to show of the file. What git does not say is
// committed is not shown, when it has something in common with a value.
"check-secrets, a name that is not committed already, however git shows the file"->describe(() => {
  let values = () => repositoryOf(Some(`KEY=${secret}\nOTHER=${second}\n`))
  let name = `d-${secret}/notes.txt`
  let unnamed = "a file whose name is not shown: it is not committed already, and has 8 characters or more in common with the value of KEY in .env.local"
  // git writes no line with the name of a file that comes in empty but the first.
  "an empty file that a commit of the range brought in, and a later one filled"->test(() => {
    let repository = values()
    repository->commitAll([(name, "")])
    repository->commitAll([(name, `one\n${second}\n`)])
    repository
    ->shown(["--commits", "HEAD~2..HEAD"], secret)
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 2 commits of HEAD~2..HEAD. ${advice}`,
        "  the value of KEY in .env.local:",
        `    commit ${repository->short("HEAD~1")}: the name of a file, which is not shown`,
        "    and 1 other commit of the range",
        "  the value of OTHER in .env.local:",
        `    commit ${repository->short("HEAD")}: ${unnamed}, line 2`,
      ],
      false,
    ))
  })
  // log.showRoot=false would have git show nothing of what the first commit of all brought
  // in: the check asks for it whatever the configuration says, so that commit is the
  // first that has the value, and its name is not committed before it either.
  "a file the first commit of all brought in, also where the configuration tells git not to show that"->test(
    () => {
      let repository = folder()
      repository->git(["init", "-q", "-b", "main"])
      repository->write(".gitignore", ".env\n.env.*\n")
      repository->write(name, "nothing\n")
      repository->git(["add", "-A"])
      repository->git(["commit", "-q", "-m", "first"])
      repository->commitAll([(name, `nothing\n${second}\n`)])
      repository->write(".env.local", `KEY=${secret}\nOTHER=${second}\n`)
      repository->git(["config", "log.showRoot", "false"])
      repository
      ->shown(["--commits", "HEAD"], secret)
      ->expect
      ->toEqual((
        Some(1),
        [
          `yes: a value of .env.local is in the 2 commits of HEAD. ${advice}`,
          "  the value of KEY in .env.local:",
          `    commit ${repository->short("HEAD~1")}: the name of a file, which is not shown`,
          "    and 1 other commit of the range",
          "  the value of OTHER in .env.local:",
          `    commit ${repository->short("HEAD")}: ${unnamed}, line 2`,
        ],
        false,
      ))
    },
  )
  // A merge that is not finished: git lists the file, and the last commit has none of
  // that name.
  "a tracked file of a merge that is not finished, which the last commit does not have"->test(
    () => {
      let repository = values()
      repository->commitAll([("base.txt", "base\n")])
      repository->git(["checkout", "-q", "-b", "side"])
      repository->git(["mv", "base.txt", `${secret}.txt`])
      repository->git(["commit", "-q", "--no-verify", "-m", "one name"])
      repository->git(["checkout", "-q", "main"])
      repository->git(["mv", "base.txt", "ours.txt"])
      repository->git(["commit", "-q", "-m", "another name"])
      // The merge stops: the file has two names.
      repository->gitStopping(["merge", "side"], ~status=1)
      repository->write(`${secret}.txt`, `one\n${second}\n`)
      repository
      ->shown(["--tree"], secret)
      ->expect
      ->toEqual((
        Some(1),
        [
          `yes: a value of .env.local is in the tracked files and the staged changes. ${advice}`,
          "  the value of KEY in .env.local:",
          "    staged: outside the lines of a file, in what git writes of the changes",
          "  the value of OTHER in .env.local:",
          `    ${unnamed}, line 2`,
        ],
        false,
      ))
    },
  )
  "a new file whose name is a part of a value"->test(() => {
    let repository = repositoryOf(
      Some(`KEY=${secret}\nFILE=/srv/made-up/private-client-list/2026.csv\n`),
    )
    repository->stage("private-client-list/2026.csv", `${secret}\n`)
    repository
    ->shown([], "private-client-list")
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    staged: a file whose name is not shown: it is not committed already, and has 8 characters or more in common with the value of FILE in .env.local, line 1",
      ],
      false,
    ))
  })
  "the names of three new files with the value in them, counted"->test(() => {
    let repository = values()
    [1, 2, 3]->Array.forEach(
      number => repository->stage(`${secret}-${number->Int.toString}.txt`, "nothing\n"),
    )
    repository
    ->shown([], secret)
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    staged: the names of 3 files, which are not shown",
      ],
      false,
    ))
  })
  "the short name of a commit whose own name is a value"->test(() => {
    let repository = repository()
    repository->commitAll([("config.js", "nothing\n")])
    let commit = repository->gitOutput(["rev-parse", "HEAD"])
    repository->write(".env.local", `KEY=${secret}\nCOMMIT=${commit}\n`)
    repository
    ->shown(["--commits", "HEAD~1..HEAD"], repository->short("HEAD"))
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 1 commit of HEAD~1..HEAD. ${advice}`,
        "  the value of COMMIT in .env.local:",
        "    a commit whose name is not shown: the lines above its message (the author, the date)",
      ],
      false,
    ))
  })
})

// The other way round: a name that git says is committed already is shown, however the
// changes show the file.
"check-secrets, a name that is committed already, however git shows the file"->describe(() => {
  let values = () => repositoryOf(Some(`KEY=${secret}\nUPLOADS=made-up/uploads\n`))
  // Against the branch's own commit before it, git shows the files of the base branch as
  // new ones.
  "a file of the base branch, after the base branch was merged into the branch"->test(() => {
    let repository = values()
    repository->git(["checkout", "-q", "-b", "feature"])
    repository->commitAll([("feature.txt", "nothing\n")])
    repository->git(["checkout", "-q", "main"])
    repository->commitAll([("made-up/uploads/list.txt", "nothing\n")])
    repository->git(["checkout", "-q", "feature"])
    repository->git(["merge", "-q", "--no-edit", "main"])
    let merge = repository->short("HEAD")
    repository->commitAll([("made-up/uploads/list.txt", `nothing\n${secret}\n`)])
    repository
    ->told(["--commits", "main..HEAD"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 3 commits of main..HEAD. ${advice}`,
        "  the value of KEY in .env.local:",
        `    commit ${repository->short("HEAD")}: made-up/uploads/list.txt, line 2`,
        "  the value of UPLOADS in .env.local:",
        `    commit ${merge}: the name of a file, which is not shown`,
        "    and 1 other commit of the range",
      ],
    ))
  })
  // git shows such a change as a file that goes and one that comes.
  "a committed file that is changed into a link"->test(() => {
    let repository = values()
    repository->commitAll([("made-up/uploads/list.txt", "nothing\n")])
    `${repository}/made-up/uploads/list.txt`->NodeJs.Fs.unlinkSync
    TestLib_NodeJsGaps.Fs.symlinkSync(
      ~target=secret,
      ~path=`${repository}/made-up/uploads/list.txt`,
    )
    repository->git(["add", "-A"])
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    staged: made-up/uploads/list.txt, line 1",
        "  the value of UPLOADS in .env.local:",
        "    staged: the name of a file, which is not shown",
      ],
    ))
  })
})

// A piece of a value of several lines is never told as the name of a variable.
"check-secrets, an env file with a value that does not end where the parser ends it"->describe(
  () => {
    "a quote that is not closed: the line after it is told by its number"->test(() => {
      let repository = repositoryOf(Some(`KEY="abcdefgh\nPieceOfSecret77=${secret}\n`))
      repository->stage("config.js", `${secret}\n`)
      repository
      ->shown([], "PieceOfSecret77")
      ->expect
      ->toEqual((
        Some(1),
        [
          `yes: a value of .env.local is in the staged changes. ${advice}`,
          "  the value of line 2 in .env.local:",
          "    staged: config.js, line 1",
        ],
        false,
      ))
    })
    // Node's parser takes an indented comment after a quoted value for a name, and the
    // lines after it for its value.
    "an indented comment with a quote that is open: the line after it is told by its number"->test(
      () => {
        let repository = repositoryOf(
          Some(`A="1"\n  # OLD="first-part\nPieceSe=${secret}\n# end"\n`),
        )
        repository->stage("config.js", `${secret}\n`)
        repository
        ->shown([], "PieceSe")
        ->expect
        ->toEqual((
          Some(1),
          [
            `yes: a value of .env.local is in the staged changes. ${advice}`,
            "  the value of line 3 in .env.local:",
            "    staged: config.js, line 1",
          ],
          false,
        ))
      },
    )
    // In capitals or in small letters, a name is the same name to many a disk.
    "a new file named after a value in other letters is not shown by its name"->test(() => {
      let repository = repositoryOf(Some(`KEY=Kq7ZpWx93LmTv\nOTHER=${second}\n`))
      repository->stage("kq7zpwx93lmtv.txt", `${second}\n`)
      repository
      ->shown([], "kq7zpwx93lmtv")
      ->expect
      ->toEqual((
        Some(1),
        [
          `yes: a value of .env.local is in the staged changes. ${advice}`,
          "  the value of OTHER in .env.local:",
          "    staged: a file whose name is not shown: it is not committed already, and has 8 characters or more in common with the value of KEY in .env.local, line 1",
        ],
        false,
      ))
    })
    "a key pasted without quotes: no line of it is told by what stands before its ="->test(() => {
      let repository = repositoryOf(
        Some(
          `PORT=8080\nKEY=-----BEGIN MADE UP KEY-----\nMIIEvQIBADANBgkq=${secret}\n-----END MADE UP KEY-----\n`,
        ),
      )
      repository->stage("config.js", `${secret}\n`)
      repository
      ->shown([], "MIIEvQIBADANBgkq")
      ->expect
      ->toEqual((
        Some(1),
        [
          `yes: a value of .env.local is in the staged changes. ${advice}`,
          "  the value of line 3 in .env.local:",
          "    staged: config.js, line 1",
        ],
        false,
      ))
    })
  },
)

// Two values are two, though one variable has both.
"check-secrets, two values of one variable"->describe(() => {
  let old = "made-up-old-key-1111"
  let new = "made-up-new-key-2222"
  let twice = () => repositoryOf(Some(`KEY=${old}\nKEY=${new}\n`))
  "each with its own places in a range of commits, told apart by their lines"->test(() => {
    let repository = twice()
    repository->commitAll([("a.js", `${old}\n`)])
    repository->commitAll([("b.js", `${new}\n`)])
    repository
    ->told(["--commits", "HEAD~2..HEAD"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 2 commits of HEAD~2..HEAD. ${advice}`,
        "  the value of KEY (line 1) in .env.local:",
        `    commit ${repository->short("HEAD~1")}: a.js, line 1`,
        "  the value of KEY (line 2) in .env.local:",
        `    commit ${repository->short("HEAD")}: b.js, line 1`,
      ],
    ))
  })
  "each with its own ten places: many of the one do not push the other out"->test(() => {
    let repository = twice()
    repository->commitAll([("a.txt", `${old}\n`->String.repeat(12)), ("b.txt", `${new}\n`)])
    repository
    ->told(["--tree"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the tracked files and the staged changes. ${advice}`,
        "  the value of KEY (line 1) in .env.local:",
        "    a.txt, lines 1, 2, 3, 4, 5, 6, 7, 8, 9, 10",
        "    and 2 more",
        "  the value of KEY (line 2) in .env.local:",
        "    b.txt, line 1",
      ],
    ))
  })
  // A tracked env file is read as it is staged and as it is on disk.
  "of the staged version of an env file and of the one on disk, told apart as those"->test(() => {
    let repository = repositoryOf(Some(`KEY=${old}\n`))
    repository->git(["add", "-f", ".env.local"])
    repository->write(".env.local", `KEY=${new}\n`)
    repository->stage("config.js", `${old}\n${new}\n`)
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of KEY (the file on disk) in .env.local:",
        "    staged: config.js, line 2",
        "  the value of KEY (the staged file) in .env.local:",
        "    staged: .env.local, line 1",
        "    staged: config.js, line 1",
      ],
    ))
  })
})

// Every value the search found is told: with its places, or with a line that says that
// the second look did not find them.
"check-secrets, a value the search found where the second look reads otherwise"->describe(() => {
  "in a note of a commit, beside another value"->test(() => {
    let repository = repositoryOf(Some(`KEY=${secret}\nOTHER=${second}\n`))
    repository->commitAll([("a.txt", `${second}\n`)])
    repository->git(["notes", "add", "-m", `the key is ${secret}`, "HEAD"])
    let commit = repository->short("HEAD")
    repository
    ->told(["--commits", "HEAD~1..HEAD"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 1 commit of HEAD~1..HEAD. ${advice}`,
        "  the value of KEY in .env.local:",
        `    commit ${commit}: its notes`,
        "  the value of OTHER in .env.local:",
        `    commit ${commit}: a.txt, line 1`,
      ],
    ))
  })
  // format.pretty=fuller: the search reads who made the commit beside who wrote it.
  "in the name of who made the commit, with the fuller form of a commit configured"->test(() => {
    let repository = repositoryOf(Some(`KEY=${secret}\nADMIN=test@example.invalid\n`))
    repository->stage("a.txt", "nothing\n")
    repository->git([
      "commit",
      "-q",
      "--author=A Writer <writer@example.invalid>",
      "-m",
      "by another",
    ])
    repository->git(["config", "format.pretty", "fuller"])
    repository
    ->told(["--commits", "HEAD~1..HEAD"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 1 commit of HEAD~1..HEAD. ${advice}`,
        "  the value of ADMIN in .env.local:",
        `    commit ${repository->short(
            "HEAD",
          )}: the lines above its message (the author, the date)`,
      ],
    ))
  })
  // format.pretty=raw has git show the name of the commit's tree. The search asks for
  // git's own form of a commit whatever the configuration says, and that form has no
  // such name: a value that is one is not in what is looked at.
  "not in what only a configured form of a commit would show: the name of its tree"->test(() => {
    let repository = repository()
    repository->commitAll([("config.js", `const key = "${secret}";\n`)])
    let tree = repository->gitOutput(["rev-parse", "HEAD^{tree}"])
    repository->write(".env.local", `KEY=${secret}\nTREE=${tree}\n`)
    repository->git(["config", "format.pretty", "raw"])
    repository
    ->told(["--commits", "HEAD~1..HEAD"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the 1 commit of HEAD~1..HEAD. ${advice}`,
        "  the value of KEY in .env.local:",
        `    commit ${repository->short("HEAD")}: config.js, line 1`,
      ],
    ))
  })
  // The search reads a change as the two files it is of, the marks taken off, and finds
  // a value of several lines there. The second look reads the lines as git writes them,
  // each behind its mark, and does not. (A value of several lines has no name of its
  // file told: the other value is told by its line.)
  "a value of several lines in a change: told, without a place"->test(() => {
    let repository = repositoryOf(
      Some(`KEY="made-up-first-line-0123\nmade-up-second-line-4567"\nOTHER=${second}\n`),
    )
    repository->stage("key.txt", `made-up-first-line-0123\nmade-up-second-line-4567\n${second}\n`)
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of line 1 in .env.local:",
        "    where it is could not be told: the second look, which names the places, did not find it",
        "  the value of line 3 in .env.local:",
        "    staged: key.txt, line 3",
      ],
    ))
  })
})

// The first commit that has a value is the first in an order in which no commit comes
// before one it was made of, whatever the dates of the commits say.
"check-secrets, the first commit of a range that has a value"->describe(() => {
  "is the commit that brought it in, though a commit made of it has an older date"->test(() => {
    let repository = repository()
    let at = second => `2024-01-01T00:00:0${second->Int.toString} +0000`
    let commit = (date, name, text) => {
      repository->stage(name, text)
      repository->gitAt(date->at, ["commit", "-q", "--no-verify", "-m", name])
    }
    commit(5, "config.js", `one\n${secret}\nthree\n`)
    let brought = repository->short("HEAD")
    repository->git(["checkout", "-q", "-b", "side"])
    // Changes the line after the value: git shows the value beside the change.
    commit(1, "config.js", `one\n${secret}\nthe third\n`)
    repository->git(["checkout", "-q", "main"])
    commit(6, "other.txt", "nothing\n")
    repository->gitAt(7->at, ["merge", "-q", "--no-edit", "side"])
    repository
    ->told(["--commits", "HEAD~3..HEAD"])
    ->Pair.second
    ->Array.slice(~start=1, ~end=3)
    ->expect
    ->toEqual(["  the value of KEY in .env.local:", `    commit ${brought}: config.js, line 2`])
  })
})

// What reads the answer may read nothing of it: the status is that of the answer, and
// nothing else is written.
"check-secrets, a yes whose output is closed before it is written"->describe(() => {
  "ends as a yes, and writes no word of what became of its lines"->test(() => {
    let repository = repository()
    repository->stage("config.js", `const key = "${secret}";\n`)
    let result =
      repository->run(
        "sh",
        [
          "-c",
          `{ "$@"; echo "ended with $?" >&2; } | true`,
          "sh",
          NodeJs.Process.process->NodeJs.Process.execPath,
          script,
        ],
      )
    (result.stdout, result.stderr->String.trim)->expect->toEqual(("", "ended with 1"))
  })
  "a no ends as a no in the same way"->test(() => {
    let repository = repository()
    repository->stage("config.js", `const key = "another";\n`)
    let result =
      repository->run(
        "sh",
        [
          "-c",
          `{ "$@"; echo "ended with $?" >&2; } | true`,
          "sh",
          NodeJs.Process.process->NodeJs.Process.execPath,
          script,
        ],
      )
    (result.stdout, result.stderr->String.trim)->expect->toEqual(("", "ended with 0"))
  })
})

// A name can give a piece of a longer value away: the password in an address, as the name
// of a file or in the name of a variable. In common is a run of 8 characters, wherever
// it stands in the name and in the value.
"check-secrets, a name that holds a piece of a longer value"->describe(() => {
  let password = "Kq7ZpWx93LmTv"
  let values = () =>
    repositoryOf(
      Some(
        `DATABASE_URL=postgres://app:${password}@db.example.invalid/x\nOTHER=${second}\nPW_${password}=${third}\n`,
      ),
    )
  "is not shown: a new file named after the piece, a new folder, a variable"->test(() => {
    let repository = values()
    repository->stage(`${password}.txt`, `${second}\n`)
    repository->stage(`dump-${password}/x`, `${second}\n`)
    repository->stage("config.js", `${third}\n`)
    let unnamed = "a file whose name is not shown: it is not committed already, and has 8 characters or more in common with the value of DATABASE_URL in .env.local"
    repository
    ->shown([], password)
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of OTHER in .env.local:",
        `    staged: ${unnamed}, line 1`,
        `    staged: ${unnamed}, line 1`,
        "  the value of line 3 in .env.local:",
        "    staged: config.js, line 1",
      ],
      false,
    ))
  })
  // 8 characters is the length from which a value is looked for: a shorter name has
  // nothing in common with any value, though all of it stands in one.
  "is shown when the piece is shorter than a value can be: a new file called api"->test(() => {
    let repository = repositoryOf(Some(`URL=https://api.example.invalid/x\nOTHER=${second}\n`))
    repository->stage("api", `${second}\n`)
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of OTHER in .env.local:",
        "    staged: api, line 1",
      ],
    ))
  })
})

// A name with a line end in it cannot be asked of git, and is not: the other names of
// the same run are.
"check-secrets, a name git cannot be asked for, beside one it can"->describe(() => {
  "is not shown, and the name that is committed is"->test(() => {
    let repository = repositoryOf(Some(`KEY=${secret}\nUPLOADS=made-up/uploads\n`))
    repository->commitAll([
      ("made-up/uploads/list.txt", `${secret}\n`),
      ("made-up/uploads/two\nlines.txt", `${secret}\n`),
    ])
    repository
    ->told(["--tree"])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the tracked files and the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    made-up/uploads/list.txt, line 1",
        "    a file whose name is not shown: it is not committed already, and has 8 characters or more in common with the value of UPLOADS in .env.local, line 1",
      ],
    ))
  })
})

// The line a value is told by is the line that has it.
"check-secrets, the line a value of an env file is told by"->describe(() => {
  "is its own, where a later line inside a value of several lines sets the same name"->test(() => {
    let repository = repositoryOf(
      Some(`KEY=old-value-0001\nOTHER="start\nKEY=inner-value-2\nend"\n`),
    )
    repository->stage("a.txt", "old-value-0001\ninner-value-2\n")
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of line 1 in .env.local:",
        "    staged: a.txt, line 1",
        "  the value of line 3 in .env.local:",
        "    staged: a.txt, line 2",
      ],
    ))
  })
  "is there for names with a lone carriage return in them, each value by its own line"->test(() => {
    let repository = repositoryOf(Some(`A\rB=${secret}\nC\rD=${second}\n`))
    repository->stage("a.txt", `${secret}\n${second}\n`)
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of line 1 in .env.local:",
        "    staged: a.txt, line 1",
        "  the value of line 2 in .env.local:",
        "    staged: a.txt, line 2",
      ],
    ))
  })
  "is there for the first variable of a file that begins with a byte order mark"->test(() => {
    let repository = repositoryOf(Some(`\uFEFFKEY=${secret}\nOTHER=${second}\n`))
    repository->stage("a.txt", `${secret}\n${second}\n`)
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of line 1 in .env.local:",
        "    staged: a.txt, line 1",
        "  the value of line 2 in .env.local:",
        "    staged: a.txt, line 2",
      ],
    ))
  })
})

// What the second look keeps does not grow with what it reads, of the tracked files
// either: a file with a great many lines that hold a value is counted, in a process
// that has little memory.
"check-secrets, a tracked file with a great many lines that hold a value"->describe(() => {
  "is counted with --tree by a process that could not keep its places, and ends as a yes"->test(
    () => {
      let repository = repository()
      let lines = 1500000
      repository->commitAll([("many.txt", `${secret}\n`->String.repeat(lines))])
      let {status, stdout, stderr} =
        repository->checkIn(["--tree"], ~more=[("NODE_OPTIONS", "--max-old-space-size=64")])
      (status, stdout->String.trim->String.split("\n")->Array.slice(~start=1), stderr)
      ->expect
      ->toEqual((
        Some(1),
        [
          "  the value of KEY in .env.local:",
          "    many.txt, lines 1, 2, 3, 4, 5, 6, 7, 8, 9, 10",
          `    and ${(lines - 10)->Int.toString} more`,
        ],
        "",
      ))
    },
  )
})

// The lines themselves, of places that are given here: CheckSecrets_Report without a
// process.
"check-secrets, the lines below a yes"->describe(() => {
  let variable = (~line=1, name, value): CheckSecrets_Values.named => {
    name: Some(name),
    line: Some(line),
    value,
  }
  let source = (~line=1, ~staged=false, file, name): CheckSecrets_Report.source => {
    file,
    name: Some(name),
    line: Some(line),
    staged,
  }
  let targets = [(".env.local", [variable("KEY", secret)], [])]->CheckSecrets_Report.targetsOf
  let lines = (~committed=[], places) => targets->CheckSecrets_Report.linesOf([places], ~committed)
  let disk = (path, line): CheckSecrets_Places.place => {
    from: Disk,
    path: Some(path),
    spot: Line(line),
  }
  let found = (places): CheckSecrets_Places.found => {places, more: 0, others: 0}
  let heading = "  the value of KEY in .env.local:"
  "what the parser and the shell read of one line in two ways is one value"->test(() => {
    [(".env.local", [variable("KEY", "made-up"), variable("KEY", "made-up#0123456789")], [])]
    ->CheckSecrets_Report.targetsOf
    ->expect
    ->toEqual([{sources: [source(".env.local", "KEY")], values: ["made-up#0123456789"]}])
  })
  "two lines that set one variable are two values"->test(() => {
    [
      (
        ".env.local",
        [variable("KEY", "made-up-old-key-1111"), variable("KEY", "made-up-new-key-2222", ~line=2)],
        [],
      ),
    ]
    ->CheckSecrets_Report.targetsOf
    ->expect
    ->toEqual([
      {sources: [source(".env.local", "KEY")], values: ["made-up-old-key-1111"]},
      {sources: [source(".env.local", "KEY", ~line=2)], values: ["made-up-new-key-2222"]},
    ])
  })
  "the same value of the file on disk and of its staged version is one value, without a word of that"->test(
    () => {
      let targets =
        [
          (".env.local", [variable("KEY", secret)], [variable("KEY", secret)]),
        ]->CheckSecrets_Report.targetsOf
      (targets->Array.length, targets->CheckSecrets_Report.linesOf([found([disk("a.txt", 1)])]))
      ->expect
      ->toEqual((1, [heading, "    a.txt, line 1"]))
    },
  )
  "a value of two env files is one, with both as its sources, in the order they were read"->test(
    () => {
      [
        (".env.local", [variable("KEY", secret)], []),
        ("service/.env", [variable("OTHER", secret)], []),
      ]
      ->CheckSecrets_Report.targetsOf
      ->expect
      ->toEqual([
        {
          sources: [source(".env.local", "KEY"), source("service/.env", "OTHER")],
          values: [secret],
        },
      ])
    },
  )
  "the values of an env file by the names of their variables, then those told by a line"->test(
    () => {
      [
        (
          ".env.local",
          [
            ({name: None, line: Some(7), value: "made-up-line-7"}: CheckSecrets_Values.named),
            {name: None, line: None, value: "made-up-unnamed"},
            variable("B", "made-up-b-0"),
            {name: None, line: Some(2), value: "made-up-line-2"},
            variable("A", "made-up-a-0", ~line=9),
          ],
          [],
        ),
      ]
      ->CheckSecrets_Report.targetsOf
      ->Array.flatMap(({values}) => values)
      ->expect
      ->toEqual([
        "made-up-a-0",
        "made-up-b-0",
        "made-up-line-2",
        "made-up-line-7",
        "made-up-unnamed",
      ])
    },
  )
  "a value too short to be looked for is none to tell"->test(() => {
    [(".env.local", [variable("PORT", "8080")], [])]
    ->CheckSecrets_Report.targetsOf
    ->expect
    ->toEqual([])
  })
  "a value that has neither a name nor a line is told as that"->test(() => {
    [(".env.local", [({name: None, line: None, value: secret}: CheckSecrets_Values.named)], [])]
    ->CheckSecrets_Report.targetsOf
    ->CheckSecrets_Report.linesOf([found([disk("config.js", 4)])])
    ->expect
    ->toEqual([
      "  the value of a variable that is not named in .env.local:",
      "    config.js, line 4",
    ])
  })
  // The name comes from the env file: no part of a value may be shown with it.
  "a variable whose name has a value in it, or is in a value, is told by its line"->test(() => {
    [
      (
        ".env.local",
        [
          variable("LONG_VARIABLE_NAME", secret, ~line=3),
          variable("POINTER", "LONG_VARIABLE", ~line=4),
          variable("DATABASE", second, ~line=5),
          variable("OTHER", "made-up-DATABASE-name", ~line=6),
        ],
        [],
      ),
    ]
    ->CheckSecrets_Report.targetsOf
    ->CheckSecrets_Report.linesOf(
      [found([disk("b.txt", 1)]), found([disk("a.txt", 1)]), found([]), found([])],
      ~first=[secret, second],
    )
    ->expect
    ->toEqual([
      "  the value of line 5 in .env.local:",
      "    b.txt, line 1",
      "  the value of line 3 in .env.local:",
      "    a.txt, line 1",
    ])
  })
  "a value the search did not find has no line, whatever the second look found"->test(() => {
    targets
    ->CheckSecrets_Report.linesOf([found([disk("a.txt", 1)])], ~first=[])
    ->expect
    ->toEqual([])
  })
  "a value the search found and the second look did not is told, without a place"->test(() => {
    found([])
    ->lines
    ->expect
    ->toEqual([
      heading,
      "    where it is could not be told: the second look, which names the places, did not find it",
    ])
  })
  "the places that are not listed are counted, and the commits beside the first"->test(() => {
    targets
    ->CheckSecrets_Report.linesOf(
      [
        {
          places: [{from: Commit("1111111222222"), path: Some("config.js"), spot: Line(2)}],
          more: 31,
          others: 12,
        },
      ],
      ~short=[("1111111222222", "1111111")],
    )
    ->expect
    ->toEqual([
      heading,
      "    commit 1111111: config.js, line 2",
      "    and 31 more in commit 1111111",
      "    and 12 other commits of the range",
    ])
  })
  "the names of files, one after the other, are one line with their number"->test(() => {
    found([
      {from: Staged, path: None, spot: Name},
      {from: Staged, path: None, spot: Name},
      disk("a.txt", 1),
      {from: Staged, path: None, spot: Name},
    ])
    ->lines
    ->expect
    ->toEqual([
      heading,
      "    staged: the names of 2 files, which are not shown",
      "    a.txt, line 1",
      "    staged: the name of a file, which is not shown",
    ])
  })
  "a note of a commit, and a place git wrote outside the lines of a file, are told as those"->test(
    () => {
      found([
        {from: Commit(""), path: None, spot: Notes},
        {from: Staged, path: None, spot: Other},
        {from: Commit(""), path: None, spot: Line(3)},
      ])
      ->lines
      ->expect
      ->toEqual([
        heading,
        "    a commit git did not name: its notes",
        "    staged: outside the lines of a file, in what git writes of the changes",
        "    a commit git did not name: a file git did not name, line 3",
      ])
    },
  )
  "the name of a file with a value in it is shown when git said that it is committed"->test(() => {
    found([disk(`keys/${secret}.txt`, 1)])
    ->lines(~committed=[`keys/${secret}.txt`])
    ->expect
    ->toEqual([heading, `    keys/${secret}.txt, line 1`])
  })
  "the name of a file with a value in it is not shown when git did not say so"->test(() => {
    found([disk(`keys/${secret}.txt`, 1)])
    ->lines
    ->expect
    ->toEqual([
      heading,
      "    a file whose name is not shown: it is not committed already, and has 8 characters or more in common with the value of KEY in .env.local, line 1",
    ])
  })
  // In common: a run of 8 characters or more, anywhere in the name and in the value.
  "nor the name of a file that has a run of 8 characters in common with a value"->test(() => {
    let targets =
      [
        (".env.local", [variable("FILE", "/srv/made-up/client-list/2026.csv")], []),
      ]->CheckSecrets_Report.targetsOf
    [
      // The whole name is in the value, a part of it between two `/` is, the value's end
      // is in the name, and 8 characters from the middle of both.
      "2026.csv",
      "client-list/new.txt",
      "x/made-up/client-list/2026.csv.gz",
      "a-lient-li-b.txt",
      // The same in capitals, which is the same name to many a disk.
      "CLIENT-LIST.TXT",
      // 7 characters in common; the characters of the value with something between
      // them; and a name of 3.
      "x-2026.cs-y",
      "client-/list.txt",
      "api",
    ]
    ->Array.map(
      path =>
        targets
        ->CheckSecrets_Report.linesOf([found([disk(path, 1)])])
        ->Array.get(1)
        ->Option.map(line => line->String.includes(path)),
    )
    ->expect
    ->toEqual([
      Some(false),
      Some(false),
      Some(false),
      Some(false),
      Some(false),
      Some(true),
      Some(true),
      Some(true),
    ])
  })
  // Two values of which nothing is known that tells them apart are two all the same.
  "two values without a name and without a line are two, told by their number"->test(() => {
    [
      (
        ".env.local",
        [
          ({name: None, line: None, value: secret}: CheckSecrets_Values.named),
          {name: None, line: None, value: second},
        ],
        [],
      ),
    ]
    ->CheckSecrets_Report.targetsOf
    ->CheckSecrets_Report.linesOf([found([disk("a.txt", 1)]), found([disk("b.txt", 2)])])
    ->expect
    ->toEqual([
      "  the value of a variable that is not named in .env.local (value 1 of 2):",
      "    a.txt, line 1",
      "  the value of a variable that is not named in .env.local (value 2 of 2):",
      "    b.txt, line 2",
    ])
  })
  // The file on disk and the staged one are told apart only of a file that has both.
  "two values of one line of a file that has no staged version are told without a word of versions"->test(
    () => {
      [
        (
          ".env.local",
          [
            ({name: None, line: Some(3), value: secret}: CheckSecrets_Values.named),
            {name: None, line: Some(1), value: second},
            {name: None, line: Some(3), value: second},
          ],
          [],
        ),
      ]
      ->CheckSecrets_Report.targetsOf
      ->CheckSecrets_Report.linesOf([found([disk("a.txt", 1)]), found([disk("b.txt", 2)])])
      ->expect
      ->toEqual([
        "  the value of line 1, line 3 in .env.local:",
        "    a.txt, line 1",
        "  the value of line 3 in .env.local:",
        "    b.txt, line 2",
      ])
    },
  )
  "the name of a file that has nothing in common with a value is shown, committed or not"->test(
    () => {
      found([disk("keys/made-up.txt", 1)])
      ->lines
      ->expect
      ->toEqual([heading, "    keys/made-up.txt, line 1"])
    },
  )
  "not the short name of a commit that has a value in it, or is in a value"->test(() => {
    [
      (
        ".env.local",
        [variable("KEY", "1111111abc"), variable("COMMIT", "2222222333333444444", ~line=2)],
        [],
      ),
    ]
    ->CheckSecrets_Report.targetsOf
    ->CheckSecrets_Report.linesOf(
      [
        found([{from: Commit("2222222333333444444"), path: Some("config.js"), spot: Line(3)}]),
        found([{from: Commit("1111111abcdef"), path: Some("config.js"), spot: Line(2)}]),
      ],
      ~short=[("2222222333333444444", "2222222")],
    )
    ->expect
    ->toEqual([
      "  the value of COMMIT in .env.local:",
      "    a commit whose name is not shown: config.js, line 3",
      "  the value of KEY in .env.local:",
      "    a commit whose name is not shown: config.js, line 2",
    ])
  })
  "no more places than the bound, which is ten"->test(() => {
    let places = CheckSecrets_Places.make([[secret]], ~most=CheckSecrets_Report.most)
    Array.fromInitializer(~length=25, index => index + 1)->Array.forEach(
      line => places->CheckSecrets_Places.add(0, disk("many.txt", line)),
    )
    places
    ->CheckSecrets_Places.found
    ->Array.flatMap(found => found->lines)
    ->expect
    ->toEqual([heading, "    many.txt, lines 1, 2, 3, 4, 5, 6, 7, 8, 9, 10", "    and 15 more"])
  })
})

// The answer is given before these lines are made: when they cannot be made, a line says
// so in the report's own words, never in git's, and nothing is thrown.
"check-secrets, a second look that fails"->describe(() => {
  let files = [
    (
      ".env.local",
      [({name: Some("KEY"), line: Some(1), value: secret}: CheckSecrets_Values.named)],
      [],
    ),
  ]
  let told = (root, mode) =>
    files->CheckSecrets_Report.told(
      ~mode,
      ~root,
      ~environment=Some(environment(root)),
      ~first=[secret],
    )
  let notFound = "    where it is could not be told: the second look, which names the places, did not find it"
  let stopped = "  not every place may be named: the second look did not get to its end"
  "tells the value without a place, and that it stopped, where git fails"->testPromise(async () => {
    (await folder()->told(Commits("HEAD")))
    ->expect
    ->toEqual(["  the value of KEY in .env.local:", notFound, stopped])
  })
  // git says what it was asked for when it fails: a range that is no range, here with
  // the value in it. None of git's words is in the lines.
  "says nothing in git's words, which can have a value in them"->testPromise(async () => {
    let repository = repository()
    (await repository->told(Commits(`${secret}..HEAD`)))
    ->expect
    ->toEqual(["  the value of KEY in .env.local:", notFound, stopped])
  })
  "tells the value without a place where it is not found a second time"->testPromise(async () => {
    let repository = repository()
    repository->stage("config.js", `const key = "another";\n`)
    (await repository->told(Staged))
    ->expect
    ->toEqual(["  the value of KEY in .env.local:", notFound])
  })
  "is one line where the search found no value that is known"->testPromise(async () => {
    let repository = repository()

    (
      await files->CheckSecrets_Report.told(
        ~mode=Staged,
        ~root=repository,
        ~environment=Some(environment(repository)),
        ~first=[],
      )
    )
    ->expect
    ->toEqual(["  which value, and where, could not be told: the second look failed"])
  })
  // A tracked file that cannot be read: the first look would have said "could not look".
  "keeps the places it took down before it failed, and says that they may not be all"->testPromise(
    async () => {
      let repository = repository()
      repository->commitAll([("a.txt", `${secret}\n`), ("closed.txt", "nothing\n")])
      `${repository}/closed.txt`->TestLib_NodeJsGaps.Fs.chmodSync(0o000)
      let lines = await repository->told(Tree)
      `${repository}/closed.txt`->TestLib_NodeJsGaps.Fs.chmodSync(0o644)
      lines->expect->toEqual(["  the value of KEY in .env.local:", "    a.txt, line 1", stopped])
    },
  )
})
