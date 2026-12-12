package org.nemesis.socksproxy;

import android.app.Activity;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.net.LocalSocket;
import android.net.LocalSocketAddress;
import android.os.Bundle;
import android.os.Handler;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class MainActivity extends Activity {
    private static final String DEFAULT_IP = "172.20.10.1";
    private static final String DEFAULT_PORT = "9876";
    private static final int BG=0xff0b121d, PANEL=0xff1c2a3a, ACCENT=0xff54e0d3,
        WHITE=0xfff4f8ff, MUTED=0xffaebfd1, WARNING=0xffffc47e;
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private final Handler handler=new Handler();
    private TextView address, port, field, status, detail;
    private boolean replace, edited, busy, visible;
    private float scale;
    private String pending;
    private final Runnable poll = new Runnable() {
        public void run() { if (visible && !busy) send("GET"); }
    };

    private int px(int units) { return Math.round(scale*units); }
    private LinearLayout row(LinearLayout parent, boolean horizontal, float weight) {
        LinearLayout l=new LinearLayout(this);
        l.setOrientation(horizontal ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        if (parent!=null) add(parent,l,weight);
        return l;
    }
    private void add(LinearLayout parent, View view, float weight) {
        boolean h=parent.getOrientation()==LinearLayout.HORIZONTAL;
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(h?0:-1,h?-1:0,weight);
        p.setMargins(px(4),px(3),px(4),px(3));
        parent.addView(view,p);
    }
    private TextView label(LinearLayout parent, String s, int size, float weight) {
        TextView v=new TextView(this);
        v.setText(s);
        v.setTextSize(TypedValue.COMPLEX_UNIT_PX,px(size));
        v.setTextColor(WHITE);
        v.setGravity(Gravity.CENTER_VERTICAL);
        v.setIncludeFontPadding(false);
        v.setPadding(px(8),0,px(8),0);
        add(parent,v,weight);
        return v;
    }
    private GradientDrawable box(int color, boolean selected) {
        GradientDrawable d=new GradientDrawable();
        d.setColor(color);
        d.setCornerRadius(px(9));
        if (selected) d.setStroke(px(2),ACCENT);
        return d;
    }
    private TextView button(LinearLayout parent,String s,int size,float weight,int color,View.OnClickListener click) {
        TextView v=label(parent,s,size,weight);
        v.setGravity(Gravity.CENTER);
        v.setTypeface(Typeface.DEFAULT_BOLD);
        StateListDrawable bg=new StateListDrawable();
        bg.addState(new int[]{android.R.attr.state_pressed},box(0xff428090,false));
        bg.addState(new int[]{},box(color,false));
        v.setBackground(bg);
        v.setOnClickListener(click);
        return v;
    }
    private void select(TextView v) {
        field=v;
        replace=true;
        address.setBackground(box(PANEL,v==address));
        port.setBackground(box(PANEL,v==port));
    }
    private void digit(String key) {
        String value=field.getText().toString();
        if ("DEL".equals(key)) {
            value=value.substring(0,Math.max(0,value.length()-1));
        } else {
            if (".".equals(key) && field==port) return;
            if (replace) value="";
            if (value.length()>=(field==port?5:15)) return;
            value+=key;
        }
        replace=false;
        edited=true;
        field.setText(value);
        detail.setText("Tap Connect to save and apply.");
    }
    private void connect() {
        String host=address.getText().toString(), p=port.getText().toString();
        String[] parts=host.split("\\.",-1);
        boolean valid=parts.length==4 && p.matches("[1-9][0-9]{0,4}") && Integer.parseInt(p)<=65535;
        for (String part:parts) valid=valid && part.matches("0|[1-9][0-9]{0,2}") && Integer.parseInt(part)<=255;
        if (!valid) { detail.setText("Check the IPv4 address and port (1–65535)."); return; }
        send("ON "+host+":"+p);
    }

    @Override public void onCreate(Bundle b) {
        super.onCreate(b);
        android.util.DisplayMetrics m=getResources().getDisplayMetrics();
        scale=Math.min(m.widthPixels/900f,m.heightPixels/440f);
        LinearLayout root=row(null,false,0);
        root.setBackgroundColor(BG);
        root.setPadding(px(17),px(10),px(17),px(10));
        LinearLayout header=row(root,true,60);
        button(header,"Back",20,110,PANEL,v->finish());
        label(header,"SOCKS5 Proxy",27,300).setTypeface(Typeface.DEFAULT_BOLD);
        status=label(header,"Checking service",19,450);
        status.setGravity(Gravity.RIGHT|Gravity.CENTER_VERTICAL);
        LinearLayout body=row(root,true,350);
        LinearLayout settings=row(body,false,510);
        label(settings,"PROXY ADDRESS",16,31).setTextColor(MUTED);
        address=label(settings,DEFAULT_IP,32,65);
        address.setOnClickListener(v->select(address));
        LinearLayout labels=row(settings,true,32);
        label(labels,"PORT",16,1).setTextColor(MUTED);
        LinearLayout line=row(settings,true,62);
        port=label(line,DEFAULT_PORT,29,1);
        port.setOnClickListener(v->select(port));
        button(line,"Use default",19,1,PANEL,v->{
            address.setText(DEFAULT_IP); port.setText(DEFAULT_PORT); select(address); edited=true;
            detail.setText("Tap Connect to use the default server.");
        });
        detail=label(settings,"",17,67);
        detail.setTextColor(MUTED);
        LinearLayout actions=row(settings,true,72);
        button(actions,"Turn off",21,1,PANEL,v->send("STOP"));
        TextView action=button(actions,"Connect",22,1.25f,ACCENT,v->connect());
        action.setTextColor(BG);
        LinearLayout keypad=row(body,false,335);
        String[] keys={"1","2","3","4","5","6","7","8","9",".","0","DEL"};
        for(int i=0;i<4;i++){
            LinearLayout keysRow=row(keypad,true,1);
            for(int j=0;j<3;j++){
                final String key=keys[i*3+j];
                button(keysRow,key,26,1,PANEL,v->digit(key));
            }
        }
        select(address);
        setContentView(root);
    }

    private String rpc(String command) throws Exception {
        LocalSocket socket=new LocalSocket();
        try {
            socket.connect(new LocalSocketAddress("org.nemesis.socksproxy.control",LocalSocketAddress.Namespace.ABSTRACT));
            socket.setSoTimeout(3500);
            if(socket.getPeerCredentials().getUid()!=0) throw new SecurityException();
            socket.getOutputStream().write((command+"\n").getBytes("UTF-8"));
            return new BufferedReader(new InputStreamReader(socket.getInputStream(),"UTF-8")).readLine();
        } finally { socket.close(); }
    }
    private void send(final String command) {
        if(busy) {
            if(!"GET".equals(command)) pending=command;
            return;
        }
        busy=true;
        handler.removeCallbacks(poll);
        worker.execute(()->{
            String result=null;
            try {result=rpc(command);} catch(Exception ignored) {}
            final String reply=result;
            handler.post(()->{
                busy=false;
                if(pending!=null && !worker.isShutdown()){
                    String next=pending;
                    pending=null;
                    send(next);
                    return;
                }
                if(!visible)return;
                if(reply==null || reply.startsWith("ERR ")){
                    status.setText(reply==null?"Service unavailable":reply.substring(4));
                    status.setTextColor(WARNING);
                } else {
                    String[] fields=reply.split(" ",3);
                    boolean enabled="ON".equals(fields[0]);
                    if(!"GET".equals(command))edited=false;
                    if(!edited){
                        String[] addr=fields[1].split(":");
                        address.setText(addr[0]);port.setText(addr[1]);
                        detail.setText(enabled?"Saved "+fields[1]+" • Direct when disconnected":
                            "No authentication. DNS and UDP need a SOCKS5 UDP relay.");
                    }
                    status.setText(fields[2]);
                    status.setTextColor("Connected".equals(fields[2])?ACCENT:enabled?WARNING:MUTED);
                }
                handler.postDelayed(poll,2000);
            });
        });
    }
    @Override protected void onResume(){super.onResume();visible=true;poll.run();}
    @Override protected void onPause(){visible=false;handler.removeCallbacks(poll);super.onPause();}
    @Override protected void onDestroy(){worker.shutdown();super.onDestroy();}
}
