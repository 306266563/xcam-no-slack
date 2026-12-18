#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM

MODDIR="$TMP/module"
mkdir -p "$MODDIR/config" "$MODDIR/run" "$MODDIR/system/bin" "$TMP/bin"
cp "$ROOT/system/bin/xcam_common.sh" "$TMP/xcam_common.sh"
cp "$ROOT/system/bin/xcam-conf-write" "$MODDIR/system/bin/xcam-conf-write"
XC_STAGE=test
XC_LOG="$TMP/test.log"
XC_CONF_WRITE_TRACE=1
export MODDIR XC_STAGE XC_LOG XC_CONF_WRITE_TRACE

cat > "$MODDIR/config/xcam.conf" <<'EOF'
DEBUG=false
DEFAULT_ONLY=from-default
EOF

cat > "$MODDIR/run/applied.conf" <<'EOF'
# user comment
DEBUG=true
DEBUG_EXTRA=keep
OTHER=old
DEBUG=false
EOF

. "$TMP/xcam_common.sh"
xc_conf_init

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$1"; }

[ "$(xc_conf DEFAULT_ONLY)" = "from-default" ] || fail "default config read"
[ "$(xc_conf DEBUG)" = "false" ] || fail "last existing value read"
[ "$(xc_conf DEBUG_EXTRA)" = "keep" ] || fail "prefix-collision read"
[ "$(xc_conf OTHER)" = "old" ] || fail "runtime override read"

xc_conf_set DEBUG true || fail "update existing setting"
[ "$(xc_conf DEBUG)" = "true" ] || fail "readback after update"
xc_conf_seed DEBUG false || fail "seed existing setting"
[ "$(xc_conf DEBUG)" = "true" ] || fail "seed must preserve existing setting"
xc_conf_seed ADDED_BY_UPGRADE default-value || fail "seed missing upgrade default"
[ "$(xc_conf ADDED_BY_UPGRADE)" = "default-value" ] || fail "read seeded upgrade default"
[ "$(grep -c '^DEBUG=' "$XC_CONF_APPLIED")" -eq 1 ] || fail "duplicate key removal"
grep -q '^DEBUG_EXTRA=keep$' "$XC_CONF_APPLIED" || fail "preserve prefix-related key"
grep -q '^# user comment$' "$XC_CONF_APPLIED" || fail "preserve user comment"

xc_conf_set OTHER 'value=with=equals' || fail "write value containing equals"
[ "$(xc_conf OTHER)" = 'value=with=equals' ] || fail "read value containing equals"

if xc_conf_set 'BAD.KEY' value; then fail "reject invalid key"; fi
if xc_conf_set 'BAD=KEY' value; then fail "reject equals in key"; fi

_lf="$(printf '\nX')"
_lf="${_lf%X}"
_cr="$(printf '\r')"
if xc_conf_set NEWLINE "before${_lf}after"; then fail "reject newline value"; fi
if xc_conf_set CARRIAGE "before${_cr}after"; then fail "reject carriage return value"; fi

_pids=""
: > "$XC_CONF_APPLIED.trace"
for _n in 1 2 3 4 5 6; do
	(xc_conf_set "RACE_$_n" "value-$_n") &
	_pids="$_pids $!"
done
for _pid in $_pids; do
	if ! wait "$_pid"; then
		printf 'LOCK: %s\n' "$(cat "$XC_CONF_APPLIED.lock.link" 2>/dev/null || printf none)" >&2
		cat "$XC_CONF_APPLIED" >&2 || true
		cat "$XC_CONF_APPLIED.trace" >&2 || true
		fail "concurrent configuration write (pid=$_pid)"
	fi
done
for _n in 1 2 3 4 5 6; do
	_actual="$(xc_conf "RACE_$_n")"
	if [ "$_actual" != "value-$_n" ]; then
		printf 'MISSING: RACE_%s actual=%s expected=%s\n' "$_n" "$_actual" "value-$_n" >&2
		printf 'LOCK: %s\n' "$(cat "$XC_CONF_APPLIED.lock/pid" 2>/dev/null || printf none)" >&2
		cat "$XC_CONF_APPLIED" >&2 || true
		cat "$XC_CONF_APPLIED.trace" >&2 || true
		fail "concurrent value $_n persisted"
	fi
done
[ ! -e "${XC_CONF_APPLIED}.lock.link" ] || fail "hard-link lock was not released"
xc_conf_set LOCK_RELEASE checked || fail "writer lock could not be reacquired"
[ "$(xc_conf LOCK_RELEASE)" = "checked" ] || fail "write after lock release"
[ ! -e "${XC_CONF_APPLIED}.lock.link" ] || fail "hard-link lock remained after follow-up write"
[ -z "$(find "$MODDIR/run" \( -name 'applied.conf.tmp.*' -o -name 'applied.conf.lock.link.token.*' \) -print -quit)" ] || fail "temporary files and lock token cleaned up"

pass "runtime config read/write, key isolation, atomic updates, duplicate cleanup and six-writer hard-link-lock concurrency"
