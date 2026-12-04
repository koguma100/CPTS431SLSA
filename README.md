# Secure CI/CD Pipeline Mapped to SLSA

CPTS 431 project: a GitHub Actions pipeline for a small containerized web app
that blocks leaked secrets, vulnerable dependencies, unsigned images and policy
violations, and produces signed SLSA Build L3 provenance.

**Research question:** Which real-world software supply-chain attacks can a
pipeline built only from free, open-source tools prevent or detect, and where
do the gaps remain?

## Repository layout

```
app/                            Flask demo API, hash-locked requirements, tests
Dockerfile                      digest-pinned base, non-root, wheels-only, no pip at runtime
compose.yaml                    local run with read-only FS, no capabilities
.github/workflows/ci.yml        caller workflow: Stages 0-2, then build, then Stage 7 gate
.github/workflows/build.yml     reusable workflow: Stages 3-6 (build, scan, SBOM, sign, attest)
.github/workflows/gate.yml      reusable workflow: Stage 7 gate (also runnable by hand on any digest)
.github/dependabot.yml          proposes updates to pinned SHAs and digests   (Stage 0)
.github/CODEOWNERS              owner review for pipeline and policy changes   (Stage 0)
scripts/check-pins.sh           fails on unpinned actions/images               (Stage 0)
.gitleaks.toml                  Gitleaks config and allowlist                  (Stage 1)
.trivyignore                    accepted risks, each with reason + expiry      (Stages 2, 4)
policy/                         Rego rules + unit tests for Conftest           (Stage 7)
experiments/                    seeded test cases T1-T8, recorders, results    (see experiments/README.md)
```

## Pipeline

```
push ─┬─ Stage 0  pin-check ───────────┐
      ├─ Stage 1  secret-scan ─────────┤
      ├─ unit-tests ───────────────────┤
      └─ Stage 2  dependency-scan ─────┘
                                       ▼
              build.yml (reusable, the only place with write scopes)
              Stage 3    build ─────────── packages: write
              Stages 4-5 scan-and-sbom ─── packages: read      (Trivy, Grype, Syft)
              Stage 6    sign-and-attest ─ id-token + attestations: write
                                       ▼
              gate.yml  Stage 7: cosign verify → gh attestation verify → Conftest
```

| Stage | Job | Tool | Fails when |
|---|---|---|---|
| 0 | `pin-check` | `scripts/check-pins.sh` | an action isn't pinned to a commit SHA, a tool image isn't pinned by digest, `pull_request_target` is used, or a workflow has no `permissions:` |
| 1 | `secret-scan` | Gitleaks (container) | a secret appears anywhere in the history of the commit being built |
| 2 | `dependency-scan` | Trivy + Grype | a locked dependency has a HIGH/CRITICAL CVE with a fix |
| 3 | `build` | BuildKit | the image doesn't build; pushes to GHCR and passes on the **digest** |
| 4 | `scan-and-sbom` | Trivy (gates), Grype (report only) | the pushed image has a fixable HIGH/CRITICAL; SARIF goes to the Security tab |
| 5 | `scan-and-sbom` | Syft | SBOM (CycloneDX JSON) can't be generated. CycloneDX rather than SPDX because SPDX for a full Debian image exceeded the 16 MB attestation limit (test T5) |
| 6 | `sign-and-attest` | Cosign, `actions/attest` | keyless signing or attestation fails |
| 7 | `gate` (`gate.yml`) | Cosign, `gh`, Conftest | the signature isn't from `build.yml` in this repo, provenance or the SBOM attestation is missing, or a Rego rule fails |

Rego rules (`policy/`): no `:latest` base image, every base image pinned by digest,
final stage not running as root, no fixable CRITICAL CVE in the image (unfixable
CRITICALs are warnings). `conftest verify` runs the policy unit tests first.

### Design choices worth defending

- **Third-party scanners never hold a write token.** Trivy, Grype and Syft run in
  `scan-and-sbom` with `packages: read` only. Signing and attestation run in a
  separate job containing only Sigstore and GitHub actions. A hijacked scanner,
  as in the March 2026 Trivy attack, could read the image but not sign or push one.
- **Tools run as digest-pinned containers**, not through their GitHub Actions,
  which removes one more third-party layer. The Trivy image's Sigstore signature
  was checked against Aqua's release workflow before pinning. Trivy 0.69.4-0.69.6
  were the malicious releases; this uses 0.77.0. The Grype, Syft and Gitleaks
  images publish no signature on these registries, so the digest pin is their only
  protection.
- **Dependabot waits 7 days** (`cooldown`) before proposing a release, because a
  brand-new release is the one most likely to be a hijacked one.
- **The Dockerfile runs `apt-get upgrade`** so Debian security fixes apply before
  the next base-image bump. The cost is reproducibility: two builds a week apart
  can differ. The reproducible-build stretch goal would need to drop this.
- **No pip in the runtime image.** pip's vendored packages were 5 of the 6 fixable
  HIGH findings in the base image, and the running app doesn't need pip.

### Verify an image by hand

