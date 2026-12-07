---
version: alpha
name: Tidepool
description: A tide pool seen from above, drawn live. The interface is one warm off-white ink in two strengths, set in the system sans, sitting in the corners over soft black shades. No accent colour and no surfaces; the pool carries all the colour.
colors:
  primary: "#f4f1ea"
  ink-soft: "#f4f1eacc"
  ink-line: "#f4f1ea6b"
  shade: "#00000059"
  scrim-top: "#0000003d"
  scrim-bottom: "#0000005c"
  scrim-corner: "#00000047"
  pill: "#0000004d"
  pill-hover: "#00000073"
  background: "#3b4a46"
  icon-water: "#2f5a5a"
  icon-pool: "#7fc0b8"
  icon-fish: "#f07a5a"
typography:
  title:
    fontFamily: system-ui
    fontSize: 15px
    fontWeight: 600
    lineHeight: 1.4
    letterSpacing: 0.02em
  body:
    fontFamily: system-ui
    fontSize: 15px
    fontWeight: 400
    lineHeight: 1.4
rounded:
  bar: 1px
  sound: 8px
  pill: 999px
spacing:
  edge-y: 20px
  edge-x: 22px
  sound-edge-x: 14px
  sound-edge-y: 12px
  bar-gap: 3px
  note-gap: 12px
  pill-x: 16px
  hit: 44px
  pill-height: 40px
components:
  title:
    textColor: "{colors.primary}"
    typography: "{typography.title}"
  copy:
    textColor: "{colors.primary}"
    typography: "{typography.body}"
  hint:
    textColor: "{colors.ink-soft}"
    typography: "{typography.body}"
  sound-button:
    backgroundColor: transparent
    textColor: "{colors.primary}"
    rounded: "{rounded.sound}"
    size: 44px
    padding: 12px
  sound-bar:
    backgroundColor: "{colors.primary}"
    rounded: "{rounded.bar}"
    width: 3px
  pill-button:
    backgroundColor: "{colors.pill}"
    textColor: "{colors.primary}"
    typography: "{typography.body}"
    rounded: "{rounded.pill}"
    height: 40px
    padding: 0 16px
  pill-button-hover:
    backgroundColor: "{colors.pill-hover}"
    textColor: "{colors.primary}"
  pill-button-outline:
    backgroundColor: "{colors.ink-line}"
    width: 1px
  focus-ring:
    backgroundColor: "{colors.primary}"
    width: 2px
  text-halo:
    backgroundColor: "{colors.shade}"
  scrim-top:
    backgroundColor: "{colors.scrim-top}"
  scrim-bottom:
    backgroundColor: "{colors.scrim-bottom}"
  scrim-title-corner:
    backgroundColor: "{colors.scrim-corner}"
  app-icon:
    backgroundColor: "{colors.icon-water}"
    rounded: 8px
  app-icon-pool:
    backgroundColor: "{colors.icon-pool}"
  app-icon-fish:
    backgroundColor: "{colors.icon-fish}"
---

# Tidepool design

This file records the look as it was found and kept during the production
pass, so later work stays consistent. It documents the app; it does not
redesign it.

## Overview

**What it is.** A tide pool on the shore, seen from above and drawn live in
WebGPU, alive with more than thirty kinds of animal. Fish dart for cover and
come back to look at a still hand, an octopus hunts by night, fan worms snap
into their tubes, crabs pull into their shells, anemones close when touched,
and the sea surges in through the gully. Scrolling turns the clock and the
tide.

**Mode: experience.** The pool is the product. The interface is a title in the
top-left corner, one line of copy in the bottom-left corner, and four small
bars for sound in the bottom-right. Nothing sits over the water.

**Voice.** Short, plain sentences in the present tense, naming what is
there: "Low tide, 10:00. Scroll to turn the tide." Hints say what will happen,
never what to click: "Hold still in the water and something will come to
look."
Errors say what happened and what to do next: "The graphics card stopped
responding, so the pool went still."

## Colors

