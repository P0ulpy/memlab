#import "Basic";
F :: #import "File";
T :: #import "Thread";
W :: #import "Windows";

#load "console.jai";
#load "region.jai";
#load "value.jai";
#load "scan.jai";
#load "watch.jai";
#load "cheat_table.jai";
#load "native_window.jai";
#load "desktop.jai";
#load "desktop_theme.jai";

Inspector :: struct {
    gate: T.Mutex;
    stop: W.HANDLE;
    region: Region;
    range: Scan_Range;
    scan: Scan_State;
    watches: Watch_List;
}

main :: () {
    result := run_inspector();
    if result != 0 exit(result);
}

run_inspector :: () -> s32 {
    args := get_command_line_arguments();
    desktop := args.count >= 2 && (args[1] == "--gui" || args[1] == "--gui-test");
    max_args := ifx desktop && args[1] == "--gui-test" then 3 else 2;
    if args.count > max_args || (args.count == 2 && args[1] == "--help") {
        print("Usage: memlab [session-token | --gui]\n");
        command_help();
        return ifx args.count > 2 then cast(s32) 2 else 0;
    }

    app: Inspector;
    T.init(*app.gate);
    defer T.destroy(*app.gate);
    defer region_close(*app.region);
    defer watch_deinit(*app.watches);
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

    if desktop return desktop_main(*app, args[1] == "--gui-test", ifx args.count == 3 then args[2] else "");
    input := open_input();
    if input.interactive print("MemLab | Type help for commands.\n");
    had_error := false;
    while true {
        mark := get_temporary_storage_mark();
        defer set_temporary_storage_mark(mark);
        if input.interactive print("memlab> ");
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
        T.lock(*app.gate);
        enforce_freezes(*app.watches, *app.region);
        T.unlock(*app.gate);
    }
    return 0;
}

