#!/usr/bin/env bash
set -euo pipefail
cli=$PWD/bin/lineguard
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
export XDG_CONFIG_HOME=$tmp/cfg
checks=0
expect() {
    local expected=$1 rc=0
    shift
    "$cli" "$@" >out 2>err || rc=$?
    if [[ $rc != "$expected" ]]; then
        echo "FAIL $* expected $expected got $rc"
        cat err
        exit 1
    fi
    ((++checks))
}
printf 'abc\r\nok\n' >data
sample=(lint data)
expect 0 --limit 3 check data
expect 3 --limit 2 check data
printf 'a \r\nb\0\nc' >bad
expect 0 lint bad
grep -q whitespace out
grep -q NUL out
grep -q missing-LF out
expect 3 --output alert check bad
grep -qx 'lines=3 flagged=3' alert
expect 0 summary - </dev/null
grep -qx 'lines=0 flagged=0' out
expect 1 lint absent

expect 0 --help
expect 2 nonsense x
expect 2 --limit -1 "${sample[@]}"
echo 'limit=$(touch unsafe)' >config
expect 2 --config config "${sample[@]}"
[[ ! -e unsafe ]]
echo 'color=always' >config
expect 0 --config config "${sample[@]}"
[[ $(<out) == *$'\033'* ]]
expect 0 --config config --plain "${sample[@]}"
[[ $(<out) != *$'\033'* ]]
expect 0 --quiet "${sample[@]}"
[[ ! -s out ]]
expect 0 --dry-run --output report "${sample[@]}"
[[ ! -e report ]]
exec 8<.
flock -n 8
expect 75 --output report "${sample[@]}"
exec 8<&-
expect 0 --output report "${sample[@]}"
[[ -s report ]]
cp report original
expect 1 --output report "${sample[@]}"
cmp original report
printf 'x\r\ny\t\r\n\0\n' >bytes
expect 0 lint bytes
grep -qx 'lines=3 flagged=2' out
grep -qx 'line=3 bytes=1 NUL' out
echo "PASS $checks exit checks plus content assertions"
