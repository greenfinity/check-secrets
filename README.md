# check-secrets

A command that answers one question about a git repository: **is a value of its git-ignored env files in what is about to be committed or pushed?**

It reads what is not committed of the env files of the repository (`.env`, `.env.local`, …, at its root and in every folder below it; in a linked worktree those of the main worktree as well), and looks for each of their values, as it stands, in the staged changes, in the tracked files, or in the changes and messages of a range of commits. It answers "yes" or "no" in its first line. Below a "yes" it says which value is meant, by the env file and the variable that has it, and where the value is: the file and the line, or the commit. It never prints a value or the line that holds one. When it could not look, it says so and never answers "no". Where it looks and can still miss a value is said below, under "What it does not find" and "Limits of this version": read them before a "no" is relied on.

It needs no list of patterns and knows no provider's key format: what it looks for is what the repository itself keeps secret.

## What it looks for

- **Which files:** `.env` and every `.env.*` (`.env.local`, `.env.development`, `.env.test.local`, …), at the root of the repository and in every folder below it: the packages of a monorepo, a service beside them. `.env.example` is never one of them, and a folder is none, whatever its name (a Python virtualenv called `.env`).
- **How much of each:** what is not committed on purpose.
  - An env file that is **not committed** is read whole: one git ignores, where a repository keeps its secrets; one that is only untracked; one that is staged for its first commit, or marked to be added (`git add -N`). An env file on its way into a commit is the very thing to stop.
  - An env file that is **tracked although a rule ignores it** (`git add -f`) is read whole too, committed or not, in every mode: it was added against the rule, which is a mistake by definition.
  - An env file that is **committed and that no rule ignores** holds no secret as it is committed: a repository that commits `.env.development`, `.env.production` or `.env.test` on purpose has their values in the tracked files by definition. Of such a file only the values are read that its committed version, the one of `HEAD`, does not have: a key that was filled in on disk, or staged, in the place of a placeholder. An answer names it as `.env (its changes)`. With no such value, it is not read at all. Whether the file was changed is not asked of git, which can be told to take a file for unchanged (`git update-index --skip-worktree`, the usual way to keep a filled-in placeholder out of `git status`): the values on disk are always compared with the committed ones. The committed version is read as git stores it. So of a file that git stores through a filter (encrypted in the repository, plain on disk) the plain values are looked for: a reader of the repository has the stored text only. And of a committed link the values of the file it leads to are looked for: what is committed is where the link leads.
  - Of a file git tracks, the version on disk and the staged one are both read: a commit takes the staged one, whatever the file was changed to since.
  - **Left out of every env file** are the values that an env file committed on purpose has in `HEAD`: they are published, in the repository for all to see, and no secret in whichever env file they stand as well. A `.env.local` that repeats a setting of the committed `.env.development` holds no secret in it; nor does a committed link to a committed env file. An env file that is tracked although a rule ignores it publishes nothing, and neither does a value that is only staged.
- **In a folder git ignores as a whole** (`node_modules`, the output of a build, the folder of a tool): the env files directly in it are read (`.a-tool/.env.production.local`), and nothing deeper. git names such a folder once and does not walk through it, and neither does the check: what is deeper in it was installed or built. A file found this way that has nothing but published values, the copy a build made of a committed env file, is not named as read. A folder that is a repository of its own is not looked into, ignored or not: a submodule, a clone, another worktree (it has a `.git`).
- **A named pipe:** an `.env` that a tool keeps as a pipe is read at the root of the repository, and of the main worktree. git lists no pipe, so below the root one is not found ("Limits of this version").
- **In a linked worktree** (`git worktree add`): the env files of the main worktree as well, by the same rule. A linked worktree is a second checkout of the tracked files only, and has no git-ignored file until somebody puts one there; the secrets a commit made there could carry are in the main worktree. What is looked at, the staged changes, the tracked files or the commits, is the linked worktree's own. If it has env files itself, they are read too. What is committed of an env file of the main worktree is what the main worktree's own `HEAD` has, the commit that is checked out there, and not the one of the linked worktree.
- **Which values:** the value of every variable of each file, whatever its name, when it is 8 characters or longer. A shorter value (a port, a flag) is no secret and is everywhere.
- **How a file is read:** with Node's own parser of env files (`util.parseEnv`): comments, `export`, quotes, spaces around `=` and CRLF line ends are understood. A shell that sources the same file reads some lines otherwise, and the check follows it in one case: an unquoted `#` inside a value (`NAME=abc#def`) is a part of the value for the shell and the start of a comment for the parser. So two things are looked for of each line that sets a variable: the value as the parser reads it, and the text after the `=` as it stands in the line: what is between the quotes of a quoted value, or else the text up to a comment (a `#` at its start or after a space). That is the shell's value of a plain line, not of every line a shell can read ("Limits of this version").
- **Where:** in the repository of the working directory, from whichever of its folders the command is run. Each value is looked for as the run of bytes it is in UTF-8, in what git shows of the staged changes or of the commits (a diff, in which a file git takes for binary is shown as text and a renamed file whole), or in the tracked files as they are on disk.

