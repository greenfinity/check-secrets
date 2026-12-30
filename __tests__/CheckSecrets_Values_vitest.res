// The values check-secrets looks for of an env file, with made-up values: as Node's
// parser reads them, as they stand in a line, and as a shell that sources the file reads
// them; and which bytes are an env file's text at all.
open Vitest
open Expect

let secret = "made-up-secret-0123456789"

// The part before the `#` has fewer than 8 characters.
let hashed = "abcd#made-up-0123456789"

"check-secrets, the value of a line as it stands after the equals sign"->describe(() => {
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
  // The shell ends the command at an unquoted `;`, and this reading does not: the shell's
  // values of such a line are the shell reading's.
  "an unquoted value is taken up to the end of its line, a ; and what follows included"->test(
    () => {
      `KEY=${secret}; OTHER=1\n`->raw->expect->toEqual([`${secret}; OTHER=1`])
    },
  )
  // A comment after the equals sign is no value: no reader has it.
  "a # after the equals sign and a text after it give an empty value"->test(() => {
    `KEY=# get one from the dashboard\n`->raw->expect->toEqual([""])
  })
})

"check-secrets, the values a shell that sources the text sets"->describe(() => {
  let shell = CheckSecrets_Values.shellValues
  "a plain line"->test(() => {
    `KEY=${secret}\n`->shell->expect->toEqual([secret])
  })
  "a # inside the value stays, and a comment after it goes"->test(() => {
    `KEY=${hashed} # a made-up account\n`->shell->expect->toEqual([hashed])
  })
  // The parser takes a `#` at the start of a value for a comment; the shell does not.
  "a # at the very start of the value is a part of it"->test(() => {
    `KEY=#made-up-0123456789\n`->shell->expect->toEqual(["#made-up-0123456789"])
  })
  "a value that starts with a # ends at its comment"->test(() => {
    `KEY=#made-up-0123456789 # a comment\n`->shell->expect->toEqual(["#made-up-0123456789"])
  })
  // For the shell this is the command `get`, run with KEY set to `#`: nothing is set
  // for good, and no reader has the text after the `#` for a value.
  "a # and a text after the equals sign set nothing"->test(() => {
    `KEY=# get one from the dashboard\n`->shell->expect->toEqual([])
  })
  "a # after a space that follows the equals sign starts a comment"->test(() => {
    `KEY= #made-up-0123456789\n`->shell->expect->toEqual([""])
  })
  "a comment line sets nothing"->test(() => {
    `# KEY=${secret}\n`->shell->expect->toEqual([])
  })
  "export and an indent are read through"->test(() => {
    `  export KEY=${secret}  \n`->shell->expect->toEqual([secret])
  })
  // The shell reads `KEY = value` as a command named KEY: only the parser reads a value.
  "spaces around the equals sign set nothing"->test(() => {
    `KEY = ${secret}\n`->shell->expect->toEqual([])
  })
  "every line of a text with CRLF line ends"->test(() => {
    `OTHER=1\r\nKEY=${secret}\r\n`->shell->expect->toEqual(["1", secret])
  })

  // The commands of a line.
  "a line the shell ends at a ; gives the value up to it, and what the rest sets"->test(() => {
    `KEY=${secret}; OTHER=1\n`->shell->expect->toEqual([secret, "1"])
  })
  "every command of a line with several ;"->test(() => {
    `A=first-made-up; B=second-made-up;; C=third-made-up;\n`
    ->shell
    ->expect
    ->toEqual(["first-made-up", "second-made-up", "third-made-up"])
  })
  "a command that sets nothing does not end the reading of its line"->test(() => {
    `A=first-made-up; export A; B=second-made-up\n`
    ->shell
    ->expect
    ->toEqual(["first-made-up", "second-made-up"])
  })
  "the same after a quoted value"->test(() => {
    `A="first-made-up"; export A; B=second-made-up\n`
    ->shell
    ->expect
    ->toEqual(["first-made-up", "second-made-up"])
  })
  "the commands at a && and at a ||"->test(() => {
    `A=first-made-up && B=second-made-up || C=third-made-up\n`
    ->shell
    ->expect
    ->toEqual(["first-made-up", "second-made-up", "third-made-up"])
  })
  "two quoted values at a &&"->test(() => {
    `A="first-made-up" && B="second-made-up"\n`
    ->shell
    ->expect
    ->toEqual(["first-made-up", "second-made-up"])
  })
  // A single & or | ends a command for the shell too. An address with a & in it is a
  // value of one piece for the parser, and so it is taken here.
  "a single & and a single | end nothing"->test(() => {
    `URL=https://made-up.example/a?first=1&second=2|third\n`
    ->shell
    ->expect
    ->toEqual(["https://made-up.example/a?first=1&second=2|third"])
  })

  // The words of a command.
  "several variables set by one command"->test(() => {
    `A=first-made-up B=second-made-up\n`
    ->shell
    ->expect
    ->toEqual(["first-made-up", "second-made-up"])
  })
  "several variables of one export"->test(() => {
    `export A="first-made-up" B="second-made-up"\n`
    ->shell
    ->expect
    ->toEqual(["first-made-up", "second-made-up"])
  })
  "export of a name alone sets nothing"->test(() => {
    `export KEY\n`->shell->expect->toEqual([])
  })
  // The shell runs the second word as a command, with the variable set for it alone: a
  // shell that sources the line keeps nothing. The whole text is the parser's value.
  "a value with a space in it, unquoted, sets nothing for good"->test(() => {
    `TITLE=Made-up words of a title\n`->shell->expect->toEqual([])
  })
  "an argument of a command that looks like a setting is none"->test(() => {
    `echo KEY=${secret}\n`->shell->expect->toEqual([])
  })

  // The commands that set variables, and what stands around a command.
  [
    ("declare", `declare KEY=${secret}\n`),
    ("declare with an option", `declare -x KEY=${secret}\n`),
    ("typeset", `typeset -x KEY="${secret}" # a note\n`),
    ("readonly, before another command", `readonly KEY=${secret}; A=1\n`),
    ("local", `local KEY=${secret}\n`),
    ("then", `if true; then KEY=${secret}; fi\n`),
    ("else", `if false; then :; else KEY=${secret}; fi\n`),
    ("do", `for one in once; do KEY=${secret}; done\n`),
    ("a brace", `{ KEY=${secret}; }\n`),
    ("a value whose output is sent away", `KEY=${secret} >/dev/null\n`),
    ("the same with a space before the place", `KEY=${secret} > /dev/null 2>&1\n`),
    ("a value before an input", `KEY=${secret} </dev/null\n`),
  ]->Array.forEach(((form, text)) =>
    `the value set after or with ${form}`->test(
      () => {
        text->shell->Array.filter(value => value->String.length >= 8)->expect->toEqual([secret])
      },
    )
  )
  "a quoted > is no redirection, and the word after it a command"->test(() => {
    `KEY=${secret} ">" file\n`->shell->expect->toEqual([])
  })
  // What is not read: this is no shell.
  [
    ("a single &", `A=1 & KEY=${secret}\n`, []),
    ("an addition to a variable", `KEY=made-up-; KEY+=secret-0123456789\n`, ["made-up-"]),
    ("a value given inside ${…}", `: "\${KEY:=${secret}}"\n`, []),
    ("a command before which a variable is set", `KEY=${secret} node app.js\n`, []),
  ]->Array.forEach(((form, text, values)) =>
    `not followed: ${form}`->test(
      () => {
        text
        ->shell
        ->Array.filter(value => value->String.includes("made-up"))
        ->expect
        ->toEqual(values)
      },
    )
  )

  // Quotes and backslashes.
  "$\"…\" is read as \"…\""->test(() => {
    `KEY=$"${secret}"\n`->shell->expect->toEqual([secret])
  })
  "$'…' gives line ends, tabs and quotes for what a backslash names"->test(() => {
    `KEY=$'made-up\\nsecret\\t0123\\'456\\\\789'\n`
    ->shell
    ->expect
    ->toEqual(["made-up\nsecret\t0123'456\\789"])
  })
  "$'…' leaves what it does not know as it is written"->test(() => {
    `KEY=$'made-up\\x41secret'\n`->shell->expect->toEqual(["made-up\\x41secret"])
  })
  "a $'…' that is not closed ends the reading"->test(() => {
    `A=first-made-up\nKEY=$'made-up\nB=second-made-up\n`->shell->expect->toEqual(["first-made-up"])
  })
  "a value in single quotes is what is between them, a # and a ; included"->test(() => {
    `KEY='made up # secret; 0123' # a comment\n`->shell->expect->toEqual(["made up # secret; 0123"])
  })
  "a quoted value after a ; with a space and a # in it"->test(() => {
    `O=1; K="made up # secret-0123"\n`->shell->expect->toEqual(["1", "made up # secret-0123"])
  })
  "quotes inside a value are taken off, and what is between them joined"->test(() => {
    `KEY=ab"made;up"'0123 456'\n`->shell->expect->toEqual(["abmade;up0123 456"])
  })
  "a backslash outside quotes takes the meaning off the next character"->test(() => {
    `KEY=made\\;up\\ 0123\\#456\n`->shell->expect->toEqual(["made;up 0123#456"])
  })
  "inside double quotes a backslash takes it off a quote, a backslash, a $ and a backtick only"->test(
    () => {
      `KEY="a\\"b\\\\c\\$d\\\`e\\nf"\n`->shell->expect->toEqual(["a\"b\\c$d\`e\\nf"])
    },
  )
  "inside single quotes a backslash is itself"->test(() => {
    `KEY='made\\nup\\;0123'\n`->shell->expect->toEqual(["made\\nup\\;0123"])
  })
  "a name in quotes sets nothing"->test(() => {
    `"KEY"=${secret}\n`->shell->expect->toEqual([])
  })
  "a quoted value of several lines"->test(() => {
    `KEY="first-made-up\nsecond-made-up"\nOTHER=1\n`
    ->shell
    ->expect
    ->toEqual(["first-made-up\nsecond-made-up", "1"])
  })
  "a variable set twice gives both values"->test(() => {
    `KEY="old-made-up-1\nold-made-up-2"\nKEY="new-made-up-1\nnew-made-up-2"\n`
    ->shell
    ->expect
    ->toEqual(["old-made-up-1\nold-made-up-2", "new-made-up-1\nnew-made-up-2"])
  })
  "a backslash at the end of a line joins it with the next"->test(() => {
    `KEY=made-up-\\\nsecret-0123\n`->shell->expect->toEqual(["made-up-secret-0123"])
  })
  // A file that git checked out with CRLF line ends has the value it has with LF.
  "a backslash at the end of a line that ends with CRLF joins it with the next too"->test(() => {
    `KEY=made-up-\\\r\nsecret-0123\r\n`->shell->expect->toEqual(["made-up-secret-0123"])
  })
  "and so inside double quotes"->test(() => {
    `KEY="made-up-\\\r\nsecret-0123"\r\n`->shell->expect->toEqual(["made-up-secret-0123"])
  })
  // The shell stops at such a text; what it read before stands.
  "a quote that is not closed ends the reading, and what was set before it stays"->test(() => {
    `A=first-made-up\nB='second-made-up\nC=third-made-up\n`
    ->shell
    ->expect
    ->toEqual(["first-made-up"])
  })
  "a line of twenty thousand commands is read"->test(() => {
    `K=${"a=1;"->String.repeat(20000)}\n`->shell->Array.length->expect->toBe(20000)
  })
})

