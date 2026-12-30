---
name: fork-release
description: Cut, verify and stage an HBR release (v<upstream>-hbr.<n> tag on hbr/integration, ghcr image). Use when asked to release, tag, cut hbr.<n>, or prepare a build for Ditto or production.
---

# Releasing an HBR build

Authority: `fork/STRATEGY.md` "Releases and Deployment" and "The HBR changelog". Deploy steps on Ditto/Porygon are in the local `prod-ops` skill.

## Cut it

Every release is a public tag and ghcr image. The private flow (`sec/release-*`, unpushed tags, `gatherpack-private` images) ended with `hbr.34`.

1. Sync first if upstream moved (`fork-sync` skill). Run `~/dev/gatherpack/bin/fork-loose-ends`: commit, push, merge or remove what it lists; a feature commit not in the last release is expected only if this release ships it. Every manifest branch has a `fork/catalog.yml` entry and a sample data file, or the rebuild warns and CI fails.
2. Pick the tag: next `n` after the latest `git tag -l 'v*-hbr.*' --sort=-v:refname | head -1`.
3. In `~/dev/gatherpack/integration/`: `bin/fork-rebuild --release v<upstream>-hbr.<n>`. The script refuses a tag that exists on another build or doesn't come after the latest release.
4. Preview the changelog if needed: `bin/fork-changelog --stdout`. Its "What's new" section is the start of the release notes.
5. Full suite + RuboCop + system tests (`gp-test` agent), and `bin/brakeman --no-pager` in the integration worktree: only the tag's CI runs Brakeman, and a warning (a stale `config/brakeman.ignore` fingerprint counts) skips the image publish. Then `git push --force-with-lease origin hbr/integration` and wait for the HBR Integration workflow (`gh run list --workflow hbr-integration.yml --limit 1`).
6. Tag the rebuild's last commit, the "Update HBR changelog" commit, with exactly that name. Use an annotated tag with a message modeled on the previous one (`git tag -n20 <previous>`). Push the tag. Never `v*` for anything but a release: it triggers an image publish. Upstream-candidate checkpoints use `upstream-candidate/<feature>-<n>`.
7. Check that the image build passes for amd64 and arm64. The tag push runs the **CI** workflow, whose `publish` jobs call `build.yml`; `build.yml` runs on its own only when dispatched by hand. Watch `gh run list -R frc1747/gatherpack --workflow ci.yml --branch <tag> --limit 1`, then confirm `publish / Build linux/amd64`, `publish / Build linux/arm64` and `publish / Publish manifest` with `gh run view <id> -R frc1747/gatherpack --json jobs`.

## Before it goes to production

- Migrations must run cleanly from the previous release's database state, not just from empty: restore a fresh production snapshot into a throwaway DB, migrate, then delete the snapshot (it holds PII).
- Compare the release with what production runs; list the migrations and settings changes the operator must know about.
- Ditto gets the release first (`prod-ops` skill). Production switches only when the fork owner changes `GATHERPACK_TAG` themselves.

## After

Record the release in `FORK.md` in the same session: `hbr.<n>` in the Shipped column of every manifest row still showing `—`. In `fork/backlog/README.md` and each item's file, move every `started` item the release includes to `live hbr.<n>` (upstream kinds) or `shipped hbr.<n>` (fork-only). Push it to `hbr/platform` directly. In the local workspace, replace the matching line in `~/dev/gatherpack/STATE.md` whenever a release lands on Ditto or Demo. If the `Next:` line of `~/dev/gatherpack/tasks/STATUS.md` names an item this release ships, or a release it replaces, rewrite that line. If the compose file, entrypoint or seeds changed, rerun the "Try it in a container" steps from `fork/sample_data/README.md` in a scratch dir against the new image before pointing anyone at them.

Last step: run `fork-loose-ends` again, now against the new tag. It must report no loose ends; anything that has to stay is named to the fork owner with the reason. Retired branches are deleted one release after they retire (ask first).
