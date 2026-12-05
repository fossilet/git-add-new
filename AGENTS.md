# AGENTS.md

This file provides guidance to AI coding agents when working with code in this
repository.

## Project Overview

`git-add-new` is a Git plugin that stages new (untracked) files as pure
additions using the "empty file trick":

1. Write an empty blob into the index for the path (`git update-index`)
2. Leave the real file untouched in the working tree (now shows as unstaged
   additions)

This makes new files appear as all-green additions in diff viewers instead of
"modified" files.

## Commands

```bash
# Run the plugin directly
./git-add-new [-A] <file1> [file2] ...

# Install globally (copies to a directory in PATH)
cp git-add-new ~/.local/bin/  # or wherever PATH looks

# Test in a git repository
git add-new <untracked-file>
```

No build, test, or lint commands — it's a standalone Bash script.

## Architecture

Single Bash script (`git-add-new`) with no dependencies beyond standard Git and
Bash built-ins.

Key logic:

- Validates git repository context
- Parses `-A` flag for "add all untracked" mode
- Uses `git ls-files --others --exclude-standard -z` to find untracked files
  (respects `.gitignore`)
- Skips already-tracked and ignored files to preserve pure-addition behavior
- Stages each file by writing an empty blob into the index with
  `git update-index --index-info`; the working tree file is never moved or
  rewritten, so a failure cannot truncate it and file modes are preserved
- Passes every path as a literal pathspec (`:(literal)`) and relies on
  `--error-unmatch`, since plain `git ls-files -- <path>` exits 0 even when
  nothing matched

## File Structure

```
git-add-new        # Main script (executable)
README.md          # User-facing documentation
var/todo.md        # Personal notes (not part of project)
```
