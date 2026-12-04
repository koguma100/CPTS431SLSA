# syntax=docker/dockerfile:1
#
# Demo API image for the SLSA pipeline project.
#
# Hardening that the Stage 7 Conftest policy checks for:
#   - base image pinned by digest (never :latest, never a bare tag)
#   - runs as a non-root user
# Plus: dependencies installed from a hash-locked file as wheels only, so no
# package's setup.py / build script runs during the build.
#
# Dependabot (docker ecosystem) proposes digest bumps; update both FROM lines together.

# ---- build stage: resolve deps into a self-contained virtualenv ----
FROM python:3.14-slim-trixie@sha256:f57c4c23b985d95deea5bc5249e2f9c8a512b4cc9d5d3fd31900cbd2f5f0a604 AS builder

ENV PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

RUN python -m venv /opt/venv
COPY app/requirements.txt /tmp/requirements.txt
RUN /opt/venv/bin/pip install --require-hashes --only-binary=:all: --no-deps -r /tmp/requirements.txt

# ---- runtime stage ----
FROM python:3.14-slim-trixie@sha256:f57c4c23b985d95deea5bc5249e2f9c8a512b4cc9d5d3fd31900cbd2f5f0a604

ARG GIT_SHA=unknown
ARG APP_VERSION=dev

ENV PATH=/opt/venv/bin:$PATH \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    APP_GIT_SHA=$GIT_SHA \
    APP_VERSION=$APP_VERSION

RUN groupadd --system --gid 10001 app \
 && useradd --system --uid 10001 --gid app --no-create-home --shell /usr/sbin/nologin app

COPY --from=builder /opt/venv /opt/venv

WORKDIR /srv
# Code stays owned by root, so the app user can read it but not modify it.
COPY app/main.py ./

USER 10001:10001
EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/healthz', timeout=2)"]

# One worker + threads: the demo's note store is in-process memory.
# /dev/shm for worker heartbeats keeps the container compatible with --read-only.
CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "1", "--threads", "4", \
     "--worker-tmp-dir", "/dev/shm", "--access-logfile", "-", "main:app"]
