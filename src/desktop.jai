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
    scan_type: Wn.HWND;
    range_start: Wn.HWND;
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
    pid: Wn.HWND;
    audit_list: Wn.HWND;
    audit_detail: Wn.HWND;
    audit_search: Wn.HWND;
    audit_filter: Wn.HWND;
    audit_count: Wn.HWND;
    audit_rows: [..] int;
    audit_revision: u64;
    tree_nodes:[..]*void;
    tree_manual:[..]Tree_Manual;
    tree_expanded:[..]bool;
    tree_revision:u64;
    tree_generation:u64;
    tree_watch_count:int = -1;
    tree_dirty:bool;
    tree_show_hidden:bool;
    tree_hidden_button:Wn.HWND;
    dropdown_test_mode:int;
}

Desktop_Tab :: enum { SESSIONS; TABLE; SCAN; MEMORY; COMMAND; AUDIT; }
DESKTOP_MIN_WIDTH :: 1100;
DESKTOP_MIN_HEIGHT :: 610;
DESKTOP_DEFAULT_HEIGHT :: 715;
Desktop_Anchor :: struct { window: Wn.HWND; x: s32; y: s32; width: s32; height: s32; }
desktop_pages: [6] [..] Wn.HWND;
desktop_bottom_rows: [..] Desktop_Anchor;
desktop_anchor_bottom := false;
desktop_tab_buttons: [6] Wn.HWND;
desktop_build_page := -1;
desktop_current_tab: Desktop_Tab;
desktop_window: *Desktop;

Desktop_Action :: enum u32 {
    ATTACH :: 100; DETACH; FIND_RUNNING; ATTACH_RUNNING; OPEN; APPEND; SAVE;
    SET; GET_WATCH; FREEZE; MINIMUM; MAXIMUM; THAW; REMOVE; RENAME;
    FIRST; REFINE; UNDO; CLEAR; WATCH_RESULT; PREVIOUS; NEXT;
    PEEK; POKE; DUMP; POINTERS; WATCH; ADD_POINTER; REFRESH_SCAN; SCAN_SETTINGS; WATCH_SELECTED; RUN;
    TAB_SESSIONS; TAB_TABLE; TAB_SCAN; TAB_MEMORY; TAB_COMMAND; TAB_AUDIT;
    AUDIT_REFRESH; AUDIT_SELECTED; AUDIT_WATCH; AUDIT_ENABLE; AUDIT_DISABLE; LOAD_LUA; ATTACH_PID; TREE_ACTIVATE; TREE_TOGGLE; TREE_HIDDEN; CHOOSE_VALUE; ACTION_END;
}

report_target: *String_Builder;

report :: (format: string, args: ..Any, to_standard_error := false) {
    if report_target != null print(report_target, format, ..args);
    else print(format, ..args, to_standard_error = to_standard_error);
}

