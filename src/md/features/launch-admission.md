# macOS launch admission

The canonical profile has one writer. Debug and release share its claim. Runs with connection overrides
and hidden checks take the claim without publishing a listener. The shutdown worker owns the
release of this claim. AppKit never closes the lock, and the listener worker never receives it.
Escape literal backslashes before the toolkit derives its key. It otherwise treats them as directory separators.

One connection carries one launch. The listener acknowledges a launch only after it owns a validated
copy and has put it in the bounded queue. Refuse control messages, tokens and non-display arguments.
The macOS command line does not offer `--status` or `--quit`. Preserve the launcher's absolute paths
and argument values. A refusal or lost reply does not trigger a retry or a second profile writer.
Only a leading slash is absolute on macOS. A backslash can be part of a file name.

Admission is separate from display. One launch or attachment step runs per frame. A launch accepted
before shutdown can still be discarded. The wake goes to AppKit's application event queue. A launch
worker must never borrow a window that the main thread can close or replace.
Bind the requested session and connection on the interface thread. If the first connection is still being set up,
wait for that connection request. A later server selection must not inherit its files.
Wait for navigation before setting find text. File reads do not need the session list or a visible pane.
Leave each completed attachment in the requested draft, even if the user has left the conversation.

At shutdown, close admission before waiting for storage. Keep the claim while writes finish and until
the listener and launch queue reach their final state. The listener must finish its current handler before
the shutdown worker discards acknowledged launches. A private run has no listener to wait for.
If any publisher is still unaccounted for, process exit releases the claim and Tower does not restart.
