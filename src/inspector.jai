#import "Basic";
F :: #import "File";
T :: #import "Thread";
W :: #import "Windows";

#load "console.jai";
#load "input_ready.jai";
#load "region.jai";
#load "process_memory.jai";
#load "process_exports.jai";
#load "auto_assembler.jai";
#load "native_services.jai";
#load "native_services_tests.jai";
#load "aa_instructions.jai";
#load "aa_macros.jai";
#load "lua_runtime.jai";
#load "lua53.jai";
#load "lua_records.jai";
#load "lua_timers.jai";
#load "lua_hotkeys.jai";
#load "lua_native.jai";
#load "lua_local_address.jai";
#load "ce_function_codec.jai";
#load "lua_ui.jai";
#load "lua_lcl.jai";
#load "lua_lcl_model.jai";
#load "item_give_validation.jai";
#load "lua_dialogs.jai";
#load "lua_utilities.jai";
#load "lua_stringlist.jai";
#load "lua_scan.jai";
#load "lua_tablefiles.jai";
#load "lua_sections.jai";
#load "lua_expansion_tests.jai";
#load "value.jai";
#load "scan.jai";
#load "watch.jai";
#load "offset_expression.jai";
#load "cheat_table.jai";
#load "record_model.jai";
#load "native_window.jai";
#load "desktop.jai";
#load "desktop_audit.jai";
#load "desktop_execution.jai";
#load "desktop_tree.jai";
#load "desktop_theme.jai";

Inspector :: struct {
    gate: T.Mutex;
    stop: W.HANDLE;
    region: Region;
    range: Scan_Range;
    scan: Scan_State;
    watches: Watch_List;
    scripts: [..] Table_Script;
    table_entries: [..] Table_Entry_Report;
    table_path: string;
    table_sources:[..]Table_Source;
    table_revision: u64;
    table_generation:u64;
    lua: Lua_Runtime;
    assembler: AA_Engine;
    preview_script: u64;
    desktop: bool;
}

inspector_main :: () {
    result := run_inspector();
    if result != 0 exit(result);
}

run_inspector :: () -> s32 {
    args := get_command_line_arguments();
    if args.count==3 && args[1]=="--lua-expand-test" return cast(s32)(ifx lua_expansion_tests(args[2]) then 0 else 1);
    if args.count==2 && args[1]=="--native-image-test" return cast(s32)(ifx native_image_tests() then 0 else 1);
    if args.count==2 && args[1]=="--dialog-test" return cast(s32)(ifx prompt_tests() then 0 else 1);
    table_test := args.count >= 2 && args[1] == "--gui-table-test";
    desktop := args.count >= 2 && (args[1] == "--gui" || args[1] == "--gui-test" || table_test);
    max_args := ifx table_test then 5 else ifx desktop && args[1] == "--gui-test" then 3 else 2;
    if table_test && args.count < 3 return 2;
    if args.count > max_args || (args.count == 2 && args[1] == "--help") {
        print("Usage: memlab [session-token | --gui]\n");
        command_help();
        return ifx args.count > 2 then cast(s32) 2 else 0;
    }

    app: Inspector;
    app.desktop = desktop;
    T.init(*app.gate);
    defer T.destroy(*app.gate);
    defer region_close(*app.region);
    defer aa_shutdown(*app.assembler,*app.region);
    defer watch_deinit(*app.watches);
    defer scan_clear(*app.scan);
    defer free_table_scripts(*app.scripts);
    defer free_table_assessment(*app.table_entries);
    defer free(app.table_path);
    defer table_sources_clear(*app);
    defer lua_close_runtime(*app.lua);
    if args.count == 2 && !desktop && !attach(*app, args[1]) {
        print("Error: session unavailable; start a publisher and copy its token.\n", to_standard_error = true);
        return 1;
    }

    app.stop = W.CreateEventW(null, 1, 0, null);
    if app.stop == null {
        print("Error: could not initialize the freeze worker.\n", to_standard_error = true);
        return 1;
    }
    defer W.CloseHandle(app.stop);

    worker: T.Thread;
    if !T.thread_init(*worker, freeze_worker, name = "MemLab freeze worker") {
        print("Error: could not create the freeze worker.\n", to_standard_error = true);
        return 1;
    }
    worker.data = *app;
    T.thread_start(*worker);
    defer {
        SetEvent(app.stop);
        T.thread_is_done(*worker, -1);
        T.thread_deinit(*worker);
    }

    if desktop return desktop_main(*app, args[1] == "--gui-test" || table_test,
        ifx table_test then (ifx args.count>=4 then args[3] else "") else (ifx args.count==3 then args[2] else ""),
        ifx table_test then args[2] else "", ifx table_test && args.count==5 then args[4] else "");
    input := open_input();
    if input.interactive print("MemLab | Type help for commands.\n");
    had_error := false;
    while true {
        mark := get_temporary_storage_mark();
        defer set_temporary_storage_mark(mark);
        if input.interactive print("memlab> ");
        while app.lua.has_timers {
            {
                timer_mark:=get_temporary_storage_mark();
                defer set_temporary_storage_mark(timer_mark);
                T.lock(*app.gate); timer_issue:=lua_pump_timers(*app); T.unlock(*app.gate);
                if timer_issue!="" { print("Error: %\n",timer_issue,to_standard_error=true); had_error=true; }
            }
            if input_ready(*input) || !app.lua.has_timers break;
            W.Sleep(20);
        }
        line, status := read_input_line(*input);
        if status == .END break;
        if status != .LINE {
            had_error = true;
            if status == .TOO_LONG {
                print("Error: command line exceeds 4096 characters.\n");
                continue;
            }
            print("Error: could not read input.\n");
            break;
        }
        command := word(*line);
        if command == "" continue;
        if command == "quit" && line == "" break;
        issue := run_command(*app, command, line);
        if issue != "" {
            print("Error: %\n", issue);
            had_error = true;
        }
    }
    return ifx had_error && !input.interactive then cast(s32) 1 else 0;
}

