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
//   - A value the parser read is told by the name the parser gives it, when that is a
//     plain name: letters, digits, `_`, `.` and `-`. Whatever else the parser takes for a
//     name (words, quotes, a colon before the `=`) is not shown: the number of the line
//     that sets it is.
//   - A value the shell's cut gave is told by the name before the `=` of its line, when
//     the parser knows a variable of that name. Where it knows none, the line is one of a
//     value of several lines that happens to look like one that sets a variable: what
//     stands before its `=` is a piece of that value, and the number of the line is told
//     in its place.
type name =
  | Variable(string)
  // Counted from 1.
  | Line(int)
  // No plain name, and no line that could be found for it.
  | Unnamed

// A value of an env file's text, and what tells it.
type named = {name: name, value: string}

%%private(
  let lineEnd = /\r?\n/
  let assignment = /^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)$/
  let quoted = /^(["'`])(.*?)\1/
  let comment = /(^|\s)#/
  let plainName = /^[A-Za-z_][A-Za-z0-9_.-]*$/
  let exported = /^export\s+/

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

  // What tells a value the parser read under this name: the name when it is a plain one,
  // or else the number of the last line that sets it, as the parser takes the last.
  let toldBy = (name, ~lines) =>
    if plainName->RegExp.test(name) {
      Variable(name)
    } else {
      switch lines->Array.findLastIndex(line => line->parsedNameOf == Some(name)) {
      | -1 => Unnamed
      | index => Line(index + 1)
      }
    }
)

// The value of every line of a file's text that sets a variable, as the shell cuts it.
let rawValues = text =>
  text->linesOf->Array.filterMap(line => line->rawOf->Option.map(((_, value)) => value))

// What is looked for of an env file's text, each with what tells it: each value as Node's
// parser reads it, then each as the shell cuts it out, which differs for an unquoted `#`
// inside a value.
let namedOf = text => {
  let parsed = text->NodeJsGaps.Util.parseEnv
  let lines = text->linesOf
  parsed
  ->Dict.toArray
  ->Array.map(((name, value)) => {name: name->toldBy(~lines), value})
  ->Array.concat(
    lines
    ->Array.mapWithIndex((line, index) =>
      line
      ->rawOf
      ->Option.map(((name, value)) => {
        name: parsed->Dict.has(name) ? Variable(name) : Line(index + 1),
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
