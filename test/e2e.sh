#!/usr/bin/env bash
#
# End-to-end tests for git-add-new.
#
# Each case builds a throwaway Git repository in a temporary directory, runs the
# plugin, and asserts on the resulting working tree, index and exit status.
#
# The script exits non-zero if any assertion fails, so it can run in CI.

set -uo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
PLUGIN="$SCRIPT_DIR/../git-add-new"

if [ ! -x "$PLUGIN" ]; then
    echo "Cannot find executable plugin at $PLUGIN" >&2
    exit 1
fi
PLUGIN=$(cd "$(dirname "$PLUGIN")" && pwd)/$(basename "$PLUGIN")

# --- Test harness -----------------------------------------------------------

pass=0
fail=0
current=''
tmp_root=''
orig_dir=$(pwd)

cleanup() {
    cd "$orig_dir" 2>/dev/null || true
    if [ -n "$tmp_root" ] && [ -d "$tmp_root" ]; then
        rm -rf "$tmp_root"
    fi
}
trap cleanup EXIT

# A fresh directory holding one isolated repo plus an isolated HOME/XDG so the
# user's global gitignore and config cannot influence the results. Changes into
# the repo, so test bodies can use plain relative paths.
new_repo() {
    current="$1"
    repo="$tmp_root/$current/repo"
    mkdir -p "$repo" "$tmp_root/$current/home" "$tmp_root/$current/xdg"
    cd "$repo" || return 1
    isolated_git init -q
    isolated_git config user.email test@example.com
    isolated_git config user.name "Test"
}

# Run git under the same hermetic environment as the plugin, so fixture setup
# cannot be affected by the caller's global ignore rules or config either.
isolated_git() {
    HOME="$tmp_root/$current/home" \
        XDG_CONFIG_HOME="$tmp_root/$current/xdg" \
        GIT_CONFIG_NOSYSTEM=1 \
        git "$@"
}

# Run the plugin inside the current repo with a hermetic git environment.
run_plugin() {
    (
        cd "$repo" || exit 1
        HOME="$tmp_root/$current/home" \
            XDG_CONFIG_HOME="$tmp_root/$current/xdg" \
            GIT_CONFIG_NOSYSTEM=1 \
            "$PLUGIN" "$@"
    )
}

run_plugin_expect_exit() {
    local want="$1"
    shift
    run_plugin "$@" >/dev/null 2>&1
    local got=$?
    if [ "$got" -eq "$want" ]; then
        ok "exit status $want"
    else
        bad "expected exit $want, got $got"
    fi
}

ok() {
    pass=$((pass + 1))
    printf 'ok   %s: %s\n' "$current" "$1"
}

bad() {
    fail=$((fail + 1))
    printf 'FAIL %s: %s\n' "$current" "$1"
}

assert_eq() {
    local want="$1" got="$2" msg="$3"
    if [ "$want" = "$got" ]; then
        ok "$msg"
    else
        bad "$msg (want [$want], got [$got])"
    fi
}

assert_file_content() {
    local file="$1" want="$2" msg="$3"
    local got=''
    [ -f "$file" ] && got=$(cat "$file")
    assert_eq "$want" "$got" "$msg"
}

# Index entry for a path, e.g. "100755 <sha> 0<TAB>path".
index_entry() {
    (cd "$repo" && isolated_git ls-files -s -- "$1" 2>/dev/null)
}

assert_staged_empty() {
    local path="$1" msg="$2"
    local size
    size=$(cd "$repo" && isolated_git cat-file -s ":$path" 2>/dev/null)
    assert_eq "0" "$size" "$msg (staged blob empty)"
}

assert_not_staged() {
    local path="$1" msg="$2"
    local entry
    entry=$(index_entry "$path")
    if [ -z "$entry" ]; then
        ok "$msg"
    else
        bad "$msg (unexpectedly staged: $entry)"
    fi
}

# --- Test cases -------------------------------------------------------------

