// The values of an env file's text: what check-secrets looks for of it.
//
// The files are read with Node's parser of env files (util.parseEnv): comments, `export`,
// quotes, spaces around `=` and CRLF line ends are understood.
//
// A repository often loads the same files with the shell as well (a script that sources
// them), and the shell does not read every line as the parser does: an unquoted `#` inside
// a value (NAME=abc#def) is a part of the value for the shell and the start of a comment
// for the parser. So two things are looked for of each line that sets a variable: the
// value as the parser reads it, and the value as the shell cuts it out of the text after
// `=`:
//   - a value that starts with a quote: what is between that quote and the next one like it;
//   - any other: the text up to a `#` that starts it or follows a space, which is where
//     the shell's comment begins (NAME=abc#def # a comment gives abc#def), trimmed.
// A comment is so never looked for, nor a short value together with its comment. What the
// shell makes of a value by changing it (an expansion with `$`, a backslash outside single
// quotes, quotes inside the value or after its start) is neither of the two, and is not
// looked for. Nor is an unquoted value cut where the shell ends the command: of
// `NAME=value; OTHER=1` the shell's value is `value`, and what is looked for is the text
// up to the end of the line.

// A value shorter than this is not looked for: it is no secret, and it is everywhere.
let shortest = 8

// How a "yes" tells a person which value it means, without the value: by the name of the
// variable that has it, or by the number of its line in the env file. Never by a text of
// the line.
//
// A name is what stands before the `=` of a line. It is told only when nothing of the
// file can be a piece of a value that is taken for a name. A value of several lines has
// such pieces: a line of it that looks like one that sets a variable (PieceOfKey=more).
// And where a value ends is not read the same by all that read an env file: Node's
// parser, the shells that source it, the dotenv packages. One ends a value at the end of
// its line where another reads on: from a quote that is not closed, a backslash, a `${`,
// a `#` that is no comment to it, and from more than can be listed.
//
// So the rule lists nothing that makes a reader go on. It says what a line may be made
// of, and takes every other line for one that some reader may read past (`whole` below):
//   - nothing at all, or a comment: `#` as the first character of the line, printable
//     ASCII after it, and no backslash at its end;
//   - a name of letters, digits and `_`, a `=`, and a value that is
//       - empty; or
//       - without quotes, and made of letters, digits and `_ . - / : @ + = , % ~`
//         only, the `~` not as its first character; or
//       - in single or in double quotes, and made of the same and of spaces only;
//     then nothing, or such a comment after a space; after a value that is not empty,
//     spaces may end the line (no tab: a Node of some time ago, 22.12, reads a tab there
//     as a part of the value), and after an empty one they may not: Node's parser reads
//     on from `KEY=` and a space, and takes the next line for the value. The name is
//     the first thing in its line, or `export` and one space are, before a name with a
//     value that is not empty: after `export` and a tab, and before a name without a
//     value, Node's parser takes `export` for a part of the name. Nothing stands between
//     the name, the `=` and the value: with a space there, a shell takes the name for a
//     command, and a name like `while` for the beginning of one that goes on.
// Nothing stands before a comment or a name, no space and no tab: Node's parser does not
// always pass over what a line is indented by, and after a comment or a quoted value it
// takes an indented comment for a name, and what follows it for its value. A comment
// does not end with a backslash, because make carries such a comment on into the next
// line.
// Why these characters and no other: each of them is one that the values of env files
// are full of (names, numbers, paths, addresses, hosts with a port, what base64 and a
// percent sign encode), and none of them is read by a shell, by Node's parser or by a
// dotenv pattern as anything but itself, in a word or in quotes: none opens or closes
// anything, none escapes, none joins a line to the next. What is left out is whatever
// does, to some reader, or could: every quote inside a value, the backslash, `$`, the
// backtick, `#` in a value, `;` `|` `&`, every bracket, `<` `>`, `*` `?` `!` `^`, a `~`
// a word begins with, a space outside quotes, and every character that is not printable
// ASCII, a tab in a value, a lone carriage return and a byte order mark among them.
//
// When every line of the file is such a line, the names of its variables are told. When
// one line is not, no name of that file is told, of the lines before it either: a line
// that is no line of its own says that the lines around it may be pieces of a value. The
// values of such a file are told by the numbers of their lines. That is the price: a file
// with one value that has a `$` or a `?` in it has all its values told by their lines.
//
// The rule is tried on real readers, not on a description of them: the suite asks the
// shells of the machine (bash, dash and zsh, to read and not to run), Node's parser and
// the pattern of the dotenv package whether any of them reads past a line the rule takes
// for whole, of such lines one by one and of two and three of them one after the other
// (CheckSecrets_Values_vitest).
//
// What this cannot see: a value of several lines every line of which is by itself such a
// line. That is, to every reader, a file of that many variables.
type named = {
  // The name of the variable, where the names of the file are told.
  name: option<string>,
  // The number of the line that sets it, counted from 1. None for a value of the
  // parser's whose line was not found.
  line: option<int>,
  value: string,
}

