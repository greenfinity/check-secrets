// The three things check-secrets can look at: the staged changes, every tracked file, the
// commits of a range. Each feeds the search and gives an Error when it could not look at
// all of it.

// --text: a file git takes for binary is searched too. --no-renames: a renamed file is
// shown whole, as one deleted and one added; a detected rename shows no content at all.
// --no-ext-diff, --no-textconv: the content as it is, whatever the configuration says.
%%private(
  let diffOptions = ["--text", "--no-renames", "--no-ext-diff", "--no-textconv", "--no-color"]
)

// The staged changes.
let staged = (root, search, ~environment) =>
  CheckSecrets_Git.feed(root, ["diff", "--cached"]->Array.concat(diffOptions), search, ~environment)

// Every tracked file as it is on disk.
let tree = (root, search: CheckSecrets_Searcher.t, ~environment) =>
  CheckSecrets_Git.output(root, ["ls-files", "-z"], ~environment)->Result.flatMap(names => {
    let unreadable =
      names
      ->String.split("\u0000")
      ->Array.filter(name => name != "")
      ->Array.findMap(name =>
        try {
          search.feed(NodeJs.Path.join2(root, name)->NodeJs.Fs.readFileSync)
          search.cut()
          None
        } catch {
        | JsExn(error) =>
          switch error->NodeJsGaps.Error.code {
          // Tracked and not on disk as a file: deleted but not staged, or a submodule's
          // folder.
          | Some("ENOENT") | Some("EISDIR") => None
          | code => Some(`a tracked file could not be read (${code->Option.getOr("undefined")})`)
          }
        }
      )
    switch unreadable {
    | Some(reason) => Error(reason)
    | None => Ok()
    }
  })

// The changes and the messages of the commits of a range; how many commits they are.
let commits = async (root, range, search, ~environment) =>
  // --end-of-options: a range is never read as an option.
  switch CheckSecrets_Git.output(
    root,
    ["rev-list", "--count", "--end-of-options", range],
    ~environment,
  ) {
  | Error(reason) => Error(reason)
  | Ok(counted) =>
    switch counted->String.trim->Int.fromString {
    | Some(count) if count > 0 =>
      // -m: a merge is compared with each of its parents, so what a merge itself brought
      // is seen.
      let fed = await CheckSecrets_Git.feed(
        root,
        ["log", "-p", "-m"]->Array.concat(diffOptions)->Array.concat(["--end-of-options", range]),
        search,
        ~environment,
      )
      fed->Result.map(() => count)
    | _ => Error(`the range ${range} names no commit`)
    }
  }
