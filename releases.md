# Releases

## Unreleased

  - Fix publishing additional platforms when the project's dependencies are incompatible with the signing tool, e.g. `json` 3.3. They are now installed in `vendor/bundle`, as they already were without additional platforms. Run `gem:github:setup:update` to update the workflow.

## v0.8.0

  - Publish additional platform gems, e.g. `java`, from the same reviewed release. Configure `platforms` in `config/release.yaml` and run `gem:github:setup:update`. Each platform is built in its own unprivileged job and checked against the ruby package; every package is verified and preserved before the first upload, and all are verified on RubyGems before tagging. Projects without `platforms` keep identical workflows and receipts.
  - Verify platform packages in `pkg` with `gem:github:release:verify`.

## v0.7.1

  - `gem:github:setup:publisher` and `gem:github:setup:plan publisher=true` use your saved RubyGems key when no `GEM_HOST_API_KEY` or `key` is given, instead of always signing in for a temporary key. If the saved key lacks the `configure_trusted_publishers` scope, RubyGems offers to add it once. A temporary in-memory key is still used when no key is saved.

## v0.7.0

  - Remove RubyGems certificate signing and its private-key requirement. Publishing always builds unsigned gems and verifies Sigstore and GitHub provenance attestations.
  - Remove the setup `signing` option. Regenerate workflows with `gem:github:setup:update` to remove legacy configuration and signing-secret references.

## v0.6.0

  - Register RubyGems trusted publishers from the gemspec and release configuration with `gem:github:setup:publisher`, reusing existing registrations and RubyGems authentication/MFA support.
  - Check publisher registration explicitly with `gem:github:setup:plan publisher=true`.

## v0.5.0

  - Support rebase merging by requiring each release PR to contain exactly one commit, while leaving ordinary PRs unrestricted. Generated rules allow merge, squash, and rebase methods according to repository settings.

## v0.4.0

  - Reject Secret environment reviewer teams before applying release settings, and verify that GitHub retained the requested reviewers and existing protections after updating the environment.

## v0.3.1

  - Publish validated release PRs from pushes to the default branch, retaining the exact merged commit and environment approval without requiring `pull_request_target`.
  - Queue publishing jobs without replacing pending releases when later changes land.

## v0.3.0

  - Configure publishing environment reviewers through release setup while preserving existing environment protections.
  - Stop generating `.github/releasing.md`; release instructions are maintained in the shared guide and agent context.
  - Resume interrupted release preparation and explicitly refresh stale release PRs while preserving their previous commits.
  - Preserve all release files in one archive before individual asset uploads, so reruns can recover interrupted drafts.

## v0.2.0

  - Use only the version tag for GitHub release titles.

## v0.1.0

  - Include the version's release notes in GitHub releases using `bake-releases`.
  - Update generated release files in the working tree with `gem:github:setup:update`.

## v0.0.5

  - Preserve and recover release files even when GitHub's release list is stale.

## v0.0.4

  - Preserve verified release files in a draft GitHub release before uploading to RubyGems, so reruns can recover when Actions artifacts disappear.
  - Wait for RubyGems registry propagation before finalizing releases.

## v0.0.1

  - Initial implementation.
