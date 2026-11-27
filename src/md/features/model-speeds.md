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
- A session on a tier shows its base model's name and variants (`model_speed_of`); the speed's own tool, beside the
  variant in the composer's bar, says the speed (at the standard speed a glyph that folds first: bars.md). Each fact once: the model's button does not repeat it.
- The menu's order is the desktop's: the slower speeds, the standard one, the faster ones.
- The button is there whenever the model has speeds, the standard one included: the desktop hides it at the standard
  speed and leaves `/speed` to find the others; Tower has no such command, and a hidden choice is not found.
- The speed is remembered with the model: the model chosen last (a tier's) is what a new session starts with.

## Refused

- **A speed per model kept on the client** (the desktop's memory per model). The session's model already says it.
