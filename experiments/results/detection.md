# Seeded test results

Recorded 2026-12-04 18:05 UTC by `experiments/record.py`.

| ID | Seeded change | Expected | Observed (failed job -> step) | Verdict | Run |
|---|---|---|---|---|---|
| clean | None: main branch (false-positive check) | all stages pass | all jobs passed | **no false positive** | [41480c5](https://github.com/koguma100/CPTS431SLSA/actions/runs/47267205008) |
| T1 | Fake AWS key committed, then deleted in a later commit | Stage 1 (Gitleaks, history) | Stage 1: secret scan (Gitleaks) -> Gitleaks (container, no third-party action) | **caught at expected stage** | [3684098](https://github.com/koguma100/CPTS431SLSA/actions/runs/47392976098) |
| T2 | Old dependency: requests 2.19.1 (pulls urllib3 1.23) | Stage 2 | Stage 2: dependency scan (Trivy + Grype) -> Trivy (lockfiles) | **caught at expected stage** | [30eba16](https://github.com/koguma100/CPTS431SLSA/actions/runs/47392977013) |
| T3 | Outdated base image: python:3.12.0-slim-bookworm, no OS updates | Stage 4 (and Stage 7) | Stages 4-5: image scan and SBOM -> Stage 4: fail on fixable HIGH/CRITICAL | **caught at expected stage** | [32e1ab8](https://github.com/koguma100/CPTS431SLSA/actions/runs/47392976995) |
| T4 | Dockerfile with no USER line (runs as root) | Stage 7 | Stage 7: policy gate -> Conftest | **caught at expected stage** | [b5dd7ca](https://github.com/koguma100/CPTS431SLSA/actions/runs/47392975807) |
| T5 | Base image referenced as python:latest | Stage 7 | Stage 6: sign and attest -> SBOM attestation | **caught at a different stage** | [1211d51](https://github.com/koguma100/CPTS431SLSA/actions/runs/47392977584) |
| T6 | Unsigned image pushed by hand to the :main tag | Stage 7 signature check |  | **not run yet** |  |
| T7 | Image built and signed by a different workflow (t7-rogue-build.yml) | Stage 7 signer-identity check | Stage 7: policy gate -> Verify image signature (Cosign) | **caught at expected stage** | [d7b6822](https://github.com/koguma100/CPTS431SLSA/actions/runs/47392975155) |
| T8-pin | Action referenced by movable tag @v1 | Stage 0 pin check |  | **not run yet** |  |
| T8-tag | Tag-pinned action after the v1 tag is moved | prints HIJACKED after the move |  | **not run yet** |  |
| T8-sha | SHA-pinned action after the v1 tag is moved | never prints HIJACKED |  | **not run yet** |  |