desktop_main :: (app: *Inspector, test: bool, test_token: string, test_table: string = "", test_runtime:string="") -> s32 {
    ui: Desktop;
    ui.app = app;
    desktop_window = *ui;
    native_key_hook = desktop_shortcut;
    native_notify_hook=desktop_tree_notify;
    defer {
        native_key_hook = null;
        native_notify_hook=null;
        desktop_window = null;
        for *page: desktop_pages array_free(page.*);
        array_free(desktop_bottom_rows);
    }
    theme_open();
    defer theme_close();
    minimum := desktop_min_frame();
    height := minimum.bottom-minimum.top + DESKTOP_DEFAULT_HEIGHT-DESKTOP_MIN_HEIGHT;
    if !native_open(*ui.window, "MemLab", minimum.right-minimum.left, height, false) {
        print("Error: desktop window creation failed.\n");
        return 1;
    }
    defer Wn.DestroyWindow(ui.window.handle);
    defer free(ui.cached);
    defer free(ui.connection_label);
    defer array_free(ui.tree_nodes);
    defer array_free(ui.tree_manual);
    defer array_free(ui.tree_expanded);
    defer array_free(ui.publishers);
    defer array_free(ui.audit_rows);
    if !desktop_tree_init() || !desktop_controls(*ui) return 1;
    if !test Wn.ShowWindow(ui.window.handle, Wn.SW_SHOW);
    if test {
        if test_table!="" return desktop_audit_test(*ui,test_table,test_token,test_runtime);
        if test_token != "" {
            desktop_find_running(*ui);
            for ui.publishers if read_game_token(it) == test_token {
                desktop_message(ui.running, 0x14E, cast(u64) it_index, 0);
                if !desktop_attach_running(*ui) return 1;
                if !desktop_run(*ui, "watch u32 region+4 Resource") return 1;
                desktop_select_watch(*ui,0);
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
        before, after, shrunk, frame: Wn.RECT;
        Wn.GetWindowRect(ui.watches, *before);
        Wn.GetWindowRect(ui.window.handle, *frame);
        desktop_move(ui.window.handle, frame.left, frame.top, frame.right-frame.left+120, frame.bottom-frame.top+80, 0);
        desktop_switch(.TABLE);
        Wn.GetWindowRect(ui.watches, *after);
        if after.right-after.left <= before.right-before.left || after.bottom-after.top <= before.bottom-before.top return 1;
        desktop_move(ui.window.handle, frame.left, frame.top, frame.right-frame.left,
                     frame.bottom-frame.top-80, 0);
        Wn.GetWindowRect(ui.watches, *shrunk);
        if shrunk.bottom-shrunk.top >= before.bottom-before.top return 1;
        print("PASS Native Jai desktop: command dispatch and resizable watch layout.\n");
        return 0;
    }
    desktop_find_running(*ui);
    last_refresh: u64;
    while !ui.window.closed {
        mark := get_temporary_storage_mark();
        defer set_temporary_storage_mark(mark);
        native_pump(ui.window.handle);
        if ui.window.closed break;
        desktop_dispatch_commands(*ui);
        if ui.app.lua.state!=null {
            T.lock(*ui.app.gate); timer_issue:=lua_pump_timers(ui.app); T.unlock(*ui.app.gate);
            if timer_issue!="" desktop_set(ui.output,timer_issue);
        }
        now := desktop_ticks();
        if now - last_refresh >= 350 {
            desktop_watches(*ui);
            last_refresh = now;
        }
        Wn.Sleep(16);
    }
    return 0;
}

desktop_dispatch_commands :: (ui:*Desktop) {
    // Snapshot before callbacks/modal dialogs can enqueue another command.
    commands:=ui.window.commands;targets:=ui.window.command_targets;versions:=ui.window.command_versions;
    count:=ui.window.count;ui.window.count=0;
    for 0..count-1 {
        if ui.window.closed break;
        code:=commands[it];
        if code==cast(u32)Desktop_Action.TREE_ACTIVATE desktop_tree_activate(ui,targets[it],versions[it]);
        else if code>=cast(u32)Desktop_Action.ATTACH && code<cast(u32)Desktop_Action.ACTION_END desktop_action(ui,cast(Desktop_Action)code);
    }
}
desktop_controls :: (ui: *Desktop) -> bool {
    window := ui.window.handle;
    heading(window, "MemLab", 20, 12, 150, 38, desktop_theme.title);
    ui.status = heading(window, "Not connected", 752, 24, 320, 24, desktop_theme.heading);
    names := string.["1  Sessions","2  Cheat table","3  Scan","4  Memory","5  Commands","6  Table entries"];
    for names desktop_tab_buttons[it_index] = button(window,it,
        cast(Desktop_Action) (cast(int) Desktop_Action.TAB_SESSIONS + it_index),26 + cast(s32) it_index*154,61,144);

    desktop_build_page = cast(int) Desktop_Tab.SESSIONS;
    heading(window,"Published sessions",30,119,300,26,desktop_theme.heading);
    label(window,"Publisher",30,164,106);
    ui.running = widget(window,"COMBOBOX","",0x00210003,138,159,462,280);
    button(window,"Find sessions",.FIND_RUNNING,614,159,122);
    button(window,"Attach selected",.ATTACH_RUNNING,745,159,142);
    button(window,"Detach",.DETACH,896,159,100);
    label(window,"Session token",30,211,106);
    ui.token = edit(window,"",138,206,462);
    button(window,"Attach by token",.ATTACH,614,206,142);

    label(window,"Process PID",30,258,106);
    ui.pid=edit(window,"",138,253,210);
    button(window,"Attach native process",.ATTACH_PID,365,253,200);
    label(window,"Native process attachment is used for code patches and injection.",30,301,900);
    desktop_build_page = cast(int) Desktop_Tab.TABLE;
    heading(window,"Cheat table",30,119,130,26,desktop_theme.heading);
    ui.watch_count = label(window,"No watches",163,122,128);
    button(window,"Open Table",.OPEN,302,115,160);
    button(window,"Append",.APPEND,476,115,112);
    button(window,"Export",.SAVE,602,115,112);
    ui.tree_hidden_button=button(window,"Show hidden children",.TREE_HIDDEN,732,115,342);
    label(window,"Records / live values / types  -  Space or checkbox toggles; arrows expand groups",35,161,1000);



    ui.watches = widget(window,"SysTreeView32","",0x00B10127,30,183,1044,278,cast(u32) Desktop_Action.WATCH_SELECTED);

    desktop_message(ui.watches,0x111d,0,0x382B20);
    desktop_message(ui.watches,0x111e,0,0xF5EEE4);
    desktop_message(ui.watches,0x30,cast(u64) desktop_theme.mono,1);
    desktop_anchor_bottom = true;
    ui.watch_detail = label(window,"Select a watch to see its address and live value.",30,473,1024);
    label(window,"Edit value",30,518,86);
    ui.watch_edit = edit(window,"",119,512,470);
    button(window,"Read live",.GET_WATCH,603,512,104);
    button(window,"Apply",.SET,716,512,94);
    button(window,"Choose value...",.CHOOSE_VALUE,820,512,160);
    button(window,"Freeze",.FREEZE,30,555,78);
    button(window,"Min",.MINIMUM,116,555,62);
    button(window,"Max",.MAXIMUM,186,555,62);
    button(window,"Unfreeze",.THAW,256,555,100);
    button(window,"Rename",.RENAME,364,555,94);
    button(window,"Unwatch",.REMOVE,466,555,94);
    button(window,"Toggle selected / Space",.TREE_TOGGLE,570,555,200);
    desktop_anchor_bottom = false;

    desktop_build_page = cast(int) Desktop_Tab.SCAN;
    heading(window,"Scan results",30,119,136,26,desktop_theme.heading);
    ui.scan_count = label(window,"No scan yet",174,122,495);
    ui.results = widget(window,"LISTBOX","",0x00B10101,30,157,1044,282);
    desktop_message(ui.results,0x30,cast(u64) desktop_theme.mono,1);
    desktop_anchor_bottom = true;
    button(window,"Add to table",.WATCH_RESULT,30,451,112);
    button(window,"Previous page",.PREVIOUS,151,451,111);
    button(window,"Next page",.NEXT,271,451,92);
    button(window,"Refresh",.REFRESH_SCAN,372,451,81);
    label(window,"Type",30,499,47);
    ui.scan_type = dropdown(window, string.["u32","i32","u8","i8","u16","i16","u64","i64","f32","f64","text:16","bytes:4"],79,494,99);
    label(window,"Filter",194,499,53);
    ui.scan_mode = dropdown(window,string.["exact","unknown","between","gt","lt","changed","unchanged","increased","decreased","incby","decby","first changed","first unchanged"],249,494,145);
    label(window,"Value(s)",414,499,75);
    ui.scan_value = edit(window,"",491,494,238);
    label(window,"Start",30,542,50);
    ui.range_start = edit(window,"region",82,536,126);
    label(window,"End",217,542,40);
    ui.range_end = edit(window,"region+FFF",258,536,119);
    label(window,"Stride",393,542,55);
    ui.stride = edit(window,"auto",451,536,64);
    button(window,"Apply range and stride",.SCAN_SETTINGS,525,536,174);
    button(window,"First scan",.FIRST,30,576,100);
    button(window,"Refine",.REFINE,139,576,78);
    button(window,"Undo",.UNDO,226,576,66);
    button(window,"Clear",.CLEAR,301,576,66);
    desktop_anchor_bottom = false;

    desktop_build_page = cast(int) Desktop_Tab.MEMORY;
    heading(window,"Memory tools",30,119,170,26,desktop_theme.heading);
    label(window,"Address",30,165,73);
    ui.address = edit(window,"region",106,159,156);
    label(window,"Type",277,165,49);
    ui.kind = dropdown(window, string.["u32","i32","u8","i8","u16","i16","u64","i64","f32","f64","text:16","bytes:4"],330,159,112);
    label(window,"Value / name",455,165,103);
    ui.value = edit(window,"",564,159,460);
    button(window,"Read",.PEEK,30,204,69);
    button(window,"Write",.POKE,107,204,69);
    button(window,"Watch",.WATCH,184,204,74);
    button(window,"Hex dump",.DUMP,266,204,94);
    button(window,"Find pointers",.POINTERS,368,204,113);
    button(window,"Add pointer",.ADD_POINTER,489,204,108);

    desktop_build_page = cast(int) Desktop_Tab.COMMAND;
    heading(window,"Command console",30,119,230,26,desktop_theme.heading);
    button(window,"Load trusted Lua DLL",.LOAD_LUA,850,115,224);
    ui.command = edit(window,"status",30,159,936);
    button(window,"Run",.RUN,976,159,98);

    desktop_build_page = cast(int) Desktop_Tab.AUDIT;
    heading(window,"All table entries",30,119,180,26,desktop_theme.heading);
    ui.audit_count=label(window,"Open a table to inspect every entry.",215,122,560);
    button(window,"Edit selected watch",.AUDIT_WATCH,890,115,184);
    label(window,"Find",30,164,45);
    ui.audit_search=edit(window,"",80,159,372);
    ui.audit_filter=dropdown(window,string.["All entries","Data records","Scripts","Groups","Unsupported","Unresolved"],465,159,193);
    button(window,"Filter / refresh",.AUDIT_REFRESH,672,159,144);
    button(window,"Enable script",.AUDIT_ENABLE,826,159,116);
    button(window,"Disable script",.AUDIT_DISABLE,950,159,124);
    label(window,"Entry / status / original ID",30,190,490);
    label(window,"Definition and script source (read-only)",574,190,500);
    ui.audit_list=widget(window,"LISTBOX","",0x00B10181,30,212,526,393,cast(u32)Desktop_Action.AUDIT_SELECTED);
    ui.audit_detail=widget(window,"EDIT","No entry selected.",0x00B008C4,574,212,500,393);
    desktop_message(ui.audit_list,0x30,cast(u64)desktop_theme.mono,1);
    desktop_message(ui.audit_detail,0x30,cast(u64)desktop_theme.mono,1);
    desktop_message(ui.audit_detail,0xC5,MAX_TABLE_BYTES,0); // EM_SETLIMITTEXT

    desktop_build_page = -1;
    ui.output = widget(window,"EDIT","Find a published session, then open a cheat table.",0x00B00844,26,625,1048,84);
    desktop_switch(.SESSIONS);
    return ui.watches != null && ui.results != null && ui.output != null && ui.command != null;
}
desktop_action :: (ui: *Desktop, action: Desktop_Action) {
    if action >= .TAB_SESSIONS && action <= .TAB_AUDIT {
        desktop_switch(cast(Desktop_Tab) (cast(int) action - cast(int) Desktop_Action.TAB_SESSIONS));
        return;
    }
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
    case .CHOOSE_VALUE;
        desktop_dropdown_choose(ui,ui.dropdown_test_mode);return;
    case .TREE_TOGGLE;
        desktop_tree_activate(ui,tree_selected_data(ui),ui.app.table_revision); return;
    case .TREE_HIDDEN;
        ui.tree_show_hidden=!ui.tree_show_hidden; ui.tree_dirty=true; desktop_watches(ui); return;
    case .ATTACH_PID;
        desktop_run(ui,tprint("attach-pid %",trim_space(desktop_text(ui.pid)))); return;
    case .LOAD_LUA;
        path:=desktop_file(ui,false,true);
        if path!="" desktop_run(ui,tprint("lua-runtime \"%\"",path));
        return;
    case .AUDIT_ENABLE; #through;
    case .AUDIT_DISABLE;
        desktop_script_action(ui,action==.AUDIT_ENABLE); return;
    case .AUDIT_REFRESH;
        desktop_audit(ui);
        return;
    case .AUDIT_SELECTED;
        desktop_audit_detail(ui);
        return;
    case .AUDIT_WATCH;
        desktop_audit_watch(ui);
        return;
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
        verb := ifx action == .OPEN then "open" else ifx action == .APPEND then "append" else "save";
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
        if desktop_run(ui, tprint("range % %", desktop_text(ui.range_start), desktop_text(ui.range_end))) {
            if desktop_run(ui, tprint("stride %", desktop_text(ui.stride))) {
                desktop_set(ui.output,"Range and stride updated for the next initial scan.");
            }
        }
        return;
    case .FIRST;
        command = tprint("scan % % %", desktop_text(ui.scan_type), mode, scan_value);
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
        selected := desktop_selected_watch(ui);
        if selected >= 0 && selected < ui.app.watches.items.count {
            id := ui.app.watches.items[selected].id;
            if action == {
            case .GET_WATCH;
                T.lock(*ui.app.gate);
                defer T.unlock(*ui.app.gate);
                snapshot: Region_Snapshot;
                live := ifx ui.app.region.process != null then process_online(*ui.app.region) else region_snapshot(*ui.app.region, *snapshot);
                _, _, ready := watch_readout(*ui.app.watches.items[selected], *ui.app.region, *snapshot, live);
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
                if action==.SET {
                    for entry:ui.app.table_entries if entry.watch_id==cast(int)id && (entry.dropdown_flags&1)!=0 {
                        desktop_dropdown_choose(ui,ui.dropdown_test_mode);return;
                    }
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
    if issue == "" && (verb == "open" || verb == "unwatch" || verb == "attach" || verb == "attach-pid" || verb == "detach") {
        desktop_select_watch(ui,-1);
    }
    if issue=="" && (verb=="enable-script" || verb=="disable-script" || verb=="aa-reset") ui.tree_dirty=true;
    desktop_watches(ui);
    if ui.audit_revision!=ui.app.table_revision || verb=="attach" || verb=="detach" || verb=="attach-pid" {
        desktop_audit(ui);
    }
    if issue=="" && verb=="attach" {
        desktop_set(ui.range_start,"region");
        desktop_set(ui.range_end,tprint("region+%",formatInt(ui.app.region.published_length-1,16)));
        desktop_set(ui.stride,"auto");
    }
    if verb == "scan" || verb == "next" || verb == "undo" || verb == "reset" || verb == "attach" || verb == "attach-pid" || verb == "detach" {
        desktop_results(ui);
    }
    return issue == "";
}

desktop_watches :: (ui: *Desktop) {
    T.lock(*ui.app.gate);
    defer T.unlock(*ui.app.gate);
    snapshot: Region_Snapshot;
    live := ifx ui.app.region.process != null then process_online(*ui.app.region) else region_snapshot(*ui.app.region, *snapshot);
    connection := ifx !live then "Not connected"
                  else ifx ui.app.region.process != null then tprint("Connected / PID %", ui.app.region.process_pid)
                  else "Connected / published region";
    if connection != ui.connection_label {
        desktop_set(ui.status, connection);
        free(ui.connection_label);
        ui.connection_label = copy_string(connection);
    }
    desktop_tree_refresh(ui,*snapshot,live);
    desktop_watch_details(ui,*snapshot,live);
}

desktop_cell :: (text: string, limit: int) -> string {
    if text.count <= limit return text;
    end := limit - 3;
    while end > 0 && (text[end] & 0xC0) == 0x80 end -= 1;
    return tprint("%...", slice(text,0,end));
}

desktop_watch_details :: (ui: *Desktop, snapshot: *Region_Snapshot, live: bool, reload := false) {
    selected := desktop_selected_watch(ui);
    if selected < 0 || selected >= ui.app.watches.items.count {
        if ui.selected_watch != 0 {
            desktop_set(ui.watch_edit, "");
            desktop_set(ui.watch_detail, "Select a watch to see its address and live value.");
        }
        ui.selected_watch = 0;
        return;
    }
    item := *ui.app.watches.items[selected];
    value, address, ready := watch_readout(item, *ui.app.region, snapshot, live);
    detail := tprint("%  |  %  |  Live: %", desktop_cell(literal_text(item.label), 24), address, desktop_cell(value, 23));
    if desktop_text(ui.watch_detail) != detail desktop_set(ui.watch_detail, detail);
    if reload || item.id != ui.selected_watch {
        desktop_set(ui.watch_edit, ifx ready then value else "");
        ui.selected_watch = item.id;
    }
}

desktop_dropdown_choose :: (ui:*Desktop,test:int=0)->bool {
    data:=tree_selected_data(ui);
    if data<=0 || data>ui.app.table_entries.count { desktop_set(ui.output,"Select a table data record with a dropdown first.");return false; }
    index:=cast(int)data-1;generation:=ui.app.table_generation;
    source,problem:=record_dropdown_source(ui.app,index);
    if problem!="" { desktop_set(ui.output,problem);return false; }
    row:=ui.app.table_entries[index];
    if row.watch_id<=0 { desktop_set(ui.output,"This record has no editable data value.");return false; }
    choices:[..]string;values:[..]string;defer array_free(choices);defer array_free(values);
    text:=ui.app.table_entries[source].dropdown;at:=0;
    while true {
        value,description,ok:=record_dropdown_line(text,*at);if !ok break;
        if choices.count>=65536 { desktop_set(ui.output,"Dropdown exceeds 65536 choices.");return false; }
        array_add(*values,value);
        array_add(*choices,ifx (row.dropdown_flags&2)!=0 then description else tprint("%:%",value,description));
    }
    if choices.count==0 { desktop_set(ui.output,"This record has no dropdown choices.");return false; }
    response:=native_prompt(ui.window.handle,row.label,"Choose a value. Type to filter the list.","",choices,true,(row.dropdown_flags&1)==0,test);
    if response.error!="" { desktop_set(ui.output,response.error);return false; }
    if !response.accepted return false;
    if generation!=ui.app.table_generation || index>=ui.app.table_entries.count || ui.app.table_entries[index].watch_id!=row.watch_id {
        desktop_set(ui.output,"The table changed while choosing a value. Select the record again.");return false;
    }
    value:=ifx response.index>=0 then values[response.index] else response.text;
    issue:string;
    { T.lock(*ui.app.gate);defer T.unlock(*ui.app.gate);issue=record_set_value(ui.app,index,value); }
    if issue!="" { desktop_set(ui.output,tprint("Error: %",issue));return false; }
    desktop_set(ui.watch_edit,value);desktop_watches(ui);desktop_set(ui.output,tprint("Wrote %.",value));return true;
}
desktop_dropdown_test :: (ui:*Desktop)->bool {
    source,issue:=record_create(ui.app);if issue!="" return false;
    linked,problem:=record_create(ui.app);if problem!="" return false;
    parent:=*ui.app.table_entries[source];free(parent.label);parent.label=copy_string("Owned GUI dropdown source");
    parent.dropdown=copy_string("1:first\n2:two\n");
    row:=*ui.app.table_entries[linked];row.dropdown_linked=true;row.dropdown_link=copy_string(parent.label);row.dropdown_flags=7;
    if record_set_address(ui.app,linked,"10032000")!="" || record_set_value(ui.app,linked,"1")!="" return false;
    desktop_switch(.TABLE);desktop_watches(ui);
    desktop_select_watch(ui,watch_index(*ui.app.watches,cast(u64)row.watch_id));
    ui.dropdown_test_mode=3;defer ui.dropdown_test_mode=0;
    ui.window.count=0;desktop_message(ui.window.handle,0x111,cast(u32)Desktop_Action.CHOOSE_VALUE,0);
    if ui.window.count!=1 return false;
    desktop_dispatch_commands(ui);
    value,ok:=record_value(ui.app,linked);
    if !ok || value!="2" || record_dropdown_display(ui.app,linked,value)!="two" return false;
    ui.dropdown_test_mode=2;
    ui.window.count=0;desktop_message(ui.window.handle,0x111,cast(u32)Desktop_Action.SET,0);
    if ui.window.count!=1 return false;
    desktop_dispatch_commands(ui);
    value,ok=record_value(ui.app,linked);
    if !ok || value!="2" return false;
    print("PASS linked dropdown GUI: filtered native selection writes its actual value, description display, cancel preserves memory.\n");return true;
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
    if desktop_capture()==list return;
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

desktop_file :: (ui: *Desktop, saving: bool, dll: bool = false) -> string {
    buffer: [4096] u16;
    dialog: Wn.OPENFILENAMEW;
    dialog.lStructSize = size_of(Wn.OPENFILENAMEW);
    dialog.hwndOwner = ui.window.handle;
    dialog.lpstrFilter = native_wide(ifx dll then "Lua runtime (*.dll)\0*.dll\0All files\0*.*\0" else "Cheat Tables (*.CT)\0*.CT\0All files\0*.*\0");
    dialog.lpstrFile = buffer.data;
    dialog.nMaxFile = buffer.count;
    dialog.lpstrDefExt = native_wide(ifx dll then "dll" else "CT");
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
button :: (parent: Wn.HWND, text: string, id: Desktop_Action, x: s32, y: s32, width: s32) -> Wn.HWND {
    return widget(parent,"BUTTON",text,0x1000B,x,y,width,29,cast(u32) id);
}
widget :: (parent: Wn.HWND, class: string, text: string, style: u32, x: s32, y: s32, width: s32, height: s32, id: u32 = 0) -> Wn.HWND {
    control := Wn.CreateWindowExW(0,native_wide(class),native_wide(text),style | 0x50000000,x,y,width,height,
                                 parent,cast(Wn.HMENU) cast(u64) id,Wn.GetModuleHandleW(null),null);
    font := ifx desktop_theme.text != null then desktop_theme.text else Wn.GetStockObject(17);
    if control != null desktop_message(control,0x30,cast(u64) font,1);
    if desktop_build_page >= 0 array_add(*desktop_pages[desktop_build_page], control);
    if desktop_anchor_bottom array_add(*desktop_bottom_rows, .{control, x, y, width, height});
    return control;
}

desktop_switch :: (tab: Desktop_Tab) {
    desktop_current_tab = tab;
    for *page: desktop_pages {
        show := ifx it_index == cast(int) tab then Wn.SW_SHOW else Wn.SW_HIDE;
        for page.* Wn.ShowWindow(it, cast(s32) show);
    }
    for desktop_tab_buttons desktop_invalidate(it, null, 1);
    desktop_layout();
}

desktop_min_frame :: () -> Wn.RECT #no_context {
    rect := Wn.RECT.{0, 0, DESKTOP_MIN_WIDTH, DESKTOP_MIN_HEIGHT};
    Wn.AdjustWindowRectEx(*rect, Wn.WS_OVERLAPPEDWINDOW | Wn.WS_CLIPCHILDREN, 0, 0);
    return rect;
}

desktop_output_top :: (height: s32) -> s32 #no_context {
    if desktop_current_tab == .MEMORY return 247;
    if desktop_current_tab == .COMMAND return 207;
    return height - 90;
}

desktop_layout :: () #no_context {
    ui := desktop_window;
    if ui == null || ui.output == null return;
    bounds: Wn.RECT;
    Wn.GetClientRect(ui.window.handle, *bounds);
    if bounds.right < DESKTOP_MIN_WIDTH || bounds.bottom < DESKTOP_MIN_HEIGHT return;
    dx := bounds.right - DESKTOP_MIN_WIDTH;
    dy := bounds.bottom - DESKTOP_DEFAULT_HEIGHT;
    desktop_move(ui.status, 752+dx, 24, 320, 24, 1);
    desktop_move(ui.watches, 30, 183, 1044+dx, 278+dy, 1);
    desktop_move(ui.results, 30, 157, 1044+dx, 282+dy, 1);
    desktop_move(ui.audit_list,30,212,526+dx/2,393+dy,1);
    desktop_move(ui.audit_detail,574+dx/2,212,500+dx-dx/2,393+dy,1);
    for desktop_bottom_rows desktop_move(it.window, it.x, it.y+dy, it.width, it.height, 1);
    out_top := desktop_output_top(bounds.bottom);
    desktop_move(ui.output, 26, out_top, 1048+dx, bounds.bottom-out_top-6, 1);
    desktop_invalidate(ui.window.handle, null, 1);
}

desktop_shortcut :: (message: *Wn.MSG) -> bool {
    if message.message != 0x100 || Wn.GetAsyncKeyState(17) >= 0 return false;
    key := message.wParam;
    if key >= 49 && key <= 54 {
        desktop_switch(cast(Desktop_Tab) (key - 49));
        return true;
    }
    if key == 79 { // Ctrl+O
        desktop_switch(.TABLE);
        desktop_action(desktop_window, .OPEN);
        return true;
    }
    if key == 65 { // Ctrl+A in input fields, including editable combo boxes.
        class: [24] u16;
        target := message.hwnd;
        if desktop_class_name(target, class.data, class.count) == 4 &&
           class[0] == 69 && class[1] == 100 && class[2] == 105 && class[3] == 116 {
            desktop_message(target, 0xB1, 0, -1); // EM_SETSEL
            return true;
        }
    }
    return false;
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
        if it == 10 && (it_index==0 || text[it_index-1]!=13) append(*builder,cast(u8) 13);
        append(*builder,it);
    }
    Wn.SetWindowTextW(control, native_wide(builder_to_string(*builder,,temp)));
}

#scope_module
desktop_user :: #system_library "user32";
desktop_capture :: ()->Wn.HWND #foreign desktop_user "GetCapture";
desktop_move :: (window: Wn.HWND, x: s32, y: s32, w: s32, h: s32, repaint: s32) -> s32 #foreign desktop_user "MoveWindow";
desktop_class_name :: (window: Wn.HWND, name: *u16, size: s32) -> s32 #foreign desktop_user "GetClassNameW";
desktop_kernel :: #system_library "kernel32";
desktop_message :: (window: Wn.HWND, message: u32, wp: u64, lp: s64) -> s64 #foreign desktop_user "SendMessageW";
desktop_read :: (window: Wn.HWND, value: *u16, count: s32) -> s32 #foreign desktop_user "GetWindowTextW";
next_desktop_window :: (parent: Wn.HWND, previous: Wn.HWND, class: *u16, title: *u16) -> Wn.HWND #foreign desktop_user "FindWindowExW";
game_window_pid :: (window: Wn.HWND, pid: *u32) -> u32 #foreign desktop_user "GetWindowThreadProcessId";
desktop_invalidate :: (window: Wn.HWND, rect: *Wn.RECT, erase: s32) -> s32 #foreign desktop_user "InvalidateRect";
desktop_ticks :: () -> u64 #foreign desktop_kernel "GetTickCount64";
