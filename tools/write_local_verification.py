"""Collect existing local build/test/capture evidence. Never programs or publishes."""
import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
def read(path):return (ROOT/path).read_text(encoding='utf8',errors='replace')
def suite(path):
    log=read(path);match=re.search(r'PASS C: (\d+) suites',log)
    if not match:raise RuntimeError(f'No completed PASS: {path}')
    return dict(log=path,passed_suites=int(match.group(1)))
def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--original-checkout',type=Path,help='Optional baseline checkout for the historical clean-tree check')
    args=parser.parse_args()
    timing=read('build/system/timing.rpt').split('WNS(ns)',1)[1]
    line=next(line for line in timing.splitlines() if re.match(r'\s*-?\d+\.\d+\s+-?\d+\.\d+',line));numbers=line.split()
    metrics=dict(WNS_ns=float(numbers[0]),TNS_ns=float(numbers[1]),WHS_ns=float(numbers[4]),THS_ns=float(numbers[5]))
    assert metrics['WNS_ns']>=0 and metrics['WHS_ns']>=0 and metrics['TNS_ns']==metrics['THS_ns']==0
    assert 'PASS_BUILD_SYSTEM' in read('build/system/handheld-build.log')
    assert 'PASS_SYSTEM_PROGRAMMED' in read('build/system/handheld-load.log')
    util=next(line for line in read('build/system/utilization.rpt').splitlines() if re.match(r'\| system_top\s+\|',line))
    values=[v.strip() for v in util.split('|') if v.strip()]
    utilization=dict(LUT=int(values[2]),FF=int(values[6]),RAMB36=int(values[7]),RAMB18=int(values[8]),DSP=int(values[9]))
    bit=ROOT/'build/system/system_top.bit'
    captures=sorted((ROOT/'captures').glob('fpga_*.json'),key=lambda p:p.stat().st_mtime)
    latest=json.loads(captures[-1].read_text(encoding='utf8'))
    before=json.loads(read('captures/jitter_before/jitter_metrics.json'))
    after=json.loads(read('captures/jitter_after/jitter_metrics.json'))
    result=dict(
        scope='FPGA 手持显示自适应平滑、完整倾角、外围空气墙、实体渲染及网线预览',date='2026-12-04',
        board='Nexys A7-100T / xc7a100tcsg324-1',
        firmware=dict(bit=str(bit.relative_to(ROOT)),sha256=hashlib.sha256(bit.read_bytes()).hexdigest().upper(),timing=metrics,utilization=utilization,
                      build_log='build/system/handheld-build.log',load_log='build/system/handheld-load.log',DONE=1,CRC_ERROR=0,flash_written=False,
                      synthesis_checkpoint='build/system/system_synth.dcp',routed_checkpoint_available=False,
                      build_recovery='Resume saved synthesis; routed DCP serialization crashes Vivado, so generate checked bitstream directly'),
        tests=[suite(p) for p in ['build/improved-all-sim-console.log','build/tilt-aa-sim-console.log','build/tilt-aa-system-console.log',
                    'build/scene-aa-sim-console.log','build/visual-stable-final-console.log','build/visual-noise-scene-console.log','build/full-tilt-sim-console.log']],
        current_regressions=[suite('build/handheld-pipeline-sim-console.log'),suite('build/handheld-atomic-sim-console.log')],
        performance=dict(postfilter_cycles=380653,postfilter_ms=3.80653,
                         scene_plus_filter_ms=[int(v)/1e9 for v in re.findall(r'render\+filter=\s*(\d+)',read('build/handheld_pipeline_sim/tb_scene_aa.log'))],
                         network_link='100 Mbps',latest_saved_capture=latest,latest_saved_capture_metadata=str(captures[-1].relative_to(ROOT))),
        physical_observations=dict(first_solid_WIN_seconds=16.98,follow_and_AA_WIN_seconds=26.84,
                                   previous_limited_follow_feedback='改善可以；随动方向和幅度合适',
                                   full_tilt_and_airwalls_acceptance=dict(date='2026-12-04',
                                       method='用户实机倾斜超过 45°，并持续朝外圈或角落倾斜',
                                       feedback='跟随正常，小球未越界',
                                       tested_firmware_sha256='C4D9964925887A93F2C0AF132BDF164949935D4C745C48A2A282EB63C26DC8C7',
                                       result='前一完整倾角版本 PASS；未单独确认实机 90°、120° 或倒置姿态'),
                                   handheld_smoothing_feedback='等待用户试用当前手持平滑版本',
                                   static_jitter_scope='以下静置采样属于前一完整倾角版本，不能替代当前手持效果验收',
                                   static_jitter_before=before,static_jitter_after=after),
        rendering=dict(native_resolution=[320,240],sphere_vertices=62,sphere_triangles=120,depth_bits=16,
                       edge_filter='FPGA back-page edge-adaptive postprocess; HUD overlaid afterwards',
                       pose_hysteresis_degrees=0.25,pose_lowpass=dict(slow_alpha=0.125,fast_alpha=0.5,fast_threshold_degrees=4,
                           fractional_guard_bits=4,physics_path_changed=False,simulated_5Hz_1degree_tremor_peak_reduction_at_least=0.5),
                       game_follow_gain=1,game_follow_limit_degrees=None,
                       full_tilt_validity=True,arena_center_limit_Q12=15770,ball_radius_Q12=614,
                       near_plane_scope='Fixed scene bounds keep vertices within the near/far slab; no general crossing-triangle clipper'),
        source_control=dict(validation_snapshot_precedes_publication=True,publication_requested_date='2026-12-04',
            repository='https://github.com/hajiujiu174/SenseGPU-FPGA',
            original_checkout_clean=(not subprocess.check_output(['git','-C',str(args.original_checkout),'status','--porcelain'],text=True).strip()) if args.original_checkout else None))
    path=ROOT/'本地整改验证记录.json';path.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
    print(json.dumps(dict(record=str(path),sha256=result['firmware']['sha256'],timing=metrics,latest_capture=latest,jitter_before=before['median_changed_pixel_fraction'],jitter_after=after['median_changed_pixel_fraction']),ensure_ascii=False))
if __name__=='__main__':main()
