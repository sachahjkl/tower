# Startup and test file access

Adoption runs first on its own worker. A restart or a failed adoption must stop this process before it claims
the instance or opens any stores. The settings worker primes the system theme cache before window creation.
Linux can consult the portal and GTK settings. Windows can read the registry. Both publish an atomic result.

The first window needs the server list, saved views and preferences together. Load them on one startup worker
before a window exists. Keep each store at its final address because its writer retains that address.
If the worker cannot start, stop before the program can overwrite existing settings with defaults.
Decode saved drafts on that worker. Restore the visible composers after the window initializes.
Start Trame's chores and prepare Tower's DevTools server on the same worker. Submit the server once
the main window is ready for frames. The interface does not wait for the environment check or listener.
Tower keeps every prepared server until shutdown, including when submission fails or no window opens.

A test can run on a thread marked by an earlier window. Run disk fixtures outside the frame on a test worker.
Check the counter on the calling thread, including when a test runs alone. An offscreen image read uses the
virtual clipboard only. Keep the pixel comparison and verify that it needs no system clipboard access.

The project icon test drives the application on the caller. Only its input files belong to the fixture worker.
The Linux adoption test has no interface. Its temporary environment, both starts and the cleanup stay on one worker.

The live update review uses a private Sway output and a temporary home. The application reads an isolated
signed feed through its normal updater. Compare the staged file and installed executable with the supplied
builds. Force a refusal in the replacement before it opens a window, then retry with the same signed offer.
Check the conversation, active generation, unsent draft and its selection in each window. If the test opens
an existing PTY, verify that Tower restores its view and that the server reports the same process. Keep
captures and logs outside the temporary home so they outlive cleanup.