## What it does not find

- A value that is not there as it stands in the env file, byte for byte: one split across lines, or encoded (base64, URL-encoded, escaped, compressed). A "no" is about the plain value only.
- A secret that is in no env file: a key that is only exported in the shell, or one the repository never had.
- What the shell makes of a value by changing it: an expansion with `$`, a backslash outside single quotes, quotes inside the value.
- Anything where the env files are not: on a machine without them (a CI runner, a fresh clone) there is nothing to look for, and the command says "nothing was looked for". The check belongs where the secrets are: on the machine of the person who commits and pushes.

## Limits of this version

Cases in which the check looks, answers "no" or "nothing was looked for", and a value is there all the same; and some in which its "yes" stands in the way.

- **`--commits` reads `git log` with the git configuration of the person who runs it**, and a setting there can hide a part of the commits from it. Three are known. With `format.pretty` set to a format without the body of the message (`oneline`, for one), a value in a commit message is missed. With `log.showRoot` set to `false`, the changes of a root commit are missed. With `log.diffMerges` set to `off`, what a merge commit itself brought is missed.
- **A value of several lines** (a quoted value with line ends in it, a PEM block) is found by `--tree` only, and only whole, as it stands in the env file. The staged changes and `--commits` are read as diffs, in which every line has a mark before it: there such a value is never found.
- **An unquoted value that starts with `#`** (`NAME=#abc…`) is taken for a comment and is not looked for, though a shell that sources the file takes it for the value. In quotes (`NAME="#abc…"`) it is looked for.
- **A line the shell ends before the line does** (`NAME=value; OTHER=1`): for the shell the value is `value`, and what is looked for is the text up to the end of the line, `value; OTHER=1`. The value alone is not found.
- **An env file that is not UTF-8.** In a one-byte encoding such as Latin-1, a value with a character outside ASCII is not found; the other values of the file are. Of a UTF-16 file, with or without a byte order mark, no value is found, and the answer is a "no" all the same.
- **A tracked file whose name is not valid UTF-8** is passed over by `--tree`, without a word.
- **An env file deeper inside a folder that git ignores as a whole** is not read. Directly in such a folder it is (`.a-tool/.env.production.local`); one folder down (`.a-tool/output/.env`) it is out of the check's sight, and a "no" says nothing of its values. Ignored by a rule that names the files and not the folder (`.a-tool/**/.env*`), it is read at any depth. A folder ignored as a whole that cannot be opened (the data of a container, owned by another user) is passed over.
- **An env file that is a named pipe, below the root**, is not found: git does not list a pipe, and only the root of the repository, and of the main worktree, is looked into for one.
- **What is committed of an env file that no rule ignores is not looked for, in any mode.** Such a file is taken for one that is committed on purpose, and the values of its committed version, the one of `HEAD`, for no secrets. 0.1.0 read every env file whole. What that means, mode by mode:
  - *The staged changes:* looked for is what is not committed yet. A new env file is read whole, and of a committed one the values its committed version does not have, so the commit that would bring in the file, or a key filled into it, is answered "yes". A staged change that copies a value the committed version already has is answered "no".
  - *`--tree`:* an env file that was committed by mistake is not told of any more, where no rule ignores it.
  - *`--commits`:* a commit that brought such a file in, or put a key into one, past the hook (`--no-verify`, or no hook at all) is not told of before the push: once it is made, its values are the committed ones.

  What keeps the last two a "yes" is a rule that ignores the file: an env file that is tracked although a rule ignores it is read whole, in every mode. And the values such a committed file has in `HEAD` are looked for of no env file: a git-ignored env file that holds the same value is answered "no" for it.
