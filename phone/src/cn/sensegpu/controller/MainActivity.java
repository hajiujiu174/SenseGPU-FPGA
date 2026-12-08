package cn.sensegpu.controller;

import android.Manifest;
import android.app.*;
import android.os.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.bluetooth.*;
import android.bluetooth.le.*;
import android.hardware.*;
import android.graphics.Color;
import android.view.*;
import android.widget.*;
import java.util.*;

public class MainActivity extends Activity implements SensorEventListener {
    private final Handler ui=new Handler(Looper.getMainLooper());
    private static final UUID SERVICE=UUID.fromString("49535343-fe7d-4ae5-8fa9-9fafd205e455");
    private static final UUID UP=UUID.fromString("49535343-1e4d-4bd9-ba61-23c647249616");
    private static final UUID DOWN=UUID.fromString("49535343-8841-43f4-a8d4-ecbe34729bb3");
    private static final UUID CCCD=UUID.fromString("00002902-0000-1000-8000-00805f9b34fb");
    private BluetoothAdapter adapter;private BluetoothGatt gatt;
    private BluetoothGattCharacteristic tx;
    private SensorManager sensors;private Sensor rotation;
    private final float[] matrix=new float[9],zero=new float[9];
    private boolean zeroReady,sensorReady,phoneOn,foreground,session,hasPhone,scanning,writeBusy;
    private long sensorAt,lastPing,lastMotion;private float axisX,axisY;
    private int sequence,mode=-1,flags,fullAngle=25,viewYaw,viewPitch;
    private TextView connection,telemetry,tilt,log;private Button arm;
    private CheckBox invertX,invertY;private LinearLayout root;
    private final Map<String,BluetoothDevice> found=new LinkedHashMap<>();
    private final Map<String,String> names=new HashMap<>();
    private final Set<String> serialDevices=new HashSet<>();
    private final ArrayDeque<Command> queue=new ArrayDeque<>();private Command pending;
    private final Wire.Parser parser=new Wire.Parser();
    private final ResultGate results=new ResultGate();
    private boolean wantConnection,destroyed,connecting;
    private int connectionEpoch,reconnectAttempt,protocolRecoveries;
    private long lastGattRelease;
    private String preferredAddress="",preferredName="";
    private static class Command {
        final int type;final byte[] data;final Runnable done;int seq,retries;long sent,started;
        Command(int t,byte[] d,Runnable r){type=t;data=d;done=r;}
    }
    private void note(String s){log.setText(s);android.util.Log.i("SenseGPU",s);}
    private void toast(String s){Toast.makeText(this,s,Toast.LENGTH_LONG).show();note(s);}
    private TextView text(String s,int size){TextView t=new TextView(this);t.setText(s);t.setTextSize(size);t.setTextColor(Color.rgb(24,38,55));t.setPadding(8,10,8,10);return t;}
    private Button button(String s,Runnable action){Button b=new Button(this);b.setText(s);b.setAllCaps(false);b.setOnClickListener(v->action.run());return b;}
    private void row(Button... bs){LinearLayout r=new LinearLayout(this);for(Button b:bs)r.addView(b,new LinearLayout.LayoutParams(0,-2,1));root.addView(r);}
    @Override public void onCreate(Bundle state){
        super.onCreate(state);getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        getWindow().getDecorView().setOnApplyWindowInsetsListener((v,in)->{v.setPadding(in.getSystemWindowInsetLeft(),in.getSystemWindowInsetTop(),in.getSystemWindowInsetRight(),in.getSystemWindowInsetBottom());return in;});
        ScrollView sc=new ScrollView(this);root=new LinearLayout(this);root.setOrientation(1);root.setPadding(24,12,24,24);root.setBackgroundColor(0xfff1f5fa);sc.addView(root);setContentView(sc);
        root.addView(text("SenseGPU · 手机控制 1.4",26));
        root.addView(text("竖屏握持，左右／前后倾斜控制小球。先连接、进入游戏，再启用陀螺仪。",15));
        connection=text("尚未连接",18);root.addView(connection);
        row(button("一键连接",this::scan),button("断开",this::disconnect));
        telemetry=text("等待开发板状态…",15);root.addView(telemetry);
        root.addView(text("模式",18));
        row(button("数字孪生",()->setMode(0)),button("小球迷宫",()->setMode(1)));
        row(button("环境监测",()->setMode(2)),button("综合展示",()->setMode(3)));
        root.addView(text("手机陀螺仪",18));
        tilt=text("等待姿态传感器…",17);root.addView(tilt);
        arm=button("启用手机控制",this::togglePhone);row(arm,button("当前姿态归零",this::center));
        TextView sensitivity=text("满幅倾角：25°（角度越小越灵敏）",14);root.addView(sensitivity);
        SeekBar sb=new SeekBar(this);sb.setMax(40);sb.setProgress(15);root.addView(sb);
        sb.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){public void onStartTrackingTouch(SeekBar b){}public void onStopTrackingTouch(SeekBar b){}public void onProgressChanged(SeekBar b,int p,boolean user){fullAngle=p+10;sensitivity.setText("满幅倾角："+fullAngle+"°（角度越小越灵敏）");}});
        LinearLayout reversals=new LinearLayout(this);invertX=new CheckBox(this);invertX.setText("反转左右");invertY=new CheckBox(this);invertY.setText("反转前后");
        invertX.setChecked(getPreferences(MODE_PRIVATE).getBoolean("invert_x",true));
        invertY.setChecked(getPreferences(MODE_PRIVATE).getBoolean("invert_y",false));
        invertX.setOnCheckedChangeListener((b,on)->getPreferences(MODE_PRIVATE).edit().putBoolean("invert_x",on).apply());
        invertY.setOnCheckedChangeListener((b,on)->getPreferences(MODE_PRIVATE).edit().putBoolean("invert_y",on).apply());
        reversals.addView(invertX);reversals.addView(invertY);root.addView(reversals);
        row(button("开始／继续",this::startGame),button("暂停",()->game(0)),button("重开",()->game(2)));
        root.addView(text("视角与校准",18));
        row(button("向左旋转",()->view(-10,0)),button("视角归正",()->{viewYaw=0;viewPitch=0;sendView();}),button("向右旋转",()->view(10,0)));
        row(button("抬高视角",()->view(0,5)),button("降低视角",()->view(0,-5)),button("开发板校准",()->command(0x11,new byte[0],null)));
        log=text("开发板 SW2 打开以授权远程控制，SW14、SW15 关闭。手机切到后台或控制数据超时会暂停。",14);root.addView(log);
        BluetoothManager manager=(BluetoothManager)getSystemService(BLUETOOTH_SERVICE);adapter=manager.getAdapter();
        preferredAddress=getPreferences(MODE_PRIVATE).getString("board_address","");preferredName=getPreferences(MODE_PRIVATE).getString("board_name","");
        sensors=(SensorManager)getSystemService(SENSOR_SERVICE);rotation=sensors.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR);
        if(rotation==null)rotation=sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR);
        if(rotation==null)tilt.setText("手机缺少旋转向量传感器，无法启用倾斜控制");
    }
    @Override protected void onResume(){super.onResume();foreground=true;if(rotation!=null)sensors.registerListener(this,rotation,SensorManager.SENSOR_DELAY_GAME);ui.removeCallbacks(loop);ui.post(loop);if(wantConnection&&gatt==null&&!connecting&&!scanning)scheduleReconnect();}
    @Override protected void onPause(){foreground=false;sensors.unregisterListener(this);stopPhone(true);results.stopped();if(scanning){stopScan();connecting=false;connectionEpoch++;}super.onPause();}
    @Override protected void onDestroy(){destroyed=true;disconnect();ui.removeCallbacks(loop);super.onDestroy();}
    @Override public void onAccuracyChanged(Sensor s,int a){}
    @Override public void onSensorChanged(SensorEvent e){
        SensorManager.getRotationMatrixFromVector(matrix,e.values);sensorReady=true;sensorAt=SystemClock.elapsedRealtime();
        if(!zeroReady){System.arraycopy(matrix,0,zero,0,9);zeroReady=true;}
        // Relative orientation R_zero^T * R; its third row is tilt from neutral.
        float x=zero[2]*matrix[0]+zero[5]*matrix[3]+zero[8]*matrix[6];
        float y=zero[2]*matrix[1]+zero[5]*matrix[4]+zero[8]*matrix[7];
        axisX+=0.25f*(x-axisX);axisY+=0.25f*(-y-axisY);
    }
    private void center(){if(!sensorReady){toast("等待手机传感器");return;}System.arraycopy(matrix,0,zero,0,9);zeroReady=true;axisX=axisY=0;note("已将当前握持姿态设为中位");}
    private int axis(float n,boolean invert){float f=n/(float)Math.sin(Math.toRadians(fullAngle));if(Math.abs(f)<0.04f)f=0;return Math.round(Math.max(-1,Math.min(1,invert?-f:f))*4096);}
    private final Runnable loop=new Runnable(){public void run(){
        if(destroyed)return;long now=SystemClock.elapsedRealtime();
        if(pending!=null&&now-pending.started>2200){note(String.format(Locale.ROOT,"命令 0x%02X / 序号 %d 应答超时，停止控制并恢复会话",pending.type,pending.seq));recoverProtocol();}
        else if(pending!=null&&pending.type!=0x17&&pending.retries<1&&now-pending.sent>700&&!writeBusy){pending.retries++;note(String.format(Locale.ROOT,"重试命令 0x%02X / 序号 %d（1/1）",pending.type,pending.seq));writePending();}
        if(session){
            if(now-lastPing>=900){lastPing=now;command(0x16,new byte[]{(byte)now,(byte)(now>>8),(byte)(now>>16),(byte)(now>>24)},null);}
            if(foreground&&phoneOn&&now-lastMotion>=90){lastMotion=now;
                if(now-sensorAt>300){stopPhone(true);toast("手机姿态数据超时，已停止控制");}
                else command(0x17,Wire.axes(true,axis(axisX,invertX.isChecked()),axis(axisY,invertY.isChecked())),null);
            }
        }
        if(foreground)tilt.setText(String.format(Locale.CHINA,"左右 %+d  前后 %+d%s",axis(axisX,invertX.isChecked()),axis(axisY,invertY.isChecked()),phoneOn?" · 控制中":" · 未接管"));
        ui.postDelayed(this,100);
    }};
    private boolean permissions(){
        if(Build.VERSION.SDK_INT>=31){if(checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN)!=PackageManager.PERMISSION_GRANTED||checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)!=PackageManager.PERMISSION_GRANTED){requestPermissions(new String[]{Manifest.permission.BLUETOOTH_SCAN,Manifest.permission.BLUETOOTH_CONNECT},1);return false;}}
        else if(checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)!=PackageManager.PERMISSION_GRANTED){requestPermissions(new String[]{Manifest.permission.ACCESS_FINE_LOCATION},1);return false;}return true;
    }
    @Override public void onRequestPermissionsResult(int r,String[] p,int[] g){super.onRequestPermissionsResult(r,p,g);if(r==1){if(g.length>0&&g[0]==PackageManager.PERMISSION_GRANTED)scan();else toast("需要附近设备权限才能连接蓝牙");}}
    private final ScanCallback scanCallback=new ScanCallback(){
        @Override public void onScanResult(int t,ScanResult r){ui.post(()->{
            if(!scanning||!wantConnection)return;
            BluetoothDevice d=r.getDevice();String id=d.getAddress();found.put(id,d);
            ScanRecord record=r.getScanRecord();String name=record==null?null:record.getDeviceName();
            if(name==null||name.isEmpty())name=d.getName();
            if(name!=null&&!name.isEmpty())names.put(id,name);
            if(record!=null&&record.getServiceUuids()!=null&&record.getServiceUuids().contains(new ParcelUuid(SERVICE)))serialDevices.add(id);
            connection.setText("搜索中："+found.size()+" 个设备，"+serialDevices.size()+" 个透明串口候选…");
        });}
        @Override public void onScanFailed(int error){ui.post(()->{scanning=false;note("蓝牙搜索失败："+error);scheduleReconnect();});}
    };
    private void scan(){
        if(!permissions())return;if(adapter==null){toast("手机不支持蓝牙");return;}
        if(!adapter.isEnabled()){startActivity(new Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE));return;}
        if(session){note("已经连接开发板");return;}if(scanning||connecting){note("正在连接，请稍候");return;}
        wantConnection=true;reconnectAttempt=0;protocolRecoveries=0;connectionEpoch++;
        if(BluetoothAdapter.checkBluetoothAddress(preferredAddress)){connect(adapter.getRemoteDevice(preferredAddress));return;}
        startAutoScan();
    }
    private void startAutoScan(){
        if(!wantConnection||!foreground||destroyed)return;
        found.clear();names.clear();serialDevices.clear();scanning=true;connecting=false;
        final int epoch=++connectionEpoch;
        connection.setText("自动查找开发板…");
        adapter.getBluetoothLeScanner().startScan(null,new ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(),scanCallback);
        ui.postDelayed(()->selectBoard(epoch,false),1800);
        ui.postDelayed(()->selectBoard(epoch,true),10000);
    }
    private void selectBoard(int epoch,boolean finished){
        if(epoch!=connectionEpoch||!scanning||!wantConnection)return;
        BluetoothDevice best=null;int bestScore=0,candidates=0;
        for(BluetoothDevice d:found.values()){
            int n=score(d);if(d.getAddress().equals(preferredAddress)){best=d;candidates=1;break;}
            if(!preferredAddress.isEmpty())continue;
            if(n>0){candidates++;if(n>bestScore){best=d;bestScore=n;}}
        }
        if(best!=null&&candidates==1){stopScan();connect(best);return;}
        if(finished){stopScan();note(candidates>1?"发现多个开发板，请只让目标板广播后重试":"未发现目标板，稍后自动重试");scheduleReconnect();}
    }
    private int score(BluetoothDevice d){String n=names.get(d.getAddress());return (serialDevices.contains(d.getAddress())?100:0)+(n!=null&&(n.toUpperCase(Locale.ROOT).startsWith("RN")||n.toLowerCase(Locale.ROOT).contains("pmod")||n.toLowerCase(Locale.ROOT).contains("sense"))?50:0);}
    private void stopScan(){if(scanning){scanning=false;adapter.getBluetoothLeScanner().stopScan(scanCallback);}}
    private void connect(BluetoothDevice d){
        if(!wantConnection||destroyed||gatt!=null)return;stopScan();connecting=true;
        final int epoch=++connectionEpoch;String n=names.get(d.getAddress());
        connection.setText("正在自动连接 "+(n==null?(preferredName.isEmpty()?"开发板":preferredName):n)+"…");
        long delay=Math.max(0,1600-(SystemClock.elapsedRealtime()-lastGattRelease));
        ui.postDelayed(()->{if(epoch!=connectionEpoch||!wantConnection||destroyed)return;
            gatt=d.connectGatt(this,false,callback,BluetoothDevice.TRANSPORT_LE);
            ui.postDelayed(()->{if(epoch==connectionEpoch&&!session){note("连接未就绪，重新查找开发板");clearLink();startAutoScan();}},12000);
        },delay);
    }
    private void disconnect(){
        wantConnection=false;connectionEpoch++;reconnectAttempt=0;clearLink();
        if(connection!=null)connection.setText("已断开，点击一键连接");
    }
    private void clearLink(){
        stopScan();phoneOn=false;session=false;hasPhone=false;writeBusy=false;connecting=false;pending=null;queue.clear();tx=null;parser.clear();results.disconnected();
        if(gatt!=null){BluetoothGatt old=gatt;gatt=null;lastGattRelease=SystemClock.elapsedRealtime();old.disconnect();ui.postDelayed(old::close,1500);}
        if(arm!=null)arm.setText("启用手机控制");
        if(telemetry!=null)telemetry.setText("等待开发板状态…");
    }
    private void linkFailed(String reason){
        note(reason);connectionEpoch++;clearLink();scheduleReconnect();
    }
    private void scheduleReconnect(){
        if(!wantConnection||destroyed||!foreground)return;
        if(reconnectAttempt>=5){wantConnection=false;connection.setText("暂时无法连接，点击一键连接重试");return;}
        int delay=Math.min(10000,1500<<Math.min(reconnectAttempt++,3));final int epoch=connectionEpoch;
        connection.setText("连接中断，"+(delay/1000.)+" 秒后自动重连（"+reconnectAttempt+"/5）");
        ui.postDelayed(()->{if(epoch!=connectionEpoch||!wantConnection||!foreground||gatt!=null||scanning||connecting)return;
            if(BluetoothAdapter.checkBluetoothAddress(preferredAddress))connect(adapter.getRemoteDevice(preferredAddress));else startAutoScan();
        },delay);
    }
    private void recoverProtocol(){
        if(gatt==null||writeBusy||protocolRecoveries++>=2){linkFailed("会话恢复未完成，重新连接蓝牙");return;}
        phoneOn=false;arm.setText("启用手机控制");results.stopped();pending=null;queue.clear();parser.clear();session=false;
        connection.setText("蓝牙仍连接，正在恢复通信；游戏保持暂停");beginSession();
    }
    private void beginSession(){
        command(1,new byte[0],()->{
            session=true;connecting=false;reconnectAttempt=0;results.connected();lastPing=0;
            preferredAddress=gatt.getDevice().getAddress();String name=names.get(preferredAddress);if(name==null)name=gatt.getDevice().getName();if(name!=null)preferredName=name;
            getPreferences(MODE_PRIVATE).edit().putString("board_address",preferredAddress).putString("board_name",preferredName).apply();
            connection.setText("已自动连接 · 会话就绪");note("连接就绪，游戏保持暂停；启用手机控制后手动开始");
            command(0x15,new byte[]{1},null);command(2,new byte[0],null);
        });
    }
    private final BluetoothGattCallback callback=new BluetoothGattCallback(){
        @Override public void onConnectionStateChange(BluetoothGatt g,int status,int state){ui.post(()->{if(g!=gatt){if(state==BluetoothProfile.STATE_DISCONNECTED)g.close();return;}
            if(status!=BluetoothGatt.GATT_SUCCESS||state==BluetoothProfile.STATE_DISCONNECTED){android.util.Log.i("SenseGPU","GATT disconnected status="+status+" state="+state);linkFailed("蓝牙中断，已停止控制");return;}
            if(state==BluetoothProfile.STATE_CONNECTED){connection.setText("已连接，发现服务中…");g.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH);if(!g.discoverServices())linkFailed("无法发现服务");}
        });}
        @Override public void onServicesDiscovered(BluetoothGatt g,int status){ui.post(()->{if(g!=gatt)return;
            BluetoothGattService s=g.getService(SERVICE);if(status!=0||s==null){linkFailed("目标服务未就绪，稍后重试");return;}
            tx=s.getCharacteristic(DOWN);BluetoothGattCharacteristic rx=s.getCharacteristic(UP);
            if(tx==null||rx==null){linkFailed("蓝牙特征不完整");return;}
            BluetoothGattDescriptor c=rx.getDescriptor(CCCD);
            if(c==null||!g.setCharacteristicNotification(rx,true)){linkFailed("无法订阅蓝牙数据");return;}
            boolean indicate=(rx.getProperties()&BluetoothGattCharacteristic.PROPERTY_INDICATE)!=0;
            byte[] setting=indicate?BluetoothGattDescriptor.ENABLE_INDICATION_VALUE:BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE;
            boolean ok;
            if(Build.VERSION.SDK_INT>=33)ok=g.writeDescriptor(c,setting.clone())==BluetoothStatusCodes.SUCCESS;
            else{c.setValue(setting.clone());ok=g.writeDescriptor(c);}
            android.util.Log.i("SenseGPU","GATT UP="+rx.getUuid()+" instance="+rx.getInstanceId()+" DOWN="+tx.getUuid()+" instance="+tx.getInstanceId());
            if(!ok)linkFailed("订阅失败");
        });}
        @Override public void onDescriptorWrite(BluetoothGatt g,BluetoothGattDescriptor d,int status){ui.post(()->{if(g!=gatt)return;if(status!=0){linkFailed("订阅失败："+status);return;}
            beginSession();
        });}
        @Override public void onCharacteristicWrite(BluetoothGatt g,BluetoothGattCharacteristic c,int status){ui.post(()->{if(g!=gatt||!DOWN.equals(c.getUuid()))return;writeBusy=false;if(status!=0)linkFailed("蓝牙写入失败："+status);else pump();});}
        @Override public void onCharacteristicChanged(BluetoothGatt g,BluetoothGattCharacteristic c){
            // API 33+ supplies an immutable event snapshot in the overload below.
            if(Build.VERSION.SDK_INT<33&&UP.equals(c.getUuid())){byte[] value=c.getValue();if(value!=null)receive(g,value.clone());}
        }
        @Override public void onCharacteristicChanged(BluetoothGatt g,BluetoothGattCharacteristic c,byte[] value){
            if(!UP.equals(c.getUuid())){android.util.Log.i("SenseGPU","Ignored notification from "+c.getUuid());return;}
            android.util.Log.i("SenseGPU","GATT RX "+hex(value));receive(g,value.clone());
        }
    };
    private static String hex(byte[] b){StringBuilder s=new StringBuilder();for(byte n:b)s.append(String.format(Locale.ROOT,"%02X",n));return s.toString();}
    private void receive(BluetoothGatt g,byte[] value){ui.post(()->{if(g==gatt){int old=parser.badCrc;parser.feed(value,this::packet);if(parser.badCrc!=old)note("接收帧 CRC 错误，已重新同步："+parser.badCrc);}});}
    private void command(int type,byte[] p,Runnable done){
        if(tx==null||gatt==null){toast("请先连接开发板");return;}
        if(!session&&type!=1){toast("蓝牙会话尚未准备好");return;}
        if(type==0x17||type==0x16)queue.removeIf(c->c.type==type);
        if(queue.size()>12){stopPhone(false);toast("蓝牙响应过慢，已停止倾斜输入");return;}
        if(type==0x16)queue.addFirst(new Command(type,p,done));else queue.add(new Command(type,p,done));pump();
    }
    private void pump(){
        if(writeBusy||pending!=null||queue.isEmpty()||gatt==null||tx==null)return;
        pending=queue.remove();pending.seq=sequence++&255;pending.started=SystemClock.elapsedRealtime();writePending();
    }
    private void writePending(){
        pending.sent=SystemClock.elapsedRealtime();
        android.util.Log.i("SenseGPU",String.format(Locale.ROOT,"TX type=%02X seq=%d retry=%d",pending.type,pending.seq,pending.retries));
        byte[] bytes=Wire.frame(pending.type,pending.seq,pending.data);
        android.util.Log.i("SenseGPU","GATT TX "+hex(bytes));writeBusy=true;
        boolean ok;
        if(Build.VERSION.SDK_INT>=33)ok=gatt.writeCharacteristic(tx,bytes,BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT)==BluetoothStatusCodes.SUCCESS;
        else{tx.setWriteType(BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT);tx.setValue(bytes);ok=gatt.writeCharacteristic(tx);}
        if(!ok)linkFailed("蓝牙忙，正在恢复连接");
    }
    private void packet(Wire.Packet p){
        if(p.type!=0x81)android.util.Log.i("SenseGPU",String.format(Locale.ROOT,"RX type=%02X seq=%d len=%d",p.type,p.seq,p.data.length));
        if(p.type==0x81&&p.data.length==19){mode=p.data[4]&255;flags=Wire.u16(p.data,5);
            String[] modes={"数字孪生","小球迷宫","环境监测","综合展示"};
            telemetry.setText(String.format(Locale.CHINA,"%s · %s\n环境 %.1f℃ / %.1f%% · %.1f FPS\n手机输入：%s",mode<4?modes[mode]:"未知模式",(flags&128)!=0?"远程已授权":"请打开开发板 SW2",Wire.s16(p.data,11)/100.,Wire.u16(p.data,13)/100.,Wire.u16(p.data,17)/100.,(flags&512)!=0?"有效":(flags&256)!=0?"已超时":"未接管"));
            if(phoneOn&&((flags&128)==0||mode!=1)){stopPhone(false);note("已退出手机控制，请重新选择游戏并授权");}
        }
        if(p.type==0x82){
            if(results.accept(p.data)){toast("本局通关，用时 "+ResultGate.u32(p.data,2)/1000.+" 秒");stopPhone(true);}
            else android.util.Log.i("SenseGPU","Historical/duplicate/unrelated result ignored");
            return;
        }
        if(p.type==0x17){android.util.Log.i("SenseGPU","Unexpected PHONE_INPUT echo ignored; awaiting ACK");return;}
        if(pending==null||p.seq!=pending.seq)return;
        boolean response=(pending.type==1&&p.type==0x84&&p.data.length==7&&p.data[0]==1)||(pending.type==2&&p.type==0x81&&p.data.length==19)||(pending.type==0x16&&p.type==0x16&&Arrays.equals(pending.data,p.data))||(p.type==0x80&&p.data.length==2&&(p.data[0]&255)==pending.type&&(p.data[1]&255)<4);
        if(!response)return;
        Command c=pending;pending=null;
        if(p.type==0x84){hasPhone=p.data.length==7&&(Wire.u16(p.data,1)&16)!=0;if(!hasPhone)note("开发板固件尚不支持手机姿态，需要更新 FPGA 镜像");}
        int result=p.type==0x80?p.data[1]&255:0;
        if(result==0){if(c.done!=null)c.done.run();}
        else{if(c.type==0x17)stopPhone(false);toast(result==3?"远程被拒绝，请打开 SW2":result==2?"开发板忙，请先进入游戏或暂停后再操作":"命令参数不受支持");}
        pump();
    }
    private void setMode(int m){results.stopped();stopPhone(true);command(0x10,new byte[]{(byte)m},()->{mode=m;note("模式切换成功");});}
    private void togglePhone(){
        if(phoneOn){stopPhone(true);return;}
        if(!session){toast("请先连接开发板");return;}if(!hasPhone){toast("需要支持手机姿态的 FPGA 固件");return;}
        if(mode!=1){toast("请先点击“小球迷宫”");return;}if((flags&128)==0){toast("请先打开开发板 SW2");return;}
        if(!sensorReady||SystemClock.elapsedRealtime()-sensorAt>300){toast("手机姿态传感器尚未准备好");return;}
        center();byte[] takeover=Wire.axes(true,0,0);takeover[0]=2;command(0x17,takeover,()->{phoneOn=true;if(!foreground){stopPhone(true);return;}arm.setText("停用手机控制");note("手机已接管，请点击“开始／继续”");});
    }
    private void stopPhone(boolean send){
        boolean was=phoneOn;phoneOn=false;if(arm!=null)arm.setText("启用手机控制");queue.removeIf(c->c.type==0x17);
        if(send&&was&&session&&gatt!=null){queue.addFirst(new Command(0x17,Wire.axes(false,0,0),null));pump();}
    }
    private void startGame(){command(0x13,new byte[]{1},()->{results.started();note("已发送开始／继续；控制数据有效时开发板运行");});}
    private void game(int action){results.stopped();command(0x13,new byte[]{(byte)action},()->note(action==0?"已暂停":"已重开，请点击开始／继续"));}
    private void view(int yaw,int pitch){viewYaw=Math.max(-18000,Math.min(18000,viewYaw+yaw*100));viewPitch=Math.max(-4500,Math.min(4500,viewPitch+pitch*100));sendView();}
    private void sendView(){command(0x12,Wire.words(viewYaw,viewPitch),()->note("视角已更新"));}
}
