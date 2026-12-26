Wn :: #import "Windows";

Native_Window :: struct {
    handle: Wn.HWND;
    closed: bool;
    commands: [32] u32;
    count: int;
}

native_owner: *Native_Window;
native_paint_hook: #type (hwnd: Wn.HWND, message: u32, wp: Wn.WPARAM, lp: Wn.LPARAM) -> s64 #c_call;

native_open :: (window: *Native_Window, title: string, width: s32, height: s32, visible := true, resizable := true) -> bool {
    native_owner = window;
    instance := Wn.GetModuleHandleW(null);
    name := native_wide("StandaloneGamesWindow");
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

native_window_proc :: (hwnd: Wn.HWND, message: u32, wp: Wn.WPARAM, lp: Wn.LPARAM) -> s64 #c_call {
    if native_paint_hook != null {
        painted := native_paint_hook(hwnd, message, wp, lp);
        if painted != 0 return painted;
    }
    if native_owner != null {
        if message == 0x10 {
            native_owner.closed = true;
            return 0;
        }
        if message == 0x111 && wp >= 100 && wp < 65536 && native_owner.count < native_owner.commands.count {
            native_owner.commands[native_owner.count] = cast,no_check(u32) wp;
            native_owner.count += 1;
            return 0;
        }
    }
    return Wn.DefWindowProcW(hwnd, message, wp, lp);
}

native_pump :: (keyboard_navigation: Wn.HWND = null) {
    msg: Wn.MSG;
    while Wn.PeekMessageW(*msg, null, 0, 0, 1) != 0 {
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

advertise_game :: (window: Wn.HWND, token: string) {
    for 0..3 {
        piece, ok := parse_unsigned(slice(token, it*8, 8), 16);
        if !ok || set_game_property(window, native_wide(tprint("%.token.%", GAME_PROPERTY, it)),
                                   cast(Wn.HANDLE) (piece + 1)) == 0 return;
    }
    set_game_property(window, native_wide(GAME_PROPERTY), cast(Wn.HANDLE) 1);
}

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
set_game_property :: (window: Wn.HWND, name: *u16, value: Wn.HANDLE) -> s32 #foreign native_user "SetPropW";
native_dialog_message :: (window: Wn.HWND, message: *Wn.MSG) -> s32 #foreign native_user "IsDialogMessageW";
