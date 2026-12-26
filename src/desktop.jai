Desktop :: struct {
    window: Native_Window;
    app: *Inspector;
    token: Wn.HWND;
    running: Wn.HWND;
    publishers: [..] Wn.HWND;
    watches: Wn.HWND;
    results: Wn.HWND;
    output: Wn.HWND;
    status: Wn.HWND;
    kind: Wn.HWND;
    address: Wn.HWND;
    value: Wn.HWND;
    scan_mode: Wn.HWND;
    scan_value: Wn.HWND;
    scan_count: Wn.HWND;
    watch_count: Wn.HWND;
    watch_edit: Wn.HWND;
    watch_detail: Wn.HWND;
    selected_watch: u64;
    range_end: Wn.HWND;
    stride: Wn.HWND;
    command: Wn.HWND;
    result_start := 1;
    cached: string;
    connection_label: string;
}

Desktop_Action :: enum u32 {
    ATTACH :: 100; DETACH; FIND_RUNNING; ATTACH_RUNNING; OPEN; APPEND; SAVE;
    SET; GET_WATCH; FREEZE; MINIMUM; MAXIMUM; THAW; REMOVE; RENAME;
    FIRST; REFINE; UNDO; CLEAR; WATCH_RESULT; PREVIOUS; NEXT;
    PEEK; POKE; DUMP; POINTERS; WATCH; ADD_POINTER; REFRESH_SCAN; SCAN_SETTINGS; WATCH_SELECTED; RUN;
}

report_target: *String_Builder;

report :: (format: string, args: ..Any, to_standard_error := false) {
    if report_target != null print(report_target, format, ..args);
    else print(format, ..args, to_standard_error = to_standard_error);
}

desktop_main :: (app: *Inspector, test: bool, test_token: string) -> s32 {
    ui: Desktop;
    ui.app = app;
    theme_open();
    defer theme_close();
    if !native_open(*ui.window, "MemLab", 1120, 765, false, false) {
        print("Error: desktop window creation failed.\n");
        return 1;
    }
    defer Wn.DestroyWindow(ui.window.handle);
    defer free(ui.cached);
    defer array_free(ui.publishers);
    if !desktop_controls(*ui) return 1;
    if !test Wn.ShowWindow(ui.window.handle, Wn.SW_SHOW);
    if test {
        if test_token != "" {
            desktop_find_running(*ui);
            for ui.publishers if read_game_token(it) == test_token {
                desktop_message(ui.running, 0x14E, cast(u64) it_index, 0);
                if !desktop_attach_running(*ui) return 1;
                if !desktop_run(*ui, "watch u32 region+4 Resource") return 1;
                desktop_message(ui.watches, 0x186, 0, 0);
                desktop_action(*ui, .WATCH_SELECTED);
                if desktop_text(ui.watch_edit) == "" return 1;
                desktop_set(ui.watch_edit, "79");
                desktop_watches(*ui);
                if desktop_text(ui.watch_edit) != "79" return 1;
                desktop_action(*ui, .SET);
                if trim_space(desktop_text(ui.output)) != "Wrote 79." return 1;
                desktop_action(*ui, .GET_WATCH);
                if desktop_text(ui.watch_edit) != "79" return 1;
                print("PASS Native Jai desktop: discovered and attached to an independent publisher.\n");
                return 0;
            }
            print("Error: publisher was not discovered.\n");
            return 1;
        }
        desktop_message(ui.window.handle, 0x111, cast(u32) Desktop_Action.RUN, 0);
        if ui.window.count != 1 return 1;
        desktop_action(*ui, cast(Desktop_Action) ui.window.commands[0]);
        out := desktop_text(ui.output);
        if out.count == 0 || slice(out, 0, min(out.count, 8)) != "Session:" return 1;
        print("PASS Native Jai desktop: command dispatch.\n");
        return 0;
    }
    desktop_find_running(*ui);
    last_refresh: u64;
    while !ui.window.closed {
        mark := get_temporary_storage_mark();
        defer set_temporary_storage_mark(mark);
        native_pump(ui.window.handle);
        if ui.window.closed break;
        for 0..ui.window.count-1 {
            code := ui.window.commands[it];
            if code >= cast(u32) Desktop_Action.ATTACH && code <= cast(u32) Desktop_Action.RUN {
                desktop_action(*ui, cast(Desktop_Action) code);
            }
        }
        ui.window.count = 0;
        now := desktop_ticks();
        if now - last_refresh >= 350 {
            desktop_watches(*ui);
            last_refresh = now;
        }
        Wn.Sleep(16);
    }
    return 0;
}

