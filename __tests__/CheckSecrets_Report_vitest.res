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
        "  the value of KEY in .env.local:",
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
        "    staged: a new file whose name is not shown: the value of UPLOADS in .env.local is in it, line 1",
        "  the value of UPLOADS in .env.local:",
        "    staged: the name of a file, which is not shown",
      ],
    ))
  })
  "the name of a file the staged changes bring in, when no value is in it"->test(() => {
    let repository = repositoryOf(Some(`KEY=${secret}\nUPLOADS=made-up/uploads\n`))
    repository->stage("made-up/other/new.txt", `${secret}\n`)
    repository
    ->told([])
    ->expect
    ->toEqual((
      Some(1),
      [
        `yes: a value of .env.local is in the staged changes. ${advice}`,
        "  the value of KEY in .env.local:",
        "    staged: made-up/other/new.txt, line 1",
      ],
    ))
  })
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
  let unnamed = "a new file whose name is not shown: the value of KEY in .env.local is in it, line 1"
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
        "  the value of a variable whose name is not shown in .env.local:",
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

// The lines themselves, of places that are given here: CheckSecrets_Report without a
// process.
"check-secrets, the lines below a yes"->describe(() => {
  let variable = (name, value): CheckSecrets_Values.named => {name: Variable(name), value}
  let targets = [(".env.local", [variable("KEY", secret)])]->CheckSecrets_Report.targetsOf
  let lines = places => targets->CheckSecrets_Report.linesOf([places])
  let disk = (path, line): CheckSecrets_Places.place => {
    from: Disk,
    path: Some(path),
    added: false,
    spot: Line(line),
  }
  "what the parser and the shell read of one variable in two ways is one value"->test(() => {
    [(".env.local", [variable("KEY", "made-up"), variable("KEY", "made-up#0123456789")])]
    ->CheckSecrets_Report.targetsOf
    ->expect
    ->toEqual([
      {
        sources: [{file: ".env.local", name: Variable("KEY")}],
        values: ["made-up#0123456789"],
      },
    ])
  })
  "the values of an env file by the names of their variables, then those told by a line"->test(
    () => {
      [
        (
          ".env.local",
          [
            ({name: Line(7), value: "made-up-line-7"}: CheckSecrets_Values.named),
            {name: Unnamed, value: "made-up-unnamed"},
            variable("B", "made-up-b-0"),
            {name: Line(2), value: "made-up-line-2"},
            variable("A", "made-up-a-0"),
          ],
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
  "a value of two env files is one, with both as its sources, in the order they were read"->test(
    () => {
      [(".env.local", [variable("KEY", secret)]), ("service/.env", [variable("OTHER", secret)])]
      ->CheckSecrets_Report.targetsOf
      ->expect
      ->toEqual([
        {
          sources: [
            {file: ".env.local", name: Variable("KEY")},
            {file: "service/.env", name: Variable("OTHER")},
          ],
          values: [secret],
        },
      ])
    },
  )
  "a value that has neither a plain name nor a line is told as that"->test(() => {
    [(".env.local", [({name: Unnamed, value: secret}: CheckSecrets_Values.named)])]
    ->CheckSecrets_Report.targetsOf
    ->CheckSecrets_Report.linesOf([{places: [disk("config.js", 4)], more: 0, others: 0}])
    ->expect
    ->toEqual([
      "  the value of a variable whose name is not shown in .env.local:",
      "    config.js, line 4",
    ])
  })
  "a value too short to be looked for is none to tell"->test(() => {
    [(".env.local", [variable("PORT", "8080")])]->CheckSecrets_Report.targetsOf->expect->toEqual([])
  })
  "a value that was not found has no line"->test(() => {
    {places: [], more: 0, others: 0}->lines->expect->toEqual([])
  })
  "the places that are not listed are counted, and the commits beside the first"->test(() => {
    {
      places: [{from: Commit("1111111"), path: Some("config.js"), added: false, spot: Line(2)}],
      more: 31,
      others: 12,
    }
    ->lines
    ->expect
    ->toEqual([
      "  the value of KEY in .env.local:",
      "    commit 1111111: config.js, line 2",
      "    and 31 more in commit 1111111",
      "    and 12 other commits of the range",
    ])
  })
  "a place git wrote outside the lines of a file is told as that"->test(() => {
    {places: [{from: Staged, path: None, added: false, spot: Other}], more: 0, others: 0}
    ->lines
    ->expect
    ->toEqual([
      "  the value of KEY in .env.local:",
      "    staged: outside the lines of a file, in what git writes of the changes",
    ])
  })
  "a file git did not name, and a commit it did not name, are told as that"->test(() => {
    {places: [{from: Commit(""), path: None, added: false, spot: Line(3)}], more: 0, others: 0}
    ->lines
    ->expect
    ->toEqual([
      "  the value of KEY in .env.local:",
      "    a commit git did not name: a file git did not name, line 3",
    ])
  })
  "the name of a file that is committed, with a value in it, is shown as it is"->test(() => {
    {places: [disk(`keys/${secret}.txt`, 1)], more: 0, others: 0}
    ->lines
    ->expect
    ->toEqual(["  the value of KEY in .env.local:", `    keys/${secret}.txt, line 1`])
  })
  "the name of a file that is not committed yet, with a value in it, is not shown"->test(() => {
    {places: [{...disk(`keys/${secret}.txt`, 1), added: true}], more: 0, others: 0}
    ->lines
    ->expect
    ->toEqual([
      "  the value of KEY in .env.local:",
      "    a new file whose name is not shown: the value of KEY in .env.local is in it, line 1",
    ])
  })
  "the name of a file that is not committed yet, with no value in it, is shown"->test(() => {
    {places: [{...disk("keys/made-up.txt", 1), added: true}], more: 0, others: 0}
    ->lines
    ->expect
    ->toEqual(["  the value of KEY in .env.local:", "    keys/made-up.txt, line 1"])
  })
  "not the name of a commit that has a value in it"->test(() => {
    [(".env.local", [variable("KEY", "1111111abc")])]
    ->CheckSecrets_Report.targetsOf
    ->CheckSecrets_Report.linesOf([
      {
        places: [
          {
            from: Commit("1111111abcdef"),
            path: Some("config.js"),
            added: false,
            spot: Line(2),
          },
        ],
        more: 0,
        others: 0,
      },
    ])
    ->expect
    ->toEqual([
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
    ->Array.flatMap(lines)
    ->expect
    ->toEqual([
      "  the value of KEY in .env.local:",
      "    many.txt, lines 1, 2, 3, 4, 5, 6, 7, 8, 9, 10",
      "    and 15 more",
    ])
  })
})

// The answer is given before these lines are made: when they cannot be made, one line
// says so, and nothing is thrown.
"check-secrets, a second look that fails"->describe(() => {
  let files = [
    (".env.local", [({name: Variable("KEY"), value: secret}: CheckSecrets_Values.named)]),
  ]
  "is one line that says so, where git fails"->testPromise(async () => {
    let outside = folder()

    (
      await files->CheckSecrets_Report.told(
        ~mode=Commits("HEAD"),
        ~root=outside,
        ~environment=Some(environment(outside)),
      )
    )
    ->Array.map(
      line =>
        line->String.startsWith(
          "  which value, and where, could not be told: git log failed: fatal: not a git repository",
        ),
    )
    ->expect
    ->toEqual([true])
  })
  "is one line that says so, where the value is not found a second time"->testPromise(async () => {
    let repository = repository()
    repository->stage("config.js", `const key = "another";\n`)

    (
      await files->CheckSecrets_Report.told(
        ~mode=Staged,
        ~root=repository,
        ~environment=Some(environment(repository)),
      )
    )
    ->expect
    ->toEqual([
      "  which value, and where, could not be told: a second look, which names the places, did not find it",
    ])
  })
  // A tracked file that cannot be read: the first look would have said "could not look".
  "keeps the places it took down before it failed, and says that they may not be all"->testPromise(
    async () => {
      let repository = repository()
      repository->commitAll([("a.txt", `${secret}\n`), ("closed.txt", "nothing\n")])
      `${repository}/closed.txt`->TestLib_NodeJsGaps.Fs.chmodSync(0o000)
      let lines = await files->CheckSecrets_Report.told(
        ~mode=Tree,
        ~root=repository,
        ~environment=Some(environment(repository)),
      )
      `${repository}/closed.txt`->TestLib_NodeJsGaps.Fs.chmodSync(0o644)
      lines
      ->expect
      ->toEqual([
        "  the value of KEY in .env.local:",
        "    a.txt, line 1",
        "  not every place may be named: a tracked file could not be read (EACCES)",
      ])
    },
  )
})
