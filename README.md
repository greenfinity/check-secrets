# check-secrets

A command that answers one question about a git repository: **is a value of its git-ignored env files in what is about to be committed or pushed?**

It reads what is not committed of the env files of the repository (`.env`, `.env.local`, …, at its root and in every folder below it; in a linked worktree those of the main worktree as well), and looks for each of their values, as it stands, in the staged changes, in the tracked files, or in the changes and messages of a range of commits. It answers "yes" or "no" in its first line. Below a "yes" it says which value is meant, by the env file and the variable that has it, and where the value is: the file and the line, or the commit. It never prints a value or the line that holds one. When it could not look, it says so and never answers "no". Where it looks and can still miss a value is said below, under "What it does not find" and "Limits of this version": read them before a "no" is relied on.

It needs no list of patterns and knows no provider's key format: what it looks for is what the repository itself keeps secret.

git can put the question itself, before every commit and before every push: the package has a command for the hooks and one that writes the hook files of a project ("Hooks").

## What it looks for

- **Which files:** `.env` and every `.env.*` (`.env.local`, `.env.development`, `.env.test.local`, …), at the root of the repository and in every folder below it: the packages of a monorepo, a service beside them. `.env.example` is never one of them, and a folder is none, whatever its name (a Python virtualenv called `.env`).
- **How much of each:** what is not committed on purpose.
  - An env file that is **not committed** is read whole: one git ignores, where a repository keeps its secrets; one that is only untracked; one that is staged for its first commit, or marked to be added (`git add -N`). An env file on its way into a commit is the very thing to stop.
  - An env file that is **tracked although a rule ignores it** (`git add -f`) is read whole too, committed or not, in every mode: it was added against the rule, which is a mistake by definition.
  - An env file that is **committed and that no rule ignores** holds no secret as it is committed: a repository that commits `.env.development`, `.env.production` or `.env.test` on purpose has their values in the tracked files by definition. Of such a file only the values are read that its committed version, the one of `HEAD`, does not have: a key that was filled in on disk, or staged, in the place of a placeholder. An answer names it as `.env (its changes)`. With no such value, it is not read at all. Whether the file was changed is not asked of git, which can be told to take a file for unchanged (`git update-index --skip-worktree`, the usual way to keep a filled-in placeholder out of `git status`): the values on disk are always compared with the committed ones. The committed version is read as git stores it. So of a file that git stores through a filter (encrypted in the repository, plain on disk) the plain values are looked for: a reader of the repository has the stored text only. And of a committed link the values of the file it leads to are looked for: what is committed is where the link leads.
  - Of a file git tracks, the version on disk and the staged one are both read: a commit takes the staged one, whatever the file was changed to since.
  - **Left out of every env file** are the values that an env file committed on purpose has in `HEAD`: they are published, in the repository for all to see, and no secret in whichever env file they stand as well. A `.env.local` that repeats a setting of the committed `.env.development` holds no secret in it; nor does a committed link to a committed env file. An env file that is tracked although a rule ignores it publishes nothing, and neither does a value that is only staged. A value is one that such a file has when any of the readings below gives it of the file ("How a file is read"): the parser's, the text of a line, a shell's. And a value of several lines is the same value with LF and with CRLF line ends: git checks a file out with other line ends than it stores.
- **In a folder git ignores as a whole** (`node_modules`, the output of a build, the folder of a tool): the env files directly in it are read (`.a-tool/.env.production.local`), and nothing deeper. git names such a folder once and does not walk through it, and neither does the check: what is deeper in it was installed or built. A file found this way that has nothing but published values, the copy a build made of a committed env file, is not named as read. A folder that is a repository of its own is not looked into, ignored or not: a submodule, a clone, another worktree (it has a `.git`).
- **A named pipe:** an `.env` that a tool keeps as a pipe is read at the root of the repository, and of the main worktree. git lists no pipe, so below the root one is not found ("Limits of this version").
- **In a linked worktree** (`git worktree add`): the env files of the main worktree as well, by the same rule. A linked worktree is a second checkout of the tracked files only, and has no git-ignored file until somebody puts one there; the secrets a commit made there could carry are in the main worktree. What is looked at, the staged changes, the tracked files or the commits, is the linked worktree's own. If it has env files itself, they are read too. What is committed of an env file of the main worktree is what the main worktree's own `HEAD` has, the commit that is checked out there, and not the one of the linked worktree.
- **Which values:** the value of every variable of each file, whatever its name, when it is 8 characters or longer. A shorter value (a port, a flag) is no secret and is everywhere.
- **How a file is read:** three times, and all that the three readings give is looked for.
  - With Node's own parser of env files (`util.parseEnv`): comments, `export`, quotes, spaces around `=`, CRLF line ends, a quoted value of several lines and `\n` inside double quotes are understood. Of a variable that is set twice (a key that was replaced, the old one left above the new) every value is read, not the last alone.
  - Line by line: the text after the `=` as it stands in a line that sets a variable, which is what is between the quotes of a quoted value, or else the text up to a comment (a `#` that starts it or follows a space). So a value with a `#` inside it (`NAME=abc#def`) is looked for whole, where the parser cuts it at the `#`.
  - As a shell that sources the file reads it, for what a reading without a shell can tell: the value of a variable that the shell is left with. That is each command of a line (`NAME=value; OTHER=1`, and after a `&&` or a `||`, a `then`, a `do`, an `else` or a `{`), each word of it that sets a variable (`A=first B=second`, also after `export`, `declare`, `typeset`, `readonly` and `local`, and before a redirection), with quotes and backslashes read as the shell reads them (`$"…"` and `$'…'` too), and a `#` that starts a comment only where a word starts (`NAME=#abc` is the value `#abc`). What that reading does not follow is under "What it does not find".

  A comment is never looked for: `NAME=# a note about the value` sets nothing, for any of the three.
- **A `;` or a space in an unquoted value can cut it.** The shell's reading has a cost: an unquoted value with a `;`, a `&&` or a `||` in it is, for the shell, several commands, and one whose words each set a variable is several settings; their parts are looked for beside the whole. `TYPE=application/json; charset=utf-8` makes `application/json` a value that is looked for; an unquoted connection string (`NAME=Server=…;Database=…;Password=…`) each of its parts of 8 characters or more; and `DSN=host=localhost port=5432 dbname=development user=postgres` makes `host=localhost`, `development` and `postgres` such values, as `LABELS=environment=production team=platform` makes `environment=production` and `platform`. Such a part can be in many files that hold no secret, and the check then answers "yes" to ordinary commits. Putting the value in quotes ends it: what is between quotes is one value.
- **In which encoding:** UTF-8, with or without a byte order mark. Of an env file on disk that is not valid UTF-8, or that holds NUL bytes (as a file in UTF-16 does), the values cannot be told as the bytes they are in another file: the check says that it could not look, names the file and the first line that has such bytes, and ends with 2. That holds for every env file that is read from disk, wherever it is ("Limits of this version"). The versions git has of a tracked env file, the staged one and the committed one, are read as the text their bytes give, whatever they are: they are not a person's to save otherwise before the next commit, and git may store an env file through a filter, encrypted. What is no UTF-8 in such a version gives a value that is in no file: nothing is left out for it, and nothing is found. One such version stops the run all the same: a staged version that is no UTF-8 text, that the last commit does not have, and that git stores through no filter. A commit would take it, and its values cannot be told: the file is to be staged again once it is saved as UTF-8.
- **Where:** in the repository of the working directory, from whichever of its folders the command is run. Each value is looked for as the run of bytes it is in UTF-8, in what git shows of the staged changes or of the commits (a diff, in which a file git takes for binary is shown as text and a renamed file whole), or in the tracked files as they are on disk. What git shows there is asked of it by the check, thing by thing: it does not depend on the git configuration of the person who runs the check.
- **A value of several lines** (a quoted value with line ends in it, a key between its first and last line) is looked for whole: as it is read, and with LF and with CRLF line ends. In a tracked file it is found as it stands. A diff has a mark before every line, so there it is looked for in the two files the diff is of: in the added and the unchanged lines, which are the new file, and in the removed and the unchanged lines, the old one. For that the check asks git a second time, for a diff with as many unchanged lines around a change as put the longest value whole on a side (one less than its lines), so that a value which a change of one line made whole is found too. A value of one line is not looked for in that wider diff, only in the one with git's own three unchanged lines around a change.

## What it does not find

