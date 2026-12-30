// What a "yes" says below its first line: which value it means, and where it is.
//
// The first line and the status are the answer, and are as they were: these lines come
// after them, on the standard output, and whatever reads the first line can leave them
// unread. A "no", "nothing was looked for" and "could not look" have none.
//
// Every value the search found is told, each by itself:
//   - one line that names it, by the env files that have it and the variable it is the
//     value of in each: "the value of API_KEY in .env.local". A value that several
//     variables or files have is named once, with all of them. Two values of one
//     variable are two, each with its own places, and are told apart by the numbers of
//     their lines in the env file, or as the staged file and the one on disk: "the value
//     of API_KEY (line 7) in .env.local". Only what the parser and the shell read of one
//     line in two ways is told as one. When the names of a file are told, and when a
//     value by the number of its line, is the rule of CheckSecrets_Values;
//   - then its places, a line each: the tracked file and its lines; of the staged
//     changes the file and the lines of the staged version; of a range of commits the
//     first commit that has it, the oldest, with the places in it, and how many other
//     commits of the range have it. A commit has a value when the value is in what git
//     shows of the commit, which is what the check looks at: its message, its notes and
//     the lines above them, the lines it adds, the lines it takes out, and the unchanged
//     lines git shows beside a change;
//   - at most `most` places, the first ones, in the order they were read: the tracked
//     files by their names, then the staged changes; then a line that counts the others;
//   - when the second look, which takes down the places, did not find the value where
//     the search did: a line that says so. A value that was found is never left out.
//
// Never a value of its own accord: not whole, not a part of it, not its length, not the
// line of an env file or of a tracked file that holds it, and no word of git's about a
// failure. What is shown beside the words of the report are names: of env files, as the
// first line has them; of variables; of tracked files; of commits. A name is shown only
// when it is known that showing it publishes nothing. What a name can give away is a
// piece of a value, so the question is the same for every name: does it have something
// in common with a value that is looked for, whichever value? "In common" is a run of
// 8 characters or more that stands in the name and in the value, anywhere in either,
// in capitals or in small letters: 8 is the length from which a value is looked for at
// all. A name shorter than that has nothing in common with any value, and neither has
// one that has the characters of a value with something between them.
//   - The name of a variable comes from an env file, of which nothing is public. It is
//     shown when it has nothing in common with a value. Or else the number of its line
//     is.
//   - The name of a file is shown when it has nothing in common with a value. A name
//     that has is shown only when git says that a file of exactly that name is committed
//     already, outside what is looked at: in the last commit, for the staged changes and
//     the tracked files; in a commit the range begins after, for a range of commits.
//     Such a name is in the repository, and showing it publishes nothing; the report
//     never says which part of it is a value. Whenever git does not say so (no such
//     commit, a file in a merge that is not finished, a name git cannot be asked, a git
//     that fails), the name is not shown. It is asked of git, not read out of the
//     changes.
//   - The name of a file in which the value that is reported was found is never shown.
//   - The short name of a commit is shown when the whole name of the commit, which the
//     short one is the beginning of, has nothing in common with a value.
// A name is shown without the characters that could end a line.
//
// The report is made after the answer, and decides nothing (CheckSecrets_Places). When
// it cannot be made, it says so in one line of its own words, and the answer stands.

// How many places of a value are listed. The others are counted in a last line.
let most = 10

// An env file as these lines name it, and what tells a value in it: the name of the
// variable, where the names of the file are told; the number of the line; and whether it
// is the staged version of the file that has it.
type source = {file: string, name: option<string>, line: option<int>, staged: bool}

// What is told as one value: what the same lines of the same files have. Those are one
// value, or what the parser and the shell read of one line in two ways. A value of which
// a line is not known is one by itself.
type target = {sources: array<source>, values: array<string>}

%%private(
  let byLine = (one, other) =>
    switch (one, other) {
    | (Some(one), Some(other)) => Int.compare(one, other)
    | (Some(_), None) => Ordering.less
    | (None, Some(_)) => Ordering.greater
    | (None, None) => Ordering.equal
    }

  // The order of the values of one env file: by the names of their variables, then by
  // their lines; those without a name after the others.
  let inOrder = (one: CheckSecrets_Values.named, other: CheckSecrets_Values.named) =>
    switch (one.name, other.name) {
    | (Some(one), Some(other)) if one != other => String.compare(one, other)
    | (Some(_), None) => Ordering.less
    | (None, Some(_)) => Ordering.greater
    | _ => byLine(one.line, other.line)
    }
)

