<h1 align="center">LX 155A</h1>
<p align="center">NAV/COMM for X-Plane 12</p>

<br>

<p align="center"><img src="docs/gallery/hero.jpg" width="80%" alt="The LX 155A in the cockpit in low sun"></p>
<p align="center">The Bendix/King KX 155A, rebuilt for X-Plane 12. Every picture of our radio here is taken in the sim.</p>

<br>
<br>

## Real and ours

<br>

<p align="center"><img src="docs/gallery/real_vs_ours.jpg" width="85%" alt="A real Bendix/King KX 155A on the left, the LX 155A in X-Plane on the right, showing the same frequencies"></p>
<p align="center">A real KX 155A, and ours in X-Plane 12. Same frequencies, matched angle.<br><sub>Photo of the real unit: <a href="https://commons.wikimedia.org/wiki/File:AvionicsStack.JPG">Nenyedi, Wikimedia Commons</a>, <a href="https://creativecommons.org/licenses/by/2.5">CC BY 2.5</a> (cropped).</sub></p>

<br>

<p align="center"><img src="docs/gallery/front.jpg" width="65%" alt="The LX 155A seen straight from the front in the cockpit"></p>
<p align="center">Straight from the front, in cockpit daylight.</p>

<br>
<br>

## Worn in

<br>

<p align="center"><img src="docs/gallery/scratches.jpg" width="65%" alt="Scratches and dust on the display lens in grazing light"></p>
<p align="center">Scratches and dust show up when the sun grazes the lens.</p>

<br>

<table align="center" width="70%">
<tr>
<td width="50%"><img src="docs/gallery/knob.jpg" width="100%" alt="The large COMM knob and its lettering"></td>
<td width="50%"><img src="docs/gallery/keys.jpg" width="100%" alt="The transfer key and the CHAN key"></td>
</tr>
<tr>
<td align="center">Knurling you can count.</td>
<td align="center">Keys that have been pressed for years.</td>
</tr>
</table>

<br>
<br>

## The display

<br>

<p align="center"><img src="docs/gallery/night_brim.jpg" width="60%" alt="Night: the BRIM setup page, value 85"></p>
<p align="center">Night, on the setup page: minimum brightness at 85.</p>

<br>

<p align="center"><img src="docs/gallery/segments.jpg" width="50%" alt="Lit and unlit display segments at dusk"></p>
<p align="center">278 segments, each drawn on its own. The unlit ones are real pieces in the model.</p>

<br>

<p align="center"><img src="docs/gallery/day_dusk_night.jpg" width="80%" alt="The same view by day, at dusk and at night"></p>
<p align="center">It dims itself with the light around it.</p>

<br>
<br>

## In the hand

<br>

<p align="center"><img src="docs/gallery/tune.gif" width="380" alt="Pull the knob, tune, push, swap"></p>
<p align="center">Pull, tune, push, swap.</p>

<br>

<p align="center"><img src="docs/gallery/pages.gif" width="560" alt="The five NAV pages with a moving course needle"></p>
<p align="center">Five NAV pages, with a live course needle.</p>

<br>
<br>

## Why trust it

<br>

- Sized from Bendix/King's installation manual.
- Segment shapes measured from the factory figures.
- Worked the way the Pilot's Guide describes, then tested in the sim.
- Where it differs from the real unit, [the manual](LX155A_Manual.pdf) says so.

<br>
<br>

## Get it

<br>

**[Download](https://github.com/X-Plane/LX-155A/releases)** · **[Read the manual](LX155A_Manual.pdf)**

For aircraft authors:

1. Copy this folder to `<aircraft>/plugins/xlua/scripts/custom_device_KX155A/`. The folder needs that name.
2. In Plane Maker, attach `3D/KX155A_1.obj`, `KX155A_screen_1.obj`, `KX155A_bars_1.obj` and `KX155A_lens.obj` at the same position. The lens must be drawn after the glass and the bars. In the Miscellaneous Objects dialog, set the lighting of `KX155A_lens.obj` to glass, the same as the aircraft's own inside cockpit glass. Make `KX155A_1.obj` clickable.
3. Load the aircraft. `Log.txt` should have a `[KX155A] OK` line and no `[KX155A] BUG` or `INSTALL` line, and with the avionics on the display shows frequencies.

A second unit on COM2 / NAV2 is supported (the `_2` objects); see [the manual](LX155A_Manual.pdf), "A second unit".

Needs X-Plane 12 with the XPLM Panel Graphics API, and the xLua 2.0 runtime in the aircraft. Tested on X-Plane 12.5.0, Windows only.

Released under the X-Plane Add-on License, version 1.0 (see [LICENSE](LICENSE)): you may use, modify and redistribute it, but only in X-Plane or as part of an X-Plane add-on. Bendix/King is a trademark of its owner; this license grants no rights to it. The photo of the real unit (in `docs/gallery/real_vs_ours.jpg`) is not covered by it: it stays under CC BY 2.5, credited above.
