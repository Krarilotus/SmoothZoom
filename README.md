# Smooth Zoom

A UCP3 module for Stronghold Crusader and Stronghold Crusader Extreme: zoom into the map smoothly
with the mouse wheel, from 100 % up to 400 %, towards the mouse. See
[module/locale/description-en.md](module/locale/description-en.md).

## Install

Download the zip from the latest release, then in the UCP3 GUI use **Install extension** (or drag
the zip onto the window), press **F5** and enable **Smooth Zoom**.

## What is in here

| Path | What |
| --- | --- |
| `module/init.lua` | finds the hook sites (AOBs, both exes), patches them, steps the zoom |
| `module/templates.lua` | the assembly: frame hooks, setupViewport wrapper, the in-place upscale |
| `module/options.yml`, `module/locale/` | settings and texts |

## How it works

- `setupViewport` (what `resetupViewport` calls, see OpenSHC `ViewportRenderState`) is wrapped:
  the game's tile/row counts, middle, centre tile and scroll speeds are kept and, while zoomed,
  shrunk to width / zoom x height / zoom. `resetupViewport` keeps the middle; the module then
  moves the camera so the point under the mouse stays put.
- After the map and every other module's map overlays are drawn, the smaller picture is enlarged
  in place on the map surface (bilinear on spread 565/555 colour fields, bottom-up so no source
  row is overwritten before it is read; or nearest pixel). The game's own copy to the screen is
  unchanged.
- Mouse-to-map conversions get the mouse divided by the zoom: the hover marker pixel, the tile
  under the mouse (`updateBuildingPreviewPosition`), the wall cost bubble, the drag box and the
  click box. Screen texts (`renderDisplayElements`) are drawn after the enlarging.
- The wheel is counted in the game's own wheel handler; lua runs only while the zoom changes.
