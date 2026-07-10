# Golden chronicle tests

Machine-verifiable check that the simulation's history output doesn't change
across refactors. `index.html` guarantees the same seed reproduces the same
history (see CLAUDE.md's determinism invariant); this harness pins that down
for three fixed seeds so an upcoming i18n refactor (chronicle text -> keyed
lookups) can prove it's behavior-preserving in English before translations
are layered on.

## Usage

Requires a running dev server (`node server.js`, default `http://localhost:8544`),
an open `agent-browser` session, and `jq` on PATH.

```
tests/golden/run.sh capture   # (re)generate golden/*.chron.txt
tests/golden/run.sh check     # regenerate and diff against golden/*.chron.txt
```

`capture` dumps each seed twice independently and refuses to write a golden
file for any seed where the two runs disagree, so a bad capture can't
silently poison the baseline. `check` exits non-zero (with a diff) on any
mismatch.

`dump_seed()` calls `agent-browser reload` after `open`: navigating only the
`#s=` hash is a same-document navigation and does *not* re-execute the page's
script, so a stale in-memory build can silently keep answering across seeds
unless a real reload is forced.

Rendering: `W.chron` entries only carry `{key, variant, args}`, not baked
text (see the i18n refactor). `window.ANNALS.chronText(e)` exposes the
closure-scoped English renderer for exactly this kind of external check —
use it instead of reading `e.text`, which no longer exists.

## What's captured

For each of the three fixed seeds (`gold-alpha`, `gold-beta`, `gold-gamma`):
load fresh, pause (`ANNALS.speed(0)`), advance 600 sim-days
(`ANNALS.simDays(600)`), then dump `W.chron` entries with `day` in
`[80, 580]` as `day|cls|text` lines, sorted by day.

The day range is deliberately not `[0, 600]`: right after a fresh forge the
sim runs at `speed=2` for a moment, so wall-clock jitter can shift how many
days have elapsed by the time the page settles into the paused state,
shifting where the "start" of the chronicle falls. RNG consumption is
otherwise keyed to the day number, not wall-clock time, so clipping to a
fixed interior day range absorbs that startup jitter while everything else
stays bit-exact.

## Determinism findings

All three seeds were independently dumped twice and matched exactly with no
excluded classes — no non-deterministic `cls` was found in the `[80, 580]`
range for `gold-alpha`/`gold-beta`/`gold-gamma`. `run.sh` still has an
`EXCLUDE_CLS_JSON` list wired in (currently `[]`) in case a future seed or a
wider day range surfaces a frame-driven (rather than day-driven) chronicle
class.