"check-secrets, the values of a text as Node's parser reads them"->describe(() => {
  let parsed = CheckSecrets_Values.parsedValues
  "the value of each variable"->test(() => {
    `A=first-made-up\nB='second-made-up'\n`
    ->parsed
    ->expect
    ->toEqual(["first-made-up", "second-made-up"])
  })
  "a double-quoted value with \\n in it, with line ends"->test(() => {
    `KEY="first-made-up\\nsecond-made-up"\n`
    ->parsed
    ->expect
    ->toEqual(["first-made-up\nsecond-made-up"])
  })
  // The parser gives the last value of a variable only; the one before it is read from
  // the text between the two lines.
  "a variable set twice gives the last value, and the one before it"->test(() => {
    `KEY=old-made-up\nOTHER=1\nKEY=new-made-up\n`
    ->parsed
    ->expect
    ->toEqual(["new-made-up", "1", "old-made-up"])
  })
  "a variable set three times gives all three"->test(() => {
    `KEY="first\\nmade-up"\nKEY="second\\nmade-up"\nKEY="third\\nmade-up"\n`
    ->parsed
    ->expect
    ->toEqual(["third\nmade-up", "first\nmade-up", "second\nmade-up"])
  })
  "a name that an object has already is a name like any other"->test(() => {
    `constructor=old-made-up\nconstructor=new-made-up\n`
    ->parsed
    ->expect
    ->toEqual(["new-made-up", "old-made-up"])
  })
})

