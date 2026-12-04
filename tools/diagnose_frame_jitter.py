"""Compare real saved FPGA frames, excluding HUD text; no image modification."""
import argparse
import json
import statistics
import struct
import zlib
from pathlib import Path

def read_own_png(path):
    data=path.read_bytes();assert data[:8]==b'\x89PNG\r\n\x1a\n'
    at=8;compressed=bytearray();w=h=0
    while at<len(data):
        size=struct.unpack_from('>I',data,at)[0];kind=data[at+4:at+8];payload=data[at+8:at+8+size];at+=size+12
        if kind==b'IHDR':w,h,depth,color,*_=struct.unpack('>IIBBBBB',payload);assert (depth,color)==(8,2)
        if kind==b'IDAT':compressed.extend(payload)
    raw=zlib.decompress(compressed);stride=1+3*w;rows=[]
    for y in range(48,h):
        assert raw[y*stride]==0
        rows.append(raw[y*stride+1:(y+1)*stride])
    return b''.join(rows)

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('directory');args=parser.parse_args()
    directory=Path(args.directory);paths=sorted(directory.glob('fpga_*.png'));assert len(paths)>=2
    frames=[read_own_png(p) for p in paths];changes=[];bright=[]
    for frame in frames:
        bright.append(sum(sum(frame[i:i+3])>=120 for i in range(0,len(frame),3)))
    for a,b in zip(frames,frames[1:]):
        changes.append(sum(a[i:i+3]!=b[i:i+3] for i in range(0,len(a),3))/(len(a)//3))
    result=dict(source='Actual FPGA USB snapshots, rows 48..239 only',frames=len(paths),
        first=str(paths[0]),last=str(paths[-1]),
        minimum_bright_pixels=min(bright),maximum_bright_pixels=max(bright),
        median_changed_pixel_fraction=statistics.median(changes),maximum_changed_pixel_fraction=max(changes),
        changed_pixel_fractions=changes,distinct_geometry_frames=len(set(frames)))
    (directory/'jitter_metrics.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
    print(json.dumps(result,ensure_ascii=False))
if __name__=='__main__':main()
