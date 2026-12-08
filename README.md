# SenseGPU-FPGA

基于 Digilent Nexys A7（Artix-7 XC7A100T）的自主三维图形渲染引擎、双轴倾斜数字孪生（TWIN）与原生三维重力迷宫（GAME）系统。

## Android 手机陀螺仪控制（2026-12-08）

新增简体中文 Android BLE 控制 App，支持手机融合姿态操控小球、姿态归零、灵敏度与方向反转，以及模式、视角、开始/暂停/重开和开发板校准。操作与协议扩展见 [手机使用说明](phone/使用说明.txt)，源码在 `phone/src/`，构建入口为 `phone/build.ps1`，APK 输出到本地 `build/phone-app/`。

手机输入具有 400 ms 数据有效期，普通姿态更新不能在本地接管后自动抢回控制；恢复输入需要手动继续。启用手机控制后，游戏输入有效性来自手机，而非板载倾角。新增集成仿真 `sim/integration/tb_phone_control.v` 覆盖移动、超时、重放、本地接管、授权撤销和会话重建。实板状态与当前镜像的资源/时序见 [手机控制验证摘要](results/phone_validation_20261208.json) 与 [FPGA 通关画面](results/phone_fpga_win_20261208.png)；完整原始日志保留在本地 `build/phone-control-verification/`，下方历史验收数值不代表本次新镜像。

App 1.4 支持一键连接、记忆目标、断线恢复、成绩会话过滤、方向默认修正与保存；手机同时控制小球和迷宫姿态。整机始终使用 RN4871 RTS/CTS 流控，模块特性位为 `8080`。板端 WNS +0.093 ns、WHS +0.015 ns，所有可布线网络完成，LUT 14909、FF 15331、RAMB36 130、RAMB18 1、DSP 69。启用流控后已观察 141 秒手机倾角更新，共 1182 条，0 CRC 错误、0 超时、0 异常命令回传；用户确认迷宫转动、连接稳定。最终 App 1.4 另已现场完成游戏，手机结果 12.53 秒与 VGA WIN 画面一致。

## 整机优化与实板预览（2026-12-04）

当前顶层启用实体地板/墙体、62 顶点/120 三角形小球、16 位逆深度遮挡、FPGA 边缘平滑和约 59.5 FPS 的网线实板预览。游戏保留低速位移余数，支持完整重力倾角与棋盘随动，外围空气墙阻止小球越界；显示姿态使用自适应平滑抑制手持晃动，球的实时重力控制路径独立。

最新镜像已实板下载，100 MHz 布线余量 WNS +0.203 ns、WHS +0.013 ns，网线采集约 59.5 FPS。当前版本 8 组重点回归及附加姿态流水测试通过；前一完整倾角版本已由用户确认超过 45° 跟随正常、小球未越界。手持平滑版的主观手感仍待用户反馈，不宣称全部物理验收完成。

说明与边界见 [渲染和操控优化](本地渲染与操控整改说明.md)、[机器可读验证记录](本地整改验证记录.json)；[真实 FPGA 采集帧](results/handheld_fpga_20261204.png)和[验证摘要](results/handheld_validation_20261204.txt)随源码保存。完整构建目录、抓图目录和本机依赖缓存不提交。

### 无 VGA 显示器时使用

需要 PowerShell 7、Vivado 2024.2、带 Tk 的 Python 3 及 pyserial 3.5。网线连接开发板 ETHERNET 与电脑有线网口，USB 连接 PROG/UART 并供电。

```powershell
python -m pip install -r ./tools/requirements-preview.txt
pwsh -File ./scripts/run-system.ps1 -Action Build
pwsh -File ./scripts/start-ethernet-preview.ps1 -LoadBoard
```

Vivado 不在默认路径时，先为 `run-system.ps1` 指定 `-VivadoRoot` 完成 Build/Load，再运行预览脚本。加载只写 FPGA 易失配置，断电后需重新下载。网卡名称不是“以太网”时传入 `-AdapterName`；Python 路径可传入 `-PythonExecutable`。完整操作见 [网线预览说明](网线预览说明.md)，USB 备用方式见 [USB 预览说明](USB预览说明.md)。

