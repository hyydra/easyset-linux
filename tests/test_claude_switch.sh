#!/usr/bin/env bash
# Claude Desktop switch script: only the dry run and the refusals (it never closes anything here).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT"
S=desktop/claude-desktop/switch-to-official.sh

H="$SB/home"; mkdir -p "$H/old" "$H/bin" "$H/apps" "$SB/bin"
touch "$H/bin/claude-desktop"
printf '[Desktop Entry]\nExec=%s/bin/claude-desktop %%U\n' "$H" > "$H/apps/claude.desktop"
printf '[Desktop Entry]\nExec=/usr/bin/other\n' > "$H/apps/other.desktop"
printf '#!/bin/sh\nexit 0\n' > "$SB/bin/dpkg"; chmod +x "$SB/bin/dpkg"
printf '#!/bin/sh\n' > "$SB/new"; chmod +x "$SB/new"
export CLAUDE_OLD_DIR="$H/old" CLAUDE_OLD_WRAPPER="$H/bin/claude-desktop" XDG_DATA_HOME="$SB/data"
mkdir -p "$SB/data"; ln -s "$H/apps" "$SB/data/applications"
export CLAUDE_NEW_BIN="$SB/new"

PATH="$SB/bin:$PATH" bash $S --dry-run > "$SB/out" 2>&1
assert_eq "$?" 0 "dry run exits 0"
assert_contains "$SB/out" "$H/old" "the old directory is listed"
assert_contains "$SB/out" "$SB/data/applications/claude.desktop" "the old desktop entry is listed"
assert_lacks "$SB/out" "other.desktop" "unrelated desktop entries are left alone"
assert_contains "$SB/out" "nothing is closed or removed" "a dry run changes nothing"
assert_file "$H/old" "old directory still there after the dry run"

printf '#!/bin/sh\nexit 1\n' > "$SB/bin/dpkg"
PATH="$SB/bin:$PATH" bash $S --dry-run > "$SB/out" 2>&1
assert_eq "$?" 1 "refuses when the official package is not installed"
assert_contains "$SB/out" "not installed" "and says why"
finish
