// Win32 painting only: the native controls still own keyboard navigation,
// text editing, selection, clipboard behavior, and command dispatch.
Desktop_Theme :: struct {
    canvas: Wn.HBRUSH;
    card: Wn.HBRUSH;
    input: Wn.HBRUSH;
    primary: Wn.HBRUSH;
    secondary: Wn.HBRUSH;
    pressed: Wn.HBRUSH;
    focus: Wn.HBRUSH;
    text: Wn.HANDLE;
    heading: Wn.HANDLE;
    title: Wn.HANDLE;
    mono: Wn.HANDLE;
}

desktop_theme: Desktop_Theme;

theme_open :: () {
    desktop_theme.canvas = Wn.CreateSolidBrush(0x211810);
    desktop_theme.card = Wn.CreateSolidBrush(0x2F241A);
    desktop_theme.input = Wn.CreateSolidBrush(0x382B20);
    desktop_theme.primary = Wn.CreateSolidBrush(0xC9E88A);
    desktop_theme.secondary = Wn.CreateSolidBrush(0x594433);
    desktop_theme.pressed = Wn.CreateSolidBrush(0x785C46);
    desktop_theme.focus = Wn.CreateSolidBrush(0xE2F8C0);
    desktop_theme.text = theme_font("Segoe UI", 16, 400);
    desktop_theme.heading = theme_font("Segoe UI", 16, 700);
    desktop_theme.title = theme_font("Segoe UI", 29, 700);
    desktop_theme.mono = theme_font("Consolas", 15, 400);
    native_paint_hook = theme_paint;
}

theme_close :: () {
    native_paint_hook = null;
    using desktop_theme;
    for Wn.HANDLE.[canvas, card, input, primary, secondary, pressed, focus, text, heading, title, mono] {
        if it != null Wn.DeleteObject(it);
    }
}

theme_font :: (face: string, pixels: s32, weight: s32) -> Wn.HANDLE {
    return make_font(-pixels, 0, 0, 0, weight, 0, 0, 0, 1, 0, 0, 5, 0, native_wide(face));
}

theme_paint :: (hwnd: Wn.HWND, message: u32, wp: Wn.WPARAM, lp: Wn.LPARAM) -> s64 #c_call {
    if message == 0x24 && lp != 0 { // WM_GETMINMAXINFO
        info := cast(*Desktop_Min_Max) lp;
        minimum := desktop_min_frame();
        width := minimum.right-minimum.left;
        height := minimum.bottom-minimum.top;
        if info.min_track.x < width info.min_track.x = width;
        if info.min_track.y < height info.min_track.y = height;
        return 1;
    }
    if message == 0x5 && wp != 1 { // WM_SIZE, excluding SIZE_MINIMIZED
        desktop_layout();
        return 1;
    }
    if message == 0x14 { // WM_ERASEBKGND
        bounds: Wn.RECT;
        Wn.GetClientRect(hwnd, *bounds);
        dc := cast(Wn.HDC) wp;
        fill_rect(dc, *bounds, desktop_theme.canvas);
        page := Wn.RECT.{16, 105, bounds.right-14, desktop_output_top(bounds.bottom)-12};
        fill_rect(dc, *page, desktop_theme.card);
        return 1;
    }
    if message == 0x133 || message == 0x134 || message == 0x138 {
        dc := cast(Wn.HDC) wp;
        set_text_color(dc, 0xF5EEE4);
        if message == 0x138 {
            set_background_mode(dc, 1);
            return cast(s64) desktop_theme.card;
        }
        set_background_color(dc, 0x382B20);
        return cast(s64) desktop_theme.input;
    }
    if message != 0x2B || lp == 0 return 0; // WM_DRAWITEM
    item := cast(*Desktop_Draw_Item) lp;
    if item.kind != 4 return 0; // ODT_BUTTON
    prominent := item.id == cast(u32) Desktop_Action.ATTACH_RUNNING || item.id == cast(u32) Desktop_Action.OPEN ||
                 item.id == cast(u32) Desktop_Action.SET || item.id == cast(u32) Desktop_Action.FIRST;
    active_tab := item.id == cast(u32) Desktop_Action.TAB_SESSIONS + cast(u32) desktop_current_tab;
    prominent = prominent || active_tab;
    fill := ifx prominent then desktop_theme.primary else desktop_theme.secondary;
    if (item.state & 1) != 0 fill = desktop_theme.pressed;
    fill_rect(item.dc, *item.bounds, fill);
    if (item.state & 16) != 0 frame_rect(item.dc, *item.bounds, desktop_theme.focus);
    prior := Wn.SelectObject(item.dc, desktop_theme.text);
    set_background_mode(item.dc, 1);
    set_text_color(item.dc, ifx prominent && (item.state & 1) == 0 then 0x201A11 else 0xF5EEE4);
    caption: [96] u16;
    length := theme_read_text(item.window, caption.data, caption.count);
    draw_text(item.dc, caption.data, length, *item.bounds, 0x825);
    if prior != null Wn.SelectObject(item.dc, prior);
    return 1;
}

#scope_file
Desktop_Min_Max :: struct {
    reserved: Wn.POINT;
    max_size: Wn.POINT;
    max_position: Wn.POINT;
    min_track: Wn.POINT;
    max_track: Wn.POINT;
}
Desktop_Draw_Item :: struct {
    kind: u32;
    id: u32;
    index: u32;
    action: u32;
    state: u32;
    window: Wn.HWND;
    dc: Wn.HDC;
    bounds: Wn.RECT;
    data: u64;
}

theme_user :: #system_library "user32";
theme_gdi :: #system_library "gdi32";
fill_rect :: (dc: Wn.HDC, bounds: *Wn.RECT, brush: Wn.HBRUSH) -> s32 #foreign theme_user "FillRect";
frame_rect :: (dc: Wn.HDC, bounds: *Wn.RECT, brush: Wn.HBRUSH) -> s32 #foreign theme_user "FrameRect";
draw_text :: (dc: Wn.HDC, text: *u16, length: s32, bounds: *Wn.RECT, options: u32) -> s32 #foreign theme_user "DrawTextW";
theme_read_text :: (hwnd: Wn.HWND, text: *u16, capacity: s32) -> s32 #foreign theme_user "GetWindowTextW";
set_text_color :: (dc: Wn.HDC, value: u32) -> u32 #foreign theme_gdi "SetTextColor";
set_background_color :: (dc: Wn.HDC, value: u32) -> u32 #foreign theme_gdi "SetBkColor";
set_background_mode :: (dc: Wn.HDC, mode: s32) -> s32 #foreign theme_gdi "SetBkMode";
make_font :: (height: s32, width: s32, angle: s32, orientation: s32, weight: s32, italic: u32, underline: u32,
              strike: u32, charset: u32, out_precision: u32, clip_precision: u32, quality: u32,
              family: u32, name: *u16) -> Wn.HANDLE #foreign theme_gdi "CreateFontW";
