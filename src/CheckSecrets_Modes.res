// The three things check-secrets can look at: the staged changes, every tracked file, the
// commits of a range. Each feeds the search and gives an Error when it could not look at
// all of it.
//
// After a "yes" the same things are read once more, to tell where the value is
// (CheckSecrets_Places): `tracked`, `stagedOnceMore`, `commitsOnceMore`. What they read
// decides nothing: the answer is the one of the first look.

// --text: a file git takes for binary is searched too. --no-renames: a renamed file is
// shown whole, as one deleted and one added; a detected rename shows no content at all.
// --no-ext-diff, --no-textconv: the content as it is, whatever the configuration says.
%%private(
  let diffOptions = ["--text", "--no-renames", "--no-ext-diff", "--no-textconv", "--no-color"]

  // For the second look only, which reads the name of each file out of what git writes:
  // the marks git puts before a name by default, whatever the configuration says of them
  // (diff.noprefix, diff.mnemonicPrefix).
  let namedByDefault = ["--src-prefix=a/", "--dst-prefix=b/"]
)

// The staged changes.
let staged = (root, search, ~environment) =>
  CheckSecrets_Git.feed(root, ["diff", "--cached"]->Array.concat(diffOptions), search, ~environment)

// The staged changes once more, for the places of a "yes".
let stagedOnceMore = (root, search, ~environment) =>
  CheckSecrets_Git.feed(
    root,
    ["diff", "--cached"]->Array.concat(diffOptions)->Array.concat(namedByDefault),
    search,
    ~environment,
  )

// Every tracked file as it is on disk, each given to `visit` by its name.
let tracked = (root, ~environment, visit) =>
  CheckSecrets_Git.output(root, ["ls-files", "-z"], ~environment)->Result.flatMap(names => {
    let unreadable =
      names
      ->String.split("\u0000")
      ->Array.filter(name => name != "")
      ->Array.findMap(name =>
        try {
          visit(name, NodeJs.Path.join2(root, name)->NodeJs.Fs.readFileSync)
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

// Every tracked file as it is on disk, searched.
let tree = (root, search: CheckSecrets_Searcher.t, ~environment) =>
  root->tracked(~environment, (_, content) => {
    search.feed(content)
    search.cut()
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

// The commits of a range once more, for the places of a "yes". What is asked for beside
// what the search read:
//   - the oldest first, and none before a commit it was made of (--reverse
//     --topo-order): the first commit that has a value is then the one that brought it
//     in, where a commit of the range did;
//   - git's own form of a commit, whatever the configuration says of that
//     (format.pretty): the fuller one, which has all that the form of the search has
//     when nothing is configured, and the notes that form shows (--notes).
// What the search read and this does not show (another form that is configured, the
// marks before the names of files) is told without a place (CheckSecrets_Report).
let commitsOnceMore = (root, range, search, ~environment) =>
  CheckSecrets_Git.feed(
    root,
    ["log", "-p", "-m"]
    ->Array.concat(diffOptions)
    ->Array.concat(namedByDefault)
    ->Array.concat([
      "--reverse",
      "--topo-order",
      "--format=fuller",
      "--notes",
      "--end-of-options",
      range,
    ]),
    search,
    ~environment,
  )

// The commits a range leaves out and is made of: those before it, which are not what is
// about to be pushed. None when the range goes back to the first commit of all.
let boundaries = (root, range, ~environment) =>
  CheckSecrets_Git.output(
    root,
    ["rev-list", "--boundary", "--end-of-options", range],
    ~environment,
  )->Result.map(commits =>
    commits
    ->String.split("\n")
    ->Array.filterMap(line =>
      line->String.startsWith("-") ? Some(line->String.slice(~start=1)) : None
    )
  )

%%private(let commitName = /^[0-9a-f]{7,64}$/)

// The short names git gives these commits, in their order. The commits are given by the
// names git wrote them under, of letters and digits: anything else is not asked.
let shortNames = (root, commits, ~environment) =>
  if commits == [] {
    Ok([])
  } else if !(commits->Array.every(commit => commitName->RegExp.test(commit))) {
    Error("a commit has a name that is none of git's")
  } else {
    CheckSecrets_Git.output(
      root,
      ["rev-list", "--no-walk=unsorted", "--abbrev-commit"]->Array.concat(commits),
      ~environment,
    )
    ->Result.map(names => names->String.trim->String.split("\n"))
    ->Result.flatMap(names =>
      names->Array.length == commits->Array.length
        ? Ok(names)
        : Error("git did not name every commit")
    )
  }
