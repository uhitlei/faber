# Visual direction

Used by: `product-designer`, Mode 1. Output: `design.md` and, for a new surface or
a redesign, `design-preview.html`.

## 1. Is there a direction already?

Read `02-DESIGN-SYSTEM.md` §9 and the neighbouring screens in the code.

- **There is:** follow it. Your job is to apply, not reinvent; go to step 5.
- **The Owner asked for a redesign:** the old direction goes. Only what they chose and
  still stands remains (brand, colour, font); the rest goes through steps 2 to 4.
- **There is not** (section missing, with `{{...}}`, or just the raw library): create
  it with steps 2 to 4. A component library at factory defaults is **not** a direction.

## 2. The subject before the style

Answer in one line each, with facts from the spec and the PRD:

- What is it, for whom, and what is the screen's **single** main task?
- Where and how is it used (a sunny counter, a night shift, a phone on the bus)?
  That decides light or dark, density and size, not the category's fashion.
- Which materials, objects, documents and words belong to **this** subject?
- What do three competitors or peers look like? What do they all do the same?
  Without web access, answer from what you know and mark it as unverified.

A missing fact that changes the direction becomes a question to the Owner; never invent it.

## 3. Three directions, one chosen

Sketch three directions that differ **in structure**, not in colour. Discard the
first one that came if it would fit another product in the field. For the chosen one, define:

- **Colour:** 4 to 8 values with a name and a role (background, surface, text,
  secondary text, action, states). Take them from the subject. One colour
  dominates; the accent is rare.
- **Typography:** one family used well or two that are clearly distinct, chosen
  for this project, with scale, weights and licence. Operate: a fixed scale, ratio
  1.125 to 1.2. Persuade: strong size contrast.
- **Layout:** alignment, grid and rhythm in one sentence, and an ASCII sketch for
  phone and desktop.
- **Signature:** **one** memorable gesture tied to the subject. The rest stays quiet.
- **Refusals:** what this direction does not do.

In Operate mode the direction lends only colour, type, density and the signature;
navigation and controls stay the ones people already know.
That protects habit (names, places, gestures), not the mould: a side menu, a row of
cards and a table are choices, and another structure is fine when it serves the task better.

## 4. Proof it is not generic

Cover the product's name. If the screen would fit any competitor, redo the part
that failed and record what changed. Also check the skill's "AI look" list.

## 5. The `design.md`

1. The surface's mode and main task.
2. Direction: a reference to §9, or the new proposal from step 3, with the two discarded
   ones in one line each. `spec-sync` writes §9 and the tokens at closing.
3. Flow and hierarchy: what is seen first, second and third.
4. Components: existing ones to reuse (with the path) and new ones, with the reason.
5. States: loading, empty, error, success, no permission, long text, a huge list.
6. Phone: what is recomposed (not just stacked) at 390 px.
7. The real copy for headings, buttons, empty states and errors.
8. Motion: what animates, why, and the reduced-motion version.

## 6. The `design-preview.html`

The Owner approves better by seeing. A single file, no network and no build, with
the first viewport in real content, the proposed tokens in `:root`, and the button,
the field and one empty or error state. It works at 390 and 1440 px. It is a draft
of the direction: the `frontend-developer` does not copy its code into the product.

A font already in the repo is embedded (`data:`). If it is not there yet, use the closest
fallback and write in `design.md` that the preview does not show the final font.

Capture it as in "Look before delivering" in `build.md`, with the URL
`file://<absolute path>`, and fix the worst defect before showing it to the Owner.
