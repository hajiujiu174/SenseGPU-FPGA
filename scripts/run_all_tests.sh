#!/usr/bin/env bash
set -euo pipefail

IVERILOG="${IVERILOG:-/opt/homebrew/bin/iverilog}"
VVP="${VVP:-/opt/homebrew/bin/vvp}"

mkdir -p results

echo "=== 1. Unit tests: 6 graphics core modules ==="
for mod in line_draw model_rom vertex_transform clipper projection screen_clipper; do
  echo "--- Running tb_${mod} ---"
  "$IVERILOG" -g2005 -Wall -o "results/tb_${mod}.vvp" "rtl/graphics/${mod}.v" "sim/unit/tb_${mod}.v"
  "$VVP" "results/tb_${mod}.vvp" | tee "results/tb_${mod}.log"
done

echo "=== 2. Unit tests: display framebuffer & CDC page_swap (assigned to B) ==="
echo "--- Running tb_page_swap ---"
"$IVERILOG" -g2005 -Wall -o results/tb_page_swap.vvp rtl/display/page_swap.v sim/unit/tb_page_swap.v
"$VVP" results/tb_page_swap.vvp | tee results/tb_page_swap.log

echo "--- Running tb_framebuffer ---"
"$IVERILOG" -g2005 -Wall -o results/tb_framebuffer.vvp rtl/display/page_swap.v rtl/display/framebuffer.v sim/unit/tb_framebuffer.v
"$VVP" results/tb_framebuffer.vvp | tee results/tb_framebuffer.log

echo "=== 3. Full P0 wireframe cube & board pipeline ==="
"$IVERILOG" -g2005 -Wall -o results/tb_render_controller.vvp \
  rtl/graphics/model_rom.v \
  rtl/graphics/vertex_transform.v \
  rtl/graphics/clipper.v \
  rtl/graphics/projection.v \
  rtl/graphics/screen_clipper.v \
  rtl/graphics/line_draw.v \
  rtl/graphics/render_controller.v \
  sim/unit/tb_render_controller.v
"$VVP" results/tb_render_controller.vvp | tee results/tb_render_controller.log

python3 scripts/ppm_to_png.py \
  results/frame0_cube_rot25.ppm \
  results/frame1_cube_rot60.ppm \
  results/frame2_cube_nearclip.ppm \
  results/frame3_board_tilt.ppm
python3 scripts/ppm_to_png.py --montage results/wireframe_montage.png \
  results/frame0_cube_rot25.ppm \
  results/frame1_cube_rot60.ppm \
  results/frame2_cube_nearclip.ppm \
  results/frame3_board_tilt.ppm

echo "=== 4. P1 rasterizer + depth_test intersecting triangles ==="
"$IVERILOG" -g2005 -Wall -o results/tb_p1_depth_occlusion.vvp \
  rtl/graphics/rasterizer.v \
  rtl/graphics/depth_test.v \
  sim/unit/tb_p1_depth_occlusion.v
"$VVP" results/tb_p1_depth_occlusion.vvp | tee results/tb_p1_depth_occlusion.log

python3 scripts/ppm_to_png.py results/p1_intersect_AB.ppm results/p1_intersect_BA.ppm

echo "=== ALL 10 GROUP B VERIFICATION SUITES PASSED ==="
