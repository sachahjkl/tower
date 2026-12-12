# Provider failures and Code Mode

The server decides whether to retry. Show its final error once, on execution failure. A blocked response can still
contain assistant text. Keep it separate from the provider's explanation. A provider quota affects that provider,
not the [free-limit panel](free-limit.md). Claude includes the reset in its message. If only a delay is available,
measure it from the event timestamp so a replay cannot move the reset.

An execute call can fail while its siblings stop. Its header names stopped and failed calls separately.
Read the latest toolCalls snapshot on progress, completion and page load. Never infer the parent status from a child.
