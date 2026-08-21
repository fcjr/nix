# npm package shape

A package published to npm, at `packages/<name>`. **lib** is importable only;
**cli** adds a `bin` entry. Mirror `~/git/rcade/cli`.

## package.json

```json
{
  "name": "<name>",
  "version": "0.0.1",
  "type": "module",
  "description": "<one line>",
  "license": "MIT",
  "repository": { "type": "git", "url": "https://github.com/fcjr/<repo>" },
  "files": ["dist"],
  "main": "./dist/index.js",
  "types": "./dist/index.d.ts",
  "bin": { "<name>": "./dist/bin.js" },
  "publishConfig": { "access": "public" },
  "scripts": {
    "build": "esbuild index.ts --outdir=dist --platform=node --format=esm --bundle && tsc --emitDeclarationOnly",
    "typecheck": "tsc --noEmit"
  }
}
```

- `bin`, and `bin.ts` with a `#!/usr/bin/env node` shebang, are **cli** only
- esbuild bundles; `tsc --emitDeclarationOnly` supplies the types
- deps for a cli: `commander` for arg parsing, `@inquirer/prompts` for interactive
  bits, `execa` for shelling out
- bundling a cli that needs CommonJS interop wants the `createRequire` banner from
  `rcade/cli`

## Version bumping

Every repo that ships a version does it the same way, and it is a **checked-in
script plus a tag**, never a hand-edited `package.json`. Mirror
`~/git/etchable/scripts/bump-version.sh` and `~/git/restorekit/scripts/bump-version.sh`.

`scripts/bump-version.sh [patch|minor|major]` — defaults to patch, runs locally,
and is the only thing that ever writes a version:

```bash
#!/usr/bin/env bash
# Bump the package version everywhere it is pinned, refresh the lockfile, commit.
# Usage: scripts/bump-version.sh [patch|minor|major]
set -euo pipefail

cd "$(dirname "$0")/.."
kind="${1:-patch}"
case "$kind" in patch|minor|major) ;; *) echo "usage: $0 [patch|minor|major]" >&2; exit 1 ;; esac

pkg=packages/<name>
current=$(node -p "require('./$pkg/package.json').version")
pnpm --filter <name> exec pnpm version "$kind" --no-git-tag-version >/dev/null
new=$(node -p "require('./$pkg/package.json').version")
echo "bumping $kind: $current -> $new"

# Sync the lockfile to the new version without touching dependencies.
pnpm install --lockfile-only

git commit --quiet -m "chore(release): bump version to $new" -- \
  "$pkg/package.json" pnpm-lock.yaml
echo "  committed: chore(release): bump version to $new"

echo
echo "done. next:"
echo "  git tag v$new && git push origin main v$new"
```

Two properties make it worth being a script rather than a workflow step:

- **It runs locally.** A release you cannot rehearse on your own machine is one
  you debug through the Actions tab.
- **It is the single place versions are written.** The moment a version is pinned
  in a second file — a `Cargo.toml`, a `tauri.conf.json`, an `app.json` — that
  file gets added here, and every edit is *verified to have changed something*.
  Copy restorekit's `replace()` helper for that: it applies the substitution and
  hard-fails when the file came back unchanged, which is what catches a rename
  that silently stopped matching.

## Release workflows

Two workflows, cut where the tag is: `bump-release.yml` is dispatched and ends by
pushing a tag; `publish.yml` triggers on that tag. The split is what makes a
release re-runnable — a failed publish is re-run against the existing tag instead
of burning a version number.

That split is also *why* the App token exists: a push made with the default
`GITHUB_TOKEN` deliberately triggers no workflows, so a tag pushed with it would
sit there and never publish.

```yaml
# .github/workflows/bump-release.yml
name: bump-release

# One-click release from the Actions tab: bump the version, commit, tag vX.Y.Z,
# and push — the tag then triggers publish.yml. Runs with a GitHub App token
# because pushes made with the default GITHUB_TOKEN don't trigger workflows.
on:
  workflow_dispatch:
    inputs:
      version_type:
        description: Version bump type
        required: true
        default: patch
        type: choice
        options: [patch, minor, major]

# Serialize workflows that commit to the repo.
concurrency:
  group: repo-commits
  cancel-in-progress: false

jobs:
  bump:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/create-github-app-token@v3
        id: app-token
        with:
          app-id: ${{ secrets.RELEASE_APP_ID }}
          private-key: ${{ secrets.RELEASE_APP_PRIVATE_KEY }}
      - uses: actions/checkout@v4
        with:
          token: ${{ steps.app-token.outputs.token }}
      - uses: pnpm/action-setup@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: pnpm
      - name: Configure git
        run: |
          git config user.name "Frank Chiarulli Jr."
          git config user.email "frank@frankchiarulli.com"
      - name: Bump version
        id: bump
        run: |
          scripts/bump-version.sh "${{ inputs.version_type }}"
          echo "version=$(node -p "require('./packages/<name>/package.json').version")" >> "$GITHUB_OUTPUT"
      - name: Tag and push
        run: |
          git tag "v${{ steps.bump.outputs.version }}"
          git push --no-verify origin HEAD "v${{ steps.bump.outputs.version }}"
```

```yaml
# .github/workflows/publish.yml
name: publish
on:
  push:
    tags: ["v*"]

jobs:
  publish:
    runs-on: ubuntu-latest
    environment: npm
    permissions:
      contents: read
      id-token: write   # npm provenance
    steps:
      - uses: actions/checkout@v4
      - uses: pnpm/action-setup@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: pnpm
          registry-url: https://registry.npmjs.org
      - run: pnpm install --frozen-lockfile
      - run: pnpm --filter <name> build
      - working-directory: packages/<name>
        run: pnpm publish --provenance --access public --no-git-checks
```

Publishing is **trusted publishing over OIDC** — `id-token: write` plus
`--provenance` — so there is no long-lived npm token in the repo at all.

When the repo publishes more than one package, scope the tag (`<name>-v$new`, as
rcade does) and give `publish` a matrix over the packages.

## Release prerequisites

The workflows are inert until these exist. Set what you can, and report the rest
as the remaining step with the exact command — do not leave a release pipeline
that fails on first run without saying so:

```sh
gh secret set RELEASE_APP_ID
gh secret set RELEASE_APP_PRIVATE_KEY
gh api -X PUT repos/{owner}/{repo}/environments/npm
```

- The App id and key come from the **existing release GitHub App** already used by
  `rcade`, `etchable`, `restorekit`, and `gud-display-mac` — reuse it, do not
  create a second one. It also has to be *installed* on the new repo, which is a
  browser step at `github.com/settings/installations`, so hand that to the user.
- Trusted publishing is configured per package on npmjs.com, and npm will not
  accept it for a name that does not exist yet. So the **first release is manual**:
  `pnpm publish --access public` from `packages/<name>`, then add the trusted
  publisher (repo + workflow `publish.yml` + environment `npm`) on the package
  settings page. Every release after that is `bump-release` from the Actions tab.