"check-secrets, the values of an env file's text"->describe(() => {
  let values = CheckSecrets_Values.valuesOf
  "the parser's value, the line's and the shell's, which are the same for a plain line"->test(
    () => {
      `KEY=${secret}\n`->values->expect->toEqual([secret, secret, secret])
    },
  )
  "they differ for a # inside a value: the parser stops at it"->test(() => {
    `KEY=${hashed}\n`->values->expect->toEqual(["abcd", hashed, hashed])
  })
  "and for a line the shell ends at a ;"->test(() => {
    `KEY=${secret}; OTHER=1\n`
    ->values
    ->expect
    ->toEqual([`${secret}; OTHER=1`, `${secret}; OTHER=1`, secret, "1"])
  })
  "nothing of an empty text"->test(() => {
    ""->values->expect->toEqual([])
  })
  // The first line of such a value is a line that sets a variable for the reading of
  // lines, with the quote that is not closed on it.
  "a quoted value of several lines, whole as the parser and the shell read it"->test(() => {
    `KEY="first-made-up\nsecond-made-up"\n`
    ->values
    ->expect
    ->toEqual(["first-made-up\nsecond-made-up", `"first-made-up`, "first-made-up\nsecond-made-up"])
  })
  "a double-quoted value with \\n in it: with line ends for the parser, as written for the shell"->test(
    () => {
      `KEY="first-made-up\\nsecond-made-up"\n`
      ->values
      ->expect
      ->toEqual([
        "first-made-up\nsecond-made-up",
        "first-made-up\\nsecond-made-up",
        "first-made-up\\nsecond-made-up",
      ])
    },
  )
  "no comment is a value, whichever reading"->test(() => {
    `KEY=# get one from the dashboard\nOTHER= # nor this one\n# NOR=this-made-up-one\n`
    ->values
    ->Array.filter(value => value != "")
    ->expect
    ->toEqual([])
  })
})

