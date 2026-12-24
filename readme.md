# Bake::Gem::GitHub

Reviewed GitHub releases for Ruby gems, using `bake-gem` for branch preparation, independent content validation, and clean builds.

[![Development Status](https://github.com/socketry/bake-gem-github/workflows/Test/badge.svg)](https://github.com/socketry/bake-gem-github/actions?workflow=Test)

## Motivation

Maintainers need a shared release process that they can run locally or through GitHub. This gem prepares release pull requests for review, validates their generated content, and publishes the merged release through GitHub Actions using RubyGems Trusted Publishing. Retained artifacts and attestations allow interrupted releases to resume using the original verified bytes.

## Usage

Please see the [project documentation](https://socketry.github.io/bake-gem-github/) for more details.

  - [Getting Started](https://socketry.github.io/bake-gem-github/guides/getting-started/index) - This guide explains how to configure reviewed Ruby gem releases and prepare the first release PR with `bake-gem-github`.

  - [Preparing Releases](https://socketry.github.io/bake-gem-github/guides/preparing-releases/index) - This guide explains how to request a release PR, resume interrupted preparation, and refresh generated content when the default branch changes.

  - [Verifying Releases](https://socketry.github.io/bake-gem-github/guides/verifying-releases/index) - This guide explains how publishing binds a gem to its reviewed source and how to verify the downloaded artifact and attestations.

  - [Recovering Releases](https://socketry.github.io/bake-gem-github/guides/recovering-releases/index) - This guide explains how to resume an interrupted publishing workflow using the original gem and its verification evidence.

## Releases

Please see the [project releases](https://socketry.github.io/bake-gem-github/releases/index) for all releases.

### v0.8.0

  - Publish additional platform gems, e.g. `java`, from the same reviewed release. Configure `platforms` in `config/release.yaml` and run `gem:github:setup:update`. Each platform is built in its own unprivileged job and checked against the ruby package; every package is verified and preserved before the first upload, and all are verified on RubyGems before tagging. Projects without `platforms` keep identical workflows and receipts.
  - Verify platform packages in `pkg` with `gem:github:release:verify`.

### v0.7.1

  - `gem:github:setup:publisher` and `gem:github:setup:plan publisher=true` use your saved RubyGems key when no `GEM_HOST_API_KEY` or `key` is given, instead of always signing in for a temporary key. If the saved key lacks the `configure_trusted_publishers` scope, RubyGems offers to add it once. A temporary in-memory key is still used when no key is saved.

### v0.7.0

  - Remove RubyGems certificate signing and its private-key requirement. Publishing always builds unsigned gems and verifies Sigstore and GitHub provenance attestations.
  - Remove the setup `signing` option. Regenerate workflows with `gem:github:setup:update` to remove legacy configuration and signing-secret references.

### v0.6.0

  - Register RubyGems trusted publishers from the gemspec and release configuration with `gem:github:setup:publisher`, reusing existing registrations and RubyGems authentication/MFA support.
  - Check publisher registration explicitly with `gem:github:setup:plan publisher=true`.

### v0.5.0

  - Support rebase merging by requiring each release PR to contain exactly one commit, while leaving ordinary PRs unrestricted. Generated rules allow merge, squash, and rebase methods according to repository settings.

### v0.4.0

  - Reject Secret environment reviewer teams before applying release settings, and verify that GitHub retained the requested reviewers and existing protections after updating the environment.

### v0.3.1

  - Publish validated release PRs from pushes to the default branch, retaining the exact merged commit and environment approval without requiring `pull_request_target`.
  - Queue publishing jobs without replacing pending releases when later changes land.

### v0.3.0

  - Configure publishing environment reviewers through release setup while preserving existing environment protections.
  - Stop generating `.github/releasing.md`; release instructions are maintained in the shared guide and agent context.
  - Resume interrupted release preparation and explicitly refresh stale release PRs while preserving their previous commits.
  - Preserve all release files in one archive before individual asset uploads, so reruns can recover interrupted drafts.

### v0.2.0

  - Use only the version tag for GitHub release titles.

### v0.1.0

  - Include the version's release notes in GitHub releases using `bake-releases`.
  - Update generated release files in the working tree with `gem:github:setup:update`.

## Contributing

We welcome contributions to this project.

1.  Fork the repository.
2.  Create your feature branch (`git checkout -b my-new-feature`).
3.  Commit your changes (`git commit -am 'Add some feature.'`).
4.  Push to the branch (`git push origin my-new-feature`).
5.  Create a new pull request.

### Running Tests

To run the test suite:

``` bash
$ bundle exec sus
```

### Making Releases

To prepare a release branch and open a pull request from an up-to-date `main`:

``` bash
$ bundle exec bake gem:github:release:patch # or minor or major
```

See [bake-gem-github](https://github.com/socketry/bake-gem-github) for setup, remote releases, and recovery.

### Developer Certificate of Origin

In order to protect users of this project, we require all contributors to comply with the [Developer Certificate of Origin](https://developercertificate.org/). This ensures that all contributions are properly licensed and attributed.

### Community Guidelines

This project is best served by a collaborative and respectful environment. Treat each other professionally, respect differing viewpoints, and engage constructively. Harassment, discrimination, or harmful behavior is not tolerated. Communicate clearly, listen actively, and support one another. If any issues arise, please inform the project maintainers.
