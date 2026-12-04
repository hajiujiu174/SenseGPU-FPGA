"""Display actual FPGA VGA pixels over the direct Ethernet link. No PC rendering."""
import argparse
import collections
import json
import queue
import socket
import struct
import threading
import time
from pathlib import Path

from usb_preview import save_frame

HEADER=struct.Struct('>4sHHIH')
R_TABLE=bytes((i&15)*17 for i in range(256))
G_TABLE=bytes((i>>4)*17 for i in range(256))
B_TABLE=R_TABLE

class Assembler:
    def __init__(self):
        self.sequence=None;self.seen=set();self.buffer=bytearray()
        self.completed=0;self.incomplete=0;self.invalid=0;self.duplicates=0
        self.width=self.height=0;self.finished=False

    def restart_stream(self):
        self.sequence=None;self.seen=set();self.buffer=bytearray();self.finished=False

    def feed(self,data):
        if len(data)<HEADER.size:
            self.invalid+=1;return
        magic,w,h,seq,row=HEADER.unpack_from(data)
        if (magic!=b'SGE1' or (w,h)!=(320,240) or row>=h or len(data)!=HEADER.size+2*w
                or max(data[HEADER.size::2],default=0)>15):
            self.invalid+=1;return
        if self.sequence is not None and seq!=self.sequence:
            if not 0<((seq-self.sequence)&0xffffffff)<0x80000000:return
            if not self.finished:self.incomplete+=1
        if seq!=self.sequence:
            self.sequence=seq;self.seen=set();self.finished=False
            self.width=w;self.height=h;self.buffer=bytearray(w*h*2)
        if row in self.seen:
            self.duplicates+=1;return
        self.buffer[row*w*2:(row+1)*w*2]=data[HEADER.size:];self.seen.add(row)
        if len(self.seen)==h and not self.finished:
            self.finished=True;self.completed+=1
            rgb=bytearray(w*h*3);hi=self.buffer[0::2];lo=self.buffer[1::2]
            rgb[0::3]=hi.translate(R_TABLE);rgb[1::3]=lo.translate(G_TABLE);rgb[2::3]=lo.translate(B_TABLE)
            return dict(width=w,height=h,sequence=seq,rgb=bytes(rgb),transport='Ethernet UDP / RMII 100 Mbps',
                        wire_bytes=(HEADER.size+2*w)*h,incomplete_frames=self.incomplete,invalid_packets=self.invalid)

def run_receiver(args,events,stop):
    assembler=Assembler();times=collections.deque(maxlen=120)
    try:
        with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as sock:
            sock.setsockopt(socket.SOL_SOCKET,socket.SO_RCVBUF,8*1024*1024)
            # Windows has several APIPA interfaces (Bluetooth/virtual adapters).
            # Bind and pin the route to the physical Realtek adapter explicitly.
            if args.interface and hasattr(socket,'IPPROTO_IP'):
                sock.setsockopt(socket.IPPROTO_IP,31,struct.pack('!I',args.interface)) # Winsock IP_UNICAST_IF (ws2ipdef.h)
            sock.bind((args.local_ip,args.port));sock.connect((args.board_ip,args.port));sock.settimeout(.05)
            next_request=0;last_frame_time=time.monotonic()
            events.put(('status',f'{args.local_ip}:{args.port} → {args.board_ip}，正在等待开发板画面'))
            while not stop.is_set():
                now=time.monotonic()
                if now>=next_request:
                    try:sock.send(b'VIEW')
                    except OSError as e:
                        if getattr(e,'winerror',None) not in (10050,10051,10065):raise
                    next_request=now+.5
                try:data=sock.recv(2048)
                except socket.timeout:continue
                except ConnectionResetError:continue
                except OSError as e:
                    if getattr(e,'winerror',None) in (10050,10051,10065):stop.wait(.2);continue
                    raise
                if time.monotonic()-last_frame_time>1:
                    assembler.restart_stream();times.clear();last_frame_time=time.monotonic()
                frame=assembler.feed(data)
                if frame:
                    last_frame_time=time.monotonic()
                    times.append(time.monotonic());frame['receive_fps']=(len(times)-1)/(times[-1]-times[0]) if len(times)>1 else 0
                    while events.qsize()>2:
                        try:events.get_nowait()
                        except queue.Empty:break
                    events.put(('frame',frame))
    except Exception as e:events.put(('error',f'{type(e).__name__}: {e}'))

