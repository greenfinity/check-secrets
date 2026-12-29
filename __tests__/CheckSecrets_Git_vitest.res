// The texts git has at names, asked of one git: CheckSecrets_Git.blobs, on a small
// repository made for the test (TestLib_Repository). The tests need git, and nothing of
// the user's git configuration.
open Vitest
open Expect
open TestLib_Repository

afterAll(cleanUp)

"check-secrets, the versions git has of a file"->describe(() => {
  // A repository with a README, a folder, and a file with letters of more than one byte
  // before another file's turn.
  let repository = () => {
    let repository = repositoryOf(None)
    repository->commit("folder/letters.txt", "héllo=wörld\n")
    repository
  }
  let blobs = (repository, names) =>
    CheckSecrets_Git.blobs(repository, names, ~environment=Some(environment(repository)))
  "are given in the order of the names, None where git has no file"->test(() => {
    repository()
    ->blobs([":0:README.md", "HEAD:nothing-of-this-name", "HEAD:README.md"])
    ->expect
    ->toEqual(Ok([Some("# a test\n"), None, Some("# a test\n")]))
  })
  "are cut by their size in bytes, not in letters"->test(() => {
    repository()
    ->blobs(["HEAD:folder/letters.txt", "HEAD:README.md"])
    ->expect
    ->toEqual(Ok([Some("héllo=wörld\n"), Some("# a test\n")]))
  })
  "have the staged text where that is another than the committed one"->test(() => {
    let repository = repository()
    repository->stage("README.md", "# staged\n")
    repository
    ->blobs([":0:README.md", "HEAD:README.md"])
    ->expect
    ->toEqual(Ok([Some("# staged\n"), Some("# a test\n")]))
  })
  // git has a folder at that name: what it writes of it is no text of a file.
  "are None for a name at which git has a folder"->test(() => {
    repository()
    ->blobs(["HEAD:folder", "HEAD:README.md"])
    ->expect
    ->toEqual(Ok([None, Some("# a test\n")]))
  })
  // git reads a name to the end of its line: a name with a line end in it is two names
  // to git, and every answer after it would be taken for the one before.
  "are an Error when git did not answer once for every name"->test(() => {
    repository()
    ->blobs([":0:.env.with\na-line-end", "HEAD:README.md"])
    ->expect
    ->toEqual(Error("git cat-file did not answer for every file it was asked for"))
  })
  "are none, and no git is run, for no name"->test(() => {
    folder()->blobs([])->expect->toEqual(Ok([]))
  })
  "are an Error outside a repository"->test(() => {
    folder()->blobs(["HEAD:README.md"])->Result.isError->expect->toBe(true)
  })
})

// Whether git has a file at a name: what a "yes" asks before it shows the name of a file
// that has something in common with a value.
"check-secrets, whether git has a file at a name"->describe(() => {
  let repository = () => {
    let repository = repositoryOf(None)
    repository->commit("folder/letters.txt", "héllo=wörld\n")
    repository->commit("a blob 12", "made-up\n")
    repository
  }
  let files = (repository, names) =>
    CheckSecrets_Git.files(repository, names, ~environment=Some(environment(repository)))
  "is said of each name, in their order: of a file, and not of a folder or of nothing"->test(() => {
    repository()
    ->files(["HEAD:README.md", "HEAD:folder", "HEAD:nothing here", "HEAD:folder/letters.txt"])
    ->expect
    ->toEqual(Ok([true, false, false, true]))
  })
  "is said of the commit that is asked, not of a later one"->test(() => {
    repository()
    ->files(["HEAD~2:folder/letters.txt", "HEAD~1:folder/letters.txt"])
    ->expect
    ->toEqual(Ok([false, true]))
  })
  // git answers for a name it does not have with the name itself: no name that is asked
  // can make that answer look like the one for a file.
  "is not said of a name that git does not have and that reads like git's answer for a file"->test(
    () => {
      repository()
      ->files([
        "HEAD~1:a blob 12",
        "HEAD~1:0123456789012345678901234567890123456789 blob 12",
        "HEAD:x missing",
      ])
      ->expect
      ->toEqual(Ok([false, false, false]))
    },
  )
  "is said of a file whose name reads like a part of git's answer"->test(() => {
    repository()->files(["HEAD:a blob 12"])->expect->toEqual(Ok([true]))
  })
  "is not said where there is no commit yet"->test(() => {
    let repository = folder()
    repository->git(["init", "-q", "-b", "main"])
    repository->files(["HEAD:README.md"])->expect->toEqual(Ok([false]))
  })
  // git reads a name to the end of its line: of a name with a line end in it git answers
  // twice, and no answer after it is that of the name it would be taken for.
  "is an Error for a name with a line end in it: git answers for more names than were asked"->test(
    () => {
      repository()->files(["HEAD:README.md", "HEAD:two\nlines"])->Result.isError->expect->toBe(true)
    },
  )
  "is an Error outside a repository"->test(() => {
    folder()->files(["HEAD:README.md"])->Result.isError->expect->toBe(true)
  })
  "is nothing, and no git is run, for no name"->test(() => {
    folder()->files([])->expect->toEqual(Ok([]))
  })
})
