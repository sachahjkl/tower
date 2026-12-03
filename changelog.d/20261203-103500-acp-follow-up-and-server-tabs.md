type: Fixed

**ACP follow-up messages and server tabs**: follow-up prompts to ACP agents (such as `agy acp` over SSH) now send while an earlier prompt stays open on background tasks instead of failing with a 409 error, reconnecting no longer duplicates replayed history, and server tabs keep their full names and scroll horizontally with `<` and `>` instead of compressing and truncating.
