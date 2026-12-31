#!/usr/bin/env bash
# tools/bump-os.sh, Bump OS: the newest commit of main whose Check and
# Package both passed is proposed to simurlabs/os as the one pull request
# from bot/themes-bump, moving only `_commit` and `pkgver` (pkgrel back to
# 1) of packaging/simurvan-themes/PKGBUILD; nothing is written without a
# token, a green commit newer than the pin, or the recipe there. A
# stand-in for GitHub's API (curl), no network; this checkout's own
# history (fetch-depth: 0) as main. Needs bash, git, jq, base64, awk.
set -uo pipefail
REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TW=$(mktemp -d)
trap 'rm -rf -- "$TW"' EXIT
export TW
PASS=0 FAIL=0
ok() { if eval "$2"; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1"; fi; }
# The OS's recipe, as much of it as the script reads and writes.
OSREC=$TW/os-PKGBUILD
cat >"$OSREC" <<'R'
# shellcheck shell=bash disable=SC2034
pkgname=simurvan-themes
pkgver=0.0.0.r0.g00000000
pkgrel=3
_commit=0000000000000000000000000000000000000000
pkgdesc="Simurvan: the themes the desktop ships with"
R
HEAD=$(git -C "$REPO" rev-parse HEAD); PIN=$(git -C "$REPO" rev-parse HEAD^); export HEAD PIN
mkdir -p "$TW/bin" "$TW/f"
cat >"$TW/bin/curl" <<'S'
#!/usr/bin/env bash
out= method=GET data= url=
while (($#)); do case $1 in -o) out=$2; shift;; -X) method=$2; shift;; --data-binary) data=$2; shift;; -w|-H) shift;; http*) url=$1;; esac; shift; done
p=${url#https://api.example}; echo "$method $p" >>"$TW/calls"
code=200 f=
case "$method $p" in
 "GET /repos/simurlabs/os/git/ref/heads/main") echo '{"object":{"sha":"osmain"}}' >"$out";;
 "GET /repos/simurlabs/os/contents/packaging/simurvan-themes/PKGBUILD?ref=osmain")
   if [[ -f $TW/f/recipe ]]; then jq -n --arg c "$(base64 -w0 "$TW/f/recipe")" '{content:$c}' >"$out"; else code=404; echo '{}' >"$out"; fi;;
 "GET /repos/simurlabs/os/contents/packaging/simurvan-themes/PKGBUILD?ref=bumphead")
   jq -n --arg c "$(base64 -w0 "$TW/f/bumprecipe")" '{content:$c}' >"$out";;
 "GET /repos/simurlabs/simurvan-themes/actions/runs?"*) cp "$TW/f/runs" "$out";;
 "GET /repos/simurlabs/os/pulls?"*) cp "$TW/f/pulls" "$out";;
 "GET /repos/simurlabs/os/git/ref/heads/bot/themes-bump") if [[ -f $TW/f/bumpref ]]; then echo '{"object":{"sha":"bumphead"}}' >"$out"; else code=404; echo '{}' >"$out"; fi;;
 "GET /repos/simurlabs/os/git/commits/osmain") echo '{"tree":{"sha":"t0"},"parents":[]}' >"$out";;
 "GET /repos/simurlabs/os/git/commits/bumphead") echo '{"parents":[{"sha":"osmain"}]}' >"$out";;
 "GET /repos/simurlabs/os/git/trees/t0?recursive=1") echo '{"tree":[{"path":"packaging/simurvan-themes/PKGBUILD","mode":"100644"}]}' >"$out";;
 "POST /repos/simurlabs/os/git/blobs") printf '%s' "$data" >"$TW/blob"; echo '{"sha":"b1"}' >"$out"; code=201;;
 "POST /repos/simurlabs/os/git/trees") printf '%s' "$data" >"$TW/tree"; echo '{"sha":"t1"}' >"$out"; code=201;;
 "POST /repos/simurlabs/os/git/commits") printf '%s' "$data" >"$TW/commit"; echo '{"sha":"c1"}' >"$out"; code=201;;
 "POST /repos/simurlabs/os/git/refs") printf '%s' "$data" >"$TW/ref"; echo '{}' >"$out"; code=201;;
 "PATCH /repos/simurlabs/os/git/refs/heads/bot/themes-bump") printf '%s' "$data" >"$TW/ref"; echo '{}' >"$out";;
 "GET /repos/simurlabs/simurvan-themes/compare/"*) cp "$TW/f/compare" "$out";;
 "POST /repos/simurlabs/os/pulls") printf '%s' "$data" >"$TW/pr"; echo '{"html_url":"https://x/pull/9"}' >"$out"; code=201;;
 "PATCH /repos/simurlabs/os/pulls/7") printf '%s' "$data" >"$TW/pr"; echo '{"html_url":"https://x/pull/7"}' >"$out";;
 *) code=599; echo '{}' >"$out";;
