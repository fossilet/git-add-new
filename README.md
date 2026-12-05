# git-add-new

A Git plugin that stages new files as pure additions, making them appear as all
green lines (additions) in VS Code and other diff viewers instead of showing as
modified files.

## What it does

When you add a new file to Git normally, diff viewers often show it as
"modified" or may not highlight every line as an addition. This plugin uses the
"empty file trick" to ensure new files appear as pure additions:

1. Writes an empty blob into the index for the path (`git update-index`)
2. Leaves your real file untouched in the working tree

The result: The staged version is empty, and your real content shows as unstaged
additions (all green lines).

Because the working tree is never rewritten, a failed staging attempt cannot
truncate your file, and executables and symlinks keep their real mode.

Important: This utility only operates on untracked files. It will never stage
already-tracked files to preserve the "pure addition" behavior. Use regular
`git add` for tracked files.

## Requirements

- Git
- Bash 3.2 or newer (works with the stock `/bin/bash` on macOS)

## Installation

Clone the repository and put the script somewhere on your `PATH`. Git
automatically resolves `git add-new` to the `git-add-new` executable.

```bash
git clone https://github.com/fossilet/git-add-new.git
cd git-add-new
mkdir -p ~/.local/bin
cp git-add-new ~/.local/bin/
```

Make sure `~/.local/bin` is on your `PATH`:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

Alternatively, symlink it so updates follow the clone:

```bash
ln -s "$PWD/git-add-new" ~/.local/bin/git-add-new
```

Verify the installation:

```bash
git add-new -h
```

Once installed, the plugin works from any Git repository:

```bash
git add-new [-A] <file1> [file2] [file3] ...
```

### Options

- `-A` — Add all untracked files (respects `.gitignore`).
  - Mutually exclusive with file arguments. Do not combine `-A` with paths.

## Usage Examples

```bash
# Stage a single new file
git add-new src/NewComponent.js

# Stage multiple new files
git add-new src/NewComponent.js src/NewStyle.css docs/API.md

# Stage all untracked files (respects .gitignore)
git add-new -A

# After running git-add-new, use VS Code or git add -p to selectively stage
git add -p  # Interactive staging
```

Ignored files are skipped instead of staged, so this is safe to run on a path
that `.gitignore` excludes:

```bash
$ git add-new build/output.js
[git-add-new] File 'build/output.js' is ignored, skipping (remove the ignore rule or use 'git add -f')
```
## Workflow

1. Create your new file(s)
2. Run `git add-new <files>` (or `git add-new -A`) instead of `git add <files>`
3. Open VS Code or run `git add -p` to see pure additions (all green lines)
4. Selectively stage the parts you want
5. Commit as usual

## Behavior and Notes

- Only untracked files are processed. Tracked files are skipped with a warning.
- Files excluded by `.gitignore` (or other exclude rules) are skipped with a
  warning, because Git would refuse to stage them. Files under ignored
  directories are reported the same way.
- `-A` cannot be combined with explicit file paths; using both will error.
- Non-existent paths are reported and skipped, and the run exits non-zero.
- Path names are passed to Git as literal pathspecs, so a file named `*.log`,
  `-dash.txt`, or `$(x).txt` is staged as that exact file.
- This tool does not replace `git add` for normal staging; it is specifically
  for preparing new files to show as pure additions in diff viewers.

## Safety Features

- Checks if you're in a Git repository
- Never moves, truncates, or rewrites your working tree files
- Skips files that don't exist, directories, and ignored files
- Handles already-tracked files gracefully
- Preserves executable and symlink modes in the staged entry
- Provides colored status output

## Why Use This?

- **Better code review**: All lines show as additions (green) in diff viewers
- **Easier partial staging**: In VS Code, you can easily see what you're adding
- **Cleaner diffs**: Avoid confusing "modified" status for brand new files
- **Team consistency**: Everyone sees the same clean addition diffs

## License

MIT — see [LICENSE](LICENSE).