desktop_controls :: (ui: *Desktop) -> bool {
    window := ui.window.handle;
    heading(window, "MemLab", 18, 10, 124, 38, desktop_theme.title);
    label(window, "Live memory inspector", 151, 23, 220);
    ui.status = heading(window, "Not connected", 760, 23, 306, 22, desktop_theme.heading);
    label(window, "Publisher", 26, 66, 104);
    ui.running = widget(window, "COMBOBOX", "", 0x00010003 | 0x00200000, 132, 62, 262, 280);
    button(window, "Find sessions", .FIND_RUNNING, 402, 62, 145);
    button(window, "Attach selected", .ATTACH_RUNNING, 555, 62, 120);
    button(window, "Detach", .DETACH, 683, 62, 72);
    label(window, "Session token", 26, 105, 104);
    ui.token = edit(window, "", 132, 101, 262);
    button(window, "Attach by token", .ATTACH, 402, 101, 145);
    label(window, "Attach to an opt-in publisher, then open a table.", 555, 105, 520);

    heading(window, "Cheat table", 26, 170, 120, 22, desktop_theme.heading);
    ui.watch_count = label(window, "No watches", 150, 170, 101);
    button(window, "Open table", .OPEN, 251, 165, 92);
    button(window, "Append", .APPEND, 349, 165, 83);
    button(window, "Save as", .SAVE, 438, 165, 96);
    heading(window, "Scan results", 565, 170, 123, 22, desktop_theme.heading);
    ui.scan_count = label(window, "No scan yet", 690, 170, 381);
    label(window,"Watch name",31,201,187);
    label(window,"Live value",252,201,122);
    label(window,"Type",390,201,73);
    label(window,"Freeze",466,201,68);
    ui.watches = widget(window,"LISTBOX","",0x00B10181,26,222,508,107,cast(u32) Desktop_Action.WATCH_SELECTED);
    tabs := s32.[112,181,219];
    desktop_message(ui.watches,0x192,tabs.count,cast(s64) tabs.data);
    ui.results = widget(window,"LISTBOX","",0x00B10101,565,202,509,184);
    desktop_message(ui.watches,0x30,cast(u64) desktop_theme.mono,1);
    desktop_message(ui.results,0x30,cast(u64) desktop_theme.mono,1);
    ui.watch_detail = label(window,"Select a watch to see its address and live value.",30,335,500);
    label(window,"Edit value",30,365,75);
    ui.watch_edit = edit(window,"",106,360,245);
    button(window,"Read live",.GET_WATCH,356,360,81);
    button(window,"Apply",.SET,443,360,91);
    button(window,"Freeze",.FREEZE,26,399,70);
    button(window,"Min",.MINIMUM,101,399,48);
    button(window,"Max",.MAXIMUM,154,399,48);
    button(window,"Unfreeze",.THAW,207,399,91);
    button(window,"Rename",.RENAME,303,399,108);
    button(window,"Remove",.REMOVE,416,399,118);
    button(window,"Add to table",.WATCH_RESULT,565,399,112);
    button(window,"Previous page",.PREVIOUS,683,399,111);
    button(window,"Next page",.NEXT,800,399,92);
    button(window,"Refresh",.REFRESH_SCAN,898,399,81);

    heading(window,"Memory tools",26,457,145,22,desktop_theme.heading);
    heading(window,"Scan controls",565,457,145,22,desktop_theme.heading);
    label(window,"Address",26,484,65);
    ui.address = edit(window,"region",92,480,132);
    label(window,"Type",231,484,45);
    ui.kind = dropdown(window, string.["u32","i32","u8","i8","u16","i16","u64","i64","f32","f64","text:16","bytes:4"],277,480,96);
    label(window,"Shared with scan",382,484,149);
    label(window,"Value / name",26,519,94);
    ui.value = edit(window,"",122,515,412);
    button(window,"Read",.PEEK,26,553,58);
    button(window,"Write",.POKE,89,553,58);
    button(window,"Watch",.WATCH,152,553,66);
    button(window,"Hex dump",.DUMP,223,553,82);
    button(window,"Find pointers",.POINTERS,310,553,111);
    button(window,"Add pointer",.ADD_POINTER,426,553,108);
    label(window,"Filter",565,484,53);
    ui.scan_mode = dropdown(window,string.["exact","unknown","between","gt","lt","changed","unchanged","increased","decreased","incby","decby","first changed","first unchanged"],621,480,134);
    label(window,"Scan value(s)",767,484,95);
    ui.scan_value = edit(window,"",866,480,208);
    label(window,"Range end",565,519,85);
    ui.range_end = edit(window,"region+FFF",651,515,119);
    label(window,"Stride",780,519,49);
    ui.stride = edit(window,"auto",831,515,61);
    button(window,"Apply range and stride",.SCAN_SETTINGS,901,515,173);
    button(window,"First scan",.FIRST,565,553,100);
    button(window,"Refine",.REFINE,671,553,78);
    button(window,"Undo",.UNDO,755,553,66);
    button(window,"Clear",.CLEAR,827,553,66);
    label(window,"Address is the range start.",565,586,373);
    label(window,"Advanced",26,621,88);
    ui.command = edit(window,"status",115,617,857);
    button(window,"Run",.RUN,982,617,92);
    ui.output = widget(window,"EDIT","Attach to a publisher, then open a table to begin.",0x00B00844,26,652,1048,57);
    return ui.watches != null && ui.results != null && ui.output != null && ui.command != null;
}

