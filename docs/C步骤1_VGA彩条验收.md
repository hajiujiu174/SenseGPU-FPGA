# C步骤1：时钟、复位与VGA彩条

日期：2026年12月2日。基于A/B现有交付实现，并在发布前对齐主分支 `1da2f60`。

## 实现

- `rtl/top/clock_reset.v`：100 MHz输入，MMCM的VCO为800 MHz，输出25 MHz；两域异步置位、三级同步释放复位，失锁时共同复位。
- `rtl/display/vga_timing.v`：640/16/96/48水平参数，480/10/2/33垂直参数；HS/VS低有效；原扫描x=0、y=480提供单拍消隐开始信号。
- `rtl/top/vga_step1_top.v`：白、黄、青、绿、品红、红、蓝、黑八条竖彩条，每条80像素；消隐黑色；RGB与HS/VS统一寄存一拍。
- LED0为MMCM锁定，LED1为系统复位已释放，LED2为心跳，约0.67秒切换一次亮灭。
- CPU RESET按钮按下复位，释放后等待MMCM重新锁定；本步骤不占用BTNC、JB或JC。
- 引脚参考Digilent官方Nexys A7-100T Master XDC；本地约束为 `constraints/vga_step1.xdc`。

## 自动验证

`sim/system/tb_vga_step1.v` 使用厂商MMCM仿真模型，逐像素检查三帧，其中第二次复位后检查一帧：

- 像素周期40 ns；每行800拍、每帧525行。
- 每帧307200个活动像素，HS低50400拍，VS低1600拍，消隐开始脉冲一次。
- 每一个活动/消隐像素的RGB、HS、VS对齐。
- 复位双域置位、重新锁定及从帧起点恢复。

XSim 2024.2结果：`PASS tb_vga_step1`，三帧通过。日志为 `build/step1/sim/tb_vga_step1.log`。

Vivado 2024.2综合布线通过：52 LUT、57寄存器、1 MMCM；WNS +2.725 ns、WHS +0.122 ns；DRC 0错误。CDC报告仅两项Info，均为带ASYNC_REG的三级异步复位同步器。MMCM未使用输出的未连接警告已核对。外部VGA路径用10 ns最大路径约束，不代表已测量显示器模拟电气特性。

## 本地复现

在仓库根目录使用PowerShell 7：

```powershell
pwsh -File ./scripts/sim-step1.ps1
pwsh -File ./scripts/run-step1-vivado.ps1 -Action Build
pwsh -File ./scripts/run-step1-vivado.ps1 -Action Load
pwsh -File ./scripts/run-step1-vivado.ps1 -Action Verify
```

脚本默认Vivado位置 `E:/Xilinx/Vivado/2024.2`，可传 `-VivadoRoot`。默认使用厂商可执行文件；若本机需要额外的Vivado启动兼容性修复，可通过 `-VivadoExecutable` 或环境变量 `SENSEGPU_VIVADO_EXE` 指定启动程序，不依赖其他工程目录。

`EraseAndLoad` 操作会先备份Flash，再擦除整个Flash并校验空白，最后通过JTAG加载彩条。它会删除板载启动Flash的全部内容，仅在明确授权后执行。已有备份时不自动覆盖，避免丢失原始备份。

## 硬件结果

目标已识别为Nexys A7-100T，JTAG设备 `xc7a100t_0`。Flash读出厂商ID为01、类型20、容量18，与16 MiB S25FL128S一致；备份为 `build/step1/previous_flash_backup.bin`。

整片Flash擦除成功，工具回报 `Blank Check Operation successful. The part is blank.`，记录见 `build/step1/backup-erase-program-v2.log`。彩条已通过JTAG加载；独立最终检查结果 `FINAL_DONE=1`、`FINAL_CRC_ERROR=0`、`PASS_FINAL_HARDWARE_CONFIGURATION`，见 `build/step1/final-board.log`。

原Flash备份大小16777216字节，SHA-256为 `BF2E177E910541CADFCB4FE6BBF0A8B2389E5EAED5B61DD0BEF0BF31682E4074`。

用户现场确认：VGA显示器已稳定显示彩条。步骤1已完成软件仿真、布线检查、JTAG加载及现场画面确认；尚未进行长时间显示、实测像素频率或物理复位按钮演示。

bitstream：`build/step1/vga_step1.bit`。

SHA-256：`D186770A5B999DC13F885DABB1827709530F35778DCA360BB2835372D202B338`。

本步骤将Flash清空而不写入彩条启动镜像；彩条通过JTAG运行，断电后需要重新下载。原有本地工程文件未删除，备份文件不应上传GitHub。
