// Where check-secrets takes a folder for the top of a worktree of the repository:
// what git answered there, read by CheckSecrets_Worktrees.topOf. The worktrees themselves,
// linked ones and hooks, are in CheckSecrets_Where_vitest.
open Vitest
open Expect

"check-secrets, the top git names in a folder"->describe(() => {
  let topOf = CheckSecrets_Worktrees.topOf
  "is taken when the git folder git finds there is the one that was looked for"->test(() => {
    ["/a/repository", "/a/repository/.git"]
    ->topOf(~asked="/a/repository", ~gitDir="/a/repository/.git")
    ->expect
    ->toEqual(Some("/a/repository"))
  })
  "is taken with a git folder named from the folder git was asked in"->test(() => {
    ["/a/repository", ".git"]
    ->topOf(~asked="/a/repository", ~gitDir="/a/repository/.git")
    ->expect
    ->toEqual(Some("/a/repository"))
  })
  // Of a submodule: git is asked in its git folder, which is in the repository above it.
  "may be another folder than the one git was asked in"->test(() => {
    ["/a/repository/module", "."]
    ->topOf(~asked="/a/repository/.git/modules/module", ~gitDir="/a/repository/.git/modules/module")
    ->expect
    ->toEqual(Some("/a/repository/module"))
  })
  "is not taken when git finds another repository there"->test(() => {
    ["/another/repository", "/another/repository/.git"]
    ->topOf(~asked="/another/repository/folder", ~gitDir="/a/repository/.git")
    ->expect
    ->toEqual(None)
  })
  "is not taken when git did not answer with a top and a git folder"->test(() => {
    ["/a/repository"]
    ->topOf(~asked="/a/repository", ~gitDir="/a/repository/.git")
    ->expect
    ->toEqual(None)
  })
})
