# C 部分交接与验收

本次 C 负责 VGA 扫描、输入与模式控制、原生游戏、BLE、数码管和最终顶层集成。A 的采集/姿态/HUD 与 B 的渲染/帧缓存/换页继续保留各自模块。入口为 `rtl/top/system_top.v`，目标为 Nexys A7-100T、XC7A100TCSG324-1。

2026-12-04 更新：当前顶层启用实体渲染、深度遮挡、FPGA 边缘平滑、完整倾角和空气墙，并支持 USB/网线采集最终数字像素。使用及最新验收见 [渲染与操控优化说明](../本地渲染与操控整改说明.md) 与 [当前验证记录](../本地整改验证记录.json)。下文原有 BLE 帧、接口单位和状态编号继续有效。

## 范围和接口

- 系统时钟 100 MHz，MMCM 输出 **25.000 MHz** 像素时钟。640/16/96/48、480/10/2/33，HS/VS 低有效，约 59.52 Hz。以 V1.1 冻结方案的 25 MHz 为准。
- A 的 `roll/pitch` 保持 signed16、1/128°，`game_x/game_y` 保持 signed16、1/4096g。C 在 `update` 时锁存整组数据并增加 `sample_id/sample_ms`，不从不同样本拼接姿态。
- B 帧缓存实际接口为 `rd_addr/rd_data`，无 `rd_en/rd_valid`。C 使用 2×2 放大；读缓存和 HUD 共两级流水，对齐 RGB、DE、HS、VS。
- `vblank_start` 是像素域 `(x,y)=(0,480)` 的单拍脉冲；使用 B 原有 page_swap 握手，帧完成后等待换页，首帧完成前输出黑底。
- HUD 稳定数据邮箱继续使用 `scripts/hud_cdc.tcl` 的 max-delay/bus-skew 约束；没有对两个时钟域整体设 false path。
- 场景适配器在一帧启动时锁存模式、姿态、视角和球位置。切换页面时取消未完成的渲染，完成页仍由原换页握手管理。
- 顶层启用 `scene_renderer #(.SOLID(1))`，使用实体网格、快速三角形扫描及 B 的 16 位逆深度测试。B 的原线框模块、原 P1 扫描器与测试保留；显示页以 RGB444 分块保存，边缘平滑完成后才允许垂直消隐换页。默认参考模块配置继续保留。
- A 的默认准静态配置保留；整机显式启用 `RESPONSIVE=1`，移除交互姿态的 ±45° 门限。显示自适应平滑独立于游戏重力输入，不修改对外数据单位。

为满足整机 100 MHz，顶点变换、三维裁剪、投影、屏幕裁剪和场景变换拆分了计算阶段。外部 valid/ready、数值格式、舍入和背压规则保留；接收端应等待握手，不应依赖内部固定周期数。CORDIC 新增默认关闭的 `OUTPUT_PIPELINE` 参数，A 使用默认配置；C 的姿态矩阵实例启用额外一拍输出舍入。模型 ROM 的选择 3 增加八面体球，原模型选择保留。

## 本地操作

| 操作 | 作用 |
| --- | --- |
| SW[1:0]=0/1/2/3 | TWIN / GAME / MONITOR / RENDER；拨动本地页面开关重新取得模式控制权 |
| SW2 | ON 允许 BLE 修改模式、视角、标定、游戏与阈值；查询和 PING 不受此开关限制 |
| 中键短按并释放 | GAME 开始/暂停/继续，具体状态由模式控制器处理 |
| 中键长按 1 秒 | 在姿态有效且允许标定时发出标定请求，不再补发短按 |
| SW3=OFF，左右键 | 调整手动视角；SW4 选择 pitch，否则 yaw |
| SW3=ON，上下键 | 选择温度触发/温度恢复/湿度触发/湿度恢复四个参数 |
| SW3=ON，左右键 | 每次调整 1°C 或 1%RH，经 A 的合法性检查后生效 |
| SW14 | 保留显示开关状态；2026-12-08 修订后不再绕过 RN4871 硬件流控 |
| SW15 | 原始 USB-UART↔BLE 诊断，暂停业务协议；正常运行必须 OFF |

LED15 表示 SW15，LED14 表示 SW14，**LED13 表示 SW2**。其他 LED 显示状态而非同号开关：LED12 越界、11 协议错误、10 UART 溢出、9 协议在线、8～6 游戏状态，5～0 为 A 的低六位标志。正常 BLE 远程联调应为 LED15 灭、LED14 灭、LED13 亮。

数码管 GAME 页显示计时，其他页面轮换环境温度、湿度和板温；编辑状态显示选定阈值。缺失字段显示横线。

