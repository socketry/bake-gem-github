# Getting Started

This guide explains how to configure reviewed Ruby gem releases and prepare the first release PR with `bake-gem-github`.

## How releases work

Maintainers prepare a release PR containing the version bump and generated release notes. CI regenerates those changes from the current base to verify the content. Native GitHub rules control approval and merging. A push to the default branch starts release inspection; GitHub Actions builds the exact pushed commit only when it is a validated, merged release PR, then publishes its verified artifact to RubyGems.

`bake-gem` provides version updates, release hooks, and clean builds. `bake-gem-github` adds PR preparation, GitHub policy, and remote publishing. The supported process uses one gemspec, stable three-part versions, single-commit release PRs, and RubyGems.org. Release PRs can be squash merged, rebase merged, or merged with a merge commit.

## Installation

Add these dependencies to the maintenance group in `gems.rb`:

``` ruby
group :maintenance, optional: true do
	gem "bake-gem-github"
	gem "agent-context"
end
```

Install that group and its guidance:

``` bash
bundle config set --local with maintenance
bundle install
bundle exec bake agent:context:install
```

The companion requires `bake-gem` 0.15 or later. Its generated release workflows install maintenance dependencies with `BUNDLE_WITH=maintenance`.

Use a version constant in `lib/.../version.rb` and repeatable `after_gem_release_version_increment` hooks. Validation invokes these hooks from a clean base. Generation must not depend on changing network responses or the current time; review dependency updates that could alter generated content.

## Generate repository configuration

Run setup from the repository root with the actual required CI job names, including supported matrix entries:

``` bash
bundle exec bake gem:github:setup checks="3.3 on ubuntu,3.3 on macos,3.4 on ubuntu,3.4 on macos,4.0 on ubuntu,4.0 on macos,check,ruby on ubuntu,ruby on macos,validate"
bundle exec bake gem:github:setup:plan
```

This example follows the standard `bake modernize` test, RuboCop, and coverage job names. Select the jobs produced by your repository. Experimental Ruby jobs are not required. Setup adds `Release validation` automatically.

Setup discovers the canonical GitHub repository and default branch through `gh`. It generates three release workflows, `config/release.yaml`, and four native ruleset payloads. Identical reruns do nothing; conflicting existing files stop generation before any file is written. Review and commit the files in a setup PR, and remove conflicting publishing workflows.

The rules require two approvals by default, allow explicit administrator bypass, dismiss stale reviews, require approval of the last push, and require up-to-date CI. They protect default-branch history and release tags against deletion or replacement. These branch rules apply to **all PRs** into the default branch. An ordinary administrator approval counts as one review; bypass is a separate action.

## Publish additional platforms

A release publishes one `ruby` platform gem by default. If your gem also needs a package built by another Ruby, such as a `java` gem containing a compiled `.jar`, add `platforms` to `config/release.yaml` and regenerate the workflows with `gem:github:setup:update`:

``` yaml
platforms:
  java:
    ruby: jruby-9.4
    build: bundle exec rake compile
    files:
    - lib/example_ext.jar
```

  - `ruby` is the version installed by `ruby/setup-ruby`.
  - `build` is the command which generates the additional files, after `bundle install`.
  - `files` lists every file which the platform gem adds to the `ruby` gem.

Your gemspec must select the platform and additional files when evaluated by that Ruby, because the job then runs `gem build *.gemspec`. Bundler resolves optional groups too, so exclude maintenance gems which that Ruby can't install.

The platform job has read-only access to the repository, with no secrets or publishing identity. The platform gem must have the same metadata and files as the `ruby` gem, apart from its platform, the declared files, and any extensions it omits; it can't have different dependencies. Release validation performs the same build and check on every PR, and fails if a platform build fails. The contents of the declared files can't be checked against their source, so trust in them depends on the Ruby, build command, and dependencies used by that job. The package is available as a workflow artifact for inspection before a release manager approves the publishing job.

Jobs which run on the default branch can write to the shared dependency cache. Publishing workflows with additional platforms install their dependencies without it, so that a platform build can't affect the publishing job.

