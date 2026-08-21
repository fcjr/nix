# Cloudflare shape

A Worker on Cloudflare with a D1 database, Drizzle, and better-auth. Two variants:
**web** adds a Vite + React front end served from the same Worker; **api** is the
Worker alone.

**Mirror these repos rather than the snippets below** — they are live and the
snippets are a summary:

| Reference | For |
|---|---|
| `~/git/domestic-computer/apps/web` | D1 + Drizzle + better-auth wiring end to end |
| `~/git/parts/apps/web` | TanStack Router, zod-openapi + Scalar API docs |
| `~/git/verdancy/.github/workflows/deploy-app.yaml` | migrate-then-deploy CI |

## Layout

```
apps/web/                      # or apps/api
  src/client/                  # web only — React entry, routes
  src/worker/index.ts          # Hono app, auth mount
  src/worker/auth.ts           # better-auth factory
  src/db/schema.ts             # your tables
  src/db/auth-schema.ts        # better-auth's tables
  migrations/                  # drizzle-kit output, applied by wrangler
  drizzle.config.ts
  wrangler.jsonc
```

## package.json

`wrangler` is a devDependency and gets its own passthrough script, so
`pnpm wrangler <anything>` works from the app directory:

```json
"scripts": {
  "dev": "vite",
  "build": "tsc && vite build",
  "deploy": "pnpm build && wrangler deploy",
  "wrangler": "wrangler",
  "cf-typegen": "wrangler types",
  "db:generate": "drizzle-kit generate",
  "db:migrate:local": "wrangler d1 migrations apply <db-name> --local",
  "db:migrate:remote": "wrangler d1 migrations apply <db-name> --remote"
}
```

Root `package.json` gets `"wrangler": "pnpm --filter @<project>/web exec wrangler"`
so it also works from the repo root.

- deps: `hono`, `@hono/zod-openapi`, `@scalar/hono-api-reference`, `zod`,
  `drizzle-orm`, `better-auth` — plus `react`, `react-dom`,
  `@tanstack/react-router` on **web**
- devDeps: `wrangler`, `drizzle-kit`, `typescript` — plus `vite`,
  `@cloudflare/vite-plugin`, `@vitejs/plugin-react`,
  `@tanstack/router-plugin`, `@types/react`, `@types/react-dom` on **web**

Install at current versions (`pnpm add <pkg>@latest`); do not pin from the
reference repos, they are snapshots.

## Provisioning

Do this before writing `wrangler.jsonc`, and use the real values it returns:

```sh
pnpm wrangler d1 create <project>-db     # prints database_id
pnpm wrangler whoami                     # account_id
```

```jsonc
{
  "$schema": "node_modules/wrangler/config-schema.json",
  "name": "<project>-web",
  "main": "src/worker/index.ts",
  "compatibility_date": "<today>",
  "compatibility_flags": ["nodejs_compat"], // better-auth: node:crypto, node:async_hooks
  "observability": { "enabled": true },
  // web only — the API hits the Worker, everything else falls back to index.html
  "assets": {
    "not_found_handling": "single-page-application",
    "run_worker_first": ["/api/*"]
  },
  "d1_databases": [
    {
      "binding": "DB",
      "database_name": "<project>-db",
      "database_id": "<from d1 create>",
      "migrations_dir": "migrations"
    }
  ]
}
```

Leave `routes` out until a domain exists — a fresh Worker deploys to
`workers.dev`.

## Database and auth

`drizzle.config.ts` points at both schema files and emits into `migrations/`, so
`wrangler d1 migrations apply` is the only thing that ever touches the database:

```ts
export default defineConfig({
  dialect: "sqlite",
  schema: ["./src/db/schema.ts", "./src/db/auth-schema.ts"],
  out: "./migrations",
});
```

`src/db/auth-schema.ts` is generated, not hand-written:

```sh
pnpm dlx @better-auth/cli@latest generate --output src/db/auth-schema.ts
```

Wire better-auth over the D1 binding (`drizzleAdapter`, `provider: "sqlite"`,
`basePath: "/api/auth"`) and mount it in the Worker at `/api/auth/*`. Copy the
factory from `domestic-computer/apps/web/src/worker/auth.ts` and strip the
bootstrap-admin policy unless the user wants it.

Secrets: `BETTER_AUTH_SECRET` is `openssl rand -hex 32`, set with
`pnpm wrangler secret put BETTER_AUTH_SECRET` for remote and written to a
gitignored `.dev.vars` for local.

Then: `pnpm db:generate && pnpm db:migrate:local` before the first `pnpm dev`.

## Deploy workflow

`.github/workflows/deploy.yml` — migrations land before the code that expects
them, and a failed migration blocks the deploy:

```yaml
name: deploy
on:
  push:
    branches: [main]
    paths: ["apps/web/**", "pnpm-lock.yaml", ".github/workflows/deploy.yml"]
  workflow_dispatch:

concurrency:
  group: deploy
  cancel-in-progress: false

jobs:
  migrate:
    name: Apply D1 migrations
    runs-on: ubuntu-latest
    environment: deploy
    steps:
      - uses: actions/checkout@v4
      - uses: pnpm/action-setup@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: pnpm
      - run: pnpm install --frozen-lockfile
      - uses: cloudflare/wrangler-action@v3
        with:
          apiToken: ${{ secrets.CLOUDFLARE_API_TOKEN }}
          workingDirectory: apps/web
          command: d1 migrations apply <project>-db --remote

  deploy:
    needs: migrate
    runs-on: ubuntu-latest
    environment: deploy
    steps:
      - uses: actions/checkout@v4
      - uses: pnpm/action-setup@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: pnpm
      - run: pnpm install --frozen-lockfile
      - run: pnpm --filter @<project>/web run cf-typegen
      - run: pnpm --filter @<project>/web build
      - uses: cloudflare/wrangler-action@v3
        with:
          apiToken: ${{ secrets.CLOUDFLARE_API_TOKEN }}
          workingDirectory: apps/web
```

Set the `CLOUDFLARE_API_TOKEN` secret on a `deploy` environment
(`gh secret set CLOUDFLARE_API_TOKEN --env deploy`) and tell the user if the
token is not available to set.
