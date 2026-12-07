type: Changed

**Atomic numbered downloads in Downloads**: direct file-browser downloads now claim free numbered names (`name (2).ext`, `name (3).ext`, ...) atomically at commit time via Trame's `fsx.create_unique`, preventing concurrent downloads of the same filename from overwriting each other.
