#!/usr/bin/env bash
# tools/bump-os-alarm.sh: Bump OS never fails unseen. A failure opens one
# "Bump OS is failing" issue, or comments on the one open; the next success
# closes it. A stand-in for GitHub's API (curl), no network. Needs bash,
# jq.
set -uo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
S=$ROOT/tools/bump-os-alarm.sh
PASS=0 FAIL=0
ok() { if eval "$2"; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1"; fi; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export work

# curl: records "METHOD PATH BODY" lines in $work/calls; open issues from
# $work/issues.
mkdir -p "$work/bin"
cat >"$work/bin/curl" <<'C'
#!/usr/bin/env bash
out= method=GET data= url=
while (($#)); do
    case $1 in
        -o) out=$2; shift ;;
        -X) method=$2; shift ;;
        --data-binary) data=$2; shift ;;
        -w | -H | --retry | --retry-delay) shift ;;
        http*) url=$1 ;;
    esac
    shift
done
p=${url#https://api.test/repos/simurlabs/simurvan-themes}
echo "$method $p $data" >>"$work/calls"
code=200 body='{}'
case "$method $p" in
    "GET /issues?state=open&per_page=100&page="*) body=$(cat "$work/issues${p##*page=}" 2>/dev/null || echo '[]') ;;
    "POST /issues") code=201 body='{"number":12}' ;;
    "POST /issues/"*"/comments") code=201 ;;
    "PATCH /issues/"*) ;;
    *) code=404 ;;
esac
printf '%s' "$body" >"$out"
printf '%s' "$code"
C
chmod +x "$work/bin/curl"
export PATH="$work/bin:$PATH" ALARM_API=https://api.test GH_TOKEN=t RUN_URL=https://runs/9
run() { rm -f "$work/calls"; touch "$work/calls"; bash "$S" "$@" >"$work/out" 2>&1; }
none() { rm -f "$work"/issues*; echo '[{"number":3,"title":"Something else"},{"number":4,"title":"Bump OS is failing","pull_request":{}}]' >"$work/issues1"; }
one() { rm -f "$work"/issues*; echo '[{"number":3,"title":"Something else"},{"number":8,"title":"Bump OS is failing"}]' >"$work/issues1"; }
later() { # the alarm on page 2, behind 100 newer issues
    rm -f "$work"/issues*
    jq -n '[range(100) | {number: (1000 + .), title: "Other"}]' >"$work/issues1"
    echo '[{"number":8,"title":"Bump OS is failing"}]' >"$work/issues2"
}

none; run failure; rc=$?
ok "failure, no issue: opens one" "((rc == 0)) && grep -q '^POST /issues {\"title\":\"Bump OS is failing\"' $work/calls && grep -q 'opened #12' $work/out"
ok "... naming the run" "grep '^POST /issues ' $work/calls | grep -q 'https://runs/9'"
ok "... a pull request of that title is not the issue" "! grep -q '/issues/4' $work/calls"
one; run failure; rc=$?
ok "failure, issue open: one comment, no second issue" "((rc == 0)) && grep -q '^POST /issues/8/comments .*Failed again: https://runs/9' $work/calls && ! grep -q '^POST /issues ' $work/calls"
one; run success; rc=$?
ok "success, issue open: comments and closes it" "((rc == 0)) && grep -q '^POST /issues/8/comments .*Passed again' $work/calls && grep -q '^PATCH /issues/8 {\"state\":\"closed\"' $work/calls"
later; run failure; rc=$?
ok "the issue on a later page: found, commented, no duplicate (Greptile #2)" "((rc == 0)) && grep -q '^POST /issues/8/comments' $work/calls && ! grep -q '^POST /issues ' $work/calls && grep -q 'page=2' $work/calls"
later; run success; rc=$?
ok "... and closed by the next success" "((rc == 0)) && grep -q '^PATCH /issues/8 ' $work/calls"
none; run success; rc=$?
ok "success, no issue: nothing written" "((rc == 0)) && ! grep -qE '^(POST|PATCH)' $work/calls"
none; run skipped; rc=$?
ok "any other result: refused" "((rc == 1)) && grep -q usage $work/out"
none; GH_TOKEN='' run failure
# shellcheck disable=SC2034  # read by ok, through eval
rc=$?
ok "no token: refused" "((rc == 1)) && grep -q 'GH_TOKEN is not set' $work/out"

echo "bump-os-alarm: $PASS passed, $FAIL failed"
((FAIL == 0))
