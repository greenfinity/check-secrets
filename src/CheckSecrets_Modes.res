// The three things check-secrets can look at: the staged changes, every tracked file, the
// commits of a range. Each feeds the searches (CheckSecrets_Diff) and gives an Error when
// it could not look at all of it. git is run in the top folder of the working tree, with
// the environment that names the repository, the working tree and the index by absolute
// paths (CheckSecrets_Worktrees).
//
// After a "yes" the same things are read once more, to tell where the value is
// (CheckSecrets_Places): `tracked`, `stagedOnceMore`, `commitsOnceMore`. What they read
// decides nothing: the answer is the one of the first look.

// What git is asked to show of a change, by options: none of it is left to the git
// configuration or to the environment of the person who runs the check (what has no
// option of a command is pinned for every command, in CheckSecrets_Git).
//   --text              a file git takes for binary is searched too, whatever an
//                       attribute or core.bigFileThreshold says.
//   --no-renames        a renamed file is shown whole, as one deleted and one added; a
//                       detected rename shows no content at all (diff.renames).
//   --no-ext-diff, --no-textconv
//                       the content as it is, and from git itself (diff.external,
//                       GIT_EXTERNAL_DIFF, the diff drivers of the attributes).
//   --no-color          no colour codes inside a line (color.ui, color.diff).
//   (the folder)        the changes of the whole repository, and not of one folder
//                       (diff.relative): git is run in the top folder, of which the
//                       whole repository is the folder.
//   --unified=<lines>   the unchanged lines around a change (diff.context,
//                       GIT_DIFF_OPTS): git's own three in the output that is searched
//                       as it is, more in the one read for values of several lines
//                       (CheckSecrets_Diff).
%%private(
  let diffOptions = (~context) => [
    "--text",
    "--no-renames",
    "--no-ext-diff",
    "--no-textconv",
    "--no-color",
    `--unified=${context->Int.toString}`,
  ]

  // For the second look only, which reads the name of each file out of what git writes:
  // the marks git puts before a name by default, whatever the configuration says of them
  // (diff.noprefix, diff.mnemonicPrefix).
  let namedByDefault = ["--src-prefix=a/", "--dst-prefix=b/"]

  // What a git command shows of changes, searched as it is; and once more with more
  // unchanged lines, for the values of several lines, when there is one. `narrow`,
  // `wide`: the command of each up to the options of a diff; `after`: what follows them.
  let changes = async (top, ~narrow, ~wide, ~after, searches: CheckSecrets_Diff.t, ~environment) =>
    switch await CheckSecrets_Git.feed(
      top,
      narrow->Array.concat(diffOptions(~context=CheckSecrets_Diff.narrow))->Array.concat(after),
      searches.whole,
      ~environment,
    ) {
    | Error(reason) => Error(reason)
    | Ok() =>
      switch searches.wide {
      | None => Ok()
      | Some(context) =>
        await CheckSecrets_Git.feed(
          top,
          wide->Array.concat(diffOptions(~context))->Array.concat(after),
          searches.sides,
          ~environment,
        )
      }
    }
)

// The staged changes.
let staged = (top, searches, ~environment) => {
  let shown = ["diff", "--cached"]
  changes(top, ~narrow=shown, ~wide=shown, ~after=[], searches, ~environment)
}

// The staged changes once more, for the places of a "yes": as the search read them as
// they are, with git's own three unchanged lines.
let stagedOnceMore = (top, search, ~environment) =>
  CheckSecrets_Git.feed(
    top,
    ["diff", "--cached"]
    ->Array.concat(diffOptions(~context=CheckSecrets_Diff.narrow))
    ->Array.concat(namedByDefault),
    search,
    ~environment,
  )

// The names in what `git ls-files -z` wrote, each as the bytes git has for it: a name is
// not always valid UTF-8, and read as text such a name is another one, of no file.
let names = listed => {
  let names = []
  let start = ref(0)
  let more = ref(true)
  while more.contents {
    switch listed->NodeJs.Buffer.indexOfIntFrom(0, ~offset=start.contents) {
    | -1 => more := false
    | stop =>
      if stop > start.contents {
        names->Array.push(listed->NodeJs.Buffer.subarray(~start=start.contents, ~end_=stop))
      }
      start := stop + 1
    }
  }
  names
}

