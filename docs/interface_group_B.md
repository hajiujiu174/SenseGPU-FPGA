# Group B（三维渲染与图形存储）接口冻结说明与验收清单

对应文档：
- 《SenseGPU-FPGA 开发方案（无音频版）》§6、§7、§8.1
- 《SenseGPU-FPGA 三人分工与开发顺序（2026-12-02 调整版）》§2、§2.1、§4

> **分工调整要点**：按最新分工，**帧缓存（`framebuffer.v`）与跨域换页握手（`page_swap.v`）由 B 负责**，HUD 叠加由 A 负责，C 负责 VGA 时序/像素读取、游戏物理/碰撞、BLE 通信与顶层集成。渲染片元写口转为 **B 内部连接**，B 对 C 的核心边界变更为 **VGA 帧缓存读取接口 + 垂直消隐换页接口**。

适用器件基线：Digilent Nexys A7（Artix-7 XC7A100T），系统主时钟 `clk_sys = 100 MHz`，像素时钟 `clk_pix = 25.000 MHz`（按 V1.1 冻结方案与已验收 MMCM 配置），各域高有效同步释放复位 `rst_sys / rst_pix`。

整机适配、计算流水级调整和实际帧缓存读口说明见 [C 部分交接](C部分交接.md)。P1 光栅/深度路径保持独立验收，当前整机接入线框路径。

---

## 1. A ↔ B 接口约定（感知/数学 → 三维渲染）

| 信号名 | 方向 | 位宽与类型 | 缩放与含义 | 备注 |
|---|---|---|---|---|
| `r00..r22` | A → B | `signed [17:0]` × 9 | 定点 `2^-16`（`+1.0 = 18'sd65536`） | 与方案表 6.1 一致；`vertex_transform` 内部 42 位乘积、48 位累加 |
| `roll / pitch`（可选上游） | A → B | `signed [15:0]` × 2 | 定点 `1/128°`，演示范围 `±30°`，上限 `±45°` | 若由 A 直接送角度，经共用 CORDIC/查表生成 `r00..r22` |
| `tx, ty, tz` | A/C → B | `signed [23:0]` × 3 | 定点 `2^-12` 单位（`+1.0 = 24'sd4096`） | 相机朝 `-Z`，可见物体满足 `tz < 0`，推荐 `tz = -4.0`（`-24'sd16384`） |

**坐标系与旋转顺序（与 A 冻结）：**
- 板面坐标系：`+X` 向右，`+Y` 向上/前，`+Z` 垂直板面向上；相机朝 `-Z`，深度 `d = -z_view > 0`。
- 旋转顺序：**`R = Ry(pitch) × Rx(roll)`**（先绕 X 轴 `roll`，再绕 Y 轴 `pitch`；实测 `yaw` 固定为 0，手动视角 `view_yaw` 单独标示）。
- 原子快照：B 在 `frame_start` 当拍锁存完整 `r00..r22` 与 `tx/ty/tz`，整帧渲染期间不读半更新数据。

---

## 2. B ↔ C 接口约定（图形存储与换页 ↔ VGA 扫描与游戏顶层）

### 2.1 VGA 帧缓存读取与换页接口（`clk_pix` 域，C 侧只读前页）

| 信号名 | 方向 | 时钟域 | 位宽 | 时序与协议定义 |
|---|---|---|---|---|
| `rd_addr` | C → B | `clk_pix` | `[16:0]` | C 的 `pixel_fetch` 输出的线性读取地址 `y*320 + x`（`0..76799`，640×480 2×2 放大） |
| `rd_data` | B → C | `clk_pix` | `[15:0]` | RGB565 前页像素数据；**固定 1 拍 `clk_pix` 同步读延迟**（C 须将 `HS/VS/DE` 与 HUD 路径对齐此延迟） |
| `vblank_pix` | C → B | `clk_pix` | `1` | C 的 `vga_timing` 提供的垂直消隐高有效信号；B 的 `page_swap` **仅在此信号有效时切换前页** |
| `front_page_pix` | B → C | `clk_pix` | `1` | 当前显示页指示（只读）；**C 不得绕过 `page_swap` 直接修改页选择** |

### 2.2 场景控制与性能状态（`clk_sys` 域）

