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
Dockerfile                      digest-pinned base, non-root, wheels-only install
compose.yaml                    local run with read-only FS, no capabilities
.gitleaks.toml                  allowlist for test fixtures            (Stage 1)
policy/                         Rego rules for Conftest                (Stage 7)
.github/workflows/ci.yml        caller workflow: scans + gate          (Stages 1-2, 7)
.github/workflows/build.yml     reusable workflow: build, SBOM, sign   (Stages 3-6)
.github/dependabot.yml          keeps pinned SHAs and digests updated  (Stage 0)
experiments/                    seeded test cases T1-T8 + results
```

Items marked with a stage are not built yet.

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
| Non-root `USER 10001`, code owned by root | `Dockerfile` | Container escape impact; app modifying itself (Stage 7 rule) |
| Allowlist `.dockerignore` | `.dockerignore` | `.git`, local secrets or test fixtures leaking into the image |
| Read-only root FS, all capabilities dropped, `no-new-privileges` | `compose.yaml` | Runtime persistence and privilege escalation |
| `GIT_SHA` baked into `/version` | `Dockerfile` | Lets the demo show the running image matches its provenance |
