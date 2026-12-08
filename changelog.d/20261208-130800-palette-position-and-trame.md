type: Fixed

**Command palette and modal dialog vertical positioning.** Updated Trame to `0f08893c` and typed `AUTOMATIONS_TOP` and `SERVER_DIALOG_TOP` as `f32` so the command palette and top-anchored dialogs open at their intended vertical offset instead of clamping to the top edge over the title bar. Also picks up Trame's Windows instant-startup fix (`probe_v1.cache`) and 180 Hz rendering optimizations.
