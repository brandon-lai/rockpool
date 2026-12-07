# Tidepool

A tide pool on the shore, seen from above, rendered live in raw WebGPU and
WGSL. More than thirty kinds of animal live in it. Blennies dart for cover
and come back to inspect a still hand, an octopus slips out of its den to
hunt and inks when startled, a pufferfish blows itself up, fan worms snap
into their tubes like dominoes, a cleaner shrimp swims up to pick at a
still finger, and every so often the sea surges in through the gully.
Scroll (or swipe with two fingers) to turn the clock and the tide.

No engine and no assets: every rock, creature and sound is generated in
code. The production bundle is about 115 KB gzipped, most of it shader
source. The interface's palette, type and motion, and the contrast it was
measured at, are in [DESIGN.md](DESIGN.md).

## How it works

Each frame, in order:

1. **Water simulation** (compute, `src/shaders/sim.wgsl`). A 416×384 height
   field over the pool, gully and a strip of sea. Forces: the pointer drags
   a wake, taps and fish add drops, and noise adds wind ripples. The wind
   pushes each cell against its neighbours 15 cm away, so the pushes cancel
   in pairs: it ripples the pool but can never slowly fill or drain it. A wave
   equation, with a little viscosity, runs in several substeps. Cells on the
   seaward edge follow the analytic sea, so swells and surges flow in
   through the gully. Foam and night-time plankton glow drift down the
   surface slope and fade.
2. **Caustics** (`caustics.wgsl`). A grid of sun rays is refracted through the
   surface. Brightness is the ratio of each grid patch's area before and
   after refraction, from screen-space derivatives. It is drawn three
   times, at refractive indices 1.329, 1.333 and 1.338, for a faint
   rainbow fringe.
3. **Sun shadow map.** Rock, creatures and weed.
4. **Scene** (`terrain.wgsl` plus one shader per creature). The rock is a
   displaced grid over a terrain texture that is generated once on the GPU
   (`terraingen.wgsl`). Materials come in intertidal bands: barnacles,
   mussels and green weed low down, black and orange lichen higher up, and
   pink coralline crust, gravel and sand underwater. Everything underwater
   is lit through the water: refracted sun, caustics, and depth absorption
   on the way down.
5. **Water surface** (`water.wgsl`). Each pixel finds the surface along its
   view ray and refracts into the scene behind it. The colour is absorbed
   and hazed by the depth of water crossed. It adds Fresnel reflection of
   the sky (or the rocks, found by ray-marching the height field), sun
   glints, foam, and plankton glow at night.
6. **Post.** Bloom chain, Khronos PBR Neutral tone mapping, vignette, grain.

The creatures are meshes of parameters only, shaped in their vertex shaders:

- **Fish** are a tube bent along a swimming spine.
- **Hermit crabs** are a logarithmic-spiral shell with jointed limbs that
  retract into the aperture.
- **Anemones** are a column and two rings of tentacles that sway with the
  water.
- **Sea stars** are a disc of arms draped over the rock: five-armed stars,
  an eight-armed carpet star, a slender blood star, and an eleven-armed
  star regrowing some of its arms.
- **Octopuses** (a gloomy octopus and a blue-ringed one) are a mantle and
  eight arms that curl, reach and spread, in skin that changes colour.
- **Pufferfish** are a finned body that can blow up into a prickly ball.
- **Fry** are a school of small silver fish, drawn by the fish shader.
- **Shore crabs** are a flat carapace on jointed legs that walk sideways.
- **Prawns** are a glassy, jointed body that snaps under in a tail-flip.
- **Sea urchins** are a shell of spines that never stop moving.
- **Fan worms** are tubes with feathery crowns that snap shut.
- **Sea slugs** are a rippling foot with horns and gills; the sea hare has
  wings.
- **Brittle stars** are a small disc with five snaking arms.
- **Shells** are limpet cones, nerite domes, top shells and periwinkles
  coiled along a logarithmic spiral, and chitons' eight plates.

