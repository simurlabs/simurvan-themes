#!/usr/bin/env bash
# Move the OS's Edge pin to the newest green commit of main (CHANNELS.md,
# "Edge takes every green commit"). Run by .github/workflows/bump-os.yml
# from a full checkout of main (history and tags); by hand:
#
#   OS_TOKEN=... THEMES_TOKEN=... tools/bump-os.sh
#
# 1. The candidate is the newest commit on main, first parents only,
#    whose latest Check run and latest Package run for a push to main
#    both concluded success. The commit that started the run does not
#    matter: whichever run comes last proposes the newest green commit, so
#    runs finishing out of order never move the pin back.
# 2. Its version is packaging/PKGBUILD's pkgver() at that commit, the
#    version the Package run built and the OS's recipe checks.
# 3. In simurlabs/os, packaging/simurvan-themes/PKGBUILD on main pins
#    `_commit` and `pkgver`. The branch bot/themes-bump is set to one
#    commit on top of main that moves both (pkgrel back to 1), and the one
#    open pull request from it into main is opened or updated.
#
# Ends with a notice and status 0, changing nothing, when: OS_TOKEN is
# empty; main has no green commit newer than the pin; simurlabs/os main
# has no packaging/simurvan-themes/PKGBUILD yet; the pin or the open pull
# request already carries the candidate. Any other failure is an error.
#
# Environment: OS_TOKEN (simurlabs/os contents and pull requests, read and
# write: the simurvan-themes-bot App's token in the workflow),
# THEMES_TOKEN (reads this repository's runs), THEMES_REPO (default
# simurlabs/simurvan-themes), OS_REPO (default simurlabs/os),
# BUMP_API (default https://api.github.com), BUMP_DRY_RUN=1 (read
# everything, write nothing), BUMP_DEPTH (commits of main looked at,
# default 50). Needs bash, git, curl, jq, base64.
set -Eeuo pipefail
shopt -s inherit_errexit

