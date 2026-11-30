---
name: release
description: Use when releasing a new minor version of bitsplat to GitHub
---

# Release

Releases a new **minor** version: increments the middle digit of the semver and resets the patch digit to 0 (e.g. `0.1.2` → `0.2.0`).

A minor version adds things: options, scenes, shows, file formats, a pipeline. What worked before still works, under the same names.

## Steps

### 1. Check the starting point

A release is cut from `main`, level with `origin/main`, with no changes to tracked files. (Untracked files do not matter: the folder holds renders and videos that are not part of the project.)

```bash
git fetch origin
git branch --show-current                 # main
git status --short --untracked-files=no   # prints nothing
git rev-parse HEAD origin/main            # the same commit twice
```

If any of these is not so, stop and say which. Do not switch branches, stash or pull to make it so.

### 2. Determine next version

bitsplat is a Swift package, and a Swift package's version is its latest `vX.Y.Z` tag: no file holds it.

```bash
git tag --list 'v[0-9]*' --sort=-v:refname | head -1
```

If that prints nothing there has been no release yet, and the current version is `0.0.0`. (The `simple-renderer` tag marks the last commit of an earlier renderer. It is not a version.)

Next version is `X.(Y+1).0`.

### 3. Check that it builds and verifies

There is no CI. These are the checks, and all must pass:

```bash
swift build -c release
swift run -c release SplatViewer Samples/toadstool.ply --verify-sort
swift run -c release SplatViewer Samples/toadstool.ply --verify-gbuffer
swift run -c release SplatViewer --demo castle --verify-gbuffer
```

If one fails, stop and report it. Do not release round a failure.

### 4. Update CHANGELOG.md

If `CHANGELOG.md` does not exist, create it with the one line `# Changelog`. Prepend a new section at the top (after the `# Changelog` heading) for the new version:

```markdown
## X.(Y+1).0 — YYYY-MM-DD

### New features
...

### Improvements
...

### Bug fixes (if applicable)
...

### Infrastructure / Documentation (if applicable)
...
```

Summarise the commits since the previous tag. `main` is a line of merged pull requests, and their commits' messages say what changed and why, so read the bodies, not only the subjects:

```bash
git log vX.Y.Z..HEAD --first-parent --oneline
git log vX.Y.Z..HEAD --no-merges
```

For the first release there is no previous tag: leave the range out, and write what the project is and can do, from the README, not one line per commit.

Write for someone who uses `SplatViewer`: name the option, scene, show or file format each entry is about (`--pipeline texels`, `--show lake`, `.glb`), say what it does now, and give the figure if the commit measured one. Leave out refactors that change nothing a user can see.

If the commits remove or rename an option, a scene or a show, change what an existing option means, or stop reading files that were read before, this is not a minor release: say so, and that `/major-release` is the skill for it, before going on. A change of default that alters existing pictures belongs under its own `### Changed` heading, with how to get the old picture back.

### 5. Update RELEASE.md

Replace the entire contents of `RELEASE.md` with only the body of the new changelog entry (the sections under the new version heading), each heading one level up. **No top-level header**: start directly with `## New features` or equivalent.

### 6. Commit, tag, push and release

```bash
git add CHANGELOG.md RELEASE.md
git commit -m "Release vX.(Y+1).0: <one-line summary>"
git tag -a vX.(Y+1).0 HEAD -m "<same one-line summary>"
git push origin main --follow-tags
gh release create vX.(Y+1).0 --title "vX.(Y+1).0" -F RELEASE.md
```

The tag **must point to HEAD**, the release commit, so that the tag's tree holds its own changelog entry.

## What happens next

Nothing happens by itself: the repository has no workflows, and `gh release create` above is what makes the GitHub release, from `RELEASE.md`. Nothing is published anywhere else. A Swift package is fetched by its tag, so pushing the tag is the release as far as SwiftPM is concerned.

Finish by giving the release's URL (`gh release view vX.(Y+1).0 --json url --jq .url`).