- A value that is not there as it stands in the env file, byte for byte: one split across lines, or encoded (base64, URL-encoded, escaped, compressed). A "no" is about the plain value only. Of a value of several lines that is the whole value: a part of it is not found, nor the value with its lines indented or wrapped otherwise.
- A secret that is in no env file: a key that is only exported in the shell, or one the repository never had.
- What only a shell can tell of a file it sources. The shell's reading here is no shell: it does not put anything in the place of a `$` or of a backtick (the value is looked for with them as they are written, and nothing is read of `: "${NAME:=value}"`); it does not follow a single `&` or `|`, where the shell ends a command too (an address with a `&` in it is one value for the parser, and is looked for as that); it does not put together `NAME=one; NAME+=two`; it reads the lines of a here-document as commands; and it reads nothing after a quote that is not closed. Nor is the first word of `NAME=one two` looked for: for the shell that is the command `two`, run with `NAME` set for it alone, and what is looked for is the parser's value, `one two`.
- The name of a tracked file with `--tree`, which reads what is in the files. The staged changes and `--commits` show the names of the files they change, and a value that is a part of such a name is found there, unless it has a `"` or a `\` in it, which git writes otherwise in a name.
- A value of an env file whose lines end with a CR alone: the parser reads such a file as one line.
- Anything where the env files are not: on a machine without them (a CI runner, a fresh clone) there is nothing to look for, and the command says "nothing was looked for". The check belongs where the secrets are: on the machine of the person who commits and pushes.

## Limits of this version

Cases in which the check looks, answers "no" or "nothing was looked for", and a value is there all the same; and some in which its "yes" stands in the way.

- **An env file deeper inside a folder that git ignores as a whole** is not read. Directly in such a folder it is (`.a-tool/.env.production.local`); one folder down (`.a-tool/output/.env`) it is out of the check's sight, and a "no" says nothing of its values. Ignored by a rule that names the files and not the folder (`.a-tool/**/.env*`), it is read at any depth. A folder ignored as a whole that cannot be opened (the data of a container, owned by another user) is passed over.
- **An env file that is a named pipe, below the root**, is not found: git does not list a pipe, and only the root of the repository, and of the main worktree, is looked into for one.
- **What is committed of an env file that no rule ignores is not looked for, in any mode.** Such a file is taken for one that is committed on purpose, and the values of its committed version, the one of `HEAD`, for no secrets. 0.1.0 read every env file whole. What that means, mode by mode:
  - *The staged changes:* looked for is what is not committed yet. A new env file is read whole, and of a committed one the values its committed version does not have, so the commit that would bring in the file, or a key filled into it, is answered "yes". A staged change that copies a value the committed version already has is answered "no".
  - *`--tree`:* an env file that was committed by mistake is not told of any more, where no rule ignores it.
  - *`--commits`:* a commit that brought such a file in, or put a key into one, past the hook (`--no-verify`, or no hook at all) is not told of before the push: once it is made, its values are the committed ones.

  What keeps the last two a "yes" is a rule that ignores the file: an env file that is tracked although a rule ignores it is read whole, in every mode. And the values such a committed file has in `HEAD` are looked for of no env file: a git-ignored env file that holds the same value is answered "no" for it.
- **`--tree` is a standing "yes" for a committed env file that is plain on disk only** (stored through a filter, marked to be skipped with a key filled in, a link to a file outside the repository): `--tree` reads the tracked files from disk, the env file among them, and the values that are not committed are in it.
- **A linked worktree whose main worktree cannot be read.** Of a bare repository, which has no main worktree, only the linked worktree's own env files are read: where the secrets of such a repository are, the check cannot know. Where git cannot say which folder the main worktree is (a repository made with `git init --separate-git-dir`), the check says "could not look" in every linked worktree, and ends with 2.
- **The commit that brings an env file in, or a new value into a committed one, is answered "yes".** An env file that is staged for its first commit is not committed yet, and is read, in the version that is staged and in the one on disk. That stops the commit of a `.env.local` that was added by mistake; it also stops the one commit that adds a `.env.production` on purpose. In the same way the commit that changes a value of a committed env file on purpose is stopped (`.env.production (its changes)`): the new value is not committed yet. And so is the commit that ends a merge by hand (`git commit`, `git merge --continue`) when the other branch brought an env file in or changed a value of one, a `git cherry-pick --continue` of such a commit, and a `git commit` made while a rebase is stopped (`git rebase --continue` runs no pre-commit hook). Each needs `git commit --no-verify`. From the next commit on the values are committed, and are not read. A committed env file that is renamed and nothing else (`git mv`, the staged file byte for byte the committed one) is no new file.
- **The places of a "yes" are read out of git's own form of a diff and of a commit, line by line.** The second look asks git for that form (the marks before the name of a file; the fuller form of a commit, with its notes; a merge compared with each of its parents), whatever the configuration says of them. What the search finds otherwise than in one line of that form is told without a place: a value of several lines in a change or in a message, which the search reads as it stands in the file and the second look behind the marks and the indent git writes; and a value in the bytes a commit holds of its message where git reads another text of them ("The three modes"). A value in anything else git writes that is no line of a file is told as `outside the lines of a file, in what git writes of the changes`.
- **A value of several lines, every line of which sets a variable by itself, is a file of so many variables** to every reader, and to the check: the names before the `=` of its lines are told as the names of variables. No rule can tell such a value from the variables it looks like. One line of it that sets nothing, as a pasted key has, and no name of the file is told.
- **The names of an env file are told for all of its lines or for none, and for many files it is none.** A line is taken for a whole line of its own only when it is made of what no reader reads as anything but itself ("What a name is, and when it is told"). One value with a `$`, a `?`, a `&`, a `!`, a quote or a backslash in it, one value of several lines, one space beside a `=`, one indented line, one name with a dot in it, one letter outside ASCII in a comment, and every value of that file is told by the number of its line.
- **With `GIT_TRACE=1`**, or another setting that makes git write to its standard error, every run says "could not look": a word of git there is taken for a list that is not whole.
- **A tracked env file that git or the check cannot read as a file** makes every run say "could not look", until what is in its place is staged: one whose name has a line end in it, a submodule whose folder has the name of an env file, a tracked `p/.env` whose folder `p` was replaced on disk by a file or a link.
- **Any file with the name of an env file that is no UTF-8 text makes every run say "could not look"**, as long as it is on disk where the check reads: tracked or not, in the root, in a folder below it or directly in a folder git ignores as a whole, and in the main worktree for every linked one. That is an env file in another encoding, which can be saved as UTF-8; it is also a file that only has the name: the swap file an editor keeps beside an open `.env` (`.env.swp`), an encrypted `.env.age`, a database `.env.db`. Until the file is gone or renamed, no commit gets an answer.
- **A value that a committed env file has in one form is left out in every form.** What an env file committed on purpose publishes is each value any of the three readings gives of it, so that a git-ignored env file that has the same value is answered "no" for it. The readings give more than the values a person sees in the file: a word of an unquoted value whose words each set something (`DSN=host=db password=…` gives `…` by itself), a value without its backslashes (`A=one\ two` gives `one two`), a value that begins with a `#`. A git-ignored env file that has such a piece as a value of its own, a secret, is not looked for it.
- **A value of several lines near a staged change is a "yes" though no changed line is in it.** For the values of several lines git is asked for more unchanged lines around each change, as many as the longest of those values has lines less one, and every such value that stands whole in those lines is found. A value of one line is found within git's own three lines of a change, as before.
- **A hook of the main working tree that changes into another repository inside it** (a clone kept in the tree, a submodule) before it runs the check **is answered for that inner repository**: for a plain `git commit` or `git push`, and for `git --work-tree=<path> commit`, which names the repository to its hook as `.git`, nothing in the hook's environment names the outer one. With no env file in the inner repository that is "nothing was looked for", and the commit goes through. ("Using it in a repository" says when the check can tell.)
- **A repository kept apart from its working tree** (`git --git-dir=… --work-tree=…`, with nothing in the tree that leads to the repository): where the top of the tree is, the check tells by the files of the index ("Using it in a repository"), and that has a price and a hole.
  - *Ordinary commits that get "could not look":* those with no file of the index to tell by. The first commit of all when it adds nothing (`--allow-empty`), a commit that takes every file out, a commit made while the only tracked files are changed and not staged, a sparse checkout with nothing checked out; with `core.ignoreStat` set to `true`, every commit, since git then marks the files as not to be looked at. And a top that has, in the folder above it, a hard link of a tracked file at the same path. And a top below a folder that cannot be opened, when that folder's name is the first part of a tracked file's path (git cannot look at the path there). And every commit of such a repository whose working tree is inside the working tree of another repository. The way out of each is to name the working tree by an absolute path, as said there.
  - *A folder below the top that is taken for the top:* one in which git was run with the same environment (a `git status` or `git add` of the hook after it changed folder) and found, at the paths of the index, files with the same content as every tracked file that is still unchanged at the top; or a hook that has changed into a folder that is not below the top at all and has such files. The check then reads the env files of that folder, and can answer "no".
- **The commit that takes a value out is answered "yes" too.** The staged changes and `--commits` are searched as whole diffs: the added lines, the removed lines, and the unchanged lines around a change. With the check in a pre-commit hook, the commit that removes a value from a tracked file is stopped, and needs `git commit --no-verify`. The value stays in the history all the same: it has to be considered leaked, and replaced where it came from.

## The three modes

```sh
check-secrets                    # the staged changes: before every commit
check-secrets --tree             # every tracked file as it is on disk, and the staged changes
check-secrets --commits A..B     # the changes and the messages of these commits, e.g. origin/main..HEAD: before a push
```

`--commits` takes one range, as `git log` reads it, and looks in those commits at what git's own form of a commit shows: the name of the commit, the names and addresses of who made it, its message, its notes and its changes. A message, and the names and addresses with it, are looked at twice: as the text git reads in the encoding the commit names, and as the bytes the commit holds, since a commit can name one encoding and hold another. The names of a commit's tree and of its parents are not looked at, nor the times it was made at, nor a signature: an env file that holds the name of a deployed commit does not stop the push of the commits made on top of it. A merge commit is compared with each of its parents, so what the merge itself brought is seen, and the changes of a root commit are shown. A value that one commit of the range added and a later one took out is still a "yes": it is in the history that would be pushed. So is a value in a commit that the repository shows otherwise than it is, by a replace ref or by a graft: the commits are read as they are, and as they would be pushed.

None of this is left to the git configuration of the person who runs the check, of the repository or of the environment (`format.pretty`, `log.showRoot`, `log.diffMerges`, `i18n.logOutputEncoding`, `i18n.commitEncoding`, `core.quotePath`, `diff.external`, `diff.renames`, `diff.context`, `diff.relative`, `diff.suppressBlankEmpty`, the colours, the diff drivers of the attributes, `GIT_EXTERNAL_DIFF`, `GIT_DIFF_OPTS`): the check asks git for each of these things itself, in the three modes.

## The three answers

