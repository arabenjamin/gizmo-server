# Plan: Gizmo-server: build on supported Go and Alpine images

Version 1, for work item `gizmo-server-base-images`.

This is a plan: no code is written yet.

- **Approve it:** put the label `approved` on this pull request. The code comes on it too, to merge at the end. Don't merge it now: a merge here can deploy or release.
- **Change it:** comment, starting with "changes". The plan comes back here with them made.
- **Stop it:** close the pull request. Reopen it within 7 days to go on; after that the work is dropped.

This file goes when the code comes.

## Goal

The Gizmo-server image is built from old bases, and the lab's image scan (2026-12-24) found 40 high or critical vulnerabilities with fixes available, 3 of them critical.

What is there now:
- Dockerfile: the builder stage is `golang:1.23-alpine`, the final stage is `alpine:3.20`.
- go.mod: `go 1.23.0` and `toolchain go1.23.12`.
- .github/workflows/go.yml: setup-go uses go-version '1.23'.

Change:
1. Move the builder to a Go release that is still supported (this lab's other Go images use Go 1.27.5). Check the exact image tag exists before using it.
2. Move the final stage to a supported Alpine release. Check the exact tag exists.
3. Set go.mod's go and toolchain lines, and the workflow's go-version, to the same Go release as the Dockerfile, so CI tests what the image ships.
4. Update the modules in go.mod only as far as a fixed vulnerability needs it, and keep go.sum in step.

Keep as it is:
- The final stage must stay Alpine with its shell and busybox wget. The homelab's compose health check runs `wget -q --tries=1 -O /dev/null http://localhost:9090/` inside the container.
- The container runs as user 65534:65534 with a read-only filesystem, all capabilities dropped and a small /tmp. Don't add anything that writes elsewhere.
- CGO_ENABLED=0, port 9090, the entrypoint, and the server's behaviour and API. This is a maintenance change only.

Out of scope: the homelab repository, deployment, and the robot itself (Gizmatron is down for repairs, so nothing may depend on reaching it). The owner rebuilds the container after merging.

## Acceptance

- The Dockerfile's builder and final stages use supported Go and Alpine releases, with tags pinned at least to the minor version.
- go.mod, the Dockerfile and .github/workflows/go.yml name the same Go minor version.
- go build, go vet and go test pass for every package, with no test removed or weakened.
- The final image still has a shell and wget, runs without root, and listens on 9090.
- No change to the server's routes or behaviour.

## The plan

### FILES

- **Dockerfile**: change line 1 to `FROM golang:1.27.5-alpine3.24 AS builder` and line 9 to `FROM alpine:3.24`. Nothing else changes. The `CGO_ENABLED=0` build, `WORKDIR`, `COPY`, `EXPOSE 9090`, the entrypoint and the lack of a `USER` line stay as they are.
- **go.mod**: change line 3 to `go 1.27.0` and line 5 to `toolchain go1.27.5`. Leave the `require` blocks unchanged at this stage. Add a module bump only if `govulncheck ./...`, run after the base bump, names a vulnerable module, and then bump only that module to its fixed version.
- **go.sum**: regenerate it with `go mod tidy` after the go.mod edits. Don't edit it by hand, and don't read it whole.
- **.github/workflows/go.yml**: no change. The rules refuse `.github/` edits, and the owner has said CI's Go 1.23 fetches the toolchain named in go.mod, so it is not needed.

### DESIGN

- Option A from research, with the owner's corrections. The builder is `golang:1.27.5-alpine3.24`, and the final stage is `alpine:3.24`. The owner checked on 2027-01-01 that `-alpine3.22` and `-alpine3.23` don't exist. Alpine 3.24 moves the musl findings in the final image, which is the reason the final base must change.
- go.mod moves to `go 1.27.0` and `toolchain go1.27.5`, which matches the Dockerfile's Go minor. The owner confirmed that this alone lets vet and test pass on a copy.
- Modules are bumped only where a vulnerability names them. The scan doesn't map CVEs to modules, so `govulncheck` decides.
- Acceptance criterion 2 is narrowed to go.mod and the Dockerfile, per the owner's answer. CI stays on Go 1.23 for `go get`, `build` and `test`. This is a known gap, and the PR should say so.
- Risk: Go 1.27 may trip vet or build on code that isn't in this context. If `go vet` or `go build` fails, implement stops and reports the exact error. It must not guess at source changes, because no Go source is in the manifest. A follow-up plan would then name the files.
- Risk: the Alpine final stage must keep its shell and busybox `wget`, and it must not gain any writable path other than `/tmp`. Alpine 3.24 ships both, and the Dockerfile adds nothing that writes.

### METRICS

None. This is a maintenance change.

### TESTS

No new tests are added, and none are removed or weakened. The existing `go test -v ./...` suite is the check.

### PROOF

1. In a copy of the repo, make only the go.mod edit, run `go mod tidy`, then run `go build ./...`, `go vet ./...` and `go test ./...`. All three must pass. This is the smallest spike, and the owner reports that it passes.
2. On the real change, run the same three commands. Then run `govulncheck ./...`, and bump a module only if it names one.

### For the owner to check

- `docker build -t gizmo-server:local .` succeeds, and `docker image inspect` shows the Alpine 3.24 base.
- `docker run --rm --entrypoint sh gizmo-server:local -c 'command -v wget && id'` shows busybox `wget` and a shell. Run the container as `--user 65534:65534` with a read-only rootfs and `--tmpfs /tmp`, then run `wget -q --tries=1 -O /dev/null http://localhost:9090/` inside it and check that it returns success.
- Rerun the lab's image scan on the new build and confirm that the 40 findings and 3 criticals are gone or that the remaining ones are listed.

### ACCEPTANCE

- Dockerfile builder and final stages use `golang:1.27.5-alpine3.24` and `alpine:3.24`, which are pinned past the minor. Checked by reading the Dockerfile.
- go.mod declares `go 1.27.0` and `toolchain go1.27.5`, and the Dockerfile uses Go 1.27.5. Checked by reading both files. The workflow is excluded per the owner.
- `go build ./...`, `go vet ./...` and `go test ./...` pass. Checked by the PROOF commands.
- The final image has a shell, busybox `wget`, a non-root user and port 9090. Checked by the owner steps above.
- No routes or behaviour change. Checked by the unchanged test suite passing and by no source edits.

```manifest
Dockerfile 1-13 | the builder and final FROM lines to bump; whole file is 13 lines
go.mod 1-25 | go and toolchain lines at 3 and 5; require blocks only if govulncheck names a module
```

## The research behind it

### STRUCTURE: the packages and files that matter, each in a line.
Dockerfile (13 lines): builder `golang:1.23-alpine` with CGO_ENABLED=0 build of the root package; final `alpine:3.20`; EXPOSE 9090; ENTRYPOINT [./gizmo-server]. No USER line: the 65534:65534 user comes from runtime compose settings, so the image change need not touch it.
go.mod (25 lines): module github.com/arabenjamin/gizmo-server; `go 1.23.0`, `toolchain go1.23.12`; direct deps esimov/pigo v1.4.6, hybridgroup/mjpeg, prometheus/client_golang v1.23.2; indirects incl. golang.org/x/sys v0.35.0, google.golang.org/protobuf v1.36.8.
go.sum: generated lockfile; not read whole (rule lockfile-go). It must be regenerated (`go mod tidy`) in step with the go.mod edits, at implementation time.
.github/workflows/go.yml (31 lines): setup-go@v5 with go-version '1.23'; runs `go get .`, `go build -v ./...`, `go test -v ./...` on push/PR to master.
Scan (gizmo-server:local, 2026-12-24): 40 high/critical findings, 3 critical, attributed to musl, musl-utils and the Go stdlib in the image — fixed by bumping base images and the toolchain, not by dependency bumps alone.
### OPTIONS: the ways to meet the goal, what each costs, which you'd pick.
Option A (pick): Go 1.27.5 / Alpine 3.22 — builder `golang:1.27.5-alpine3.22`, final `alpine:3.22`, go.mod `go 1.27.0` + `toolchain go1.27.5`, workflow go-version '1.27'. Matches the lab's other Go images (1.27.5); satisfies the same-minor criterion; cost is four small edits plus a go.sum tidy. Risk: newer toolchain may surface vet/build failures — that is what CI will reveal.
Option B: Go 1.27.5 builder, keep alpine:3.20 final. Rejected: the musl findings live in the final image, so 3.20 must move.
Option C: bump only the bases, leave go.mod/workflow on 1.23. Rejected: violates the same-Go-minor acceptance criterion and leaves stdlib findings in the build.
Dependency policy: bump modules only where a fixed vulnerability requires it (x/sys, protobuf and client_golang are the usual suspects), then `go mod tidy`; no blanket upgrade. The scan rows don't map CVEs to modules, so run `govulncheck ./...` after the base bump and bump only what it still reports.
### CONSTRAINTS: what any change must respect.
Keep the final stage Alpine with its shell and busybox wget — the homelab health check runs `wget -q --tries=1 -O /dev/null http://localhost:9090/` inside the container.
Runtime hardening is external (user 65534:65534, read-only rootfs, caps dropped, small /tmp): add nothing that writes outside /tmp.
Preserve CGO_ENABLED=0, port 9090, the entrypoint, and all routes/behaviour. No test removed or weakened.
CI (go.yml) runs go build and go test for ./...; go vet is an acceptance criterion but not in the workflow, so it must be run in the PR/locally.
Tags must be verified to exist before use; the owner rebuilds the container after merging. Gizmatron is down — nothing may depend on reaching it.
### RISKS: what could break, and what isn't known.
go.sum is generated and was not read; regenerating after the go.mod edits is mandatory and may pull transitive bumps — the implement step runs `go mod tidy` and must not edit go.sum by hand.
Exact tag existence (`golang:1.27.5-alpine…`, current supported Alpine minor) can't be confirmed from this repo; if no 1.27.5-alpine tag exists, fall back to a published 1.27.x-alpine tag and align go.mod/toolchain/workflow to that minor.
Go 1.24+ toolchain changes (stricter vet, behaviour changes) could fail build/vet/test on first bump; budget small compilation-only fixes.
The scan's CVE-to-module mapping is not in the gather; the minimal bump set is determined by govulncheck at implementation time.
Default choices taken (owner reviews): Go minor 1.27.x aligned to the lab's 1.27.5, Alpine latest supported minor (3.22 assumed), deps bumped only as vulnerabilities require.
```manifest
Dockerfile 1-13 | the builder/final FROM lines to bump; whole file is 13 lines
go.mod 1-25 | go and toolchain lines plus require blocks for minimal vulnerability-driven bumps
.github/workflows/go.yml 1-31 | setup-go go-version to align with the Dockerfile's Go minor
```
