#!/usr/bin/env bash
# T8 step 1: set up the tag-hijack simulation.
#
#   1. creates a small public repo <you>/slsa-t8-action with a harmless
#      composite action, and tags its first commit v1
#   2. creates branch test/t8-tag-hijack in this repo with two workflows:
#        t8-by-tag.yml  uses the action @v1        (movable tag)
#        t8-by-sha.yml  uses the action @<sha>     (pinned commit)
#   3. pushes the branch; both workflows print "legitimate v1 code"
#
# Then run experiments/t8/hijack.sh to move the tag.
#
# Needs gh logged in. Run from anywhere inside this repo:
#   bash experiments/t8/setup.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
OWNER="$(gh api user --jq .login)"
ACTION_REPO="$OWNER/${T8_REPO:-slsa-t8-action}"
BRANCH=test/t8-tag-hijack
TMP="$(mktemp -d)"

echo "== creating $ACTION_REPO"
gh repo create "$ACTION_REPO" --public \
  --description "Harmless demo action for a tag-hijack simulation (CPTS431 SLSA project, test T8)"

git init -q -b main "$TMP/action"
cp "$HERE/action-legit.yml" "$TMP/action/action.yml"
git -C "$TMP/action" add action.yml
git -C "$TMP/action" commit -q -m "v1: legitimate action"
git -C "$TMP/action" tag v1
git -C "$TMP/action" remote add origin "https://github.com/$ACTION_REPO.git"
git -C "$TMP/action" push -q -u origin main
git -C "$TMP/action" push -q origin v1
SHA="$(git -C "$TMP/action" rev-parse HEAD)"
echo "v1 -> $SHA"

echo "== creating $BRANCH"
git -C "$ROOT" fetch -q origin
git -C "$ROOT" worktree add -q -f -B "$BRANCH" "$TMP/wt" origin/main
sed "s|__ACTION__|$ACTION_REPO|" "$HERE/by-tag.yml.tmpl" > "$TMP/wt/.github/workflows/t8-by-tag.yml"
sed "s|__ACTION__|$ACTION_REPO|; s|__SHA__|$SHA|" "$HERE/by-sha.yml.tmpl" > "$TMP/wt/.github/workflows/t8-by-sha.yml"
git -C "$TMP/wt" add .github/workflows
git -C "$TMP/wt" commit -q -m "T8: use $ACTION_REPO by tag and by SHA"
git -C "$ROOT" push -f origin "$BRANCH"
git -C "$ROOT" worktree remove --force "$TMP/wt"
rm -rf "$TMP"

echo
echo "Done. Wait for t8-by-tag and t8-by-sha to finish (both print 'legitimate v1 code'),"
echo "record with: python experiments/record.py, then run: bash experiments/t8/hijack.sh"