freeze_worker :: (thread: *T.Thread) -> s64 {
    app := cast(*Inspector) thread.data;
    while W.WaitForSingleObject(app.stop, 50) == W.WAIT_TIMEOUT {
        mark := get_temporary_storage_mark();
        defer set_temporary_storage_mark(mark);
        T.lock(*app.gate);
        enforce_freezes(*app.watches, *app.region);
        T.unlock(*app.gate);
    }
    return 0;
}

run_command :: (app: *Inspector, command: string, arguments: string) -> string {
    if native_resources_pending(*app.assembler) && (command=="attach" || command=="attach-pid" || command=="detach" || command=="open")
        return "release active native resources with aa-reset/unpause before replacing the table or attachment";
    line := arguments;
    if command == "append" || command == "open" return open_table(app, unquote(line), command == "open");
    if command == "table-report" return table_report(unquote(line),*app.region);
    if command == "save" return save_watches(app, unquote(line));

    T.lock(*app.gate);
    defer T.unlock(*app.gate);

    if command == {
    case "enable-script"; #through;
    case "disable-script";
        id,ok:=parse_unsigned(trim_space(line));
        if !ok || id==0 || id>cast(u64)app.scripts.count return "provide a script number";
        item:=app.scripts[id-1];
        if item.lua return "use run-script for table Lua";
        enabled:=false;
        for app.assembler.sessions if it.id==id enabled=true;
        if command=="enable-script" && enabled return "script is already enabled";
        if command=="disable-script" && !enabled return "script is not enabled";
        record_index:=-1;
        for app.table_entries if it.script_index==cast(int)id { record_index=it_index; break; }
        issue:string;
        if record_index>=0 issue=record_set_active(app,record_index,command=="enable-script");
        else issue=ifx command=="enable-script" then aa_enable(*app.assembler,*app.region,id,item.source) else aa_disable(*app.assembler,*app.region,id,item.source);
        if issue!="" return issue;
        report("Auto Assembler script % %.\n",id,ifx command=="enable-script" then "enabled" else "disabled");
    case "native-collect";
        native_collect(*app.assembler,*app.region);
        report("Pending native calls: %\n",app.assembler.native.calls.count);
    case "aa-reset";
        native_collect(*app.assembler,*app.region);
        if app.assembler.native.calls.count>0 return "a native call is still running; wait and use native-collect";
        for *session:app.assembler.sessions if aa_running(session) return "an injected thread is still running";
        aa_shutdown(*app.assembler,*app.region);
        report("Auto Assembler patches restored and allocations released.\n");
    case "help";
        command_help();
    case "attach";
        if !attach(app, line) return "session unavailable; start a publisher and copy its token";
    case "attach-pid";
        pid, valid := parse_unsigned(line);
        if !valid || pid == 0 || pid > 0xffffffff return "usage: attach-pid <decimal-pid>";
        connected: Region;
        if !process_open(*connected, cast(u32) pid) return tprint("cannot attach to process (Windows error %)", W.GetLastError());
        detach(app);
        app.region = connected;
    app.region.symbols=*app.assembler;
        bind_imported_watches(app, true);
        report("Attached to process % (%-bit pointers).\n", pid, connected.pointer_width * 8);
    case "detach";
        detach(app);
        report("Detached.\n");
    case "status";
        live := process_online(*app.region);
        if app.region.process == null {
            live = region_begin(*app.region);
            if live region_end(*app.region);
        }
        report("Session: % | watches=% | scan=%\n", ifx live then "online" else "offline",
              app.watches.items.count, ifx app.scan.started then "active" else "none");
    case "range";
        if line == "all" {
            app.range.first = 0;
            app.range.limit = max(REGION_SIZE,app.region.published_length);
        } else {
            span:=max(REGION_SIZE,app.region.published_length);
            start, valid_start := parse_address(word(*line),span=span);
            stop, valid_stop := parse_address(word(*line),span=span);
            if !valid_start || !valid_stop || start > stop || line != "" return "usage: range <first-address> <last-address> | all";
            app.range.first = cast(int) (start - REGION_BASE);
            app.range.limit = cast(int) (stop - REGION_BASE) + 1;
        }
        report("Next initial scan range: % through %.\n",
              show_address(REGION_BASE + cast(u64) app.range.first),
              show_address(REGION_BASE + cast(u64) app.range.limit - 1));
    case "stride";
        if line == "auto" {
            app.range.stride = 0;
        } else {
            stride, valid := parse_unsigned(line);
            if !valid || stride == 0 || stride > REGION_SIZE return "usage: stride <1..4096> | auto";
            app.range.stride = cast(int) stride;
        }
        report("Next initial scan stride: %.\n", ifx app.range.stride == 0 then "auto" else tprint("%", app.range.stride));
    case "scan"; #through;
    case "next";
        return perform_scan(app, line, command == "next");
    case "undo";
        if !scan_undo(*app.scan) return "no refinement to undo";
        report("Matches: %\n", app.scan.current.count);
    case "reset";
        scan_clear(*app.scan);
        report("Scan cleared.\n");
    case "results"; #through;
    case "watches";
        page, valid := parse_page(line);
        if !valid return "page syntax: [start-row] [1..100]; rows are one-based";
        if command == "results" return list_results(app, page);
        list_watches(app, page);
    case "peek"; #through;
    case "poke"; #through;
    case "watch"; #through;
    case "pointer";
        return address_command(app, command, line);
    case "dump";
        return dump_region(app, line);
    case "find-pointers";
        return pointer_command(app, line);
    case "watch-result";
        row, valid := parse_unsigned(word(*line));
        if !valid || !app.scan.started || row == 0 || row > cast(u64) app.scan.current.count return "no such scan result";
        path := Watch_Path.{base = REGION_BASE + cast(u64) app.scan.current.offsets[row - 1]};
        return add_watch(app, path, app.scan.field, unquote(line));
    case "get"; #through;
    case "set"; #through;
    case "freeze"; #through;
    case "unwatch"; #through;
    case "rename";
        return watch_command(app, command, line);
    case "check-scripts";
        return lua_check_table(app);
    case "scripts";
        if line != "" return "usage: scripts";
        report("Scripts: % (Lua: preview then run-script; Auto Assembler: enable-script / disable-script)\n", app.scripts.count);
        for *item: app.scripts {
            report("  %  %  %\n", it_index + 1, ifx item.lua then "Lua" else "Auto Assembler", literal_text(item.label));
        }
    case "script";
        id, valid := parse_unsigned(line);
        if !valid || id == 0 || id > cast(u64) app.scripts.count return "usage: script <script-number>";
        item := *app.scripts[id - 1];
        report("Script % (%): %\n", id, ifx item.lua then "Lua" else "Auto Assembler", literal_text(item.label));
        report("%\n", literal_script(item.source));
        app.preview_script = id;
    case "script-lines";
        return script_lines(app, line);
    case "lua-runtime";
        path := unquote(line);
        if path == "" return "usage: lua-runtime <absolute-path-to-trusted-lua51.dll>";
        runtime: Lua_Runtime;
        issue := lua_open(*runtime, path);
        if issue != "" return issue;
        lua_close_runtime(*app.lua);
        app.lua = runtime;
        app.assembler.lua=*app.lua;
        app.lua.owner=app;
        issue=lua_execute(*app.lua,*app.region,"AddressList=getAddressList()",*app.assembler);
        if issue!="" return issue;
        app.preview_script = 0;
        report("Loaded trusted Lua % runtime. Scripts have full host access.\n",ifx app.lua.modern then "5.3" else "5.1");
    case "run-script";
        id, valid := parse_unsigned(word(*line));
        if !valid || id == 0 || id > cast(u64) app.scripts.count || line != "confirm" {
            return "usage: run-script <script-number> confirm";
        }

        if app.preview_script != id return "preview this script with script <number> before confirming";
        item := *app.scripts[id - 1];
        if !item.lua return aa_enable(*app.assembler,*app.region,id,item.source);
        if app.lua.state == null return "configure a trusted Lua 5.1 DLL first with lua-runtime";
        app.preview_script = 0;
        issue := lua_execute(*app.lua, *app.region, item.source,*app.assembler);
        if issue != "" return issue;
        report("Lua script % completed.\n", id);
    case;
        return "unknown command; type help";
    }
    return "";
}

