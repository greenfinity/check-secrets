// The values check-secrets looks for of an env file's text, with made-up values: as
// Node's parser reads them, and as a shell that sources the file cuts them out of a line.
open Vitest
open Expect

let secret = "made-up-secret-0123456789"

// The part before the `#` has fewer than 8 characters.
let hashed = "abcd#made-up-0123456789"

"check-secrets, the value of a line as the shell cuts it"->describe(() => {
  let raw = CheckSecrets_Values.rawValues
  "a plain line"->test(() => {
    `KEY=${secret}\n`->raw->expect->toEqual([secret])
  })
  "a # inside the value stays"->test(() => {
    `KEY=${hashed}\n`->raw->expect->toEqual([hashed])
  })
  "a comment after the value goes"->test(() => {
    `KEY=${hashed} # a made-up account\n`->raw->expect->toEqual([hashed])
  })
  "a value in single quotes is what is between them"->test(() => {
    `KEY='${hashed}' # a comment\n`->raw->expect->toEqual([hashed])
  })
  "a value in double quotes is what is between them"->test(() => {
    `KEY="${secret} and more"\n`->raw->expect->toEqual([`${secret} and more`])
  })
  "export, an indent and spaces around the equals sign are read through"->test(() => {
    `  export KEY = ${secret}  \n`->raw->expect->toEqual([secret])
  })
  "a line that sets nothing but has a comment gives an empty value"->test(() => {
    `KEY= # the key of a made-up account\n`->raw->expect->toEqual([""])
  })
  "a comment line sets nothing"->test(() => {
    `# KEY=${secret}\n`->raw->expect->toEqual([])
  })
  "every line of a text with CRLF line ends"->test(() => {
    `OTHER=1\r\nKEY=${secret}\r\n`->raw->expect->toEqual(["1", secret])
  })
  // The shell ends the assignment at an unquoted `;`, and this does not: of such a line
  // the shell's value is not looked for.
  "an unquoted value is taken up to the end of its line, a ; and what follows included"->test(
    () => {
      `KEY=${secret}; OTHER=1\n`->raw->expect->toEqual([`${secret}; OTHER=1`])
    },
  )
})

"check-secrets, the values of an env file's text"->describe(() => {
  let values = CheckSecrets_Values.valuesOf
  "the parser's value and the shell's, which are the same for a plain line"->test(() => {
    `KEY=${secret}\n`->values->expect->toEqual([secret, secret])
  })
  "the two differ for a # inside a value: the parser stops at it"->test(() => {
    `KEY=${hashed}\n`->values->expect->toEqual(["abcd", hashed])
  })
  "every variable of the text, whatever its name"->test(() => {
    `A=first-made-up\nB='second-made-up'\n`
    ->values
    ->expect
    ->toEqual(["first-made-up", "second-made-up", "first-made-up", "second-made-up"])
  })
  "nothing of an empty text"->test(() => {
    ""->values->expect->toEqual([])
  })
})

"check-secrets, the values worth looking for"->describe(() => {
  let lookedFor = CheckSecrets_Values.lookedFor
  "each value once"->test(() => {
    [secret, secret, hashed]->lookedFor->expect->toEqual([secret, hashed])
  })
  "none shorter than 8 characters"->test(() => {
    ["8080", "abcd", "1234567", "12345678"]->lookedFor->expect->toEqual(["12345678"])
  })
  "trimmed, and measured after that"->test(() => {
    ["  1234567  ", ` ${secret} `]->lookedFor->expect->toEqual([secret])
  })
  "nothing of a file that has only short values"->test(() => {
    ["1", "8080", ""]->lookedFor->expect->toEqual([])
  })
})

