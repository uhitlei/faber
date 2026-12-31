# Diagrams and charts

Used by: `product-designer`, `frontend-developer` and `doc-writer`.

## Is it needed at all?

If a paragraph or a three-column table says the same, do not draw.

## Diagram

- One type per drawing, chosen by what it has to show: order (sequence), decision
  (flowchart), condition (states), structure (architecture), data (ER), owner
  (swimlanes), time (timeline).
- Up to 9 nodes. Beyond that, make an overview and a detail.
- Each node is one idea; each arrow carries information. If it can go, remove it.
- Emphasis on 1 or 2 elements. The rest is neutral.
- Orthogonal arrows that cross no box; labels on an opaque background, not touching the line.
- No shadow, no glow, no identical boxes throughout. Mono only for ports, commands and URLs.
- Colours and fonts from `02-DESIGN-SYSTEM.md`. In SVG: `role="img"`, `<title>` and `<desc>`.
- Project documentation keeps its `.mmd` source (the `spec-sync` skill); a custom
  SVG is for screens, landing pages and presentations.

## Chart

- Comparing categories: bars. Time: a line. Part of a whole: a stacked bar, and a
  pie only with up to 3 slices. Relationship: a scatter plot.
- A bar axis starts at zero. A direct label on the series beats a legend.
- A colour keeps its meaning across screens, always with a second cue.
- The exact value reachable by keyboard and touch, plus a table or a text summary.
- A chart with no decision behind it is decoration: remove it.