script_lines :: (app: *Inspector, arguments: string) -> string {
    line := arguments;
    id, valid := parse_unsigned(word(*line));
    if !valid || id == 0 || id > cast(u64) app.scripts.count return "usage: script-lines <script-number> [first-line] [1..100]";
    first: u64 = 1;
    count: u64 = 20;
    if line != "" {
        first, valid = parse_unsigned(word(*line));
        if !valid || first == 0 return "usage: script-lines <script-number> [first-line] [1..100]";
    }
    if line != "" {
        count, valid = parse_unsigned(word(*line));
        if !valid || count == 0 || count > 100 || line != "" return "usage: script-lines <script-number> [first-line] [1..100]";
    }
    source := app.scripts[id - 1].source;
    total: u64 = 1;
    for source if it == #char "\n" total += 1;
    if first > total return "first line is beyond the script";
    last := min(first + count - 1, total);
    app.preview_script = 0;
    report("Script % lines %-% of % (inspection only):\n", id, first, last, total);
    position := 0;
    number: u64 = 1;
    while number <= last {
        end := position;
        while end < source.count && source[end] != #char "\n" end += 1;
        if number >= first report("  %: %\n", number, literal_script(slice(source, position, end - position)));
        position = end + 1;
        number += 1;
    }
    return "";
}

