# Risograph V2 — Asset Authoring Contract

Reusable 3-ink Risograph print pipeline (`addons/riso_v2/`). Assets author **ink coverage**, not final RGB colors; the press pass (`riso_v2_press.gdshader`) handles screening, registration, overprint, and paper grain.

---

## 1. 3D Assets (Blender -> Godot)

### Export & Import Settings
- **Format:** `.glb` (glTF 2.0 binary).
- **Units & Scale:** 1 Blender unit = 1 Godot meter. Apply all transforms (`Ctrl+A -> All Transforms`) before export; scale must be `(1, 1, 1)`.
- **Pivots:**
  - **Tiles:** Center-top or center-base consistent with grid origin (`TileController`).
  - **Players & Resources:** Bottom-center at `(0, 0, 0)` so assets sit cleanly on tiles.
- **Materials & Surfaces:** Separate material slots per distinct ink recipe (or use vertex colors on a single mesh). Do not rely on PBR textures, roughness, or lights—`riso_v2_3d.gdshader` is unshaded.
- **Viewport Requirements:** `GameSubViewport` must render with **MSAA off**, **HDR 2D off**, and a **Linear** `WorldEnvironment` (no tonemapping, glow, or SSAO) so coverage channels pass through unmodified.

### Ink & Coverage Assignment (`riso_v2_3d.gdshader`)
The 3D shader writes continuous per-ink coverage into the RGB buffer (`R = ink0`, `G = ink1`, `B = ink2`, `A = occupancy`):

| Uniform | Range / Default | Purpose |
| --- | --- | --- |
| `ink0_coverage` | `0.0–1.0` (`1.0`) | Base coverage for Drum 0 (e.g., Board / Primary). |
| `ink1_coverage` | `0.0–1.0` (`0.0`) | Base coverage for Drum 1 (e.g., Players / Secondary). |
| `ink2_coverage` | `0.0–1.0` (`0.0`) | Base coverage for Drum 2 (e.g., Accent / Even Cells). |
| `use_vertex_color` | `bool` (`false`) | Multiplies uniform coverages by mesh vertex colors (`R`, `G`, `B`) for multi-ink meshes or painted tone gradients. |

- **No-Ink / Paper White Object:** Set `ink0 = 0.0`, `ink1 = 0.0`, `ink2 = 0.0` (with opaque geometry). It occludes objects behind it and prints as bare paper.
- **Blender Preview Note:** Because vertex colors encode continuous coverage (`R/G/B`), Blender's viewport shows channel data rather than final printed ink hues. Always validate final appearance in Godot (`riso_lab` or `gui/zappy`).

### Facet Shading (Optional Form Without Lights)
| Uniform | Range / Default | Purpose |
| --- | --- | --- |
| `shading_strength` | `0.0–1.0` (`0.0`) | Enables directional facet shading (`0.0` = flat unlit). |
| `camera_relative_light` | `bool` (`true`) | Keeps light direction locked to camera view as the board rotates. |
| `light_dir` | `vec3(-0.48, 0.88, 0.0)` | Directional vector for facet contrast. |
| `shadow_density_boost` | `0.0–1.0` (`0.65`) | Darkens shadow facets by increasing ink coverage. |
| `highlight_lift` | `0.0–0.5` (`0.0`) | Lightens lit facets by reducing coverage. |
| `shadow_overprint` | `vec3(0, 0, 0)` | Optional extra ink coverage injected into shadow facets for duotone shadows. |
| `shade_steps` | `0–8` (`0`) | Quantizes shading into stepped bands (`0` = smooth). |

---

## 2. 2D Artwork, UI & Text (`riso_v2_2d.gdshader`)

| `coverage_mode` | Value | When to Use |
| --- | --- | --- |
| `Uniform` | `0` | Solid fills, cell backgrounds, labels, flat icons. Uses `ink0/1/2_coverage` directly, masked by sprite alpha. |
| `Brightness` | `1` | White-on-transparent artwork where luminance drives ink density. |
| `Darkness` | `2` | Dark-ink linework with white knockouts (e.g., character & resource frame sprites). White areas knock out to bare paper. |
| `DirectRGB` | `3` | Godot `StyleBoxFlat` / UI buttons where `bg_color` and `border_color` directly encode `(ink0, ink1, ink2)` coverages (with `ink*_coverage = 1.0`). |

- **Alpha Edges:** Alpha (`A <= 0.01`) is treated as transparent/unoccupied; opaque `(0, 0, 0)` is a paper-white knockout.
- **Unprocessed Overlays:** Any UI that must display true, un-quantized colors (e.g., `ColorDrawerOverlay.gd` ink/paper swatches) must live on a `CanvasLayer` (`HUD`) **above** `PostProcessing`.

---

## 3. Parameter Ownership

- **Global Press & Palette (`ColorManager.gd` -> `riso_v2_press.gdshader`):** `paper`, `ink0/1/2_color`, `ink0/1/2_opacity`, `boil_strength`, `ui_frame_pitch_px` (`2.25`), `ui_hover_pitch_px` (`3.2`), `ui_hover_rect_px`. Never hardcode palette colors inside individual assets.
- **Asset-Local (`ShaderMaterial` on mesh/sprite):** `ink0/1/2_coverage`, `use_vertex_color`, facet shading parameters, and `coverage_mode`.

---

## 4. Debug Validation Checklist

Before approving a new asset, cycle `debug_view` on `riso_v2_press.gdshader` (or in `riso_lab`):
1. **`debug_view = 1 / 2 / 3` (Ink0 / Ink1 / Ink2 coverage):** Verify no unintended bleed into unused channels and monotonic shading ramps.
2. **`debug_view = 4` (Occupancy / No-Ink mask):** Verify paper-white knockouts show cyan, inked geometry shows white, and empty background shows dark grey.
3. **`debug_view = 0` (Final Print):** Test at overview and close-up across at least 3 palettes (`Classic Zappy`, `Cyber Mint`, `Watermelon Kraft`) to confirm silhouette legibility.

---

## 5. Known Limits

- **Ink Capacity:** 3 simultaneous inks + paper per frame (`R`, `G`, `B` channels). Additional colors are produced via subtractive overprint.
- **Resolution:** `gui/zappy` targets `1080x1080` (`Compositor` fixed at `1080x1080`, `ui_frame_inner_rect_px = (135, 135, 810, 810)`). Halftone pitch is in device/compositor pixels.
