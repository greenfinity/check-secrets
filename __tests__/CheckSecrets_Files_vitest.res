// Which files check-secrets reads for secrets: the rule of CheckSecrets_Files, by name.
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
  "names the rule where there is no such file"->test(() => {
    "/a/repository"
    ->CheckSecrets_Files.noneIn
    ->expect
    ->toBe("there is no .env or .env.* in /a/repository (.env.example is not read)")
  })
})