| Exit | Answer | The line it prints (of a "yes": the first) |
| --- | --- | --- |
| 0 | **no**: the values were looked for and none is there | `no: no value of .env.local is in the staged changes` |
| 0 | **nothing was looked for**: there is no such env file, or no value of 8 characters in any, or none that is not committed in an env file | `nothing was looked for: there is no .env or .env.* to read in <root> (.env.example is not read, nor what is committed of an env file that no rule ignores)` |
| 1 | **yes**: a value is there | `yes: a value of .env.local is in the staged changes. Do not commit or push it; take it out first.` |
| 2 | **it could not look**: git failed (a wrong range, not a repository) or could not open a folder, a file could not be read, an env file is not UTF-8 text, the top of the working tree or the main worktree of a linked worktree was not found, the arguments are wrong, or the check itself could not run | `check-secrets: could not look: <why>` (on the standard error) |

The line names the env files that were read, by their paths from the root of the repository, and never a value:

```text
no: no value of .env.local, service/.env, web/packages/site/.env.local is in the staged changes
```

A committed env file of which only the changes were read is named as that:

```text
yes: a value of .env (its changes) is in the staged changes. Do not commit or push it; take it out first.
```

In a linked worktree it says whose they are, and where the main worktree is:

```text
no: no value of .env.local, web/packages/site/.env.local of the main worktree (/home/me/project) is in the staged changes
no: no value of .env.test.local of this worktree and .env.local of the main worktree (/home/me/project) is in the staged changes
```

## What a "yes" tells

The first line of a "yes" and its exit are the answer, and are what they were in 0.1.0: whatever reads them can leave the rest unread. Below the first line, on the standard output, a "yes" says which value is meant and where it is, so that it can be taken out. A "no", "nothing was looked for" and "could not look" are one line, as before.

The staged changes:

```text
yes: a value of .env.local, service/.env is in the staged changes. Do not commit or push it; take it out first.
  the value of API_KEY, OLD_API_KEY in .env.local, of SERVICE_KEY in service/.env:
    staged: config/settings.js, lines 12, 40
    staged: docs/setup.md, line 7, not changed: git shows it beside a change
  the value of DATABASE_URL in service/.env:
    staged: docker-compose.yml, line 9 of the version before: the change takes it out
```

The tracked files, with `--tree`:

```text
yes: a value of .env.local is in the tracked files and the staged changes. Do not commit or push it; take it out first.
  the value of API_KEY in .env.local:
    config/settings.js, lines 12, 40
    docs/a folder/setup notes [draft].md, line 7
    test/fixtures/responses.json, lines 3, 18, 33, 48, 63, 78, 93
    and 31 more
```

A range of commits, with `--commits origin/main..HEAD`:

```text
yes: a value of .env.local is in the 14 commits of origin/main..HEAD. Do not commit or push it; take it out first.
  the value of API_KEY in .env.local:
    commit 1a2b3c4: its message
    commit 1a2b3c4: config/settings.js, line 12
    and 3 other commits of the range
```