"check-secrets, the text of an env file's bytes"->describe(() => {
  let text = CheckSecrets_Values.textOf
  let utf16 = text => text->NodeJs.Buffer.fromStringWithEncoding(NodeJs.StringEncoding.utf16le)
  let latin1 = text => text->NodeJs.Buffer.fromStringWithEncoding(NodeJs.StringEncoding.latin1)
  "UTF-8 is read as it is"->test(() => {
    `KEY=made-up-s\u00e9cret\n`
    ->NodeJs.Buffer.fromString
    ->text
    ->expect
    ->toEqual(Ok(`KEY=made-up-s\u00e9cret\n`))
  })
  "an empty file is a text"->test(() => {
    NodeJs.Buffer.alloc(0)->text->expect->toEqual(Ok(""))
  })
  "Latin-1 with a character outside ASCII is no text, and its line is named"->test(() => {
    `A=1\n# a note\nKEY=made-up-s\u00e9cret\nB=2\n`->latin1->text->expect->toEqual(Error(3))
  })
  "the first such line is the one named"->test(() => {
    `A=1\nKEY=made-up-s\u00e9cret\nB=caf\u00e9\n`->latin1->text->expect->toEqual(Error(2))
  })
  "UTF-16 with a byte order mark is no text, from its first line"->test(() => {
    NodeJs.Buffer.concat([NodeJs.Buffer.fromArray([0xff, 0xfe]), `KEY=${secret}\n`->utf16])
    ->text
    ->expect
    ->toEqual(Error(1))
  })
  // Every byte pair of it is valid UTF-8: a character of ASCII and a NUL.
  "UTF-16 without a byte order mark is no text"->test(() => {
    `KEY=${secret}\n`->utf16->text->expect->toEqual(Error(1))
  })
  "UTF-8 with a NUL byte in it is no text"->test(() => {
    `A=1\nKEY=${secret}\u0000\n`->NodeJs.Buffer.fromString->text->expect->toEqual(Error(2))
  })
  "a last line without a line end is named too"->test(() => {
    `A=1\nKEY=caf\u00e9`->latin1->text->expect->toEqual(Error(2))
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
  // A file that holds the value has its own line ends.
  "a value of several lines with LF and with CRLF line ends"->test(() => {
    ["first-made-up\nsecond-made-up"]
    ->lookedFor
    ->expect
    ->toEqual(["first-made-up\nsecond-made-up", "first-made-up\r\nsecond-made-up"])
  })
  "the same two of a value that has CRLF line ends itself"->test(() => {
    ["first-made-up\r\nsecond-made-up"]
    ->lookedFor
    ->expect
    ->toEqual(["first-made-up\nsecond-made-up", "first-made-up\r\nsecond-made-up"])
  })
  // The parser reads \n inside double quotes as a line end, and leaves a \r before it as
  // it is written.
  // The parser leaves the \r as the two characters it is written with: the value as it
  // is read is looked for beside the two, for a file that has it so.
  "the same two of a value whose line ends the env file has written as \\r\\n, and the value as it is read"->test(
    () => {
      `KEY="first-made-up\\r\\nsecond-made-up"\n`
      ->CheckSecrets_Values.parsedValues
      ->lookedFor
      ->expect
      ->toEqual([
        "first-made-up\nsecond-made-up",
        "first-made-up\r\nsecond-made-up",
        "first-made-up\\r\nsecond-made-up",
      ])
    },
  )
  "a value with the two characters \\r before a line end, in single quotes, as it is read too"->test(
    () => {
      ["first-made-up\\r\nsecond-made-up"]
      ->lookedFor
      ->Array.includes("first-made-up\\r\nsecond-made-up")
      ->expect
      ->toBe(true)
    },
  )
})

"check-secrets, the values of several lines, and how many lines the longest has"->describe(() => {
  let mostLines = CheckSecrets_Values.mostLines
  "one for values of one line"->test(() => {
    [secret, hashed]->mostLines->expect->toBe(1)
  })
  "the lines of the longest one"->test(() => {
    [secret, "a\nb\nc", "a\r\nb"]->mostLines->expect->toBe(3)
  })
  "those of several lines among the values"->test(() => {
    [secret, "a\nb\nc", hashed]->CheckSecrets_Values.ofSeveralLines->expect->toEqual(["a\nb\nc"])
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
  "the name of its variable and its line, for the parser's value, the line's and the shell's"->test(
    () => {
      `PORT=8080\nKEY=${secret}\n`
      ->named
      ->Array.filter(({value}) => value == secret)
      ->expect
      ->toEqual([told("KEY", 2, secret), told("KEY", 2, secret), told("KEY", 2, secret)])
    },
  )
  "the name without export, quotes and a comment"->test(() => {
    `export KEY="${secret}"  # a made-up account\n`
    ->named
    ->expect
    ->toEqual([told("KEY", 1, secret), told("KEY", 1, secret), told("KEY", 1, secret)])
  })
  // The parser's last value and the one it read before it, then the two as they stand in
  // their lines, then the two as a shell reads them.
  "each of two lines that set one variable, by its own line"->test(() => {
    `KEY=first-made-up\nPORT=8080\nKEY=${secret}\n`
    ->named
    ->Array.filter(({name}) => name == Some("KEY"))
    ->expect
    ->toEqual([
      told("KEY", 3, secret),
      told("KEY", 1, "first-made-up"),
      told("KEY", 1, "first-made-up"),
      told("KEY", 3, secret),
      told("KEY", 1, "first-made-up"),
      told("KEY", 3, secret),
    ])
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
  // The parser takes the last line that sets a name, and a line inside a value of several
  // lines sets nothing to it: the line with the same name there is not the line of the
  // value.
  "the line that has the value, not a later line of that name inside a value of several lines"->test(
    () => {
      `KEY=old-value-0001\nOTHER="start\nKEY=inner-value-2\nend"\n`
      ->named
      ->Array.filter(({value}) => value == "old-value-0001" || value == "inner-value-2")
      ->expect
      ->toEqual([
        byLine(1, "old-value-0001"),
        byLine(1, "old-value-0001"),
        byLine(1, "old-value-0001"),
        byLine(3, "inner-value-2"),
        byLine(1, "old-value-0001"),
      ])
    },
  )
  // The parser takes every carriage return out of the text before it reads it.
  "the line of a name that has a lone carriage return in it"->test(() => {
    `PORT=8080\nA\rB=${secret}\n`
    ->named
    ->Array.filter(({value}) => value == secret)
    ->expect
    ->toEqual([byLine(2, secret)])
  })
  // A byte order mark is, to the parser, a part of the first name.
  "the line of the first variable of a file that begins with a byte order mark"->test(() => {
    `\uFEFFKEY=${secret}\nPORT=8080\n`
    ->named
    ->Array.filter(({value}) => value == secret)
    ->expect
    ->toEqual([byLine(1, secret), byLine(1, secret)])
  })
  "no name where what stands before the equals sign is no plain name"->test(() => {
    `"odd" name = ${secret}\n`->named->Array.map(({name}) => name)->expect->toEqual([None])
  })
})

// A line that whatever reads the file takes for a whole line of its own: it is made of
// what the rule lets in, and of nothing else. With one other line in a file, no name of
// the file is told.
"check-secrets, the lines of an env file whose names are told"->describe(() => {
  [
    ("an empty text", ""),
    ("a plain line", "KEY=made-up-0123456789"),
    ("empty lines and comments", "\n\n# a comment with a \" and a \\ and a $(\n#\nKEY=made-up\n"),
    ("export and a space before a name with a value", "export KEY=made-up-0123"),
    ("export before a name with an empty value in quotes", "export KEY=''"),
    ("no value", "KEY="),
    ("no value and a comment", "KEY= # the key of a made-up account"),
    (
      "a comment after the value, with anything in it",
      "KEY=made-up # with a ' and a \" and a \\ in it",
    ),
    ("spaces at the end of a line after a value", "KEY=made-up   "),
    ("an address", "URL=https://app:made-up@example.invalid:8443/a/b%20c"),
    ("what base64 is made of", "KEY=abc+DEF/0123=="),
    ("a tilde inside a value", "KEY=made~up,more"),
    ("single quotes, with spaces in them", "KEY='made up 0123'"),
    ("double quotes, with spaces in them", `KEY="made up, 0123"`),
    ("a comment after a quoted value", `KEY="made-up" # it's a "comment"`),
    ("names that are words of a shell", "while=made-up\nif=1\ndo=2\nexport fi=3\n"),
    ("CRLF line ends", "A=made-up-1\r\nB='made-up-2'\r\n"),
  ]->Array.forEach(((what, text)) =>
    `are told with ${what}`->test(() => text->CheckSecrets_Values.namesTold->expect->toBe(true))
  )
  [
    ("a tab at the end of a line after a value", "KEY=made-up\t"),
    ("a tab before a comment after a value", "KEY=made-up\t# a comment"),
    ("an indent before a name", "  KEY=made-up"),
    ("an indent before a comment", "KEY=made-up\n  # a comment\n"),
    ("a tab before a comment", "\t# a comment\nKEY=made-up\n"),
    ("a line of spaces", "KEY=made-up\n  \nOTHER=made-up-2\n"),
    ("export and a tab", "export\tKEY=made-up"),
    ("export and two spaces", "export  KEY=made-up"),
    ("export before a name without a value", "export KEY="),
    ("a comment that ends with a backslash", "# made-up \\\nKEY=made-up"),
    ("a comment after a value that ends with a backslash", "KEY=made-up # more \\"),
    ("a double quote that is not closed", `KEY="made-up`),
    ("a single quote that is not closed", `KEY='made-up`),
    ("a quote inside a value without quotes", `KEY=made"up`),
    ("a single quote in double quotes", `KEY="made'up"`),
    ("a backslash before the closing double quote", `KEY="made-up\\"`),
    ("a backslash before the closing single quote", `KEY='made-up\\'`),
    ("a backslash in double quotes", `KEY="made\\nup"`),
    ("a second quote after the closing one", `KEY="made"up"`),
    ("text after the closing quote", `KEY="made-up" more`),
    ("a comment directly after the closing quote", `KEY="made-up"#more`),
    ("a backslash in a value without quotes", `KEY=made\\up`),
    ("a backslash at the end of a line", "KEY=made-up\\"),
    ("a backtick", "KEY=`made-up`"),
    ("a backtick in double quotes", "KEY=\"made `up`\""),
    ("$( in a value", "KEY=$(made-up"),
    ("${ that is not closed", "KEY=${NOPE:-made-up"),
    ("a $ in double quotes", `KEY="made $up"`),
    ("a # directly after the equals sign", "KEY=#'made-up"),
    ("a # inside a value", "KEY=made#up-0123456789"),
    ("a here-document", "KEY=made-up<<END"),
    ("a | at the end of the value", "KEY=made-up|"),
    ("&& at the end of the value", "KEY=made-up&&"),
    (";{ at the end of the value", "KEY=made-up;{"),
    ("an address with ? and & in it", "URL=https://example.invalid/a?b=1&c=2"),
    ("a space in a value without quotes", "KEY=made up"),
    ("a space before the equals sign", "KEY =made-up"),
    ("a space after the equals sign", "KEY= made-up"),
    ("a space after the equals sign and nothing else", "KEY= "),
    ("a tab after the equals sign and nothing else", "KEY=\t"),
    ("a tilde at the beginning of a value", "KEY=~made-up"),
    ("a tab in a quoted value", "KEY='made\tup'"),
    ("a letter outside ASCII in a value", "KEY=mäde-up"),
    ("a letter outside ASCII in a comment", "# clé\nKEY=made-up"),
    ("a lone carriage return", "A=made-up-1\rB=made-up-2"),
    ("a byte order mark", "\uFEFFKEY=made-up"),
    ("a line that sets nothing", "made-up-0123456789"),
    ("a name with a dot in it", "my.key=made-up"),
    ("words before the name", "some words KEY=made-up"),
    ("export without a value", "export KEY"),
    ("one such line after plain ones", "A=made-up-1\nB=made-up-2\nmade-up-3\n"),
    ("one such line before plain ones", "made-up-1\nA=made-up-2\n"),
  ]
  ->Array.concat(
    [
      "!",
      "*",
      "?",
      "[",
      "]",
      "{",
      "}",
      "<",
      ">",
      "^",
      ";",
      "(",
      ")",
      "|",
      "&",
      "$",
    ]->Array.map(character => (`a ${character} in a value`, `KEY=made${character}up`)),
  )
  ->Array.forEach(((what, text)) =>
    `are not told with ${what}`->test(
      () => text->CheckSecrets_Values.namesTold->expect->toBe(false),
    )
  )
})

// The rule, tried on the readers themselves and not on a description of them: lines that
// the rule takes for whole (TestLib_EnvTexts.wholeLine, made at random and kept when the
// rule lets them through), each with a line that sets a variable after it, are given to
// the shells of this machine, which are asked to read them and not to run them (-n), to
// Node's parser, and to the pattern of the dotenv package. None may read such a line on
// into the next. A shell that is not installed is not asked.
"check-secrets, a line the rule takes for whole, read by the readers themselves"->describe(() => {
  let lines =
    Array.fromInitializer(~length=400, seed => seed->TestLib_EnvTexts.wholeLine)
    ->Set.fromArray
    ->Set.toArray
  let shells = TestLib_EnvTexts.shells()
  "is made in numbers, and each is a line whose name is told"->test(() => {
    (lines->Array.length > 300, lines->Array.every(CheckSecrets_Values.namesTold))
    ->expect
    ->toEqual((true, true))
  })
  "is asked of a shell at least: bash is on every machine the tests run on"->test(() => {
    shells->Array.includes("bash")->expect->toBe(true)
  })
  shells->Array.forEach(shell =>
    `is not read on into the next line by ${shell}`->test(
      () => {
        lines
        ->Array.filter(line => shell->TestLib_EnvTexts.shellReadsOn(line))
        ->expect
        ->toEqual([])
      },
    )
  )
  "is not read on into the next line by Node's parser"->test(() => {
    lines->Array.filter(TestLib_EnvTexts.nodeReadsOn)->expect->toEqual([])
  })
  "is not read on into the next line by the pattern of the dotenv package"->test(() => {
    lines->Array.filter(TestLib_EnvTexts.dotenvReadsOn)->expect->toEqual([])
  })
  // The other way round: the questions do find a reader that reads on. Each of these
  // lines is one the rule does not take for whole, and one that the reader named with it
  // reads on into the next.
  [
    ("${ that is not closed", "KEY=${NOPE:-abcdefgh", "bash"),
    ("a # after the equals sign and a quote after it", "KEY=#'abcdefgh", "bash"),
    ("a backslash at the end of the line", "KEY=abcdefgh\\", "bash"),
    (";{ at the end of the line", "KEY=abcdefgh;{", "bash"),
    ("a word of the shell before a space and the equals sign", "while = abcdefgh", "bash"),
    ("a quote that is not closed", `KEY="abcdefgh`, "bash"),
    ("a backslash before the closing single quote", "KEY='abcdefgh\\'", "dotenv"),
    ("an empty value and a space", "KEY= ", "node"),
  ]->Array.forEach(((what, line, reader)) =>
    `${reader} does read on from ${what}, which the rule does not take for whole`->test(
      () => {
        (
          line->CheckSecrets_Values.namesTold,
          switch reader {
          | "node" => line->TestLib_EnvTexts.nodeReadsOn
          | "dotenv" => line->TestLib_EnvTexts.dotenvReadsOn
          | shell => shell->TestLib_EnvTexts.shellReadsOn(line)
          },
        )
        ->expect
        ->toEqual((false, true))
      },
    )
  )
})

// What a reader makes of a line can depend on the lines before it: two and three lines
// that the rule takes for whole, one after the other (TestLib_EnvTexts.wholeLines), are
// given to the readers. Node's parser and the pattern of the dotenv package have to read
// of them the variables the rule takes them to set, each with the value that stands in
// its own line, and nothing else; a shell, asked to read and not to run, has to read none
// of the lines on into the next.
"check-secrets, lines the rule takes for whole, one after the other, read by the readers"->describe(
  () => {
    let texts = Array.fromInitializer(~length=3000, seed => seed->TestLib_EnvTexts.wholeLines)
    let shells = TestLib_EnvTexts.shells()
    "are texts whose names are told, in twos and threes, most of which set a variable"->test(() => {
      (
        texts->Array.every(lines => `${lines->Array.join("\n")}\n`->CheckSecrets_Values.namesTold),
        texts->Array.filter(lines => lines->Array.length == 2)->Array.length,
        texts->Array.filter(lines => lines->TestLib_EnvTexts.assumed != [])->Array.length > 2000,
      )
      ->expect
      ->toEqual((true, 1500, true))
    })
    "are read by Node's parser as the variables and the values the rule takes them for"->test(
      () => {
        texts
        ->Array.filter(
          lines => lines->TestLib_EnvTexts.nodeReads != lines->TestLib_EnvTexts.assumed,
        )
        ->expect
        ->toEqual([])
      },
    )
    "are read by the pattern of the dotenv package as the same"->test(() => {
      texts
      ->Array.filter(
        lines => lines->TestLib_EnvTexts.dotenvReads != lines->TestLib_EnvTexts.assumed,
      )
      ->expect
      ->toEqual([])
    })
    shells->Array.forEach(shell =>
      `are read by ${shell} line by line, none on into the next`->test(
        () => {
          texts
          ->Array.slice(~start=0, ~end=120)
          ->Array.filter(lines => shell->TestLib_EnvTexts.shellReadsOnAmong(lines))
          ->expect
          ->toEqual([])
        },
      )
    )
    // The other way round: what Node's parser makes of a comment depends on the lines
    // before it, and the question finds that. The second line is one the rule does not
    // take for whole.
    [
      (
        "an indented comment after a quoted value",
        [`A="1"`, `  # OLD="first-part`, "PieceSe=moretext123", `# end"`],
      ),
      ("an indented comment after a comment", ["# a comment", "  # OLD= ", "PieceSe=moretext123"]),
      ("export and a tab", ["export\tKEY=made-up"]),
      ("export before a name without a value", ["export KEY="]),
    ]->Array.forEach(((what, lines)) =>
      `Node's parser does read ${what} otherwise, and the rule does not take it for whole`->test(
        () => {
          (
            `${lines->Array.join("\n")}\n`->CheckSecrets_Values.namesTold,
            lines->TestLib_EnvTexts.nodeReads == lines->TestLib_EnvTexts.assumed,
          )
          ->expect
          ->toEqual((false, false))
        },
      )
    )
  },
)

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
          ->CheckSecrets_Values.parsedValues
          ->Array.concat(text->CheckSecrets_Values.rawValues)
          ->Array.concat(text->CheckSecrets_Values.shellValues)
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
