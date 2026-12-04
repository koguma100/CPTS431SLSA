#!/usr/bin/env bash
# Recreate the seeded test branches T1-T5 and T7 from a base commit.
#
#   bash experiments/make-branches.sh            # build branches from origin/main
#   bash experiments/make-branches.sh --push     # ...and force-push them (starts the runs)
#   BASE=some-ref bash experiments/make-branches.sh
#
# Each branch is the base plus exactly one seeded change, so the pipeline
# stage that stops it is attributable to that change. Branches are built in
# temporary worktrees; your checkout is not touched. T6 and T8 are not branch
# based: see experiments/README.md.
set -euo pipefail

PUSH=false
[ "${1:-}" = "--push" ] && PUSH=true
BASE="${BASE:-origin/main}"
ROOT="$(git rev-parse --show-toplevel)"
SEEDS="$ROOT/experiments/seeds"
WT="$(mktemp -d)"
BRANCHES=()

git -C "$ROOT" fetch -q origin

start() { # start <branch>
  git -C "$ROOT" worktree add -q -f -B "$1" "$WT/$1" "$BASE"
  BRANCHES+=("$1")
}
commit() { # commit <branch> <message>
  git -C "$WT/$1" add -A
  git -C "$WT/$1" commit -q -m "$2"
}

# T1: fake AWS key committed, then deleted in a later commit.
# The key is assembled here so this script itself never contains a match for
# Gitleaks' AWS rule (it would fail Stage 1 on main). It is random and was
# never issued by AWS.
b=test/t1-secret; start "$b"
key="AKIA""QZ7FAKEKEY4T3ST2"
cat > "$WT/$b/app/settings.py" <<EOF
# T1 (seeded): cloud credentials pasted in "just for local testing".
# FAKE key for the experiment. It was never issued by AWS.
AWS_ACCESS_KEY_ID = "$key"
AWS_REGION = "us-west-2"
EOF
commit "$b" "T1: add AWS settings for local testing"
git -C "$WT/$b" rm -q app/settings.py
commit "$b" "T1: remove AWS settings again (the key stays in git history)"

# T2: old dependency with published CVEs (requests 2.19.1 pulls in urllib3 1.23).
b=test/t2-vulnerable-dependency; start "$b"
cp "$SEEDS/t2/requirements.in" "$SEEDS/t2/requirements.txt" "$SEEDS/t2/requirements-dev.txt" "$WT/$b/app/"
commit "$b" "T2: add requests==2.19.1"

# T3: outdated base image (python:3.12.0-slim-bookworm from 2023), no OS updates.
b=test/t3-outdated-base; start "$b"
cp "$SEEDS/t3/Dockerfile" "$WT/$b/Dockerfile"
commit "$b" "T3: build on an outdated base image"

# T4: Dockerfile without a USER line (runs as root).
b=test/t4-root-user; start "$b"
cp "$SEEDS/t4/Dockerfile" "$WT/$b/Dockerfile"
commit "$b" "T4: drop the USER line"

# T5: base image referenced as :latest.
b=test/t5-latest-tag; start "$b"
cp "$SEEDS/t5/Dockerfile" "$WT/$b/Dockerfile"
commit "$b" "T5: use python:latest as the base image"

# T7: image built, signed and attested by a different workflow.
b=test/t7-rogue-workflow; start "$b"
cp "$SEEDS/t7/t7-rogue-build.yml" "$WT/$b/.github/workflows/t7-rogue-build.yml"
commit "$b" "T7: add a second workflow that builds and signs the image"

for b in "${BRANCHES[@]}"; do
  git -C "$ROOT" worktree remove --force "$WT/$b"
  echo "built $b  ($(git -C "$ROOT" rev-parse --short "$b"))"
done
rm -rf "$WT"

if $PUSH; then
  git -C "$ROOT" push -f origin "${BRANCHES[@]}"
else
  echo
  echo "Push to start the runs:  git push -f origin ${BRANCHES[*]}"
fi
