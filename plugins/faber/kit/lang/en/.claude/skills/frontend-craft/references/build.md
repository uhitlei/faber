# Construction

Used by: `frontend-developer` (and `product-designer`, the last section only). Input: `design.md` and `02-DESIGN-SYSTEM.md`.

## Before writing

- Find the component, the token and the most similar screen in the repo. Reuse.
- A missing token goes into the token source, named by role (`surface-raised`),
  never loose in the component.
- Start from the real content and from the phone.

## The finish floor

**Typography**
- Body from 16 px; nothing below 12 px. Text lines between 65 and 75 characters.
- Line height near 1.5 in body and 1.1 in large headings. `text-wrap: balance` on headings.
- Hierarchy by size **and** weight, with visible steps. Tabular figures in tables and amounts.
- Fonts hosted in the project, with `font-display: swap` and a fallback of similar metrics.

**Space**
- One scale only. Keep a group together and different things apart; more space
  above a heading than below it.
- Group by space and alignment before adding a border, and by border before adding a card.
- Radius and shadow follow the hierarchy: an inner element has a smaller radius than the outer one.

**Colour**
- Tokens only. Contrast 4.5:1 for text and 3:1 for large text, icons and field borders.
- Secondary text on a coloured background takes the background's hue; do not use grey.
- State never depends on colour alone: add an icon or text.
- The dark theme is redesigned (a lighter surface rises), not inverted.

**Components**
- Every interactive element has: default, hover, visible focus, pressed, disabled, loading, error.
- A 44×44 px touch target, with 8 px between neighbours.
- A field with a visible label, the error next to the field saying how to fix it,
  and what the person typed preserved.
- Loading as a skeleton of the final shape. An empty state that teaches the next step.
- Icons from a single set, in the same stroke. An icon-only button has an accessible name.
- Use the native: `<dialog>`, `popover`, `<details>`, `<input type="date">`. A modal is
  the last option.

**Motion**
- 150 to 250 ms, easing out, animating the right property; never `all`.
- It shows what changed. At most one staged moment per page, only in Persuade and Experience.
- `prefers-reduced-motion` goes straight to the result.

**Interface copy**
- The button says what happens ("Save changes") and keeps its name through to the final notice.
- Speak the user's language, not the system's. An error says what happened and the way out.
- Never invent a number, customer, testimonial or feature; use a sample marked as a sample.

**Performance**
- Images with declared dimensions, a modern format and lazy loading outside the first viewport.
- Nothing pushes the layout after loading.

## Look before delivering

Start the application and capture the screen on phone and desktop:

```bash
mkdir -p faber/tasks/TASK-XXX/screens
faber/scripts/evidence.sh TASK-XXX screens -- bash -c 'for w in 390,844 1440,900; do npx playwright screenshot --full-page --viewport-size=$w "<url>" "faber/tasks/TASK-XXX/screens/<screen>-${w%,*}.png" || exit 1; done'
```

A screen with a fixed bar: also capture without `--full-page`, which draws it mid-image.

Open each image with Read and compare it with `design.md`. Fix the worst defect,
capture again, and stop when there is no defect left that you would point out in
someone else's work. Test with nothing, with twice the items and with long text. Also look at one state that is not the happy one and, if there is one, the dark theme (`--color-scheme dark`).
A project without Playwright: use its own capture tool; with none, record "not
executed" in the handoff. Never describe a screen you have not seen, and do not
install a dependency just for this.