To check packages you have built in `pkg`, using each Ruby:

``` bash
bundle exec bake gem:github:release:verify
```

One RubyGems Trusted Publisher covers every platform of a gem.

## Configure publishing credentials

Create a `rubygems` GitHub environment restricted to the default branch. For an existing gem on RubyGems.org, run this task from the repository root as a gem owner:

``` bash
bundle exec bake gem:github:setup:publisher
```

The task reads the gem name from its gemspec and the owner/repository and environment from `config/release.yaml`. It registers the **`release-publish.yaml`** workflow with the configured environment (**`rubygems`** by default). An exact existing match is reused, so reruns do not create duplicate registrations. Other publishers are preserved; the task does not remove or replace them.

The task uses your RubyGems credentials in the same order as `gem` commands: `GEM_HOST_API_KEY`, a named credential selected with `key=publisher`, then your saved key for RubyGems.org. If that key lacks the `configure_trusted_publishers` scope, RubyGems prompts for your credentials once and adds the scope to it, so later runs don't prompt. Without any saved key, the task prompts for RubyGems credentials and any required MFA verification, requests a key with only the `configure_trusted_publishers` scope, expiring after 15 minutes, and keeps it in memory without saving it. Registration and the optional plan check also accept `otp=123456` or `GEM_HOST_OTP_CODE` when needed.

To check registration without creating a publisher:

``` bash
bundle exec bake gem:github:setup:plan publisher=true
```

This adds `trusted_publisher_status` to the plan, including `configured` and the matching registration. The default plan only reports expected RubyGems values and does not authenticate to RubyGems. Authentication, ownership, and API failures stop the task rather than being reported as a missing registration.

