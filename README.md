<p align="center"><img src="docs/gallery/plate_title.png" width="100%" alt="LX 155A, NAV/COMM for X-Plane 12"></p>

<p align="center"><img src="docs/gallery/hero.jpg" width="100%" alt="The LX 155A in the cockpit in low sun"></p>
<p align="center">The Bendix/King KX 155A, rebuilt for X-Plane 12. Every picture of our radio here is taken in the sim.</p>

<img src="docs/gallery/plate_real.png" width="420" alt="Real and ours">

<p align="center"><img src="docs/gallery/real_vs_ours.jpg" width="100%" alt="A real Bendix/King KX 155A on the left, the LX 155A in X-Plane on the right, showing the same frequencies"></p>
<p align="center">A real KX 155A, and ours in X-Plane 12. Same frequencies, matched angle.<br><sub>Photo of the real unit: <a href="https://commons.wikimedia.org/wiki/File:AvionicsStack.JPG">Nenyedi, Wikimedia Commons</a>, <a href="https://creativecommons.org/licenses/by/2.5">CC BY 2.5</a> (cropped).</sub></p>

<p align="center"><img src="docs/gallery/front.jpg" width="100%" alt="The LX 155A seen straight from the front in the cockpit"></p>
<p align="center">Straight from the front, in cockpit daylight.</p>

<img src="docs/gallery/plate_wear.png" width="420" alt="Worn in">

<p align="center"><img src="docs/gallery/scratches.jpg" width="100%" alt="Scratches and dust on the display lens in grazing light"></p>
<p align="center">Scratches and dust show up when the sun grazes the lens.</p>

<table>
<tr>
<td width="50%"><img src="docs/gallery/knob.jpg" alt="The large COMM knob and its lettering"></td>
<td width="50%"><img src="docs/gallery/keys.jpg" alt="The transfer key and the CHAN key"></td>
</tr>
<tr>
<td align="center">Knurling you can count.</td>
<td align="center">Keys that have been pressed for years.</td>
</tr>
</table>

<img src="docs/gallery/plate_display.png" width="420" alt="The display">

<p align="center"><img src="docs/gallery/night_brim.jpg" width="100%" alt="Night: the BRIM setup page, value 85"></p>
<p align="center">Night, on the setup page: minimum brightness at 85.</p>

<p align="center"><img src="docs/gallery/segments.jpg" width="80%" alt="Lit and unlit display segments at dusk"></p>
<p align="center">278 segments, each drawn on its own. The unlit ones are real pieces in the model.</p>

<p align="center"><img src="docs/gallery/day_dusk_night.jpg" width="100%" alt="The same view by day, at dusk and at night"></p>
<p align="center">It dims itself with the light around it.</p>

<img src="docs/gallery/plate_feel.png" width="420" alt="In the hand">

<p align="center"><img src="docs/gallery/tune.gif" width="552" alt="Pull the knob, tune, push, swap"></p>
<p align="center">Pull, tune, push, swap.</p>

<p align="center"><img src="docs/gallery/pages.gif" width="916" alt="The five NAV pages with a moving course needle"></p>
<p align="center">Five NAV pages, with a live course needle.</p>

<img src="docs/gallery/plate_trust.png" width="420" alt="Why trust it">

- Sized from Bendix/King's installation manual.
- Segment shapes measured from the factory figures.
- Worked the way the Pilot's Guide describes, then tested in the sim.
- Where it differs from the real unit, [the manual](LX155A_Manual.pdf) says so.

<img src="docs/gallery/plate_get.png" width="420" alt="Get it">

**[Download](https://github.com/X-Plane/LX-155A/releases)** · **[Read the manual](LX155A_Manual.pdf)**

For aircraft authors:

1. Copy this folder to `<aircraft>/plugins/xlua/scripts/custom_device_KX155A/`. The folder needs that name.
2. In Plane Maker, attach `3D/KX155A_1.obj`, `KX155A_screen_1.obj`, `KX155A_bars_1.obj` and `KX155A_lens.obj` at the same position. The lens must be drawn after the glass and the bars. In the Miscellaneous Objects dialog, set the lighting of `KX155A_lens.obj` to glass, the same as the aircraft's own inside cockpit glass. Make `KX155A_1.obj` clickable.
3. Load the aircraft. `Log.txt` should have a `[KX155A] OK` line and no `[KX155A] BUG` or `INSTALL` line, and with the avionics on the display shows frequencies.

A second unit on COM2 / NAV2 is supported (the `_2` objects); see [the manual](LX155A_Manual.pdf), "A second unit".

Needs X-Plane 12 with the XPLM Panel Graphics API, and the xLua 2.0 runtime in the aircraft. Tested on X-Plane 12.5.0, Windows only.

Released under the X-Plane Add-on License, version 1.0 (see [LICENSE](LICENSE)): you may use, modify and redistribute it, but only in X-Plane or as part of an X-Plane add-on. Bendix/King is a trademark of its owner; this license grants no rights to it. The photo of the real unit (in `docs/gallery/real_vs_ours.jpg`) is not covered by it: it stays under CC BY 2.5, credited above.
