# 包 D：电影级精雕 & 零卡顿抛光（Vibe Kanban 并行拆卡计划）

## 当前基线（已打 `main` 初始 Commit）
- 已完成 **包 A（高精流线社会车流 / 摩托机械与灯具 / 骑手装备）**、**包 B（W 型波浪护栏 / 急弯反光箭牌 / 潮汐礁石碎浪 / 山腰云雾 / 风挡挂水 / 五城街道小品）**、**包 C（统一压弯漂移翘头物理 / 动态 FOV 路感 / 首单到改装复玩闭环）**。
- 实测性能基线（RTX 4060 Laptop · 1280×800 Forward+ · TAA · HUD 全开）：
  - 东岬晴 / 雨 / 雨夜整帧 P95：**`8.389 / 8.466 / 9.026 ms`**（红线 `≤ 11 ms`）。
  - 全套 11 项 headless 回归 + `tools/measure_weather_road_tests.gd`（MT-07 晴/雨/雪百公里制动 `39.84 / 51.92 / 81.27 m`）+ `tests/run_pack_c_tests.gd` 全部零失败。
- 引擎路径：`D:\GODOT\4.7.2-stable\Godot_v4.7.2-stable_win64_console.exe`（测试） / `Godot_v4.7.2-stable_win64.exe`（窗口试骑）。
- 硬约束：所有中间文件、日志、缓存严格留在 **D 盘**；新建/修改代码注释使用**简体中文**；合并前各 worktree 仅跑轻量 headless 回归，**合并回 `main` 后再独占 GPU 跑一次东岬三天气 P95 测速与实拍审图**。

---

## 4 张互不冲突的并行卡片（零文件冲突设计）

### 卡 1：东岬远山小屋重塑 + 五城载客站前场精装（美术模型/场景）
- **负责范围**：`scripts/harbor_corridor.gd`、`scripts/harbor_frontage.gd`、`scripts/american_cityscape.gd`、`scripts/sidewalk_furniture.gd` 及对应远山小屋/站台资产
- **优化目标**：
  1. 消除东岬远山白房子（`CapeCottage` / `cape_hillside_cottage.glb`）的“白方块插山坡”观感：增加石砌护坡基座、米暖灰泥墙面层次、瓦檐阴影与深窗框百叶。
  2. 升级五城 10 个载客站前场（如 `Pier 8 Freight`、`Main Street Mercantile`）：新增青色发光站牌柱、地面泊位框标线、防撞柱、门檐暖灯与墙角绿化带（MultiMesh、零新增挡路碰撞，复用 `audit_layout` 净距校验）。
- **卡内自检**：`run_real_rail_tests`、`run_regional_drive_tests`、`run_regional_career_tests`。

### 卡 2：声浪灵魂补全 + 雨天涉水/胎烟轻粒子（音频与动态细节）
- **负责范围**：`scripts/ride_engine_audio.gd`、`scripts/ride_surface_audio.gd`、`scripts/ride_tire_tracks.gd`、`scripts/ride_weather.gd`（及在 `ride_demo.gd` 末尾最小化钩子调用）
- **优化目标**：
  1. 程序化音频补齐：升/降挡清脆机械切挡感、高转收油排气轻微回火（decel burble/pop）、雨天轮胎碾水“嘶嘶”涉水声与第一人称细微雨打风挡/头盔声。
  2. 极轻量动态粒子：雨天高速车尾/社会车低矮水雾（不糊视野）、漂移/碎石路面后轮轻胎烟与微尘。
- **卡内自检**：`run_tests`、`run_ride_tests`、`run_stunt_tests`。

### 卡 3：根治东岬 `76–82 m` 偶发 `27–31 ms` 单帧卡顿尖峰（性能优化）
- **负责范围**：定位并优化导致 `performance.log` 中晴天/雨夜在 `station_m: 76.5–82.5` 出现 `physics_p95_ms: 18–20 ms`、`peak_ms: 27–31 ms` 的同步物理/流式更新瓶颈（排查 `coast_collision.gd`、`ride_world.gd`、`regional_traffic.gd`、`ride_weather_surfaces.gd` 等）。
- **优化目标**：不改变任何碰撞/抓地逻辑，将东岬晴/雨/夜三段 `peak_ms` 显著压低（目标压至 `< 16 ms` 或消除明显毛刺），同时保证 `run_wheel_contact_tests`、`run_real_rail_tests`、`run_road_transition_tests`、`measure_weather_road_tests` 零回退。

### 卡 4：HUD 长站名截断修复 + 夜骑会车光晕微雕（UI 与夜间氛围）
- **负责范围**：`scripts/ride_hud.gd`、`scripts/regional_traffic_art.gd`、`scripts/ride_weather_clock.gd`
- **优化目标**：
  1. 彻底修复 `ride_hud.gd` 底部提示卡遇到长站名（如 `Main Street Mercantile → Foundry Loading Yard`）时价格数字贴边截断问题；全量核查 10 个载客站名与 19 项活动名在 1280×800 下零截断、零重叠。
  2. 给夜间对向社会车头灯增加克制的柔光晕/湿地光斑扩散（不刺眼爆白），并微调夜间座舱仪表背光对比度。
- **卡内自检**：`run_tests`、`run_atlas_garage_tests`、`run_pack_c_tests`（无头模式）。

---

## 合流总验收（所有卡片合并回 `main` 后独占 GPU 执行）
1. 全套 11 项 headless 回归 + `measure_weather_road_tests` + `run_pack_c_tests` 全绿；
2. 窗口 Godot 独占 GPU 复测东岬晴/雨/夜整帧 P95（红线 `≤ 11 ms`）与 `peak_ms` 对比；
3. 拍摄 `.runtime/visual-handoff/qa-pack-d/` 对比图供逐张审图验收。