esac
printf '%s' "$code"
S
chmod +x "$TW/bin/curl"
runs(){ # runs "sha path conclusion" ...
  local a=() l; for l in "$@"; do read -r s p c <<<"$l"; a+=("$(jq -n --arg s "$s" --arg p ".github/workflows/$p" --arg c "$c" '{head_sha:$s,path:$p,status:(if $c=="-" then "in_progress" else "completed" end),conclusion:(if $c=="-" then null else $c end),html_url:("https://runs/"+$p)}')"); done
  printf '%s\n' "${a[@]}" | jq -s '{workflow_runs:.}' >"$TW/f/runs"; }
sed -E "s/^_commit=.*/_commit=$PIN/" "$OSREC" >"$TW/f/recipe"
echo '[]' >"$TW/f/pulls"
jq -n --arg s "$HEAD" '{total_commits:1,html_url:"https://cmp",commits:[{sha:$s,html_url:"https://c",commit:{message:"docs: x\n\nbody"},author:{login:"itscallssh"}}]}' >"$TW/f/compare"
bump(){ rm -f "$TW"/{calls,pr,blob,ref,commit}; (cd "$REPO" && PATH="$TW/bin:$PATH" OS_TOKEN=t THEMES_TOKEN=t BUMP_API=https://api.example bash tools/bump-os.sh) >"$TW/out" 2>&1; }
V=$(cd "$REPO" && startdir=$PWD/packaging bash -c 'source packaging/PKGBUILD; pkgver')

(cd "$REPO" && OS_TOKEN='' bash tools/bump-os.sh) >"$TW/out" 2>&1
ok "no token: notice, status 0" "grep -q 'no token for simurlabs/os' $TW/out"

mv "$TW/f/recipe" "$TW/f/recipe.k"; runs "$HEAD check.yml success" "$HEAD package.yml success"
bump; rc=$?
ok "no recipe on os main: notice, status 0" "((rc==0)) && grep -q 'has no packaging/simurvan-themes/PKGBUILD yet' $TW/out && ! grep -q POST $TW/calls"
mv "$TW/f/recipe.k" "$TW/f/recipe"

runs "$HEAD check.yml success" "$HEAD package.yml -"
bump; rc=$?
ok "Package still running: nothing newer green, no write" "((rc==0)) && grep -q 'passed both Check and Package yet' $TW/out && ! grep -q POST $TW/calls"
runs "$HEAD check.yml failure" "$HEAD package.yml success"
bump; ok "Check failed: no write" "grep -q 'Check completed/failure' $TW/out && ! grep -q POST $TW/calls"

runs "$HEAD check.yml success" "$HEAD package.yml success" "$HEAD check.yml failure"
bump
# shellcheck disable=SC2034  # read by ok, through eval
rc=$?
ok "green: opens one PR" "((rc==0)) && [[ -f $TW/pr ]] && grep -q 'POST /repos/simurlabs/os/pulls' $TW/calls"
ok "... title" "jq -e --arg t 'chore(themes): Edge takes simurvan-themes ${HEAD:0:8}' '.title==\$t and .head==\"bot/themes-bump\" and .base==\"main\"' $TW/pr >/dev/null"
ok "... body lists the commits and the runs" "jq -r .body $TW/pr | grep -q 'docs: x' && jq -r .body $TW/pr | grep -q 'https://runs/.github/workflows/package.yml'"
ok "... roll back says revert in simurvan-themes, not this pull request" "jq -r .body $TW/pr | grep -q 'Roll back: revert the bad change in \\[simurlabs/simurvan-themes\\]' && ! jq -r .body $TW/pr | grep -q \"revert this pull request's commit\""
ok "... blob pins the commit, version $V, pkgrel 1" "jq -r .content $TW/blob | grep -qx '_commit=$HEAD' && jq -r .content $TW/blob | grep -qx 'pkgver=$V' && jq -r .content $TW/blob | grep -qx 'pkgrel=1'"
jq -j .content "$TW/blob" >"$TW/nb"
ok "... only those lines change" "[[ \$(diff $TW/nb $TW/f/recipe | grep -c '^[<>]') == 6 ]]"
ok "... commit on os main, new branch" "jq -e '.parents==[\"osmain\"]' $TW/commit >/dev/null && jq -e '.ref==\"refs/heads/bot/themes-bump\"' $TW/ref >/dev/null"

touch "$TW/f/bumpref"; echo '[{"number":7}]' >"$TW/f/pulls"; cp "$TW/f/recipe" "$TW/f/bumprecipe"
bump; ok "PR open with an older pin: updated, branch forced" "grep -q 'PATCH /repos/simurlabs/os/pulls/7' $TW/calls && jq -e '.force==true and .sha==\"c1\"' $TW/ref >/dev/null"
jq -r .content "$TW/blob" >"$TW/f/bumprecipe"
bump; ok "PR already proposes it: notice, no write" "grep -q 'already proposes ${HEAD:0:8}' $TW/out && ! grep -qE '^(POST|PATCH)' $TW/calls"

sed -E "s/^_commit=.*/_commit=$HEAD/" "$OSREC" >"$TW/f/recipe"
bump; ok "os main already pins head: notice" "grep -q 'already pins main.s head' $TW/out && ! grep -qE '^(POST|PATCH)' $TW/calls"
# The workflow: a run whose bump is skipped never shares the bumps' queue,
# so it cannot replace a waiting bump (Greptile on #2): the concurrency
# group is 'bump-os' exactly when the bump job's condition holds. Read as
# text (each a folded `>-` block), no YAML library.
WFY=$REPO/.github/workflows/bump-os.yml
flat() { tr -s ' \n' ' ' | sed -E 's/^ //; s/ $//'; }
cond=$(awk '/^  bump:/ {b = 1} b && /^    if: >-$/ {f = 1; next} f && /^    [a-z#]/ {exit} f' "$WFY" | flat)
group=$(awk '/^concurrency:/ {c = 1} c && /^  group: >-$/ {f = 1; next} f && /^  [a-z]/ {exit} f' "$WFY" | flat)
want="\${{ ($cond) && 'bump-os' || format('bump-os-skipped-{0}', github.run_id) }}"
same=no
if [[ -n $cond && $group == "$want" ]] && awk '/^concurrency:/ {c = 1} c && /^  cancel-in-progress: false$/ {f = 1} END {exit !f}' "$WFY"; then same=yes; fi
ok "workflow: skipped runs get a group of their own" "[[ $same == yes ]]"
echo "bump-os: $PASS passed, $FAIL failed"; ((FAIL==0))
