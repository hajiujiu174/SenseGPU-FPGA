package cn.sensegpu.controller;

/** Historical results are valid records, but are not wins in the current play session. */
public final class ResultGate {
    private boolean ready,playing;
    private long newest=-1;
    public void connected(){ready=true;playing=false;newest=-1;}
    public void stopped(){playing=false;}
    public void disconnected(){ready=false;playing=false;newest=-1;}
    public void started(){if(ready)playing=true;}
    public static long u32(byte[] b,int p){return (b[p]&255L)|((b[p+1]&255L)<<8)|((b[p+2]&255L)<<16)|((b[p+3]&255L)<<24);}
    public boolean accept(byte[] p){
        if(p.length!=13||Wire.u16(p,0)!=0||(p[8]&255)!=1||u32(p,2)==0)return false;
        long id=u32(p,9);
        if(id==0||(newest>=0&&(int)(id-newest)<=0))return false;
        newest=id;
        if(!ready||!playing)return false;
        playing=false;return true;
    }
}
