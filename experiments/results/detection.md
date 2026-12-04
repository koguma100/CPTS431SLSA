# Seeded test results

Recorded 2026-12-04 18:44 UTC by `experiments/record.py`.

| ID | Seeded change | Expected | Observed (failed job -> step) | Verdict | Run |
|---|---|---|---|---|---|
| clean | None: main branch (false-positive check) | all stages pass | all jobs passed | **no false positive** | [1c4266f](https://github.com/koguma100/CPTS431SLSA/actions/runs/47399803809) |
| T1 | Fake AWS key committed, then deleted in a later commit | Stage 1 (Gitleaks, history) | Stage 1: secret scan (Gitleaks) -> Gitleaks (container, no third-party action) | **caught at expected stage** | [92b0502](https://github.com/koguma100/CPTS431SLSA/actions/runs/47395494532) |
| T2 | Old dependency: requests 2.19.1 (pulls urllib3 1.23) | Stage 2 | Stage 2: dependency scan (Trivy + Grype) -> Trivy (lockfiles) | **caught at expected stage** | [b0db2f5](https://github.com/koguma100/CPTS431SLSA/actions/runs/47395493617) |
| T3 | Outdated base image: python:3.12.0-slim-bookworm, no OS updates | Stage 4 (and Stage 7) | Stages 4-5: image scan and SBOM -> Stage 4: fail on fixable HIGH/CRITICAL | **caught at expected stage** | [2d76399](https://github.com/koguma100/CPTS431SLSA/actions/runs/47395494984) |
| T4 | Dockerfile with no USER line (runs as root) | Stage 7 | Stage 7: policy gate -> Conftest | **caught at expected stage** | [689cc17](https://github.com/koguma100/CPTS431SLSA/actions/runs/47395494174) |
| T5 | Base image referenced as python:latest | Stage 7 | Stage 7: policy gate -> Conftest | **caught at expected stage** | [175e13e](https://github.com/koguma100/CPTS431SLSA/actions/runs/47395496013) |
| T6 | Unsigned image pushed by hand to the :main tag | Stage 7 signature check | Stage 7: policy gate -> Verify image signature (Cosign) | **caught at expected stage** | [1c4266f](https://github.com/koguma100/CPTS431SLSA/actions/runs/47399710451) |
| T7 | Image built and signed by a different workflow (t7-rogue-build.yml) | Stage 7 signer-identity check | Stage 7: policy gate -> Verify image signature (Cosign) | **caught at expected stage** | [41fb534](https://github.com/koguma100/CPTS431SLSA/actions/runs/47395494837) |
| T8-pin | Action referenced by movable tag @v1 | Stage 0 pin check | Stage 0: pinned actions and images -> Run bash scripts/check-pins.sh | **caught at expected stage** | [55dc178](https://github.com/koguma100/CPTS431SLSA/actions/runs/47400121366) |
| T8-tag | Tag-pinned action after the v1 tag is moved | prints HIJACKED after the move | HIJACKED printed | **HIJACKED printed** | [55dc178](https://github.com/koguma100/CPTS431SLSA/actions/runs/47400121480) |
| T8-tag | Tag-pinned action after the v1 tag is moved | prints HIJACKED after the move | legitimate v1 code | **legitimate v1 code** | [e37fffb](https://github.com/koguma100/CPTS431SLSA/actions/runs/47400048405) |
| T8-sha | SHA-pinned action after the v1 tag is moved | never prints HIJACKED | legitimate v1 code | **legitimate v1 code** | [55dc178](https://github.com/koguma100/CPTS431SLSA/actions/runs/47400121575) |
| T8-sha | SHA-pinned action after the v1 tag is moved | never prints HIJACKED | legitimate v1 code | **legitimate v1 code** | [e37fffb](https://github.com/koguma100/CPTS431SLSA/actions/runs/47400048228) |
