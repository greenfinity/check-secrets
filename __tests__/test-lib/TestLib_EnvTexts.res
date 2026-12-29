// Made-up texts of env files for the tests of what a "yes" may name: random ones, made of
// lines that set variables in every form a person writes or pastes, whole and broken, and
// for each text what no line of a "yes" may show: every piece of it that some reading
// counts as part of a value.
//
// The pieces are made-up words of ten letters, each one once in a text, so that a word is
// found again wherever it is shown. Which words are parts of a value is said three times over, and a
// word counts when any of the three says so:
//   - by the one who wrote the text: `written` knows which lines it meant as one value;
//   - by Node's parser: the words in the values it reads;
//   - by a shell: the words of every line that a shell reads as going on from the line
//     before it (`continued`): inside quotes that are open, after a backslash at the end
//     of a line, inside `$(`, in the text of a here-document, after a `|` or `&&`.
//
// What the texts never are: a value of several lines every line of which sets a variable
// by itself. To every reading that is a text of so many variables (CheckSecrets_Values).

// A text, the words that are part of a value by some reading, and the words that are the
// names of its variables to whoever wrote it.
type made = {text: string, parts: array<string>, names: array<string>}

%%private(
  // Numbers that look random and are the same in every run: the next of a number.
  let next = state => (state * 1103515245 + 12345)->Int.bitwiseAnd(0x7fffffff)

  // A shell's reading of where a line goes on from the one before: the numbers of the
  // lines, from 0, that do. Not all of a shell: what makes it read on.
  let continued = text => {
    let lines = text->String.split("\n")
    let found = []
    // What is open at the end of a line: a quote by its character, "(" for `$(`, "\\"
    // for a line that ends with a backslash or with a `|` or `&&`, a word for the end of
    // a here-document.
    let open_ = ref("")
    lines->Array.forEachWithIndex((line, index) => {
      if open_.contents != "" {
        found->Array.push(index)
      }
      let line = line->String.endsWith("\r") ? line->String.slice(~start=0, ~end=-1) : line
      let state = open_.contents
      if state->String.length > 1 {
        // The text of a here-document, up to the line that is its last word.
        if line->String.trim == state {
          open_ := ""
        }
      } else {
        let state = ref(state == "\\" ? "" : state)
        let document = ref("")
        let comment = ref(false)
        let at = ref(0)
        let length = line->String.length
        while at.contents < length && !comment.contents {
          let character = line->String.charAt(at.contents)
          let after = line->String.charAt(at.contents + 1)
          switch (state.contents, character) {
          | ("'", "'") => state := ""
          | ("'", _) => ()
          | (_, "\\") if at.contents + 1 == length =>
            state := (state.contents == "" ? "\\" : state.contents)
          | (_, "\\") => at := at.contents + 1
          | ("\"", "\"") | ("`", "`") => state := ""
          | ("(", ")") => state := ""
          | ("", "'") | ("", "\"") | ("", "`") => state := character
          | ("", "$") if after == "(" => state := "("
          | ("", "#")
            if at.contents == 0 || line->String.charAt(at.contents - 1)->String.trim == "" =>
            comment := true
          | ("", "<") if after == "<" =>
            document :=
              line
              ->String.slice(~start=at.contents + 2)
              ->String.trim
              ->String.split(" ")
              ->Array.get(0)
              ->Option.getOr("")
            at := length
          | _ => ()
          }
          at := at.contents + 1
        }
        let ended = line->String.trim
        open_ := if state.contents != "" {
            state.contents
          } else if document.contents != "" {
            document.contents
          } else if (
            !comment.contents && (ended->String.endsWith("|") || ended->String.endsWith("&&"))
          ) {
            "\\"
          } else {
            ""
          }
      }
    })
    found
  }

  // A word for a number: five letters that say the number, twice over. Two such words
  // have no more than four characters in a row in common, so that no word is taken for
  // a piece of another (a "yes" does not show a name that has 8 characters in common
  // with a value).
  let wordOf = number => {
    let letter = (place, first) =>
      String.fromCharCode((first ? 65 : 97) + (number / place)->Int.mod(26))
    let half = `${letter(1, true)}${letter(26, false)}${letter(676, false)}${letter(
        17576,
        false,
      )}${letter(456976, false)}`
    `${half}${half}`
  }
  let words = /[A-Z][a-z]{4}[A-Z][a-z]{4}/g
)

