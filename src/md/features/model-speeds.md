# Model speeds

opencode 2.4.1, behind the server's `experimental.model_speeds` flag (off in its releases): a model's service tiers
(fast, flex, ultrafast) are offered as speeds of that model instead of separate entries of the picker.

## What the server gives

- Each tier is a model of its own in `GET /api/model` ("gpt-5.5-fast"), with `experimental.speed`: `base` (the
  same provider's model at the standard speed), `id` (the speed's name), `faster`. Without the flag no model has it.
- A session stores nothing new: its model is the tier's model. Choosing a speed is choosing that model
  (`POST /api/session/:id/model`).

## The decision

- A tier is kept apart (`App.speeds`), not in `App.models`: every picker lists the model once, as the desktop does.
- The model button shows the base name (`model_speed_of`). Choose the speed in the same menu as the effort.
  Only offer tiers for the selected provider and base model. Changing effort alone must preserve the active tier.
- The menu's order is the desktop's: the slower speeds, the standard one, the faster ones.
- Show the speed control even at standard speed if the model has other tiers. Tower has no `/speed` command.
- The speed is remembered with the model: the model chosen last (a tier's) is what a new session starts with.

## Refused

- **A speed per model kept on the client** (the desktop's memory per model). The session's model already says it.
