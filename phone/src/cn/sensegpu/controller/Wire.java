package cn.sensegpu.controller;

import java.io.ByteArrayOutputStream;
import java.util.Arrays;
import java.util.function.Consumer;

/** V1 little-endian frames; notifications may split or concatenate frames. */
public final class Wire {
    public static int crc(byte[] a, int off, int len) {
        int c=0xffff;
        for(int j=off;j<off+len;j++) {
            c^=(a[j]&255)<<8;
            for(int i=0;i<8;i++) c=((c<<1)^((c&0x8000)!=0?0x1021:0))&65535;
        }
        return c;
    }
    public static byte[] frame(int type,int seq,byte[] p) {
        if(p.length>48)throw new IllegalArgumentException("payload too long");
        byte[] b=new byte[p.length+8];b[0]=(byte)0xa5;b[1]=0x5a;b[2]=1;
        b[3]=(byte)type;b[4]=(byte)seq;b[5]=(byte)p.length;
        System.arraycopy(p,0,b,6,p.length);int c=crc(b,2,p.length+4);
        b[b.length-2]=(byte)c;b[b.length-1]=(byte)(c>>8);return b;
    }
    public static byte[] words(int... words) {
        byte[] b=new byte[words.length*2];
        for(int i=0;i<words.length;i++){b[i*2]=(byte)words[i];b[i*2+1]=(byte)(words[i]>>8);}return b;
    }
    public static int u16(byte[] b,int i){return (b[i]&255)|((b[i+1]&255)<<8);}
    public static int s16(byte[] b,int i){return (short)u16(b,i);}
    public static byte[] axes(boolean on,int x,int y){return new byte[]{(byte)(on?1:0),(byte)x,(byte)(x>>8),(byte)y,(byte)(y>>8)};}
    public static final class Packet {
        public final int type,seq;public final byte[] data;
        Packet(int t,int s,byte[] d){type=t;seq=s;data=d;}
    }
    public static final class Parser {
        private final ByteArrayOutputStream pending=new ByteArrayOutputStream();
        public int badCrc;
        public void clear(){pending.reset();badCrc=0;}
        public void feed(byte[] chunk,Consumer<Packet> cb){
            pending.write(chunk,0,chunk.length);byte[] a=pending.toByteArray();int p=0;
            while(p+1<a.length){
                if((a[p]&255)!=0xa5||(a[p+1]&255)!=0x5a){p++;continue;}
                if(a.length-p<6)break;
                int n=a[p+5]&255;
                if(a[p+2]!=1||n>48){p++;continue;}
                if(a.length-p<n+8)break;
                if(crc(a,p+2,n+4)!=u16(a,p+n+6)){badCrc++;p++;continue;}
                cb.accept(new Packet(a[p+3]&255,a[p+4]&255,Arrays.copyOfRange(a,p+6,p+6+n)));p+=n+8;
            }
            pending.reset();pending.write(a,p,a.length-p);
        }
    }
}