desktop_action :: (ui: *Desktop, action: Desktop_Action) {
    kind := desktop_text(ui.kind);
    address := desktop_text(ui.address);
    value := desktop_text(ui.value);
    scan_value := desktop_text(ui.scan_value);
    mode := trim_space(desktop_text(ui.scan_mode));
    if mode == "unknown" || mode == "changed" || mode == "unchanged" ||
       mode == "increased" || mode == "decreased" || mode == "first changed" ||
       mode == "first unchanged" || mode == "first increased" || mode == "first decreased" {
        scan_value = "";
    }
    command := "";
    if action == {
    case .WATCH_SELECTED;
        desktop_watches(ui);
        return;
    case .FIND_RUNNING;
        desktop_find_running(ui);
        return;
    case .ATTACH_RUNNING;
        desktop_attach_running(ui);
        return;
    case .ATTACH; command = tprint("attach %", trim_space(desktop_text(ui.token)));
    case .DETACH;
        command = "detach";
    case .OPEN; #through;
    case .APPEND; #through;
    case .SAVE;
        path := desktop_file(ui, action == .SAVE);
        if path == "" return;
        verb := ifx action == .OPEN then "open" else ifx action == .APPEND then "load" else "save";
        command = tprint("% \"%\"", verb, path);
    case .PEEK; command = tprint("peek % %", kind, address);
    case .POKE; command = tprint("poke % % %", kind, address, value);
    case .WATCH; command = tprint("watch % % \"%\"", kind, address, value);
    case .DUMP; command = tprint("dump % 128", address);
    case .POINTERS; command = tprint("find-pointers %", address);
    case .ADD_POINTER;
        if trim_space(value) == "" { desktop_set(ui.output, "Enter comma-separated hex offsets in Value / name (final hop first)."); return; }
        command = tprint("pointer % % %", kind, address, value);
    case .REFRESH_SCAN;
        desktop_results(ui);
        return;
    case .SCAN_SETTINGS;
        if desktop_run(ui, tprint("range % %", address, desktop_text(ui.range_end))) {
            if desktop_run(ui, tprint("stride %", desktop_text(ui.stride))) {
                desktop_set(ui.output,"Range and stride updated for the next initial scan.");
            }
        }
        return;
    case .FIRST;
        command = tprint("scan % % %", kind, mode, scan_value);
        ui.result_start = 1;
    case .REFINE;
        command = tprint("next % %", mode, scan_value);
        ui.result_start = 1;
    case .UNDO; command = "undo"; ui.result_start = 1;
    case .CLEAR; command = "reset"; ui.result_start = 1;
    case .PREVIOUS;
        ui.result_start = max(1, ui.result_start - 100);
        desktop_results(ui);
        return;
    case .NEXT;
        if ui.result_start + 100 <= ui.app.scan.current.count ui.result_start += 100;
        desktop_results(ui);
        return;
    case .WATCH_RESULT;
        selected := desktop_message(ui.results, 0x188, 0, 0);
        if selected >= 0 command = tprint("watch-result % \"%\"", ui.result_start + selected, value);
    case .RUN;
        command = desktop_text(ui.command);
    case;
        selected := desktop_message(ui.watches, 0x188, 0, 0);
        if selected >= 0 && selected < ui.app.watches.items.count {
            id := ui.app.watches.items[selected].id;
            if action == {
            case .GET_WATCH;
                snapshot: Region_Snapshot;
                live := region_snapshot(*ui.app.region, *snapshot);
                _, _, ready := watch_readout(*ui.app.watches.items[selected], *snapshot, live);
                if ready desktop_watch_details(ui, *snapshot, live, true);
                else desktop_set(ui.output, "The selected watch cannot be read right now.");
                return;
            case .SET; #through;
            case .RENAME;
                if ui.selected_watch != id {
                    desktop_watches(ui);
                    desktop_set(ui.output, "Watch changed. Check the selected row before applying an edit.");
                    return;
                }
                command = ifx action == .SET then tprint("set % %", id, desktop_text(ui.watch_edit))
                          else tprint("rename % \"%\"", id, desktop_text(ui.watch_edit));
            case .REMOVE; command = tprint("unwatch %", id);
            case;
                freeze := ifx action == .FREEZE then "exact" else ifx action == .MINIMUM then "min"
                          else ifx action == .MAXIMUM then "max" else "off";
                command = tprint("freeze % %", id, freeze);
            }
        }
    }
    if command == "" { desktop_set(ui.output, "Select a row first."); return; }
    desktop_run(ui, command);
}

