# Risograph V2 — Asset Authoring Contract (3-Ink Press)

## 1. Buffer Contract
The press shader (`riso_v2_press.gdshader`) reads continuous ink coverage from the compositor `SubViewport`:
- **R channel (`0.0..1.0`):** Ink 0 coverage (default: Fluorescent Pink, 15 deg)
- **G channel (`0.0..1.0`):** Ink 1 coverage (default: Blue, 45 deg)
- **B channel (`0.0..1.0`):** Ink 2 coverage (default: Sunflower Yellow, 75 deg)
- **A channel (`0.0` or `1.0`):** Geometry occupancy (`0.0` = transparent / bare paper, `1.0` = opaque surface; `RGB = (0,0,0)` with `A = 1.0` acts as an opaque paper-white knockout)

## 2. Viewport & Scene Rules
- Both `Compositor` and `GameSubViewport` must have `transparent_bg = true`.
- `WorldEnvironment.environment.background_color` must be `Color(0, 0, 0, 0)` (prevents phantom outlines at `< 1.0` render scale).
- `GameSubViewport.msaa_3d` should be `MSAA_DISABLED` so silhouettes stay crisp.

## 3. 3D Assets (Blender -> Godot)
- **Preferred workflow (Material Slots):** Split meshes by ink role in Blender (e.g., `Body`, `Eyes`, `Trim`) and assign `riso_v2_3d.gdshader` materials in Godot using `ink0_coverage` / `ink1_coverage` / `ink2_coverage`.
- **Optional workflow (Vertex Colors):** Enable `use_vertex_color = true` on `riso_v2_3d.gdshader` to modulate coverage per-vertex/per-face (`R = Ink 0`, `G = Ink 1`, `B = Ink 2`).
- **Overprints:** Combine any two or three coverages on the same material for true subtractive overprinting (e.g., Pink + Blue = Purple, Pink + Yellow = Red/Coral, Blue + Yellow = Green).
- **No-Ink Occluders:** Set all three coverages to `0.0`. The mesh occludes objects behind it in depth while printing as bare paper.

- **Facet Shading (Optional):** Set `shading_strength > 0.0` on `riso_v2_3d.gdshader` to separate lit tops from darker side walls (`camera_relative_light`, `shadow_density_boost`, `highlight_lift`, `shadow_overprint`, and `shade_steps`). No-ink occluders (`0, 0, 0`) are unaffected.

## 4. 2D Assets (Sprites, Frame, UI, Text)
- Assign `riso_v2_2d.gdshader` to any 2D node rendered inside `Compositor`.
- **`coverage_mode = 0 (Uniform)`:** Fonts, `ColorRect` panels, solid UI, and white-on-alpha knockouts. Prints `(ink0, ink1, ink2)` uniformly inside alpha (`(0, 0, 0)` = crisp paper-white knockout).
- **`coverage_mode = 1 (Brightness)`:** White = full authored coverage; dark = lighter halftone; pure black = opaque bare paper.
- **`coverage_mode = 2 (Darkness)`:** Dark fills/lines = full authored coverage; white outlines/eyes = opaque bare paper knockout (`FrameRoot` character & resource sheets).
- **`coverage_mode = 3 (DirectRGB)`:** Multi-ink sprites painted directly in `R = Ink 0`, `G = Ink 1`, `B = Ink 2`.
