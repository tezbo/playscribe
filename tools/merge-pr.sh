#!/usr/bin/env bash
# The one way agents merge a pull request (3 Dec 2026): a plain squash merge at the exact head that was signed, and nothing else.
#   tools/merge-pr.sh <PR number> <signed head sha> ["commit title"]
# It refuses unless three things hold: the PR is open, its head is still that sha, and the "signs" status on that sha is success.
# The GitHub ruleset on main enforces the signs check as well. This script only makes every merge the same shape, and checks first so it
# fails early and says why.
# Edit a PR's title or body BEFORE asking for signs, never between the signs and this command, and never chain anything to it.
# If auto mode refuses the merge, do not retry. First work out what differed from the last merge that passed, then tell the coordinator.
set -euo pipefail
pr=${1:?PR number}; sha=${2:?signed head sha}; title=${3:-}
repo=tezbo/playscribe
read -r state head <<<"$(gh api "repos/$repo/pulls/$pr" --jq '.state+" "+.head.sha')"
[ "$state" = open ] || { echo "merge-pr: #$pr is $state, not open" >&2; exit 1; }
case "$head" in "$sha"*) ;; *) echo "merge-pr: #$pr head is ${head:0:7}, not the signed ${sha:0:7}; get a re-sign first" >&2; exit 1 ;; esac
signs=$(gh api "repos/$repo/commits/$head/status" --jq '[.statuses[]|select(.context=="signs")][0].state // "missing"')
[ "$signs" = success ] || { echo "merge-pr: signs on ${head:0:7} is $signs; a PR comment re-runs it" >&2; exit 1; }
args=(-X PUT "repos/$repo/pulls/$pr/merge" -f merge_method=squash -f sha="$head")
[ -n "$title" ] && args+=(-f commit_title="$title")
gh api "${args[@]}" --jq '"merged #'"$pr"' as " + .sha[:7]'
