# homeserver

**English** · [Español](README.es.md)

Configuration of my Debian 13 homeserver running Docker and Dokploy.

This repository only stores **configuration**:

- `docker-compose.yml` / `compose.yaml` files
- `Dockerfile`s
- `.env.example` templates (variable names only, no values)
- a few redacted screenshots in `docs/images/`

It never stores data, volumes, databases, real `.env` files, secrets, keys or IP addresses.
The `.gitignore` is a strict allowlist: anything not explicitly allowed is ignored.

![Homarr dashboard](docs/images/homarr.png)

More in [docs/screenshots.md](docs/screenshots.md).

## Layout

```
stacks/
  <stack-name>/
    docker-compose.yml
    Dockerfile            (if any)
    .env.example
docs/
scripts/
```

Each folder in `stacks/` is a copy of the config of one stack on the server.
The live files on the server stay where they are; this repo is a versioned copy.

## Network addresses

Hard-coded LAN, router or Tailscale addresses are replaced by environment variables
(for example `${LAN_IP}`, `${TS_IP}`). Their real values live only in the
server's `.env` files, which are never committed.

## Sync

Manual, on demand: export the config from the server, review, commit, push.
There is no automatic or permanent sync process.

## Restore

1. Clone the repo.
2. For each stack, copy `.env.example` to `.env` and fill in the values.
3. `docker compose up -d` (or redeploy from Dokploy).
