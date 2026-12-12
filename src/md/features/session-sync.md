# Changes from another client

The session owns the model, variant and agent. A local pick covers the previous value until the server
reports a selection for that field. An echo of an earlier pick must not hide a later pick still in flight.
An agent event says nothing about the model. A model event replaces the variant too, including the default.
The history describes past steps. It cannot undo a selection, even if a page arrives after the event.
Opening a session reads its current choices. Only a local pick changes the defaults for new sessions.

The revert boundary belongs to transcript order. A queued or steered prompt keeps its admission ID at
delivery. Automation IDs have their own prefix. Neither ID order nor creation time gives the cut.
Tower keeps pending prompts in the inbox, separate from the transcript. On commit, remove the boundary
and its suffix, then reconcile the inbox. If the boundary precedes the loaded window, discard the window
and read the newest page. A staged change is reversible: keep the transcript until commit.