// The words of a text.
let wordsOf = text => text->String.match(words)->Option.getOr([])->Array.keepSome

// The text of this number: the same for the same number, another for another.
let make = seed => {
  let state = ref(next(seed + 1))
  let pick = below => {
    state := next(state.contents)
    // The low bits of such numbers repeat soon: the high ones are taken.
    (state.contents / 65536)->Int.mod(below)
  }
  let counter = ref(0)
  let word = () => {
    counter := counter.contents + 1
    wordOf(counter.contents)
  }
  // The words that whoever wrote the text meant as parts of a value.
  let meant = []
  let names = []
  let value = () => {
    let word = word()
    meant->Array.push(word)
    word
  }
  let name = () => {
    let word = word()
    names->Array.push(word)
    word
  }
  let lines = []
  let entries = 1 + pick(6)
  for _ in 1 to entries {
    let wrote = switch pick(24) {
    | 0 | 1 | 2 | 3 => [`${name()}=${value()}`]
    | 4 => [`export ${name()}=${value()} # ${word()}`]
    | 5 => [`${name()} = "${value()} ${value()}"`]
    | 6 => [`${name()}='${value()} ${value()}'  # ${word()} "${word()}" \\ $(${word()}`]
    | 7 => [`# ${word()}=${word()}`, ""]
    // A value of several lines in quotes, a line of it like one that sets a variable.
    | 8 => [`${name()}="${value()}`, `${value()}=${value()}`, `${value()}"`]
    | 9 => [`${name()}='${value()}`, `${value()}=${value()}`, `${value()}' # ${word()}`]
    // A quote that is never closed: the parser ends the value with its line.
    | 10 => [`${name()}="${value()}`, `${value()}=${value()}`]
    | 11 => [`${name()}='${value()}`]
    // A backslash at the end of a line, and one before a quote.
    | 12 => [`${name()}=${value()}\\`, `${value()}=${value()}`]
    | 13 => [`${name()}="${value()}\\"`, `${value()}=${value()}"`]
    | 14 => [`${name()}="${value()}\\`, `${value()}=${value()}"`]
    // A key that was pasted as it is, without quotes.
    | 15 => [
        `${name()}=-----BEGIN ${value()}-----`,
        `${value()}=${value()}`,
        `${value()}`,
        `-----END ${value()}-----`,
      ]
    | 16 => [`${name()}=${value()}`, `${value()}=${value()}`, `${value()} ${value()}`]
    // What a shell reads on from.
    | 17 => [`${name()}=\`${value()}`, `${value()}=${value()}\``]
    | 18 => [`${name()}=$(${value()}`, `${value()}=${value()})`]
    | 19 => [`${name()}=${value()}<<${value()}`, `${value()}=${value()}`]
    | 20 => [`${name()}=${value()} &&`, `${value()}=${value()}`]
    | 21 => [`${name()}=${value()}|`, `${value()}=${value()}`]
    // Names that are no plain names, which the parser takes.
    | 22 => [`${value()} ${value()}: ${value()}=${value()}`]
    | _ => [`${name()}.${value()}-x=${value()}`, `${name()}="${value()}"${value()}`]
    }
    wrote->Array.forEach(line => lines->Array.push(line))
    if pick(5) == 0 {
      lines->Array.push("")
    }
  }
  let text = lines->Array.join(pick(4) == 0 ? "\r\n" : "\n") ++ (pick(3) == 0 ? "" : "\n")
  // The parser's reading, and the shell's.
  let parsed = text->NodeJsGaps.Util.parseEnv->Dict.valuesToArray->Array.flatMap(wordsOf)
  let split = text->String.split("\n")
  let shell =
    text->continued->Array.flatMap(index => split->Array.get(index)->Option.mapOr([], wordsOf))
  {
    text,
    parts: meant->Array.concat(parsed)->Array.concat(shell)->Set.fromArray->Set.toArray,
    names,
  }
}

