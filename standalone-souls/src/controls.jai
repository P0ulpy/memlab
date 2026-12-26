Game_Pad :: struct { buttons:u16; left_trigger:u8; right_trigger:u8; lx:s16; ly:s16; rx:s16; ry:s16; }
Game_Pad_State :: struct { packet:u32; pad:Game_Pad; }
#assert size_of(Game_Pad)==12;
#assert size_of(Game_Pad_State)==16;
Pad_Function :: #type (index:u32,state:*Game_Pad_State)->u32 #c_call;
Game_Controls :: struct { initialized:bool; module:Wn.HANDLE; read_pad:Pad_Function; keys:[256]bool; now:[256]bool; pad:u16; heavy:bool; captured:bool; }
control_edge :: (controls:*Game_Controls,key:int)->bool { return controls.now[key] && !controls.keys[key]; }
stick :: (value:s16)->float32 {
    n:=bound(cast(float32)value/32767,-1,1);
    if M.abs(n)<0.18 return 0;
    return (ifx n<0 then -1.0 else 1.0)*(M.abs(n)-0.18)/0.82;
}
controls_release :: (controls:*Game_Controls) {
    if !controls.captured return;
    Control_ClipCursor(null); Control_ShowCursor(1); controls.captured=false;
}
controls_deinit :: (controls:*Game_Controls) {
    controls_release(controls);
    if controls.module!=null Control_FreeLibrary(controls.module);
    controls.*=.{};
}
controls_read :: (controls:*Game_Controls,window:Wn.HWND,w:*World,dt:float32,token:string)->Input {
    c:Input;
    for 0..255 controls.now[it]=down(cast(s32)it);
    state:Game_Pad_State;
    if !controls.initialized {
        controls.initialized=true;
        controls.module=Control_LoadLibraryExW(native_wide("xinput1_4.dll"),null,0x800);
        if controls.module==null controls.module=Control_LoadLibraryExW(native_wide("xinput9_1_0.dll"),null,0x800);
        if controls.module!=null controls.read_pad=cast(Pad_Function)Control_GetProcAddress(controls.module,"XInputGetState\0".data);
    }
    if controls.read_pad==null || controls.read_pad(0,*state)!=0 state=.{};
    pad:=state.pad;
    defer { controls.keys=controls.now; controls.pad=pad.buttons; controls.heavy=pad.right_trigger>120; }
    if Wn.GetForegroundWindow()!=window { w.paused=true; controls_release(controls); return c; }
    pause:=control_edge(controls,27) || ((pad.buttons&0x10)!=0 && (controls.pad&0x10)==0);
    if pause w.paused=!w.paused;
    if w.paused && control_edge(controls,13) w.paused=false;
    if control_edge(controls,121) native_owner.closed=true; // F10
    if w.paused { controls_release(controls); return c; }
    c.restart=(control_edge(controls,13) || ((pad.buttons&0x1000)!=0 && (controls.pad&0x1000)==0)) && w.victorious;
    if control_edge(controls,67) CL.os_clipboard_set_text(token);
    rect:Wn.RECT; Wn.GetClientRect(window,*rect);
    origin:=Wn.POINT.{0,0}; Control_ClientToScreen(window,*origin);
    screen:=Wn.RECT.{origin.x,origin.y,origin.x+rect.right,origin.y+rect.bottom};
    center:=Wn.POINT.{origin.x+rect.right/2,origin.y+rect.bottom/2};
    if controls.captured {
        cursor:Wn.POINT; Control_GetCursorPos(*cursor);
        c.camera_x=bound(cast(float32)(cursor.x-center.x),-200,200)*0.0035;
        c.camera_y=bound(cast(float32)(cursor.y-center.y),-200,200)*0.0025;
    } else { Control_ShowCursor(0); controls.captured=true; }
    Control_ClipCursor(*screen); Control_SetCursorPos(center.x,center.y);
    c.camera_x+=(stick(pad.rx)*2.5+axis(39,37)*1.8)*dt;
    c.camera_y+=(-stick(pad.ry)*1.8+axis(40,38)*1.2)*dt;
    c.zoom= -control_wheel*0.65; control_wheel=0;
    c.x=bound(axis(68,65)+stick(pad.lx),-1,1);
    c.z=bound(axis(83,87)-stick(pad.ly),-1,1);
    c.heavy=control_edge(controls,75) || (control_edge(controls,1) && controls.now[16]) || (pad.right_trigger>120 && !controls.heavy);
    c.attack=(control_edge(controls,1) && !controls.now[16]) || control_edge(controls,74) || ((pad.buttons&0x200)!=0 && (controls.pad&0x200)==0);
    c.guard=controls.now[2] || controls.now[70] || (pad.buttons&0x100)!=0;
    c.dodge=control_edge(controls,32) || ((pad.buttons&0x2000)!=0 && (controls.pad&0x2000)==0);
    c.sprint=controls.now[16] || (pad.buttons&0x40)!=0;
    c.lock=control_edge(controls,81) || control_edge(controls,4) || ((pad.buttons&0x80)!=0 && (controls.pad&0x80)==0);
    c.cycle=control_edge(controls,9) || ((pad.buttons&8)!=0 && (controls.pad&8)==0);
    c.heal=control_edge(controls,82) || ((pad.buttons&0x4000)!=0 && (controls.pad&0x4000)==0);
    c.rest=control_edge(controls,69) || ((pad.buttons&0x1000)!=0 && (controls.pad&0x1000)==0);
    c.level=control_edge(controls,76) || ((pad.buttons&1)!=0 && (controls.pad&1)==0);
    c.upgrade=control_edge(controls,85);
    return c;
}
Control_MinMax :: struct { reserved:Wn.POINT; max_size:Wn.POINT; max_position:Wn.POINT; min_track:Wn.POINT; max_track:Wn.POINT; }
controls_message :: (_window:Wn.HWND,message:u32,wp:Wn.WPARAM,lp:Wn.LPARAM)->s64 #c_call {
    if message==0x24 && lp!=0 {
        info:=cast(*Control_MinMax)lp;
        bounds:=Wn.RECT.{0,0,640,480};
        Wn.AdjustWindowRectEx(*bounds,Wn.WS_OVERLAPPEDWINDOW|Wn.WS_CLIPCHILDREN,0,0);
        if info.min_track.x<bounds.right-bounds.left info.min_track.x=bounds.right-bounds.left;
        if info.min_track.y<bounds.bottom-bounds.top info.min_track.y=bounds.bottom-bounds.top;
        return 1;
    }
    if message==0x20A {
        control_wheel+=cast(float32)cast,no_check(s16)((wp>>16)&0xffff)/120;
        return 1;
    }
    return 0;
}
#scope_file
control_wheel:float32;
control_user :: #system_library "user32";
control_kernel :: #system_library "kernel32";
Control_LoadLibraryExW :: (name:*u16,file:Wn.HANDLE,flags:u32)->Wn.HANDLE #foreign control_kernel "LoadLibraryExW";
Control_GetProcAddress :: (module:Wn.HANDLE,name:*u8)->*void #foreign control_kernel "GetProcAddress";
Control_FreeLibrary :: (module:Wn.HANDLE)->s32 #foreign control_kernel "FreeLibrary";
Control_GetCursorPos :: (point:*Wn.POINT)->s32 #foreign control_user "GetCursorPos";
Control_SetCursorPos :: (x:s32,y:s32)->s32 #foreign control_user "SetCursorPos";
Control_ClientToScreen :: (window:Wn.HWND,point:*Wn.POINT)->s32 #foreign control_user "ClientToScreen";
Control_ClipCursor :: (rect:*Wn.RECT)->s32 #foreign control_user "ClipCursor";
Control_ShowCursor :: (show:s32)->s32 #foreign control_user "ShowCursor";
