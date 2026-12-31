# Tower release publication

The signed Linux test result and the signed annotated tag have different jobs. The result authorizes the tested commit.
The tag binds that commit to a version. Require GitHub to verify the tag signature, and compare the tag target with the
push payload and the checked-out commit. The version must match `APP_VERSION`. A manual branch run packages without
signing or publishing. A manual run on a tag cannot publish.

Before tagging or publishing a stable release, require the exact commit at the tip of `release/<version>`.
Require a successful manual CI run, a successful Darwin push, and a successful manual Darwin run for that branch
and commit. Read the replay step result from the latest attempt of the manual run. A skipped step is not a replay.
Only the push supplies the disk image. The Darwin job checks the executable and bundle versions against the source.

The publication job checks the same tag object that authorized packaging. The tag must point to the last commit
that changed the changelog and must contain the current master commit. Compare against all published Tower versions:
even a newer beta prevents an older release from moving the rolling feed back. A draft counts as an existing release
for its own tag. Require a complete release listing, since a lookup by tag can hide drafts.
A network or parsing error never authorizes publication.

Queue tag workflows together because they share the rolling feed. Create the versioned Tower release with all files
in one operation. An existing version is never replaced, even on a
rerun. The rolling `channel-beta` release still replaces its Linux and Windows files. It receives no Mac files.
If the rolling upload fails after the versioned release exists, stop. A rerun cannot replace the versioned release.

Pages checks the versioned assets before deployment. Ship checks the deployment step for the exact commit.
A green workflow with a skipped deployment does not finish ship.

The historical Opencode Native repository is frozen. Keep its published downloads and Tower's adoption of older
installs. The current pipeline packages and publishes only Tower.