def headless(args):
    events=queue.Queue();stop=threading.Event();worker=threading.Thread(target=run_receiver,args=(args,events,stop),daemon=True);worker.start()
    deadline=time.monotonic()+args.timeout;count=0;last=None
    try:
        while time.monotonic()<deadline and count<args.frames:
            try:kind,value=events.get(timeout=.2)
            except queue.Empty:continue
            if kind=='error':raise RuntimeError(value)
            if kind=='frame':count+=1;last=value
            else:print(value,flush=True)
        if count<args.frames:raise RuntimeError(f'只收到 {count}/{args.frames} 个完整实板帧；请检查网口链路和板上程序')
        path=save_frame(last,Path(args.output));print(json.dumps(dict(received=count,last_frame=str(path),**{k:v for k,v in last.items() if k!='rgb'}),ensure_ascii=False),flush=True)
    finally:stop.set();worker.join(1)

def gui(args):
    import tkinter as tk
    from tkinter import ttk
    root=tk.Tk();root.title('SenseGPU · FPGA 实板网线画面（本地）');root.geometry('760x610')
    status=tk.StringVar(value='准备连接…');info=tk.StringVar(value='320×240 RGB444 · FPGA 实际输出 · 电脑只接收显示')
    bar=ttk.Frame(root,padding=8);bar.pack(fill='x')
    ttk.Label(bar,text=f'网线直连  {args.board_ip} → {args.local_ip}').pack(side='left')
    last=[None];photo=[None]
    def save():
        if last[0]:status.set(f'已保存 {save_frame(last[0],Path(args.output))}')
    ttk.Button(bar,text='保存实板画面',command=save).pack(side='right')
    canvas=tk.Label(root,bg='#101820');canvas.pack(fill='both',expand=True,padx=8,pady=8)
    ttk.Label(root,textvariable=info).pack(anchor='w',padx=10);ttk.Label(root,textvariable=status).pack(anchor='w',padx=10,pady=8)
    events=queue.Queue();stop=threading.Event();worker=threading.Thread(target=run_receiver,args=(args,events,stop),daemon=True);worker.start()
    def poll():
        frame=None
        while True:
            try:kind,value=events.get_nowait()
            except queue.Empty:break
            if kind=='frame':frame=value
            else:status.set(value)
        if frame:
            last[0]=frame;w,h=frame['width'],frame['height']
            photo[0]=tk.PhotoImage(data=f'P6\n{w} {h}\n255\n'.encode()+frame['rgb'],format='PPM').zoom(2,2);canvas.configure(image=photo[0])
            info.set(f"实板帧 {frame['sequence']}   接收 {frame['receive_fps']:.1f} 帧/秒   未收齐 {frame['incomplete_frames']} 帧   无效包 {frame['invalid_packets']}")
            status.set('已连接 · 显示 FPGA 最终画面；板上 HUD 的 FPS 表示渲染刷新率')
        root.after(8,poll)
    def close():stop.set();root.destroy()
    root.protocol('WM_DELETE_WINDOW',close);root.after(8,poll);root.mainloop();worker.join(1)

def self_test():
    a=Assembler();expected=bytes([17,34,51])*320*240
    def line(seq,row,color=b'\x01\x23'):
        return HEADER.pack(b'SGE1',320,240,seq,row)+color*320
    assert a.feed(b'bad') is None
    assert a.feed(line(1,240)) is None
    assert a.feed(line(1,0,b'\xff\xff')) is None
    for row in reversed(range(240)):frame=a.feed(line(0xffffffff,row))
    assert frame['rgb']==expected and frame['sequence']==0xffffffff
    assert a.feed(line(0xffffffff,0)) is None and a.duplicates==1
    a.feed(line(0,0));a.feed(line(1,0));assert a.incomplete==1
    assert a.feed(line(0,1)) is None and len(a.seen)==1
    for row in range(1,240):frame=a.feed(line(1,row))
    assert frame['rgb']==expected and a.completed==2 and a.invalid==3
    a.restart_stream()
    for row in range(240):frame=a.feed(line(0,row))
    assert frame['sequence']==0 and frame['rgb']==expected
    print('PASS ethernet viewer: exact RGB444, reordered rows, invalid packets, duplicates, incomplete frames, sequence wrap and stale packets')

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--local-ip',default='169.254.177.57');parser.add_argument('--interface',type=int,default=18)
    parser.add_argument('--board-ip',default='169.254.42.42');parser.add_argument('--port',type=int,default=47000)
    parser.add_argument('--frames',type=int,default=0);parser.add_argument('--timeout',type=float,default=20)
    parser.add_argument('--output',default=str(Path(__file__).resolve().parents[1]/'captures'))
    parser.add_argument('--self-test',action='store_true');args=parser.parse_args()
    if args.self_test:self_test()
    elif args.frames:headless(args)
    else:gui(args)