attach :: (app: *Inspector, token: string) -> bool {
    connected: Region;
    if !region_connect(*connected, token) return false;
    detach(app);
    app.region = connected;
    app.region.symbols=*app.assembler;
    app.range = .{limit=connected.published_length};
    bind_imported_watches(app, false);
    report("Attached to published region %-% (% bytes).\n",
          show_address(REGION_BASE), show_address(REGION_BASE + cast(u64)connected.published_length - 1), connected.published_length);
    return true;
}

bind_imported_watches :: (app: *Inspector, process: bool) {
    for *item: app.watches.items {
        if !item.path.bind_on_attach continue;
        item.path.process = process;
        item.path.bind_on_attach = false;
    }
}

detach :: (app: *Inspector) {
    app.preview_script = 0;
    region_close(*app.region);
    scan_clear(*app.scan);
    for *item: app.watches.items {
        item.freeze = .OFF;
        item.freeze_error = false;
    }
}

perform_scan :: (app: *Inspector, arguments: string, refine: bool) -> string {
    line := arguments;
    field := app.scan.field;
    if refine {
        if !app.scan.started return "start with scan <type> <mode>";
    } else {
        valid: bool;
        field, valid = parse_type(word(*line));
        if !valid return "unknown value type; see help";
    }
    filter, valid := parse_filter(field, line, refine);
    if !valid return "invalid scan mode or value for this type; see help";
    snapshot: Scan_Snapshot;
    if !scan_snapshot(*app.region, *snapshot) return "published region unavailable";
    defer free(snapshot.bytes.data);
    if refine scan_refine(*app.scan, *filter, *snapshot);
    else scan_begin(*app.scan, field, app.range, *filter, *snapshot);
    report("Matches: %\n", app.scan.current.count);
    return "";
}

