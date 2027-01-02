# Local ACP service ownership

The window starts a private service on its connection worker. The service owns the ACP peer and its
process tree. A window that loses its connection can reconnect to the same service while its writer
lease remains valid. An expired or explicitly closed lease cannot be renewed, even by an event stream
whose last write was in progress when the lease ended.

The service root is private to the current user. Its sweep lock serializes instance creation,
admission and removal. The launcher holds the instance's launch lock until it receives readiness
or abandons the launch. The child takes the service lock under the sweep lock, consumes the boot
record once, then holds the service lock until its peer and listener are gone. The per-entry lock
prevents concurrent services for the same saved agent. Neither the child nor a caller with a
process handle can remove the directory while either instance lock is held.

Cleanup checks the directory's identity under the sweep lock. A launcher reaps only the directory
it created. A transferred owner knows the random instance name. A sweeper considers only private
directories with valid instance names and leaves live leases alone. The service never removes its
own directory. A failed cleanup leaves an instance for a later sweep.

On macOS 13 and later, Trame starts the agent in its own process group with separate ACP streams.
Independent spawn closes unrelated descriptors, including listeners and instance locks.
The RPC transport stops its workers even if a descendant inherits a pipe. macOS has no Linux parent-death signal.
On a missed startup or close deadline, release the child handle and leave any live service its lease.
Killing the service at that point can orphan its agent. A service killed externally cannot guarantee cleanup
of an agent that ignores EOF. A descendant that leaves the agent's group is outside the service's control.

The authenticated listener binds only to IPv4 loopback. On Apple Silicon it uses Formula's Darwin
fiber reactor and ARM64 context switch, with the same request and event lifetimes as on other targets.
Each listener generates its own Ed25519 key. The service keeps the TLS configuration and key in place
until the listener stops, then wipes the key. Each handshake uses fresh system entropy.
Both control requests and event streams require the published certificate and the `tower-acp` name
before they send a credential. Trusting the certificate does not replace checking the name.

The Darwin service starts directly from the current executable in a new session. Its private
argument names only an instance inside the current profile. The launcher checks the executable's
owner, mode and file identity. The boot record binds the launch to that executable identity and
version. An external bundle replacement during launch can refuse the launch; retry uses the current
copy after starting it. Once the service starts, it needs no further files from the app bundle.
Tower does not copy or replace the executable, use Launch Services to start a service, or hand a
service to a live executable update on Darwin. The system enforces Apple Silicon code signing.

On Darwin, group and other mode bits must grant no access to the private state. Reject an extended
ACL on the service root or instance before writing credentials there. Read the one-use boot record
only from a regular file owned by the current user, with one link and no extended ACL.

The private entrypoint accepts exactly one direct argument and requires the new process to lead its
own session. Finder and AppKit launches use the normal window path, including the usual Launch Services
argument prefix. A reconnect uses the current endpoint and lease. A second launch of the same saved
agent in the same profile cannot create a competing service or obtain the first client's credentials.

The test runner can reuse a thread after a UI test marks it as the interface thread. The service fixtures
keep that mark and use a joined test worker for the whole fixture, including stream, process and directory
cleanup. The worker borrows only the test state. No temporary fixture data survives the join.