test_single_file() {
    new_repo "single file"
    printf 'hello world\n' >a.txt
    run_plugin_expect_exit 0 a.txt
    assert_eq "100644" "$(index_entry a.txt | cut -d' ' -f1)" "mode is 100644"
    assert_staged_empty a.txt "content staged as empty"
    assert_file_content a.txt 'hello world' "worktree content intact"
}

test_multiple_files() {
    new_repo "multiple files"
    printf 'one\n' >a.txt
    printf 'two\n' >b.txt
    run_plugin_expect_exit 0 a.txt b.txt
    assert_staged_empty a.txt "a.txt staged empty"
    assert_staged_empty b.txt "b.txt staged empty"
    assert_file_content a.txt 'one' "a.txt intact"
    assert_file_content b.txt 'two' "b.txt intact"
}

test_duplicate_paths() {
    new_repo "duplicate paths"
    printf 'dup\n' >d.txt
    run_plugin_expect_exit 0 d.txt ./d.txt
    assert_eq "1" "$(index_entry d.txt | wc -l | tr -d ' ')" "only one index entry"
    assert_file_content d.txt 'dup' "d.txt intact"
}

test_add_all_respects_gitignore() {
    new_repo "-A respects .gitignore"
    printf 'ignored.txt\n' >.gitignore
    printf 'secret\n' >ignored.txt
    printf 'keep\n' >kept.txt
    run_plugin_expect_exit 0 -A
    assert_staged_empty kept.txt "kept.txt staged empty"
    assert_not_staged ignored.txt "ignored.txt not staged"
    assert_file_content ignored.txt 'secret' "ignored.txt intact"
}

test_tracked_file_skipped() {
    new_repo "tracked file skipped"
    printf 'tracked\n' >tracked.txt
    (cd "$repo" && isolated_git add tracked.txt && isolated_git commit -qm init)
    run_plugin_expect_exit 0 tracked.txt
    # The tracked file must be untouched: it keeps its real content in the index.
    local staged
    staged=$(cd "$repo" && isolated_git show :tracked.txt)
    assert_eq "tracked" "$staged" "tracked file index content unchanged"
}

test_nonexistent_path() {
    new_repo "non-existent path"
    run_plugin_expect_exit 1 nope.txt
}

test_mutual_exclusivity() {
    new_repo "-A plus path rejected"
    printf 'x\n' >x.txt
    run_plugin_expect_exit 1 -A x.txt
}

test_ignored_explicit_path() {
    new_repo "explicit ignored path"
    printf 'secret.txt\n' >.gitignore
    printf 'secret\n' >secret.txt
    run_plugin_expect_exit 0 secret.txt
    assert_not_staged secret.txt "ignored file not staged"
    assert_file_content secret.txt 'secret' "ignored file content intact"
}

test_directory_argument() {
    new_repo "directory argument"
    mkdir somedir
    printf 'f\n' >somedir/f.txt
    run_plugin_expect_exit 1 somedir
}

test_symlink_mode() {
    new_repo "symlink mode"
    printf 'target\n' >target.txt
    ln -s target.txt link
    run_plugin_expect_exit 0 link
    assert_eq "120000" "$(index_entry link | cut -d' ' -f1)" "mode is 120000"
    # A symlink is staged as-is: the blob holds its target, not empty content.
    local staged
    staged=$(cd "$repo" && isolated_git cat-file -p :link)
    assert_eq "target.txt" "$staged" "staged blob is the link target"
    assert_eq "target.txt" "$(readlink "$repo/link")" "symlink preserved in worktree"
    # Only one status letter: the staged target matches the worktree link.
    assert_eq "A" "$(cd "$repo" && isolated_git status --short -- link | cut -c1)" \
        "symlink shows a single staged change"
}

test_executable_mode() {
    new_repo "executable mode"
    printf '#!/bin/sh\n' >run.sh
    chmod +x run.sh
    run_plugin_expect_exit 0 run.sh
    assert_eq "100755" "$(index_entry run.sh | cut -d' ' -f1)" "mode is 100755"
}