- **Which value:** one entry for each value that the search found, `the value of <variable> in <env file>`, and none for a value it did not find. The env file is named as on the first line: by its path from the root, `.env (its changes)` for a committed one of which the changes were read, and `.env.local of the main worktree` in a linked worktree (where the main worktree is, the first line says). A value that several variables or several env files have is named once, with all of them, and its places are listed once. Two values are two entries, each with its own places, also when one variable has both: a key that is set twice in a file, an old one and a new one, is told apart by the lines that set it (`the value of API_KEY (line 3) in .env.local`), and a tracked env file that has one value on disk and another one staged by that (`the value of API_KEY (the staged file) in .env`). Only what the readings of one line give in more than one way ("How a file is read": the parser's value, the text of the line, the shell's) is one entry, and so is a value of several lines in its two forms, with LF and with CRLF line ends. The values come in the order of the env files on the first line, those of one file by the names of their variables.
- **What a name is, and when it is told:** the name of a variable is what stands before the `=` of the line that sets the value. It is told only for an env file in which no line can be a piece of a value that is taken for a name. A value of several lines has such pieces: a line of it that looks like one that sets a variable. And where a value ends is not read the same by all that read an env file: Node's parser, the shells that source it, the dotenv packages. One ends a value at the end of its line where another reads on: from a quote that is not closed, a backslash, a `${`, a `#` that is no comment to it, and from more than can be listed. So the check lists nothing that makes a reader go on. It says what a line may be made of, and takes every other line for one that some reader may read past:
  - nothing at all, or a comment: `#` as the first character of the line, printable ASCII after it, and no backslash at its end;
  - or a name of letters, digits and `_`, directly followed by `=` and by a value that is
    - empty,
    - or without quotes and made only of letters, digits and `_ . - / : @ + = , % ~` (the `~` not as its first character),
    - or in single or in double quotes and made only of those and of spaces;

    and after it nothing, or such a comment after a space. Spaces may end the line after a value that is not empty, and not after an empty one. The name is the first thing in its line; `export` and one space may stand before a name whose value is not empty.

  Each character that is let in is one that the values of env files are full of (names, numbers, paths, addresses, a host with its port, what base64 and a percent sign encode), and none of them is read by a shell, by Node's parser or by a dotenv pattern as anything but itself: none opens or closes anything, none escapes, none joins a line to the next. Left out is whatever does, to some reader, or could: a quote inside a value, a backslash, `$`, a backtick, `#` in a value, `;` `|` `&`, every bracket, `<` `>`, `*` `?` `!` `^`, a `~` at the beginning, a space outside quotes or beside the `=`, and every character that is not printable ASCII (a tab in a value, a lone carriage return, a byte order mark). Left out as well is what one reader or another was found to read otherwise than the line stands: a space or a tab before a comment or before a name, and a line of spaces only (after a comment or a quoted value Node's parser takes an indented comment for a name, and the lines after it for its value); `export` and a tab, and `export` before a name without a value (Node's parser takes `export` for a part of the name); `KEY=` and a space (it takes the next line for the value); a tab after a value (a Node of some time ago, 22.12, reads it as a part of the value); a comment that ends with a backslash (make carries it on into the next line). When every line of the file is such a line, the names of its variables are told. When one line is not, no name of that file is told, of the lines before that line either, and each value of the file is told by the number of its line: `the value of line 7 in .env.local`. **That is the price of the rule, and it is paid often:** one value with a `$`, a `?`, a `&` or a `!` in it (a password, an address with a query), one value of several lines, one space beside a `=`, one indented line, and all values of that file are told by their lines and none by its name. The rule is tried on the readers themselves and not on a description of them: the tests ask bash, dash and zsh (to read, not to run), Node's parser and the pattern of the dotenv package what they make of lines that the rule takes for whole, of such lines one by one and of two and three of them one after the other, since what a reader makes of a line can depend on the lines before it. The text of a line of an env file is never shown.
- **Where, in the tracked files:** the path of the file from the root, and the numbers of its lines, counted from 1. A value of several lines is told by the line it starts in.
- **Where, in the staged changes:** `staged:`, the path, and the number of the line in the staged version of the file. The staged changes are looked at as git shows them, a diff, and all of it counts ("Limits of this version"), so a place can also be a line that the change leaves as it is and git shows beside it (`not changed: git shows it beside a change`, or `a line above line 7, not changed: git shows it as the heading of a change`), or a line that the change takes out, numbered in the committed version (`line 9 of the version before: the change takes it out`). With `--tree` the places in the tracked files come first, then those in the staged changes.
- **Where, in a range of commits:** the first commit of the range that has the value, by its short name, with the places in it; and how many other commits of the range have it, counted and not listed. *A commit has a value* when the value is in what `git log` shows of that commit, which is what the mode looks at: its message (`its message`), its notes (`its notes`) and the lines above them (`the lines above its message (the author, the date)`), the lines it adds, the lines it takes out, and the unchanged lines git shows beside a change. It is not asked whether the files of the commit, its tree, hold the value. *The first* is the first in the order `git log --reverse --topo-order` gives the commits of the range, the oldest first and none before a commit it was made of, whatever their dates: when a commit of the range brought the value in, it is that one, and the history is to be rewritten from there. A merge is one commit, though git shows it once for each of its parents.
- **How many places:** of each value the first 10, a place being one line of one file, the name of one file, or the message of a commit; then one line that counts the others (`and 31 more`; of a range of commits `and 31 more in commit 1a2b3c4`, the places being those of the first commit). The lines of one file that are of one kind are written in one line of the output, and so are the names of files that follow each other (`the names of 3 files, which are not shown`). The order is that of the reading: the tracked files in the order of their paths, as git lists them, then the staged changes; a diff from its top. Every place is counted for the answer as before: the bound is on what is listed. A merge is shown by git once for each of its parents: where a merge is the first commit that has a value, a place of it is listed once, and past the ten that are listed it can be counted once for each parent.
- **A value that was found is never left out.** The places are taken down in a second look at what the search read, and that look asks git for a form it can read the places out of. Where the search found a value in something the second look does not read as the search does (a value of several lines in a change or in a message; a message in the bytes the commit holds), the value is told all the same, with one line in the place of its places: `where it is could not be told: the second look, which names the places, did not find it`.
- **What is never shown:** a value of its own accord, whole or in part, its length, or anything made of it; the text of a line of an env file; the line of a tracked file, of a diff or of a message that holds a value; a word of git's about a failure, which can have a name or a part of a value in it. What the lines show beside their own words are names: of env files, as the first line has them, of variables, of tracked files, of commits. A name is shown only when it is known that showing it publishes nothing; whenever that cannot be told, it is not shown. What a name can give away is a piece of a value, so the question is the same for every name: **does it have something in common with a value that is looked for**, whichever value? In common is a run of 8 characters or more that stands in the name and in the value, anywhere in either: with `DATABASE_URL=postgres://app:<password>@db.example/x` in an env file, a file named after the password has. 8 is the length from which a value is looked for at all; a name shorter than that, a new file `api`, has nothing in common with any value. What counts, exactly:
  - **Capitals and small letters are the same:** a file named after the password in small letters has it in common.
  - **The run is unbroken, and 8 characters long:** a name with the first 7 characters of a value is shown, and so is one that has the value with a `/`, a `-` or anything else in the middle of it. The comparison is of the characters as they stand: nothing is joined across what separates them, and a value that is cut in pieces is not found in a name, as it is not found in a file.
  - **It is any 8 characters, a common word among them.** With `DATABASE_URL=postgres://db.example/shop_production` in an env file, a new file `src/production.js` or `docs/postgres-setup.md` is `a file whose name is not shown`, though it has nothing to do with the address: `production` and `postgres` are runs of the value. The line still names the variable whose value the name has something in common with, and the number of the line in the file. A file that is committed already is shown by its name whatever it has in common ("A name that has something in common" below), so this is about new files only.

  - **The name of a variable** comes from an env file, of which nothing is public. It is shown when it has nothing in common with a value. Otherwise the value is told by the number of its line.
  - **The name of a file is shown when it has nothing in common with a value.**
  - **A name that has something in common with a value is shown only when git says that a file of exactly that name is committed already, outside what is looked at:** in the last commit, for the staged changes and the tracked files; in a commit the range begins after, for a range of commits. That name is in the repository for all who have the repository to see: showing it publishes nothing, and a setting that is no secret (`UPLOADS=public/uploads`, a host, the name of a database or of a package) is in the names of the very files to look at. The lines never say that a value is in a name they show, nor which part of the name that would be. So a file that was committed under the name of a key is shown by that name: the value is then in the output as it is in the repository, and nothing marks it. Whether the commit is pushed is not asked, as it is not asked of an env file.
  - **Whenever git does not say so, such a name is not shown:** a file the staged changes or a commit of the range brought in, also an empty one; a tracked file the last commit does not have (`git add`, `git add -N`); a file of a merge that is not finished; a file inside a submodule; a range that goes back to the first commit of all; a name with a line end in it, which git cannot be asked for; a git that fails. The question is put to git for the very name. It is not answered from what a diff or a log shows of the file, which depends on the file and on the configuration. The line then says why, and nothing of the name: `a file whose name is not shown: it is not committed already, and has 8 characters or more in common with the value of UPLOADS in .env.local`. This goes by whether the name is committed, not by how much of the name the value is.
  - **Never shown is a name in which the value that is reported was found.** In the staged changes and in commits the names of the files are looked at as well, and a value in one is told as `the name of a file, which is not shown`.
  - **The short name of a commit** is shown when the whole name of the commit, which the short one is the beginning of, has nothing in common with a value: an env file that has the name of a commit as a value gets `a commit whose name is not shown`.

  A character in a name that would end the line (a line end, a tab) is shown as `?`.
- **The answer does not wait for these lines, and what goes wrong with them does not change it.** The first line is printed when the search has ended, as before. Only after a "yes" the same files, changes or commits are read a second time to take down the places. What holds from the "yes" on, exactly:
  - The exit stays 1 when the second look fails or stops before its end (a git that cannot be run again, a file that cannot be read, a line too long to keep, anything that is thrown): one line says so in the check's own words (`which value, and where, could not be told: the second look failed`, or after the places it has `not every place may be named: the second look did not get to its end`).
  - The exit stays 1 when the output is closed before the lines are written, by a reader that took the first line or none: nothing more is written, and nothing is said of it.
  - What the second look keeps does not grow with what it reads, in any of the three modes: ten places of each value, and numbers. A tracked file or a commit with millions of lines that hold a value is counted, not kept.
  - **The exit is not 1 when the check is ended from outside before it has come to its end:** by a signal (an interrupt from the keyboard, a `TERM`, a hangup) or by the system for want of memory. A check that was killed has not answered, whatever it had printed: the command says `could not look` and exits with 2, or ends by the signal itself when the signal was sent to the command as well, as the keyboard does. It never exits with 0 then.

  A "no" costs nothing of this; a "yes" reads twice.
- **Where this output belongs:** in a terminal. The lines of a "yes" hold no value, but they name the env files of a repository, the variables in them and the place where one got out: that is nothing for a public log. A CI job that runs the check on a public repository should keep these lines out of its log, and show the first line only (`check-secrets --commits "$BASE..$HEAD" | head -n 1`, with the exit of the check kept: `set -o pipefail`).

A check that did not run must not reassure. So the command starts the check in a process of its own and takes only a status the check itself gives for an answer: when node could not load the check, when something was thrown, when the process ended without an answer or was ended by a signal, the command says "could not look" and exits with 2. Exit 0 always means that the check ran to its end.

Before the package is installed there is no command at all, and what the package manager says then is no answer of the check: yarn, for one, ends with 1 in a project that is not installed, and prints no "yes".

## Using it in a repository

It needs Node 22 or later, and git. `--commits` needs git 2.31 or later: of an older git it asks for what that git does not know, and says that it could not look (seen with git 2.20.1 and 2.30.2). The staged changes and `--tree` are answered by those two older versions as well.

The package is published to the Greenfinity registry, `npm.greenfinity.hu`, where it is readable without a key. Map the scope to the registry: with yarn, in `.yarnrc.yml`:

```yaml
npmScopes:
  greenfinity:
    npmRegistryServer: "https://npm.greenfinity.hu"
```

or with npm or pnpm, in `.npmrc`:

```ini
@greenfinity:registry=https://npm.greenfinity.hu
```

Add it as a dev dependency:

```sh
yarn add --dev @greenfinity/check-secrets
```

and give it a script in `package.json`:

```json
{
  "scripts": {
    "check-secrets": "check-secrets"
  }
}
```

Then, from anywhere in the repository:

```sh
yarn check-secrets                               # before every commit
yarn check-secrets --tree                        # the whole working tree
yarn check-secrets --commits origin/main..HEAD   # before a push
```

The package holds its compiled files: the command runs after the install, with no ReScript build and no compiler in the repository that uses it. Its one dependency is the ReScript runtime the compiled files import.

To have git ask the question itself, before a commit and before a push, see "Hooks". What follows is of the check under any hook: the hook files of the installer, which run it at the top git starts a hook in, and a hook or a step of a project's own, which may have changed folder before.

git tells a hook where the repository, its working tree and its index are in more than one way, and in some of them the folder a hook has changed into would pass for the top, or the index would be looked for below it. The check then finds the top itself, and reads the index from there:

- in the main working tree, also when the hook names the repository itself (`export GIT_DIR=…`), and for a commit of some paths only (`git commit <path>`, `git commit -a`);
- in a linked worktree, and in a repository whose `.git` is a file that leads elsewhere (a submodule, `git init --separate-git-dir`);
- when git was run with `--git-dir` and `--work-tree`, the first an absolute path.

Where it cannot tell, it says that it could not look, and the commit is stopped:

- when git names the repository to the hook by a path that is not absolute (`.git`) and the hook has changed into a folder from which that path names nothing. git names it so when it was run with a `--git-dir` that is no absolute path (`git --git-dir=.git commit`), and, in the main working tree, when it was run with `--work-tree` and no `--git-dir` (`git --work-tree=<path> commit`). In a linked worktree a hook of `git --work-tree=<path> commit` is given the repository by an absolute path, and is answered. When the folder the hook changed into is a repository of its own, the path names that one, and the check answers for it ("Limits of this version");
- when the hook is in a folder outside the working tree;
- when the hook is inside another repository (a submodule, a clone kept in the working tree) and its environment names the outer one: in a linked worktree; when the repository is named by a path that is not absolute beside a working tree that is named by an absolute one (`git --work-tree=<path> push`, an exported `GIT_WORK_TREE`): the path then names one repository from the working tree and another from the hook's folder; and when the working tree is named so and the repository is not named at all, where git finds the inner repository from the hook's folder. Without any of that, the check takes the inner repository for the one it was started in ("Limits of this version");
- when the repository is kept apart from its working tree with nothing in the tree that leads to it (the files of a home folder, with `git --git-dir=… --work-tree=…`) and the hook has changed into a folder below the top. git takes whatever folder it is asked in for the top of such a tree, so the check asks the index: the folder is the top when at least one file of the index is there as the index took it down (the same file by its place on the disk, its size and its times, whatever is in it), and no file of the index is so in a folder above it. A hook that stays at the top is answered, also with tracked files deleted, changed or not checked out. A working tree named by an absolute path (`export GIT_WORK_TREE="$PWD"` as the first line of the hook, before it changes folder) is the top without that question. What the question costs and what it cannot tell is under "Limits of this version";
- when the index that git or the hook names (`GIT_INDEX_FILE`) is not there: git would read it as an empty one. And when it is named by a path that is not absolute and there is one file at that path from the top of the working tree and another from the folder the hook is in;
- when another variable of git's that names a path holds one that is not absolute (`GIT_OBJECT_DIRECTORY`, `GIT_ALTERNATE_OBJECT_DIRECTORIES`, `GIT_COMMON_DIR`, `GIT_SHALLOW_FILE`, `GIT_CONFIG_GLOBAL`, `GIT_CONFIG_SYSTEM`): from which folder it is meant, nothing says.

## Hooks

Two more things of the package make hooks of the check: a second command, `check-secrets-hook`, which a hook file runs, and `check-secrets install-hooks`, which writes the hook files of a project.

```sh
git config core.hooksPath .githooks   # once in each clone: the folder of the project's hooks, which is committed
yarn check-secrets install-hooks      # in the folder of the package.json that has the package
git add .githooks                     # the two files it made, pre-commit and pre-push
```

The hooks need what the check needs, Node 22 or later and git, and bash, 3.2 or later. The push hook asks the check for the commits of a range, which needs git 2.31 or later ("Using it in a repository"): with an older git the check says that it could not look, and the push is refused.

### What the two hooks do

- **pre-commit** runs `check-secrets-hook --staged`, which asks the check about the staged changes, as `check-secrets` without an argument does. A step of the hook that writes the index, a formatter, stands before it: what is checked is the index as the commit takes it.
- **pre-push** runs `check-secrets-hook --pushed <remote> <url> <lines>`, which asks the check about the commits the push would publish: their changes and their messages, as `check-secrets --commits` does. The remote's name and URL are the two arguments git gives the hook; the lines git gives it on the standard input, one for each ref of the push, go to the command's standard input, and `<lines>` says how many they are, so that lines which did not arrive are told from a push without any. It reads the commits however they were made, so it reads what git runs no pre-commit hook for: the commits of a rebase, a cherry-pick, a revert, a merge, a commit made with `--no-verify`. A block of the hook file's own reads git's lines first, with the shell's own `read`. A standard input that is not there, or that gives an error when it is read, is not "no refs", and the push is refused: `read` ends with the same status then as at the end of the lines, so the block takes down what `read` says, and shows it. The trace of the shell (`set -x`) is off for that moment, since it is written to the same place.

Before the mode the command takes what the project knows, which changes the words of its messages and nothing else: `--in <folder>`, the folder of the project's package.json below the top of the repository; `--node-hint <command>`, what a person runs there to have the project's node on the PATH (`nvm use`); `--install-hint <command>`, what a person runs there to install the packages (`yarn install`). One more option is the hook file's own: `--no-as <status>`, a number from 3 to 125, is the status the command ends with for a "no", in the place of 0. 0 is what a file that did nothing ends with too: an empty file in the place of the command, a copy of it that was cut off (an install that stopped halfway). A hook file that took 0 for a "no" would let a commit through on that. The block the installer writes asks for a status of its own, 21, and takes nothing else for a "no": any other status refuses, and 0 as well.

**A commit or a push goes through on a "no" only**, or when nothing was looked for (a clone without env files). The command exits with 0 then, with 1 for a "yes" and with 2 when there was no answer.

- **yes** (`yes: a value of … is in …`, then which variable, and where): refused.
  - Do not commit or push it. For a commit: take the value out of the staged changes and commit again. For a push: the value is in a commit, and a further commit that removes it leaves it there; the commit is made again without it ("Taking a value out of a commit"). A value that was pushed, or passed on in any way, is replaced where it came from.
  - **An agent stops and reports** what the "yes" line says. It never uses `--no-verify`. The lines the hook prints say so.
  - `--no-verify` is a person's decision, for the commits the check answers "yes" on purpose ("Limits of this version"), of two kinds. One adds an env file that is meant to be committed (one that no ignore rule names), or changes a value of such a file; the push after it needs no `--no-verify`, since what is committed of such a file is not looked for. The other takes a value out of a tracked file when the value is pushed already: the removed line is in the change, and the value is leaked all the same. Its push is answered "yes" too, and is let through with `--no-verify` only for a value that is published already and accepted as that.
- **no answer**: refused as well, with the reason. The package is not installed, or not whole; `node` is not on the `PATH` or is older than 22; the remote could not be asked what it has; the lines git gives for the push did not arrive; the check ended with 2, which is its own "could not look" (an env file that is no UTF-8 text, a top of the working tree it cannot tell: "The three answers"), by a signal, with a status and without the line that belongs to it (an exit of 0 counts as a "no" only with the check's "no:" or "nothing was looked for:" line, an exit of 1 as a "yes" only with its "yes:" line), or with anything else that is not an answer. Never a skip. An agent runs what the reason names, or stops and reports; it does not use `--no-verify` here either.

### Taking a value out of a commit

Of a commit that is not pushed. Removing the line and amending does not work: the change of `git commit --amend`, and of a fixup commit, takes the value out, the removed line is in it, and the commit hook answers "yes". The commit is made again instead:

```sh
# the value is in the last commit
git reset --soft HEAD~1        # the commit is gone, its changes are staged
# take the value out of the file, then
git add <the file>
git commit                     # the staged changes no longer have the value
git push

# the value is in an earlier commit: everything from that commit on becomes one commit
git reset --soft <the commit that brought the value in>~1
# take the value out of the file, then git add, git commit and git push as above
```

The second form makes one commit of all that came after, a merge among it too: where another branch was merged in above the commit with the value, that branch's changes end up in the one new commit and the merge is gone; merge it again afterwards, or take the first form before merging. A value that is in the message of a commit and in no file (the lines say `its message`) needs neither: the message is written again, with `git commit --amend` for the last commit, which the commit hook accepts when no file changes, or with `reword` in a rebase for an earlier one.

### Which commits a push is checked for

For each ref of the push, the commits of its new name that the remote does not have. What the remote has is asked of the remote itself, at the URL of the push (`git ls-remote`, one more connection for each push): the commits its refs name now, where this clone has them, and the names git says the pushed refs have there. This clone's own memory of the remote, its remote-tracking refs, is not used: a branch that was deleted or set back on the remote since the last fetch, or a remote whose URL was changed, would pass a commit as published that is not there. When the remote cannot be asked, the push is refused. A commit the remote names and this clone does not have (the remote moved on since the last fetch) says nothing about what is behind it: more commits are read then, never fewer, a line says so, and `git fetch` first makes it exact. A line is printed before the remote is asked; no time limit is set for its answer (git has none for a listing over ssh), and Ctrl-C ends a push that waits.

- **A new branch:** the commits no ref of the remote reaches. For a branch made from `main`, its own commits; never the history under it, whether the branch has an upstream or not.
- **An existing branch:** the commits since what the remote has. A force push the same: the rewritten commits, not the ones they stand on.
- **A tag:** the commit it names, as a branch. The message of an annotated tag is published with it and is not read (the check reads commits); the hook's line for the tag says so. A tag of something that is no commit is refused.
- **A deleted ref, and a ref that publishes no commit** (a tag on a pushed commit): nothing is checked.
- **Several refs:** each is checked, a commit they share once, and one "yes" refuses the push as a whole.
- **The whole history** is read in one case, where it is what the push publishes: the remote names no commit that this clone has (the first push to a new remote).

The listing is never another repository's than the one the push goes to. git gives the hook the URL with its rewriting done; asked with that URL, git would rewrite it once more (`url.*.insteadOf`, in a clone that fetches from a mirror and pushes to the place itself) or take it for the name of a remote (a remote whose URL is a relative path spelled like another remote). Where that would lead elsewhere, the remote is not asked, a line says so, and only what git says the pushed refs have there counts: an existing branch is read from there, a new branch whole.

What the hook prints never has the user and the password or token of a URL (`https://user:token@host/…`), as they are written there or with a `%40` decoded, in its own lines or in what git and ssh say beside a listing. That is shown and never read: what the remote has is taken from the listing's standard output only, and there from the lines that are lines of a listing.

All of a commit is read, and the commits are taken as they are. What git shows of a commit, the check asks of it thing by thing, whatever the git configuration says, in the file, in the environment or after `git -c` ("The three modes"): a whole message as it was written, what a merge brought, the changes of a first commit. And neither the check nor the command for hooks, which tells the check which commits a push publishes, goes by a replace ref or a file of grafts: `git replace` puts another commit in a commit's place and a graft gives a commit other parents, for git's own commands, and neither changes what the commit is.

### What is answered "yes" though nothing new is published

- **A merge is read against each of its parents.** A branch that merges `main`, where a commit of `main` took a value out (or has one, in a line beside its change), is answered "yes" for the merge, for a line that only `main` touched and the remote has. The hook cannot tell that from a value the merge itself brought; its lines say that a merge is among the commits. Rebase onto `main` in the place of merging it: the branch's own commits are read then. Where the merge has to stay, it is a person's push with `--no-verify`.
- **In a linked worktree, the push after the commit that adds a committed-on-purpose env file** is answered "yes" when a git-ignored env file of the main worktree holds the same value: what counts as committed for the main worktree's env files is the main worktree's own `HEAD`, which does not have the new file yet. A person's push with `--no-verify`.

### What the hooks do not see

- git runs no pre-commit hook for the commits of a rebase, a cherry-pick, a revert or a merge without conflicts, and none with `--no-verify`; `git commit --amend` shows a hook only what is newly staged. The push hook reads those commits, however they were made, before they leave the machine, with the exception that follows.
- **A value written into an env file that is committed and that no rule ignores** is found by the commit hook only. Once such a commit exists, made past that hook (a rebase, a cherry-pick, `--no-verify`), the value counts as published for the check, in every env file that has it, and the push hook answers "no" or "nothing was looked for" ("Limits of this version").
- The message of an annotated tag, and what the check itself does not find ("What it does not find").
- **No hook runs** in a clone whose `core.hooksPath` does not name the folder of the hooks (a fresh clone, until it is set), in a worktree on a branch from before the hook files were committed (a worktree runs the hooks of the branch it has checked out), with `git push --no-verify`, or for what is not done with git on this machine (an edit or a merge on the host of the repository).
- A `core.hooksPath` that is a relative path is read from the folder git runs in: a `git push` from inside `.git`, or with `--git-dir` from another folder, finds no hook there and runs none, without a word.
- **No check in CI makes up for that**, and none could: a runner has no env file, so there is nothing to look for there. The check belongs on the machine that has the secrets. What CI can hold is the hook files: `check-secrets install-hooks --check`.

### In a linked worktree

The hooks of a repository are run in its linked worktrees too. There git tells a hook where the repository is in the hook's environment (`GIT_DIR`, `GIT_INDEX_FILE`), and the check goes by that for what is staged, finds the top of the linked worktree, and reads the main worktree's env files as well as its own. Where a step has changed folder before the block of the check runs (in a hook file written by hand: the installer takes none with such a step, "The installer"), the check finds the top itself, or says that it could not look ("Using it in a repository"). The block looks for the command at the top git names from that folder, which in a linked worktree is the folder itself, so it does not find the worktree's own command there. When the main worktree has the command, the block runs that one, says so, and the check answers as it does from the top; when the main worktree has none either, the commit or the push is refused.

The command is looked for by the hook file, since a hook has to find the package before it can run anything of it: in the worktree's own `node_modules` first, under `node_modules/.bin/check-secrets-hook`. A linked worktree that has no such command there uses the main worktree's copy, and says in a line which of two cases it is: nothing is installed in the worktree, or what is installed there is a version of the package from before the command for hooks. The reasons for the other copy: every commit and every push needs the check, also in a worktree that only holds documents and never needed an install, and the values looked for are the main worktree's own. A worktree that has the command in its own `node_modules` always uses that one, so a branch that changes the version of the package is checked by the version it asks for; one whose install is older than the branch runs the main worktree's until the packages are installed in it again. With no copy in either place the commit or the push is refused, also a push that publishes nothing.

### The installer

`check-secrets install-hooks` is run in the folder of the project's package.json, the one whose `node_modules` has the package.

1. **It finds the folder of the hooks** from `core.hooksPath`. When that is not set, it stops and says so: git's own folder, `.git/hooks`, is not committed, and a hook there would protect one clone only. It stops as well when the setting names a folder that is not among the repository's files, or one git ignores there (the folder a tool that manages hooks makes for itself): its files could not be committed either. A path is taken for the folder it leads to, whatever links are on the way. `--hooks-dir <folder>` names the folder, from where the command is run, whatever the setting says, and is taken as it is named. The top of the repository is found as the check finds it, also when the command is run by a git hook, in a linked worktree, from a folder below the top.
2. **It writes its block into `pre-commit` and `pre-push`**, between two marker lines, `# >>> check-secrets >>>` and `# <<< check-secrets <<<`. In `pre-push` it has a second block, between `# >>> check-secrets, the lines of the push >>>` and `# <<< check-secrets, the lines of the push <<<`: the first step of the hook, which reads the lines git gives for the refs of the push, once, into `refs` and `ref_count`. A standard input can be read once, so no step stands above that block, and every step below it that needs the lines takes them from there.
   - *no file:* it makes the file, the frame with the block. The frame sets `status=0` at its top and ends with `exit "${status}"`; each step is a block between two marker lines, and a step that refuses sets `status=1`, so that one attempt shows every refusal;
   - *a block is there, in a file of the frame:* it writes again what is between the two marker lines, and touches nothing else, no other step's block. That holds for both blocks of `pre-push`: a later version that reads the lines of the push otherwise writes those lines again, and no project changes them by hand;
   - *the frame is there without a block:* it puts the block in. The one of the check before the frame's last line, after the steps the file has: in `pre-commit` a step that writes the index, a formatter, is checked with it. The one of `pre-push` that reads the lines right below `status=0`, before the steps the file has;
   - *a file of another shape* is left as it is: where the block goes in it, or whether the block that is in it is reached, is not guessed at. The block is printed, with where to paste it, and the reason is said, with the number of the line it is about.

   **What a file of the frame is**, with the block or without it, is read from its text, and where the text cannot tell, the file is of another shape:
   - one line `status=0`, with nothing above it but comments and empty lines, and above the block;
   - the last line that is not empty is `exit "${status}"` (or the same without the quotes or the braces), below the block;
   - in `pre-push`, the block that reads the lines of the push, with nothing but comments and empty lines between `status=0` and it, and above the block of the check;
   - outside the blocks, no line that is not a comment has
     - a word that can end the hook or hand it over before its last line: `exit`, `exec`, `return`, `eval`, `source`, `trap`, `kill`, or a `.` that stands as a word of its own before another word;
     - a here-document, which can take the lines below it for its text;
     - the word `status`, but as `status=1`, a word of its own;
     - in `pre-push`, the word `ref_count` but as `${ref_count}` or `$ref_count`, or the word `refs` but as `${refs}`, `${refs-}`, `$refs`, or before a `/` and a name (`refs/heads/main`);
     - a word that changes the folder (`cd`, `pushd`, `popd`) where the change can outlive the line: anywhere but inside a subshell that the line itself opens and closes, a group in parentheses or a `$(…)`. So `(cd web && yarn lint) || status=1` and `here="$(cd "$(dirname "$0")" && pwd)"` are taken, and `cd web && yarn lint || status=1` is not, nor a group in parentheses that goes over several lines. The steps below a line that changes folder run in that folder, the block of the check among them: it looks for the command from the folder it is in, and the check answers for the repository it finds there, which in a clone kept inside the working tree is the clone ("Limits of this version"). A step that changes folder does so in a subshell, on one line, or in a script of its own;
   - neither the line above a block nor the line above the last line ends with a backslash, which would join the next line to it. A line that follows a line ending with a backslash is no comment, whatever it begins with;
   - bash reads what stands above each block as whole commands, and what stands above the last line as well (`bash -n`, which runs nothing): none of them is inside something that is opened above it and closed below, an `if`, a function, a quote.

   The words are looked for wherever they stand in a line, in a string as well, and not where a command can begin: where that is, only a reader of the shell's whole grammar knows, and a list of such places has gaps. So some lines that do no harm are not taken either: a `.` that is an argument before another word (`find . -name a-file`, a linter run on the whole project as `npx eslint . --max-warnings 0`), and `status` in any other use than `status=1` (`git status`, `"${status}"`, a file named `tools/status-of`), or as a `status=1` that is no word of its own: it has a space before it and a space, a `;` or the end of the line after it, so `a-step || status=1` and not `a-step||status=1`. The reason that is printed says which of these it is, with the number the line has in the file. A name that only has one of the other words in it (`tools/exec-step`) is taken.


   So a step of the project's may be any commands that keep to this, conditions and loops among them, above the block of the check or below it (in `pre-push`: below the block that reads the lines). What a step needs beyond this it has in a script of its own, which the step runs: there nothing of the above holds.

   **A hook file that sources a file gets no block, and no 0 from `--check`**, with the block pasted into it by hand or not: the file that is read can end the hook (`exit 0` in it, and no commit is checked), and what is in it is not the installer's to read. Loading nvm in a hook is the usual case. What the file was for, a script of the project's does: sourced there, the file ends that script at most. A step that needs node runs such a script (`"${top}/tools/lint-step" || status=1`, the script sourcing what it needs before it runs the linter). And where the hook file itself needs what the sourced file gives, as the block needs `node` on the `PATH`, the script prints it and the hook file takes it, in two lines above the block of the check (in `pre-push`: between the two blocks):

   ```sh
   node_bin="$("$(git rev-parse --show-toplevel)/tools/node-bin")"
   PATH="${node_bin:+${node_bin}:}${PATH}"
   ```

   with `tools/node-bin`, a file of the project's that can be run, in a folder beside its `.nvmrc`:

   ```sh
   #!/usr/bin/env bash
   # The folder of the project's node, for the hooks: nvm is loaded here, in a
   # process of its own, and not in the hook file. nvm looks for the .nvmrc from
   # the folder it is run in upwards, and a hook runs at the top of the
   # repository: so into the folder of the project first, which this file's
   # folder is in.
   cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit
   . "${NVM_DIR:-${HOME}/.nvm}/nvm.sh" > /dev/null 2>&1 && nvm use > /dev/null 2>&1 && dirname "$(command -v node)"
   ```

   That holds for a project at the top of the repository and for one in a folder below it, where the hook file's line names the script with that folder (`.../web/tools/node-bin`). Without the `cd`, a project whose `.nvmrc` is in a folder below the top would have nothing printed.

   With nothing printed the `PATH` stays as it was, and the block refuses for want of node, with what to run.

   **The conditions guard against mistakes, not against intent.** They read the text of the file, and not what the shell makes of it. What is written so as not to be read, or is no word of the list, is not seen: a word with a part of it quoted or escaped (`e\xit 0`, `"." a-file`), split over two lines by a backslash, or put together from parts (`"${a}${b}"`); code in the lines of a quote that begin with a `#`, which are taken for comments; a `set -n`, after which the shell runs nothing; a first line that names something else than a shell to run the file, which is taken for a comment like any `#!` line; a command of the project's that ends the hook by other means. Whoever writes one of these into a hook file has decided that the hook does not check, as with `--no-verify`.
3. **It fills in the project's values:** the folder it was run in, from the top of the repository; what a person runs for the project's node, `nvm use` where an `.nvmrc` is; what a person runs for its packages, by the lock file that is there (`yarn install`, `pnpm install`, `npm install`, `bun install`; `npm install` where there is none). Each is looked for in the folder it was run in and in those above it, up to the top. They are the words of the hook's messages, and decide nothing.
4. **It prints one line for each file:** `created`, `updated`, `unchanged`, or `to be pasted by hand`; of a file that has the block where the hook may not reach it, that this is so, and why. A file that git could not run is made executable. It exits with 0 when both files have the block where it does its work, with 1 when one has not, and with 2 when it could do nothing, with the reason.
5. **What it does not write, it does not change.** A hook file is handled as its bytes: a line of the project's that is no UTF-8 comes out as it went in. The new file is written beside the old one and then takes its name, with its mode: a write that stops halfway (a full disk, a limit) leaves the hook that was there, whole.

It does not commit, does not set `core.hooksPath`, and does not touch a project's CI. A second run changes nothing. After an upgrade of the package it is run again: what a new version writes otherwise is then written, and nothing else is.

`check-secrets install-hooks --check` changes nothing, and answers whether the two files have the block this version writes for this project, in a file of the frame as it is said above, and can be run: exit 0, or 1 with the file that has not, and why. A block that is there word for word is not enough for a 0: a file whose last line is no longer the exit with the status, one whose block was put inside a condition, a `pre-push` that no longer reads the lines of the push, is answered 1. It is for a project's CI, where it keeps the committed hook files in step with the installed version. A runner's clone has no `core.hooksPath`, so the folder is named there:

```sh
yarn check-secrets install-hooks --check --hooks-dir .githooks
```

### The two hook files

As the installer makes them where there is none, here for a project that has its package.json at the top of the repository, no `.nvmrc`, and npm's lock file. Copied by hand into a folder of hooks, they are the files `install-hooks --check` answers 0 for in such a project. Another project's differ in the three values near the top of the block.

`pre-commit`:

```sh
#!/usr/bin/env bash

# Pre-commit hook: the steps below run in the order written, each in a block
# of its own between its two marker lines. A step that refuses the commit
# sets status=1 and the hook goes on, so one attempt shows every refusal; the
# hook's last line exits with the status.
#
# Adding a step: a new block before the last line, with nothing shared with
# the other blocks except `status`, which a step sets to 1 and to nothing
# else. No `exec` and no `exit` inside a block: either would skip the steps
# after it.

status=0

# >>> check-secrets >>>
# Written by `check-secrets install-hooks` (@greenfinity/check-secrets), and
# written again by its next run: change nothing between the two marker lines
# by hand. `check-secrets install-hooks --check` says whether this is the
# block of the installed version.
#
# Refuses the commit when a value of a git-ignored env file is in the staged
# changes, and when the check could not look. A step that writes the index
# (a formatter) stands before this one: what is checked is the index as the
# commit takes it. What a "yes" means, and that an agent stops there and
# never uses --no-verify, is in the lines the step prints and in the README
# of the package, "Hooks".
#
# The project's values: the folder of its package.json below the top of the
# repository (empty: the top itself), and what a person runs there for the
# project's node and for its packages.
check_secrets_folder=''
check_secrets_node=''
check_secrets_install='npm install'
# The command is looked for here and not by the package: a hook has to find
# the package before it can run anything of it. In this worktree's own
# node_modules first; a linked worktree that has no such command there (no
# packages installed, or a version from before it) uses the main worktree's,
# and says which of the two it is. With neither, the commit is refused.
check_secrets_below="${check_secrets_folder:+/${check_secrets_folder}}"
check_secrets_command='node_modules/.bin/check-secrets-hook'
check_secrets_top="$(git rev-parse --show-toplevel 2> /dev/null)"
check_secrets_main="$(git worktree list --porcelain 2> /dev/null | sed -n '1s/^worktree //p')"
if [ "${check_secrets_main}" = "${check_secrets_top}" ]; then check_secrets_main=''; fi
check_secrets_hook=''
if [ -n "${check_secrets_top}" ] && [ -f "${check_secrets_top}${check_secrets_below}/${check_secrets_command}" ]; then
  check_secrets_hook="${check_secrets_top}${check_secrets_below}/${check_secrets_command}"
elif [ -n "${check_secrets_main}" ] && [ -f "${check_secrets_main}${check_secrets_below}/${check_secrets_command}" ]; then
  check_secrets_hook="${check_secrets_main}${check_secrets_below}/${check_secrets_command}"
  if [ -n "${check_secrets_top}" ] && [ -e "${check_secrets_top}${check_secrets_below}/node_modules/.bin/check-secrets" ]; then
    echo "check-secrets-hook: this worktree's check-secrets is a version from before the command for hooks: using the one of the main worktree (${check_secrets_main}${check_secrets_below}/node_modules)" >&2
  else
    echo "check-secrets-hook: this worktree has no check-secrets installed: using the one of the main worktree (${check_secrets_main}${check_secrets_below}/node_modules)" >&2
  fi
fi
check_secrets_where="${check_secrets_folder:+ in ${check_secrets_folder}/}"
check_secrets_first="${check_secrets_node:+${check_secrets_node} && }"
check_secrets_named="${check_secrets_node:+\`${check_secrets_node}\`, }"
check_secrets_reason=''
if [ -n "${check_secrets_hook}" ]; then
  # A "no" is the status asked for with --no-as, which only the command, run
  # to its end, gives. 0 is no answer: an empty file in the place of the
  # command ends with it, and so does a copy of it that was cut off.
  check_secrets_answer=0
  "${check_secrets_hook}" --in "${check_secrets_folder}" --node-hint "${check_secrets_node}" --install-hint "${check_secrets_install}" --no-as 21 --staged || check_secrets_answer=$?
  case "${check_secrets_answer}" in
    21) ;;
    1 | 2) status=1 ;;
    *) check_secrets_reason="${check_secrets_hook} ended with ${check_secrets_answer}, which is no answer of the command for hooks: the file is not that command, or not all of it (an install that is not whole). Run \`${check_secrets_first}${check_secrets_install}\`${check_secrets_where}." ;;
  esac
else
  check_secrets_there="${check_secrets_main:+, nor in ${check_secrets_main}${check_secrets_below} (the main worktree)}"
  check_secrets_reason="check-secrets is not installed: there is no ${check_secrets_command} in ${check_secrets_top:-a worktree that git does not name}${check_secrets_below}${check_secrets_there}. Run \`${check_secrets_first}${check_secrets_install}\`${check_secrets_where}."
fi
if [ -n "${check_secrets_reason}" ]; then
  printf '%s\n' \
    "check-secrets-hook: ${check_secrets_reason}" \
    "check-secrets-hook: the commit is refused: check-secrets did not answer (the reason is above). A commit goes through only when the check ran and said \"no\"." \
    "  - Where the reason says what to run (${check_secrets_named}\`${check_secrets_install}\`${check_secrets_where}), run it and try again." \
    "  - Otherwise an agent stops and reports the reason. It does not use --no-verify here either." >&2
  status=1
fi
# <<< check-secrets <<<

exit "${status}"
```

`pre-push`:

```sh
#!/usr/bin/env bash

# Pre-push hook: the steps below run in the order written, each in a block
# of its own between its two marker lines. A step that refuses the push sets
# status=1 and the hook goes on; the hook's last line exits with the status.
#
# git gives the hook the remote's name and URL as arguments, and one line
# for each ref of the push on the standard input: <local ref> <local name>
# <remote ref> <remote name>. The first step reads the lines, once, into
# `refs`, with their number in `ref_count`, and a step that needs them gets
# them from there. No step stands above that one.
#
# Adding a step: a new block before the last line, with nothing shared with
# the other blocks except `status`, which a step sets to 1 and to nothing
# else, and `refs` and `ref_count`, which a step reads and does not set. No
# `exec` and no `exit` inside a block: either would skip the steps after it.

status=0

# >>> check-secrets, the lines of the push >>>
# Written by `check-secrets install-hooks` (@greenfinity/check-secrets), and
# written again by its next run: change nothing between the two marker lines
# by hand.
#
# Reads the lines git gives for the refs of the push, once, into `refs`, with
# their number in `ref_count`, for the steps below: a step takes them from
# there (`printf '%s' "${refs}" | a-step`) and sets neither. It is the first
# step of the hook, since a standard input can be read once.
#
# `read` ends with 1 at the end of the lines and with 1 when it could not
# read, so what it says of a failure is the one sign of it. The lines are
# read where that can be taken down, with the trace of the shell off (it is
# written to the same place), and three things come back, a NUL after each:
# what was said, the lines, their number.
refs=""
ref_count=""
ref_said=""
if { exec 3<&0; } 2> /dev/null; then
  {
    IFS= read -r -d '' ref_said
    IFS= read -r -d '' refs
    IFS= read -r -d '' ref_count
  } < <(
    {
      { set +x; } 2> /dev/null
      ref_count=0
      while IFS= read -r ref_line <&3 || [ -n "${ref_line}" ]; do
        [ -n "${ref_line}" ] || continue
        refs="${refs}${ref_line}
"
        ref_count=$((ref_count + 1))
      done
      printf '\0%s\0%s\0' "${refs}" "${ref_count}" >&2
    } 2>&1
  )
  exec 3<&-
  if [ -n "${ref_said}" ]; then
    printf '%s' "${ref_said}" >&2
    echo "pre-push: the lines git gives for the refs of the push could not be read: the push is refused. What was written while they were read is above. It is what \`read\` says of a standard input that cannot be read; a warning of the shell written at that moment is taken for the same." >&2
    status=1
    refs=""
    ref_count=0
  else
    case "${ref_count}" in
      '' | *[!0-9]*)
        echo "pre-push: the lines git gives for the refs of the push could not be read: the push is refused. Nothing came back of the reading (the shell could not make the process substitution it is done in)." >&2
        status=1
        refs=""
        ref_count=0
        ;;
    esac
  fi
else
  echo "pre-push: the lines git gives for the refs of the push could not be read (no standard input): the push is refused" >&2
  status=1
  ref_count=0
fi
# <<< check-secrets, the lines of the push <<<

# >>> check-secrets >>>
# Written by `check-secrets install-hooks` (@greenfinity/check-secrets), and
# written again by its next run: change nothing between the two marker lines
# by hand. `check-secrets install-hooks --check` says whether this is the
# block of the installed version.
#
# Refuses the push when a value of a git-ignored env file is in the commits
# it would publish (their changes and their messages), and when the check
# could not look. It reads the commits however they were made, so it reads
# what git runs no pre-commit hook for: the commits of a rebase, a
# cherry-pick, a merge, a commit made with --no-verify. One thing it does
# not find in them: a value written into an env file that is committed and
# that no rule ignores, which check-secrets takes for published once it is
# committed; only the pre-commit step stops that. Which commits are read for
# a new branch, a force push, a tag and a deleted ref, and what else is not
# seen, is in the README of the package, "Hooks".
#
# The lines git gives for the refs of the push are read once, by the block
# at the top of the hook, into `refs`, with their number in `ref_count`.
# This step reads no standard input itself, and refuses a push whose lines
# were not read that way.
#
# The project's values: the folder of its package.json below the top of the
# repository (empty: the top itself), and what a person runs there for the
# project's node and for its packages.
check_secrets_folder=''
check_secrets_node=''
check_secrets_install='npm install'
# The command is looked for here and not by the package: a hook has to find
# the package before it can run anything of it. In this worktree's own
# node_modules first; a linked worktree that has no such command there (no
# packages installed, or a version from before it) uses the main worktree's,
# and says which of the two it is. With neither, the push is refused.
check_secrets_below="${check_secrets_folder:+/${check_secrets_folder}}"
check_secrets_command='node_modules/.bin/check-secrets-hook'
check_secrets_top="$(git rev-parse --show-toplevel 2> /dev/null)"
check_secrets_main="$(git worktree list --porcelain 2> /dev/null | sed -n '1s/^worktree //p')"
if [ "${check_secrets_main}" = "${check_secrets_top}" ]; then check_secrets_main=''; fi
check_secrets_hook=''
if [ -n "${check_secrets_top}" ] && [ -f "${check_secrets_top}${check_secrets_below}/${check_secrets_command}" ]; then
  check_secrets_hook="${check_secrets_top}${check_secrets_below}/${check_secrets_command}"
elif [ -n "${check_secrets_main}" ] && [ -f "${check_secrets_main}${check_secrets_below}/${check_secrets_command}" ]; then
  check_secrets_hook="${check_secrets_main}${check_secrets_below}/${check_secrets_command}"
  if [ -n "${check_secrets_top}" ] && [ -e "${check_secrets_top}${check_secrets_below}/node_modules/.bin/check-secrets" ]; then
    echo "check-secrets-hook: this worktree's check-secrets is a version from before the command for hooks: using the one of the main worktree (${check_secrets_main}${check_secrets_below}/node_modules)" >&2
  else
    echo "check-secrets-hook: this worktree has no check-secrets installed: using the one of the main worktree (${check_secrets_main}${check_secrets_below}/node_modules)" >&2
  fi
fi
check_secrets_where="${check_secrets_folder:+ in ${check_secrets_folder}/}"
check_secrets_first="${check_secrets_node:+${check_secrets_node} && }"
check_secrets_named="${check_secrets_node:+\`${check_secrets_node}\`, }"
check_secrets_reason=''
if [ "${ref_count+read}" != 'read' ]; then
  echo "check-secrets-hook: the push is refused: the lines git gives for the refs of the push were not read before this step. The block that reads them, into \`refs\` and \`ref_count\`, is not above it: \`check-secrets install-hooks\` puts it there (the README of @greenfinity/check-secrets, \"Hooks\")." >&2
  status=1
elif [ -n "${check_secrets_hook}" ]; then
  # A "no" is the status asked for with --no-as, which only the command, run
  # to its end, gives. 0 is no answer: an empty file in the place of the
  # command ends with it, and so does a copy of it that was cut off.
  check_secrets_answer=0
  printf '%s' "${refs-}" | "${check_secrets_hook}" --in "${check_secrets_folder}" --node-hint "${check_secrets_node}" --install-hint "${check_secrets_install}" --no-as 21 --pushed "${1:-}" "${2:-}" "${ref_count}" || check_secrets_answer=$?
  case "${check_secrets_answer}" in
    21) ;;
    1 | 2) status=1 ;;
    *) check_secrets_reason="${check_secrets_hook} ended with ${check_secrets_answer}, which is no answer of the command for hooks: the file is not that command, or not all of it (an install that is not whole). Run \`${check_secrets_first}${check_secrets_install}\`${check_secrets_where}." ;;
  esac
else
  check_secrets_there="${check_secrets_main:+, nor in ${check_secrets_main}${check_secrets_below} (the main worktree)}"
  check_secrets_reason="check-secrets is not installed: there is no ${check_secrets_command} in ${check_secrets_top:-a worktree that git does not name}${check_secrets_below}${check_secrets_there}. Run \`${check_secrets_first}${check_secrets_install}\`${check_secrets_where}."
fi
if [ -n "${check_secrets_reason}" ]; then
  printf '%s\n' \
    "check-secrets-hook: ${check_secrets_reason}" \
    "check-secrets-hook: the push is refused: check-secrets did not answer (the reason is above). A push goes through only when the check ran and said \"no\"." \
    "  - Where the reason says what to run (${check_secrets_named}\`${check_secrets_install}\`${check_secrets_where}), run it and try again." \
    "  - Otherwise an agent stops and reports the reason. It does not use --no-verify here either." >&2
  status=1
fi
# <<< check-secrets <<<

exit "${status}"
```

## Development

The check is written in ReScript (`src/`, with the tests in `__tests__/`), and so is the installer of the hook files; the command, `bin/check-secrets.mjs`, is a short script of plain JavaScript that starts the compiled check. The command for git hooks, `bin/check-secrets-hook`, is a script of bash.

```sh
nvm use                                    # Node from .nvmrc
npm install -g corepack && corepack enable # once per Node install: Node 25+ ships without Corepack
yarn install
yarn build                                 # the ReScript build: writes the compiled files beside the sources
yarn test                                  # vitest, over the compiled tests
```

**The compiled files (`*.res.mjs`) are not committed in this repository**; a release packs them. So here a build comes first: `yarn build` before `yarn test`, and before the repository checks itself with its own command:

```sh
yarn check-secrets                               # node bin/check-secrets.mjs: the staged changes
yarn check-secrets --tree
yarn check-secrets --commits origin/main..HEAD
```

Without a build the command says that it could not look, and exits with 2. It never builds by itself.

The tests make small git repositories in the system's temporary folder, some with linked worktrees and pre-commit hooks, and plant made-up values in made-up env files there. They need git, no network and no key, and nothing of the user's git configuration.

The command for git hooks and the hook files the installer writes are tested through git, by commits and pushes in such repositories. Those cases are a script of bash, `__tests__/hooks/test-hooks`, which `yarn test` runs once with each bash the system has: the first on the `PATH`, and `/bin/bash` where that is another one (3.2 on macOS). It can be run by itself as well, after a build, and its last lines count its cases.

CI (`.github/workflows/ci.yaml`) installs, builds, tests, and runs the built command over the commits of a pull request, or over the tracked files on `main`. A runner has no env file, so the workflow writes one with a made-up value generated in the run: git then really reads the commits, and the step passes on a "no" only.

## Release

A release is made from `main`, by a person with the registry's token in their `~/.yarnrc.yml`:

```sh
scripts/release minor --dry-run   # checks, builds, tests, lists the files of the package; changes nothing
scripts/release minor             # or patch, major
```

The release refuses to start anywhere but on a clean `main` that equals `origin/main`, and it asks the registry first who the token in `~/.yarnrc.yml` belongs to (`yarn npm whoami --scope greenfinity --publish`, one request, put as the publish puts its own: a token kept under the scope is found as well as one kept under the registry). It goes on only when the answer names a user: when the question could not be answered, or the answer has no name in it, nothing could be published, and it stops with nothing changed. It installs, makes a clean build and tests it; bumps the version (`yarn version`); writes the changelog (`HISTORY.md`, by `auto-changelog` from the commits since the last tag); runs the check on what it staged; commits the two files as `chore(release): <name> <version>`; tags the commit `v<version>`; and publishes with `yarn npm publish` to `npm.greenfinity.hu`. It refuses a package that is not in the `@greenfinity` scope or has no `publishConfig.registry` of that registry, so that nothing goes to another registry. It does not push: it ends with the two commands for that, the commit and the one new tag.

A release that stops after the bump has left something behind, and its last lines say what, whether a step failed or a signal stopped it (Ctrl-C, a TERM, a hangup; only a KILL leaves it no word):

- **Stopped before the release commit** (the changelog failed, the check said "yes" or could not look): `package.json` and `HISTORY.md` may be changed and are not committed. `git restore --staged --worktree package.json HISTORY.md` takes them back, and the release can be run again.
- **Stopped because the tag `v<version>` exists already:** the same command takes the bumped `package.json` back, but a second run would stop at the same tag. Before anything else, find out what the tag names (`git show v<version>`) and whether the registry has the version (the request below).
- **Stopped at the publish:** the release commit and the tag `v<version>` exist locally. They are not pushed, and must not be pushed yet: the package may not be published, and it may be (a connection lost after the upload). The script must not be run again: a second run is a second release. First ask the registry whether it has the version, which needs no token:

  ```sh
  curl -s -o /dev/null -w '%{http_code}\n' https://npm.greenfinity.hu/@greenfinity/check-secrets/<version>   # 200: it has it; 404: it has not
  ```

  Only if it has not: `yarn npm publish`, and nothing else. And only once the registry has the version, the two pushes. (Stopped between the commit and its tag, the way on begins with `git tag v<version>`.)

After a stopped release `main` is ahead of `origin/main`, and a second run of the script refuses to start. It says then that a release was stopped, and not to push.

A feature branch never bumps the version: the release does.

The package ships `bin/` (the two commands), `src/` (the `.res` sources and the compiled `.res.mjs` files), `HISTORY.md`, this README and the licence; no test and no env file. A pack builds first (`prepack`), so that it holds the compiled files whoever makes it.

## Licence

[MIT](LICENSE).
