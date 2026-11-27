// The program's licence as a product: one declaration that the program (src/licence.odin) and its tool (towertool'
// licence commands) both read.
package tower_product

import licence "gt:licence"

// As the licence Worker and the tool's `licence` commands know it. `public_key` is empty until the maintainer makes the
// pair (`towertool licence keygen`); `dev_public_key` is the toolkit's development pair, public on purpose (a debug build
// accepts its licences, a release never).
LICENCE :: licence.Product{
	name           = "tower",
	title          = "Tower",
	version_tag    = "TWR1",
	sign_context   = "tower-licence-v1\n",
	file_extension = ".towerlicence",
	public_key     = "25vsEYf6Z74G278j8KsQFBNCECwbTb1FvIyBzYbLdgY",
	dev_public_key = "zHs7wxUEefqH37-vN5cKoTnZOCCFBnmcoQGrw6i3UAk",
	editions       = {0 = {id = "supporter", title = "Supporter"}},
}