- **`--tree` is a standing "yes" for a committed env file that is plain on disk only** (stored through a filter, marked to be skipped with a key filled in, a link to a file outside the repository): `--tree` reads the tracked files from disk, the env file among them, and the values that are not committed are in it.
- **A linked worktree whose main worktree cannot be read.** Of a bare repository, which has no main worktree, only the linked worktree's own env files are read: where the secrets of such a repository are, the check cannot know. Where git cannot say which folder the main worktree is (a repository made with `git init --separate-git-dir`), the check says "could not look" in every linked worktree, and ends with 2.
- **As a git hook in a linked worktree, when the hook changes into a submodule** before it runs the check: the hook's `GIT_DIR` names the linked worktree, the folder is in another repository, and the check takes that folder for the top of the worktree. `--tree` then looks for the tracked files where they are not, reads none, and can answer "no".
- **The commit that brings an env file in, or a new value into a committed one, is answered "yes".** An env file that is staged for its first commit is not committed yet, and is read, in the version that is staged and in the one on disk. That stops the commit of a `.env.local` that was added by mistake; it also stops the one commit that adds a `.env.production` on purpose. In the same way the commit that changes a value of a committed env file on purpose is stopped (`.env.production (its changes)`): the new value is not committed yet. And so is the commit that ends a merge by hand (`git commit`, `git merge --continue`) when the other branch brought an env file in or changed a value of one, a `git cherry-pick --continue` of such a commit, and a `git commit` made while a rebase is stopped (`git rebase --continue` runs no pre-commit hook). Each needs `git commit --no-verify`. From the next commit on the values are committed, and are not read. A committed env file that is renamed and nothing else (`git mv`, the staged file byte for byte the committed one) is no new file.
- **The places of a "yes" are read out of git's own form of a diff and of a commit.** The second look asks git for that form (the marks before the name of a file; the fuller form of a commit, with its notes), whatever the configuration says of them. What it does not ask for is told less exactly: with `log.diffMerges` set to `combined` or `dense-combined`, a place in a merge commit is told as `outside the lines of a file, in what git writes of the changes`, with the commit and without the file and the line. So is a value in anything else git writes that is no line of a file. And a value the search found in what only a configured form of a commit shows (`format.pretty=raw`: the names of a commit's tree and parents) is told without a place.
- **A value of several lines, every line of which sets a variable by itself, is a file of so many variables** to every reader, and to the check: the names before the `=` of its lines are told as the names of variables. No rule can tell such a value from the variables it looks like. One line of it that sets nothing, as a pasted key has, and no name of the file is told.
- **The names of an env file are told for all of its lines or for none, and for many files it is none.** A line is taken for a whole line of its own only when it is made of what no reader reads as anything but itself ("What a name is, and when it is told"). One value with a `$`, a `?`, a `&`, a `!`, a quote or a backslash in it, one value of several lines, one space beside a `=`, one indented line, one name with a dot in it, one letter outside ASCII in a comment, and every value of that file is told by the number of its line.
- **With `GIT_TRACE=1`**, or another setting that makes git write to its standard error, every run says "could not look": a word of git there is taken for a list that is not whole.
- **A tracked env file that git or the check cannot read as a file** makes every run say "could not look", until what is in its place is staged: one whose name has a line end in it, a submodule whose folder has the name of an env file, a tracked `p/.env` whose folder `p` was replaced on disk by a file or a link.
- **The commit that takes a value out is answered "yes" too.** The staged changes and `--commits` are searched as whole diffs: the added lines, the removed lines, and the unchanged lines around a change. With the check in a pre-commit hook, the commit that removes a value from a tracked file is stopped, and needs `git commit --no-verify`. The value stays in the history all the same: it has to be considered leaked, and replaced where it came from.