// The targets of the env files that were read, each given by the name these lines have
// for it, by the values to look for of the file on disk and by those of its staged
// version. Their order is that of the report: the env files as the first line names
// them, and the values of each by the names of their variables.
let targetsOf = files => {
  let sources = Map.make()
  files->Array.forEach(((file, disk, staged)) =>
    [(false, disk), (true, staged)]->Array.forEach(((staged, named)) =>
      named
      ->Array.toSorted(inOrder)
      ->Array.forEach(
        ({name, line, value}: CheckSecrets_Values.named) =>
          // The one rule of what is looked for: trimmed, and not too short; a value of
          // several lines with the line ends a file can have, which are two values that
          // the same line has, and so one that is told.
          [value]
          ->CheckSecrets_Values.lookedFor
          ->Array.forEach(
            value => {
              let source = {file, name, line, staged}
              switch sources->Map.get(value) {
              | None => sources->Map.set(value, [source])
              | Some(known) =>
                if !(known->Array.some(known => known == source)) {
                  known->Array.push(source)
                }
              }
            },
          ),
      )
    )
  )
  let targets = Map.make()
  sources->Map.forEachWithKey((sources, value) => {
    // Two values are one only where it is known that the same lines have both.
    let key =
      sources->Array.every(({line}) => line != None)
        ? sources->JSON.stringifyAny->Option.getOr("")
        : `\u0000${value}`
    switch targets->Map.get(key) {
    | None => targets->Map.set(key, {sources, values: [value]})
    | Some(target) => target.values->Array.push(value)
    }
  })
  targets->Map.values->Iterator.toArray
}

// The places that are one line of the report: the lines of one file that are of one kind,
// one after the other, by their numbers; or the names of files, one after the other, by
// how many they are.
type row = {place: CheckSecrets_Places.place, numbers: array<int>, mutable names: int}

// What the lines are written with: the targets and their values, what git said of the
// names that have something in common with a value, and the short names of the commits.
type known = {
  targets: array<target>,
  // Every run of `common` characters of every value, with the number of a target that
  // has it: what a name is looked through for.
  runs: Map.t<string, int>,
  // The env files of which a staged version was read beside the one on disk.
  tracked: Set.t<string>,
  values: array<string>,
  // How many lines set each variable of each file, and how many targets have a value of
  // each line: where it is more than one, the line and the version are told.
  lines: Map.t<string, Set.t<int>>,
  shared: Map.t<string, int>,
  // The paths git said are committed already, outside what is looked at.
  committed: Set.t<string>,
  // The short name of each commit.
  short: Map.t<string, string>,
}

// How long a run of characters is that a name and a value have in common, from which on
// the name is taken for one that can give a piece of the value away: the length from
// which a value is looked for.
let common = CheckSecrets_Values.shortest