Their behaviour runs on the CPU. Fish, hermit crabs, anemones and the first
stars are in `src/life.ts`: fish rest, hop, dart to shelter, and inspect;
crabs wander, pause, retract and re-emerge; anemones close when touched.
Each species since is a module in `src/creatures/` with its own shader,
listed in `registry.ts`. They share what the pool knows (`habitat.ts`):
the rock and water, the shelters, and where a hunting octopus is, so
prawns flip and fan worms snap shut as it passes. Fixed residents register
footprints (`footprints.ts`), so later ones settle apart and walkers go
round them rather than through. Every species answers a touch, a fast or a
still hand, a surge and the night in its own way.

Time of day blends keyframes (`src/look.ts`). The tide follows a
12.42-hour cycle: it sets the swell height and how often and how hard the
sea surges in.

Pacing (`src/app.ts`): screens of 120 Hz and up draw every other refresh,
and no more than two frames wait on the GPU, so the water never trails the
pointer. Render resolution steps down when frames wait on the GPU, and
back up only when the measured GPU time says the larger size fits. A slow
frame gives the water more substeps rather than longer ones, because the
wave step tears apart past about 5.8 ms.

## Running

```sh
npm install
npm run dev
```

Needs a browser with WebGPU (recent Chrome, Edge or Safari).

URL parameters: `?hour=18` starts at a given hour, `?seed=3` fixes the
creatures, `?clean` hides the text, `?embed` is for iframes (below), and
`?zoom=3&at=0.5,0.6` moves the camera for close inspection.

`npm run build` type-checks and bundles. In production builds, a small Vite
plugin (`vite.config.ts`) strips comments and indentation from the WGSL;
dev serves the readable shaders, so compile errors point at real lines.

## Embedding

`/?embed` is the pool for an iframe on another page (brandonlai.me/beta).
It hides the text, skips the opening camera move, runs smaller render
targets at about 30 fps with the pixel ratio capped at 1.25, and leaves
the wheel, arrow keys and vertical swipes to the host page; hovering and
touching the water still work. Once the first frame is actually on screen,
it posts `{ rockpool: 'ready' }` to the parent, so the host can cross-fade
from its own still. The host can post `{ rockpool: 'pause' }` and
`{ rockpool: 'resume' }` back, for example when the iframe scrolls out of
view.

## When it can't run

Without WebGPU, the page shows a still of the pool (`public/still.jpg`,
`still-2x.jpg` on high-density screens, or `still-tall.jpg` on tall ones),
says what it needs, and offers to copy the link for another browser (when
the browser blocks the clipboard, the address appears in the note,
selectable, instead). The stills are only fetched then, so the
live pool loads no images; an embed leaves the still to its host. If the
GPU is lost mid-visit, the pool restarts itself up to twice at the same
hour, then shows the still with a Reload button. Without JavaScript, a line
explains that it is drawn live.

`public/og.jpg` is the share card, and `public/404.html` is the not-found
page, which reuses the stills. All four images are frames from the live
build; re-shoot them if the look changes.

## Checks

```sh
npm run dev
node scripts/check.mjs http://localhost:5173
```

Drives headless Chrome with WebGPU and checks: a fast hand scatters the
fish, a still hand draws one in, touching an anemone closes it, tapping
the water splashes, scrolling turns the clock, every species is in the
pool and reacts when touched, a surge reaches the pool, nothing logs an
error, and without WebGPU the still and its note appear.
Run it against `npm run build && npm run preview` (port 4173) to check the
production bundle. `scripts/shoot.mjs` takes screenshots.

## Launch checklist

What only the owner can check:

- [ ] Open it on a real iPhone (Safari) and a real Android phone (Chrome),
      including inside X's in-app browser, where WebGPU may be missing and
      the still should appear.
- [ ] Turn the sound on and listen through speakers and headphones.
- [ ] Paste the URL into a post draft on X to see the card (`og.jpg`).
- [ ] On the embedding page (brandonlai.me/beta), watch the cross-fade from
      its still to the live pool.

## Credits

The techniques are well known in real-time graphics. Caustics by area ratio
follow Evan Wallace's WebGL Water. The overall approach (a simulated surface
driving everything, procedural creatures, time-of-day looks) was inspired by
Luis Bizarro's *Koi*; no code or assets from it are used.
