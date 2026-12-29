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
// Where a value ends is not read the same by all: the parser ends a value that has no
// closing quote at the end of its line, and a shell reads on; a shell ends a quoted
// value at a quote the parser reads through; a pasted key has lines that set nothing.
// So the rule does not follow one reading. It asks of every line of the file whether
// every reading takes it for a whole line of its own:
//   - an empty line, or a comment;
//   - a line that sets a variable whose value ends on that line by the parser's reading,
//     by a shell's, and by one that knows nothing of quotes (`plain` below): a name of
//     letters, digits and `_`, and a value without quotes, in single quotes, or in double
//     quotes with nothing in it that a shell reads on from.
// When every line of the file is one of these, the names of its variables are told. When
// one line is not, no name of that file is told, of the lines before it either: a line
// that is no line of its own says that the lines around it may be pieces of a value. The
// values of such a file are told by the numbers of their lines.
//
// What this cannot see: a value of several lines every line of which is by itself a line
// that sets a variable. Such a file is, to every reading, a file of that many variables.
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
  let nothing = /^\s*(?:#.*)?$/

  // A line that sets a variable and is a whole line of its own to every reading: after
  // the name and the `=`,
  //   - no value, or a comment;
  //   - a value without quotes: no space, quote, backslash, backtick, bracket or `<` in
  //     it, and no `|` or `&` at its end, from all of which a shell reads on; then a
  //     comment or nothing;
  //   - a value in single quotes, which nothing ends but the next single quote;
  //   - a value in double quotes without a backtick or `$(` in it, and with no backslash
  //     before a quote: a shell reads on from each of them;
  // and after a quoted value nothing but a comment, which has no quote or backslash.
  let plain = /^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(?:(?:#.*|[^\s"'`\\()<#][^\s"'`\\()<]*(?<![|&])(?:\s+#.*)?)?|'[^']*'\s*(?:#[^"'`\\]*)?|"(?:[^"\\`$]|\\[^"]|\$(?!\())*"\s*(?:#[^"'`\\]*)?)\s*$/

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

  // What the parser takes for the name of a line: the text before the first `=`, without
  // the spaces around it and an `export` before it. None of a comment line and of a line
  // without a `=`.
  let parsedNameOf = line => {
    let line = line->String.trimStart
    switch line->String.indexOf("=") {
    | -1 => None
    | _ if line->String.startsWith("#") => None
    | at =>
      line
      ->String.slice(~start=0, ~end=at)
      ->String.trim
      ->String.replaceRegExp(exported, "")
      ->String.trim
      ->Some
    }
  }
)

// The value of every line of a file's text that sets a variable, as the shell cuts it.
let rawValues = text =>
  text->linesOf->Array.filterMap(line => line->rawOf->Option.map(((_, value)) => value))

// Whether the names of the variables of this text are told: every line of it is a whole
// line of its own to every reading.
let namesTold = text =>
  text->linesOf->Array.every(line => nothing->RegExp.test(line) || plain->RegExp.test(line))

// What is looked for of an env file's text, each with what tells it: each value as Node's
// parser reads it, then each as the shell cuts it out, which differs for an unquoted `#`
// inside a value.
let namedOf = text => {
  let parsed = text->NodeJsGaps.Util.parseEnv
  let lines = text->linesOf
  let told = text->namesTold
  // The number of the last line that sets each name, as the parser takes the last; and
  // the names of the lines that set a variable, which are those that are told.
  let lineOf = Map.make()
  let names = Set.make()
  lines->Array.forEachWithIndex((line, index) => {
    line->parsedNameOf->Option.forEach(name => lineOf->Map.set(name, index + 1))
    plain->RegExp.exec(line)->Option.forEach(result => names->Set.add(result->caught(0)))
  })
  parsed
  ->Dict.toArray
  ->Array.map(((name, value)) => {
    name: told && names->Set.has(name) ? Some(name) : None,
    line: lineOf->Map.get(name),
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