%%private(
  let lineBreakers = /[\x00-\x1f\x7f]/g

  // A name without the characters that could end the line.
  let plain = name => name->String.replaceRegExp(lineBreakers, "?")

  let unique = texts => texts->Set.fromArray->Set.toArray

  // The number of a target a name has something in common with: a run of `common`
  // characters of the name is one of a value. The name is gone through once, run by
  // run, and each run is looked up among those of the values: the time grows with the
  // length of the name, and not with how many values there are.
  let inCommon = (name, ~known) => {
    let last = name->String.length - common
    let rec from = at =>
      if at > last {
        None
      } else {
        switch known.runs->Map.get(
          name->String.slice(~start=at, ~end=at + common)->String.toLowerCase,
        ) {
        | Some(target) => Some(target)
        | None => from(at + 1)
        }
      }
    from(0)
  }

  let variableKey = (file, name) => `${file}\u0000${name}`
  let lineKey = ({file, name, line}) =>
    `${file}\u0000${name->Option.getOr("")}\u0000${line->Option.getOr(0)->Int.toString}`

  // The name of a variable, when it may be shown.
  let shownName = (name, ~known) => name->Option.filter(name => name->inCommon(~known) == None)

  // What tells the values of a target in one env file: the sources that are one line,
  // in one, with whether the file on disk has it and whether the staged version has.
  let told = (sources, ~known) => {
    let lines = Map.make()
    sources->Array.forEach(source =>
      switch lines->Map.get(source->lineKey) {
      | None => lines->Map.set(source->lineKey, (source, !source.staged, source.staged))
      | Some((first, disk, staged)) =>
        lines->Map.set(source->lineKey, (first, disk || !source.staged, staged || source.staged))
      }
    )
    lines
    ->Map.values
    ->Iterator.toArray
    ->Array.map(((source, disk, staged)) => {
      let name = source.name->shownName(~known)
      let notes = [
        // Another line of the file sets the same variable.
        switch (name, source.line) {
        | (Some(name), Some(line))
          if known.lines
          ->Map.get(variableKey(source.file, name))
          ->Option.mapOr(0, lines => lines->Set.size) > 1 =>
          Some(`line ${line->Int.toString}`)
        | _ => None
        },
        // Another value is the value of the same line: that of the other version of a
        // file that has two.
        known.tracked->Set.has(source.file) &&
        known.shared->Map.get(source->lineKey)->Option.getOr(0) > 1 &&
        !(disk && staged)
          ? Some(staged ? "the staged file" : "the file on disk")
          : None,
      ]->Array.keepSome
      `${switch (name, source.line) {
        | (Some(name), _) => name
        | (None, Some(line)) => `line ${line->Int.toString}`
        | (None, None) => "a variable that is not named"
        }}${notes == [] ? "" : ` (${notes->Array.join(", ")})`}`
    })
    ->unique
  }

  // How a value is named: by the variables that have it, env file by env file.
  let named = ({sources}, ~known) =>
    `the value of ${sources
      ->Array.map(({file}) => file)
      ->unique
      ->Array.map(file =>
        `${sources
          ->Array.filter(source => source.file == file)
          ->told(~known)
          ->Array.join(", ")} in ${file->plain}`
      )
      ->Array.join(", of ")}`

  let commitOf = (commit, ~known) =>
    if commit == "" {
      "a commit git did not name"
    } else if commit->inCommon(~known) != None {
      "a commit whose name is not shown"
    } else {
      // git's short name, or without it the start of the name git wrote.
      `commit ${known.short
        ->Map.get(commit)
        ->Option.getOr(commit->String.slice(~start=0, ~end=12))
        ->plain}`
    }

  let fromOf = (from: CheckSecrets_Places.from, ~known) =>
    switch from {
    | Disk => ""
    | Staged => "staged: "
    | Commit(commit) => `${commit->commitOf(~known)}: `
    }

  // A tracked file by its name, when the name may be shown.
  let fileOf = (path, ~known) =>
    switch path {
    | Some(path) =>
      switch path->inCommon(~known)->Option.flatMap(target => known.targets->Array.get(target)) {
      | Some(target) if !(known.committed->Set.has(path)) =>
        `a file whose name is not shown: it is not committed already, and has ${common->Int.toString} characters or more in common with ${target->named(
            ~known,
          )}`
      | _ => path->plain
      }
    | None => "a file git did not name"
    }

  let numberOf = (spot: CheckSecrets_Places.spot) =>
    switch spot {
    | Line(line) | Kept(line) | Removed(line) => Some(line)
    | Above(_) | Name | Message | Notes | Head | Other => None
    }

  let sameKind = (one: CheckSecrets_Places.spot, other: CheckSecrets_Places.spot) =>
    switch (one, other) {
    | (Line(_), Line(_)) | (Kept(_), Kept(_)) | (Removed(_), Removed(_)) => true
    | _ => false
    }

  let rowsOf = places =>
    places->Array.reduce([], (rows, place: CheckSecrets_Places.place) =>
      switch (rows->Array.at(-1), place.spot->numberOf) {
      | (Some({place: last, numbers}), Some(number))
        if last.from == place.from && last.path == place.path && sameKind(last.spot, place.spot) =>
        numbers->Array.push(number)
        rows
      | (Some({place: {from, spot: Name}} as row), None)
        if place.spot == Name && from == place.from =>
        row.names = row.names + 1
        rows
      | (_, number) =>
        rows->Array.concat([
          {place, numbers: number->Option.mapOr([], number => [number]), names: 1},
        ])
      }
    )

  let numbered = numbers =>
    `${numbers->Array.length == 1 ? "line" : "lines"} ${numbers
      ->Array.map(number => number->Int.toString)
      ->Array.join(", ")}`

  let rowLine = ({place: {from, path, spot}, numbers, names}, ~known) => {
    let file = () => path->fileOf(~known)
    let one = numbers->Array.length == 1
    `    ${from->fromOf(~known)}${switch spot {
      | Line(_) => `${file()}, ${numbers->numbered}`
      | Kept(_) =>
        `${file()}, ${numbers->numbered}, not changed: git shows ${one
            ? "it"
            : "them"} beside a change`
      | Removed(_) =>
        `${file()}, ${numbers->numbered} of the version before: the change takes ${one
            ? "it"
            : "them"} out`
      | Above(line) =>
        `${file()}, a line above line ${line->Int.toString}, not changed: git shows it as the heading of a change`
      | Name =>
        names == 1
          ? "the name of a file, which is not shown"
          : `the names of ${names->Int.toString} files, which are not shown`
      | Message => "its message"
      | Notes => "its notes"
      | Head => "the lines above its message (the author, the date)"
      | Other => "outside the lines of a file, in what git writes of the changes"
      }}`
  }

  // The lines that count what is not listed.
  let counted = ({places, more, others}: CheckSecrets_Places.found, ~known) => {
    let commit = switch places->Array.get(0) {
    | Some({from: Commit(commit)}) => Some(commit)
    | _ => None
    }
    [
      switch (more, commit) {
      | (0, _) => None
      | (more, Some(commit)) =>
        Some(`    and ${more->Int.toString} more in ${commit->commitOf(~known)}`)
      | (more, None) => Some(`    and ${more->Int.toString} more`)
      },
      others == 0
        ? None
        : Some(
            `    and ${others->Int.toString} other commit${others == 1 ? "" : "s"} of the range`,
          ),
    ]->Array.keepSome
  }

  // What is known of these targets before git is asked anything.
  let knownOf = (targets): known => {
    let lines = Map.make()
    let shared = Map.make()
    targets->Array.forEach(({sources}) => {
      sources->Array.forEach(({file, name, line}) =>
        name->Option.forEach(
          name => {
            let key = variableKey(file, name)
            let known = switch lines->Map.get(key) {
            | Some(known) => known
            | None =>
              let known = Set.make()
              lines->Map.set(key, known)
              known
            }
            known->Set.add(line->Option.getOr(0))
          },
        )
      )
      sources
      ->Array.map(lineKey)
      ->unique
      ->Array.forEach(key => shared->Map.set(key, shared->Map.get(key)->Option.getOr(0) + 1))
    })
    let runs = Map.make()
    let tracked = Set.make()
    targets->Array.forEachWithIndex(({sources, values}, index) => {
      sources->Array.forEach(({file, staged}) =>
        if staged {
          tracked->Set.add(file)
        }
      )
      values->Array.forEach(value =>
        for at in 0 to value->String.length - common {
          let run = value->String.slice(~start=at, ~end=at + common)->String.toLowerCase
          if !(runs->Map.has(run)) {
            runs->Map.set(run, index)
          }
        }
      )
    })
    {
      targets,
      runs,
      tracked,
      values: targets->Array.flatMap(({values}) => values),
      lines,
      shared,
      committed: Set.make(),
      short: Map.make(),
    }
  }

  let notFound = "    where it is could not be told: the second look, which names the places, did not find it"
)

