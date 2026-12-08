package cn.sensegpu.controller;
public class ResultGateTest {
    static void check(boolean b,String s){if(!b)throw new AssertionError(s);}
    static byte[] result(int id){byte[] b=new byte[13];b[2]=100;b[8]=1;b[9]=(byte)id;return b;}
    public static void main(String[] args){
        ResultGate g=new ResultGate();g.connected();
        check(!g.accept(result(1)),"historical win must stay silent");g.started();
        check(!g.accept(result(1)),"old result after Start must stay silent");
        check(g.accept(result(2)),"new win while playing");
        check(!g.accept(result(2)),"duplicate win");g.started();
        check(!g.accept(result(1)),"out of order old result");
        byte[] wrong=result(3);wrong[8]=0;check(!g.accept(wrong),"non-win code");
        check(!g.accept(new byte[3]),"malformed");
        g.stopped();check(!g.accept(result(3)),"pause must disarm result popup");
        g.disconnected();g.started();check(!g.accept(result(4)),"disconnect disarms");
        g.connected();g.started();check(g.accept(result(1)),"board reset result IDs");
        System.out.println("PASS ResultGateTest: history, duplicates, pause, session, validation, real win");
    }
}
