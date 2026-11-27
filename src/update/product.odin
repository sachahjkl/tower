// What Tower is to the toolkit's update package (gt:update, docs/updates.md): its name in the manifests and the release's
// file names, what its signatures cover, and the public half of its update key (towertool update keygen; the private half is in
// secrets/production.yaml and the release workflow's secret UPDATE_SIGNING_KEY). The program checks with it (updates.odin), the
// release tool signs with it and names the release's files after it (towertool release, package, site).
package tower_update

import update "gt:update"

// The name the updates go by. It stays the earlier identity's for the first release of Tower: a copy of Opencode Native
// (0.88.0 and before) accepts only a manifest of its own product, signed over its own context, that names its own file
// name (<name>-<version>-<platform>), so this one release moves every installed copy over with no download by hand
// (src/md/features/rename-to-tower.md). The next release switches it to "tower" (ROADMAP.md, Now).
UPDATE_NAME :: "opencode-native"

PRODUCT :: update.Product{
	name         = UPDATE_NAME,
	sign_context = UPDATE_NAME + "-update-v1\n",
	public_key   = "5ViMkRP9j2Kg8brqGfooJlpsLPAZZu3uvtIkYH-WYCs",
}
