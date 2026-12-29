// What a "yes" says below its first line: which value it means, and where it is.
//
// The first line and the status are the answer, and are as they were: these lines come
// after them, on the standard output, and whatever reads the first line can leave them
// unread. A "no", "nothing was looked for" and "could not look" have none.
//
// Of each value that was found:
//   - one line that names it, by the env files that have it and the variable it is the
//     value of in each: "the value of API_KEY in .env.local". A value that several
//     variables or files have is named once, with all of them. How a value is named
//     where it has no plain name is the rule of CheckSecrets_Values;
//   - then its places, a line each: the tracked file and its lines; of the staged
//     changes the file and the lines of the staged version; of a range of commits the
//     first commit that has it, the oldest, with the places in it, and how many other
//     commits of the range have it. A commit has a value when the value is in what git
//     shows of the commit, which is what the check looks at: its message and the lines
//     above it, the lines it adds, the lines it takes out, and the unchanged lines git
//     shows beside a change;
//   - at most `most` places, the first ones, in the order they were read: the tracked
//     files by their names, then the staged changes; then a line that counts the others.
//
// Never a value of its own accord: not whole, not a part of it, not its length, not the
// line of an env file or of a tracked file that holds it. What is shown beside the words
// of the report are names: of env files, as the first line has them; of variables; of
// tracked files; of commits. Which of them are shown when a value that is looked for,
// whichever value, is in the name:
//   - The name of a file that is committed already is shown as it is. It is in the
//     repository for all who have the repository to see, and showing it publishes
//     nothing: a setting that is no secret (a folder, a host, the name of a database) is
//     in the names of the very files a person has to look at. The report never says
//     which part of a name is a value.
//   - Not shown is the name of a file where the value that is reported is in the name
//     itself: "the name of a file, which is not shown".
//   - Not shown is the name of a file that is not committed yet (`added` of a place:
//     new in the staged changes or in a commit of the range, or tracked and not in the
//     last commit) when a value is in it: that name is on its way out with what is looked
//     at, and a value in it is not published yet. The report says which variable has the
//     value that is in it.
//   - Not shown is the name of a variable with a value in it, a variable whose name
//     another variable has as its value: it comes from an env file, of which nothing is
//     public. Nor the short name of a commit with a value in it: the commits of a range
//     are what is about to be pushed.
// A name is shown without the characters that could end a line.
//
// The report is made after the answer, and decides nothing (CheckSecrets_Places). When
// it cannot be made, it says so in one line, and the answer stands.

// How many places of a value are listed. The others are counted in a last line.
let most = 10

// An env file as these lines name it, and what tells a value in it.
type source = {file: string, name: CheckSecrets_Values.name}

// What is told as one: the values that the same variables of the same files have, which
// are one value, or one that the parser and the shell read in two ways.
type target = {sources: array<source>, values: array<string>}

%%private(
  // The order of the values of one env file: by the names of their variables, then those
  // that are told by a line, by its number.
  let byName = (one: CheckSecrets_Values.named, other: CheckSecrets_Values.named) =>
    switch (one.name, other.name) {
    | (Variable(one), Variable(other)) => String.compare(one, other)
    | (Line(one), Line(other)) => Int.compare(one, other)
    | (Variable(_), _) | (Line(_), Unnamed) => Ordering.less
    | (_, Variable(_)) | (Unnamed, Line(_)) => Ordering.greater
    | (Unnamed, Unnamed) => Ordering.equal
    }
)

// The targets of the env files that were read, each given by the name these lines have
// for it and by its values to look for. Their order is that of the report: the env files
// as the first line names them, and the values of each by the names of their variables.
let targetsOf = files => {
  let sources = Map.make()
  files->Array.forEach(((file, named)) =>
    named
    ->Array.toSorted(byName)
    ->Array.forEach(({name, value}: CheckSecrets_Values.named) =>
      // The one rule of what is looked for: trimmed, and not too short.
      switch [value]->CheckSecrets_Values.lookedFor {
      | [value] =>
        let source = {file, name}
        switch sources->Map.get(value) {
        | None => sources->Map.set(value, [source])
        | Some(known) =>
          if !(known->Array.some(known => known == source)) {
            known->Array.push(source)
          }
        }
      | _ => ()
      }
    )
  )
  let targets = Map.make()
  sources->Map.forEachWithKey((sources, value) => {
    let key = sources->JSON.stringifyAny->Option.getOr("")
    switch targets->Map.get(key) {
    | None => targets->Map.set(key, {sources, values: [value]})
    | Some(target) => target.values->Array.push(value)
    }
  })
  targets->Map.values->Iterator.toArray
}

// The places that are one line of the report: the lines of one file that are of one kind,
// one after the other.
type row = {place: CheckSecrets_Places.place, numbers: array<int>}

