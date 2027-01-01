# Plan: Gizmo-server: take Alpine's security updates when the image is built

Version 1, for work item `gizmo-server-apk-upgrade`.

This is a plan: no code is written yet.

- **Approve it:** put the label `approved` on this pull request. The code comes on it too, to merge at the end. Don't merge it now: a merge here can deploy or release.
- **Change it:** comment, starting with "changes". The plan comes back here with them made.
- **Stop it:** close the pull request. Reopen it within 7 days to go on; after that the work is dropped.

This file goes when the code comes.

## Goal

Gizmo-server now builds on alpine:3.24 (#6, merged 2027-01-01). A Trivy scan of that image the same day found 13 high vulnerabilities, none critical, all with fixes available, all in Alpine's own packages (libcrypto3, libssl3, busybox, ssl_client and the like). The Go binary had none. The published alpine:3.24 image is older than those fixes.

Change one thing: in the Dockerfile's final stage, right after `FROM alpine:3.24`, add

RUN apk upgrade --no-cache

with a one-line comment saying why: the base image lags behind Alpine's security fixes. In a test build, this cleared all 13.

Keep as it is: both FROM lines, the builder stage, CGO_ENABLED=0, EXPOSE 9090, the entrypoint, no USER line (compose sets 65534:65534, read-only filesystem), the shell and busybox wget (the health check uses wget). No Go, go.mod or go.sum change, and nothing under .github/.

Out of scope: deployment and the robot. The owner rebuilds the container after merging.

## Acceptance

- The Dockerfile's final stage runs `apk upgrade --no-cache` directly after its FROM line, with a one-line comment saying why.
- No other line of the Dockerfile changes, and no file but the Dockerfile changes (apart from the plan file the process adds and removes).
- go build, go vet and go test still pass.

## The plan

### FILES
- `Dockerfile`: in the final stage, add two lines between the blank line after the builder stage and `FROM alpine:3.24`:
  - a one-line comment: `# The alpine:3.24 base image lags Alpine's security fixes, so the final stage upgrades its packages first.`
  - the instruction `RUN apk upgrade --no-cache` directly after `FROM alpine:3.24`.

  The comment sits above the FROM, not between FROM and RUN, so the RUN is directly after FROM as the acceptance criteria require. Nothing else in the file changes. Both FROM lines, the builder stage, `CGO_ENABLED=0`, `EXPOSE 9090`, the entrypoint, the absence of a USER line, and busybox wget stay as they are.
- No other file changes.

### DESIGN
- The item prescribes one change and the acceptance criteria rule out the alternatives (bumping the base tag, pinning a digest, building from edge). The change uses the exact RUN line the item names.
- The Dockerfile was shown in full (13 of 13 lines), so the insertion point is known exactly: after line 8 (blank) and before line 9 (`FROM alpine:3.24`).
- Placing the comment above FROM rather than between FROM and RUN keeps "RUN directly after FROM" literally true while still giving the reason in a one-line comment.
- `apk upgrade` runs at build time only, so the read-only filesystem, the 65534 user and the health check are unaffected.

### METRICS
Not applicable.

### TESTS
- No new unit tests. The change is a Dockerfile instruction and touches no Go code.
- Existing tests (`go test ./...`) must still pass unchanged.

### PROOF
- Run `go build ./...`, `go vet ./...` and `go test ./...`. They are unaffected, and they confirm that nothing Go-side changed.
- Confirm with `git diff --stat` that only `Dockerfile` changed, and that the diff adds exactly two lines after line 8 and changes no other line.

For the owner to check:
- `docker build -t gizmo-server:latest .` succeeds, and the build log shows the `apk upgrade` step running.
- A Trivy scan of the rebuilt image shows the 13 high Alpine findings cleared, with no new findings.
- `docker run` with the compose settings (user 65534:65534, read-only filesystem) starts, and the health check's busybox wget still works.

### ACCEPTANCE
- Final stage runs `apk upgrade --no-cache` directly after its FROM line, with a one-line comment saying why: checked by reading the Dockerfile diff (the comment is above FROM, the RUN is the line after FROM).
- No other Dockerfile line changes and no other file changes: checked by `git diff --stat` and the line-level diff.
- `go build`, `go vet` and `go test` pass: checked by running them, as listed under PROOF.

```manifest
Dockerfile all | the only file to change; insert the comment above FROM alpine:3.24 (line 9) and RUN apk upgrade --no-cache directly after it
```

## The research behind it

### STRUCTURE
- `Dockerfile` (264B) — the only file to change; final stage starts at line 9 (`FROM alpine:3.24`), per the search the only FROM in the file (single-stage or builder stage above; 264B is tiny).
- `go.mod` (25 lines) — Go 1.27, three direct deps; no change.
- `README.md` — documents `docker build` workflow; no change needed.
- `.github/workflows/go.yml` — CI runs go build/vet/test; out of scope.

### OPTIONS
- **Option A (the item's exact prescription):** add `RUN apk upgrade --no-cache` with a one-line comment immediately after `FROM alpine:3.24` in the final stage. Cost: one image layer, slower build, slightly larger image; benefit: security fixes not present in the published base image. This is the only option the item allows — pick it.
- Option B (bumping base image tag / pinning digest) is excluded by the acceptance criteria (no other line changes).
- Option C (rebuild nightly from `apk edge`) is excluded as a Dockerfile change beyond the one line.

### CONSTRAINTS
- Only the Dockerfile changes; no other file (plan file excepted).
- The `RUN apk upgrade --no-cache` must sit directly after `FROM alpine:3.24` with a one-line comment.
- Both FROM lines, builder stage, `CGO_ENABLED=0`, `EXPOSE 9090`, entrypoint, no USER line, busybox/wget must remain untouched.
- No Go, go.mod/go.sum changes; nothing under `.github/`.
- CI (`go build`, `go vet`, `go test`) must still pass — unaffected, since no Go code changes.
- Compose runs the container 65534:65534 with read-only filesystem; `apk upgrade` runs at build time, not runtime, so this is unaffected.

### RISKS
- `apk upgrade` pulls from Alpine's network repos at build time; a build-time repo outage or signature failure fails the build (small, transient).
- Upgraded packages could in principle change runtime behavior (e.g. busybox wget); the item's test build already cleared all 13 findings, so risk is low.
- The Dockerfile's exact contents beyond line 9 were inferred from the 264B size and the search; the manifest below reads the whole file, so the planner sees the real lines before editing.

```manifest
Dockerfile all | the only file to change; final stage starts at line 9, add the RUN line after FROM alpine:3.24
.github/workflows/go.yml 1-20 | confirm CI only runs go build/vet/test and is untouched
README.md 55-72 | build/run docs the owner uses after merging; no change, context only
```
