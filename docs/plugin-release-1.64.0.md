# Redde plugin 1.64.0 — GitHub release

Title: **Redde plugin 1.64.0**. Tag: `redde-push-1.64.0`, on 1394ad5, the commit that carries
`version: 1.64.0` in `companion/hermes-plugin/redde-push/plugin.yaml`. Published 2026-12-10. The
release page before it is `redde-push-1.63.0`. The full list is in that folder's `CHANGELOG.md`.
Everything below the line is the release's text.

---

Workstreams on Hermes 1.0: a chat over the Dashboard can hand work off to one again.

Update it from Redde's Settings › Redde Plugin, or on your Hermes with
`hermes plugins install goosehouse-llc/redde/companion/hermes-plugin/redde-push --enable --force`.
If you have several profiles, update each one's copy, then restart the gateway (and `hermes serve`
on Hermes before 1.0).

## What's new

- **Workstreams from a Dashboard chat (1.64).** Hermes 1.0's Dashboard chats belong to its gateway,
  which also runs the Hermes API's runs, so the plugin now starts a workstream there as an API run,
  as it already did for a chat over the API. Its approvals are answered from Redde's Work sheet.

## Good to know

- It needs the Hermes API on, with a key for each profile that hands work off:
  `API_SERVER_ENABLED=true` and an `API_SERVER_KEY` of 16 characters or more in the main
  profile's `.env`, and a key of its own in each bot's. Without one the agent says what's missing.
  Plugin 1.65 lets Redde set this up for you.
- When a workstream ends, the chat that started it hears how it went with your next message there:
  Hermes 1.0 lets no one else start a turn in a Dashboard chat.
- Opening a workstream's chat over the Dashboard comes in the Redde update after 2.8. Redde 2.8 and
  older open it over the Hermes API, when Redde has the API set up.
- Every change is in the [changelog](https://github.com/goosehouse-llc/redde/blob/main/companion/hermes-plugin/redde-push/CHANGELOG.md).
