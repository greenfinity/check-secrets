// Which files check-secrets reads for secrets, and how much of each: the rule of
// CheckSecrets_Files, by name and by what git says of a file, and the words an answer
// names the rule and the files with. What git says of the files of a real repository is
// in CheckSecrets_Where_vitest.
open Vitest
open Expect

"check-secrets, which files hold secrets"->describe(() => {
  [
    ".env",
    ".env.local",
    ".env.development",
    ".env.test",
    ".env.test.local",
    ".env.staging.local",
  ]->Array.forEach(name =>
    `reads ${name}`->test(
      () => {
        name->CheckSecrets_Files.isSecretsFile->expect->toBe(true)
      },
    )
  )
  [
    (".env.example", "the one env file that is committed"),
    (".envrc", "no env file by the rule"),
    (".environment", "no env file"),
    ("env.local", "no dot before it"),
    ("local.env", "no env file by the rule"),
    (".gitignore", "no env file"),
    ("README.md", "no env file"),
  ]->Array.forEach(((name, reason)) =>
    `does not read ${name}: ${reason}`->test(
      () => {
        name->CheckSecrets_Files.isSecretsFile->expect->toBe(false)
      },
    )
  )
  "picks the secrets files of a folder's names, sorted"->test(() => {
    [".gitignore", ".env.local", "README.md", ".env.example", ".env", ".env.development.local"]
    ->CheckSecrets_Files.among
    ->expect
    ->toEqual([".env", ".env.development.local", ".env.local"])
  })
  "finds none in a folder that has only .env.example"->test(() => {
    [".env.example", "package.json"]->CheckSecrets_Files.among->expect->toEqual([])
  })
  // The paths are git's, from the top of a worktree: the rule is of the file's own name.
  "picks them by their own names out of paths of any depth, sorted by path"->test(() => {
    [
      "service/.env",
      "web/packages/site/.env.local",
      "web/packages/site/src/index.js",
      ".env.local",
      "web/packages/site/.env.example",
      "web/.env.d/notes.txt",
    ]
    ->CheckSecrets_Files.among
    ->expect
    ->toEqual([".env.local", "service/.env", "web/packages/site/.env.local"])
  })
  "does not take a file for one because its folder has such a name"->test(() => {
    [".env/bin/activate", ".env.local/notes.txt"]->CheckSecrets_Files.among->expect->toEqual([])
  })
  "names a file once that git named in two of its lists"->test(() => {
    ["web/.env.local", ".env", "web/.env.local"]
    ->CheckSecrets_Files.among
    ->expect
    ->toEqual([".env", "web/.env.local"])
  })
  // git names a folder with a `/` after it: a folder is no env file, whatever its name.
  "takes no folder for an env file, not one that has the name of one"->test(() => {
    ["node_modules/", ".env/", "web/.env.local/", "dist/"]
    ->CheckSecrets_Files.among
    ->expect
    ->toEqual([])
  })
  "names the rule where there is no such file"->test(() => {
    "/a/repository"
    ->CheckSecrets_Files.noneIn
    ->expect
    ->toBe(
      "there is no .env or .env.* to read in /a/repository (.env.example is not read, nor what is committed of an env file that no rule ignores)",
    )
  })
  "names the main worktree too where a linked worktree has no such file either"->test(() => {
    "/a/linked-worktree"
    ->CheckSecrets_Files.noneIn(~main="/a/repository")
    ->expect
    ->toBe(
      "there is no .env or .env.* to read in /a/linked-worktree, nor in the main worktree /a/repository (.env.example is not read, nor what is committed of an env file that no rule ignores)",
    )
  })
})