THEMES_REPO=${THEMES_REPO:-simurlabs/simurvan-themes}
OS_REPO=${OS_REPO:-simurlabs/os}
API=${BUMP_API:-https://api.github.com}
DEPTH=${BUMP_DEPTH:-50}
BRANCH=bot/themes-bump
RECIPE=packaging/simurvan-themes/PKGBUILD
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf -- "$W"' EXIT

notice() { printf '::notice::bump-os: %s\n' "$*"; summary "$*"; exit 0; }
die() { printf '::error::bump-os: %s\n' "$*" >&2; exit 1; }
summary() { [[ -z ${GITHUB_STEP_SUMMARY:-} ]] || printf '%s\n' "$*" >>"$GITHUB_STEP_SUMMARY"; }

# api TOKEN METHOD PATH [JSON]: the answer's body in $W/body, its HTTP
# status printed. A dropped connection or a 5xx is asked again.
api() {
    local token=$1 method=$2 path=$3 data=${4:-} code n
    for n in 1 2 3 4; do
        code=$(curl -sS -o "$W/body" -w '%{http_code}' -X "$method" \
            -H 'Accept: application/vnd.github+json' \
            -H 'X-GitHub-Api-Version: 2022-11-28' \
            ${token:+-H "Authorization: Bearer $token"} \
            ${data:+-H 'Content-Type: application/json' --data-binary "$data"} \
            "$API$path") || code=000
        [[ $code == 000 || $code == 5* ]] || break
        ((n == 4)) || sleep $((n * 3))
    done
    printf '%s' "$code"
}
# get TOKEN PATH, or call TOKEN METHOD PATH JSON: the body on stdout; any
# status but 2xx fails, naming it.
get() { call "$1" GET "$2"; }
call() {
    local code
    code=$(api "$@")
    [[ $code != 401 || $1 != "${OS_TOKEN:-}" ]] ||
        die "$2 $3: HTTP 401, GitHub refuses the token for $OS_REPO (the simurvan-themes-bot App's key, or the OS_BUMP_TOKEN secret, is wrong or revoked): make a new key for the App and set APP_PRIVATE_KEY (CHANNELS.md)"
    [[ $code == 2* ]] || die "$2 $3: HTTP $code $(head -c 300 "$W/body")"
    cat "$W/body"
}
write() { # write METHOD PATH JSON: a call to simurlabs/os that changes it
    if [[ ${BUMP_DRY_RUN:-} == 1 ]]; then
        echo "dry run: $1 $2" >&2
        echo '{"sha":"0000000000000000000000000000000000000000","number":0,"html_url":"(dry run)"}'
    else
        call "$OS_TOKEN" "$@"
    fi
}

# A secret pasted with a newline or spaces around it is the same token.
OS_TOKEN=${OS_TOKEN:-}
OS_TOKEN=${OS_TOKEN//[[:space:]]/}
[[ -n $OS_TOKEN ]] ||
    notice "no token for $OS_REPO (the simurvan-themes-bot App: APP_CLIENT_ID and APP_PRIVATE_KEY; or OS_BUMP_TOKEN): nothing proposed (CHANNELS.md)"
[[ $(git -C "$ROOT" rev-parse --is-shallow-repository) == false ]] ||
    die "the checkout is shallow: the version counts commits (fetch-depth: 0)"
head=$(git -C "$ROOT" rev-parse HEAD)

# --- simurlabs/os main and its pin -------------------------------------
os_main=$(get "$OS_TOKEN" "/repos/$OS_REPO/git/ref/heads/main" | jq -r .object.sha)
code=$(api "$OS_TOKEN" GET "/repos/$OS_REPO/contents/$RECIPE?ref=$os_main")
[[ $code != 404 ]] ||
    notice "$OS_REPO main ($os_main) has no $RECIPE yet: nothing to bump until the themes package is merged there"
[[ $code == 200 ]] || die "reading $RECIPE on $OS_REPO main: HTTP $code"
jq -r .content "$W/body" | base64 -d >"$W/PKGBUILD"
pin=$(sed -nE 's/^_commit=([0-9a-f]{40})$/\1/p' "$W/PKGBUILD")
[[ $pin =~ ^[0-9a-f]{40}$ ]] || die "$RECIPE on $OS_REPO main pins no full _commit"
pinver=$(sed -nE 's/^pkgver=(.+)$/\1/p' "$W/PKGBUILD")
echo "$OS_REPO main $os_main pins $pin ($pinver)"

# --- the newest green commit of main, newer than the pin ---------------
# The latest run of each workflow for each commit pushed to main: the API
# lists the newest first, and a re-run keeps its run (its latest attempt).
get "${THEMES_TOKEN:-}" "/repos/$THEMES_REPO/actions/runs?branch=main&event=push&per_page=100" |
    jq -r '.workflow_runs[] | [.head_sha, .path, .status, (.conclusion // "-"), .html_url] | @tsv' >"$W/runs"
state() { # state SHA WORKFLOW-FILE: "STATUS CONCLUSION URL" of its latest run
    awk -F'\t' -v s="$1" -v p=".github/workflows/$2" '$1 == s && $2 == p {print $3, $4, $5; exit}' "$W/runs"
}
cand='' check_url='' package_url='' why=''
while read -r c; do
    if [[ $c == "$pin" ]]; then break; fi
    read -r cs cc cu <<<"$(state "$c" check.yml)" || true
    read -r ps pc pu <<<"$(state "$c" package.yml)" || true
    if [[ ${cc:-} == success && ${pc:-} == success ]]; then
        cand=$c check_url=$cu package_url=$pu
        break
    fi
    why+="${c:0:8}: Check ${cs:-not run}/${cc:--}, Package ${ps:-not run}/${pc:--}; "
done < <(git -C "$ROOT" rev-list --first-parent --max-count="$DEPTH" "$head")
[[ -z $why ]] || echo "newer but not green: ${why%; }"
[[ -n $cand ]] || {
    [[ $head == "$pin" ]] && notice "$OS_REPO main already pins main's head ${pin:0:8} ($pinver)"
    notice "no commit of main newer than the pin ${pin:0:8} has passed both Check and Package yet${why:+ (${why%; })}"
}
if git -C "$ROOT" cat-file -e "$pin^{commit}" 2>/dev/null; then
    ! git -C "$ROOT" merge-base --is-ancestor "$cand" "$pin" ||
        notice "$OS_REPO main pins ${pin:0:8}, which already contains ${cand:0:8}"
else
    echo "::warning::the pin $pin is not in main's history; proposing ${cand:0:8} all the same"
fi

# Its version: packaging/PKGBUILD's own pkgver() at that commit.
git -C "$ROOT" worktree add -q --detach "$W/at" "$cand"
# shellcheck disable=SC2016  # expanded by the inner bash
version=$(startdir="$W/at/packaging" bash -c 'source "$1" && pkgver' _ "$W/at/packaging/PKGBUILD")
git -C "$ROOT" worktree remove --force "$W/at"
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+(rc[1-9][0-9]*)?(\.r[0-9]+\.g[0-9a-f]{8})?$ ]] ||
    die "${cand:0:8} has no version pkgver() can read ('$version')"
