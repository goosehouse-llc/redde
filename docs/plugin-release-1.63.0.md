# Redde plugin 1.63.0 — GitHub release

Title: **Redde plugin 1.63.0**. Tag: `redde-push-1.63.0`, on 386407d, the commit that carries
`version: 1.63.0` in `companion/hermes-plugin/redde-push/plugin.yaml`. Published 2026-12-10. The
release page before it is `redde-push-1.31.0`. The full list is in that folder's `CHANGELOG.md`.
Everything below the line is the release's text.

---

The first of three plugin updates for Hermes 1.0: what Redde asks the plugin for outside a chat
works over the Dashboard again.

Update it from Redde's Settings › Redde Plugin, or on your Hermes with
`hermes plugins install goosehouse-llc/redde/companion/hermes-plugin/redde-push --enable --force`.
If you have several profiles, update each one's copy, then restart the gateway (and `hermes serve`
on Hermes before 1.0).

## What's new

- **The plugin's commands outside a chat (1.63).** Follow-Through, Keep in Mind, Ideas, Coming Up,
  what's waiting in the Drawer, Leave-By and pairing work over the Dashboard on Hermes 1.0 again.
  Hermes 1.0 runs a plugin's command only inside a chat, and Redde asks for most of these outside
  one, so each came back "not found". The plugin now also answers them as its own method on the
  Dashboard's socket (`plugin.redde-push.command`).

## Good to know

- Redde's side of this comes in the Redde update after 2.8. Hermes before 1.0 works as it did.
- Every change is in the [changelog](https://github.com/goosehouse-llc/redde/blob/main/companion/hermes-plugin/redde-push/CHANGELOG.md).