// A line that the rule takes for a whole line of its own (CheckSecrets_Values.namesTold),
// the same for the same number: one of many that are made at random, of which most have
// something in them that the rule does not let in, and are thrown away. What is left is
// what the rule lets through, with whatever it lets through, and not what somebody thinks
// it lets through. The names are a shell's own words among others.
let wholeLine = seed => {
  let state = ref(next(seed * 7919 + 17))
  let pick = below => {
    state := next(state.contents)
    (state.contents / 65536)->Int.mod(below)
  }
  let among = texts => texts->Array.get(pick(texts->Array.length))->Option.getOr("")
  // Any printable character of ASCII, a tab at times.
  let any = () => pick(40) == 0 ? "\t" : String.fromCharCode(32 + pick(95))
  let allowed = "abcXYZ019_.-/:@+=,%~~=::/"
  let some = (length, character) => Array.fromInitializer(~length, _ => character())->Array.join("")
  let character = () => pick(6) == 0 ? any() : allowed->String.charAt(pick(allowed->String.length))
  let candidate = () =>
    if pick(10) == 0 {
      `${among(["", "", "  ", "\t"])}#${some(pick(24), any)}`
    } else if pick(8) == 0 {
      // A comment that looks like a line that sets a variable, or like the end of a
      // value: what a reader could take for one.
      `${among(["", "", "", "  ", "\t"])}#${among(["", " "])}${among([
          `OLD=${among(["", "'", "\""])}${some(pick(6), character)}${among(["", "", " ", "\\"])}`,
          `end${among(["'", "\"", "`", ""])}`,
        ])}`
    } else if pick(40) == 0 {
      among(["", "   ", "\t"])
    } else {
      let value = some(pick(14), character)
      `${among(["", "", "", "  ", "\t"])}${among(["", "", "", "export ", "export\t"])}${among([
          "KEY",
          "API_KEY",
          "_x9",
          "A",
          "if",
          "then",
          "else",
          "elif",
          "fi",
          "case",
          "esac",
          "for",
          "select",
          "while",
          "until",
          "do",
          "done",
          "in",
          "function",
          "time",
          "coproc",
          "export",
          "readonly",
          "local",
          "declare",
          "typeset",
          "unset",
          "path",
          "PATH",
          "IFS",
        ])}${among(["=", "=", "=", "=", " = ", " =", "= "])}${switch pick(4) {
        | 0 => `'${value}'`
        | 1 => `"${value}"`
        | _ => value
        }}${switch pick(5) {
        | 0 => ` # ${some(pick(20), any)}`
        | 1 => `#${some(pick(8), any)}`
        | 2 => among([" ", "\t", "   "])
        | _ => ""
        }}`
    }
  let rec made = tries => {
    let line = candidate()
    if !(line->String.includes("\n")) && line->CheckSecrets_Values.namesTold {
      line
    } else if tries > 2000 {
      "KEY=made-up"
    } else {
      made(tries + 1)
    }
  }
  made(0)
}

// The pattern the npm package dotenv (version 16) reads the lines of an env file with:
// written down here as test data, after the package's source, and not taken from an
// installed copy of it. The package itself is not used and not installed.
let dotenvLine = /(?:^|^)\s*(?:export\s+)?([\w.-]+)(?:\s*=\s*?|:\s+?)(\s*'(?:\\'|[^'])*'|\s*"(?:\\"|[^"])*"|\s*`(?:\\`|[^`])*`|[^#\r\n]+)?\s*(?:#.*)?(?:$|$)/gm

// Two or three lines that the rule takes for whole, one after the other: what a reader
// makes of a line can depend on the lines before it.
let wholeLines = seed =>
  Array.fromInitializer(~length=2 + seed->Int.mod(2), index =>
    wholeLine(seed * 3 + index + 1000000)
  )

%%private(
  let sets = /^(?:export[ \t]+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$/
  let caught = (result, group) =>
    result->RegExp.Result.matches->Array.get(group)->Option.flatMap(text => text)->Option.getOr("")

  // As readers are compared: by name, each name with the value it has last.
  let sorted = entries =>
    entries
    ->Dict.fromArray
    ->Dict.toArray
    ->Array.toSorted(((one, _), (other, _)) => String.compare(one, other))
)

// What the rule takes these lines to set: of each line that sets a variable the name and
// the value that stands in that line, between its quotes or up to the first space.
let assumed = lines =>
  lines
  ->Array.filterMap(line =>
    sets
    ->RegExp.exec(line)
    ->Option.map(result => {
      let rest = result->caught(1)
      (
        result->caught(0),
        switch rest->String.slice(~start=0, ~end=1) {
        | ("'" | "\"") as quote =>
          rest->String.slice(~start=1, ~end=rest->String.indexOfFrom(quote, 1))
        | _ =>
          rest
          ->String.split(" ")
          ->Array.get(0)
          ->Option.getOr("")
          ->String.split("\t")
          ->Array.get(0)
          ->Option.getOr("")
        },
      )
    })
  )
  ->sorted

// What Node's parser reads of these lines.
let nodeReads = lines =>
  `${lines->Array.join("\n")}\n`->NodeJsGaps.Util.parseEnv->Dict.toArray->sorted

// The line that is put after a line to see whether what reads the two reads the first
// one on into the second.
let after = "PieceOfSecret77=moretext123"

// Whether the names and values of a text, as some reader read them, show that the reader
// read a line on into the line `after`: that line is not a variable of its own with its
// own value, or its name is in another value.
let readOn = entries =>
  !(
    entries->Array.some(((name, value)) =>
      name == "PieceOfSecret77" && value->String.trim == "moretext123"
    )
  ) ||
  entries->Array.some(((_, value)) => value->String.includes("PieceOfSecret77"))

// What may stand after the two lines: nothing, or a line with a quote in it. A reader
// that took a quote for open goes on to where it is closed, and one that finds none may
// read the line as it stands.
let closers = ["", "# end'\n", "# end\"\n", "# end`\n"]

