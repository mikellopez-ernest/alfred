# A.L.F.R.E.D. Infrastructure

Status: public holding page, PostgreSQL, and private pgAdmin deployed as recorded on 2026-12-07; local FastAPI authentication added on 2026-12-10.

This directory documents the existing Hetzner environment and the infrastructure decisions still needed for A.L.F.R.E.D. Its public holding page is deployed at [alfred.iernestlluch.info](https://alfred.iernestlluch.info/), and its PostgreSQL database and private pgAdmin run in a separate stack on the same host. A [FastAPI backend](../../api/README.md) now supports user authentication locally; business endpoints and production API deployment remain to be implemented. The existing Automation Framework provides a separate Dinantia browser-automation API.

## Documentation

| Document | Contents |
| --- | --- |
| [API production readiness](production-readiness.md) | Requirements and release checks for moving the local FastAPI backend to production |
| [Hetzner server](hetzner.md) | Server inventory, Docker stacks, public routing, configuration locations, and persistent data |
| [A.L.F.R.E.D. hosting](alfred-hosting.md) | Public domain, Arsys DNS instructions, holding page, deployment, and verified release record |
| [PostgreSQL and pgAdmin](../../infrastructure/database/README.md) | Containers, schema creation, database roles, protected credentials, SSH access, and backups |
| [Automation Framework](automation-framework.md) | Dinantia API contract, execution flow, configuration, integration constraints, and code ownership |
| [Operations](operations.md) | Inspection, development, deployment, verification, backup limitations, and troubleshooting |
| [Database specifications](../database/README.md) | A.L.F.R.E.D. business schemas and rules |
| [Database bootstrap](../../database/README.md) | PostgreSQL requirements and installation scripts |

## Evidence and verification

The following sources informed this baseline:

1. The supplied handover, titled **Prompt maestro: servidor Hetzner y Automation Framework**. Server addresses, remote paths, and production timing settings are reported by that handover.
2. Inspection of `/Users/mikellopez/Documents/Codex/hetzner/script_incidencies` on branch `main`, local HEAD `48a7fde` (`Increase Dinantia export download diagnostics`). Its README, endpoint map, Compose files, Caddyfile, Dockerfile, application code, and operational scripts corroborate the local implementation described here.
3. Live inspection and holding-page deployment on 2026-12-07: Docker containers, shared proxy mounts, Caddy version, authoritative DNS, public HTTPS, and existing HTTP services were checked. See the [release record](alfred-hosting.md#release-record-2026-12-07) for the observed results and scope.
4. PostgreSQL/pgAdmin deployment on 2026-12-07: the canonical schema was tested in an isolated temporary database, deployed into persistent storage, and checked through authenticated database connections and pgAdmin login. See the [database release record](../../infrastructure/database/deployment-record.md).

The Automation Framework's deployed commit, its effective secret configuration, Dinantia login/export, host firewall rules, server patching, and disaster-recovery backups remain unverified. A holding-page deployment does not establish that the full A.L.F.R.E.D. application is deployed.

The A.L.F.R.E.D. workspace is maintained in a local Git repository at its root; see the [root setup guide](../../README.md). The Automation Framework is maintained in its own repository. Its local shared Caddyfile was updated to match the live configuration, preserving existing routes and other working-tree changes; this prevents its deployment script from overwriting the A.L.F.R.E.D. route with an older copy.

## Existing request path

```mermaid
flowchart LR
    Client[API client] -->|HTTPS| Caddy[Caddy]
    Visitor[Web visitor] -->|HTTPS| Caddy
    Caddy -->|proxy network: alfred:8080| Static[A.L.F.R.E.D. holding page]
    Caddy -->|proxy network: automation:8000| API[FastAPI / Uvicorn]
    API --> Browser[Playwright / Firefox]
    Browser --> Dinantia[Dinantia]
    Browser --- Session[(Persistent browser session)]
```

Caddy also has a separate route from `hetzner.iernestlluch.info` to `educa-api:8000`. That service's relationship to the future A.L.F.R.E.D. application remains to be determined.

## Decisions and checks still needed for A.L.F.R.E.D.

| Area | Established baseline | Next decision or verification |
| --- | --- | --- |
| Application hosting | Domain `alfred.iernestlluch.info` and holding-page stack `/home/super/stacks/alfred` are live behind Caddy; the new local backend uses FastAPI | Plan the API container, proxy route, frontend runtime, and rollout; clarify whether `educa-api` is related |
| PostgreSQL | PostgreSQL 18.7 hosts database `alfred`, with 15 business schemas, 169 tables, private networking, separate roles, and pgAdmin through SSH | Define versioned migrations and connect the future application using `alfred_app` |
| Capacity and host access | SSH access is configured outside the application repository | Inventory OS, CPU, RAM, disk, patching, SSH policy, and Hetzner/host firewall rules |
| Network exposure | Automation and A.L.F.R.E.D. publish no application ports; Caddy publishes 80/443; Docker also reports published Portainer and Odoo ports | Review host/Hetzner firewall policy and the exposure of other stacks |
| Persistent data | Automation, Caddy, PostgreSQL, and pgAdmin use named volumes; a PostgreSQL baseline logical backup and restore test passed | Define retention, off-server storage, encryption, monitoring, and scheduled restore checks for all persistent data |
| Files and encryption | Database specifications place private files and encryption keys outside business tables | Choose storage, access controls, key management, and backup coverage |
| Secrets | Database and pgAdmin use distinct generated file-backed secrets and a protected credential bundle outside the workspace | Define ongoing rotation, recovery ownership, and future application-secret provisioning |
| Monitoring | Automation has a lightweight `/health` endpoint | Define uptime checks, alerts, log retention/redaction, disk monitoring, and Dinantia failure monitoring |
| Releases | Automation uses a local test-and-deploy script and a mutable image tag | Define A.L.F.R.E.D. release identification, staging, rollback, migrations, and deployment ownership |
| Dinantia integration | Existing synchronous API returns Excel and serializes browser work | Decide server-side integration, timeout/retry behavior, import idempotency, and whether queued jobs are required |

The existing Automation Framework token is a service credential. A.L.F.R.E.D. should keep it in protected server-side configuration rather than distributing it to browsers or mobile clients. This is a proposed integration boundary, not a deployed A.L.F.R.E.D. feature.

## Maintenance

Record the date, evidence, and result when live checks or architecture decisions are made. Keep intended configuration, observed production state, and proposed changes distinguishable. Store no passwords, API tokens, environment-file contents, session files, student exports, or diagnostic screenshots in these documents.
