# A.L.F.R.E.D. Public Hosting

Status: public holding page deployed and verified on 2026-12-07.

Public URL: [https://alfred.iernestlluch.info/](https://alfred.iernestlluch.info/).

## Architecture and files

```text
Visitor -> HTTPS / shared Caddy -> Docker network proxy -> alfred:8080
                                                       -> static HTML, CSS, SVG
```

The holding page displays “Pròximament” in Catalan with the existing A.L.F.R.E.D. logo. It has responsive desktop/phone layouts, no JavaScript, no remote fonts, no analytics, and no form collecting personal data. Search engines are asked not to index the temporary page.

| Local file | Purpose |
| --- | --- |
| [index.html](../../infrastructure/alfred/site/index.html) | Page content and metadata |
| [styles.css](../../infrastructure/alfred/site/styles.css) | Navy/gold design and responsive layouts |
| [alfred.svg](../../infrastructure/alfred/site/alfred.svg) | Copy of the existing project logo |
| [docker-compose.yml](../../infrastructure/alfred/docker-compose.yml) | Independent static-server container |
| [alfred.caddy](../../infrastructure/caddy/alfred.caddy) | A.L.F.R.E.D. virtual-host fragment |
| [Caddyfile](../../infrastructure/caddy/Caddyfile) | Shared proxy snapshot matching the verified live configuration |
| [deploy.sh](../../infrastructure/alfred/deploy.sh) | Uploads a narrow list of site files using the existing protected SSH helper |
| [activate.py](../../infrastructure/alfred/activate.py) | Backs up, validates, installs the site, and reloads the proxy |

Production directory: `/home/super/stacks/alfred`. Compose project, service, and container: `alfred`. The service publishes no host ports and serves `/srv` on port `8080` over the shared Docker network. Its bind-mounted `site` directory is read-only.

The static container uses the same Caddy image digest already present on the server, pinned as `caddy:2.11.4@sha256:af5fdcd76f2db5e4e974ee92f96ee8c0fc3edb55bd4ba5032547cbf3f65e486d`. It runs as numeric user/group `1000:1000`, with a read-only root filesystem, a temporary writable directory, no admin endpoint, and `no-new-privileges`. The pinned image's executable carries a file capability, so `NET_BIND_SERVICE` remains in its allowed capability set even though the listener uses port `8080`. All other capabilities are dropped.

The shared Caddy handles public TLS, HTTP-to-HTTPS redirection, restrictive content/security headers, and proxying to the static service. The static server's internal HTTP listener does not need its own certificate. See the official [Caddy static-server command](https://caddyserver.com/docs/command-line#caddy-file-server) and [automatic HTTPS documentation](https://caddyserver.com/docs/automatic-https).

## Arsys DNS setup

The domain uses `dns25.servidoresdns.net` and `dns26.servidoresdns.net`; the owner confirmed that it is managed through Arsys.

1. Sign in to the [Arsys customer area](https://www.arsys.es/clientes).
2. Select the service/domain for `iernestlluch.info` and open its **Panel de Control**.
3. Open **Entradas DNS**, usually under **Web**, then choose **Añadir entrada DNS**.
4. Enter the record below and save it. If a panel version automatically appends the domain, use only `alfred` in its name field; the resulting full name must be `alfred.iernestlluch.info`.

| Field | Value |
| --- | --- |
| Entrada DNS / full name | `alfred.iernestlluch.info` |
| Tipo | `A` |
| Valor / destination IPv4 | `135.181.44.245` |
| TTL | Keep the provider default; the observed authoritative record uses `3600` seconds |

The DNS record sends visitors to Hetzner, which already hosts the page. Arsys only needs to manage this DNS entry; the site files and TLS certificate are managed on Hetzner. Keep the existing nameservers, root-domain website records, and email records in place. No separate Arsys web redirect or paid certificate is needed for this setup. Do not add an AAAA record until the server's intended public IPv6 routing has been established.

After saving, public DNS caches may take time to update. Caddy can issue and renew the certificate once the hostname resolves to this server and validation reaches ports 80/443. Those ports were already published by the existing proxy. Arsys provides an overview of its [domain and DNS controls](https://www.arsys.es/blog/panel-de-control-arsys).

## Deploy changes

From the project workspace:

```bash
docker compose -f infrastructure/alfred/docker-compose.yml config --quiet
bash -n infrastructure/alfred/deploy.sh
bash infrastructure/alfred/deploy.sh
```

The script defaults to the existing SSH helper directory `/Users/mikellopez/Documents/Codex/hetzner/script_incidencies/ops`; override it with `ALFRED_SSH_OPS_DIR` if that checkout moves. Credentials remain in the existing protected environment file and are never placed in the site or upload list.

The installer creates a timestamped staging directory, preserves the existing Caddyfile and any previous holding-page directory under `/home/super/backups/alfred-<UTC timestamp>`, validates the candidate configuration, starts the static service, waits for health, and confirms that the shared proxy can fetch the expected HTML. Only then does it update the bind-mounted Caddyfile in place and run `caddy reload`. A reload failure triggers restoration and a reload of the prior Caddyfile. The backups stay on the same host; they are not disaster-recovery storage.

An existing unmanaged `alfred` directory, container, or domain block causes the installer to stop for inspection. Managed virtual-host changes are delimited by `# BEGIN ALFRED MANAGED ROUTE` and `# END ALFRED MANAGED ROUTE`.

The Automation Framework deployment script also uploads `infrastructure/`, including the shared Caddyfile. After any route change, keep its local file `/Users/mikellopez/Documents/Codex/hetzner/script_incidencies/infrastructure/caddy/Caddyfile` and this workspace's shared snapshot synchronized with the live file. The initial release synchronized both copies. Do not replace the live configuration with a stale snapshot that omits other services.

Check container state/logs and public responses after each deployment:

```bash
curl --fail --silent --show-error https://alfred.iernestlluch.info/ -o /tmp/alfred.html
curl --silent --show-error --output /dev/null --write-out '%{http_code} %{redirect_url}\n' http://alfred.iernestlluch.info/
curl --fail --silent --show-error https://automation.hetzner.iernestlluch.info/health
```

Expected results: page `200` with valid TLS; plain HTTP `308` to the canonical HTTPS URL; automation health `{"status":"ok"}`. The static service's own Docker health check tests internal HTTP reachability, not public DNS or TLS.

## Release record: 2026-12-07

| Check | Observed result |
| --- | --- |
| Arsys authoritative DNS | `alfred.iernestlluch.info A 135.181.44.245`, TTL `3600` |
| Public HTTPS | `200`, correct page title/content, normal certificate verification enabled |
| Plain HTTP | `308` to `https://alfred.iernestlluch.info/` |
| New static container | Healthy; only internal container ports listed, no host port bindings |
| Static startup logs | Server listening on `:8080`; internal admin API disabled |
| Shared Caddy configuration | Validation and graceful reload passed; original routes retained |
| Shared Caddy process | Start time still `2026-09-07T13:47:08.837151154Z`, confirming no container restart |
| Existing main hostname | `https://hetzner.iernestlluch.info/` returned `200` before and after the change |
| Existing automation API | `/health` returned `{"status":"ok"}` before and after the change; no Dinantia export was run |
| Browser preview | Desktop and 390px-wide phone layout inspected; logo loaded and no horizontal overflow observed |
| Deployment backup | `/home/super/backups/alfred-20261207T180141Z` |
| Shared Caddyfile SHA-256 | `6ccfe961cb8d75a700ed0fe8106c6416b397b496b41a28763e0e8bfa92670fa7`; live file and both local copies match |

There is no project Git commit for this holding-page release because this workspace is not yet a Git repository. The separate Automation Framework checkout has an uncommitted shared Caddyfile update. No database or application migration was performed.

For recovery of this initial release, the backup's `Caddyfile.before` contains the shared routes before A.L.F.R.E.D. was added. Inspect, validate, restore the mounted file in place, and reload if reverting the route is necessary. A `previous-alfred` directory can be a snapshot of an incomplete setup rather than a known-good release; check it before using it. Preserve all unrelated services and their volumes.
