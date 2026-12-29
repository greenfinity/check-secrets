// Made-up texts of env files for the tests of what a "yes" may name: random ones, made of
// lines that set variables in every form a person writes or pastes, whole and broken, and
// for each text what no line of a "yes" may show: every piece of it that some reading
// counts as part of a value.
//
// The pieces are made-up words, each one once in a text, so that a word is found again
// wherever it is shown. Which words are parts of a value is said three times over, and a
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

  let wordOf = number => `Tok${(1000000 + number)->Int.toString}`
  let words = /Tok\d{7}/g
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
    | 6 => [`${name()}='${value()} "${value()}" \\ ${value()}'  # ${word()}`]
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