run_command :: (app: *Inspector, command: string, arguments: string) -> string {
    line := arguments;
    if command == "load" || command == "open" return load_watches(app, unquote(line), command == "open");
    if command == "save" return save_watches(app, unquote(line));

    T.lock(*app.gate);
    defer T.unlock(*app.gate);

    if command == {
    case "help";
        command_help();
    case "attach";
        if !attach(app, line) return "session unavailable; start a publisher and copy its token";
    case "detach";
        detach(app);
        report("Detached.\n");
    case "status";
        live := region_begin(*app.region);
        if live region_end(*app.region);
        report("Session: % | watches=% | scan=%\n", ifx live then "online" else "offline",
              app.watches.items.count, ifx app.scan.started then "active" else "none");
    case "range";
        if line == "all" {
            app.range.first = 0;
            app.range.limit = REGION_SIZE;
        } else {
            start, valid_start := parse_address(word(*line));
            stop, valid_stop := parse_address(word(*line));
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
        app.scan.started = false;
        app.scan.can_undo = false;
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
    case;
        return "unknown command; type help";
    }
    return "";
}

attach :: (app: *Inspector, token: string) -> bool {
    connected: Region;
    if !region_connect(*connected, token) return false;
    detach(app);
    app.region = connected;
    report("Attached to published region %-% (% bytes).\n",
          show_address(REGION_BASE), show_address(REGION_BASE + REGION_SIZE - 1), REGION_SIZE);
    return true;
}

detach :: (app: *Inspector) {
    region_close(*app.region);
    app.scan.started = false;
    app.scan.can_undo = false;
    for *item: app.watches.items item.freeze = .OFF;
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
    snapshot: Region_Snapshot;
    if !region_snapshot(*app.region, *snapshot) return "published region unavailable";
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
    if !valid || start == 0 || start > REGION_SIZE return page, false;
    page.start = cast(int) start - 1;
    if line == "" return page, true;
    count, valid_count := parse_unsigned(line);
    if !valid_count || count == 0 || count > 100 return page, false;
    page.count = cast(int) count;
    return page, true;
}

list_results :: (app: *Inspector, page: Page) -> string {
    if !app.scan.started return "no scan yet";
    snapshot: Region_Snapshot;
    if !region_snapshot(*app.region, *snapshot) return "published region unavailable";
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
    live := region_snapshot(*app.region, *snapshot);
    report("Watches: %\n", app.watches.items.count);
    count := min(page.start + page.count, app.watches.items.count);
    for page.start..count-1 print_watch(*app.watches.items[it], *snapshot, live);
}

print_watch :: (item: *Watch, snapshot: *Region_Snapshot, live: bool) {
    value, address, _ := watch_readout(item, snapshot, live);
    name := literal_text(item.label);
    if item.path.count != 0 address = tprint("% via % (% hops)", address, show_address(item.path.base), item.path.count);
    report("  #%  %  %  % = %  [%]\n", item.id, name, address, type_name(item.field), value, item.freeze);
}

watch_readout :: (item: *Watch, snapshot: *Region_Snapshot, live: bool) -> string, string, bool {
    value := "(offline)";
    address := show_address(item.path.base);
    if live {
        resolved, ok := resolve_watch(item, snapshot.bytes.data);
        value = "(unresolved)";
        if ok {
            address = show_address(resolved);
            return format_value(item.field, snapshot.bytes.data + (resolved - REGION_BASE)), address, true;
        }
    }
    return value, address, false;
}

address_command :: (app: *Inspector, command: string, arguments: string) -> string {
    line := arguments;
    field, valid := parse_type(word(*line));
    if !valid return "unknown type; see help";
    required := ifx command == "pointer" then 8 else field.width;
    base, address_ok := parse_address(word(*line), required);
    if !address_ok return "address or value extends beyond the published region";
    path := Watch_Path.{base = base};
    if command == "pointer" {
        offsets := word(*line);
        while true {
            end := 0;
            while end < offsets.count && offsets[end] != #char "," end += 1;
            parsed, valid_offset := parse_offset(slice(offsets, 0, end));
            if !valid_offset || path.count >= MAX_POINTER_OFFSETS return "provide 1..16 comma-separated hexadecimal offsets, final hop first";
            path.offsets[path.count] = parsed;
            path.count += 1;
            if end == offsets.count break;
            offsets = slice(offsets, end + 1, offsets.count - end - 1);
        }
    }
    if command == "watch" || command == "pointer" return add_watch(app, path, field, unquote(line));

    if command == "peek" {
        if line != "" return "usage: peek <type> <address>";
        snapshot: Region_Snapshot;
        if !region_snapshot(*app.region, *snapshot) return "published region unavailable";
        report("%  %  = %\n", show_address(base), type_name(field),
              format_value(field, snapshot.bytes.data + (base - REGION_BASE)));
        return "";
    }
    item := Watch.{path = path, field = field};
    return set_value(app, *item, line);
}

add_watch :: (app: *Inspector, path: Watch_Path, field: Value_Type, label: string) -> string {
    name := ifx label == "" then show_address(path.base) else label;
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
        live := region_snapshot(*app.region, *snapshot);
        print_watch(item, *snapshot, live);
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
    if !write_watch(item, *app.region, *value.value) return "write failed: published region unavailable or watch unresolved";
    report("Wrote %.\n", format_value(item.field, value.value.bytes.data));
    return "";
}

dump_region :: (app: *Inspector, arguments: string) -> string {
    line := arguments;
    address_text := word(*line);
    size, valid := parse_unsigned(line);
    if !valid || size == 0 || size > 256 return "usage: dump <address> <1..256 bytes>";
    address, ok := parse_address(address_text, cast(int) size);
    if !ok return "dump extends beyond the published region";
    snapshot: Region_Snapshot;
    if !region_snapshot(*app.region, *snapshot) return "published region unavailable";
    offset: u64;
    while offset < size {
        width := cast(int) min(size - offset, 16);
        field := Value_Type.{kind = .BYTES, width = width};
        bytes := snapshot.bytes.data + (address - REGION_BASE + offset);
        report("%  %\n", show_address(address + offset), format_value(field, bytes));
        offset += cast(u64) width;
    }
    return "";
}

pointer_command :: (app: *Inspector, arguments: string) -> string {
    line := arguments;
    target, ok := parse_address(word(*line));
    if !ok return "provide a target address in the published region";
    depth: u64 = 2;
    if line != "" {
        valid: bool;
        depth, valid = parse_unsigned(word(*line));
        if !valid || depth == 0 || depth > MAX_SEARCH_HOPS return "pointer search depth must be 1..4";
    }
    max_offset: u64;
    if line != "" {
        valid: bool;
        max_offset, valid = parse_unsigned(line, 16);
        if !valid || max_offset > 0x100 return "maximum hexadecimal offset must be 0..100";
    }
    snapshot: Region_Snapshot;
    if !region_snapshot(*app.region, *snapshot) return "published region unavailable";
    count := find_pointer_paths(*snapshot, target, cast(int) depth, cast(s64) max_offset);
    report("Pointer paths: %\n", count);
    if count == MAX_FOUND_PATHS report("Showing the first 50 paths.\n");
    return "";
}

load_watches :: (app: *Inspector, path: string, replace := false) -> string {
    if path == "" return "usage: load <table.CT>";
    table: Loaded_Table;
    defer array_free(table.watches);
    issue := read_table(path, *table);
    if issue != "" return issue;
    T.lock(*app.gate);
    defer T.unlock(*app.gate);
    existing := ifx replace then 0 else app.watches.items.count;
    if table.watches.count > MAX_WATCHES - existing return "not enough room in the watch list; no entries loaded";
    if replace {
        watch_deinit(*app.watches);
        app.watches = .{};
    }
    for table.watches watch_add(*app.watches, it);
    details := ifx table.skipped == 0 then "" else tprint(" Breakdown: % invalid record(s), % unsupported type(s), % unmapped address(es).",
                 table.invalid_records, table.unsupported_types, table.unavailable_addresses);
    report("Loaded % data watches; skipped % unsupported or out-of-region entries and % script blocks/entries; flattened % groups.%\n",
          table.watches.count, table.skipped, table.scripts, table.groups, details);
    return "";
}

save_watches :: (app: *Inspector, path: string) -> string {
    if path == "" return "usage: save <new-table.CT>";
    T.lock(*app.gate);
    xml := render_table(*app.watches);
    T.unlock(*app.gate);
    if xml.count > MAX_TABLE_BYTES return "the table exceeds 4 MiB; shorten or remove watch descriptions";

    key, ok := new_token();
    if !ok return "could not prepare table export";
    defer free(key);
    scratch_path := tprint("%.%.tmp", path, key);
    defer F.file_delete(scratch_path);
    if !F.write_entire_file(scratch_path, xml) || !F.file_move(scratch_path, path) {
        return "could not save the table (destination must not already exist)";
    }
    report("Saved % data watches.\n", app.watches.items.count);
    return "";
}

is_utf8 :: (text: string) -> bool {
    for text if it == 0 return false;
    return text.count == 0 || W.MultiByteToWideChar(W.CP_UTF8, 8, text.data, cast(s32) text.count, null, 0) > 0;
}

command_help :: () {
    report(#string HELP
Session:  attach <token> | detach | status | quit
Types:    u8 i8 u16 i16 u32 i32 u64 i64 f32 f64 bits:START:N bytes:N text:N wide:N
Address:  hex logical address, region, or region+HEX; integers use decimal or 0xHEX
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
Tables:   open <table.CT> | load <table.CT> (append) | save <new-table.CT>
HELP
    );
    report("\n");
}

#scope_file
kernel32 :: #system_library "kernel32";
SetEvent :: (event: W.HANDLE) -> s32 #foreign kernel32;