## The three modes

```sh
check-secrets                    # the staged changes: before every commit
check-secrets --tree             # every tracked file as it is on disk, and the staged changes
check-secrets --commits A..B     # the changes and the messages of these commits, e.g. origin/main..HEAD: before a push
```

`--commits` takes one range, as `git log` reads it, and looks in what `git log` shows of those commits: their messages and their changes. A merge commit is compared with each of its parents, so what the merge itself brought is seen. A value that one commit of the range added and a later one took out is still a "yes": it is in the history that would be pushed. All of this holds with git's own defaults; three settings of a person's git configuration take a part of it away ("Limits of this version").

## The three answers

| Exit | Answer | The line it prints (of a "yes": the first) |
| --- | --- | --- |
| 0 | **no**: the values were looked for and none is there | `no: no value of .env.local is in the staged changes` |
| 0 | **nothing was looked for**: there is no such env file, or no value of 8 characters in any, or none that is not committed in an env file | `nothing was looked for: there is no .env or .env.* to read in <root> (.env.example is not read, nor what is committed of an env file that no rule ignores)` |
| 1 | **yes**: a value is there | `yes: a value of .env.local is in the staged changes. Do not commit or push it; take it out first.` |
| 2 | **it could not look**: git failed (a wrong range, not a repository) or could not open a folder, a file could not be read, the main worktree of a linked worktree was not found, the arguments are wrong, or the check itself could not run | `check-secrets: could not look: <why>` (on the standard error) |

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

- **Which value:** one entry for each value that the search found, `the value of <variable> in <env file>`, and none for a value it did not find. The env file is named as on the first line: by its path from the root, `.env (its changes)` for a committed one of which the changes were read, and `.env.local of the main worktree` in a linked worktree (where the main worktree is, the first line says). A value that several variables or several env files have is named once, with all of them, and its places are listed once. Two values are two entries, each with its own places, also when one variable has both: a key that is set twice in a file, an old one and a new one, is told apart by the lines that set it (`the value of API_KEY (line 3) in .env.local`), and a tracked env file that has one value on disk and another one staged by that (`the value of API_KEY (the staged file) in .env`). Only what the parser and the shell read of one line in two ways ("How a file is read") is one entry. The values come in the order of the env files on the first line, those of one file by the names of their variables.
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
- **A value that was found is never left out.** The places are taken down in a second look at what the search read, and that look asks git for a form it can read the places out of. Where the search found a value in something the second look does not get to see (a form of a commit that the configuration sets, with more in it than git's own), the value is told all the same, with one line in the place of its places: `where it is could not be told: the second look, which names the places, did not find it`.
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

It needs Node 22 or later, and git.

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

To have git ask the question itself, call it from a hook, for example `.git/hooks/pre-commit`:

```sh
#!/bin/sh
exec yarn check-secrets
```

A commit goes through on exit 0 only: a "yes" stops it, and so does a check that could not look. Two limits of this version concern a hook ("Limits of this version"): the commit that brings an env file in is stopped, and so is the one that takes a value out.

Where the `package.json` is in a folder below the root of the repository, the hook changes into that folder first; the check still reads the env files of the whole repository, and looks at all of the staged changes:

```sh
#!/bin/sh
cd web && exec yarn check-secrets
```

The hooks of a repository are run in its linked worktrees too. There git tells a hook where the repository is in the hook's environment (`GIT_DIR`, `GIT_INDEX_FILE`), and the check goes by that for what is staged, finds the top of the linked worktree from whichever folder the hook is in, and reads the main worktree's env files without it. The package has to be installed in the linked worktree, as in any checkout: without it there is no command, and the hook fails.

## Development

The check is written in ReScript (`src/`, with the tests in `__tests__/`); the command, `bin/check-secrets.mjs`, is a short script of plain JavaScript that starts the compiled check.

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

The package ships `bin/`, `src/` (the `.res` sources and the compiled `.res.mjs` files), `HISTORY.md`, this README and the licence; no test and no env file. A pack builds first (`prepack`), so that it holds the compiled files whoever makes it.

## Licence

[MIT](LICENSE).
