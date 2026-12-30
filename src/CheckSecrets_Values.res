// The values of an env file: what check-secrets looks for of it.
//
// A file is read as UTF-8 text, and only as that: of a file in another encoding the
// values cannot be told as they are in bytes, and the check says that it could not look
// (`textOf`).
//
// A repository reads its env files with Node's parser of env files (util.parseEnv), and
// often with the shell as well (a script that sources them). The two do not read every
// line alike, so a text is read three times, and all that the three give is looked for:
//
//   - by the parser (`parsedValues`): comments, `export`, quotes, spaces around `=`, CRLF
//     line ends, a quoted value of several lines and `\n` inside double quotes are
//     understood. The parser gives the last value of a variable that is set twice; the
//     ones before it are read too.
//   - line by line (`rawValues`): the text after the `=` of a line that sets a variable,
//     which is what is between the quotes of a value that starts with a quote, or else
//     the text up to a `#` that starts it or follows a space. This is the parser's value
//     of most lines, and where a `#` is inside a value (NAME=abc#def) it is the whole of
//     it, which the parser cuts at the `#`.
//   - as a shell reads it (`shellValues`): the value of a variable that a shell which
//     sources the text is left with, in each command of a line (after a `;`, a `&&`, a
//     `||`) and in each word of it (A=one B=two, export A=one B=two), with the quotes and
//     the backslashes read as the shell reads them. It is a reading, and no shell: what
//     it does not follow is said there.
// A comment is so never looked for, nor a short value together with its comment.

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

// A word of a command of the shell: its text as the shell hands it on, the quotes and
// the backslashes taken off; how many of its first characters stood outside quotes; and
// the number of the line it begins in, counted from 1.
type word = {text: string, unquoted: int, line: int}

%%private(
  // A word that sets a variable: a name, outside quotes, and `=`.
  let setting = /^[A-Za-z_][A-Za-z0-9_]*=/

  // What a word sets, when it sets a variable: the name, the line and the value.
  let settingOf = word =>
    setting
    ->RegExp.exec(word.text)
    ->Option.flatMap(result => {
      let length = result->RegExp.Result.fullMatch->String.length
      length <= word.unquoted
        ? Some((
            word.text->String.slice(~start=0, ~end=length - 1),
            word.line,
            word.text->String.slice(~start=length),
          ))
        : None
    })

  // Whether a word is as it was written: no quote and no backslash in it.
  let plain = word => word.unquoted == word.text->String.length

  // The commands that set the variables their words name, and keep them.
  let setters = ["export", "declare", "typeset", "readonly", "local"]

  // The words that stand before a command and are none of it: the command they open is
  // read as any other (`then B=two`, `{ B=two`).
  let openers = ["{", "then", "do", "else"]

  // A word that sends the output of a command somewhere, or takes its input from
  // somewhere (>file, 2>&1, <file): no word of the command. `alone`: the word is the
  // mark only, and the next word says where (> file).
  let redirection = /^(?:[0-9]*[<>]|&>)/
  let alone = /^(?:[0-9]*(?:>>?|<<?<?)|&>>?)[&|]?$/

  // The words of a command that are the command: without the redirections.
  let withoutRedirections = words => {
    let kept = []
    let target = ref(false)
    words->Array.forEach(word =>
      if target.contents {
        target := false
      } else if word.unquoted > 0 && redirection->RegExp.test(word.text) {
        target := word->plain && alone->RegExp.test(word.text)
      } else {
        kept->Array.push(word)
      }
    )
    kept
  }

  // The values a command sets for good, the shell going on with them: a command of
  // nothing but words that set a variable (A=one, A=one B=two), or one of the commands
  // that set variables (export, declare, typeset, readonly, local) with such words, its
  // options passed over. A word that sets a variable before another command (NAME=one
  // two) sets it for that command only, and a shell that sources the line is left with
  // nothing of it.
  let valuesOfCommand = words => {
    let words = words->withoutRedirections
    let words = words->Array.slice(
      ~start=words
      ->Array.findIndexOpt(word => !(word->plain && openers->Array.includes(word.text)))
      ->Option.getOr(words->Array.length),
    )
    let values = words->Array.filterMap(settingOf)
    switch words->Array.get(0) {
    | None => []
    | Some(first) if first->plain && setters->Array.includes(first.text) => values
    | Some(_) => values->Array.length == words->Array.length ? values : []
    }
  }
)

