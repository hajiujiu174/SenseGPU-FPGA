"""Local, read-only viewer of pixels captured by the FPGA's final VGA output.

No model, sensor or game simulation runs here. A serial worker requests one
immutable snapshot, validates its RLE and CRC, then displays the decoded pixels.
"""
import argparse
import json
import queue
import struct
import sys
import threading
import time
import zlib
from pathlib import Path

for stream in (sys.stdout,sys.stderr):
    if stream is not None and hasattr(stream,'reconfigure'):stream.reconfigure(encoding='utf-8')

sys.path.insert(0, str(Path(__file__).parent / '_vendor'))
import serial
from serial.tools.list_ports import comports

ROOT = Path(__file__).resolve().parents[1]

def crc16(data, crc=0xffff):
    for b in data:
        crc ^= b << 8
        for _ in range(8):
            crc = ((crc << 1) ^ (0x1021 if crc & 0x8000 else 0)) & 0xffff
    return crc

def png_bytes(width, height, rgb):
    def chunk(kind, value):
        return struct.pack('>I',len(value))+kind+value+struct.pack('>I',zlib.crc32(kind+value)&0xffffffff)
    raw=b''.join(b'\0'+rgb[y*width*3:(y+1)*width*3] for y in range(height))
    return (b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',width,height,8,2,0,0,0))
            +chunk(b'IDAT',zlib.compress(raw,3))+chunk(b'IEND',b''))

class FrameReader:
    def __init__(self):
        self.buffer=bytearray();self.header=None;self.rgb=bytearray();self.wire_bytes=0

    def feed(self, data):
        self.buffer.extend(data);frames=[]
        while True:
            if self.header is None:
                start=self.buffer.find(b'SGPU')
                if start<0:
                    if len(self.buffer)>3:del self.buffer[:-3]
                    break
                if start:del self.buffer[:start]
                if len(self.buffer)<16:break
                header=bytes(self.buffer[:16])
                magic,version,codec,w,h,seq,reserved=struct.unpack('<4sBBHHIH',header)
                if version!=1 or codec!=1 or not 1<=w<=640 or not 1<=h<=480 or reserved:
                    del self.buffer[0];continue
                del self.buffer[:16];self.header=(w,h,seq);self.crc=crc16(header)
                self.rgb=bytearray();self.wire_bytes=16
            if len(self.buffer)<4:break
            record=bytes(self.buffer[:4]);del self.buffer[:4]
            length,color=struct.unpack('<HH',record);self.wire_bytes+=4
            w,h,seq=self.header
            if length==0:
                actual_crc=self.crc;expected_size=w*h*3;rgb=bytes(self.rgb)
                self.header=None;self.rgb=bytearray()
                if color!=actual_crc or len(rgb)!=expected_size:
                    raise ValueError('图像校验失败，已丢弃该帧并重新请求')
                frames.append(dict(width=w,height=h,sequence=seq,rgb=rgb,wire_bytes=self.wire_bytes))
            else:
                if color>0xfff or len(self.rgb)+length*3>w*h*3:
                    self.header=None;self.rgb=bytearray()
                    raise ValueError('无效图像长度或颜色，正在重新同步')
                self.crc=crc16(record,self.crc)
                pixel=bytes((((color>>8)&15)*17,((color>>4)&15)*17,(color&15)*17))
                self.rgb.extend(pixel*length)
        return frames