test_literal_glob_name() {
    new_repo "literal glob filename"
    printf 'literal\n' >'a*.txt'
    printf 'other\n' >a1.txt
    run_plugin_expect_exit 0 'a*.txt'
    assert_staged_empty 'a*.txt' "literal name staged empty"
    assert_not_staged a1.txt "glob-named sibling not staged"
    assert_file_content a1.txt 'other' "sibling content intact"
}

test_leading_dash() {
    new_repo "leading dash filename"
    printf 'dash\n' >./-dash.txt
    run_plugin_expect_exit 0 -- -dash.txt
    assert_staged_empty -dash.txt "dash-named file staged empty"
    assert_file_content ./-dash.txt 'dash' "dash-named file intact"
}

test_subdirectory_invocation() {
    new_repo "subdirectory invocation"
    mkdir sub
    printf 'nested\n' >sub/nested.txt
    (
        cd "$repo/sub" || exit 1
        HOME="$tmp_root/$current/home" \
            XDG_CONFIG_HOME="$tmp_root/$current/xdg" \
            GIT_CONFIG_NOSYSTEM=1 \
            "$PLUGIN" nested.txt >/dev/null 2>&1
    )
    assert_eq "1" "$(index_entry sub/nested.txt | wc -l | tr -d ' ')" "staged at sub/nested.txt"
    assert_file_content sub/nested.txt 'nested' "nested content intact"
}

test_no_untracked_files() {
    new_repo "-A with nothing to add"
    printf 'tracked\n' >tracked.txt
    (cd "$repo" && isolated_git add tracked.txt && isolated_git commit -qm init)
    run_plugin_expect_exit 0 -A
}

test_failure_restores_content() {
    new_repo "failure restores content"
    printf 'precious\n' >f.txt
    # A git wrapper that fails only on `add`, simulating a staging error.
    local real_git bindir
    real_git=$(command -v git)
    bindir="$tmp_root/$current/bin"
    mkdir -p "$bindir"
    {
        printf '#!/bin/sh\n'
        # shellcheck disable=SC2016  # written literally into the wrapper script
        printf 'for a in "$@"; do [ "$a" = "add" ] && exit 1; done\n'
        printf 'exec %s "$@"\n' "$real_git"
    } >"$bindir/git"
    chmod +x "$bindir/git"
    (
        cd "$repo" || exit 1
        HOME="$tmp_root/$current/home" \
            XDG_CONFIG_HOME="$tmp_root/$current/xdg" \
            GIT_CONFIG_NOSYSTEM=1 \
            PATH="$bindir:$PATH" \
            "$PLUGIN" f.txt >/dev/null 2>&1
    )
    local rc=$?
    assert_eq "1" "$rc" "exit status 1 on staging failure"
    assert_file_content f.txt 'precious' "content restored after failure"
    local leftovers
    leftovers=$(find "$repo" -maxdepth 1 -name '*.git-add-new-backup.*' | wc -l | tr -d ' ')
    assert_eq "0" "$leftovers" "no backup file left behind"
}

# --- Runner -----------------------------------------------------------------

require_git() {
    if ! command -v git >/dev/null 2>&1; then
        echo "git is required to run these tests" >&2
        exit 1
    fi
}

main() {
    require_git
    tmp_root=$(mktemp -d "${TMPDIR:-/tmp}/git-add-new-tests.XXXXXX")

    test_single_file
    test_multiple_files
    test_duplicate_paths
    test_add_all_respects_gitignore
    test_tracked_file_skipped
    test_nonexistent_path
    test_mutual_exclusivity
    test_ignored_explicit_path
    test_directory_argument
    test_symlink_mode
    test_executable_mode
    test_literal_glob_name
    test_leading_dash
    test_subdirectory_invocation
    test_no_untracked_files
    test_failure_restores_content

    printf '\n%d passed, %d failed\n' "$pass" "$fail"
    if [ "$fail" -gt 0 ]; then
        exit 1
    fi
}

main "$@"
