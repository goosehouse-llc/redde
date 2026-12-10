# Redde plugin 1.65.0 — GitHub release

Title: **Redde plugin 1.65.0**. Tag: `redde-push-1.65.0`, on 114fd96, the commit that carries
`version: 1.65.0` in `companion/hermes-plugin/redde-push/plugin.yaml`. Published 2026-12-10. The
release page before it is `redde-push-1.64.0`. The full list is in that folder's `CHANGELOG.md`.
Everything below the line is the release's text.

---

Redde can turn workstreams on for you on Hermes 1.0, from the chat that wanted one.

Update it from Redde's Settings › Redde Plugin, or on your Hermes with
`hermes plugins install goosehouse-llc/redde/companion/hermes-plugin/redde-push --enable --force`.
If you have several profiles, update each one's copy, then restart the gateway (and `hermes serve`
on Hermes before 1.0).

## What's new

- **Turn On Workstreams (1.65).** Where a Dashboard chat's workstream can't run yet, because the
  Hermes API is off or a bot has no key of its own for it, the agent says so and Redde shows
  "Workstreams are off on this Hermes · Turn On" over that chat. Turn On Workstreams switches the
  API on and gives each profile that needs one a key, through the Dashboard's own setting for it.
  Ask again and the work runs.

## Good to know

- No restart: Hermes 1.0 starts the API inside the running gateway, so no reply is cut off. If it
  ever needs one, Redde says so instead of restarting anything.
- A key that's already there is never replaced. New keys are random and stay on the server, for
  the plugin; Redde doesn't keep them and you never need them.
- The API listens only on the server itself (`127.0.0.1`), Hermes's default.
- The Turn On button is in the Redde update after 2.8. Until then, switch the API on yourself as
  the 1.64 notes say.
- Every change is in the [changelog](https://github.com/goosehouse-llc/redde/blob/main/companion/hermes-plugin/redde-push/CHANGELOG.md).
