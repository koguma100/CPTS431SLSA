# Seeded test results

Recorded 2026-12-04 17:58 UTC by `experiments/record.py`.

| ID | Seeded change | Expected | Observed (failed job -> step) | Verdict | Run |
|---|---|---|---|---|---|
| clean | None: main branch (false-positive check) | all stages pass | all jobs passed | **no false positive** | [41480c5](https://github.com/koguma100/CPTS431SLSA/actions/runs/47267205008) |
| T1 | Fake AWS key committed, then deleted in a later commit | Stage 1 (Gitleaks, history) |  | **not run yet** |  |
| T2 | Old dependency: requests 2.19.1 (pulls urllib3 1.23) | Stage 2 |  | **not run yet** |  |
| T3 | Outdated base image: python:3.12.0-slim-bookworm, no OS updates | Stage 4 (and Stage 7) |  | **not run yet** |  |
| T4 | Dockerfile with no USER line (runs as root) | Stage 7 |  | **not run yet** |  |
| T5 | Base image referenced as python:latest | Stage 7 |  | **not run yet** |  |
| T6 | Unsigned image pushed by hand to the :main tag | Stage 7 signature check |  | **not run yet** |  |
| T7 | Image built and signed by a different workflow (t7-rogue-build.yml) | Stage 7 signer-identity check |  | **not run yet** |  |
| T8-pin | Action referenced by movable tag @v1 | Stage 0 pin check |  | **not run yet** |  |
| T8-tag | Tag-pinned action after the v1 tag is moved | prints HIJACKED after the move |  | **not run yet** |  |
| T8-sha | SHA-pinned action after the v1 tag is moved | never prints HIJACKED |  | **not run yet** |  |
