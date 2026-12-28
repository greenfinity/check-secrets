// Which files check-secrets reads for secrets: the rule of CheckSecrets_Files, by name,
// and the words an answer names the rule and the files with. What git lists of a
// repository's files is in CheckSecrets_Where_vitest.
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
  // git names an ignored folder with a `/` after it. With the name of an env file it is
  // kept, to be reported as one that cannot be read; any other is no env file.
  "keeps a folder that stands in the place of an env file, and no other folder"->test(() => {
    ["node_modules/", "web/.env.local/", "dist/"]
    ->CheckSecrets_Files.among
    ->expect
    ->toEqual(["web/.env.local"])
  })
  "names the rule where there is no such file"->test(() => {
    "/a/repository"
    ->CheckSecrets_Files.noneIn
    ->expect
    ->toBe(
      "there is no .env or .env.* to read in /a/repository (.env.example is not read, nor an env file that is committed)",
    )
  })
  "names the main worktree too where a linked worktree has no such file either"->test(() => {
    "/a/linked-worktree"
    ->CheckSecrets_Files.noneIn(~main="/a/repository")
    ->expect
    ->toBe(
      "there is no .env or .env.* to read in /a/linked-worktree, nor in the main worktree /a/repository (.env.example is not read, nor an env file that is committed)",
    )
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