// What a "yes" tells a value by: the name of its variable, or the number of its line.
"check-secrets, what tells a value of an env file"->describe(() => {
  let named = CheckSecrets_Values.namedOf
  let told = (name, line, value): CheckSecrets_Values.named => {
    name: Some(name),
    line: Some(line),
    value,
  }
  let byLine = (line, value): CheckSecrets_Values.named => {name: None, line: Some(line), value}
  "the name of its variable and its line, for the parser's value and for the shell's"->test(() => {
    `PORT=8080\nKEY=${secret}\n`
    ->named
    ->Array.filter(({value}) => value == secret)
    ->expect
    ->toEqual([told("KEY", 2, secret), told("KEY", 2, secret)])
  })
  "the name without export, quotes, a comment and the spaces around the equals sign"->test(() => {
    `  export KEY = "${secret}"  # a made-up account\n`
    ->named
    ->expect
    ->toEqual([told("KEY", 1, secret), told("KEY", 1, secret)])
  })
  "each of two lines that set one variable, by its own line"->test(() => {
    `KEY=first-made-up\nPORT=8080\nKEY=${secret}\n`
    ->named
    ->Array.filter(({name}) => name == Some("KEY"))
    ->expect
    ->toEqual([told("KEY", 3, secret), told("KEY", 1, "first-made-up"), told("KEY", 3, secret)])
  })
  "the values in the order of what is looked for, with nothing added or left out"->test(() => {
    let text = `A=first-made-up\nB='second-made-up'\nKEY=${hashed} # a comment\n`
    text->named->Array.map(({value}) => value)->expect->toEqual(text->CheckSecrets_Values.valuesOf)
  })
  // The text before the = of the second line is a piece of the value of KEY to a shell,
  // and a variable of its own to the parser.
  "no name of a file with a quote that is not closed: every value by its line"->test(() => {
    `KEY="abcdefgh\nPieceOfSecret77=moretext123\n`
    ->named
    ->expect
    ->toEqual([
      byLine(1, `"abcdefgh`),
      byLine(2, "moretext123"),
      byLine(1, `"abcdefgh`),
      byLine(2, "moretext123"),
    ])
  })
  // A key pasted without quotes: its lines set nothing, or look like lines that do.
  "no name of a file with a line that sets nothing, of the lines before it either"->test(() => {
    `PORT=8080\nKEY=-----BEGIN-MADE-UP-----\nMIIEvQIBADANBgkq=hkiG9w0BAQEFAASC\n-----END-MADE-UP-----\n`
    ->named
    ->Array.map(({name}) => name)
    ->Set.fromArray
    ->Set.toArray
    ->expect
    ->toEqual([None])
  })
  "the number of the line, for a line inside a value of several lines in quotes"->test(() => {
    `KEY="first line\nINNER=${secret}\nlast line"\n`
    ->named
    ->Array.filter(({value}) => value == secret)
    ->expect
    ->toEqual([byLine(2, secret)])
  })
  "no name where what stands before the equals sign is no plain name"->test(() => {
    `"odd" name = ${secret}\n`->named->Array.map(({name}) => name)->expect->toEqual([None])
  })
})

// A line that every reading takes for a whole line of its own, and one that some reading
// goes on from: with one of the second kind in a file, no name of the file is told.
"check-secrets, the lines of an env file whose names are told"->describe(() => {
  [
    ("an empty text", ""),
    ("a plain line", "KEY=made-up-0123456789"),
    ("empty lines and comments", "\n  \n# a comment with a \" and a \\\nKEY=made-up\n"),
    ("export and spaces around the equals sign", "  export KEY = made-up-0123"),
    ("no value", "KEY="),
    ("no value and a comment", "KEY= # the key of a made-up account"),
    ("a comment after the value", "KEY=made-up # with a ' and a \" in it"),
    ("a # inside the value", "KEY=made#up-0123456789"),
    ("an address with & and = in it", "URL=https://example.invalid/a?b=1&c=2"),
    ("single quotes, with anything but a single quote in them", `KEY='{"a": "b\\n", c: $(d)}'`),
    ("double quotes", `KEY="made up, it's $HOME and \${more}"`),
    ("double quotes with a backslash before a letter and before a backslash", `KEY="a\\nb\\\\"`),
    ("a comment after a quoted value", `KEY="made-up" # a comment`),
    ("CRLF line ends", "A=made-up-1\r\nB='made-up-2'\r\n"),
  ]->Array.forEach(((what, text)) =>
    `are told with ${what}`->test(() => text->CheckSecrets_Values.namesTold->expect->toBe(true))
  )
  [
    ("a double quote that is not closed", `KEY="made-up`),
    ("a single quote that is not closed", `KEY='made-up`),
    ("a quote inside a value without quotes", `KEY=made"up`),
    ("a backslash before the closing quote", `KEY="made-up\\"`),
    ("a second quote after the closing one", `KEY="made"up"`),
    ("text after the closing quote", `KEY="made-up" more`),
    ("a quote in the comment after a quoted value", `KEY="made-up" # it's`),
    ("a backslash in a value without quotes", `KEY=made\\up`),
    ("a backslash at the end of a line", "KEY=made-up\\"),
    ("a backtick", "KEY=`made-up`"),
    ("a backtick in double quotes", "KEY=\"made `up`\""),
    ("$( in a value", "KEY=$(made-up"),
    ("$( in double quotes", `KEY="made $(up"`),
    ("a here-document", "KEY=made-up<<END"),
    ("a | at the end of the value", "KEY=made-up|"),
    ("&& at the end of the value", "KEY=made-up&&"),
    ("a space in a value without quotes", "KEY=made up"),
    ("a line that sets nothing", "made-up-0123456789"),
    ("a name with a dot in it", "my.key=made-up"),
    ("words before the name", "some words KEY=made-up"),
    ("export without a value", "export KEY"),
    ("one such line after plain ones", "A=made-up-1\nB=made-up-2\nmade-up-3\n"),
    ("one such line before plain ones", "made-up-1\nA=made-up-2\n"),
  ]->Array.forEach(((what, text)) =>
    `are not told with ${what}`->test(
      () => text->CheckSecrets_Values.namesTold->expect->toBe(false),
    )
  )
})

