package cn.sensegpu.controller;
import java.util.*;
public class WireTest {
    static void check(boolean b,String s){if(!b)throw new AssertionError(s);}
    static String hex(byte[] b){StringBuilder s=new StringBuilder();for(byte x:b)s.append(String.format("%02X",x));return s.toString();}
    public static void main(String[] args){
        check(hex(Wire.frame(1,0,new byte[0])).equals("A55A0101000044C5"),"HELLO golden frame");
        check(hex(Wire.frame(2,1,new byte[0])).equals("A55A0102010025AF"),"STATUS golden frame");
        byte[] p=Wire.axes(true,-4096,4096);check(Wire.s16(p,1)==-4096&&Wire.s16(p,3)==4096,"signed axes");
        byte[] a=Wire.frame(0x17,255,p),b=Wire.frame(0x16,0,new byte[]{1,2,3,4});
        for(int split=0;split<=a.length;split++){
            Wire.Parser parser=new Wire.Parser();List<Wire.Packet> got=new ArrayList<>();
            parser.feed(Arrays.copyOfRange(a,0,split),got::add);parser.feed(Arrays.copyOfRange(a,split,a.length),got::add);
            check(got.size()==1&&got.get(0).seq==255&&Arrays.equals(got.get(0).data,p),"split "+split);
        }
        Wire.Parser parser=new Wire.Parser();List<Wire.Packet> got=new ArrayList<>();
        byte[] bad=a.clone();bad[bad.length-1]^=1;
        parser.feed(new byte[]{0,3,(byte)0xa5},got::add);parser.feed(bad,got::add);
        for(byte x:a)parser.feed(new byte[]{x},got::add);parser.feed(b,got::add);
        check(got.size()==2&&got.get(0).type==0x17&&got.get(1).type==0x16&&parser.badCrc==1,"CRC/resync/byte fragmentation");
        System.out.println("PASS WireTest: golden CRC, signed axes, all split points, byte chunks, resynchronization");
    }
}