// The values of a text as a shell that sources it reads them: of every command that sets
// a variable for good (`valuesOfCommand`). A command ends at a line end, a `;`, a `&&` or
// a `||`; a word at a space; a `#` at the start of a word begins a comment. Inside single
// quotes every character is itself; inside double quotes a backslash takes the meaning
// off `"`, `\`, `$` and a backtick; outside quotes off any character. A quoted text can go
// over several lines. `$"…"` is read as `"…"`, and in `$'…'` the backslash makes a line
// end, a tab and a carriage return of n, t and r, and takes the meaning off a quote and
// a backslash.
//
// This is no shell. What the shell would put in the place of a `$` or a backtick is not
// known here: they are left as they are (so nothing is read of `: "${NAME:=value}"`). A
// single `&` or `|` ends a command for the shell too, and is not followed: they are in
// values that only the parser reads (an address with `&` in it), whose parts would be
// looked for in files that hold no value. NAME+=more sets nothing here. The lines of a
// here-document are read as commands. A quote that is not closed ends the reading: the
// shell reads no command after it either.
//
// The text is read character by character, in a loop: a line of any length is read.
// What is given of each variable that is set: its name, the number of the line the word
// that sets it begins in, and the value.
let shellSettings = text => {
  let length = text->String.length
  let at = index => text->String.charAt(index)
  let values = []
  // The number of the line a place of the text is in: the places are asked for in their
  // order, so the line ends are counted once.
  let counted = ref(0)
  let line = ref(1)
  let lineAt = index => {
    while counted.contents < index {
      if at(counted.contents) == "\n" {
        line := line.contents + 1
      }
      counted := counted.contents + 1
    }
    line.contents
  }
  // The words of the command being read, and the word being read: None between two
  // words. `asWritten`: no quote and no backslash was met in it so far.
  let words = ref([])
  let word = ref(None)
  let asWritten = ref(true)
  let position = ref(0)
  let add = (piece, ~quoted) => {
    let {text, unquoted, line} = switch word.contents {
    | Some(word) => word
    | None => {text: "", unquoted: 0, line: lineAt(position.contents)}
    }
    word :=
      Some({
        text: text ++ piece,
        unquoted: asWritten.contents && !quoted ? unquoted + piece->String.length : unquoted,
        line,
      })
    asWritten := asWritten.contents && !quoted
  }
  let endWord = () => {
    word.contents->Option.forEach(word => words.contents->Array.push(word))
    word := None
    asWritten := true
  }
  let endCommand = () => {
    endWord()
    values->Array.pushMany(words.contents->valuesOfCommand)
    words := []
  }
  // A quote that is not closed: nothing of its command is a value, and nothing after it.
  let stop = () => {
    words := []
    word := None
    asWritten := true
    position := length
  }
  while position.contents < length {
    let index = position.contents
    switch at(index) {
    | "\\" =>
      switch at(index + 1) {
      // A backslash before a line end joins the two lines, whichever line end the file
      // has.
      | "\n" => position := index + 2
      | "\r" if at(index + 2) == "\n" => position := index + 3
      | next =>
        add(next, ~quoted=true)
        position := index + 2
      }
    | "'" =>
      switch text->String.indexOfFrom("'", index + 1) {
      | -1 => stop()
      | close =>
        add(text->String.slice(~start=index + 1, ~end=close), ~quoted=true)
        position := close + 1
      }
    | "\"" =>
      add("", ~quoted=true)
      let inside = ref(index + 1)
      let closed = ref(false)
      while !closed.contents && inside.contents < length {
        switch at(inside.contents) {
        | "\"" =>
          closed := true
          inside := inside.contents + 1
        | "\\" =>
          switch at(inside.contents + 1) {
          | "\n" => inside := inside.contents + 2
          | "\r" if at(inside.contents + 2) == "\n" => inside := inside.contents + 3
          | ("\"" | "\\" | "$" | "`") as next =>
            add(next, ~quoted=true)
            inside := inside.contents + 2
          | next =>
            add("\\" ++ next, ~quoted=true)
            inside := inside.contents + 2
          }
        | character =>
          add(character, ~quoted=true)
          inside := inside.contents + 1
        }
      }
      if closed.contents {
        position := inside.contents
      } else {
        stop()
      }
    // $"…": what is between the quotes, as without the $.
    | "$" if at(index + 1) == "\"" => position := index + 1
    // $'…': every character is itself but after a backslash.
    | "$" if at(index + 1) == "'" =>
      add("", ~quoted=true)
      let inside = ref(index + 2)
      let closed = ref(false)
      while !closed.contents && inside.contents < length {
        switch at(inside.contents) {
        | "'" =>
          closed := true
          inside := inside.contents + 1
        | "\\" =>
          add(
            switch at(inside.contents + 1) {
            | "n" => "\n"
            | "t" => "\t"
            | "r" => "\r"
            | ("'" | "\"" | "\\") as next => next
            | next => "\\" ++ next
            },
            ~quoted=true,
          )
          inside := inside.contents + 2
        | character =>
          add(character, ~quoted=true)
          inside := inside.contents + 1
        }
      }
      if closed.contents {
        position := inside.contents
      } else {
        stop()
      }
    | " " | "\t" =>
      endWord()
      position := index + 1
    | "\n" | ";" =>
      endCommand()
      position := index + 1
    | "\r" if at(index + 1) == "\n" =>
      endCommand()
      position := index + 2
    | ("&" | "|") as mark if at(index + 1) == mark =>
      endCommand()
      position := index + 2
    | "#" if word.contents->Option.isNone =>
      position :=
        switch text->String.indexOfFrom("\n", index) {
        | -1 => length
        | lineEnd => lineEnd
        }
    | character =>
      add(character, ~quoted=false)
      position := index + 1
    }
  }
  endCommand()
  values
}