| 信号名 | 方向 | 位宽 | 说明 |
|---|---|---|---|
| `frame_start` | C → B | `1` | 单周期启动脉冲（须在 `busy == 0 && swap_pending_sys == 0` 时发起）；启动时 B 锁存模型/姿态/游戏球位置快照 |
| `model_sel` | C → B | `[1:0]` | `0`: 单位立方体，`1`: Nexys A7 开发板（TWIN）；后续扩展迷宫场景 |
| `clear_en` / `bg_color` | C → B | `1 / [15:0]` | 清屏使能与背景 RGB565 色 |
| `busy` / `swap_pending_sys` | B → C | `1 / 1` | 渲染忙 / 等待消隐换页标志 |
| `swap_count_sys` | B → C | `[31:0]` | 已完成换页帧计数（供 HUD / BLE 上报实际渲染 FPS） |

---

## 3. B 内部接口（渲染引擎 ↔ 帧缓存 / 换页 / 深度缓冲）

- **片元写口（`render_controller` 或 `depth_test` → `framebuffer`）**：统一 `wr_valid / wr_ready / wr_addr[16:0] / wr_data[15:0]`。`swap_pending == 1` 时 `wr_ready = 0` 自动背压；硬件禁止 `wr_addr > 76799` 写入并置 `oob_err`。
- **帧完成与换页（`render_controller` → `page_swap`）**：`render_done` 在最后一像素握手成功后的下一拍拉高 1 周期，触发 toggle 跨域握手；`page_swap` 收到像素域消隐换页应答后翻转 `back_page_sys` 并发出 `swap_done_sys`，保证**绝不写前页、绝不提前清屏**。
- **P1 单深度缓冲（`rasterizer` → `depth_test` ↔ Z-BRAM）**：1 拍同步读延迟，同地址背靠背读写由 `depth_test` 内部前递旁路解决，`new_q > stored_q` 通过（相等时先画者胜）。

---

## 4. Group B 全部独立模块与验证交付清单（共 9 个 RTL + 9 个 TB）

| 阶段 | RTL 文件 | 独立仿真文件 | 核心验证点 | 仿真日志 / 波形 / 图像 |
|---|---|---|---|---|
| 阶段 1 | `rtl/graphics/line_draw.v` | `sim/unit/tb_line_draw.v` | `(10,20)→(13,20)` 地址 `6410–6413`、斜线、反向、单点、`ready=0` 保持 | `results/tb_line_draw.log`, `.vcd` |
| 阶段 1 | `rtl/graphics/model_rom.v` | `sim/unit/tb_model_rom.v` | 立方体 / 开发板模型 8 顶点 12 边同步读 | `results/tb_model_rom.log`, `.vcd` |
| 阶段 1 | `rtl/graphics/vertex_transform.v` | `sim/unit/tb_vertex_transform.v` | 单位/90°/30° 旋转、平移、48 位舍入与饱和溢出 | `results/tb_vertex_transform.log`, `.vcd` |
| 阶段 1 | `rtl/graphics/projection.v` | `sim/unit/tb_projection.v` | 透视投影、逆深度 `q`、`d<=0` 除零保护 | `results/tb_projection.log`, `.vcd` |
| 阶段 1 | `rtl/display/page_swap.v` | `sim/unit/tb_page_swap.v` | 100 MHz↔25.175 MHz 异步 CDC 换页、仅消隐切换、零撕裂 | `results/tb_page_swap.log`, `.vcd` |
| 阶段 1 | `rtl/display/framebuffer.v` | `sim/unit/tb_framebuffer.v` | 前后页隔离、1 拍 `clk_pix` 读延迟、越界保护、换页后可见 | `results/tb_framebuffer.log`, `.vcd` |
| 阶段 2 | `rtl/graphics/clipper.v` | `sim/unit/tb_clipper.v` | 3D 跨近面 `d=1.0` 插值、跨远面 `d=64.0`、剔除 | `results/tb_clipper.log`, `.vcd` |
| 阶段 2 | `rtl/graphics/screen_clipper.v` | `sim/unit/tb_screen_clipper.v` | 2D Cohen-Sutherland 裁剪至 `[0,319]×[0,239]` | `results/tb_screen_clipper.log`, `.vcd` |
| 阶段 2 | `rtl/graphics/render_controller.v` | `sim/unit/tb_render_controller.v` | 可旋转立方体、跨近面立方体裁剪、开发板模型、零越界 | `results/tb_render_controller.log`, `wireframe_montage.png` |
| 阶段 6 (P1) | `rtl/graphics/rasterizer.v` + `depth_test.v` | `sim/unit/tb_p1_depth_occlusion.v` | 边函数 + top-left、同地址 RAW 旁路、双交叉三角形互换顺序遮挡一致 | `results/tb_p1_depth_occlusion.log`, `p1_intersect_AB/BA.png` |