// The lines of these targets and of what was found of each, in the order of the targets.
// `first`: the values the search found, all of them when it is not given; a value it
// found is told, with its places or with a line that says that they could not be told,
// and no other is. `committed`: the paths git said are committed already. `short`: the
// short name of each commit.
let linesOf = (
  targets,
  found: array<CheckSecrets_Places.found>,
  ~first=?,
  ~committed=[],
  ~short=[],
) => {
  let known = {
    ...targets->knownOf,
    committed: committed->Set.fromArray,
    short: short->Map.fromArray,
  }
  let first = first->Option.getOr(known.values)->Set.fromArray
  // Two values that nothing tells apart are told as two all the same: by their number.
  let names = targets->Array.map(target => target->named(~known))
  let alike = name => names->Array.filter(other => other == name)->Array.length
  let numberOf = index =>
    names
    ->Array.slice(~start=0, ~end=index + 1)
    ->Array.filter(other => Some(other) == names->Array.get(index))
    ->Array.length
  targets->Array.flatMapWithIndex((target, index) =>
    if !(target.values->Array.some(value => first->Set.has(value))) {
      []
    } else {
      let name = target->named(~known)
      [
        alike(name) == 1
          ? `  ${name}:`
          : `  ${name} (value ${numberOf(index)->Int.toString} of ${alike(name)->Int.toString}):`,
      ]->Array.concat(
        switch found->Array.get(index) {
        | Some({places: []}) | None => [notFound]
        | Some({places} as found) =>
          places
          ->rowsOf
          ->Array.map(row => row->rowLine(~known))
          ->Array.concat(found->counted(~known))
        },
      )
    }
  )
}

