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

%%private(
  let lineEnd = /\r?\n/
  let assignment = /^\s*(?:export\s+)?[A-Za-z_][A-Za-z0-9_]*\s*=(.*)$/
  let quoted = /^(["'`])(.*?)\1/
  let comment = /(^|\s)#/

  // What a pattern caught in its group of this number, counted from 0.
  let caught = (result, group) =>
    result->RegExp.Result.matches->Array.get(group)->Option.flatMap(text => text)->Option.getOr("")

  // The value of a line that sets a variable, as the shell cuts it out of the text after
  // `=`. A quoted value: what is between the first quote and the next one like it. Any
  // other: the text up to a `#` that starts it or follows a space, where the shell's comment
  // begins, so that a `#` inside the value stays and the comment after it goes. A comment
  // line sets nothing.
  let rawValue = line =>
    assignment
    ->RegExp.exec(line)
    ->Option.map(result => {
      let raw = result->caught(0)->String.trim
      switch quoted->RegExp.exec(raw) {
      | Some(result) => result->caught(1)
      | None =>
        switch raw->String.searchOpt(comment) {
        | Some(start) => raw->String.slice(~start=0, ~end=start)
        | None => raw
        }->String.trim
      }
    })
)

// The same of every line of a file's text.
let rawValues = text =>
  text->String.splitByRegExp(lineEnd)->Array.keepSome->Array.filterMap(rawValue)

// What is looked for of an env file's text: each value as Node's parser reads it, and as
// the shell cuts it out, which differs for an unquoted `#` inside a value.
let valuesOf = text =>
  text->NodeJsGaps.Util.parseEnv->Dict.valuesToArray->Array.concat(text->rawValues)

// The values worth looking for: each once, trimmed, and none that is too short.
let lookedFor = values =>
  values
  ->Array.map(value => value->String.trim)
  ->Array.filter(value => value->String.length >= shortest)
  ->Set.fromArray
  ->Set.toArray