Page :: struct { start: int; count := 20; }
parse_page :: (arguments: string) -> (page: Page, ok: bool) {
    line := arguments;
    if line == "" return page, true;
    start, valid := parse_unsigned(word(*line));
    if !valid || start == 0 || start > PUBLISHED_MAX_SIZE return page, false;
    page.start = cast(int) start - 1;
    if line == "" return page, true;
    count, valid_count := parse_unsigned(line);
    if !valid_count || count == 0 || count > 100 return page, false;
    page.count = cast(int) count;
    return page, true;
}

list_results :: (app: *Inspector, page: Page) -> string {
    if !app.scan.started return "no scan yet";
    snapshot: Scan_Snapshot;
    if !scan_snapshot(*app.region, *snapshot) return "published region unavailable";
    defer free(snapshot.bytes.data);
    frame := *app.scan.current;
    count := min(page.start + page.count, frame.count);
    report("Matches: %\n", frame.count);
    for page.start..count-1 {
        offset := frame.offsets[it];
        address := show_address(REGION_BASE + cast(u64) offset);
        live := format_value(app.scan.field, snapshot.bytes.data + offset);
        saved := format_value(app.scan.field, frame.snapshot.bytes.data + offset);
        report("  %  %  live=%  scan=%\n", it + 1, address, live, saved);
    }
    return "";
}

list_watches :: (app: *Inspector, page: Page) {
    snapshot: Region_Snapshot;
    live := ifx app.region.process != null then process_online(*app.region) else region_snapshot(*app.region, *snapshot);
    report("Watches: %\n", app.watches.items.count);
    count := min(page.start + page.count, app.watches.items.count);
    for page.start..count-1 print_watch(*app.watches.items[it], *app.region, *snapshot, live);
}

print_watch :: (item: *Watch, region: *Region, snapshot: *Region_Snapshot, live: bool) {
    value, address, _ := watch_readout(item, region, snapshot, live);
    name := literal_text(item.label);
    if item.path.count != 0 address = tprint("% via % (% hops)", address, watch_base(*item.path), item.path.count);
    report("  #%  %  %  % = %  [%]\n", item.id, name, address, type_name(item.field), value, freeze_label(item));
}

freeze_label :: (item: *Watch) -> string {
    return ifx item.freeze_error then tprint("% ERROR", item.freeze) else tprint("%", item.freeze);
}

watch_readout :: (item: *Watch, region: *Region, _snapshot: *Region_Snapshot, live: bool) -> string, string, bool {
    value := "(offline)";
    address := watch_base(*item.path);
    if live {
        if item.path.process {
            if region.process == null return "(wrong attachment)", address, false;
            data: Value_Buffer;
            resolved, ok := process_read_watch(item, region, *data);
            if !ok return "(unresolved)", address, false;
            return format_value(item.field, data.bytes.data), show_address(resolved), true;
        }
        if region.process != null return "(wrong attachment)", address, false;
        buffer: Value_Buffer;
        resolved, ok := published_read_watch(item, region, *buffer);
        value = "(unresolved)";
        if ok {
            address = show_address(resolved);
            return format_value(item.field, buffer.bytes.data), address, true;
        }
    }
    return value, address, false;
}

watch_base :: (path: *Watch_Path) -> string {
    if path.expression return path.module;
    if path.module == "" return show_address(path.base);
    if path.module_offset == 0 return tprint("\"%\"", literal_text(path.module));
    return tprint("\"%\"%%", literal_text(path.module), ifx path.module_subtract then "-" else "+",
                  formatInt(path.module_offset, 16));
}

