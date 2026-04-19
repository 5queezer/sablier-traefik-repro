# Root cause — sablierapp/sablier#773

## TL;DR

The "invalid middleware" errors are **not a Sablier bug**. They are a symptom of a fragile startup dependency introduced in **Traefik v3.5.3** (PR [traefik/traefik#12035](https://github.com/traefik/traefik/pull/12035) — "Refactor plugins system").

On every Traefik startup, the plugin manager makes a **blocking HTTP call to `plugins.traefik.io`** to download and/or validate each configured plugin. If that call fails for any reason — transient network error, DNS hiccup, plugins.traefik.io rate-limiting or downtime — the code path in `pkg/plugins/plugins.go`:

```
ERR  Plugins are disabled because an error has occurred.
```

disables **all plugins globally**. Every middleware reference to a plugin then cascades to:

```
ERR  invalid middleware "<name>@file" configuration: invalid middleware type or middleware does not exist
```

This matches exactly what is reported in [sablierapp/sablier#773](https://github.com/sablierapp/sablier/issues/773) and [traefik/traefik#12137](https://github.com/traefik/traefik/issues/12137).

## Why it looks sporadic

- Every restart hits the network. Any transient glitch → cascade.
- Users with unstable connections, aggressive firewalls, or nightly cron jobs that saturate bandwidth see it more often.
- Manual restart resolves it because the next call usually succeeds.
- Traefik ≤ v3.5.2 did not have this startup dependency to the same degree.

## Deterministic reproduction

`./reproduce-deterministic.sh` — maps `plugins.traefik.io` to `127.0.0.1` via Docker's `extra_hosts`, so the download/validate call gets connection-refused on every start. 100% reproduction rate.

Relevant log output from a repro run:

```
INF  Loading plugins...  plugins=["sablier"]
ERR  Plugins are disabled because an error has occurred.
     error="unable to set up plugins environment: unable to install plugin sablier:
     unable to download plugin github.com/sablierapp/sablier-traefik-plugin:
     failed to call service: Get \"https://plugins.traefik.io/public/download/github.com/sablierapp/sablier-traefik-plugin/v1.1.0\":
     dial tcp 127.0.0.1:443: connect: connection refused"
     plugins=["sablier"]
ERR  error="invalid middleware \"whoami-sablier@file\" configuration:
     invalid middleware type or middleware does not exist"
     entryPointName=web routerName=whoami@file
```

## Affected code path

Traefik v3.5.3 [`pkg/plugins/manager.go`](https://github.com/traefik/traefik/blob/v3.5.3/pkg/plugins/manager.go):

```go
hash, err := m.downloader.Download(ctx, plugin.ModuleName, plugin.Version)
// ...
err = m.downloader.Check(ctx, plugin.ModuleName, plugin.Version, hash)
```

Both `Download()` and `Check()` hit `plugins.traefik.io/public/...` endpoints. Any failure is fatal and disables all plugins via `manager.ResetAll()`.

## The real fix is upstream

Sablier cannot fix this — the plugin install machinery is Traefik's. Possible upstream fixes in Traefik:

1. **Make validation/download failure non-fatal** when a cached plugin archive is already present locally, with a warning log.
2. **Add an `experimental.plugins.offline: true` flag** so operators running behind tight firewalls opt out of the remote call.
3. **Cache the validation result** with a TTL so restart cadence doesn't depend on plugins.traefik.io uptime.
4. **Run validation asynchronously** — don't block startup on it.

Option 1 is the minimal change that fixes the reported symptom without removing integrity checks for fresh installs.

## Variants to test

- [ ] First-start + network block (confirmed reproducing — see above)
- [ ] Subsequent-start with cached plugin + network block (closer to the production user scenario with nightly restarts)
- [ ] Partial failure: `/validate/` unreachable but `/download/` reachable (isolates the check-only path)
- [ ] Slow response: inject high latency instead of blocking, measure whether inherited context timeout fires

## Portfolio / upstream plan

1. **Comment on sablierapp/sablier#773** with this analysis, link to the repro, ask maintainers to update documentation noting the upstream cause. (Closes the loop for Sablier users landing on this issue.)
2. **Comment on traefik/traefik#12137** with the deterministic repro, request re-open. This issue is currently closed as `frozen-due-to-age`, not resolved.
3. **Open a new Traefik PR** implementing option 1 above (or whichever the maintainers prefer after the issue is re-opened).
