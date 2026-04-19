# sablier-traefik-repro

Minimal, **deterministic** reproduction of [sablierapp/sablier#773](https://github.com/sablierapp/sablier/issues/773) — sporadic `invalid middleware "<name>@file" configuration: invalid middleware type or middleware does not exist` when using the Sablier plugin with Traefik **v3.5.3+**.

## TL;DR — root cause

The bug is **not in Sablier**. Traefik v3.5.3 ([PR #12035 — Refactor plugins system](https://github.com/traefik/traefik/pull/12035)) introduced a blocking HTTP call to `plugins.traefik.io` on every startup, for every configured plugin. If that call fails for any reason (transient network error, rate-limit, DNS hiccup, registry downtime), Traefik disables **all plugins globally**, which cascades into the `invalid middleware` error for every plugin-backed middleware.

This also matches the earlier but differently-worded report in [traefik/traefik#12137](https://github.com/traefik/traefik/issues/12137) (closed as `frozen-due-to-age`, not resolved).

See [`findings/root-cause.md`](findings/root-cause.md) for the full analysis with code references and fix options.

## Reproduce in 30 seconds

Requirements: Docker / OrbStack, `docker compose`.

```sh
# Happy path — Sablier + Traefik 3.5.3 working together, whoami wakes on request
docker compose up -d
curl -H 'Host: whoami.localhost' http://localhost:8080/

# Deterministic bug repro — blocks plugins.traefik.io and shows the cascade
./reproduce-deterministic.sh
```

Expected output of the deterministic script:

```
ERR  Plugins are disabled because an error has occurred.
     error="unable to set up plugins environment: ... dial tcp 127.0.0.1:443: connect: connection refused"
ERR  error="invalid middleware \"whoami-sablier@file\" configuration:
     invalid middleware type or middleware does not exist"
REPRO CONFIRMED
```

## Versions tested

| Component                      | Version  |
| ------------------------------ | -------- |
| Traefik                        | v3.5.3   |
| Sablier server                 | v1.11.0  |
| `sablier-traefik-plugin`       | v1.1.0   |
| Docker Engine                  | v28.5.2  |

## Files

| Path                                | Purpose                                                         |
| ----------------------------------- | --------------------------------------------------------------- |
| `docker-compose.yml`                | Base stack (Traefik + Sablier + whoami)                         |
| `docker-compose.netblock.yml`       | Override that DNS-blocks `plugins.traefik.io`                   |
| `traefik/traefik.yml`               | Static config, plugin declaration                               |
| `traefik/dynamic.yml`               | File provider: middleware + router + service                    |
| `reproduce.sh`                      | Restart-loop repro (attempts organic trigger — usually negative)|
| `reproduce-deterministic.sh`        | 100%-rate repro via network block                               |
| `findings/root-cause.md`            | Full diagnosis and upstream fix options                         |

## License

MIT
