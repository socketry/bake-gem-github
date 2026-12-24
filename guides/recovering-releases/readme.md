# Recovering Releases

This guide explains how to resume an interrupted publishing workflow using the original gem and its verification evidence.

Use this when a workflow fails during preservation, upload, registry propagation, or tag/release finalization. For failures while creating the PR, see [Preparing Releases](../preparing-releases/index). Publishing recovery retains the original source and artifact bytes.

## Rerun the original workflow

Use **Re-run all jobs** on the original publishing run, or:

``` bash
bundle exec bake gem:github:release:resume run=RUN_ID
```

Rerunning keeps the original event identity. GitHub may request publishing environment approval again. A retained artifact is downloaded and its source identity/digest checked. A matching registry version resumes tag/release finalization; different bytes or a conflicting tag stop. There is no automatic yank, retag, or rebuild of an already-published version. Registry propagation is retried every ten seconds for up to one minute; a digest or attestation mismatch fails immediately.

## Restore retained artifacts

Before uploading to RubyGems, the publisher stores the verified gems, receipt and attestation bundles together in `release.tar`, uploaded as one draft-release asset before their individual assets. The draft targets the merged commit. It publishes the draft after registry verification and tag creation. Actions artifacts are also retained for 90 days, but can disappear on rerun. Recovery falls back to `release.tar` in the draft or published release, checking its digest and requiring exactly the expected regular files before restoring them. It verifies the original bytes and attestations, then resumes any missing individual asset uploads. Older releases without an archive can still restore their individual assets. Existing assets and backups are compared with the original files and never replaced with conflicting content.

## Finish publishing several platforms

When a release has [additional platforms](../getting-started/index), every package is verified, checked against RubyGems, and preserved before the first upload. The `ruby` gem is uploaded last, because RubyGems installs it on platforms which have no gem of their own. If an upload fails, rerun the workflow: it restores the original bytes of every package, uploads only those which RubyGems doesn't have, and creates the tag and GitHub release once RubyGems serves them all.

Rerunning all jobs also repeats the platform builds. Their output is ignored if the original packages were retained, and recovery continues even if they fail. If nothing was retained and any platform is already published, the workflow stops rather than rebuilding.

## Handle incomplete preservation

A rerun can recover an interrupted individual asset upload once `release.tar` is available, even if the Actions artifact has disappeared. An available Actions artifact can also resume an interrupted archive upload. If neither backup completed, restore the missing original files manually; the publisher stops before uploading to RubyGems. Keep the draft until finalization succeeds. A published version is never rebuilt to fill a missing backup.

## Understand workflow reruns

Only publishing jobs share a concurrency group. They use `queue: max`, allowing up to 100 pending publishing jobs without replacing earlier ones; ordinary pushes only run inspection and do not enter this queue. GitHub cancels additional jobs if that limit is reached. Rerun a canceled publishing workflow after capacity becomes available.

Resume reruns all jobs against the original pushed commit, including integrity checks; it does not repeat or second-guess the native review policy or a permitted administrator bypass. Older publishing runs execute their original code and concurrency policy; updating the default branch does not change an already-triggered workflow.