address_command :: (app: *Inspector, command: string, arguments: string) -> string {
    line := arguments;
    field, valid := parse_type(word(*line));
    if !valid return "unknown type; see help";
    process := app.region.process != null;
    required := ifx command == "pointer" then (ifx process then app.region.pointer_width else 8) else field.width;
    text := word(*line);
    base: u64;
    address_ok: bool;
    path := Watch_Path.{process = process};
    if process {
        base, address_ok = parse_unsigned(text, 16);
        address_ok = address_ok && process_address_fits(base, required);
        if !address_ok address_ok = parse_module_path(text, *path);
        if !address_ok {
            scope:AA_Session;
            _,address_ok=aa_address(*app.assembler,*scope,*app.region,text);
            if address_ok { path.module=text; path.expression=true; }
        }
    } else {
        base, address_ok = parse_address(text, required,max(REGION_SIZE,app.region.published_length));
    }
    if !address_ok return "invalid address or value extends beyond the available address range";
    path.base = base;
    if command == "pointer" {
        offsets := word(*line);
        while true {
            end := 0;
            while end < offsets.count && offsets[end] != #char "," end += 1;
            parsed, valid_offset := parse_offset(slice(offsets, 0, end));
            if !valid_offset || path.count >= MAX_POINTER_OFFSETS return "provide 1..32 comma-separated hexadecimal offsets, final hop first";
            path.offsets[path.count] = parsed;
            path.count += 1;
            if end == offsets.count break;
            offsets = slice(offsets, end + 1, offsets.count - end - 1);
        }
    }
    if command == "watch" || command == "pointer" return add_watch(app, path, field, unquote(line));

    if command == "peek" {
        if line != "" return "usage: peek <type> <address>";
        if process {
            data: Value_Buffer;
            item := Watch.{path = path, field = field};
            address, ok := process_read_watch(*item, *app.region, *data);
            if !ok return "cannot read process memory";
            report("%  %  = %\n", show_address(address), type_name(field), format_value(field, data.bytes.data));
            return "";
        }
        data: Value_Buffer;
        item:=Watch.{path=path,field=field};
        _,ok:=published_read_watch(*item,*app.region,*data);
        if !ok return "published region unavailable";
        report("%  %  = %\n", show_address(base), type_name(field),
              format_value(field, data.bytes.data));
        return "";
    }
    item := Watch.{path = path, field = field};
    return set_value(app, *item, line);
}

add_watch :: (app: *Inspector, path: Watch_Path, field: Value_Type, label: string) -> string {
    name := ifx label == "" then watch_base(*path) else label;
    if !is_utf8(name) return "watch description must be UTF-8";
    id, ok := watch_add(*app.watches, .{label = name, path = path, field = field});
    if !ok return "watch list is full";
    report("Added watch #%.\n", id);
    return "";
}

watch_command :: (app: *Inspector, command: string, arguments: string) -> string {
    line := arguments;
    id, valid := parse_unsigned(word(*line));
    if !valid return "provide a watch ID";
    item := watch_find(*app.watches, id);
    if item == null return "no such watch";
    if command == {
    case "set";
        return set_value(app, item, line);
    case "get";
        if line != "" return "usage: get <id>";
        snapshot: Region_Snapshot;
        live := ifx app.region.process != null then process_online(*app.region) else region_snapshot(*app.region, *snapshot);
        print_watch(item, *app.region, *snapshot, live);
    case "unwatch";
        if line != "" return "usage: unwatch <id>";
        watch_remove(*app.watches, id);
        report("Removed watch #%.\n", id);
    case "rename";
        label := unquote(line);
        if label == "" || !is_utf8(label) return "provide a nonempty UTF-8 description";
        new_label := copy_string(label);
        free(item.label);
        item.label = new_label;
        report("Renamed watch #%.\n", id);
    case "freeze";
        mode: Freeze_Mode;
        if line == {
        case ""; #through;
        case "exact"; mode = .EXACT;
        case "min";   mode = .MIN;
        case "max";   mode = .MAX;
        case "off";   mode = .OFF;
        case;        return "usage: freeze <id> [exact|min|max|off]";
        }
        if !watch_freeze(item, *app.region, mode) return "cannot freeze: watch unresolved, region offline, or mode invalid for the type";
        report("Freeze #%: %.\n", id, mode);
    }
    return "";
}

set_value :: (app: *Inspector, item: *Watch, line: string) -> string {
    if line == "" return "provide a value; use double quotes for an empty string";
    value, valid := parse_value(item.field, line);
    if !valid return "value is invalid or does not fit";
    if !write_watch(item, *app.region, *value.value) return "write failed: memory unavailable, unwritable, wrong attachment, or watch unresolved";
    report("Wrote %.\n", format_value(item.field, value.value.bytes.data));
    return "";
}

