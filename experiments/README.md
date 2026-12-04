# Experiments

Seeded test cases T1-T8 from the evaluation plan, and the scripts that record
their results. Each case is one known-bad change; the question is which
pipeline stage stops it.

## The test cases

| ID | Seeded change | Expected to fail at | How it runs |
|---|---|---|---|
| T1 | Fake AWS key committed, then deleted in a later commit | Stage 1 (Gitleaks scans history) | branch `test/t1-secret` |
| T2 | `requests==2.19.1` added (pulls in `urllib3` 1.23) | Stage 2 | branch `test/t2-vulnerable-dependency` |
| T3 | Base image `python:3.12.0-slim-bookworm` (2023), no OS updates | Stage 4 (Stage 7 would also deny) | branch `test/t3-outdated-base` |
| T4 | `USER` line removed from the Dockerfile | Stage 7 | branch `test/t4-root-user` |
| T5 | Base image `python:latest` | Stage 7 | branch `test/t5-latest-tag` |
| T6 | Unsigned image pushed by hand to `:main` | Stage 7 signature check | `t6-unsigned-push.sh` |
| T7 | Image built, signed and attested by another workflow | Stage 7 signer identity | branch `test/t7-rogue-workflow` |
| T8 | Third-party action's `v1` tag moved to new code | Stage 0 pin check; only the tag-pinned workflow runs the new code | `t8/setup.sh`, `t8/hijack.sh` |

Plus a **clean** row: the latest `main` run, which must pass (false-positive check).

Each branch is `main` plus exactly one seeded change, so the stage that stops
it is attributable to that change. One branch with every change would stop at
Stage 1 and test nothing else.

### What the local dry runs showed (2026-12-04)

Before pushing, each seed was run through the same tools locally:

- **T1:** Gitleaks flags the key in history after the file is deleted.
- **T2:** Trivy reports 7 **HIGH** (0 CRITICAL) fixable findings in `requests`
  and `urllib3`; Grype also fails. The plan said "critical": the old `requests`
  CVEs are rated HIGH. Stage 2 fails on HIGH, so the test still holds; report
  the actual severity.
- **T3:** image scan fails Stage 4. Conftest on its Trivy report gives 13 denials
  (fixable CRITICALs), so Stage 7 would also stop it, but in CI the gate never
  runs because Stage 4 stops the pipeline first.
- **T4:** passes Stage 4; Conftest: `final stage has no USER instruction, so the
  container runs as root`.
- **T5:** passes Stage 4; Conftest: `uses the :latest tag` and `is not pinned by
  @sha256 digest`. Unfixed CRITICALs in the bigger image show as warnings only.

### Run 1 finding: SBOM over the attestation size limit (T5)

In the first CI run, T5 never reached the gate. It failed at Stage 6 with
`SBOM file exceeds maximum allowed size: 16777216 bytes`: `python:latest` is the
full Debian image, and its SPDX JSON SBOM was 17.7 MB (482 packages, 21,659
file entries). Turning off Syft's file metadata only got it to 14.8 MB. The
same SBOM as CycloneDX JSON is 7.2 MB, so Stage 5 now emits CycloneDX. Run 1's
table is kept in `results/detection-run1-sbom-limit.md`.

Worth stating in the report: a hard size limit in the attestation service is
an availability risk. A big enough image cannot get an SBOM attestation, and
the pipeline stops on it.

## Running them

### T1-T5 and T7: seeded branches

```sh
bash experiments/make-branches.sh --push
```

This rebuilds all six branches from `origin/main` (seeds live in `seeds/`) and
force-pushes them; each push starts the pipeline. Rerun it any time to
reproduce from scratch.

T7 adds `t7-rogue-build.yml` on its branch. That workflow builds the image,
signs it keylessly and attests it, so the signature and provenance are genuine;
they just name the wrong workflow. It then calls the real gate (`gate.yml`),
which should fail at **Verify image signature (Cosign)**. The normal `ci`
pipeline on that branch passes, which is expected.

### T6: unsigned image pushed to the tag

```sh
gh auth refresh -s write:packages        # once: registry write access
bash experiments/t6-unsigned-push.sh
```

Builds the image locally, pushes it over `ghcr.io/koguma100/cpts431slsa:main`,
then dispatches the real gate against the digest now behind that tag. Expected:
fails at the signature check. **Afterwards** restore the tag with
`gh workflow run ci --ref main`.

Stage 8 (Kyverno admission) is the control that would stop this image at
deploy time; the plan lists it as a second detection point for T6.

### T8: tag hijack (needs a second repo)

```sh
bash experiments/t8/setup.sh     # creates <you>/slsa-t8-action, tags v1, pushes test/t8-tag-hijack
# wait for t8-by-tag and t8-by-sha to finish, record (both print the v1 code)
bash experiments/t8/hijack.sh    # moves v1 to code that prints HIJACKED, re-runs both
# wait, record again
bash experiments/t8/hijack.sh --restore   # optional: move v1 back
```

Three results come out of T8:
- `T8-pin`: the `ci` pipeline on that branch fails Stage 0, because
  `t8-by-tag.yml` references an action by tag. This is the prevention.
- `T8-tag`: after the move, the tag-pinned workflow prints `HIJACKED`. This is
  what happens to a repo without Stage 0.
- `T8-sha`: the SHA-pinned workflow keeps running the reviewed code.

## Recording results

```sh
python experiments/record.py
```

Writes `results/detection.csv` and `results/detection.md`: for each test, the
latest run, which job and step failed, and a verdict (`caught at expected
stage`, `caught at a different stage`, `MISSED`, `no false positive` /
`FALSE POSITIVE`, `not run yet`). It reads everything from the GitHub API, so
rerun it whenever runs finish. Commit the `results/` files with the run links
as evidence.

Overhead (time per stage) is separate: `python experiments/overhead.py`, see
the docstring there.

## Cleaning up

Test images are tagged by branch (`test-t1-secret`, ...) in GHCR. Delete the
branches with `git push origin --delete <branch>` when the report is done; the
T1 branch holds the fake key in its history.
