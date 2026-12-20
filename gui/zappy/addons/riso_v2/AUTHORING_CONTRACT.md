# Risograph V2 — Asset Authoring Contract

## 1. Buffer Contract
The press shader (`riso_v2_press.gdshader`) reads continuous ink coverage from the compositor `SubViewport`:
* **R channel (`0.0..1.0`):** Ink 0 coverage (default: Fluorescent Pink)
* **G channel (`0.0..1.0`):** Ink 1 coverage (default: Blue)
* **B channel:** Reserved (`0.0`)
* **A channel (`0.0` or `1.0`):** Geometry occupancy (`0.0` = bare paper, `1.0` = opaque surface)

## 2. Viewport & Scene Rules
* Both `Compositor` and `GameSubViewport` must have `transparent_bg = true`.
* `WorldEnvironment.environment.background_color` must be `Color(0, 0, 0, 0)` (prevents phantom outlines at `< 1.0` render scale).
* `GameSubViewport.msaa_3d` should be `MSAA_DISABLED` so silhouettes stay crisp.

## 3. 3D Assets (Blender -> Godot)
* **Preferred workflow (Material Slots):** Split meshes by ink role in Blender (e.g., `Body`, `Eyes`, `Trim`) and assign `riso_v2_3d.gdshader` materials in Godot using `ink0_coverage` / `ink1_coverage`. No face-coloring required.
* **Optional workflow (Vertex Colors):** Enable `use_vertex_color = true` on `riso_v2_3d.gdshader` to modulate coverage per-vertex/per-face (`R = Ink 0`, `G = Ink 1`).
* **Overprints:** Set both `ink0_coverage > 0` and `ink1_coverage > 0` on the same material for true subtractive overprint (e.g., `0.5 / 0.5` speckled purple, `1.0 / 1.0` solid indigo).
* **No-Ink Occluders:** Set `ink0_coverage = 0.0`, `ink1_coverage = 0.0`. The mesh occludes objects behind it in depth while printing as bare paper.

## 4. 2D Assets (Sprites, Frame, UI, Text)
* Assign `riso_v2_2d.gdshader` to any 2D node rendered inside `Compositor`.
* **Fonts & solid UI:** Keep `use_darkness_as_coverage = false` and set `ink0_coverage` / `ink1_coverage` (usually `1.0` for crisp small text).
* **Illustrated sprites (dark art on white/transparent, e.g., Piry / `FrameRoot`):** Set `use_darkness_as_coverage = true`. Dark lines print at the authored coverage; white interior details print as bare paper while staying opaque.