// What `git diff --cached --name-status -z` says of the index, with a file the last commit
// has byte for byte under another name told as a rename.
"check-secrets, what the staged changes do to a path"->describe(() => {
  let nul = "\u0000"
  let listOf = fields => fields->Array.map(field => `${field}${nul}`)->Array.join("")
  "a new file is added"->test(() => {
    ["A", ".env.local"]->listOf->CheckSecrets_Files.stagedOf->expect->toEqual([Added(".env.local")])
  })
  "a renamed file has the path the last commit has it at"->test(() => {
    ["R100", "old/.env.production", "new/.env.production"]
    ->listOf
    ->CheckSecrets_Files.stagedOf
    ->expect
    ->toEqual([Renamed({from: "old/.env.production", path: "new/.env.production"})])
  })
  "a changed file, and one of another type, is changed"->test(() => {
    ["M", ".env", "T", ".env.test"]
    ->listOf
    ->CheckSecrets_Files.stagedOf
    ->expect
    ->toEqual([Changed(".env"), Changed(".env.test")])
  })
  "a file of a merge that is not finished is unmerged"->test(() => {
    ["U", ".env"]->listOf->CheckSecrets_Files.stagedOf->expect->toEqual([Unmerged(".env")])
  })
  "a deleted file is none: it is in the index no more"->test(() => {
    ["D", ".env.test", "A", ".env.local"]
    ->listOf
    ->CheckSecrets_Files.stagedOf
    ->expect
    ->toEqual([Added(".env.local")])
  })
  "the paths after a rename are read from where its two paths end"->test(() => {
    ["R100", "a/.env", "b/.env", "M", "config.js", "A", ".env.local"]
    ->listOf
    ->CheckSecrets_Files.stagedOf
    ->expect
    ->toEqual([
      Renamed({from: "a/.env", path: "b/.env"}),
      Changed("config.js"),
      Added(".env.local"),
    ])
  })
  "an empty list has none"->test(() => {
    ""->CheckSecrets_Files.stagedOf->expect->toEqual([])
  })
})

