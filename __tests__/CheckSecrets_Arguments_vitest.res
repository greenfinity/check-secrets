// The arguments of check-secrets.
open Vitest
open Expect

"check-secrets, the arguments"->describe(() => {
  let parse = CheckSecrets_Arguments.parse
  "none: the staged changes"->test(() => {
    []->parse->expect->toEqual(Some(Staged))
  })
  "--tree: the tracked files"->test(() => {
    ["--tree"]->parse->expect->toEqual(Some(Tree))
  })
  "--commits and a range: the commits of the range"->test(() => {
    ["--commits", "main..HEAD"]->parse->expect->toEqual(Some(Commits("main..HEAD")))
  })
  [
    ("--commits without a range", ["--commits"]),
    ("--commits with an empty range", ["--commits", ""]),
    ("--commits with two ranges", ["--commits", "main..HEAD", "HEAD~1..HEAD"]),
    ("--tree with an argument", ["--tree", "main"]),
    ("an option it does not know", ["--all"]),
    ("a range without --commits", ["main..HEAD"]),
    ("an empty argument", [""]),
    ("the two options together", ["--tree", "--commits", "main..HEAD"]),
  ]->Array.forEach(((mistake, arguments)) =>
    `refuses ${mistake}`->test(
      () => {
        arguments->parse->expect->toEqual(None)
      },
    )
  )
})
