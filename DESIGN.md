# DESIGN: the Handshake console

The console follows **Vault daylight glass**, the house design system of every
Vault lab (canonical implementation: `../arcanium`, contract
`docs/frontend/config/DESIGN.md` there). This file states what the Handshake
adds and where it departs. When this file and the code disagree, the code
wins and this file is fixed.

## The world

- Frosted glass panes on a pale, window-lit ground; black ink; one dark ink
  hero per page (`.vg-hero`). The token layer is `ui/app/assets/css/main.css`,
  copied unchanged from the `vault-ui-design` skill.
- Hanken Grotesk Variable for UI, JetBrains Mono Variable for paths, users,
  leases and Vault's own words (Engineer view). Both self-hosted
  (`@fontsource-variable`). Tabular numerals for times and counts.
- Shell: the skill's frosted rail and floating topbar (`ui/app/layouts/default.vue`).

## Colour carries meaning

The mockup (input 06) gave each colour one job. The console keeps the jobs
and takes every colour from a glass token (`ui/app/assets/css/handshake.css`):

| Meaning | Token | Used for |
| --- | --- | --- |
| A human decision | `--hs-human` = `--vg-governance` (gold) | asking, signing in, approving; approver seats that said yes |
| A machine action | `--hs-machine` = `--vg-action-primary` (blue) | Vault holding or issuing, PostgreSQL sessions, the lease bar, lit tables |
| A refusal | `--hs-refusal` = `--vg-critical` (red) | every refused handshake, wherever it happens |
| Done | `--hs-done` = `--vg-healthy` (green) | a credential given back, a user gone, a matched receipt link |

Each is text on its own 10 to 12% tint of the same hue, which the token layer
keeps at WCAG AA (main.css lists the ratios; axe checks every page at
1440x900 and 390x844 with zero violations, `make test-ui`).

## The main screen

1. **Hero** (the page's one ink pane): the claim, the tier switch (also ←/→)
   and the Engineer/Executive wording toggle. Both persist across reloads and
   the round trip through Keycloak.
2. **The swimlane**: lanes Person, Keycloak, Vault, Approvers, PostgreSQL in
   their own column; one chip per real event in log order, in a strip that
   scrolls sideways and follows the newest event unless the viewer scrolled
   back; a side that hides events fades out. Its header holds **Ask as Sam**
   (ink, the page's primary action; `make tier<n>` in Engineer view), which
   starts the selected tier on the Mac through the runner; below it, one
   line says what the runner is doing (blue while it runs, green when done,
   red when it failed). Signed in as anyone but the requester, the button is
   off and says why. Without a runner it is not drawn. Each chip names its source and
   shows at most three lines (paths wrap after a slash); the full text is in
   its title and accessible name. "Replay at human speed" re-reveals the
   same events one by one and says that it is a replay.
3. **Quorum, ghost credential, blast radius** side by side (stacked below
   1100px): seats light only from Vault's request lookup; the countdown ring is
   Vault's request TTL, and closes green with a tick once the quorum is
   reached; past its TTL the seats say "too late". The ghost credential has
   a life track (asked, held, issued, given back, or expired) lit from the run file's timestamps, and four slots (user, group,
   sessions, lease) that stay dashed outlines until PostgreSQL has the user:
   "not issued" while held (no user exists until the unwrap). The eight
   tables lit from `has_table_privilege`.
4. **Refused handshakes**: each names the layer that said no; Engineer view
   shows the system's own words, Executive view a plain sentence.
5. **The receipt**, full width, last: the closing moment, with every link
   between the sources and whether it matched. Export JSON or Markdown.

Nothing on the screen is sample data. An empty part says which `make` target
fills it.

## The Stats page

Ported from vault_identity's Stats page: two sections kept apart, "What
happened" (run files, the refusals record, the event stream) and "How Vault
is doing" (`/v1/sys/metrics` per node). Charts are hand-drawn SVG
(`ui/app/components/viz/`, no chart library), drawn with the dataviz
method: thin marks with a 4px rounded data end and 2px gaps, 2px lines with
a ringed end dot, a hairline grid, a legend for two or more series, a
tooltip on hover and on keyboard focus, and a table view on every chart.
Every chart colour is a token in `ui/app/assets/css/charts.css`, validated
with the skill's palette script (the ratios are in that file). Single
series wear the console's meanings: approvals and quorum time gold,
credential lifetime blue, refusals red. Times are 24-hour, local.

## Departures from the skill

- **Phones keep their navigation.** The skill's shell hides the rail at 900px
  and below with nothing in its place; this console turns the rail into a
  strip of icons (labels kept for screen readers).
- **No `.ring` class.** Tailwind v4 has a `ring` utility; the countdown is
  `.countdown`.

## Motion

The life track's current stop breathes while a run is in flight. Lease bar
and countdown ring move with the clock (transform and
stroke-dashoffset, 1 s linear); the swimlane scrolls smoothly to the newest
chip. `prefers-reduced-motion` turns all of it into plain state changes.
