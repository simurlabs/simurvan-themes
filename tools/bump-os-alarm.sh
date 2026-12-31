#!/usr/bin/env bash
# Bump OS never fails unseen. Run by .github/workflows/bump-os.yml after
# its bump job, with that job's result:
#
#   tools/bump-os-alarm.sh failure|success
#
# failure: the one open issue titled "Bump OS is failing" gets a comment
#          naming the run, or is opened when there is none.
# success: that issue, when open, is closed with a comment naming the run
#          that passed. With none open, nothing is done.
#
# Environment: GH_TOKEN (this repository's issues, read and write),
# THEMES_REPO (default simurlabs/simurvan-themes), RUN_URL (the run, for
# the comments), ALARM_API (default https://api.github.com), for
# tests/bump_os_alarm_test.sh. Needs bash, curl, jq.
set -Eeuo pipefail
shopt -s inherit_errexit
REPO=${THEMES_REPO:-simurlabs/simurvan-themes}
API=${ALARM_API:-https://api.github.com}
TITLE="Bump OS is failing"
RUN=${RUN_URL:-(run not named)}
die() { printf '::error::bump-os-alarm: %s\n' "$*" >&2; exit 1; }
result=${1:-}
[[ $result == failure || $result == success ]] || die "usage: bump-os-alarm.sh failure|success"
[[ -n ${GH_TOKEN:-} ]] || die "GH_TOKEN is not set"
W=$(mktemp -d)
trap 'rm -rf -- "$W"' EXIT

call() { # call METHOD PATH [JSON]: the body on stdout; any status but 2xx fails
    local code
    code=$(curl -sS -o "$W/body" -w '%{http_code}' -X "$1" \
        --retry 4 --retry-delay 3 --retry-all-errors \
        -H 'Accept: application/vnd.github+json' \
        -H 'X-GitHub-Api-Version: 2022-11-28' \
        -H "Authorization: Bearer $GH_TOKEN" \
        ${3:+-H 'Content-Type: application/json' --data-binary "$3"} \
        "$API/repos/$REPO$2") || code=000
    [[ $code == 2* ]] || die "$1 $2: HTTP $code $(head -c 300 "$W/body" 2>/dev/null)"
    cat "$W/body"
}

# Every page of open issues, so an alarm behind 100 newer ones is found.
issue='' page=1
while :; do
    call GET "/issues?state=open&per_page=100&page=$page" >"$W/page"
    issue=$(jq -r --arg t "$TITLE" '[.[] | select(.pull_request == null and .title == $t)][0].number // empty' "$W/page")
    [[ -z $issue && $(jq length "$W/page") == 100 ]] || break
    page=$((page + 1))
done

if [[ $result == failure ]]; then
    if [[ -n $issue ]]; then
        call POST "/issues/$issue/comments" "$(jq -cn --arg r "$RUN" '{body: "Failed again: \($r)"}')" >/dev/null
        echo "bump-os-alarm: commented on #$issue"
    else
        body="Bump OS could not propose the newest green themes commit to simurlabs/os: $RUN

Edge gets no new themes until it passes again. Its log says why; the usual causes are the simurvan-themes-bot App's key (secret APP_PRIVATE_KEY) or GitHub being down (CHANNELS.md). This issue closes itself on the next run that passes."
        n=$(call POST "/issues" "$(jq -cn --arg t "$TITLE" --arg b "$body" '{title: $t, body: $b}')" | jq -r .number)
        echo "bump-os-alarm: opened #$n"
    fi
elif [[ -n $issue ]]; then
    call POST "/issues/$issue/comments" "$(jq -cn --arg r "$RUN" '{body: "Passed again: \($r)"}')" >/dev/null
    call PATCH "/issues/$issue" '{"state":"closed","state_reason":"completed"}' >/dev/null
    echo "bump-os-alarm: closed #$issue"
fi
