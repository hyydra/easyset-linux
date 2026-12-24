#!/usr/bin/env bash
# Hardware profile lookup from hardware/profiles.tsv (sandboxed DMI data).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT"
source hardware/generic/profile.sh

D="$SB/dmi"; mkdir -p "$D"
export EASYLINUX_DMI_DIR="$D"
echo LENOVO > "$D/sys_vendor"; echo 20KES1F400 > "$D/product_name"; echo "ThinkPad X280" > "$D/product_version"
assert_eq "$(hw_profile)" thinkpad-x280 "the X280 is recognised from the shipped table"

echo "ThinkPad T14" > "$D/product_version"
assert_eq "$(hw_profile)" generic "an unlisted model is generic"

printf '# test table\nfoo-laptop\tproduct_name\t^FooBook 1[0-9]$\treported\tnote\nthinkpad-x280\tproduct_version\tThinkPad X280\tverified\tnote\n' > "$SB/p.tsv"
export EASYLINUX_PROFILES="$SB/p.tsv"
echo "FooBook 13" > "$D/product_name"
assert_eq "$(hw_profile)" foo-laptop "a new model is one table row (regex on any DMI field)"
echo "FooBook 9" > "$D/product_name"
assert_eq "$(hw_profile)" generic "the regex must match"
echo "ThinkPad X280" > "$D/product_version"
assert_eq "$(hw_profile)" thinkpad-x280 "the first matching row wins"

echo "-- overrides"
EASYLINUX_HARDWARE=generic assert_eq "$(EASYLINUX_HARDWARE=generic hw_profile)" generic "EASYLINUX_HARDWARE forces a profile"
echo "ThinkPad X280" > "$SB/ver"; echo "Other" > "$D/product_version"
assert_eq "$(EASYLINUX_DMI_FILE="$SB/ver" hw_profile)" thinkpad-x280 "EASYLINUX_DMI_FILE still overrides product_version"
finish