desktop_find_running :: (ui: *Desktop) {
    desktop_message(ui.running, 0x14B, 0, 0); // CB_RESETCONTENT
    ui.publishers.count = 0;
    window: Wn.HWND;
    property := native_wide(GAME_PROPERTY);
    while true {
        window = next_desktop_window(null, window, null, null);
        if window == null break;
        id := cast(u64) get_game_property(window, property);
        if id == 0 || read_game_token(window) == "" continue;
        pid: u32;
        game_window_pid(window, *pid);
        row := tprint("% (PID %)", desktop_text(window), pid);
        desktop_message(ui.running, 0x143, 0, cast(s64) native_wide(row));
        array_add(*ui.publishers, window);
    }
    if ui.publishers.count != 0 desktop_message(ui.running, 0x14E, 0, 0);
    else desktop_set(ui.output, "No published sessions found. Start a publisher and refresh the list.");
}

desktop_attach_running :: (ui: *Desktop) -> bool {
    selected := desktop_message(ui.running, 0x147, 0, 0);
    if selected < 0 || selected >= ui.publishers.count {
        desktop_set(ui.output,"Select a running game first.");
        return false;
    }
    window := ui.publishers[selected];
    id := cast(u64) get_game_property(window, native_wide(GAME_PROPERTY));
    token := read_game_token(window);
    if id == 0 || token == "" {
        desktop_find_running(ui);
        desktop_set(ui.output,"The selected game has closed. Select a current session.");
        return false;
    }
    if !desktop_run(ui, tprint("attach %", token)) return false;
    desktop_set(ui.token, token);

    desktop_set(ui.output, tprint("Attached to %. Use Open table to load a cheat table.", desktop_text(window)));
    return true;
}

desktop_run :: (ui: *Desktop, command: string) -> bool {
    line := command;
    for line if it == 10 || it == 13 return false;
    verb := word(*line);
    builder: String_Builder;
    report_target = *builder;
    issue := run_command(ui.app, verb, line);
    report_target = null;
    reply := builder_to_string(*builder,, temp);
    if issue != "" desktop_set(ui.output, tprint("Error: %", issue));
    else desktop_set(ui.output, reply);
    if issue == "" && (verb == "open" || verb == "unwatch" || verb == "attach" || verb == "detach") {
        desktop_message(ui.watches, 0x186, 0xffffffffffffffff, 0);
    }
    desktop_watches(ui);
    if verb == "scan" || verb == "next" || verb == "undo" || verb == "reset" || verb == "attach" || verb == "detach" {
        desktop_results(ui);
    }
    return issue == "";
}

