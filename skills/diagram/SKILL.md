---
name: diagram
description: |
  Draw a diagram as a technical black-and-white line drawing: thin uniform
  geometric strokes, hatch for solid or stored things, dimension lines with
  ticks, joint marks, plain monospace labels, lots of negative space. No
  colour, no accent, no themed palettes, no house styling, and not
  auto-laid-out Mermaid/Graphviz boxes-and-arrows. Use when the user asks to
  "draw a diagram", "make/render/sketch a diagram", "diagram this", "show me a
  diagram", "add a figure", or wants a visual of an architecture, flow, data
  model or system. Hand-author inline SVG, then render it and look at it
  before delivering.
allowed-tools:
  - Bash
  - Read
  - Edit
  - Write
---

# diagram: technical black-and-white line drawings

Diagrams in this style are **black and white, technical, and unstyled**, like
an engineering drawing rather than a designed theme.

- **No colour**: black ink only (grays only for hatch and secondary labels).
- **No accent colour**, no themed palette, no project CSS tokens.
- **No decorative styling**: no shadows, gradients, rounded marketing boxes,
  coloured fills, or brand fonts.

Hand-author **inline SVG**. Prefer it over Mermaid/Graphviz auto-layout unless
the user asks for something quicker.

## The aesthetic

- **Black and white only**: ink `#000000`, paper or transparent background,
  optional gray `#666666` / `#888888` for hatch and secondary captions.
  Nothing else.
- **Thin, uniform strokes**: `stroke-width="1"` everywhere. One weight.
- **Sharp geometry**: square corners, right angles, precise polygons. No
  rounded blobs, no drop shadows, no gradients, no solid colour fills (hatch
  only).
- **Varied shapes, by TYPE**: do NOT make everything a rectangle. Each *kind*
  of thing gets its own shape (see the shape vocabulary), used consistently
  across every figure in the same document.
- **Hatch** for anything solid, stored or on disk (thin diagonal lines, the
  classic technical fill). Voids and empties stay outline-only.
- **Dimension lines** (a span with short perpendicular end ticks and a label)
  for quantities.
- **Joint marks**: a tiny 4x4 filled black square where a connector meets a
  box.
- **Orthogonal connectors**: right-angle elbows (`polyline`), not diagonal
  swooshes. Arrowheads are small precise triangles, used sparingly.
- **Plain monospace labels**: `ui-monospace, SFMono-Regular, Menlo, Consolas,
  monospace`. Primary: an `UPPERCASE` title. Secondary: a smaller gray caption.
- **Negative space**: align to an implicit grid and let it breathe.
- **Highlight without colour**: a thicker stroke (still black), a dashed
  outline, or a simple label, never a second colour.
- A small `figcaption` ("FIG. N - ...") under each figure, in plain text.

## Shape vocabulary: shape encodes type

Pick one shape per semantic type, keep it consistent, never collapse into
all-rectangles, and add a legend row when there are 3+ classes:

| shape | means | how to draw |
|---|---|---|
| rectangle | ONLY containers / devices / processes / services, never data | `<rect>` outline |
| cylinder | database / store / persisted bytes | body `<path>` + `<ellipse>` top lid |
| cut-corner document | data record / spec / definition sheet | `<polygon>` with a clipped corner + fold mark |
| small square | one small data unit (field value, log entry) | tiny `<rect>`, about 20-34px |
| diamond | decision / check / human approval gate | 4-point `<polygon>` |
| hexagon | sealed / encrypted parcel | 6-point `<polygon>`, flat left and right |
| circle | party / actor / key holder | `<circle>` |
| person glyph | specifically a human | head `<circle>` + shoulders arc |
| triangle | key / credential | small 3-point `<polygon>` |
| envelope | payload in transit | rect + flap `polyline` |
| star | goal / outcome | 10-point `<polygon>` |

Modifiers: **hatch** = holds real data; **dashed outline** = remote, or not
yours. Connectors attach at natural vertices with 4x4 black joint marks.

Snippets (black ink):

```
<!-- cylinder: body + top lid -->
<path d="M 64 106 A 50 9 0 0 1 164 106 L 164 148 A 50 9 0 0 1 64 148 Z"
      fill="url(#hatch)" stroke="#000" stroke-width="1"/>
<ellipse cx="114" cy="106" rx="50" ry="9" fill="#fff" stroke="#000" stroke-width="1"/>
<!-- document: cut top-right corner + fold mark -->
<polygon points="192,98 272,98 286,112 286,156 192,156" fill="none" stroke="#000" stroke-width="1"/>
<polyline points="272,98 272,112 286,112" fill="none" stroke="#000" stroke-width="1"/>
<!-- diamond / hexagon / triangle, all black -->
<polygon points="75,214 175,184 275,214 175,244" fill="none" stroke="#000" stroke-width="1"/>
```

## Palette (only this)

| role | colour | use |
|---|---|---|
| ink | `#000000` | all strokes, joints, primary labels, arrows |
| hatch | `#666666` | hatch pattern lines only |
| dim | `#666666` | captions, secondary labels, dimension text |
| fill void | `#ffffff` or `none` | open interiors; the SVG may stay transparent |

If the figure must sit on an existing dark UI, invert only when legibility
needs it: white strokes on black, still pure black and white, no accent.

## The SVG toolkit (copy and adapt)

```
<svg viewBox="0 0 660 240" xmlns="http://www.w3.org/2000/svg"
     style="width:100%;height:auto;max-width:660px;display:block;margin:0 auto"
     font-family="ui-monospace, SFMono-Regular, Menlo, Consolas, monospace">
  <defs>
    <pattern id="hatch" width="6" height="6" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">
      <line x1="0" y1="0" x2="0" y2="6" stroke="#666" stroke-width="1"/>
    </pattern>
  </defs>
  ...
</svg>
```

Building blocks:

- **Labeled box**: outline `stroke="#000"`; title `fill="#000"` in UPPERCASE;
  caption `fill="#666"`, smaller. Solid or data: `fill="url(#hatch)"`.
- **Joint**: `<rect width="4" height="4" fill="#000"/>`.
- **Connector**: `stroke="#000"`; an elbow `polyline`; a small triangle
  arrowhead.
- **Dimension line**: black ticks and span; label `fill="#666"`.
- **Highlight**: the same black, for example `stroke-width="2"` or
  `stroke-dasharray="4 3"`, never a second colour.

Render:

- **Web / React**: a plain SVG string plus a `figcaption`.
- **Chat**: raw `<svg>` if the harness has an inline visual tool; otherwise
  save an `.svg` file.
- **Standalone**: write a `.svg` file.

## Composition checklist

- One idea per figure; 2-3 figures at most.
- Shape encodes type; a legend if there are 3+ classes.
- Grid layout; equal margins.
- Solid: hatch. Empty: outline only.
- Quantities: dimension lines.
- Orthogonal connectors and joints; as few crossings as possible.
- Short labels; no collisions.

## Verify: render it and LOOK

1. Screenshot or open the SVG and actually look at it.
2. Fix collisions, clipped text, misaligned joints and missing hatch.
3. Confirm **zero non-black-and-white colours** (no blue, green or orange hex
   values).
4. Deliver only when it looks clean and technical.

## Don't

- Don't use colour, accents, themed palettes, house CSS, or brand fonts.
- Don't use Mermaid/Graphviz by default when a real technical figure is
  needed.
- Don't add shadows, gradients, rounded marketing cards, or decorative chrome.
- Don't crowd the figure.
