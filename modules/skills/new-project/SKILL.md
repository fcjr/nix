---
name: new-project
description: Scaffold a new TypeScript project in ~/git — interview, then build it to house style.
disable-model-invocation: true
---

# New project

Scaffold a new TypeScript project as a pnpm workspace in `~/git/<name>`, wired to
GitHub Actions and committed.

## Interview

Read the invocation args first — `/new-project a URL shortener API` already settles
the name and the shape. **Ask only what the args leave open**, in a single
`AskUserQuestion` round:

| Field | Options | Default |
|---|---|---|
| shape | web / api / mobile / lib / cli | infer from the description |
| license | MIT / Apache-2.0 / none | MIT |
| GitHub | private repo now / public repo now / local only | private repo now |

The name comes from the args; ask for it in prose if it is missing. If
`~/git/<name>` already exists, settle on a different name with the user before
touching anything.

Shapes are **additive** — a phone app with a backend is `mobile` + `api`, and each
recipe runs in full:

| Shape | What it is | Recipe |
|---|---|---|
| web | Vite + React front end and a Hono API in one Worker, on D1 | [`shapes/cloudflare.md`](shapes/cloudflare.md) |
| api | the same Worker without a front end | [`shapes/cloudflare.md`](shapes/cloudflare.md) |
| mobile | Expo app, expo-router, EAS builds | [`shapes/mobile.md`](shapes/mobile.md) |
| lib | package published to npm | [`shapes/npm.md`](shapes/npm.md) |
| cli | npm package with a `bin` entry | [`shapes/npm.md`](shapes/npm.md) |

## House defaults

Settled — never raised in the interview:

- **Scaffold the real thing, not a starter version of it.** Where a shape has a
  full-strength form — a release pipeline with a signed bump commit, a deploy
  gated on migrations — build that one. A lighter version with a note about
  graduating later is a version that never graduates, and it is cheapest to get
  right on day one when nothing depends on it yet.
- **Reference repos on disk beat anything written here.** Read the real files and
  mirror them, substituting names; reproducing config from memory is how a
  scaffold arrives already stale. Each shape file names its reference.
- **pnpm runs everything.** `pnpm dlx` for one-off tools, `pnpm exec` to reach a
  local binary, `pnpm version` to bump — `npm` and `npx` never appear in a script,
  a workflow, or a command handed to the user, and the only lockfile is
  `pnpm-lock.yaml`. A reference repo that uses npm is being copied for its flow,
  not its package manager.
- pnpm workspace, even for a single app. Members are `apps/*` (deployables) and
  `packages/*` (shared), each named `@<project>/<member>`.
- Root `package.json` is `private: true`, `type: module`, `version: 0.1.0`,
  `packageManager` pinned to the installed pnpm (`pnpm --version`), and scripts
  that delegate: `"web": "pnpm --filter @<project>/web dev"`.
- TypeScript strict, plus `noUnusedLocals`, `noUnusedParameters`,
  `noFallthroughCasesInSwitch`. ESM throughout, `moduleResolution: bundler`.
- No linter, no formatter on web/api/lib/cli — `tsc` is the check. Mobile is the
  exception and gets the full set: `eslint-config-expo`, prettier, and jest.
- Cloudflare projects carry `wrangler` as a devDependency with a `"wrangler":
  "wrangler"` passthrough script, so `pnpm wrangler …` is always available
  instead of a global install.
- Node 22.

## Scaffold

1. `mkdir -p ~/git/<name>`, `git init`
2. Root `package.json`, `pnpm-workspace.yaml`, `.gitignore`, `LICENSE`, and a
   `README.md` whose first line is the one-line description from the interview.
   pnpm 10 refuses postinstall scripts unless the workspace opts in, so
   `pnpm-workspace.yaml` needs `onlyBuiltDependencies` listing whatever the shape
   pulls in (`esbuild`, `workerd`) — without it the first build fails with no
   obvious cause
3. Follow the shape recipe
4. `pnpm install`
5. `.github/workflows/ci.yml` below, plus whatever workflow the shape adds

## CI

Every project gets typecheck-and-build on `main` and on PRs:

```yaml
name: ci
on:
  push:
    branches: [main]
  pull_request:
jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: pnpm/action-setup@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: pnpm
      - run: pnpm install --frozen-lockfile
      - run: pnpm -r build
```

## Done when

- `pnpm install` runs clean and every CI command passes locally — run them, do not
  assume
- on a Cloudflare shape: `pnpm db:migrate:local` applied and `pnpm dev` serving
- one commit on `main` holding the whole tree
- if a GitHub repo was asked for: `gh repo create` done, pushed, URL reported
- the deploy or publish step is either done or reported as the one thing left,
  with the exact command
