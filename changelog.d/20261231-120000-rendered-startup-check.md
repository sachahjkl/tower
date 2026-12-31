type: Fixed

**Startup checks count rendered frames**: `--frames` reports the first GPU frame only after submission and fails if Tower cannot render the requested count.
Tower rejects invalid counts before opening a window. On macOS, the check renders offscreen.
