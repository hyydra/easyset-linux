#!/usr/bin/env bash
# The package updates itself (sandboxed: fake apt-get and systemctl, no root).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
AU="$TEST_ROOT/desktop/update/auto-update.sh"
export ES_ROOT="$SB/r"; mkdir -p "$SB/bin" "$ES_ROOT/etc/apt/sources.list.d" "$ES_ROOT/etc/easyset"
for c in apt-get systemctl; do printf '#!/bin/sh\necho "%s $*" >> "%s/log"\n' "$c" "$SB" > "$SB/bin/$c"; chmod +x "$SB/bin/$c"; done
au() { : > "$SB/log"; PATH="$SB/bin:$PATH" bash "$AU" "$@" > "$SB/out" 2>&1; }
LIST="$ES_ROOT/etc/apt/sources.list.d/easyset-auto.list"

echo "-- setup when the package is installed"
au setup; au setup
assert_contains "$LIST" "deb [signed-by=/usr/share/keyrings/easyset-archive-keyring.gpg] https://hyydra.github.io/easyset-linux stable main" "the signed repo is added"
assert_contains "$SB/log" "enable --now easyset-update.timer" "the daily timer is started"
au run
assert_contains "$SB/log" "sourcelist=$LIST -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0 update" "only the easyset repo is refreshed"
assert_contains "$SB/log" "force-confold install --only-upgrade easyset" "only easyset is upgraded, the user's config files stay"

echo "-- a repo that the user added by hand"
rm -f "$LIST"; HAND="$ES_ROOT/etc/apt/sources.list.d/easyset.list"
echo "deb [signed-by=/usr/share/keyrings/easyset.gpg] https://hyydra.github.io/easyset-linux stable main" > "$HAND"
au setup
assert_no_file "$LIST" "is not added a second time (apt would refuse two keys)"
au remove
assert_file "$HAND" "and stays when the package is removed"
rm -f "$HAND"

echo "-- AUTO_UPDATE=0"
echo AUTO_UPDATE=0 > "$ES_ROOT/etc/easyset/easyset.conf"
au setup
assert_no_file "$LIST" "no repo is added"
assert_contains "$SB/log" "disable --now easyset-update.timer" "the timer is stopped"
au run
assert_eq "$(cat "$SB/log")" "" "and nothing is installed"

echo "-- removing the package"
rm -f "$ES_ROOT/etc/easyset/easyset.conf"; au setup; au remove
assert_no_file "$LIST" "the added repo goes too"
assert_contains "$SB/log" "disable --now easyset-update.timer" "and the timer"
finish