%%private(
  // The paths among these that git says are committed already, outside what the mode
  // looks at: a file of exactly that name is in the last commit, or in a commit the range
  // begins after. Such a commit is no part of what the range is about to publish, so one
  // of them that has the name is enough: a branch that took in its base branch begins
  // after two commits, where they parted and the base branch's last, and a file the base
  // branch got since is in the second only. None of the paths when there is no such
  // commit, and when git does not answer.
  let committedAmong = (paths, ~mode: CheckSecrets_Arguments.t, ~root, ~environment) => {
    let paths = paths->Array.filter(path => !(path->String.includes("\n")))
    let commits = switch mode {
    | Staged | Tree => Ok(["HEAD"])
    | Commits(range) => CheckSecrets_Modes.boundaries(root, range, ~environment)
    }
    switch (paths, commits) {
    | ([], _) | (_, Ok([])) | (_, Error(_)) => []
    | (paths, Ok(commits)) =>
      switch CheckSecrets_Git.files(
        root,
        paths->Array.flatMap(path => commits->Array.map(commit => `${commit}:${path}`)),
        ~environment,
      ) {
      | Error(_) => []
      | Ok(files) =>
        let each = commits->Array.length
        paths->Array.filterWithIndex((_, index) =>
          files
          ->Array.slice(~start=index * each, ~end=(index + 1) * each)
          ->Array.some(file => file)
        )
      }
    }
  }

  // The short names of these commits: none when git does not give them.
  let shortOf = (commits, ~root, ~environment) =>
    switch CheckSecrets_Modes.shortNames(root, commits, ~environment) {
    | Ok(names) => commits->Array.mapWithIndex((commit, index) => (commit, names->Array.get(index)))
    | Error(_) => []
    }->Array.filterMap(((commit, name)) => name->Option.map(name => (commit, name)))

  let failed = "  which value, and where, could not be told: the second look failed"

  // The lines, of a second look at what the mode names.
  let tell = async (files, ~mode, ~root, ~environment, ~first) => {
    let targets = files->targetsOf
    let known = targets->knownOf
    let places = CheckSecrets_Places.make(targets->Array.map(({values}) => values), ~most)
    let looked = try {
      await places->CheckSecrets_Places.look(mode, ~root, ~environment)
    } catch {
    | _ => Error("")
    }
    let found = places->CheckSecrets_Places.found
    let kept = found->Array.flatMap(({places}) => places)
    let lines = targets->linesOf(
      found,
      ~first,
      ~committed=kept
      ->Array.filterMap(({path}) => path)
      ->unique
      ->Array.filter(path => path->inCommon(~known) != None)
      ->committedAmong(~mode, ~root, ~environment),
      ~short=kept
      ->Array.filterMap(({from}) =>
        switch from {
        | Commit(commit) if commit != "" => Some(commit)
        | _ => None
        }
      )
      ->unique
      ->shortOf(~root, ~environment),
    )
    switch (lines, looked) {
    | ([], _) => [failed]
    | (lines, Ok()) => lines
    // Of what stopped the second look nothing is said in git's words.
    | (lines, Error(_)) =>
      lines->Array.concat([
        "  not every place may be named: the second look did not get to its end",
      ])
    }
  }
)

// The lines below the first line of a "yes": for the env files that were read, each given
// by its name and its values to look for with what tells them, what the mode looked at,
// and the values the search found. Never an exception, and never an Error: the answer is
// given, and whatever goes wrong here is one line that says so.
let told = async (files, ~mode, ~root, ~environment, ~first) =>
  try {
    await files->tell(~mode, ~root, ~environment, ~first)
  } catch {
  | _ => [failed]
  }