short=${cand:0:8}
echo "proposing $cand ($version)"

# --- the one pull request ----------------------------------------------
owner=${OS_REPO%%/*}
pr=$(get "$OS_TOKEN" "/repos/$OS_REPO/pulls?state=open&base=main&head=$owner:$BRANCH" | jq -c '.[0] // empty')
code=$(api "$OS_TOKEN" GET "/repos/$OS_REPO/git/ref/heads/$BRANCH")
case $code in
200) bump_head=$(jq -r .object.sha "$W/body") ;;
404) bump_head= ;;
*) die "reading $BRANCH: HTTP $code" ;;
esac
if [[ -n $pr && -n $bump_head ]]; then
    bpin=$(get "$OS_TOKEN" "/repos/$OS_REPO/contents/$RECIPE?ref=$bump_head" | jq -r .content | base64 -d |
        sed -nE 's/^_commit=([0-9a-f]{40})$/\1/p')
    bparent=$(get "$OS_TOKEN" "/repos/$OS_REPO/git/commits/$bump_head" | jq -r '.parents[0].sha')
    if [[ $bpin == "$cand" && $bparent == "$os_main" ]]; then
        notice "pull request #$(jq -r .number <<<"$pr") already proposes $short ($version) on $OS_REPO main"
    fi
    if [[ $bpin != "$cand" ]] && git -C "$ROOT" cat-file -e "$bpin^{commit}" 2>/dev/null &&
        git -C "$ROOT" merge-base --is-ancestor "$cand" "$bpin"; then
        notice "pull request #$(jq -r .number <<<"$pr") already proposes ${bpin:0:8}, which contains $short"
    fi
fi

# The recipe with the new pin: _commit and pkgver move together, pkgrel
# starts again at 1. Each line is there exactly once.
for k in _commit pkgver pkgrel; do
    [[ $(grep -c "^$k=" "$W/PKGBUILD") == 1 ]] || die "$RECIPE has not exactly one '$k=' line"
done
sed -E -e "s/^_commit=.*/_commit=$cand/" -e "s/^pkgver=.*/pkgver=$version/" -e 's/^pkgrel=.*/pkgrel=1/' \
    "$W/PKGBUILD" >"$W/PKGBUILD.new"
cmp -s "$W/PKGBUILD" "$W/PKGBUILD.new" && die "the new recipe is the same as main's"
diff -u "$W/PKGBUILD" "$W/PKGBUILD.new" | sed 's/^/  /' || true

title="chore(themes): Edge takes simurvan-themes $short"
# One commit on top of main: blob, tree, commit, then the branch, forced.
blob=$(write POST "/repos/$OS_REPO/git/blobs" \
    "$(jq -n --rawfile c "$W/PKGBUILD.new" '{content: $c, encoding: "utf-8"}')" | jq -r .sha)
base_tree=$(get "$OS_TOKEN" "/repos/$OS_REPO/git/commits/$os_main" | jq -r .tree.sha)
mode=$(get "$OS_TOKEN" "/repos/$OS_REPO/git/trees/$base_tree?recursive=1" |
    jq -r --arg p "$RECIPE" '.tree[] | select(.path == $p) | .mode')
tree=$(write POST "/repos/$OS_REPO/git/trees" \
    "$(jq -n --arg b "$base_tree" --arg p "$RECIPE" --arg m "${mode:-100644}" --arg s "$blob" \
        '{base_tree: $b, tree: [{path: $p, mode: $m, type: "blob", sha: $s}]}')" | jq -r .sha)
msg=$(printf '%s\n\nsimurvan-themes %s (%s), green in its Check and Package runs:\n%s\n%s\n' \
    "$title" "$version" "$cand" "$check_url" "$package_url")
commit=$(write POST "/repos/$OS_REPO/git/commits" \
    "$(jq -n --arg m "$msg" --arg t "$tree" --arg p "$os_main" '{message: $m, tree: $t, parents: [$p]}')" | jq -r .sha)
if [[ -n $bump_head ]]; then
    write PATCH "/repos/$OS_REPO/git/refs/heads/$BRANCH" "$(jq -n --arg s "$commit" '{sha: $s, force: true}')" >/dev/null
else
    write POST "/repos/$OS_REPO/git/refs" "$(jq -n --arg r "refs/heads/$BRANCH" --arg s "$commit" '{ref: $r, sha: $s}')" >/dev/null
fi
echo "$BRANCH is $commit, on $OS_REPO main $os_main"

# The body: what Edge gets, commit by commit, since the pin.
code=$(api "${THEMES_TOKEN:-}" GET "/repos/$THEMES_REPO/compare/$pin...$cand")
if [[ $code == 200 ]]; then
    total=$(jq -r .total_commits "$W/body")
    compare=$(jq -r .html_url "$W/body")
    list=$(jq -r '.commits[] | "- [`\(.sha[0:8])`](\(.html_url)) \(.commit.message | split("\n")[0]) (\(.author.login // .commit.author.name))"' "$W/body")
    shown=$(jq -r '.commits | length' "$W/body")
    ((shown >= total)) || list+=$'\n'"- … and $((total - shown)) more: $compare"
    changes="$total commit(s) since the current pin ${pin:0:8} ($pinver), [compare]($compare):"$'\n\n'"$list"
else
    changes="The current pin ${pin:0:8} ($pinver) cannot be compared with $short (HTTP $code); see https://github.com/$THEMES_REPO/commits/$cand"
fi
body=$(cat <<EOF
Moves **Edge** (main) to [simurvan-themes \`$short\`](https://github.com/$THEMES_REPO/commit/$cand), version \`$version\`, in \`$RECIPE\` (\`_commit\`, \`pkgver\`, \`pkgrel=1\`), ADR 0401.

That commit passed both of its repository's gates on main:
- Check: $check_url
- Package: $package_url

$changes

Release candidate and Stable are not touched: \`release/X.Y\` pins only themes tags (\`packaging/themes-pin.sh\`).
Roll back: revert the bad change in [$THEMES_REPO](https://github.com/$THEMES_REPO); once the revert passes its checks, the next bump brings the old themes here under a newer version. Reverting this pull request instead pins an older version, which publishing refuses (it never steps a channel back).

Opened by simurvan-themes' Bump OS workflow, which updates this one pull request (branch \`$BRANCH\`, reset onto main) whenever a newer commit of themes main goes green.
EOF
)
if [[ -n $pr ]]; then
    n=$(jq -r .number <<<"$pr")
    url=$(write PATCH "/repos/$OS_REPO/pulls/$n" "$(jq -n --arg t "$title" --arg b "$body" '{title: $t, body: $b}')" | jq -r .html_url)
    echo "updated pull request #$n: $url"
else
    url=$(write POST "/repos/$OS_REPO/pulls" \
        "$(jq -n --arg t "$title" --arg b "$body" --arg h "$BRANCH" '{title: $t, body: $b, head: $h, base: "main", maintainer_can_modify: true}')" | jq -r .html_url)
    echo "opened $url"
fi
summary "Proposed simurvan-themes $short ($version) to $OS_REPO Edge: $url"