// The values alone.
let shellValues = text => text->shellSettings->Array.map(((_, _, value)) => value)

// The value of every line of a file's text that sets a variable, as it stands after
// the `=`.
let rawValues = text =>
  text->linesOf->Array.filterMap(line => line->rawOf->Option.map(((_, value)) => value))

// Whether the names of the variables of this text are told: every line of it is a whole
// line of its own to whatever reads it.
let namesTold = text =>
  text->linesOf->Array.every(line => nothing->RegExp.test(line) || whole->RegExp.test(line))

%%private(
  // The lines that set each name, to the parser's way of taking a name, each with its
  // number and the text after its `=`. A name is a text from outside: the key of a Map,
  // never of an object.
  let settingLines = lines => {
    let setBy = Map.make()
    lines->Array.forEachWithIndex((line, index) =>
      line
      ->parsedOf
      ->Option.forEach(((name, rest)) =>
        switch setBy->Map.get(name) {
        | Some(known) => known->Array.push((index + 1, rest))
        | None => setBy->Map.set(name, [(index + 1, rest)])
        }
      )
    )
    setBy
  }

  // The values the parser does not give: of a variable that is set more than once it
  // gives the last value only (a key that was replaced, the old one left above the new).
  // For each line that sets a variable again, the lines from the one that set it before
  // up to this one are read by the parser too, which gives the value before: the name,
  // the number of the line that set it, and the value.
  let before = (lines, setBy) => {
    let found = []
    setBy->Map.forEachWithKey((set, name) =>
      set->Array.forEachWithIndex(((line, _), index) =>
        set
        ->Array.get(index + 1)
        ->Option.flatMap(
          ((next, _)) =>
            lines
            ->Array.slice(~start=line - 1, ~end=next - 1)
            ->Array.join("\n")
            ->NodeJsGaps.Util.parseEnv
            ->Dict.toArray
            ->Array.find(((parsed, _)) => parsed->nameKey == name),
        )
        ->Option.forEach(((_, value)) => found->Array.push((name, line, value)))
      )
    )
    found
  }
)

// The values of a text as Node's parser reads them, and those it read before the last
// one of a variable that is set more than once.
let parsedValues = text => {
  let lines = text->linesOf
  text
  ->NodeJsGaps.Util.parseEnv
  ->Dict.valuesToArray
  ->Array.concat(lines->before(lines->settingLines)->Array.map(((_, _, value)) => value))
}

