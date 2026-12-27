#!/usr/bin/env bash
# X280 ALSA fix: optional modules cannot fail the snd line, and running it again changes nothing.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT" || exit 1
F=hardware/thinkpad-x280/fix-alsa-snd.sh
C="$SB/etc/alsa-base.conf"
M='/sbin/modprobe --quiet --use-blacklist'
STACK=' 2>/dev/null || true'

conf() {    # conf <text after snd-ioctl32>
    cat > "$C" << CONF
install sound-slot-0 /sbin/modprobe snd-card-0
install snd /sbin/modprobe --ignore-install snd \$CMDLINE_OPTS && { $M snd-ioctl32$1 ; $M snd-seq ; }
install snd-pcm /sbin/modprobe --ignore-install snd-pcm \$CMDLINE_OPTS && { $M snd-pcm-oss ; : ; }
install snd-via82xx /sbin/modprobe --ignore-install snd-via82xx \$CMDLINE_OPTS && { $M snd-seq ; }
CONF
}
# run the snd line with a fake modprobe that fails for the modules named in $FAIL
printf '#!/bin/sh\nfor m; do :; done\ncase " $FAIL " in *" $m "*) exit 1;; esac\n' > "$SB/bin/modprobe"
chmod +x "$SB/bin/modprobe"
snd_rc() {
    local cmd
    cmd="$(sed -n 's/^install snd //p' "$C" | sed "s#/sbin/modprobe#$SB/bin/modprobe#g")"
    FAIL="$1" sh -c "$cmd" 2>/dev/null; echo $?
}

echo "-- ALSA snd line"
conf ""
assert_eq "$(snd_rc "snd-ioctl32 snd-seq")" 1 "the packaged line fails without the optional modules"
grep -v '^install snd ' "$C" > "$SB/others"
bash "$F" "$C" > /dev/null
cp "$C" "$SB/fixed"
assert_eq "$(snd_rc "snd-ioctl32 snd-seq")" 0 "missing optional modules are no error"
assert_eq "$(snd_rc "snd")" 1 "a failure of snd itself is still reported"
assert_contains "$C" "$M snd-seq ; : ; }" "snd-seq is still loaded when available"
assert_eq "$(grep -v '^install snd ' "$C")" "$(cat "$SB/others")" "other lines are untouched"

bash "$F" "$C" > /dev/null; bash "$F" "$C" > /dev/null
assert_eq "$(cat "$C")" "$(cat "$SB/fixed")" "running it again changes nothing"

for n in 1 3; do
    s=""; for ((i = 0; i < n; i++)); do s="$s$STACK"; done
    conf "$s"
    bash "$F" "$C" > /dev/null
    assert_eq "$(cat "$C")" "$(cat "$SB/fixed")" "$n added '|| true' from earlier versions cleaned up"
done

if bash "$F" "$SB/etc/none.conf"; then ok "no ALSA config: nothing to do"; else bad "no ALSA config: nothing to do"; fi
assert_no_file "$SB/etc/none.conf" "no ALSA config: none is created"
assert_contains hardware/thinkpad-x280/fix-system-errors.sh "fix-alsa-snd.sh" "the X280 fixes use it"
finish
