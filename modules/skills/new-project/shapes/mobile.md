# Mobile shape

An Expo app with expo-router, built and submitted through EAS. Mirror
`~/git/authmonster` — it is the most complete one, and Frank wrote most of it.
`~/git/slow-your-roll/apps/mobile` is the same shape inside a workspace.

Take authmonster's **update and build flow** wholesale. Do not take its
packaging: it is npm with a `package-lock.json` in a flat single-package repo, and
that is the one part slow-your-roll gets right. Every new project is a pnpm
workspace with the app at `apps/mobile`, no exceptions.

Mobile is additive: pair it with the Cloudflare shape when the app needs a
backend, and the Worker's API is what the app talks to.

## Scaffold

```sh
cd apps && pnpm create expo-app@latest mobile --template default
```

The template is expo-router based already. Reconcile it with the house layout:
package name `mobile`, `private: true`, `main: "expo-router/entry"`.

`expo-dev-client` and `expo-updates` go in from the start — device builds and OTA
updates both depend on them, and retrofitting means a rebuild. `start` runs
against the dev client (`expo start --dev-client`); keep a plain `expo start` as
`go` for the rare Expo Go check.

## Scripts

```json
"scripts": {
  "start": "expo start --dev-client",
  "go": "expo start",
  "clear": "expo start --dev-client -c",
  "ios": "expo run:ios",
  "android": "expo run:android",
  "ios:device": "expo run:ios --device",
  "android:device": "expo run:android --device",
  "build:ios": "eas build --platform ios --profile production --local",
  "build:android": "eas build --platform android --profile production --local",
  "deploy:ios": "eas build -p ios --profile production --auto-submit",
  "deploy:android": "eas build -p android --profile production --auto-submit",
  "deploy:all": "eas build --platform all --profile production --auto-submit",
  "deploy:update": "eas update --channel production",
  "lint": "expo lint",
  "typecheck": "tsc --noEmit",
  "test": "jest",
  "test:watch": "jest --watch"
}
```

Root delegates: `"mobile": "pnpm --filter mobile"`, `"start": "pnpm --filter mobile start"`.

`build:*` builds on the machine, `deploy:*` builds on EAS and submits — both are
kept, because a local build is the fast way to reproduce a store-build failure.

## eas.json

```json
{
  "cli": { "appVersionSource": "remote", "version": ">= 16.28.0" },
  "build": {
    "development": { "channel": "development", "developmentClient": true, "distribution": "internal" },
    "preview": { "channel": "preview", "distribution": "internal" },
    "production": { "channel": "production", "autoIncrement": true, "node": "22.22.0" }
  },
  "submit": { "production": {} }
}
```

`appVersionSource: "remote"` and `autoIncrement` put EAS in charge of build
numbers, so a store submission never collides with a hand-edited version.

Run `pnpm dlx eas-cli@latest init` inside `apps/mobile` to create the EAS project
and write its id into `app.json`. If the user is not logged in, report the
`eas login` command rather than inventing an id.

## Update and build flow

`app.json` decides which changes can ship over the air and which need a store
build. Both keys matter:

```json
"runtimeVersion": { "policy": "appVersion" },
"updates": {
  "enabled": true,
  "checkAutomatically": "ON_LOAD",
  "fallbackToCacheTimeout": 0,
  "url": "https://u.expo.dev/<eas-project-id>"
},
"extra": { "eas": { "projectId": "<eas-project-id>" } }
```

The `appVersion` runtime policy ties an update to the `version` string, so an OTA
update only ever reaches builds of that same version. That gives one rule, and it
is the thing to get right:

- **JS or asset change** → `pnpm deploy:update`, and existing installs pick it up
  on next launch
- **Native change** — a new native module, a config plugin, a bumped Expo SDK →
  raise `version` in `app.json` and run `pnpm deploy:ios` / `deploy:android`

Raise that `version` with `scripts/bump-version.sh`, the same checked-in bump
script the npm shape uses (see [`npm.md`](npm.md)) with `app.json` as the pinned
file — a version hand-edited in one place is the version that drifts.

Shipping an update after a native change without raising `version` pushes JS to a
binary that cannot run it. Raising `version` is what fences the two apart.

Build numbers are not part of this: `autoIncrement` and
`cli.appVersionSource: "remote"` leave those to EAS, so `version` stays a
deliberate, human decision and nothing in the repo has to be hand-edited per
build.

Channels map to profiles — `development`, `preview`, `production` — and
`deploy:update` targets `production` explicitly. Use `preview` with an internal
distribution build to test an update before it reaches the store channel.

## Toolchain

A native project pins its whole toolchain, not just Node — an Android SDK or NDK
drift is a build failure with a useless error. Copy the dev shell from
`~/git/authmonster/flake.nix`: `androidenv.composeAndroidPackages` (cmdline-tools,
platform-tools, build-tools, platform, NDK, cmake), plus `nodejs_22`, `ruby_3_4`
for CocoaPods, and `watchman`. Also write `.node-version` (`22`) and
`.tool-versions` for anyone outside nix.

## Lint, format, test

Mobile is the one shape with a formatter — `eslint-config-expo` plus prettier via
`eslint-config-prettier` and `eslint-plugin-prettier`. Copy `.prettierrc` from
authmonster verbatim (tabs, width 4, `printWidth: 150`, `singleQuote`,
`bracketSameLine`); house formatting is not worth re-deciding per project.

Tests are `jest` + `jest-expo`. The config needs a metro-aware babel transform, a
`transformIgnorePatterns` that lets the RN and Expo packages through, and a
`moduleNameMapper` for the `@/` alias — copy `jest.config.js` and `jest.setup.js`
from authmonster and trim the package list to what this project actually pulls in.

## CI

Builds run from the machine, not CI — both mobile repos work this way, and
`eas build --auto-submit` is the deploy. CI is lint and tests on PRs:

```yaml
name: ci
on:
  pull_request:
    types: [opened, synchronize, reopened, ready_for_review]
    branches: [main]
  push:
    branches: [main]
jobs:
  lint_and_test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: pnpm/action-setup@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: pnpm
      - run: pnpm install --frozen-lockfile
      - run: pnpm -r lint
      - run: pnpm -r typecheck
      - run: pnpm --filter mobile test -- --ci --coverage
```

This replaces the base `ci.yml` when mobile is the only app — there is nothing to
`build`. Alongside a Cloudflare app, keep both jobs in the one workflow.

## Crash reporting

`@sentry/react-native` goes in before the first store build, not after the first
crash report you cannot read. It needs a Sentry project DSN — set it up if the
user has one to hand, otherwise report it as the remaining step with the
`pnpm dlx @sentry/wizard -i reactNative` command.