```sh
IMAGE=ghcr.io/koguma100/cpts431slsa
DIGEST=sha256:...   # from the build job summary
cosign verify "$IMAGE@$DIGEST"   --certificate-identity-regexp '^https://github.com/koguma100/CPTS431SLSA/.github/workflows/build.yml@refs/'   --certificate-oidc-issuer https://token.actions.githubusercontent.com
gh attestation verify "oci://$IMAGE@$DIGEST" --repo koguma100/CPTS431SLSA   --signer-workflow koguma100/CPTS431SLSA/.github/workflows/build.yml
```

### Run the pipeline checks locally

```sh
bash scripts/check-pins.sh
docker run --rm -v "$PWD:/project:ro" -w /project openpolicyagent/conftest:v0.71.1 verify --policy policy
docker run --rm -v "$PWD:/project:ro" -w /project openpolicyagent/conftest:v0.71.1 test Dockerfile --policy policy --namespace docker
```

### Known limits of this setup

- The gate accepts a signature from `build.yml` on **any branch** of this repo, so
  experiment branches can pass. Someone who can push a branch with a modified
  `build.yml` gets a valid signature. Branch protection plus CODEOWNERS on
  `.github/` is the control; the optional Stage 8 admission policy should accept
  only `refs/heads/main`.
- Tool images in workflow `env:` blocks are updated by hand. Dependabot doesn't
  track them.

## Demo app

A small JSON API. The app is intentionally simple; the project is the pipeline around it.

| Method | Path | Purpose |
|---|---|---|
| GET | `/healthz` | Liveness check (used by the container `HEALTHCHECK`) |
| GET | `/version` | App version and the git commit baked in at build time |
| GET | `/api/notes` | List notes |
| POST | `/api/notes` | Create a note: `{"text": "..."}` (max 500 chars) |
| GET / DELETE | `/api/notes/<id>` | Fetch or delete one note |

Notes are stored in process memory, so the server runs one gunicorn worker with threads.

### Run it

```sh
docker compose up --build
curl localhost:8080/version
curl -X POST -H 'Content-Type: application/json' -d '{"text":"hello"}' localhost:8080/api/notes
```

Or without compose:

```sh
docker build --build-arg GIT_SHA=$(git rev-parse --short HEAD) -t slsa-demo-api:local .
docker run --rm -p 127.0.0.1:8080:8080 --read-only --tmpfs /tmp \
  --cap-drop ALL --security-opt no-new-privileges slsa-demo-api:local
```

> On Git Bash for Windows, prefix `docker run` commands that contain container
> paths with `MSYS_NO_PATHCONV=1`.

### Run the tests

Tests run inside the same pinned Python image as production:

```sh
docker run --rm -v "$PWD/app:/work:ro" -w /work -e PYTHONDONTWRITEBYTECODE=1 \
  python:3.14-slim-trixie@sha256:f57c4c23b985d95deea5bc5249e2f9c8a512b4cc9d5d3fd31900cbd2f5f0a604 \
  sh -c 'pip install -q --require-hashes --only-binary=:all: --no-deps -r requirements-dev.txt && python -m pytest -q -p no:cacheprovider'
```

### Updating dependencies

`app/requirements.in` and `app/requirements-dev.in` hold the direct dependencies.
The `.txt` files are lockfiles with a SHA-256 hash for every package, generated on
the target platform (Linux, Python 3.14):

```sh
docker run --rm -v "$PWD/app:/work" -w /work \
  python:3.14-slim-trixie@sha256:f57c4c23b985d95deea5bc5249e2f9c8a512b4cc9d5d3fd31900cbd2f5f0a604 sh -c '
  pip install -q pip-tools &&
  pip-compile -q --generate-hashes --allow-unsafe --strip-extras --no-emit-index-url -o requirements.txt requirements.in &&
  pip-compile -q --generate-hashes --allow-unsafe --strip-extras --no-emit-index-url -o requirements-dev.txt requirements-dev.in'
```

## Image hardening and how it maps to the plan

| Measure | Where | Threat it addresses |
|---|---|---|
| Base image pinned by digest, no `:latest` | `Dockerfile` | Base image swapped under a moving tag (Stage 7 policy rule) |
| `pip install --require-hashes` from a lockfile | `Dockerfile` | Tampered or substituted package; dependency confusion |
| `--only-binary=:all:` (wheels only) | `Dockerfile` | Install-time code execution (Shai-Hulud-style install scripts) |
| No pip in the runtime image | `Dockerfile` | Fewer scanner findings; an attacker with a shell cannot `pip install` tools |
| Non-root `USER 10001`, code owned by root | `Dockerfile` | Container escape impact; app modifying itself (Stage 7 rule) |
| Allowlist `.dockerignore` | `.dockerignore` | `.git`, local secrets or test fixtures leaking into the image |
| Read-only root FS, all capabilities dropped, `no-new-privileges` | `compose.yaml` | Runtime persistence and privilege escalation |
| `GIT_SHA` baked into `/version` | `Dockerfile` | Lets the demo show the running image matches its provenance |
