# Smooth Zoom

A UCP3 module for Stronghold Crusader and Stronghold Crusader Extreme: zoom the map smoothly with
the mouse wheel, towards the mouse - in up to 400 %, out until the whole map is in view. See
[module/locale/description-en.md](module/locale/description-en.md).

## Install

Needs framework 3.0.8, Custom Hotkeys and Map Render. Download the zip from the latest release,
then in the UCP3 GUI use **Install extension** (or drag the zip onto the window), install Map
Render the same way if it is missing, press **F5** and enable **Smooth Zoom**.

## What is in here

| Path | What |
| --- | --- |
| `module/init.lua` | finds the hook sites (AOBs, both exes), patches them, steps the zoom |
| `module/action_labels.lua` | the zoom actions' names in Custom Hotkeys |
| `module/templates.lua` | the assembly: frame hooks, setupViewport wrapper, the in-place upscale |
| `module/options.yml`, `module/locale/` | settings and texts |

## How it works

- `setupViewport` (what `resetupViewport` calls, see OpenSHC `ViewportRenderState`) is wrapped:
  the game's tile/row counts, middle, centre tile and scroll speeds are kept and, while zoomed,
  shrunk to width / zoom x height / zoom. `resetupViewport` keeps the middle; the module then
  moves the camera so the point under the mouse stays put.
- After the map and every other module's map overlays are drawn, the smaller picture is enlarged
  in place on the map surface (bilinear per 565/555 colour field, eight pixels at a time with
  SSE2, bottom-up so no source row is overwritten before it is read; or nearest pixel). The
  game's own copy to the screen is unchanged.
- Mouse-to-map conversions get the mouse divided by the zoom: the hover marker pixel, the tile
  under the mouse (`updateBuildingPreviewPosition`), the wall cost bubble, the drag box and the
  click box. Screen texts (`renderDisplayElements`) are drawn after the enlarging.
- Zoom in and zoom out are Custom Hotkeys actions (mouse wheel by default, on the map and in the
  map editor). Custom Hotkeys keeps a handled wheel notch from the game, so its "wheel jumps to
  the keeps" does not fire. Without Custom Hotkeys the module stays off. Lua runs only while the
  zoom changes.
- The zoom moves at most one step per frame, also for a mouse that reports several notches per
  click, and a step that crosses 100 % stops there.
- Below 100 % the game's zoomed-out view (Z) is used; past 50 % it draws a bigger area that is
  shrunk in place. That area is limited by the game's screen-to-tile table (no spare entries
  around the 400 x 400 map), and the row loop is stopped before it runs off the table.

## For other modules

- `modules["smooth-zoom"]:gameView()` returns the bindings it resolved: `vp`, `surface`,
  `colormode`, `renderMap(vp)`, `mapsize(vp)` and `mapArea()`. It returns nil while the module is
  off.
- `modules["smooth-zoom"]:withGameView(zoomedOut, fn)` runs `fn` in the game's own view without
  magnification, then restores the zoom, the view and the camera. It returns `fn`'s result and
  raises `fn`'s error again after restoring.