def save_frame(frame, directory):
    directory.mkdir(parents=True,exist_ok=True)
    path=directory/f"fpga_{time.strftime('%Y%m%d_%H%M%S')}_{frame['sequence']:06d}.png"
    path.write_bytes(png_bytes(frame['width'],frame['height'],frame['rgb']))
    meta={k:v for k,v in frame.items() if k!='rgb'}
    meta.update(source='FPGA final VGA RGB444, sampled every 2x2 pixels',received_at=time.strftime('%Y-%m-%d %H:%M:%S'))
    path.with_suffix('.json').write_text(json.dumps(meta,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
    return path

class Receiver(threading.Thread):
    def __init__(self,port,baud,events,automatic=True):
        super().__init__(daemon=True);self.port=port;self.baud=baud;self.events=events
        self.stop=threading.Event();self.request=threading.Event();self.automatic=automatic
        self.request.set()
    def run(self):
        try:
            with serial.Serial(self.port,self.baud,timeout=.05,write_timeout=1) as link:
                link.reset_input_buffer();reader=FrameReader();pending=False;sent=0;last=0
                self.events.put(('status',f'已连接 {self.port} · {self.baud} baud · 等待 FPGA 画面'))
                while not self.stop.is_set():
                    if not pending and (self.automatic or self.request.is_set()):
                        link.write(b'F');self.request.clear();pending=True;sent=time.monotonic()
                    block=link.read(4096)
                    try:frames=reader.feed(block)
                    except ValueError as exc:
                        self.events.put(('status',str(exc)));reader=FrameReader();pending=False;continue
                    for frame in frames:
                        now=time.monotonic();frame['usb_fps']=0 if not last else 1/(now-last);last=now
                        self.events.put(('frame',frame));pending=False
                    if pending and time.monotonic()-sent>6:
                        self.events.put(('status','未收到完整画面：确认已加载 USB 预览镜像，且 SW15 关闭'))
                        reader=FrameReader();pending=False
        except Exception as exc:
            self.events.put(('error',f'{self.port}: {exc}'))
        finally:self.events.put(('closed',None))

def gui(args):
    import tkinter as tk
    from tkinter import ttk
    root=tk.Tk();root.title('SenseGPU · FPGA 实板 USB 预览（本地）');root.geometry('760x650')
    root.configure(bg='#171c24');events=queue.Queue();worker=None;last_frame=None;photo=None
    top=ttk.Frame(root,padding=12);top.pack(fill='x')
    ports=[p.device for p in comports()]
    port=tk.StringVar(value=args.port or ('COM10' if 'COM10' in ports else ''))
    ttk.Label(top,text='开发板串口').pack(side='left')
    ttk.Combobox(top,textvariable=port,values=ports,width=12).pack(side='left',padx=8)
    status=tk.StringVar(value='真实 FPGA 像素回传 · 无需 VGA 线 · 未连接')
    auto=tk.BooleanVar(value=True)
    def connect():
        nonlocal worker
        if worker and worker.is_alive():return
        if not port.get():status.set('请选择开发板的 USB 串口');return
        worker=Receiver(port.get(),args.baud,events,auto.get());worker.start()
    def disconnect():
        if worker:worker.stop.set()
        status.set('已断开；开发板继续运行')
    def request():
        if worker:worker.request.set()
    def set_auto():
        if worker:worker.automatic=auto.get()
    def save():
        if last_frame:status.set('已保存：'+str(save_frame(last_frame,args.output)))
    ttk.Button(top,text='连接',command=connect).pack(side='left')
    ttk.Button(top,text='断开',command=disconnect).pack(side='left',padx=4)
    ttk.Checkbutton(top,text='自动刷新',variable=auto,command=set_auto).pack(side='left',padx=8)
    ttk.Button(top,text='抓取一帧',command=request).pack(side='left')
    ttk.Button(top,text='保存截图',command=save).pack(side='left',padx=4)
    canvas=tk.Canvas(root,width=640,height=480,bg='black',highlightthickness=1,highlightbackground='#46536a')
    canvas.pack(pady=8)
    ttk.Label(root,textvariable=status,wraplength=720).pack(fill='x',padx=20,pady=8)
    ttk.Label(root,text='SW0/1 选择页面 · 中键开始/暂停 · 长按中键标定 · SW15 必须关闭').pack()
    def poll():
        nonlocal last_frame,photo
        try:
            while True:
                kind,value=events.get_nowait()
                if kind=='frame':
                    last_frame=value;w,h=value['width'],value['height']
                    photo=tk.PhotoImage(data=f'P6\n{w} {h}\n255\n'.encode()+value['rgb'],format='PPM').zoom(2,2)
                    canvas.delete('all');canvas.create_image(0,0,image=photo,anchor='nw')
                    status.set(f"FPGA 实板 · 第 {value['sequence']} 帧 · USB {value['usb_fps']:.1f} 帧/秒 · {value['wire_bytes']} 字节 · CRC 通过")
                elif kind in ('status','error'):status.set(value)
        except queue.Empty:pass
        root.after(50,poll)
    def close():
        if worker:worker.stop.set()
        root.destroy()
    root.protocol('WM_DELETE_WINDOW',close);root.after(50,poll)
    if args.port:root.after(150,connect)
    root.mainloop()

def headless(args):
    events=queue.Queue();worker=Receiver(args.port or 'COM10',args.baud,events);worker.start()
    count=0;deadline=time.monotonic()+args.timeout
    try:
        while count<args.frames and time.monotonic()<deadline:
            try:kind,value=events.get(timeout=.2)
            except queue.Empty:continue
            if kind=='frame':
                path=save_frame(value,args.output);count+=1
                print(json.dumps({'image':str(path),'sequence':value['sequence'],'wire_bytes':value['wire_bytes'],'usb_fps':value['usb_fps']},ensure_ascii=False),flush=True)
            elif kind in ('status','error'):print(value,flush=True)
            elif kind=='closed':break
    finally:worker.stop.set();worker.join(timeout=2)
    if count<args.frames:raise SystemExit('没有收到足够的有效 FPGA 图像')

def self_test():
    assert crc16(b'123456789')==0x29b1
    header=struct.pack('<4sBBHHIH',b'SGPU',1,1,4,3,7,0)
    runs=struct.pack('<HHHHHH',5,0x123,2,0xabc,5,0xf00)
    packet=header+runs+struct.pack('<HH',0,crc16(header+runs))
    reader=FrameReader();frames=[]
    for b in b'noise'+packet:frames+=reader.feed(bytes([b]))
    assert len(frames)==1 and frames[0]['sequence']==7
    assert frames[0]['rgb']==bytes([17,34,51])*5+bytes([170,187,204])*2+bytes([255,0,0])*5
    bad=bytearray(packet);bad[-1]^=1
    try:FrameReader().feed(bad)
    except ValueError:pass
    else:raise AssertionError('bad CRC accepted')
    assert len(FrameReader().feed(packet+packet))==2
    assert png_bytes(4,3,frames[0]['rgb']).startswith(b'\x89PNG')
    print('PASS USB host decoder: fragmented stream, noise resync, exact RGB, CRC rejection, consecutive frames, PNG')

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--port');parser.add_argument('--baud',type=int,default=1000000)
    parser.add_argument('--frames',type=int,default=0,help='Capture N real frames without a GUI')
    parser.add_argument('--output',type=Path,default=ROOT/'captures')
    parser.add_argument('--timeout',type=int,default=30);parser.add_argument('--self-test',action='store_true')
    args=parser.parse_args()
    if args.self_test:self_test()
    elif args.frames:headless(args)
    else:gui(args)
