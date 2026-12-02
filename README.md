# SenseGPU-FPGA

基于 Digilent Nexys A7（Artix-7 XC7A100T）的自主三维图形渲染引擎、双轴倾斜数字孪生（TWIN）与原生三维重力迷宫（GAME）系统。

## 当前进度：Group B（三维渲染与图形存储）已完成并仿真通过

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

详细 A/B/C 接口定义见 [docs/interface_group_B.md](docs/interface_group_B.md)。
