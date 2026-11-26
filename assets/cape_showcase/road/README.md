# Cape road materials

Assign `cape_asphalt.tres` to the paved strip and `cape_shoulder.tres` to both shoulders. Both use `cape_paving.gdshader`, an opaque Forward+ material. The presets bind the existing asphalt, mud and rock, and verge scans.

| Mesh data | Asphalt | Shoulder |
| --- | --- | --- |
| `UV2.x` | `-1` at the left edge, `0` at the center, `+1` at the right edge | `0` at the asphalt, `1` at the outside on both sides |
| `UV2.y` | Meters along the road, continuous across mesh chunks | Can carry the same station value |
| Geometry | Upward, smooth mesh normals and the usual node transform | Same |

Scan detail and pooling use world XZ in meters. Repairs, wheel tracks, and paint use the road coordinates in `UV2`. Match `road_half_width_m` (default `3.65`) to the asphalt half width for the repair and paint dimensions. UV1 and mesh tangents are optional.

| Uniform | Binding |
| --- | --- |
| `weather_surface_state` | Existing `Vector2(wetness, snow)` in `[0, 1]` per component. Return both materials from `weather_surface_materials()` or register the assigned instances with `weather.register_surface_material(material)`. |
| `weather_rainfall` | Active rain intensity in `[0, 1]`. The weather controller sends it separately so ripples stop while the pavement is still wet. |
| `surface_kind` | Preset `0` for asphalt, `1` for shoulder. Asphalt uses `asphalt_albedo`, `asphalt_normal`, `asphalt_roughness`, and `gravel_albedo`. Shoulder uses `gravel_albedo`, `gravel_normal`, and `verge_albedo`. |
| `asphalt_tint`, `shoulder_tint` | Color multipliers. The shoulder tint applies to the gravel and fades toward the shared terrain color at the outer edge. |
| `repair_density` | Fraction of utility repair locations used on asphalt. Default `0.54`. |
| `pooling`, `rain_ripples` | Default `0.88` and `0.68`. Set `pooling` to `0` for wet film alone or `rain_ripples` to `0` to keep ponding without rain impacts. |
| `edge_markings`, `center_markings` | Default `false` and `0` for roads with their own paint meshes. Optional center styles are `1` for dashed and `2` for double solid. Paint colors, width, edge inset, dash length, and dash period are editable in the Markings group. |

Duplicate a preset if you need per-route tuning, then register that duplicate with the weather controller. The damp film keeps the aggregate relief and roughness. Small low spots get a stronger clearcoat and reduced relief as they fill. Wet reflections respond to the environment sky, reflection probes, and lights with specular enabled. The smoke run uses sky and local lights with environment SSR disabled. Keep the environment SSR or reflection probes available if the scene needs reflections of roadside geometry.

## Visual QA

Compared `visual_direction_reference.png` with `look-current/access-rain.png` and `look-current/access-night.png` in `.runtime/visual-handoff`. The reference shows small broken pools amid readable aggregate, staggered repairs, and narrow warm glints under lamps. The prior renders show broader pale pools, a prominent repeating scan crack, and a sharper shoulder boundary. The new material suppresses the scan's long cracks and uses separate weathered repair outlines, a rough film, and small pools with softer margins.

Godot 4.7.2 Forward+ compiled and rendered both presets on Vulkan (RTX 4060 Laptop GPU). The 1280×800 window produces 1047×800 PNGs at the project's viewport aspect ratio. The isolated curve covers dry, damp, rain, wet night, and snow, with a 24 m/s camera pass. The close rain shot shows retained aggregate and patch boundaries. `moving-night-34.png` shows small rings inside the near lamp highlight. `forward-plus.log` records `CAPE_PAVING PASS` with no shader errors. Check map placement and corridor lighting in the integrated scene.

Run the isolated fixture from the Godot project directory in PowerShell. The profile directories, log, and PNGs stay under `.runtime/cape-paving`.

```powershell
$pavingQa = (Resolve-Path '.runtime/cape-paving').Path
foreach ($pavingVar in @('APPDATA', 'LOCALAPPDATA', 'TEMP', 'TMP')) {
    $pavingProfile = Join-Path $pavingQa $pavingVar
    $null = New-Item -ItemType Directory -Path $pavingProfile -Force
    [Environment]::SetEnvironmentVariable($pavingVar, $pavingProfile, 'Process')
}
& 'D:\GODOT\4.7.2-stable\Godot_v4.7.2-stable_win64_console.exe' `
    --path (Get-Location).Path --rendering-method forward_plus --rendering-driver vulkan `
    --position '-2000,30' --resolution '1280x800' --fixed-fps 60 --quit-after 350 `
    --log-file (Join-Path $pavingQa 'forward-plus.log') `
    --script 'res://.runtime/cape-paving/smoke.gd'
```
