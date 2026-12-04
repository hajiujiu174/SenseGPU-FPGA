# FPGA 实板 USB 预览

现行固件已加入实体渲染、棋盘随动和边缘平滑，首选网线预览。本文的初次 USB 验证记录保留为历史基线；当前版本的实测状态见 `本地整改验证记录.json`。

本功能最初基于 `c18a327` 在独立工作副本验证，2026-12-04 按用户授权随源码提交。原工作目录及各阶段已验收 bitstream 保留本地。

## 使用

1. 开发板连接 PROG/UART 的 USB 线并开启电源。无需 VGA 线、手机或 BLE 连接。
2. **SW15 必须关闭**，否则 USB 被切换为 RN4871 原始诊断串口。
3. 已下载 USB 预览镜像时，双击 `打开USB预览.cmd`。断电后需要重新下载，双击 `下载并打开USB预览.cmd`。运行启动文件前先关闭已有预览窗口，避免串口占用。
4. 选择开发板串口并连接，当前电脑通常是 COM10。串口使用 1,000,000 baud、8N1。
5. 窗口显示 FPGA 回传像素；可关闭自动刷新、单次抓图、保存截图。截图保存在本目录 `captures/`。

本地操作沿用原程序：SW[1:0]=0 为 TWIN、1 为 GAME，SW3 关闭时左右键调整视角，中键短按开始/暂停，长按 1 秒标定。GAME 胜利后中键重开。

## 画面的来源

FPGA 在最终 VGA RGB 输出处采样，包含场景和 HUD，每 2×2 像素取一个样本得到 320×240 图像。画面压缩、采集和游戏运算都在 FPGA，电脑仅校验、解压和显示；窗口放大为 640×480。

截图 RAM 独立于渲染双缓冲，捕获完整一帧后在 USB 发送期间保持不变，不暂停传感器、游戏、VGA 或渲染。PC 请求一帧、接收完成后再请求下一帧，不把串口速度冒充 VGA 帧率。

本方法能检查实板最终数字像素、HUD 与动态场景，不能验证 VGA 模拟电平、线缆、显示器兼容性或肉眼观察到的扫描时序。

## 本机验证结果（2026-12-03）

- USB 采集单元仿真通过：2×2 采样、截图保持不变、忙时请求处理、连续截图、游程压缩及 CRC；原整机三次换页、传感器、本地游戏/暂停与 BLE HELLO 回归通过。
- 100 MHz 布线通过：WNS +0.079 ns、WHS +0.013 ns；LUT 11380、FF 13262、RAMB36 54、DSP 52。HUD bus-skew 裕量 +8.343 ns。
- 新镜像 JTAG 下载后 DONE=1、CRC_ERROR=0。连续抓到 3 张真实帧，CRC 均通过；TWIN 约 9 KB/帧，USB 实测约 5.3 帧/秒。
- 已在电脑窗口观察 TWIN 的不同姿态、HOLD/OK 切换、真实传感器数值；用户切 GAME 并操作中键后，窗口显示迷宫、小球、终点、PAUSE 与 0.40 秒计时。未声称人工过关或 VGA 电气验收已完成。
- GUI 连接、自动刷新和保存截图已检查；截图在 `captures/`，文件名带实际 FPGA 帧序号。
- 本地 bitstream SHA-256：`E5B9BE64939AE49CA122B69EFF0B0EFEB34F2956D4A6684798AEAE9A392846A4`。
- 当时原工作目录保持干净、GitHub 基线为 `c18a327`。此处为 2026-12-03 历史快照，不代表当前源码版本。

## USB 协议与复现

主机发 ASCII `F`。响应头 16 字节：`SGPU`、版本 u8=1、编码 u8=1、宽 u16、高 u16、序号 u32、保留 u16=0。随后为 `(长度 u16, RGB444 u16)` 的游程，长度为 0 的记录结束，其颜色字段保存 CRC16/CCITT-FALSE（init FFFF、poly 1021），覆盖头和所有非零游程，多字节小端。

```powershell
python ./tools/usb_preview.py --self-test
pwsh -File ./scripts/sim-c.ps1 -Bench tb_usb_frame_preview,tb_system_top
python ./tools/usb_preview.py --port COM10 --frames 3
python ./tools/usb_preview.py --port COM10
```

Python 需要 Tk 和 pyserial 3.5；可运行 `python -m pip install -r tools/requirements-preview.txt`。测试机的 pyserial 缓存在 `tools/_vendor/`，缓存不提交。所有完整抓图与构建文件留在本地。