游戏采用 Q12 世界坐标、100 Hz 更新、4 子步和半径 614 的圆形球碰 AABB 墙。速度上限 205，包含死区、阻尼、轴向回退和碰撞计数。关卡是四边界加三道交替开口的蛇形墙；终点需保持低速 30 个 tick，胜利只发布一次成绩。无效姿态、离开游戏或远程心跳失效会暂停；有效姿态恢复后仍需手动继续。

## Pmod BLE 接线

Pmod BLE 使用 JC **双排**接口。不要只约束上排 UART 后让下排复位脚浮空。

| 信号 | Pmod / FPGA 引脚 | 方向 |
| --- | --- | --- |
| BLE_TXD | JC2 / F6 | FPGA → 模块 RX |
| BLE_RXD | JC3 / J2 | FPGA ← 模块 TX |
| BLE_RTS_N | JC1 / K1 | FPGA 输入，低有效发送许可，始终参与 UART 握手 |
| BLE_CTS_N | JC4 / G6 | FPGA 输出，接收 FIFO 达到 64 字节时拉高，预留在途数据空间 |
| BLE_RESET_N | JC8 / J3 | FPGA 输出，正常运行释放为高 |
| BLE_CONFIG_N | JC9 / J4 | FPGA 输出，固定高 |

实测 RN4871 固件 V1.18.3，UART 115200、8N1。原始诊断镜像已完成电脑→模块→手机和手机→模块→电脑双向收发；该结果与最终业务协议验收分别记录。

服务 UUID：`49535343-fe7d-4ae5-8fa9-9fafd205e455`。

上行通知/指示：`49535343-1e4d-4bd9-ba61-23c647249616`；下行写入：`49535343-8841-43f4-a8d4-ecbe34729bb3`。手机需先连接、发现服务并开启上行 CCCD；本次自动验收使用 **Indications（CCCD=0200）**。收到的分片先按顺序拼接再解析帧，不能假定一次通知就是一帧。订阅期间可能先收到已经排队的遥测，再收到命令 ACK，应按 TYPE/SEQ 分流。