%%private(
  let lineBreakers = /[\x00-\x1f\x7f]/g

  // A name as it is shown: not at all when a value that is looked for is in it, and
  // without the characters that could end the line.
  let shown = (name, ~values, ~instead) =>
    values->Array.some(value => name->String.includes(value))
      ? instead
      : name->String.replaceRegExp(lineBreakers, "?")

  // The same of a name that is always shown: an env file, which the first line names.
  let plain = name => name->String.replaceRegExp(lineBreakers, "?")

  let unique = texts => texts->Set.fromArray->Set.toArray

  let variableOf = (name: CheckSecrets_Values.name, ~values) => {
    let unnamed = "a variable whose name is not shown"
    switch name {
    | Variable(name) => name->shown(~values, ~instead=unnamed)
    | Line(line) => `line ${line->Int.toString}`
    | Unnamed => unnamed
    }
  }

  // How a value is named: by the variables that have it, env file by env file.
  let named = ({sources}, ~values) =>
    `the value of ${sources
      ->Array.map(({file}) => file)
      ->unique
      ->Array.map(file =>
        `${sources
          ->Array.filter(source => source.file == file)
          ->Array.map(({name}) => name->variableOf(~values))
          ->unique
          ->Array.join(", ")} in ${file->plain}`
      )
      ->Array.join(", of ")}`

  let commitOf = (commit, ~values) =>
    commit == ""
      ? "a commit git did not name"
      : `commit ${commit}`->shown(~values, ~instead="a commit whose name is not shown")

  let fromOf = (from: CheckSecrets_Places.from, ~values) =>
    switch from {
    | Disk => ""
    | Staged => "staged: "
    | Commit(commit) => `${commit->commitOf(~values)}: `
    }

  // A tracked file by its name. One whose name is not committed yet and has a value in
  // it is told by the variable that has that value; one whose name is committed already
  // is shown, whatever is in it.
  let fileOf = (path, ~added, ~targets, ~values) =>
    switch path {
    | Some(path) if added =>
      switch targets->Array.find(({values}) =>
        values->Array.some(value => path->String.includes(value))
      ) {
      | Some(target) => `a new file whose name is not shown: ${target->named(~values)} is in it`
      | None => path->plain
      }
    | Some(path) => path->plain
    | None => "a file git did not name"
    }

  let numberOf = (spot: CheckSecrets_Places.spot) =>
    switch spot {
    | Line(line) | Kept(line) | Removed(line) => Some(line)
    | Above(_) | Name | Message | Head | Other => None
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
      | (_, number) =>
        rows->Array.concat([{place, numbers: number->Option.mapOr([], number => [number])}])
      }
    )

  let numbered = numbers =>
    `${numbers->Array.length == 1 ? "line" : "lines"} ${numbers
      ->Array.map(number => number->Int.toString)
      ->Array.join(", ")}`

  let rowLine = ({place: {from, path, added, spot}, numbers}, ~targets, ~values) => {
    let file = () => path->fileOf(~added, ~targets, ~values)
    let one = numbers->Array.length == 1
    `    ${from->fromOf(~values)}${switch spot {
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
      | Name => "the name of a file, which is not shown"
      | Message => "its message"
      | Head => "the lines above its message (the author, the date)"
      | Other => "outside the lines of a file, in what git writes of the changes"
      }}`
  }

  // The lines that count what is not listed.
  let counted = ({places, more, others}: CheckSecrets_Places.found, ~values) => {
    let commit = switch places->Array.get(0) {
    | Some({from: Commit(commit)}) => Some(commit)
    | _ => None
    }
    [
      switch (more, commit) {
      | (0, _) => None
      | (more, Some(commit)) =>
        Some(`    and ${more->Int.toString} more in ${commit->commitOf(~values)}`)
      | (more, None) => Some(`    and ${more->Int.toString} more`)
      },
      others == 0
        ? None
        : Some(
            `    and ${others->Int.toString} other commit${others == 1 ? "" : "s"} of the range`,
          ),
    ]->Array.keepSome
  }
)

// The lines of these targets and of what was found of each, in the order of the targets.
// No name is shown that has one of their values in it.
let linesOf = (targets, found: array<CheckSecrets_Places.found>) => {
  let values = targets->Array.flatMap(({values}) => values)
  targets->Array.flatMapWithIndex((target, index) =>
    switch found->Array.get(index) {
    | Some({places: []}) | None => []
    | Some({places} as found) =>
      [`  ${target->named(~values)}:`]
      ->Array.concat(places->rowsOf->Array.map(row => row->rowLine(~targets, ~values)))
      ->Array.concat(found->counted(~values))
    }
  )
}

%%private(
  let failed = "the second look failed"

  // The lines, of a second look at what the mode names. When that look stops before its
  // end, what it took down until then is told, with a line that says so.
  let tell = async (files, ~mode, ~root, ~environment) => {
    let targets = files->targetsOf
    let values = targets->Array.flatMap(({values}) => values)
    let places = CheckSecrets_Places.make(targets->Array.map(({values}) => values), ~most)
    let looked = try {
      await places->CheckSecrets_Places.look(mode, ~root, ~environment)
    } catch {
    | JsExn(error) => Error(`${failed} (${error->NodeJsGaps.Error.code->Option.getOr("no code")})`)
    | _ => Error(failed)
    }
    switch (targets->linesOf(places->CheckSecrets_Places.found), looked) {
    | ([], Ok()) => [
        "  which value, and where, could not be told: a second look, which names the places, did not find it",
      ]
    | ([], Error(reason)) => [
        `  which value, and where, could not be told: ${reason->shown(~values, ~instead=failed)}`,
      ]
    | (lines, Ok()) => lines
    | (lines, Error(reason)) =>
      lines->Array.concat([
        `  not every place may be named: ${reason->shown(~values, ~instead=failed)}`,
      ])
    }
  }
)

// The lines below the first line of a "yes": for the env files that were read, each given
// by its name and its values to look for with what tells them, and what the mode looked
// at. Never an exception, and never an Error: the answer is given, and whatever goes
// wrong here is one line that says so.
let told = async (files, ~mode, ~root, ~environment) =>
  try {
    await files->tell(~mode, ~root, ~environment)
  } catch {
  | _ => [`  which value, and where, could not be told: ${failed}`]
  }