There is no accent. The ink is a warm off-white (`primary`, #f4f1ea), close
to the pale rock, so the words belong to the shore rather than to a screen.

- **Ink (#f4f1ea):** the title, the clock and the tide.
- **Soft ink (`ink-soft`, ink at 80%):** hints. It was 72%; it moved one step
  away from the background so hints pass over pale midday rock.
- **Shade and scrims (black):** a band along the top (up to 24%) with a
  radial corner shade behind the title (up to 28%), a band along the bottom
  (up to 36%), and a radial corner shade behind the copy.
  They darken the pool's own colours instead of tinting them, and fade in
  with the pool.
- **Halo:** every line of text carries a tight 2px black edge at 25% plus a
  soft 8px shade, so it holds up over foam and glints.
- **Background (#3b4a46):** the page under the canvas, and the theme colour.
  The pool dissolves in from it once its first frame is drawn.
- **Icon colours** (#2f5a5a water, #7fc0b8 pool, #f07a5a fish): the favicon
  and the apple-touch-icon only.

### Contrast, measured on the rendered page

Measured with the text hidden, against the rendered pool behind each line
(median of the pixels under the glyph box; p10 where it matters), at 1440×900
and at 390×844 on a 2× screen. Midday is the worst case: the rock is palest
and the sun glints off the water.

| Text | Before | After |
| --- | --- | --- |
| Copy, desktop, 12:30 | 2.19:1 | 6.27:1 |
| Hint, desktop, 12:30 | 1.80:1 | 4.71:1 (p10 4.20) |
| Copy / hint, desktop, 10:00 (the default open) | — | 7.39:1 / 5.43:1 |
| Title, mobile, 12:30 | 2.47:1 | 5.45:1 (p10 4.86) |
| Title, mobile, 10:00 | 3.07:1 | 6.46:1 |
| Title, desktop | — | ≥ 13.8:1 |
| Fallback copy, desktop | — | 8.6:1 (p10 6.78) |
| Fallback title, desktop | — | 16.3:1 |
| Fallback copy / title, mobile | — | 12.2:1 / 8.6:1 (p10 7.3) |

On phones the top of the frame is pale rock rather than sea, which is why the
title has its own corner shade. The copy measures higher on mobile than on
desktop.

## Typography

The system sans (`ui-sans-serif, system-ui, -apple-system, "Segoe UI",
sans-serif`) at 15px with a 1.4 line height, for everything. The title is
the same size at weight 600 with 0.02em tracking. Nothing is larger, because
nothing should compete with the pool.

## Layout

Text sits in the corners, inset 20px from the top and bottom and 22px from
the sides, or the safe area when that is larger. The copy never runs under
the sound button (`max-width: calc(100% - 120px)`). The sound button is a
44px target, 14px from the right and 12px from the bottom. On the fallback
and the 404 page, the same words sit in the same places, over a still of the
pool.

## Elevation & Depth

None in the interface: no cards, panels or shadows on boxes. The only depth
is the scrims and the text halo, and the real depth is in the pool.

## Shapes

Three radii: 1px on the sound bars, 8px on the sound button's focus ring,
and a full pill on the one text button (Copy link, Reload, Back to the
pool).

## Components

- **Title, copy, hint:** plain text, no background. One hint shows at a time
  and cross-fades (0.45s) to the next; hints retire once used.
- **Sound button:** four thin bars. Off, they stand still at 4, 7, 5 and 9px,
  an equalizer at rest; on hover each lifts 3px; a little after arrival they
  rise 8px twice in a wave to read as sound; while sound plays they move like
  a level meter (4 to 18px). Under reduced motion the meter holds still at
  12px and the invitation doesn't run.
- **Address (fallback only):** when the browser blocks the clipboard, the
  page address appears on its own line in the note, weight 600, selectable
  as one piece, and is announced politely.
- **Pill button:** 40px tall, ink text on 30% black, a 1px `ink-line` border,
  45% black on hover (only where hover exists), a 0.96 press behind
  `prefers-reduced-motion: no-preference`.
- **Focus:** a 2px solid ink outline on every control, shown on
  `:focus-visible` only.

### Motion

| What | Duration |
| --- | --- |
| The pool and scrims dissolve in after the first frame | 1.6s ease (0.6s under reduced motion) |
| Copy and sound button fade in | 1.2s ease, after 0.4s |
| "Filling the pool." on a slow start | 0.6s in after 0.8s, 0.3s out |
| Hint swap | 0.45s |
| Sound bars, hover | 0.3s |
| Sound invitation | 1.3s, twice, staggered 0.12s |
| Level meter | 1.1s, alternating, while sound plays |
| Fallback still fades in | 1.2s |

## Do's and Don'ts

- Do keep the interface in the corners and off the water.
- Do keep one ink in two strengths; add shade behind words rather than a
  new colour.
- Do measure contrast on the rendered pool at midday, desktop and mobile,
  whenever the scrims, the ink or the light change.
- Don't add panels, cards or an accent colour.
- Don't change the copy's voice: short, plain, present tense.

## Lint notes

Kept on purpose, with the reason:

- **The sound bars animate `height`** (sloplint 10a). The bars are the app's
  sound icon; `scaleY` would squash their 1px rounded ends and their shadow.
  Layout is confined to a fixed 44px button, so the cost is negligible.
- **`gap: 3px` between the bars** (24b): part of the icon's drawing.
- **Untinted black scrims and shade** (22): they darken the pool's own
  colours; a tinted shade would recolour the water.
- **`overflow: hidden` before `overflow: clip`** on `html, body`, so browsers
  without `clip` (the ones most likely to see the fallback) still don't scroll.
- **index.html 26a and 34** are reported because the linter reads the HTML
  without its stylesheet; `src/style.css` has both the focus ring and
  `overflow: clip`.