RN4871 诊断时 SW15 打开，115200、8N1；UART 静默至少 100 ms 后发送 `$$$`，等待 `CMD>`。`D` 读取配置，`A` 启动广播，`---` 退出至透明数据模式，随后关闭 SW15。参数与命令见 [Microchip 用户指南](https://ww1.microchip.com/downloads/en/DeviceDoc/RN4870-71-Bluetooth-Low-Energy-Module-User-Guide-DS50002466C.pdf)。本次也验证了重新 JTAG 加载后无需再次发送 A 即能连接；手机遇到旧 GATT 缓存导致 CCCD 写失败时，先刷新该设备缓存再发现服务。

## BLE V1 业务

帧：`A5 5A VER TYPE SEQ LEN PAYLOAD CRC_LO CRC_HI`，VER=1，负载最多 48 字节。CRC16/CCITT-FALSE 从 VER 开始计算，poly=0x1021、init=0xFFFF。

| TYPE | 请求负载 / 响应 |
| --- | --- |
| 01 HELLO | 空；84 返回版本 u8、能力 u16、会话 u32 |
| 02 STATUS | 空；81 返回下面的 19 字节快照 |
| 10 SET_MODE | u8，0～3 |
| 11 CALIBRATE | 空；姿态未准备好、冻结、标定中或正在游戏时返回 BUSY |
| 12 SET_VIEW | yaw i16、pitch i16，单位 0.01°，范围 ±180° / ±45° |
| 13 GAME | u8：0 暂停、1 继续、2 重开 |
| 14 SET_LIMIT | 温度触发 i16、温度恢复 i16、湿度触发 u16、湿度恢复 u16；单位 0.01；等 A 接受后才 ACK |
| 15 SUBSCRIBE | u8：0 / 1 / 5 / 10 Hz；遥测不代替心跳 |
| 16 PING | 4 字节原样回显，并刷新 3 秒心跳 |
| 17 PHONE_INPUT | action u8、x i16、y i16（Q12，±4096）；0 释放、1 更新、2 明确接管 |
| 80 ACK | 原请求 TYPE u8、结果 u8：0 OK / 1 BAD / 2 BUSY / 3 DENIED |
| 82 RESULT | 关卡 u16、用时 u32、碰撞 u16、结果 u8、成绩 ID u32；本实现关卡号 0，结果 1 为胜利 |
| 83 EVENT | 事件 u8、BLE flags u16、时间 ms u32 |

所有多字节字段小端。STATUS 顺序：ms u32、mode u8、flags u16、roll i16、pitch i16、环境温度 i16、湿度 u16、板温 i16、FPS u16。角度/温湿度/FPS 均为实际值×100。BLE flags 0～5 来自 A，6 为协议在线，7 为远程授权；A 的故障位不直接照搬到 BLE flags。

2026-12-08 手机扩展：HELLO 能力 bit4 表示支持手机姿态；STATUS flags bit8 为手机接管、bit9 为手机输入有效。0x17 的 action=2 仅由显式启用操作发送，普通更新使用 action=1；本地接管、撤销授权或离开 GAME 后普通更新返回 BUSY。新姿态 400 ms 未到达即暂停，缓存重放不能续期；恢复姿态后需手动继续。手机有效时不受板载姿态失效打断。完整 Android 源码、操作和保护说明见 [手机使用说明](../phone/使用说明.txt)。

HELLO 建会话；3 秒未收到新的 PING 则离线、取消订阅并暂停远程发起的游戏。重复请求按 8 项/1 秒缓存去重，同 SEQ 不同内容返回 BAD；重发应保持整个请求一致。配置请求等待 A 的 accepted/rejected，最多 10 ms。成绩队列 4 项，事件槽合并最新事件并统计丢失数。UART RX FIFO 128 字节，错误/溢出使解析器重新寻找帧头。

```powershell
python ./scripts/ble_frames.py hello
# A55A0101000044C5
python ./scripts/ble_frames.py status --seq 1
# A55A0102010025AF
python ./scripts/ble_frames.py decode A55A...
```

自动手机测试可使用 nRF Connect 的官方 [Automated tests](https://github.com/NordicSemiconductor/Android-nRF-Connect/tree/master/documentation/Automated%20tests) XML 格式。`scripts/make-ble-smoke.py` 生成测试，`scripts/run-phone-ble-test.ps1` 通过 ADB 启动并取回结果。Address 由使用者提供，不在源码固定手机或模块地址；结果存放于本地 `build/phone-ble/`。测试中会话号等动态字段以日志警告方式采集，不能把所有 WARNING 一律解释成通过；应另行拼接 STATUS 分片并核对 CRC。

```powershell
python ./scripts/make-ble-smoke.py ./build/phone-ble/smoke.xml --control --telemetry
# 将下面地址替换为实际模块地址，ADB 不在 PATH 时追加 -Adb 参数。
pwsh -File ./scripts/run-phone-ble-test.ps1 -Address 'AA:BB:CC:DD:EE:FF' -TestFile ./build/phone-ble/smoke.xml
python ./scripts/check-ble-smoke.py ./build/phone-ble/smoke_result.txt --control
```

生成器默认使用指示，`--notify` 可选通知。nRF Connect 自动脚本逐个等待通知时可能漏掉紧随到达的第二片；严格检查器会拒绝缺片，不能将只读到尾片的 WARNING 当成 STATUS 成功。`--telemetry` 收集 10 个完整的 10 Hz 状态帧，逐帧校验 CRC 并检查设备时间戳间隔。Android 16 结果文件使用独立 UID，启动器仅对本测试专用目录设置组继承权限，以便读取 App 生成的结果，不修改手机系统调试权限。

`sim/hardware/ble_calibration.xml` 为标定实测用例：先切到 TWIN，保持开发板水平静止，并开启 SW2。它会改变本次上电的零偏；分别检查启动 ACK、完成事件和后续 STATUS，角度恢复有效另由后续遥测确认。

## 复现

使用 PowerShell 7、Vivado 2024.2。以下操作只加载易失 JTAG 镜像，不擦除启动 Flash。

```powershell
pwsh -File ./scripts/sim-c.ps1 -All
pwsh -File ./scripts/sim-step1.ps1
pwsh -File ./scripts/run-system.ps1 -Action Build
pwsh -File ./scripts/run-system.ps1 -Action Load
```

Vivado 路径可通过 `-VivadoRoot` 设置；若系统需要已有的兼容启动器，使用 `-VivadoExecutable` 或环境变量 `SENSEGPU_VIVADO_EXE` 指定。整机构建检查布线后的 setup/hold 后才生成 bitstream，加载脚本也检查时序报告。

## 验收边界

- 之前的 VGA 彩条已由用户现场确认稳定显示；Flash 旧程序已按用户授权备份、擦除并校验，此后不再重复擦除。
- 用户当前暂时没有可用显示器/线缆，因此**整机 TWIN、GAME、HUD 的实物画面待补验**。仿真渲染图只能证明仿真输出，不作为实拍。
- Neverball 仅作玩法研究，未复制其源码或素材，不宣称移植完整 Neverball。
- 最终仿真、时序和业务协议结果见 [C 整机验收记录](C整机验收记录.md)；未实测项目不得标成已通过。
