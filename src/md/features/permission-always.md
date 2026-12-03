# Allow always: only when the server can keep it

A permission request offers three answers: once, always, reject. "Always" asks the server to save a rule, so that the same
request is allowed next time without a question.

## The decision

- The request's `save` list holds what an "Always" saves. Tower offers "Always" only when that list is not empty. This is
  the rule of opencode's own clients (desktop, TUI, push notifications: `save?.length`).
- opencode 2.4.4 adds the managed policy action `experimental.permission.save`. When it denies the save of a request, the
  server sends the request without `save`. Before 2.4.4 a request with no pattern to save also had no `save`.
- `Permission.savable` keeps this fact. Every place that answers a permission reads it: the composer's card, the card in
  What you missed (the same card), and `reply_permission`, which refuses an "always" that cannot be saved.
- An ACP agent's request is savable when the agent offers an `allow_always` option. The translation writes a `save` list for
  it, so the rest of Tower reads one wire.

## Refused

- Show "Always" disabled with a tooltip. The desktop hides it; a control that can never act is noise.
- Send "once" in place of an "always" that cannot be saved. A silent change of the person's answer hides the policy.