dump_region :: (app: *Inspector, arguments: string) -> string {
    line := arguments;
    address_text := word(*line);
    size, valid := parse_unsigned(line);
    if !valid || size == 0 || size > 256 return "usage: dump <address> <1..256 bytes>";
    if app.region.process != null {
        scope:AA_Session;
        address, ok := aa_address(*app.assembler,*scope,*app.region,address_text);
        data: Value_Buffer;
        if !ok || !process_address_fits(address, cast(int) size) return "invalid process address";
        if !process_read(*app.region, address, data.bytes.data, cast(int) size) return "cannot read process memory";
        offset: u64;
        while offset < size {
            width := cast(int) min(size - offset, 16);
            field := Value_Type.{kind = .BYTES, width = width};
            report("%  %\n", show_address(address + offset), format_value(field, data.bytes.data + offset));
            offset += cast(u64) width;
        }
        return "";
    }
    address, ok := parse_address(address_text, cast(int) size,max(REGION_SIZE,app.region.published_length));
    if !ok return "dump extends beyond the published region";
    data: Value_Buffer;
    item:=Watch.{path=.{base=address},field=.{kind=.BYTES,width=cast(int)size}};
    _,ready:=published_read_watch(*item,*app.region,*data);
    if !ready return "published region unavailable";
    offset: u64;
    while offset < size {
        width := cast(int) min(size - offset, 16);
        field := Value_Type.{kind = .BYTES, width = width};
        bytes := data.bytes.data + offset;
        report("%  %\n", show_address(address + offset), format_value(field, bytes));
        offset += cast(u64) width;
    }
    return "";
}

pointer_command :: (app: *Inspector, arguments: string) -> string {
    line := arguments;
    target, ok := parse_address(word(*line),span=max(REGION_SIZE,app.region.published_length));
    if !ok return "provide a target address in the published region";
    depth: u64 = 2;
    if line != "" {
        valid: bool;
        depth, valid = parse_unsigned(word(*line));
        if !valid || depth == 0 || depth > MAX_SEARCH_HOPS return "pointer search depth must be 1..8";
    }
    max_offset: u64;
    if line != "" {
        valid: bool;
        max_offset, valid = parse_unsigned(line, 16);
        if !valid || max_offset > PUBLISHED_MAX_SIZE return "maximum hexadecimal offset must be 0..100000";
    }
    snapshot: Scan_Snapshot;
    if !scan_snapshot(*app.region, *snapshot) return "published region unavailable";
    defer free(snapshot.bytes.data);
    count := find_pointer_paths(*snapshot, target, cast(int) depth, cast(s64) max_offset);
    report("Pointer paths: %\n", count);
    if count == MAX_FOUND_PATHS report("Showing the first 50 paths.\n");
    return "";
}

open_table :: (app: *Inspector, path: string, replace := true) -> string {
    if path == "" return "usage: open <table.CT>";
    table: Loaded_Table;
    defer free(table.xml_source);
    defer array_free(table.watches);
    defer array_free(table.entries);
    defer free_table_scripts(*table.script_items);
    T.lock(*app.gate);
    process := app.region.process != null;
    offline := !process && app.region.view == null;
    symbols: Published_Symbols;
    symbol_snapshot: Region_Snapshot;
    if !process && region_snapshot(*app.region,*symbol_snapshot) symbols=published_symbols(*symbol_snapshot,app.region.published_length);
    T.unlock(*app.gate);
    issue := read_table(path, *table, process, offline, *symbols,retain_source=true);
    if issue != "" return issue;
    T.lock(*app.gate);
    defer T.unlock(*app.gate);
    if process != (app.region.process != null) || offline != (app.region.process == null && app.region.view == null) {
        return "attachment changed while loading the table; no entries loaded";
    }
    existing := ifx replace then 0 else app.watches.items.count;
    if table.watches.count > MAX_WATCHES - existing return "not enough room in the watch list; no entries loaded";
    if table.entries.count+(ifx replace then 0 else app.table_entries.count)>65536 return "table hierarchy exceeds 65536 records; no entries loaded";
    source_bytes:=table.xml_source.count;
    if !replace for app.table_sources source_bytes+=it.xml.count;
    if source_bytes>64*1024*1024 return "retained table sources exceed 64 MiB; no entries loaded";
    if replace {
        watch_deinit(*app.watches);
        app.watches = .{};
        free_table_scripts(*app.scripts);
        free_table_assessment(*app.table_entries);
        app.table_generation+=1;
        table_sources_clear(app);
    }
    first_id := app.watches.next_id;
    for table.watches watch_add(*app.watches, it);
    // Keep the hierarchy for every appended file, including unsupported entries.
    parent_base:=app.table_entries.count;
    free(app.table_path);
    app.table_path=copy_string(path);
    known_source:bool; for app.table_sources if it.path==path && it.xml==table.xml_source known_source=true;
    if !known_source { array_add(*app.table_sources,.{path=copy_string(path),xml=table.xml_source}); table.xml_source=""; }
    for entry: table.entries {
        row:=copy_table_assessment(entry);
        row.ordinal+=parent_base;
        if row.parent>0 row.parent+=parent_base;
        if row.watch_id!=0 row.watch_id=cast(int)(first_id+cast(u64)row.watch_id-1);
        if row.script_index!=0 row.script_index+=app.scripts.count;
        array_add(*app.table_entries,row);
    }
    app.table_revision+=1;
    app.preview_script = 0;
    for *item: table.script_items {
        array_add(*app.scripts, item.*);
    }
    table.script_items.count = 0;
    details := ifx table.skipped == 0 then "" else tprint(" Breakdown: % invalid record(s), % unsupported type(s), % unmapped address(es).",
                 table.invalid_records, table.unsupported_types, table.unavailable_addresses);
    report("Loaded % data watches; skipped % unsupported or out-of-region entries; retained % script blocks/entries for inspection; retained % groups.%\n",
          table.watches.count, table.skipped, table.scripts, table.groups, details);
    return "";
}

