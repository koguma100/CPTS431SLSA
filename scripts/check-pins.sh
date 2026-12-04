#!/usr/bin/env bash
# Stage 0: the pipeline must not trust anything an attacker can move.
#
# Fails if a workflow
#   - uses a third-party action by tag or branch instead of a full commit SHA
#     (the tj-actions 2025 and Trivy 2026 attacks both repointed version tags)
#   - sets a *_IMAGE variable without an @sha256 digest
#   - triggers on pull_request_target (entry point of the Feb 2026 Trivy compromise)
#   - has no top-level `permissions:` block (would inherit the repo default token)
set -euo pipefail
shopt -s nullglob

status=0
fail() { echo "::error file=$1,line=$2::$3"; status=1; }

files=(.github/workflows/*.yml .github/workflows/*.yaml)
[ ${#files[@]} -gt 0 ] || { echo "no workflow files found"; exit 1; }

for f in "${files[@]}"; do
  while IFS=: read -r lineno text; do
    ref=$(printf '%s' "$text" | sed -E 's/^[[:space:]]*-?[[:space:]]*uses:[[:space:]]*//; s/[[:space:]]+#.*$//; s/["'"'"']//g; s/[[:space:]]+$//')
    case "$ref" in
      ./*) continue ;; # action or reusable workflow inside this repo
      docker://*@sha256:*) continue ;;
      *@*) [[ "${ref##*@}" =~ ^[0-9a-f]{40}$ ]] && continue ;;
    esac
    fail "$f" "$lineno" "not pinned to a full commit SHA: $ref"
  done < <(grep -nE '^[[:space:]]*-?[[:space:]]*uses:' "$f" || true)

  while IFS=: read -r lineno text; do
    [[ "$text" =~ @sha256:[0-9a-f]{64}([[:space:]]|$) ]] || fail "$f" "$lineno" "image not pinned by digest: ${text#"${text%%[![:space:]]*}"}"
  done < <(grep -nE '^[[:space:]]*[A-Z_]+_IMAGE:' "$f" || true)

  while IFS=: read -r lineno _; do
    fail "$f" "$lineno" "pull_request_target is not allowed"
  done < <(grep -nE '^[^#]*pull_request_target' "$f" || true)

  grep -qE '^permissions:' "$f" || fail "$f" 1 "missing top-level permissions: block"
done

if [ "$status" -eq 0 ]; then
  echo "OK: ${#files[@]} workflow file(s); all actions SHA-pinned, all images digest-pinned."
fi
exit "$status"