## C 部分：整机集成、游戏与 BLE

整机入口为 `rtl/top/system_top.v`，接入 A 感知/HUD、B 双缓冲/换页和逆深度模块，并加入实体扫描适配、本地模式控制、100 Hz 蛇形迷宫、UART/BLE 协议与数码管。操作、接线、业务帧和复现流程见 [C 部分交接](docs/C部分交接.md)，先后顺序见 [C 方案开发与验收顺序](docs/C方案开发与验收顺序.md)。B 的原线框与 P1 扫描器保留为独立参考路径，整机实体路径使用快速扫描器与 B 的深度测试。

2026-12-03 线框基线的 42 项回归、布线和手机 BLE 业务实测保留于 [C 整机验收记录](docs/C整机验收记录.md)。其中 WNS +0.513 ns、WHS +0.020 ns 属于旧线框镜像，当前实体版本以本页上方的新记录为准。

```powershell
pwsh -File ./scripts/sim-c.ps1 -All
pwsh -File ./scripts/run-system.ps1 -Action Build
pwsh -File ./scripts/run-system.ps1 -Action Load
```

USB/网线已经采集并显示实板最终数字像素，包括 TWIN、GAME 和 HUD。VGA 模拟电平、显示器兼容性等仍需独立现场验收；数字采集不能代替这些检查。

### VGA 彩条基线

独立基线包含100 MHz/25 MHz时钟与双域复位、640×480 VGA扫描和八色竖彩条。三帧逐像素XSim验证及综合布线通过，用户现场确认彩条稳定显示。详细结果、引脚与复现命令见 [C步骤1验收](docs/C步骤1_VGA彩条验收.md)。

```powershell
# 使用PowerShell 7；Vivado默认位置可通过 -VivadoRoot 修改
pwsh -File ./scripts/sim-step1.ps1
pwsh -File ./scripts/run-step1-vivado.ps1 -Action Build
pwsh -File ./scripts/run-step1-vivado.ps1 -Action Load
```

`Load` 仅通过JTAG加载，断电后需重新下载。Flash备份与构建产物保留在本地 `build/`，不随源码提交。`EraseAndLoad` 会擦除整片启动Flash，仅用于已获授权的清理操作，正常下载使用 `Load`。

## Group B 模块基线（三维渲染与图形存储）

按三人最新分工（2026-12-02 调整版），Group B 负责三维计算管线、双页帧缓存、跨域换页握手及 P1 实体光栅化与深度测试。所有模块均使用可综合 Verilog-2001 编写，通过 `iverilog -g2005 -Wall` **0 警告编译**与 **10/10 独立自检仿真**。

### 目录结构

```text
SenseGPU-FPGA/
├── rtl/
│   ├── graphics/      # model_rom, vertex_transform, clipper, projection,
│   │                  # screen_clipper, line_draw, render_controller,
│   │                  # rasterizer, depth_test
│   └── display/       # framebuffer, page_swap
├── sim/unit/          # 各模块独立自检 Testbench (tb_*.v)
├── scripts/           # run_all_tests.sh 一键回归脚本 & ppm_to_png.py
├── docs/              # interface_group_B.md (A/B/C 冻结接口规范)
└── results/           # 实测仿真日志 (*.log) 与渲染验收图 (*.png)
```

### 快速复现仿真与出图

```bash
./scripts/run_all_tests.sh
```

依赖：`iverilog` / `vvp`（Icarus Verilog）与 `python3`（无第三方库依赖）。

### 验收图像预览

- 线框四帧总览（25°/60° 立方体旋转、跨近裁剪面裁剪、开发板模型）：`results/wireframe_montage.png`
- P1 双交叉三角形互换顺序深度遮挡一致性：`results/p1_intersect_AB.png` 与 `results/p1_intersect_BA.png`

详细 A/B/C 接口定义见 [docs/interface_group_B.md](docs/interface_group_B.md)、[docs/A部分交接.md](docs/A部分交接.md) 与 [docs/SenseGPU-FPGA_开发方案（无音频版）_V1.1_接口冻结.md](docs/SenseGPU-FPGA_开发方案（无音频版）_V1.1_接口冻结.md)。

