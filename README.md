# sablier-traefik-repro

Minimal reproduction for [sablierapp/sablier#773](https://github.com/sablierapp/sablier/issues/773) — sporadic `invalid middleware` errors when using the Sablier plugin with Traefik **v3.5.3+**.

## Symptom

After restarting Traefik (or its container, or after backup/cron jobs that touch the daemon), the Sablier middleware intermittently fails to register, producing log entries like:

```
invalid middleware "<name>@docker" configuration: invalid middleware type or middleware does not exist
```

A manual restart of Traefik usually resolves it — until the next time. Works fine on Traefik **v3.5.2**.

## Affected versions

| Component | Affected | Known good |
| --- | --- | --- |
| Traefik | v3.5.3 – v3.6.4 | ≤ v3.5.2 |
| Sablier | v1.10.0 – v1.11.x | (independent of version, per upstream) |

## Goal of this repo

1. Provide a single-command reproduction (`./reproduce.sh`) that triggers the bug deterministically in under 1 minute.
2. Document the root cause once identified.
3. Link to the upstream fix PR once submitted.

## Status

Work in progress. Currently building the minimal compose stack.

## Layout (planned)

```
.
├── docker-compose.yml   # Traefik 3.5.3 + Sablier 1.11 + whoami backend
├── traefik.yml          # Static config (plugin declaration)
├── reproduce.sh         # Restart loop, asserts on log output
└── findings/            # Notes from investigation, log captures
```

## License

MIT