// The rule itself: what is read of an env file, by what git says of it.
"check-secrets, how much of an env file is read"->describe(() => {
  let nothing: CheckSecrets_Files.listed = {
    ignored: [],
    untracked: [],
    inIgnoredFolders: [],
    special: [],
    tracked: [],
    trackedThoughIgnored: [],
    staged: [],
  }
  let whole = (path, ~tracked): CheckSecrets_Files.file => {
    path,
    tracked,
    unmerged: false,
    read: Whole,
  }
  let changes = (path, ~committedAt=path, ~unmerged=false): CheckSecrets_Files.file => {
    path,
    tracked: true,
    unmerged,
    read: NotCommitted({committedAt: committedAt}),
  }
  let planned = CheckSecrets_Files.planned
  "one that git ignores is read whole"->test(() => {
    {...nothing, ignored: [".env.local", "web/index.res.mjs", "node_modules/"]}
    ->planned
    ->expect
    ->toEqual([whole(".env.local", ~tracked=false)])
  })
  "one that is only untracked is read whole"->test(() => {
    {...nothing, untracked: ["service/.env", "notes.txt"]}
    ->planned
    ->expect
    ->toEqual([whole("service/.env", ~tracked=false)])
  })
  // It may be the copy a build made of a committed env file.
  "of one directly in a folder that is ignored as a whole, what is not published is read"->test(
    () => {
      {...nothing, ignored: ["dist/"], inIgnoredFolders: ["dist/.env.production"]}
      ->planned
      ->expect
      ->toEqual([
        {path: "dist/.env.production", tracked: false, unmerged: false, read: NotPublished},
      ])
    },
  )
  // A folder that has no tracked file yet: git names it, and the env file in it too.
  "one that git names by itself is read whole, though its folder was looked into as well"->test(
    () => {
      {
        ...nothing,
        ignored: ["packages/new/", "packages/new/.env.local"],
        inIgnoredFolders: ["packages/new/.env.local"],
      }
      ->planned
      ->expect
      ->toEqual([whole("packages/new/.env.local", ~tracked=false)])
    },
  )
  "a pipe in the top folder is read whole"->test(() => {
    {...nothing, special: [".env"]}->planned->expect->toEqual([whole(".env", ~tracked=false)])
  })
  // Whether it was changed is not asked of git: its values are compared.
  "of every one that is committed on purpose, what is not committed is read"->test(() => {
    {...nothing, tracked: [".env.production", "web/.env.test", "config.js"]}
    ->planned
    ->expect
    ->toEqual([changes(".env.production"), changes("web/.env.test")])
  })
  "one that is tracked although a rule ignores it is read whole"->test(() => {
    {...nothing, tracked: [".env.local"], trackedThoughIgnored: [".env.local"]}
    ->planned
    ->expect
    ->toEqual([whole(".env.local", ~tracked=true)])
  })
  "one that is staged for its first commit is read whole"->test(() => {
    {...nothing, tracked: [".env.local"], staged: [Added(".env.local")]}
    ->planned
    ->expect
    ->toEqual([whole(".env.local", ~tracked=true)])
  })
  "of a committed one with a staged change, what is not committed is read"->test(() => {
    {...nothing, tracked: [".env"], staged: [Changed(".env")]}
    ->planned
    ->expect
    ->toEqual([changes(".env")])
  })
  "of a renamed one, what the last commit does not have at its old path"->test(() => {
    {
      ...nothing,
      tracked: ["site/.env.production"],
      staged: [Renamed({from: "web/.env.production", path: "site/.env.production"})],
    }
    ->planned
    ->expect
    ->toEqual([changes("site/.env.production", ~committedAt="web/.env.production")])
  })
  "one of a merge that is not finished has no staged version to read"->test(() => {
    {...nothing, tracked: [".env"], staged: [Unmerged(".env")]}
    ->planned
    ->expect
    ->toEqual([changes(".env", ~unmerged=true)])
  })
  "the rule that ignores it counts before what is staged of it"->test(() => {
    {
      ...nothing,
      tracked: [".env.local"],
      trackedThoughIgnored: [".env.local"],
      staged: [Changed(".env.local")],
    }
    ->planned
    ->expect
    ->toEqual([whole(".env.local", ~tracked=true)])
  })
  "a tracked one is read as a tracked one, in whatever other list it is"->test(() => {
    {...nothing, special: [".env"], inIgnoredFolders: [".env"], tracked: [".env"]}
    ->planned
    ->expect
    ->toEqual([changes(".env")])
  })
  "they are read and named in the order of their paths, tracked or not"->test(() => {
    {
      ...nothing,
      ignored: ["web/.env.local", ".env.local", "dist/"],
      inIgnoredFolders: ["dist/.env"],
      tracked: ["service/.env"],
    }
    ->planned
    ->Array.map(({path}) => path)
    ->expect
    ->toEqual([".env.local", "dist/.env", "service/.env", "web/.env.local"])
  })
  "an answer names one of which only the changes were read as that"->test(() => {
    "service/.env"->CheckSecrets_Files.changesOf->expect->toBe("service/.env (its changes)")
  })
})

"check-secrets, how an answer names the files it read"->describe(() => {
  let here = (paths): CheckSecrets_Files.found => {root: "/a/worktree", paths, ofMain: false}
  let main = (paths): CheckSecrets_Files.found => {root: "/a/repository", paths, ofMain: true}
  "by their paths from the top of the worktree"->test(() => {
    [here([".env.local", "web/.env.local"])]
    ->CheckSecrets_Files.named
    ->expect
    ->toBe(".env.local, web/.env.local")
  })
  "those of the main worktree as its files, with where it is"->test(() => {
    [here([]), main([".env.local", "web/.env.local"])]
    ->CheckSecrets_Files.named
    ->expect
    ->toBe(".env.local, web/.env.local of the main worktree (/a/repository)")
  })
  "those of a linked worktree and of its main worktree apart"->test(() => {
    [here([".env.test.local"]), main([".env.local"])]
    ->CheckSecrets_Files.named
    ->expect
    ->toBe(".env.test.local of this worktree and .env.local of the main worktree (/a/repository)")
  })
  "those of a linked worktree alone when the main worktree has none"->test(() => {
    [here([".env.test.local"]), main([])]
    ->CheckSecrets_Files.named
    ->expect
    ->toBe(".env.test.local")
  })
})
