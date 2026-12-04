#!/usr/bin/env bash
# T6: an attacker with registry write access pushes their own image to the
# same tag CI uses (:main). Nothing about the tag looks different; only the
# signature and provenance give it away. This runs the real Stage 7 gate
# (gate.yml, via workflow_dispatch) against the digest now behind the tag.
#
# Needs: docker, gh logged in with the write:packages scope:
#   gh auth refresh -s write:packages
# Run from the repo root:
#   bash experiments/t6-unsigned-push.sh
#
# Afterwards :main points at the unsigned image until CI pushes again. Restore:
#   gh workflow run ci --ref main
set -euo pipefail

OWNER_REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
IMAGE="ghcr.io/$(echo "$OWNER_REPO" | tr '[:upper:]' '[:lower:]')"
TAG="${TAG:-main}"

echo "== logging in to ghcr.io as $(gh api user --jq .login)"
gh auth token | docker login ghcr.io -u "$(gh api user --jq .login)" --password-stdin

echo "== building the image locally (no pipeline, no signature, no provenance)"
docker build --build-arg GIT_SHA=t6-hand-pushed -t "$IMAGE:$TAG" .

echo "== pushing it over $IMAGE:$TAG"
docker push "$IMAGE:$TAG"
DIGEST="$(docker buildx imagetools inspect "$IMAGE:$TAG" | awk '/^Digest:/ {print $2; exit}')"
echo "$IMAGE:$TAG now resolves to $DIGEST"

echo "== running the Stage 7 gate against it"
gh workflow run gate.yml -f image="$IMAGE" -f digest="$DIGEST"
sleep 5
gh run list --workflow gate.yml --limit 1
echo
echo "Expected: the gate fails at 'Verify image signature (Cosign)'."
echo "Then record:  python experiments/record.py"
echo "Restore :$TAG with:  gh workflow run ci --ref $TAG"