// Every tracked file as it is on disk, each given to `visit` by its name. git lists the
// files of the folder it is run in, which is the top. A file is read by the bytes of its
// name; what is given of the name is its text, which is another one for a name that is
// no UTF-8, and is for the lines of a "yes" only.
let tracked = (top, ~environment, visit) =>
  CheckSecrets_Git.bytes(top, ["ls-files", "-z"], ~environment)->Result.flatMap(listed => {
    let folder = `${top}/`->NodeJs.Buffer.fromString
    let unreadable =
      listed
      ->names
      ->Array.findMap(name =>
        try {
          visit(
            name->NodeJs.Buffer.toString,
            NodeJs.Buffer.concat([folder, name])->NodeJsGaps.Fs.readFileAtSync,
          )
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
let tree = (top, search: CheckSecrets_Searcher.t, ~environment) =>
  top->tracked(~environment, (_, content) => {
    search.feed(content)
    search.cut()
  })

// What git is asked to show of each commit, whatever the configuration says:
//   --format, --notes   the name of the commit, who made it, the whole message and the
//                       notes git shows below it, which is what git's own form of a
//                       commit shows: a format of the configuration may leave the
//                       message out, or show more, the names of its tree and of its
//                       parents (format.pretty). The message is not indented, so that a
//                       value of several lines is in it as it stands.
//   --encoding=UTF-8    the message in UTF-8, in which the values are looked for: a
//                       commit that says it is in another encoding is read in that one,
//                       and its text given in UTF-8 (i18n.logOutputEncoding).
//   --diff-merges=separate
//                       a merge is compared with each of its parents, so what a merge
//                       itself brought is seen (log.diffMerges).
// The changes of a root commit are shown by a setting pinned in CheckSecrets_Git.
%%private(
  let shown = [
    "log",
    "--format=%H%n%an <%ae>%n%cn <%ce>%n%B%n%N",
    "--notes",
    "--encoding=UTF-8",
    "--patch",
    "--diff-merges=separate",
  ]
  // The changes alone, for the values of several lines: no line of a message is a line
  // of a file.
  let changesOnly = ["log", "--format=", "--patch", "--diff-merges=separate"]
)

// The changes and the messages of the commits of a range; how many commits they are.
//
// The commits are read a second time as git has stored them, byte for byte (cat-file,
// CheckSecrets_Stored): what `git log` gives of a message is its text read in the
// encoding the commit names, and a commit may name one and hold another
// (i18n.commitEncoding set to Latin-1, and the message typed in UTF-8). Its bytes hold
// the value then, and its text as git reads it does not.
let commits = async (top, range, searches: CheckSecrets_Diff.t, ~environment) => {
  // --end-of-options: a range is never read as an option.
  let ofRange = ["--end-of-options", range]
  switch CheckSecrets_Git.bytes(top, ["rev-list"]->Array.concat(ofRange), ~environment) {
  | Error(reason) => Error(reason)
  | Ok(listed) =>
    // One line each.
    switch listed->NodeJs.Buffer.toString->String.split("\n")->Array.length - 1 {
    | count if count > 0 =>
      switch await changes(
        top,
        ~narrow=shown,
        ~wide=changesOnly,
        ~after=ofRange,
        searches,
        ~environment,
      ) {
      | Error(reason) => Error(reason)
      | Ok() =>
        let stored = CheckSecrets_Stored.make(searches.whole)

        (
          await CheckSecrets_Git.feed(
            top,
            ["cat-file", "--batch"],
            stored.reader,
            ~input=listed,
            ~environment,
          )
        )->Result.flatMap(() =>
          stored.whole()
            ? Ok(count)
            : Error("git cat-file did not give every commit of the range, whole")
        )
      }
    | _ => Error(`the range ${range} names no commit`)
    }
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
// A merge is compared with each of its parents, as for the search (--diff-merges), and
// the message is in UTF-8 (--encoding).
// What the search read and this does not show (the message of a commit as its bytes are
// stored, where git reads another text of them; a value of several lines, of which this
// form has every line behind a mark or an indent) is told without a place
// (CheckSecrets_Report).
let commitsOnceMore = (top, range, search, ~environment) =>
  CheckSecrets_Git.feed(
    top,
    ["log", "--patch", "--diff-merges=separate"]
    ->Array.concat(diffOptions(~context=CheckSecrets_Diff.narrow))
    ->Array.concat(namedByDefault)
    ->Array.concat([
      "--reverse",
      "--topo-order",
      "--format=fuller",
      "--notes",
      "--encoding=UTF-8",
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
