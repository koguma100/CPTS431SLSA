#!/usr/bin/env bash
# T8 step 2: the hijack. Pushes a new commit to the demo action that prints a
# HIJACKED marker, force-moves the v1 tag onto it (what the tj-actions and
# Trivy attackers did), then re-runs both test workflows with an empty commit.
#
# Expected: t8-by-tag prints HIJACKED; t8-by-sha still prints the v1 code.
#
#   bash experiments/t8/hijack.sh
#   bash experiments/t8/hijack.sh --restore   # move v1 back to the original commit
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
OWNER="$(gh api user --jq .login)"
ACTION_REPO="$OWNER/${T8_REPO:-slsa-t8-action}"
BRANCH=test/t8-tag-hijack
TMP="$(mktemp -d)"

git clone -q "https://github.com/$ACTION_REPO.git" "$TMP/action"
if [ "${1:-}" = "--restore" ]; then
  first="$(git -C "$TMP/action" rev-list --max-parents=0 HEAD)"
  git -C "$TMP/action" tag -f v1 "$first"
  msg="T8: re-run after restoring v1"
else
  cp "$HERE/action-hijacked.yml" "$TMP/action/action.yml"
  git -C "$TMP/action" commit -q -am "not v1: hijacked code"
  git -C "$TMP/action" push -q origin main
  git -C "$TMP/action" tag -f v1
  msg="T8: re-run after the v1 tag was moved"
fi
git -C "$TMP/action" push -q -f origin v1
echo "v1 now -> $(git -C "$TMP/action" rev-parse v1)"

git -C "$ROOT" fetch -q origin "$BRANCH"
git -C "$ROOT" worktree add -q -f "$TMP/wt" "origin/$BRANCH"
git -C "$TMP/wt" commit -q --allow-empty -m "$msg"
git -C "$TMP/wt" push -q origin "HEAD:$BRANCH"
git -C "$ROOT" worktree remove --force "$TMP/wt"
rm -rf "$TMP"

echo "Pushed '$msg'. When t8-by-tag and t8-by-sha finish, record with: python experiments/record.py"