## A 部分：感知、状态、数学与 HUD

[A 部分交接](docs/A部分交接.md)记录接口、时序、CDC 约束与复验命令；整机接口见 [V1.1 冻结方案](docs/SenseGPU-FPGA_开发方案（无音频版）_V1.1_接口冻结.md)。

本工程实现《SenseGPU-FPGA（无音频版）》中的感知与状态。以 Nexys A7-100T 的 100 MHz 系统时钟运行，板载 ADXL362 通过 SPI 读出 XYZ，外接 Pmod HYGRO 和板载 ADT7420 分别使用独立的开漏 I²C 总线。角度估计、低通、环境阈值和状态快照都在 FPGA 内完成。

### 给 B、C 的 RTL 接口

集成入口是 [rtl/sense_a.v](rtl/sense_a.v)。各模块统一使用 `clk_sys`，高有效同步复位 `rst`。相邻时钟可以各有一次更新，接收方每个 `update=1` 的时钟沿读取整组端口。快照可能因新样本、角度结果或状态变化更新。

| 端口 | 格式与用法 |
| --- | --- |
| `raw_x/raw_y/raw_z` | signed16，芯片原始轴，标称 1 mg/count。供六面静置记录和排查。 |
| `roll/pitch` | signed16，每单位 1/128°。模型约定 `R = Ry(pitch) × Rx(roll)`。 |
| `game_x/game_y` | signed16，每单位 1/4096g，输出为滤波后板面加速度的反向分量，限幅到 ±1g。游戏死区和满量程映射由 C 实现。 |
| `env_temp/board_temp` | signed16，每单位 0.01°C，分别来自 HYGRO 和 ADT7420。 |
| `env_rh` | unsigned16，每单位 0.01%RH。 |
| `cfg_write` | 一拍写入四个阈值，温度有符号、湿度无符号。温度允许 −40～125°C，湿度允许 0～100%RH，且恢复值必须小于触发值。通过 `cfg_accepted/cfg_rejected` 确认结果。生效阈值由 `temp_high/temp_clear/rh_high/rh_clear` 发布。 |
| `calibrate` | 一拍触发水平零偏标定。默认采集 100 个样本，保留 Z 轴的 +1g。标定期间姿态无效，失败保留上次标定。 |

| flags 位 | 含义 |
| --- | --- |
| 0 / 1 / 2 | 原始 XYZ 有效 / 姿态有效 / 冻结。冻结时保留最后一次角度和游戏输入，超时清除两者。 |
| 3 / 4 / 5 | 环境有效 / 环境报警 / 板温有效。 |
| 6 / 7 / 8 | ADXL362 / HYGRO / ADT7420 故障。 |
| 9 / 10 | 环境 / 板温超过 3 秒未收到新数据。 |
| 11 / 12 | 正在标定 / 至少完成过一次标定。 |
| 13 / 14 / 15 | 标定完成事件 / 标定失败事件 / 保留 0。 |

无效数据字段清零。HUD 和 BLE 应同时检查有效位，显示缺失状态。上表为 A 的快照位定义，C 应按方案第 9 节重组 BLE V1 标志，并将角度转换成 0.01°。

B 可单独实例化 [rtl/cordic.v](rtl/cordic.v)。`rotate=1` 输入 signed16 角度（1/128°），返回 signed18 的 `cos_value/sin_value`（1/65536）。`rotate=0` 接收 signed17 向量，返回 `atan_angle`。请求和结果均用 valid/ready 握手，背压期间结果保持。

| 联调输入 | 预期 |
| --- | --- |
| 板坐标滤波结果 `(0,0,4096)` | `roll=0, pitch=0, game_x=0, game_y=0` |
| `(0,2048,3547)` | `roll≈3840, pitch≈0, game_y=-2048` |
| `(2048,0,3547)` | `roll≈0, pitch≈-3840, game_x=-2048` |
| 水平姿态有效后突然改变加速度 | 保留旧角度和游戏输入，冻结位置 1。输入重新稳定后恢复更新。 |
| HYGRO 原始码 `8000:C000`、ADT7420 原始码 `0C80` | 环境 42.50°C、75.00%RH，板温 25.00°C。持续三次越限后触发报警。 |

