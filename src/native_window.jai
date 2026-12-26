Wn :: #import "Windows";

Native_Window :: struct {
    handle: Wn.HWND;
    closed: bool;
    commands: [32] u32;
    count: int;
    command_targets:[32]s64;
    command_versions:[32]u64;
}

native_owner: *Native_Window;
native_paint_hook: #type (hwnd: Wn.HWND, message: u32, wp: Wn.WPARAM, lp: Wn.LPARAM) -> s64 #c_call;
native_key_hook: #type (message: *Wn.MSG) -> bool;
native_notify_hook: #type (window:Wn.HWND,wp:Wn.WPARAM,lp:Wn.LPARAM)->s64 #c_call;
native_external_command_hook:#type (window:Wn.HWND,wp:Wn.WPARAM,lp:Wn.LPARAM)->bool #c_call;
native_external_dialog_hook:#type (message:*Wn.MSG)->bool;

native_open :: (window: *Native_Window, title: string, width: s32, height: s32, visible := true, resizable := true) -> bool {
    native_owner = window;
    instance := Wn.GetModuleHandleW(null);
    name := native_wide("MemLabNativeWindow");
    wc: Wn.WNDCLASSEXW;
    wc.cbSize = size_of(Wn.WNDCLASSEXW);
    wc.style = Wn.CS_OWNDC;
    wc.lpfnWndProc = native_window_proc;
    wc.hInstance = instance;
    wc.hCursor = Wn.LoadCursorW(null, cast(*s16) Wn.IDC_ARROW);
    wc.hbrBackground = cast(Wn.HBRUSH) 16; // COLOR_BTNFACE + 1
    wc.lpszClassName = name;
    if Wn.RegisterClassExW(*wc) == 0 return false;
    style: u32 = Wn.WS_OVERLAPPEDWINDOW | Wn.WS_CLIPCHILDREN;
    if !resizable style &= ~(Wn.WS_THICKFRAME | Wn.WS_MAXIMIZEBOX);
    window.handle = Wn.CreateWindowExW(0, name, native_wide(title), style,
                                      65, 50, width, height, null, null, instance, null);
    if window.handle == null return false;
    if visible Wn.ShowWindow(window.handle, Wn.SW_SHOW);
    return true;
}

native_enqueue :: (command:u32,target:s64=0,version:u64=0) #no_context {
    if native_owner==null || native_owner.count>=native_owner.commands.count return;
    at:=native_owner.count;
    native_owner.commands[at]=command; native_owner.command_targets[at]=target; native_owner.command_versions[at]=version;
    native_owner.count+=1;
}
native_window_proc :: (hwnd: Wn.HWND, message: u32, wp: Wn.WPARAM, lp: Wn.LPARAM) -> s64 #c_call {
    if message==0x111 && native_external_command_hook!=null && native_external_command_hook(hwnd,wp,lp) return 0;
    if native_paint_hook != null {
        painted := native_paint_hook(hwnd, message, wp, lp);
        if painted != 0 return painted;
    }
    if message==0x4e && native_notify_hook!=null {
        result:=native_notify_hook(hwnd,wp,lp);
        if result!=0 return result;
    }
    if native_owner != null {
        if message == 0x10 {
            native_owner.closed = true;
            return 0;
        }
        control := cast,no_check(u32) wp & 0xFFFF;
        notification := wp >> 16;
        if message == 0x111 && control >= 100 && (notification == 0 || notification == 1) &&
           native_owner.count < native_owner.commands.count {
            native_enqueue(control);
            return 0;
        }
    }
    return Wn.DefWindowProcW(hwnd, message, wp, lp);
}

native_pump :: (keyboard_navigation: Wn.HWND = null) {
    msg: Wn.MSG;
    while Wn.PeekMessageW(*msg, null, 0, 0, 1) != 0 {
        if native_key_hook != null && native_key_hook(*msg) continue;
        if native_external_dialog_hook!=null && native_external_dialog_hook(*msg) continue;
        if keyboard_navigation != null && native_dialog_message(keyboard_navigation, *msg) != 0 continue;
        Wn.TranslateMessage(*msg);
        Wn.DispatchMessageW(*msg);
    }
}

native_wide :: (text: string) -> *u16 {
    length := Wn.MultiByteToWideChar(65001, 0, text.data, cast(s32) text.count, null, 0);
    wide := cast(*u16) talloc((cast(int) length + 1) * 2);
    if length != 0 Wn.MultiByteToWideChar(65001, 0, text.data, cast(s32) text.count, wide, length);
    wide[length] = 0;
    return wide;
}

// Window properties transport integers, never cross-process pointers. The
// index marker is installed last, after the publisher and token are ready.
GAME_PROPERTY :: "MemLab.PublishedGame.v1";

read_game_token :: (window: Wn.HWND) -> string {
    builder: String_Builder;
    defer reset(*builder);
    for 0..3 {
        part := cast(u64) get_game_property(window, native_wide(tprint("%.token.%", GAME_PROPERTY, it)));
        if part == 0 || part > 0x100000000 return "";
        for 0..7 append(*builder, HEX_DIGITS[((part-1) >> ((7-it)*4)) & 15]);
    }
    return builder_to_string(*builder,, temp);
}

get_game_property :: (window: Wn.HWND, name: *u16) -> Wn.HANDLE #foreign native_user "GetPropW";

#scope_file
native_user :: #system_library "user32";
native_dialog_message :: (window: Wn.HWND, message: *Wn.MSG) -> s32 #foreign native_user "IsDialogMessageW";
