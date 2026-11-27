// What Tower is to the toolkit's update package (gt:update, docs/updates.md): its name in the manifests and the release's
// file names, what its signatures cover, and the public half of its update key (towertool update keygen; the private half is in
// secrets/production.yaml and the release workflow's secret UPDATE_SIGNING_KEY). The program checks with it (updates.odin), the
// release tool signs with it and names the release's files after it (towertool release, package, site).
package tower_update

import update "gt:update"

UPDATE_NAME :: "tower"

// (the key is the publisher's, not the name's: Opencode Native's, which EARLIER_PRODUCT signs with too)
UPDATE_KEY :: "5ViMkRP9j2Kg8brqGfooJlpsLPAZZu3uvtIkYH-WYCs"

PRODUCT :: update.Product{
	name         = UPDATE_NAME,
	sign_context = UPDATE_NAME + "-update-v1\n",
	public_key   = UPDATE_KEY,
}

// The product of Tower's earlier name, as every copy of Opencode Native checks it: the earlier feed of each release
// (toolbox.update_earlier) names Tower under it, so an install of any age updates to Tower and Tower adopts it
// (src/md/features/rename-to-tower.md). Its own context: a signature of one product is never valid for the other.
EARLIER_PRODUCT :: update.Product{
	name         = "opencode-native",
	sign_context = "opencode-native-update-v1\n",
	public_key   = UPDATE_KEY,
}

// The last version released as Opencode Native: Tower's versions continue above it, or no earlier updater would take
// them (update_earlier refuses a version that is not above it).
EARLIER_LAST_VERSION :: "0.88.1"

// Where the copies of Opencode Native read their updates: the repository of that name, made again after the rename to
// hold the earlier feed. Its manifests have the same names as Tower's (update-<platform>-<channel>.json), so the two
// feeds cannot share one release.
EARLIER_REPOSITORY :: "sachahjkl/opencode_native"