desktop_watches :: (ui: *Desktop) {
    snapshot: Region_Snapshot;
    live := region_snapshot(*ui.app.region, *snapshot);
    connection := ifx live then "Connected / published region" else "Not connected";
    if connection != ui.connection_label {
        desktop_set(ui.status, connection);
        ui.connection_label = connection;
    }
    builder: String_Builder;
    for *item: ui.app.watches.items {
        value, _, _ := watch_readout(item, *snapshot, live);
        print(*builder,"%\t%\t%\t%\n", desktop_cell(literal_text(item.label), 24),
              desktop_cell(value, 14), type_name(item.field), item.freeze);
    }
    content := builder_to_string(*builder,, temp);
    desktop_watch_details(ui, *snapshot, live);
    if content == ui.cached return;
    count := ui.app.watches.items.count;
    desktop_set(ui.watch_count, ifx count == 0 then "No watches" else tprint("% watches", count));
    free(ui.cached);
    ui.cached = copy_string(content);
    selected := desktop_message(ui.watches, 0x188, 0, 0);
    desktop_list(ui.watches, content, selected);
}

desktop_cell :: (text: string, limit: int) -> string {
    if text.count <= limit return text;
    end := limit - 3;
    while end > 0 && (text[end] & 0xC0) == 0x80 end -= 1;
    return tprint("%...", slice(text,0,end));
}

desktop_watch_details :: (ui: *Desktop, snapshot: *Region_Snapshot, live: bool, reload := false) {
    selected := desktop_message(ui.watches, 0x188, 0, 0);
    if selected < 0 || selected >= ui.app.watches.items.count {
        if ui.selected_watch != 0 {
            desktop_set(ui.watch_edit, "");
            desktop_set(ui.watch_detail, "Select a watch to see its address and live value.");
        }
        ui.selected_watch = 0;
        return;
    }
    item := *ui.app.watches.items[selected];
    value, address, ready := watch_readout(item, snapshot, live);
    detail := tprint("%  |  %  |  Live: %", desktop_cell(literal_text(item.label), 24), address, desktop_cell(value, 23));
    if desktop_text(ui.watch_detail) != detail desktop_set(ui.watch_detail, detail);
    if reload || item.id != ui.selected_watch {
        desktop_set(ui.watch_edit, ifx ready then value else "");
        ui.selected_watch = item.id;
    }
}

desktop_results :: (ui: *Desktop) {
    builder: String_Builder;
    report_target = *builder;
    page := Page.{start = ui.result_start-1, count = 100};
    issue := list_results(ui.app, page);
    report_target = null;
    content := builder_to_string(*builder,, temp);
    desktop_message(ui.results, 0x184, 0, 0);
    if issue == "" {
        first := 0;
        while first < content.count && content[first] != 10 first += 1;
        if first < content.count desktop_list(ui.results, slice(content,first+1,content.count-first-1), -1);
        count := ui.app.scan.current.count;
        desktop_set(ui.scan_count, ifx count == 0 then "No matches" else
                    tprint("%-% of % matches", ui.result_start, min(count,ui.result_start+99), count));
    } else desktop_set(ui.scan_count, "No scan yet");
}

desktop_list :: (list: Wn.HWND, content: string, selection: s64) {
    desktop_message(list, 0xB, 0, 0);
    top := desktop_message(list, 0x18E, 0, 0);
    desktop_message(list, 0x184, 0, 0);
    from := 0;
    extent := 0;
    for content if it == 10 {
        row := trim_space(slice(content, from, it_index-from));
        if row != "" {
            desktop_message(list, 0x180, 0, cast(s64) native_wide(row));
            extent = max(extent, row.count * 8 + 16);
        }
        from = it_index + 1;
    }
    desktop_message(list, 0x186, cast,no_check(u64) selection, 0);
    desktop_message(list, 0x194, cast(u64) extent, 0);
    desktop_message(list, 0x197, cast,no_check(u64) top, 0);
    desktop_message(list, 0xB, 1, 0);
    desktop_invalidate(list, null, 1);
}

