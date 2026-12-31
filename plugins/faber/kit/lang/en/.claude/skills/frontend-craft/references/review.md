# Reviewing the rendered screen

Used by: `product-designer`, Mode 2. Judge the **image**, not the code or the
intention. With no screenshot there is no approval: ask the CTO for it.

## 1. Four looks

1. **Thumbnail** (the image at a quarter of its size): is the first thing you
   notice the most important one? Do the groups separate?
2. **Full size, 390 and 1440 px:** alignment, clipping, leftovers, overflowing text, touch.
3. **Varied data:** repeat with nothing, with twice the items, with long text and at an
   in-between width. Content over the neighbouring cell only shows up this way.
4. **Name covered:** can you tell which product it is? Does it match `design.md` and §9?

## 2. Score

One score for the set of screens, pulled down by the worst. From 0 to 4 on each axis (0 absent, 2 acceptable with flaws, 3 good, 4 excellent),
with the evidence behind it (the screenshot file and the region):

| Axis | Question |
|---|---|
| Direction | Does it follow the approved direction, and does the signature show? |
| Hierarchy | Do the main action and information win at a glance? |
| Typography | Are scale, measure and weights intentional? |
| Space and alignment | Is the rhythm consistent and are the groups clear? |
| Colour and contrast | A palette with defined roles and AA contrast? |
| States | Do loading, empty, error, focus and disabled exist, and do they help? |
| Phone | Was it recomposed, with 44 px targets and no sideways scrolling? |
| Copy | Specific, clear and with no invented data? |

**Reject** (`rejected`): any axis below 2, a total below 24 out of 32, or a
blocker. Blockers: a `P0` finding, `slop-found` in the script, contrast below AA in the main
task, a task that cannot be done by keyboard or on a phone, invented data.

## 3. Mental load

Count the failures: a single focus, groups of up to 4 items (except a fixed list from the domain), one decision at a
time, nothing to memorise from another screen, detail only on demand. Three or more become a finding.

## 4. The finding

Each one with: the screenshot and region, what the person suffers, the concrete
fix (token, measure, component) and the priority: `P0` prevents the task, `P1` is
fixed before G5 (or before showing it to the Owner, for a prototype), `P2` improves, `P3` taste. "Make it more modern" is not a
finding. Start with the worst, and also say what must not change.