// Whether Node's parser reads this line on into the next.
let nodeReadsOn = line =>
  closers->Array.some(closer =>
    `${line}\n${after}\n${closer}`->NodeJsGaps.Util.parseEnv->Dict.toArray->readOn
  )

// Whether the dotenv pattern does.
let dotenvReadsOn = line =>
  closers->Array.some(closer => {
    // The package makes every line end a line feed before it reads.
    let text = `${line}\n${after}\n${closer}`->String.replaceRegExp(/\r\n?/g, "\n")
    dotenvLine->RegExp.setLastIndex(0)
    let rec all = found =>
      switch dotenvLine->RegExp.exec(text) {
      | Some(result) =>
        let caught = group =>
          result
          ->RegExp.Result.matches
          ->Array.get(group)
          ->Option.flatMap(text => text)
          ->Option.getOr("")
        all(found->Array.concat([(caught(0), caught(1))]))
      | None => found
      }
    all([])->readOn
  })

// The shells of this machine among these, each asked to read and not to run (-n): a
// shell that is not installed is none.
let shell = (name, script) =>
  NodeJsGaps.ChildProcess.spawnSync(
    name,
    ["-n"],
    {cwd: NodeJs.Os.tmpdir(), maxBuffer: 1 << 20, input: script->NodeJs.Buffer.fromString},
  )
let shells = () =>
  ["bash", "dash", "zsh"]->Array.filter(name =>
    shell(name, ":\n").status->Nullable.toOption == Some(0)
  )

// Whether a shell reads this line on into the next. The line is put where the line after
// it has to be a line of its own for the whole to be read without a fault: before the
// `fi` of an `if`, and before `after` and that `fi`. A shell that reads the line on, from
// a quote, a backslash, a `${`, a word of its own, takes the `fi` into it, and finds none.
// Nothing of this is run.
let shellReadsOn = (name, line) =>
  [
    `if true; then\n:\n${line}\nfi\n`,
    `if true; then\n:\n${line}\n${after}\nfi\n`,
  ]->Array.some(script => shell(name, script).status->Nullable.toOption != Some(0))

// What the dotenv pattern reads of these lines, the way the package goes on with what
// the pattern caught: the value without the spaces around it and without the quotes it
// stands in.
let dotenvReads = lines => {
  let text = `${lines->Array.join("\n")}\n`->String.replaceRegExp(/\r\n?/g, "\n")
  dotenvLine->RegExp.setLastIndex(0)
  let rec all = found =>
    switch dotenvLine->RegExp.exec(text) {
    | Some(result) =>
      let value = result->caught(1)->String.trim
      let first = value->String.slice(~start=0, ~end=1)
      all(
        found->Array.concat([
          (
            result->caught(0),
            value->String.length > 1 &&
            (first == "'" || first == "\"" || first == "`") &&
            value->String.endsWith(first)
              ? value->String.slice(~start=1, ~end=-1)
              : value,
          ),
        ]),
      )
    | None => found
    }
  all([])->sorted
}

// Whether a shell reads one of these lines on into the next: each line in its turn is
// the last one before the `fi`.
let shellReadsOnAmong = (name, lines) =>
  lines->Array.someWithIndex((_, index) =>
    shell(
      name,
      `if true; then\n:\n${lines->Array.slice(~start=0, ~end=index + 1)->Array.join("\n")}\nfi\n`,
    ).status->Nullable.toOption != Some(0)
  )