save_watches :: (app: *Inspector, path: string) -> string {
    if path == "" return "usage: save <new-table.CT>";
    T.lock(*app.gate);
    xml := render_table(*app.watches, *app.scripts);
    T.unlock(*app.gate);
    if xml.count > MAX_TABLE_BYTES return "the table exceeds 16 MiB; shorten or remove watch descriptions";

    key, ok := new_token();
    if !ok return "could not prepare table export";
    defer free(key);
    scratch_path := tprint("%.%.tmp", path, key);
    defer F.file_delete(scratch_path);
    if !F.write_entire_file(scratch_path, xml) || !F.file_move(scratch_path, path) {
        return "could not save the table (destination must not already exist)";
    }
    report("Saved % data watches. Export includes retained scripts; groups and unsupported metadata are not preserved.\n", app.watches.items.count);
    return "";
}

is_utf8 :: (text: string) -> bool {
    for text if it == 0 return false;
    return text.count == 0 || W.MultiByteToWideChar(W.CP_UTF8, 8, text.data, cast(s32) text.count, null, 0) > 0;
}

command_help :: () {
    report(#string HELP
Session:  attach <token> | attach-pid <decimal-pid> | detach | status | quit
Types:    u8 i8 u16 i16 u32 i32 u64 i64 f32 f64 bits:START:N bytes:N text:N wide:N
Address:  hex address, region/region+HEX, or "module.exe"+HEX in PID mode
Inspect:  peek <type> <address> | poke <type> <address> <value> | dump <address> <count>
Scan:     range <first> <last> | range all | stride <N|auto>
          scan <type> <unknown|exact V|gt V|lt V|between LOW HIGH>
          next <exact V|gt V|lt V|between LOW HIGH>
          next [first] <changed|unchanged|increased|decreased|incby N|decby N>
          results [start-row] [count] | undo | reset
Watches:  watch <type> <address> [description] | watch-result <row> [description]
          find-pointers <target> [depth] [max-hex-offset]
          pointer <type> <base> <hex-offsets,final-first> [description]
          watches [start-row] [count] | get <id> | set <id> <value>
          freeze <id> [exact|min|max|off] | rename <id> <description> | unwatch <id>
Tables:   open <table.CT> | append <table.CT> | save <new-table.CT>
          enable-script <number> | disable-script <number> (native PID target)
          table-report <table.CT>
          scripts | script <script-number> | script-lines <number> [first] [count]
          lua-runtime <absolute-dll-path>
          run-script <script-number> confirm | aa-reset
HELP
    );
    report("\n");
}

#scope_file
kernel32 :: #system_library "kernel32";
SetEvent :: (event: W.HANDLE) -> s32 #foreign kernel32;
