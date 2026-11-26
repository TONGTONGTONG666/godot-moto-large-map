# Motorcycle catalog, specifications and road tests

The catalog contains 31 bikes. The first eight are free and retain their order: `street`, `sport`, `adv`, `dirt`, `city`, `touring`, `motard`, `cruiser`. The original three real bike profiles follow, then the twenty additions in `scripts/bike_catalog.gd`.

`BikeProfiles.ALL` supplies the ordered profile dictionaries, and `BikeProfiles.by_id(id)` returns a matching profile or an empty dictionary. Save `id` as the bike identity. For real bikes, `model` matches `id`. `kind` selects the riding category, and `asset_id` identifies the fallback category mesh. The BMW, MT-07 and Africa Twin resolve to `res://assets/models/<model>_contact.glb`. The twenty new profiles supply `visual` to the same production loader, which builds their meshes and attaches the existing steering, wheel, suspension and dashboard controls.

## U.S. MSRP references

Checked November 21, 2026. Each paid profile uses the listed trim's U.S. base MSRP in `price_usd`, with the cited model year in `price_model_year`. These catalog prices exclude freight, dealer fees, taxes and options. Price filters use the following bands: below $6,000, $6,000–9,999, $10,000–14,999, and $15,000 and up.

| Stable ID | U.S. reference trim | Model year | Base MSRP (USD) | Manufacturer source |
| --- | --- | ---: | ---: | --- |
| `bmw_s1000rr` | BMW S 1000 RR | 2025 | $18,995 | [BMW Motorrad USA](https://newsroom.bmwgroup.com/americas/bmw-motorrad-usa-2025-model-year-update) |
| `yamaha_mt07` | Yamaha MT-07 manual | 2025 | $8,599 | [Yamaha Motorsports USA](https://www.yamahamotorsports.com/models/25-mt-07) |
| `honda_crf1100l` | Honda Africa Twin CRF1100L manual | 2025 | $14,799 | [Honda Powersports](https://powersports.honda.com/motorcycle/adventure/africa-twin/2025/africa-twin) |
| `honda_xr150l` | Honda XR150L | 2026 | $3,399 | [Honda Powersports](https://powersports.honda.com/motorcycle/dual-sport/xr150l/2026/xr150l) |
| `honda_crf300l` | Honda CRF300L (standard ABS) | 2025 | $5,749 | [Honda Powersports](https://powersports.honda.com/motorcycle/dual-sport/crf300l/2025/crf300l) |
| `honda_rebel500` | Honda Rebel 500 ABS | 2025 | $6,799 | [Honda Powersports](https://powersports.honda.com/motorcycle/cruiser/rebel-500/2025/rebel-500-abs) |
| `honda_cb750_hornet` | Honda CB750 Hornet manual | 2025 | $7,999 | [Honda Powersports](https://powersports.honda.com/motorcycle/standard/cb750-hornet/2025/cb750-hornet) |
| `honda_xl750_transalp` | Honda XL750 Transalp manual | 2025 | $9,999 | [Honda Powersports](https://powersports.honda.com/motorcycle/adventure/transalp/2025/transalp) |
| `yamaha_yzf_r3` | Yamaha YZF-R3 | 2026 | $5,499 | [MSRP](https://www.yamahamotorsports.com/models/26-yzf-r3), [specifications](https://www.yamahamotorsports.com/models/26-yzf-r3/specs) |
| `yamaha_mt09` | Yamaha MT-09 | 2026 | $10,899 | [MSRP](https://www.yamahamotorsports.com/models/26-mt-09), [specifications](https://www.yamahamotorsports.com/models/26-mt-09/specs) |
| `yamaha_tenere700` | Yamaha Ténéré 700 | 2026 | $10,999 | [MSRP](https://www.yamahamotorsports.com/models/26-tenere-700), [specifications](https://www.yamahamotorsports.com/models/26-tenere-700/specs) |
| `yamaha_xsr900` | Yamaha XSR900 | 2026 | $10,599 | [MSRP](https://www.yamahamotorsports.com/models/26-xsr900), [specifications](https://www.yamahamotorsports.com/models/26-xsr900/specs) |
| `yamaha_tracer9` | Yamaha Tracer 9 | 2026 | $12,599 | [MSRP](https://www.yamahamotorsports.com/models/26-tracer-9), [specifications](https://www.yamahamotorsports.com/models/26-tracer-9/specs) |
| `yamaha_tw200` | Yamaha TW200 | 2026 | $4,999 | [2026 MSRP list](https://www.yamahamotorsports.com/models/2026-motorcycles), [specifications](https://www.yamahamotorsports.com/models/26-tw200/specs) |
| `kawasaki_ninja500` | Kawasaki Ninja 500 ABS, base black | 2026 | $5,799 | [Kawasaki USA](https://www.kawasaki.com/en-us/products/ProductSpecSheetPDF/2026-ninja-500) |
| `kawasaki_zx4rr` | Kawasaki Ninja ZX-4RR ABS | 2026 | $9,999 | [Kawasaki USA](https://www.kawasaki.com/en-us/products/ProductSpecSheetPDF/2026-ninja-zx-4rr-abs) |
| `kawasaki_z650rs` | Kawasaki Z650RS ABS | 2026 | $8,999 | [Kawasaki USA](https://www.kawasaki.com/en-us/products/ProductSpecSheetPDF/2026-z650rs-abs) |
| `kawasaki_vulcan_s` | Kawasaki Vulcan S ABS | 2026 | $8,149 | [Kawasaki USA](https://www.kawasaki.com/en-us/products/ProductSpecSheetPDF/2026-vulcan-s) |
| `kawasaki_versys650` | Kawasaki Versys 650 LT ABS | 2026 | $10,399 | [Kawasaki USA](https://www.kawasaki.com/en-us/products/ProductSpecSheetPDF/2026-versys-650-lt-abs) |
| `suzuki_gsx8r` | Suzuki GSX-8R | 2026 | $9,699 | [Suzuki Cycles USA](https://suzukicycles.com/street/2026/gsx-8r) |
| `suzuki_hayabusa` | Suzuki Hayabusa | 2026 | $19,499 | [Suzuki Cycles USA](https://suzukicycles.com/sportbike/2026/hayabusa) |
| `suzuki_vstrom800de` | Suzuki V-Strom 800DE | 2026 | $11,799 | [Suzuki Cycles USA](https://suzukicycles.com/adventure/2026/v-strom-800de) |
| `suzuki_dr_z4sm` | Suzuki DR-Z4SM | 2026 | $8,999 | [Suzuki Cycles USA](https://suzukicycles.com/supermoto/2026/dr-z4sm) |

The new `specs` rows use the U.S. dimensions, displacement, transmission, and wet or curb weights. The Versys LT includes approximately 20 lb for the cases and handguards. The Tracer uses the lower published seat position and depicts luggage as a styling option. Kawasaki's U.S. sheets also provide power and torque figures. The game adds a 75 kg rider. Torque away from the published anchors, speed caps, gearing, drag, braking and tire tuning are simulation estimates. The three five-speed reference models use the shared six-position game shifter. The twenty additions have no timed road-test figures.

## Assets and garage integration

`scripts/bike_catalog_visual.gd` builds original game geometry and materials from the reference proportions. Bodywork, optics, wheel construction, suspension, exhausts and luggage vary by entry. The three earlier authored meshes and their Blender sources are documented in [Real bike models](assets/models/REAL_BIKE_SOURCES.md). The production loader applies custom paint to selected body finishes while preserving other materials. The twenty additions use tuned mixes of the existing field recordings and synthesized firing pulses. See [audio attribution](assets/audio/ATTRIBUTION.txt) for the CC BY-SA 3.0 recording derivatives and model-specific mixes.

Set `garage.economy` before adding the garage to the tree. The garage reads the balance, ownership, prices, paints and upgrade levels from that object and uses `effective_profile()` for owned previews. It emits `requested_purchase(index)`, `requested_paint(index, id)`, `requested_upgrade(index, key)` and `requested_redeem(code)`. Indices always address `BikeProfiles.ALL`, including in a filtered roster. Call `refresh_economy(message)` after processing a request. Purchase returns to the selected bike so the player can equip it with a separate confirm. The preview, throttle, equip and close signals retain their existing signatures.

Browse with the left stick or D-pad and filter with LB/RB (Q/E). Confirm with A/Enter and go back with B/Esc. Y opens paint and upgrades for owned bikes. Use up/down to highlight a choice and LB/RB to switch tabs. X opens redemption. Navigate the keypad with the D-pad, enter digits with A, and submit with X. The keyboard can type digits and submit with Enter. The right stick rotates the bike and clicking it resets the view. RT and Space audition the engine.

## Original real bike specifications and road tests

| ID and model | Kind and fallback `asset_id` | Model-year source |
| --- | --- | --- |
| `bmw_s1000rr` | `sport` | 2025 BMW S 1000 RR, standard India model at 197 kg, including fuel. [BMW Motorrad India launch](https://www.press.bmwgroup.com/india/article/detail/T0447561EN/challenge-your-limits-bmw-motorrad-india-launches-the-new-bmw-s-1000-rr), [specification sheet](https://www.press.bmwgroup.com/india/article/attachment/T0447561EN/626917) |
| `yamaha_mt07` | `street` | 2025 Yamaha MT-07, full-power European model with the six-speed manual gearbox at 183 kg. [Yamaha Motor factsheet](https://cdn2.yamaha-motor.eu/prod/product-assets/2025/MT07A/Factsheets/2025-MT07A_en.pdf) |
| `honda_crf1100l` | `adv` | 2025 Honda Africa Twin CRF1100L, standard European model with the six-speed manual gearbox at 231 kg. `seat_height_mm` is the 870 mm stock position and `seat_height_low_mm` is the 850 mm stock adjustment. [Honda 25YM press kit](https://hondanews.eu/eu/en/motorcycles/media/pressreleases/483984/25ym-honda-crf1100l-africa-twin) |

The original three `specs` dictionaries contain OEM data from the technical markets above, with U.S. prices supplied separately. `specs` records displacement in cc, power in kW, torque in Nm, RPM at the two peaks, wet mass in kg, wheelbase and seat height in mm, tank capacity in litres, transmission, and the source URL. Peak power and torque anchor the simulated crank torque curves. The remaining points, effective rolling radius, drag, inertia, shift timing, suspension, tire grip, and brake response are game estimates. Published gearing references come from [BMW Motorrad USA](https://newsroom.bmwgroup.com/americas/bmw-motorrad-presents-the-new-bmw-m-1000-rr-bmw-s-1000-rr-bmw-m-1000-r-and-bmw-s-1000-r), [Yamaha Motor Japan](https://global.yamaha-motor.com/jp/news/2021/0622/mt-07.html), and [Honda Japan](https://global.honda/jp/news/2024/2240229-crf1100l.html).

`road_test` contains in-game results. Its keys are `zero_to_100_s`, `brake_100_to_0_m`, and `loose_brake_100_to_0_m`. The tool drives the regular ride scene on a flat test strip at 60 physics ticks per second. It launches with full throttle and the game's clutch assistance, requests shifts at 97% of the linked redline, and measures neutral stops from 100 km/h with both brakes fully applied. Asphalt and loose runs use the game's tire contact surface labels.

Run from the project root in PowerShell. `--verify` checks the three stored manufacturer-bike road tests against a fresh run. Use `--baseline` to measure the original eight bikes instead.

```powershell
$roadRuntime = Join-Path $PWD '.runtime\bike-road-tests'
foreach ($directory in @('tmp', 'appdata', 'localappdata')) {
    New-Item -ItemType Directory -Path (Join-Path $roadRuntime $directory) -Force | Out-Null
}
$env:TEMP = Join-Path $roadRuntime 'tmp'
$env:TMP = $env:TEMP
$env:APPDATA = Join-Path $roadRuntime 'appdata'
$env:LOCALAPPDATA = Join-Path $roadRuntime 'localappdata'
& 'D:\GODOT\4.7.2-stable\Godot_v4.7.2-stable_win64_console.exe' --headless --fixed-fps 60 `
    --path $PWD.Path --quit-after 13000 --log-file (Join-Path $roadRuntime 'road-test.log') `
    --script res://tools/measure_bike_road_tests.gd -- --testing --verify
```
