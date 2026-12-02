# SenseGPU-FPGA · A 部分交接

日期为 2026年12月2日。A 交付感知、状态、定点数学和 HUD。B 接收姿态与数学接口，维护三维渲染、帧缓存和换页。C 维护游戏、VGA 扫描、最终 RGB444 输出、BLE、板级配置和系统顶层。数值和系统交接以 [V1.1 开发方案](SenseGPU-FPGA_开发方案（无音频版）_V1.1_接口冻结.md) 为准。

## B 接入姿态与数学

- 从 C 保存的 `sense_a` 快照取 `flags[1]` 的姿态有效位和 `flags[2]` 的动态冻结位。在帧启动时锁存成对的 `roll/pitch`，均为 signed16、1/128°。冻结时继续使用保存的同一姿态，失效时按页面策略显示状态。
- 实例化 [cordic.v](../rtl/cordic.v) 生成正余弦。将 `rotate` 置 1，传入角度，输出 signed18，每单位 2⁻¹⁶。一次最多一个在途请求，输入和输出各自使用 valid/ready。A、B 各自实例化。
- 首轮联调可使用水平 `(roll,pitch)=(0,0)`、正 roll `(3840,0)`、负 pitch `(0,-3840)`。这分别对应水平、+30° roll、−30° pitch。实物方向验收仍需单轴测试。

## C 接入感知和 HUD

| 边界 | 连接与时序 |
|---|---|
| 感知 | 实例化 [sense_a.v](../rtl/sense_a.v)。在 `update` 为高的系统时钟沿同时锁存状态，附加系统时间与序号。环境温度和板温为 signed16、0.01°C，相对湿度为 unsigned16、0.01%RH。阈值配置及 16 位状态位详见 V1.1 §8.3。 |
| 游戏 | `game_x/game_y` 为 signed16、每单位 1/4096g，限幅到 ±4096。C 做游戏死区、满量程映射与失效处理，在 100 Hz 物理 tick 读取同一份快照。 |
| HUD 系统域 | [hud_overlay.v](../rtl/hud_overlay.v) 接 100 MHz 的 `clk_sys`、高有效同步 `rst`，以及最新 `flags[15:0]`、`env_temp/board_temp[s16]`、`env_rh[u16]`、`mode[u2]`、`scene_state[u3]`、`scene_time_ms[u32]`、`render_fps_centi[u16]`。保持快照字段同沿一致。标定事件 bit 13/14 传一拍，接收方 HUD 会保留传递中遇到的最新事件。 |
| HUD 像素域 | 接 25 MHz 的 `clk_pix`、高有效同步 `rst_pix`、原扫描在 x=0/y=480 的单拍 `vblank_start`；`hud_x/hud_y[u10]`、`hud_base_rgb[15:0]`、`hud_de/hud_hs/hud_vs` 先对齐到帧缓存读数据。 |
| HUD 输出 | `hud_rgb[15:0]` 和 `hud_de_o/hud_hs_o/hud_vs_o` 固定增加一拍。字形之外透传底图，消隐像素输出黑。C 将 RGB565 转为 RGB444，再与延迟后的 HS、VS 同步输出。 |
| 双域复位 | 任一域重启时，C 一起复位两域，分别保持到各自时钟至少采到一个有效复位沿，再分域同步释放。像素域应等时钟锁定。 |
| 物理连接 | 目标 Nexys A7-100T。HYGRO 位于 JB 并已有温湿度实测；BLE 位于 JC，UART、流控与 GATT 由 C 验证。 |

整机综合后，布线前应为 HUD 实例应用 [hud_cdc.tcl](../scripts/hud_cdc.tcl) 的约束，以下假设实例名为 `u_hud`。

```tcl
source scripts/hud_cdc.tcl
constrain_hud_cdc u_hud
```

脚本仅把两个 toggle 同步器的第一级采样端点设为 false path，状态总线使用 10 ns 最大数据路径延迟及偏斜约束。保持寄存器在应答返回前不变。若整机使用全域时钟分组或全域 false path，须调整例外，保留这条总线的约束。运行 `report_cdc -details`、`report_bus_skew` 和 `report_timing_summary` 核对，包括稳定数据邮箱。路径层次变化时脚本会报告找不到端点。