desktop_file :: (ui: *Desktop, saving: bool) -> string {
    buffer: [4096] u16;
    dialog: Wn.OPENFILENAMEW;
    dialog.lStructSize = size_of(Wn.OPENFILENAMEW);
    dialog.hwndOwner = ui.window.handle;
    dialog.lpstrFilter = native_wide("Cheat Tables (*.CT)\0*.CT\0All files\0*.*\0");
    dialog.lpstrFile = buffer.data;
    dialog.nMaxFile = buffer.count;
    dialog.lpstrDefExt = native_wide("CT");
    dialog.Flags = ifx saving then 0x00080808 else 0x00081808;
    accepted := ifx saving then Wn.GetSaveFileNameW(*dialog) else Wn.GetOpenFileNameW(*dialog);
    if accepted == 0 return "";
    length := 0;
    while length < buffer.count && buffer[length] != 0 length += 1;
    path, _ := wide_to_utf8(buffer.data, length);
    return path;
}

label :: (parent: Wn.HWND, text: string, x: s32, y: s32, width: s32) -> Wn.HWND {
    return widget(parent,"STATIC",text,0,x,y,width,22);
}
heading :: (parent: Wn.HWND, text: string, x: s32, y: s32, width: s32, height: s32, font: Wn.HANDLE) -> Wn.HWND {
    control := widget(parent,"STATIC",text,0,x,y,width,height);
    if font != null desktop_message(control,0x30,cast(u64) font,1);
    return control;
}
dropdown :: (parent: Wn.HWND, values: [] string, x: s32, y: s32, width: s32) -> Wn.HWND {
    control := widget(parent,"COMBOBOX","",0x00210002,x,y,width,250);
    for values desktop_message(control,0x143,0,cast(s64) native_wide(it));
    desktop_message(control,0x14E,0,0);
    return control;
}
edit :: (parent: Wn.HWND, text: string, x: s32, y: s32, width: s32) -> Wn.HWND {
    return widget(parent,"EDIT",text,0x00810080,x,y,width,27);
}
button :: (parent: Wn.HWND, text: string, id: Desktop_Action, x: s32, y: s32, width: s32) {
    widget(parent,"BUTTON",text,0x1000B,x,y,width,29,cast(u32) id);
}
widget :: (parent: Wn.HWND, class: string, text: string, style: u32, x: s32, y: s32, width: s32, height: s32, id: u32 = 0) -> Wn.HWND {
    control := Wn.CreateWindowExW(0,native_wide(class),native_wide(text),style | 0x50000000,x,y,width,height,
                                 parent,cast(Wn.HMENU) cast(u64) id,Wn.GetModuleHandleW(null),null);
    font := ifx desktop_theme.text != null then desktop_theme.text else Wn.GetStockObject(17);
    if control != null desktop_message(control,0x30,cast(u64) font,1);
    return control;
}
desktop_text :: (control: Wn.HWND) -> string {
    wide: [4096] u16;
    length := desktop_read(control,wide.data,wide.count);
    result, _ := wide_to_utf8(wide.data, length);
    return result;
}
desktop_set :: (control: Wn.HWND, text: string) {
    builder: String_Builder;
    for text {
        if it == 10 append(*builder,cast(u8) 13);
        append(*builder,it);
    }
    Wn.SetWindowTextW(control, native_wide(builder_to_string(*builder,,temp)));
}

#scope_file
desktop_user :: #system_library "user32";
desktop_kernel :: #system_library "kernel32";
desktop_message :: (window: Wn.HWND, message: u32, wp: u64, lp: s64) -> s64 #foreign desktop_user "SendMessageW";
desktop_read :: (window: Wn.HWND, value: *u16, count: s32) -> s32 #foreign desktop_user "GetWindowTextW";
next_desktop_window :: (parent: Wn.HWND, previous: Wn.HWND, class: *u16, title: *u16) -> Wn.HWND #foreign desktop_user "FindWindowExW";
game_window_pid :: (window: Wn.HWND, pid: *u32) -> u32 #foreign desktop_user "GetWindowThreadProcessId";
desktop_invalidate :: (window: Wn.HWND, rect: *Wn.RECT, erase: s32) -> s32 #foreign desktop_user "InvalidateRect";
desktop_ticks :: () -> u64 #foreign desktop_kernel "GetTickCount64";