### 阅读代码

- 采集链路从 `adxl362_driver.v` 开始。它检查设备 ID，配置 ±2g、100 Hz，轮询 DATA_READY，再用一次 SPI 事务读出连续六字节。
- 姿态链路经过 `accel_calib.v`、`accel_filter.v`、`motion_guard.v` 和 `tilt_estimator.v`。A 默认配置用连续 50 个样本判定准静态，冻结期限为 1 秒，范围为正面朝上、双角 ±45°。当前整机显式启用 `RESPONSIVE=1` 的交互配置，支持完整重力倾角，保留传感器、重力范围和失效检查。
- 环境链路由两个 I²C 实例并行运行。HYGRO 触发后等待转换再读 4 字节，ADT7420 配置为 16 位连续转换。两个驱动分别重试并报告故障。环境报警默认温度 ≥35°C 或湿度 ≥80%RH，恢复条件是温度 ≤33°C 且湿度 ≤75%RH，进入和退出各需连续三个有效样本。
- `state_snapshot.v` 用同一组寄存器发布字段。仿真入口 `sim/tb_sense_a.v` 从三路总线模型走到状态输出。独立验收板级顶层在 `board/sense_a_demo.v`，串口发送器沿用本机已有 `demo3` 工程的 `uart_tx.v`。

### 仿真与构建

在 Windows PowerShell 的工程根目录运行以下命令。工具不在 PATH 时，给脚本传入 Vivado 的版本目录，例如安装末级目录 `Vivado/2024.2`。

```powershell
./scripts/sim.ps1
./scripts/build.ps1
# 或者显式指定 Vivado 版本目录
./scripts/sim.ps1 -VivadoRoot 'D:/path/to/Vivado/2024.2'
./scripts/build.ps1 -VivadoRoot 'D:/path/to/Vivado/2024.2'
```

仿真日志在 `build/sim/`。板级脚本检查布线后 setup 和 hold，随后输出 `build/vivado/sense_a_demo.bit`。同目录还有时序、资源和 DRC 报告。

### Nexys A7-100T 独立验收

板级约束按 100T 编写。板载传感器无需接线。Pmod HYGRO 采用 **JB 上排**，断电确认排针的针 1 及上拉跳帽后，按 JB3→SCL、JB4↔SDA、JB5→GND、JB6→3.3V 核对连接。JTAG 下载示例 bitstream 后，USB 串口设为 115200、8N1。每秒约 10 行，每行 60 个十六进制字符，按四字符分为 15 个字，顺序为：

```text
flags raw_x raw_y raw_z roll pitch game_x game_y env_temp env_rh board_temp temp_high temp_clear rh_high rh_clear
```

LED0～5 对应 flags 0～5，LED6 表示正在标定，LED7 表示至少完成过一次标定。开发板水平静置时按 BTNC 触发标定。先记录六面静置的原始 XYZ，再实测单轴正负角。X/Y 的轴向沿用已有工程，Z 轴取反作为待验证的初始设置。当前映射为 `(-Y,-X,-Z)`，可通过 `MAP_X/MAP_Y/MAP_Z` 调整。物理方向、实测角度误差、动态响应和传感器实际电气状态需上板确认。

### 硬件参考

- [Nexys A7 参考手册](https://digilent.com/reference/_media/reference/programmable-logic/nexys-a7/nexys-a7_rm.pdf)
- [Nexys A7-100T 官方引脚约束](https://github.com/Digilent/digilent-xdc/blob/master/Nexys-A7-100T-Master.xdc)
- [Pmod HYGRO 参考手册](https://digilent.com/reference/_media/reference/pmod/pmodhygro/pmod-hygro-rm.pdf)
- [ADXL362 数据手册](https://www.analog.com/media/en/technical-documentation/data-sheets/ADXL362.pdf)
- [HDC1080 数据手册](https://www.ti.com/lit/ds/symlink/hdc1080.pdf)
- [ADT7420 数据手册](https://www.analog.com/media/en/technical-documentation/data-sheets/adt7420.pdf)