## 对接仓库中已有的 B 部分

[B 的接口说明](interface_group_B.md) 与现有 RTL 保留各自命名。整机 C 顶层对齐 V1.1 时，注意以下映射：

- B 的 `framebuffer` 实际端口为 `rd_addr/rd_data`，没有独立读使能或返回有效位。消隐可送地址 0，C 用延迟一拍的 DE 作为读数据有效门控，并在首次合法换页前送黑色底图。像素地址和同步的读延迟按 1 拍接入 HUD，再由 HUD 整体增加 1 拍。
- B 的 `page_swap.vblank_pix` 接 C 的 `vblank_start` 单拍脉冲。B 控制前页和换页应答；HUD 使用同一消隐时机锁存自身显示状态。
- B 文档的 25.175 MHz 是其模块测试基线，V1.1 整机和当前 HUD 验证采用 25.000 MHz。C 用同一个像素时钟驱动 B 读取、扫描和 HUD；集成时须重测显示时序。
- C 可用 B 的 `swap_count_sys` 计算 FPS。每秒取完成换页计数的无符号增量，乘 100 后按 u16 饱和，提供 `render_fps_centi`。

## HUD 显示与快照

HUD 在 640×480 扫描画面的左上角绘制四行 ASCII 字形，起点为 (16,16)，每格 16×16 像素。字形以透明方式叠加，显示模式、游戏状态、环境温湿度、板温、姿态状态、校准状态、环境状态、游戏用时和渲染 FPS。无效量使用短横线，冻结显示 HOLD，环境报警显示 ALARM，过期显示 STALE。标定事件从消隐切入后保留 60 帧。已成功标定时，`flags[12]` 还能持续显示 DONE。游戏用时以秒显示，舍弃不足 0.01 s 的部分，显示范围封顶 9999.99 s。

系统域通过请求/应答邮箱传整组字段。像素域把数值格式化为十进制并暂存，只有垂直消隐会换入显示快照。因此新数据可能等到下一次消隐，当前帧不会混用旧值和新值。

## 复验

在 Windows PowerShell 从工程根目录执行。Vivado 已在 PATH 时可省略 `-VivadoRoot`。

```powershell
./scripts/sim.ps1 -VivadoRoot 'D:/path/to/Vivado/2024.2'
./scripts/verify-hud.ps1 -VivadoRoot 'D:/path/to/Vivado/2024.2'
```

[tb_hud_overlay.v](../sim/tb_hud_overlay.v) 使用相位错开的两个时钟，覆盖透明透传与固定一拍、消隐黑色、字形及颜色、跨域在途保持、消隐整组切换、失效与报警、标定事件及复位。完整回归同时覆盖 A 的原有感知与数学测试。独立 Vivado 检查以 100 MHz 和 25 MHz 对 HUD 综合与布线，报告和检查点输出至 `build/hud/`；XSim 日志在 `build/sim/`。HUD 的实机画面和与 B、C 的整机联调留待后续。

## 验证记录

| 验证 | 结果 |
|---|---|
| 合并后的 A 回归 | Vivado XSim 2024.2，16/16 通过。含 A 原有 14 项、HUD 单元测试，以及 [B 帧缓存到 HUD 的联验](../sim/integration/tb_hud_fb_bridge.v)。联验使用 B 主分支的 framebuffer，覆盖 2×2 地址映射、读出像素到 HUD 的两级流水、字形覆盖及 RGB/DE/HS/VS 对齐。仓库存在 B 的 framebuffer 时脚本自动纳入该项。 |
| HUD 独立布线 | Artix-7 xc7a100tcsg324-1，100 MHz 系统域、25 MHz 像素域。通过 [寄存器驱动与负载验证夹具](../sim/synth/hud_timing_harness.v)，WNS +4.149 ns、WHS +0.098 ns。夹具外部端口未做板级 I/O 时序验收。 |
| 邮箱 CDC | 两条 toggle 同步链由 Vivado 识别为带 ASYNC_REG 的双触发器同步。112 条 CDC-1 均核对为 held → ingress 的同位数据路径，受稳定邮箱握手、10 ns 最大延迟及偏斜约束。布线后实际最大偏斜 1.274 ns，偏斜余量 +8.726 ns。 |
