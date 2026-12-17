# Persistence test fixtures

The pin, swarm template and swarm preference tests use real files in isolated temporary directories.
The tests mark the interface thread even when a filtered run opens no window. This keeps the blocking check active for each test.

Fixture setup, file reads and cleanup run on a test worker. Opening a store reads its file on the caller.
Flushing or closing a store waits for its writer. The worker finishes each fixture operation before the test next uses the store or preference registry.

The pin test checks that a queued pin has not reached disk before close. It checks the exact file bytes after close.
It reloads the pins into a new app and checks that unpinning leaves an empty file.

The template test flushes before it reopens the store. A separate store checks the saved plan and confirms that it excludes the goal.
The preference tests load the saved user file into a fresh registry. They check that the user value for the swarm level survives even when it matches the default.