%%private(
  let lineEnd = /\r?\n/
  let assignment = /^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)$/
  let quoted = /^(["'`])(.*?)\1/
  let comment = /(^|\s)#/
  let exported = /^export\s+/

  // A line that is nothing, or a comment: from its first character on, and not ending
  // with a backslash.
  let nothing = /^(?:#(?:[\x20-\x7e\t]*[\x20-\x5b\x5d-\x7e\t])?)?$/

  // A line that sets a variable and is a whole line of its own to whatever reads it:
  // the rule above, and nothing else.
  let whole = /^(?:(?:export )?([A-Za-z_][A-Za-z0-9_]*)=(?:[A-Za-z0-9_.\-\/:@+=,%][A-Za-z0-9_.\-\/:@+=,%~]*|'[A-Za-z0-9_.\-\/:@+=,%~ ]*'|"[A-Za-z0-9_.\-\/:@+=,%~ ]*")(?: +#(?:[\x20-\x7e\t]*[\x20-\x5b\x5d-\x7e\t])?| *)|([A-Za-z_][A-Za-z0-9_]*)=(?: +#(?:[\x20-\x7e\t]*[\x20-\x5b\x5d-\x7e\t])?)?)$/

  // What the parser does not count as a part of a name: it takes every carriage return
  // out of the text before it reads it, and what stands before a name it leaves.
  let notOfAName = /[\r\uFEFF]/g

  // What a pattern caught in its group of this number, counted from 0.
  let caught = (result, group) =>
    result->RegExp.Result.matches->Array.get(group)->Option.flatMap(text => text)->Option.getOr("")

  // The lines of a text.
  let linesOf = text => text->String.splitByRegExp(lineEnd)->Array.keepSome

  // Of a line that sets a variable: the name before the `=`, and the value as the shell
  // cuts it out of the text after it. A quoted value: what is between the first quote and
  // the next one like it. Any other: the text up to a `#` that starts it or follows a
  // space, where the shell's comment begins, so that a `#` inside the value stays and the
  // comment after it goes. A comment line sets nothing.
  let rawOf = line =>
    assignment
    ->RegExp.exec(line)
    ->Option.map(result => {
      let raw = result->caught(1)->String.trim
      (
        result->caught(0),
        switch quoted->RegExp.exec(raw) {
        | Some(result) => result->caught(1)
        | None =>
          switch raw->String.searchOpt(comment) {
          | Some(start) => raw->String.slice(~start=0, ~end=start)
          | None => raw
          }->String.trim
        },
      )
    })

  // A name as the parser and a line are compared by it.
  let nameKey = name => name->String.replaceRegExp(notOfAName, "")->String.trim

  // What the parser takes for the name of a line, and the text after its `=`: the text
  // before the first `=`, without the spaces around it and an `export` before it. None
  // of a comment line and of a line without a `=`.
  let parsedOf = line => {
    let line = line->String.replaceRegExp(notOfAName, "")->String.trimStart
    switch line->String.indexOf("=") {
    | -1 => None
    | _ if line->String.startsWith("#") => None
    | at =>
      Some((
        line
        ->String.slice(~start=0, ~end=at)
        ->String.trim
        ->String.replaceRegExp(exported, "")
        ->String.trim,
        line->String.slice(~start=at + 1),
      ))
    }
  }

  let special = /["'`\\#]/

  // Whether the text after the `=` of a line can be where this value of the parser's
  // begins: what stands there before the first quote, backslash or `#`, after a quote
  // the value may begin with, is how the value begins, or the value how that begins. A
  // line inside a value of several lines sets, to the parser, nothing: where it has the
  // name of a variable, its text is not how the value of that variable begins.
  let begins = (rest, value) => {
    // Without the spaces around it and a quote it begins with.
    let bare = text => {
      let text = text->String.trim
      switch text->String.slice(~start=0, ~end=1) {
      | "\"" | "'" | "`" => text->String.slice(~start=1)
      | _ => text
      }
    }
    let rest = rest->bare
    let head = switch rest->String.searchOpt(special) {
    | Some(at) => rest->String.slice(~start=0, ~end=at)
    | None => rest
    }->String.trim
    let value = value->bare
    value->String.startsWith(head) || head->String.startsWith(value)
  }
)

// The value of every line of a file's text that sets a variable, as the shell cuts it.
let rawValues = text =>
  text->linesOf->Array.filterMap(line => line->rawOf->Option.map(((_, value)) => value))

// Whether the names of the variables of this text are told: every line of it is a whole
// line of its own to whatever reads it.
let namesTold = text =>
  text->linesOf->Array.every(line => nothing->RegExp.test(line) || whole->RegExp.test(line))

// What is looked for of an env file's text, each with what tells it: each value as Node's
// parser reads it, then each as the shell cuts it out, which differs for an unquoted `#`
// inside a value.
let namedOf = text => {
  let parsed = text->NodeJsGaps.Util.parseEnv
  let lines = text->linesOf
  let told = text->namesTold
  // The lines that set each name, to the parser's way of taking a name, with the text
  // after their `=`; and the names of the lines that set a variable, which are those
  // that are told.
  let setBy = Map.make()
  let names = Set.make()
  lines->Array.forEachWithIndex((line, index) => {
    line
    ->parsedOf
    ->Option.forEach(((name, rest)) =>
      switch setBy->Map.get(name) {
      | Some(known) => known->Array.push((index + 1, rest))
      | None => setBy->Map.set(name, [(index + 1, rest)])
      }
    )
    // The name of a line with a value, or that of a line with none.
    whole
    ->RegExp.exec(line)
    ->Option.forEach(result =>
      names->Set.add(result->caught(0) == "" ? result->caught(1) : result->caught(0))
    )
  })
  // The line of a value of the parser's: the last line that sets its name and has, after
  // its `=`, how the value begins. The parser takes the last of the lines that set a
  // name; a line with that name inside a value of several lines is none of them.
  let lineOf = (name, value) =>
    setBy
    ->Map.get(name->nameKey)
    ->Option.flatMap(lines => lines->Array.findLast(((_, rest)) => rest->begins(value)))
    ->Option.map(((line, _)) => line)
  parsed
  ->Dict.toArray
  ->Array.map(((name, value)) => {
    name: told && names->Set.has(name) ? Some(name) : None,
    line: lineOf(name, value),
    value,
  })
  ->Array.concat(
    lines
    ->Array.mapWithIndex((line, index) =>
      line
      ->rawOf
      ->Option.map(((name, value)) => {
        name: told && names->Set.has(name) ? Some(name) : None,
        line: Some(index + 1),
        value,
      })
    )
    ->Array.keepSome,
  )
}

// The same without what tells them: the values alone.
let valuesOf = text => text->namedOf->Array.map(({value}) => value)

// The values worth looking for: each once, trimmed, and none that is too short.
let lookedFor = values =>
  values
  ->Array.map(value => value->String.trim)
  ->Array.filter(value => value->String.length >= shortest)
  ->Set.fromArray
  ->Set.toArray