// What is looked for of an env file's text, each with what tells it: each value as Node's
// parser reads it, the last one of a variable and those before it; then each as it
// stands in its line; then each as a shell reads it.
let namedOf = text => {
  let parsed = text->NodeJsGaps.Util.parseEnv
  let lines = text->linesOf
  let told = text->namesTold
  // The lines that set each name, to the parser's way of taking a name, with the text
  // after their `=`; and the names of the lines that set a variable, which are those
  // that are told.
  let setBy = lines->settingLines
  let names = Set.make()
  lines->Array.forEach(line =>
    // The name of a line with a value, or that of a line with none.
    whole
    ->RegExp.exec(line)
    ->Option.forEach(result =>
      names->Set.add(result->caught(0) == "" ? result->caught(1) : result->caught(0))
    )
  )
  let tell = name => told && names->Set.has(name) ? Some(name) : None
  // The line of a value of the parser's: the last line that sets its name and has, after
  // its `=`, how the value begins. The parser takes the last of the lines that set a
  // name; a line with that name inside a value of several lines is none of them.
  let lineOf = (name, value) =>
    setBy
    ->Map.get(name->nameKey)
    ->Option.flatMap(lines => lines->Array.findLast(((_, rest)) => rest->begins(value)))
    ->Option.map(((line, _)) => line)
  [
    parsed
    ->Dict.toArray
    ->Array.map(((name, value)) => {name: name->tell, line: lineOf(name, value), value}),
    lines
    ->before(setBy)
    ->Array.map(((name, line, value)) => {name: name->tell, line: Some(line), value}),
    lines
    ->Array.mapWithIndex((line, index) =>
      line->rawOf->Option.map(((name, value)) => {name: name->tell, line: Some(index + 1), value})
    )
    ->Array.keepSome,
    text
    ->shellSettings
    ->Array.map(((name, line, value)) => {name: name->tell, line: Some(line), value}),
  ]->Array.flat
}

// The same without what tells them: the values alone.
let valuesOf = text => text->namedOf->Array.map(({value}) => value)

%%private(
  let lineFeed = 10

  // Whether these bytes are UTF-8 text.
  let isText = bytes => bytes->NodeJsGaps.Buffer.isUtf8 && !(bytes->NodeJs.Buffer.includesInt(0))
)

// The text of an env file's bytes; an Error when they are no UTF-8 text: a sequence of
// bytes that is not valid UTF-8 (a file in Latin-1 with a character outside ASCII, the
// byte order mark of UTF-16), or a NUL byte (every ASCII character of UTF-16). Read as
// UTF-8 all the same, such a file gives values that are in no other file, and a "no" that
// says nothing. The Error is the number of the first line that has such bytes, for the
// person who has to find them: a line end is the same byte in every line of UTF-8.
let textOf = bytes =>
  if bytes->isText {
    Ok(bytes->NodeJs.Buffer.toString)
  } else {
    let length = bytes->NodeJs.Buffer.length
    let line = ref(1)
    let start = ref(0)
    let found = ref(false)
    while !found.contents && start.contents < length {
      let stop = switch bytes->NodeJs.Buffer.indexOfIntFrom(lineFeed, ~offset=start.contents) {
      | -1 => length
      | stop => stop
      }
      if bytes->NodeJs.Buffer.subarray(~start=start.contents, ~end_=stop)->isText {
        line := line.contents + 1
        start := stop + 1
      } else {
        found := true
      }
    }
    Error(line.contents)
  }

%%private(
  // A value of several lines is looked for as it is read, and with the two line ends a
  // file can have: with LF, and with CRLF. A line end that the env file has written as
  // `\r\n` inside double quotes is read by the parser as `\r` and a line end: it is a
  // line end like the others, and the value as it is read, with the two characters `\r`
  // before its line ends, is looked for beside the two. A value of one line is itself.
  let withLineEnds = value =>
    if value->String.includes("\n") {
      let unix = value->String.replaceAllRegExp(/(?:\r|\\r)?\n/g, "\n")
      [unix, unix->String.replaceAll("\n", "\r\n"), value]
    } else {
      [value]
    }
)

// The values worth looking for: each once, trimmed, and none that is too short.
let lookedFor = values =>
  values
  ->Array.map(value => value->String.trim)
  ->Array.filter(value => value->String.length >= shortest)
  ->Array.flatMap(withLineEnds)
  ->Set.fromArray
  ->Set.toArray

// Those of the values that have several lines.
let ofSeveralLines = values => values->Array.filter(value => value->String.includes("\n"))

// How many lines the longest of these values has.
let mostLines = values =>
  values->Array.reduce(1, (most, value) =>
    Math.Int.max(most, value->String.split("\n")->Array.length)
  )
