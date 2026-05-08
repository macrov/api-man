# APIMan Release Guide

This guide is the dogfood release contract. It keeps npm installation, native
app packaging, and local data compatibility predictable as APIMan starts being
used at work.

## Dogfood Publish

The first dogfood channel is the npm package:

```sh
npm install -g api-man
api-man doctor
api-man open
```

Release preflight:

```sh
npm run release:ready
```

When publishing to the public npm registry:

```sh
npm login
npm run release:ready:strict
npm publish --access public
git tag v$(node -p "require('./package.json').version")
git push origin main --tags
```

When publishing to a private company registry, use the company scope and
registry policy instead of the public command above. Keep the package name
stable once dogfood users install it; changing from `api-man` to a scoped name
requires a migration note and reinstall instructions.

```sh
npm login --registry <company-registry-url>
npm run release:ready:strict
npm publish --registry <company-registry-url>
```

## Version Compatibility

All user-visible release versions must match:

- `package.json` version.
- `cli/package.json` version.
- `macos/ApiMan/Support/Info.plist` `CFBundleShortVersionString`.

Use semver before every publish:

- Patch: UI fixes, CLI output fixes, docs, or tests with no schema change.
- Minor while `0.x`: new product features and additive local storage changes.
- Major later: breaking CLI/MCP contracts or data migrations that require a
  deliberate user step.

Before publishing an already-used version, run:

```sh
npm view api-man versions --json
```

Never republish the same version. Bump the version and publish a new tarball.

## Data Compatibility

The local SQLite database lives at:

```text
~/Library/Application Support/ApiMan/apiman.sqlite
```

Release rules:

- Node and Swift schema constants must match.
- New app versions may read older schema versions.
- Older app versions must reject future schema versions instead of opening and
  corrupting the workspace.
- Any schema bump must include native store tests and CLI storage tests.
- Destructive data migrations are not allowed in dogfood releases.

Before a schema-changing release, ask dogfood users to back up:

```sh
cp "$HOME/Library/Application Support/ApiMan/apiman.sqlite" \
  "$HOME/Library/Application Support/ApiMan/apiman.sqlite.bak"
```

## Smoke Test

After install:

```sh
api-man doctor
api-man list
api-man run "Echo query" --case "Quick echo" --env demo --json
api-man open
```

Expected:

- `doctor` says `Status: ready`.
- `list` shows the seeded demo collections.
- `run` returns a redacted JSON result.
- The native macOS window opens and can send a demo request.

## Rollback

If a release is bad:

```sh
npm deprecate api-man@<bad-version> "Use api-man@<good-version>."
npm install -g api-man@<good-version>
api-man update
api-man doctor
```

If the bad release changed schema, do not downgrade blindly. First restore the
database backup or ship a forward fix with a newer app version.

## Compatibility Checklist

Before marking a dogfood release ready:

- [ ] `npm run release:ready:strict` passes.
- [ ] npm registry check confirms this version is not already published.
- [ ] `api-man doctor` reports ready after install.
- [ ] A demo GET request runs.
- [ ] A demo POST body request runs.
- [ ] Release notes mention schema changes, if any.
- [ ] Git tag `vX.Y.Z` points at the published commit.
