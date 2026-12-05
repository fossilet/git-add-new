# Handoff: fixed destructive bug in `git-add-new`

Session date: 2026-12-05
Branch: `kilo/wandering-velvet-ieb` (uncommitted working-tree changes)
Repo: `/workspace/app` (`fossilet/git-add-new`)
Base commit: `ca3d096 Merge pull request #3 from fossilet/kilo/pearly-seal-tlg`

## Task that was done

The user asked to "解决遗留的一个问题" (fix a leftover problem). Two candidates were
offered via a question: GitHub issue #2 (ShellCheck CI + test script) and a real
data-loss bug. **The user chose the real bug.** Issue #2 remains open and untouched.

## The bug (now fixed)

`git-add-new` staged files with `mv file backup → touch file → git add → mv backup file`.
For a file excluded by `.gitignore`, `git add` always fails, and `set -e` aborts the
script before the restore step:

```
$ git add-new ignored.txt
# before fix:
ignored.txt                          -> 0 bytes (content gone from worktree)
ignored.txt.git-add-new-backup.$$    -> original content stranded here
```

A second, latent defect masked by the first: `git ls-files --others --exclude-standard -- <path>`
exits **0** for tracked, ignored, and non-existent paths (verified empirically on
git 2.47.3). So the script's "only process untracked files" filter never actually
filtered anything, and every path reached the `mv`.

## What changed

Three files modified, nothing committed:

| File | Change |
| --- | --- |
| `git-add-new` | Rewritten staging logic (core fix) |
| `README.md` | Describes the new mechanism; documents ignored-file behavior |
| `AGENTS.md` | Architecture/key-logic bullets updated |

`git diff --stat`: `AGENTS.md 15 +++--`, `README.md 28 ++++---`, `git-add-new 185 ++++---`
(166 insertions, 62 deletions).

### New staging mechanism

The working tree is never touched. An empty blob is written straight into the index:

```bash
printf '%s %s\t%s\0' "$mode" "$empty_blob" "$rel_path" \
  | git -C "$repo_root" update-index -z --add --index-info
```

Why: a failure can no longer truncate a file, and the recorded mode is controllable
(`100644`, `100755`, `120000`) instead of being derived from a `touch`ed placeholder.

### Other behavior changes in `git-add-new`

- **Ignored files are skipped with a warning**, not attempted and not destroyed:
  `File '<path>' is ignored, skipping (remove the ignore rule or use 'git add -f')`.
  Detection: first `git ls-files --others --full-name -z --error-unmatch -- ":(literal)$f"`,
  then a second pass adding `--exclude-standard`; if the first matches but the second
  does not, the path is ignored.
- **Tracked/untracked classification uses exit codes**, via `--error-unmatch` on both
  `--others` and `--cached`, because plain `ls-files -- <path>` returns 0 regardless.
- **Literal pathspecs everywhere** (`:(literal)`): names like `*.log`, `-dash.txt`,
  `$(x).txt`, `a,b sp.txt`, embedded newlines/tabs are treated as exact filenames.
- **Modes preserved**: symlink → `120000`, executable → `100755` (unless
  `core.filemode=false`), else `100644`. Old code turned symlinks into regular files
  and produced spurious `old mode/new mode` hunks for executables.
- **De-duplication on the resolved repo-relative path**, so `./a.txt` and `a.txt`
  count once (replaces the old raw-string dedup).
- **Subdirectory-safe**: `git rev-parse --show-toplevel` + `git -C "$repo_root"`, so
  running from a subdir indexes `sub/file` rather than a bogus relative path. Bare
  repositories error out with "Not inside a Git working tree".
- **Exit codes**: missing paths, directories, and paths outside the repo increment a
  failure counter and the script exits 1. `-A` with no untracked files exits 0 with
  `No untracked files to add.`; an all-skipped run prints `Nothing staged.`
- **Empty blob is created lazily** (`git hash-object -w --stdin </dev/null` on first
  real staging), so skip-only runs do not write to the object database.
- Kept Bash 3.2 compatibility (no associative arrays; linear scans;
  `${arr[@]+"${arr[@]}"}` guards, matching the existing style from commit `dda3e4e`).
- `mktemp` scratch file + `trap` for NUL-delimited Git output; no `eval`/word-splitting
  on paths.

## Verification performed

Manual tests only, in throwaway repos under `/tmp/kilo2` (all deleted afterwards).
No test suite exists yet. `bash -n git-add-new` passes. **ShellCheck was not run —
not installed in this container.** Coverage exercised:

- The original repro (ignored file) — content intact, zero leftover backup files
- Single file, multiple files, duplicate args (`x.txt` vs `./x.txt`)
- `-A`, including from a subdirectory, respecting nested `.gitignore`
- Already-tracked file skipped; non-existent path reported; directory reported
- Absolute path outside the repo rejected
- `-A` combined with paths → error/usage; unknown option; `-h`; no args; outside any repo
- Symlink, executable file, `core.filemode=false`
- Filenames: spaces, commas, backslashes, `$(...)`, leading `-`, `*.log`, newline, tab
- Idempotent re-run on an already-staged-empty file
- Bare repository

## What is NOT done / suggested next steps

1. **Nothing is committed.** All three files are modified in the working tree on
   `kilo/wandering-velvet-ieb`. Run `git diff` before committing to confirm intent.
2. **No tests were added.** GitHub issue #2 asks for exactly this: a GitHub Actions
   workflow running ShellCheck plus a test script that exits non-zero on failure, with
   cases for single file, multiple files, duplicate paths, `-A` (respects `.gitignore`),
   tracked-file skip, non-existent path, and `-A`/path mutual exclusivity. That issue is
   still open and is the natural follow-up. Note its acceptance list does **not** include
   the ignored-file case or the mode/symlink cases — worth adding them.
3. **ShellCheck is unverified.** The repo previously claimed `shellcheck git-add-new`
   passes (per issue #2). The rewrite adds `local`-free function bodies and new quoting;
   run ShellCheck before relying on that claim.
4. Only tested on Bash 5.2.37 / git 2.47.3 (Linux). The Bash 3.2 claim is by
   construction, not by execution — no macOS available.
5. `-A` mode passes paths from `git ls-files --others` back through the literal-pathspec
   resolution path, which re-runs 2–3 Git commands per file. Fine for normal repos,
   potentially slow for very large untracked sets; could be optimized to trust the
   `-A` list directly.

## Key facts for the next agent

- The repo has **no build/test/lint commands** — it is one standalone Bash script.
- `var/todo.md` referenced in `AGENTS.md` **does not exist** in the working tree.
- The script is invoked by Git as `git add-new`; install by copying `git-add-new` to a
  `PATH` directory.
- Do not reintroduce `mv`/`touch` staging: that is the bug that was fixed.
- Git semantics that drove this fix, if you need to re-verify:
  - `git ls-files -- <path>` and `git ls-files --others -- <path>` exit 0 even with no match;
    add `--error-unmatch` to get a meaningful exit code.
  - `git check-ignore` does **not** support `:(literal)` pathspec magic, so literal
    matching has to go through `ls-files` instead.
  - `git update-index --add --index-info` takes repo-root-relative paths; the safest
    form is `git -C <root> update-index -z --add --index-info` fed with NUL-terminated
    `"<mode> <blob>\t<path>"` records.