// Random texts (TestLib_EnvTexts): of none of them a name is told that some reading
// counts as part of a value. The same texts in every run.
"check-secrets, the names told of random env texts"->describe(() => {
  let texts = 20000
  // The names that are told of a text, and those of them that are part of a value.
  let checked = seed => {
    let {text, parts, names} = TestLib_EnvTexts.make(seed)
    let told = text->CheckSecrets_Values.namedOf->Array.filterMap(({name}) => name)
    (
      told->Array.filter(name =>
        parts->Array.some(part => name->String.includes(part) || part->String.includes(name))
      ),
      told->Array.filter(name => !(names->Array.includes(name))),
      told->Array.length,
    )
  }
  let all = Array.fromInitializer(~length=texts, seed => seed->checked)
  "no piece of a value is told as a name"->test(() => {
    all->Array.flatMap(((parts, _, _)) => parts)->expect->toEqual([])
  })
  "no name is told that is not the name of a variable to whoever wrote the text"->test(() => {
    all->Array.flatMap(((_, others, _)) => others)->expect->toEqual([])
  })
  // The rule is no rule that tells nothing.
  "names are told of a good part of the texts"->test(() => {
    (all->Array.filter(((_, _, told)) => told > 0)->Array.length > texts / 20)->expect->toBe(true)
  })
  "what is looked for of each text is what was looked for before the names were told"->test(() => {
    Array.fromInitializer(
      ~length=texts,
      seed => {
        let {text} = TestLib_EnvTexts.make(seed)
        text->CheckSecrets_Values.valuesOf ==
          text
          ->NodeJsGaps.Util.parseEnv
          ->Dict.valuesToArray
          ->Array.concat(text->CheckSecrets_Values.rawValues)
      },
    )
    ->Array.every(same => same)
    ->expect
    ->toBe(true)
  })
})

// Reading a file takes a time that grows with its length and no faster: one line after
// the other, and no look through all lines for each of them.
"check-secrets, the time it takes to read an env file"->describe(() => {
  let lines = 20000
  let took = text => {
    let before = Date.now()
    text->CheckSecrets_Values.namedOf->ignore
    Date.now() -. before
  }
  "20,000 lines whose names are no plain names, in well under the seconds it once took"->test(
    () => {
      let text =
        Array.fromInitializer(
          ~length=lines,
          index =>
            `made-up words ${index->Int.toString}: here=made-up-value-${index->Int.toString}`,
        )->Array.join("\n")
      (text->took < 3000.)->expect->toBe(true)
    },
  )
  "20,000 plain lines"->test(() => {
    let text =
      Array.fromInitializer(
        ~length=lines,
        index => `NAME_${index->Int.toString}=made-up-value-${index->Int.toString}`,
      )->Array.join("\n")
    (text->took < 3000.)->expect->toBe(true)
  })
})
