---
name: frontend-craft
description: The factory's frontend craft — a visual direction of its own for each project, finished construction and a review of the rendered screen, so the interface does not come out generic or AI-looking. Use in the product-designer (direction and review) and the frontend-developer (construction), on every demand with a new screen, a redesign or an "it looks bad". Ships the ui-slop-check.sh detector.
---

# frontend-craft — an interface with an author, not an AI look

A generic screen comes from decisions nobody made. This skill forces them to be
made before the code, and forces you to **look at the result** before delivering.

## Order of authority

1. What the Owner asked for or approved (brief, screens, brand).
2. `@@FABER_SPECS_DIR@@/global/02-DESIGN-SYSTEM.md` (tokens, components, §9 visual direction).
3. The demand's `design.md`.
4. This skill. The brief may ask for something it refuses: the brief wins.

**Refining preserves; redesigning replaces.** A change to an existing screen keeps
its identity, copy and behaviour. A redesign keeps content and function and
replaces the whole look; never land halfway.

## The surface's mode

Choose by **screen**, not by product (the dashboard is Operate; the same
product's landing page is Persuade):

| Mode | The person came to | What rules |
|---|---|---|
| **Persuade** | decide (landing, pricing) | a clear offer in 3 seconds, real proof, one obvious action; boldness is welcome |
| **Operate** | do a task (app, dashboard, admin) | familiarity, the right density, complete states; boldness shows as precision |
| **Read** | understand (docs, article) | line measure, hierarchy, navigation |
| **Experience** | see the work (portfolio, showcase) | the work in front, the frame recedes |

## What to read

| Moment | File |
|---|---|
| Setting the visual direction and `design.md` | `references/direction.md` |
| Building or changing a screen | `references/build.md` |
| Reviewing the rendered screen | `references/review.md` |
| Drawing a diagram or a chart | `references/diagrams.md` |

## The AI look: refuse by default

These are patterns that show up without anyone choosing them. They stay only if
the brief asks for them.

- Purple/indigo gradients; gradient text; neon glow; decorative frosted glass.
- Cream background + serif + terracotta; near-black + one acid accent.
- A tiny letter-spaced ALL-CAPS label above every heading.
- A grid of identical cards (icon + title + sentence) as structure; a card inside a card.
- The giant-number hero with three stats; a centred title over three cards.
- 01 / 02 / 03 where there is no sequence; "→" on every link; "A · B · C" on every meta line.
- A coloured stripe on the side of a rounded box; the same radius and shadow on everything.
- Emoji instead of icons; a mono font as a "technical" costume.
- One word of the heading in italics or another colour.
- The same fade-and-rise entrance on every section.
- Copy that would fit any company; an invented number, customer or testimonial.

What has a fixed form, the script finds:

```bash
faber/scripts/evidence.sh TASK-XXX ui-slop -- faber/scripts/ui-slop-check.sh
```

With no arguments it looks at the interface files changed against
`@@FABER_TRUNK@@`; it accepts paths. Output: `VERDICT` `clean` |
`clean-with-exceptions` | `slop-found` | `not-executed` (exit 0/0/2/3). A
deliberate choice carries `craft-exception: <reason>` on the line or the line
above: it is **listed**, and the review judges the reason. `clean` does not mean
beautiful: the script cannot see layout, hierarchy or rhythm.

## Sources

Rules written for Faber after studying UI UX Pro Max, Taste Skill and Diagram
Design (MIT), Impeccable (Apache-2.0) and Frontend Design (Anthropic). None of
them needs to be installed.