For a gem that has never been published, configure a pending publisher manually. Account ownership, MFA enrollment, and the GitHub environment remain manual setup steps. See [RubyGems Trusted Publishing](https://guides.rubygems.org/trusted-publishing/) for account setup. Trusted Publishing supplies the publishing credential for each release, so a long-lived RubyGems API key is unnecessary.

Publishing builds gems without RubyGems certificate signatures. Sigstore and GitHub provenance attestations bind the package to its source and release workflow; no separate certificate or private signing key is required.

Ensure another maintainer can administer the repository and recover its RubyGems account.

## Authorize publishing

PR reviews approve the source changes. To require a release manager to authorize publication after merge, configure required reviewers on the `rubygems` environment. The publishing job waits for this separate approval before running.

Pass `reviewers=your-org/managers` to `gem:github:setup`, or add the reviewers to an existing `config/release.yaml`:

``` yaml
reviewers:
  - your-org/managers
```

Replace `your-org/managers` with your organization and team slug, for example `socketry/managers`. Individual user logins are also supported. Reviewers need at least read access to the repository. Setup resolves their GitHub IDs without changing repository access or team membership.

Reviewer teams must have **Visible** visibility in GitHub team settings. Plan and apply reject **Secret** teams before changing any settings, because GitHub can silently discard them from the environment reviewer list. Setup does not change team visibility.

GitHub accepts one to six users or teams, and **one approval from any listed reviewer or team member is sufficient**. It does not support a minimum environment approval count. The default two PR approvals are independent of this publishing approval.

Create the environment and restrict its deployment branch as described above before running plan or apply with reviewers configured. The plan previews the current and desired environment settings. Apply replaces its reviewer list while preserving its wait timer, self-review prevention, administrator bypass setting, and deployment branch restrictions. Custom deployment protection rules are managed separately and are not modified. Reapplying an identical reviewer list leaves the environment unchanged.

After updating the environment, apply reads its settings back and fails if the reviewer identities or preserved protections differ from the requested configuration. Reviewer order does not matter. Earlier updates may already have completed; inspect the environment in GitHub and rerun `gem:github:setup:plan` before retrying apply.

Omitting `reviewers` leaves environment settings unmanaged, including any existing reviewer requirement. An empty list is rejected. To remove an existing requirement, change the environment settings explicitly in GitHub.

The RubyGems Trusted Publisher must explicitly require the `rubygems` environment; leaving that field blank would allow this trusted publisher to authenticate jobs without the environment approval. Keep administrator bypass enabled if administrators should be able to explicitly authorize publication without a reviewer. Environment approvals are available for public repositories on GitHub Free.

## Enable the policy

Merge the setup PR and confirm every selected CI job, including **Release validation**, runs. Review the plan again, then apply its rules using an administrator's `gh` login:

``` bash
bundle exec bake gem:github:setup:plan
bundle exec bake gem:github:setup:apply
```

Apply updates the four managed rulesets and, when configured, the existing environment's reviewer list. It preserves unrelated rulesets. Other repository and organization protections still apply. Keep check names in `config/release.yaml` synchronized with the workflows, and apply updated rules after renamed jobs are available.

The generated rules allow merge, squash, and rebase methods; repository settings determine which are available. For linear history, enable squash and/or rebase merging and disable merge commits in repository settings. Release validation requires exactly one commit when the version changes; ordinary PRs have no commit limit. Keep merge queues disabled for this process.

## Prepare the first release PR

From an up-to-date default branch:

``` bash
bundle exec bake gem:github:release:patch
```

The task prepares, validates, pushes, and opens the release PR. Review its version and release notes, wait for CI, and merge under the repository's approval policy. If environment reviewers are configured, a release manager then approves the publishing job in GitHub Actions. The publish workflow builds the merged release, verifies and preserves the artifact, publishes to RubyGems, and finalizes the version tag and GitHub release.

See [Preparing Releases](../preparing-releases/index) for remote requests and stale-content refresh, [Verifying Releases](../verifying-releases/index) for artifact checks, and [Recovering Releases](../recovering-releases/index) when a workflow stops partway through.

## Update generated files

After upgrading the gem, start from a clean working tree and regenerate using your existing configuration:

``` bash
bundle exec bake gem:github:setup:update
git diff
```

This updates managed files in the working tree and returns their changed paths. Review the diff and selectively retain repository customizations before committing. The task does not stage, commit, or change remote settings. Repeated updates produce no further changes unless customizations differ from the templates. Apply changed rulesets after the corresponding workflows are running.

Updating removes the obsolete `signing` configuration and `GEM_SIGNING_KEY` workflow reference. The publisher ignores legacy certificate-signing settings and always builds unsigned packages. Remove `cert_chain`, `signing_key`, and unused public certificates from your gem project when migrating. Attestation verification and RubyGems Trusted Publishing remain required.

To enable rebase merging on an existing installation, regenerate and merge `release-validate.yaml` so it runs `gem:github:release:validate`, which requires single-commit release PRs. Then review `gem:github:setup:plan` and run `gem:github:setup:apply` to allow rebase merging in the managed rules. Enable rebase merging in repository settings as well. Upgrading the gem alone does not update workflows or live rules.

Regenerate existing workflows to adopt publishing on `push` instead of `pull_request_target`. The workflow filename and `rubygems` environment remain the same, so the RubyGems Trusted Publisher configuration does not change. No exception to GitHub's `pull_request_target` execution policy is needed. The resolve task continues to accept PR numbers from older workflows while you migrate.

The release workflows follow `bake modernize` action versions and use moving major tags where available. The RubyGems credentials action uses its [documented `@main` reference](https://github.com/rubygems/configure-rubygems-credentials#trusted-publisher-recommended). Repositories that require fixed revisions can customize these references.

## Current scope

The process has published `bake-gem-github` through GitHub Actions. Each adopting repository still needs its own reviewed setup and successful release. Public single-gem repositories, ordinary stable versions, single-commit release PRs using squash/rebase/merge, GitHub-hosted Linux runners, and RubyGems.org are the supported starting point.

Platform gems which need several builds or different dependencies, reusable publisher workflows, merge queues, automated RubyGems ownership/MFA setup, cross-run artifact recovery, and organization-wide migration are outside the current setup tasks.

Edit source guides under `guides/` and regenerate the distributed guidance with `bundle exec bake utopia:project:agent:context:update`. Consumers install it through `agent-context`.
