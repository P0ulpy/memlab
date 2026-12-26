PROCESS_ACCESS :: 0x0010143A; // SYNCHRONIZE | QUERY_INFORMATION | QUERY_LIMITED_INFORMATION | VM_OPERATION | VM_READ | VM_WRITE | CREATE_THREAD

process_open :: (region: *Region, pid: u32,read_only:=false) -> bool {
    if pid == 0 return false;
    handle := OpenProcess(ifx read_only then cast(u32)0x00101010 else cast(u32)PROCESS_ACCESS, 0, pid);
    if handle==null && !read_only handle=OpenProcess(0x00101038,0,pid); // Preserve inspection when thread creation is denied.
    if handle == null return false;
    wow64: s32;
    if IsWow64Process(handle, *wow64) == 0 || W.WaitForSingleObject(handle, 0) != W.WAIT_TIMEOUT {
        W.CloseHandle(handle);
        return false;
    }
    region.process = handle;
    region.process_pid = pid;
    region.pointer_width = ifx wow64 != 0 then 4 else 8;
    return true;
}

process_online :: (region: *Region) -> bool {
    return region.process != null && W.WaitForSingleObject(region.process, 0) == W.WAIT_TIMEOUT;
}

process_address_fits :: (address: u64, length: int) -> bool {
    return address != 0 && length > 0 && address <= 0xffffffffffffffff - cast(u64) (length - 1);
}

process_read :: (region: *Region, address: u64, data: *u8, length: int) -> bool {
    if !process_online(region) || !process_address_fits(address, length) return false;
    transferred: u64;
    return ReadProcessMemory(region.process, cast(*void) address, data, cast(u64) length, *transferred) != 0 &&
           transferred == cast(u64) length;
}

process_write :: (region: *Region, address: u64, data: *u8, length: int) -> bool {
    if !process_online(region) || !process_address_fits(address, length) return false;
    transferred: u64;
    return WriteProcessMemory(region.process, cast(*void) address, data, cast(u64) length, *transferred) != 0 &&
           transferred == cast(u64) length;
}

parse_module_path :: (source: string, path: *Watch_Path) -> bool {
    text := trim_space(source);
    if text == "" return false;
    split := 0;
    quoted := text[0] == #char "\"";
    if quoted {
        split = 1;
        while split < text.count && text[split] != #char "\"" split += 1;
        if split == text.count || split == 1 return false;
        path.module = slice(text, 1, split - 1);
        split += 1;
    } else {
        while split < text.count && text[split] != #char "+" && text[split] != #char "-" split += 1;
        path.module = trim_space(slice(text, 0, split));
        dot := false;
        for path.module if it == #char "." dot = true;
        if !dot return false;
    }
    if path.module == "" || !is_utf8(path.module) return false;
    tail := trim_space(slice(text, split, text.count - split));
    if tail == "" return true;
    if tail[0] != #char "+" && tail[0] != #char "-" return false;
    path.module_subtract = tail[0] == #char "-";
    offset, ok := parse_unsigned(trim_space(slice(tail, 1, tail.count - 1)), 16);
    if !ok return false;
    path.module_offset = offset;
    return true;
}

Process_Module :: struct {
    size: u32;
    module_id: u32;
    process_id: u32;
    global_usage: u32;
    process_usage: u32;
    base: *u8;
    base_size: u32;
    module: W.HANDLE;
    name: [256] u16;
    path: [260] u16;
}

process_module_base :: (region: *Region, name: string) -> u64, bool {
    base,_,ok:=process_module_span(region,name); return base,ok;
}
process_snapshot_modules :: (pid:u32)->W.HANDLE {
    for 0..15 {
        snapshot:=CreateToolhelp32Snapshot(0x18,pid);
        if snapshot!=cast(W.HANDLE)0xffffffffffffffff || W.GetLastError()!=24 return snapshot;
        W.Sleep(5); // Toolhelp documents transient ERROR_BAD_LENGTH during module loads.
    }
    return cast(W.HANDLE)0xffffffffffffffff;
}
process_module_span :: (region:*Region,name:string)->u64,u64,bool {
    if !process_online(region) return 0,0,false;
    snapshot:=process_snapshot_modules(region.process_pid);
    if snapshot==cast(W.HANDLE)0xffffffffffffffff return 0,0,false;
    defer W.CloseHandle(snapshot);
    entry:Process_Module; entry.size=size_of(Process_Module);
    found:=Module32FirstW(snapshot,*entry); target:=native_wide(name);
    while found!=0 {
        if CompareStringOrdinal(target,-1,entry.name.data,-1,1)==2 || CompareStringOrdinal(target,-1,entry.path.data,-1,1)==2 return cast(u64)entry.base,entry.base_size,true;
        found=Module32NextW(snapshot,*entry);
    }
    return 0,0,false;
}

process_resolve_watch :: (item: *Watch, region: *Region) -> u64, bool {
    if !item.path.process || !process_online(region) return 0, false;
    address := item.path.base;
    if item.path.module != "" {
        base:u64; ok:bool;
        if region.symbols!=null {
            scope:AA_Session;
            base,ok=aa_address(region.symbols,*scope,region,item.path.module);
        } else base,ok=process_module_base(region,item.path.module);
        if !ok return 0, false;
        delta := item.path.module_offset;
        if item.path.module_subtract {
            if base < delta return 0, false;
            address = base - delta;
        } else {
            if base > 0xffffffffffffffff - delta return 0, false;
            address = base + delta;
        }
    }
    index := item.path.count;
    while index > 0 {
        index -= 1;
        bytes: [8] u8;
        if !process_read(region, address, bytes.data, region.pointer_width) return 0, false;
        pointer := read_le(bytes.data, region.pointer_width);
        parsed_offset,valid_offset:=watch_offset(item,index,region);
        if !valid_offset return 0,false;
        offset := cast(s64)parsed_offset;
        if offset < 0 {
            magnitude := cast(u64) -offset;
            if pointer < magnitude return 0, false;
            address = pointer - magnitude;
        } else {
            magnitude := cast(u64) offset;
            if pointer > 0xffffffffffffffff - magnitude return 0, false;
            address = pointer + magnitude;
        }
    }
    return address, process_address_fits(address,max(1,item.field.width));
}

process_read_watch :: (item: *Watch, region: *Region, value: *Value_Buffer) -> u64, bool {
    address, ok := process_resolve_watch(item, region);
    if !ok || (item.field.width>0 && !process_read(region, address, value.bytes.data, item.field.width)) return 0, false;
    return address, true;
}

process_write_watch :: (item: *Watch, region: *Region, value: *Value_Buffer) -> bool {
    current: Value_Buffer;
    address, ok := process_read_watch(item, region, *current);
    if !ok return false;
    write_value(item.field, current.bytes.data, value.bytes.data);
    if item.field.width>0 && !process_write(region, address, current.bytes.data, item.field.width) return false;
    if item.freeze != .OFF item.fixed = value.*;
    return true;
}

Process_Freeze_Range :: struct {
    address: u64;
    field: Value_Type;
}

process_enforce_freezes :: (list: *Watch_List, region: *Region) {
    occupied:=NewArray(list.items.count,Process_Freeze_Range);
    defer free(occupied.data);
    count := 0;
    for *item: list.items {
        if item.freeze == .OFF || !item.path.process || item.field.width==0 continue;
        value: Value_Buffer;
        address, ok := process_read_watch(item, region, *value);
        if !ok {
            process_freeze_failed(item);
            continue;
        }
        conflict := false;
        for 0..count-1 {
            prior := occupied[it];
            first := max(address, prior.address);
            last := min(address + cast(u64) item.field.width - 1, prior.address + cast(u64) prior.field.width - 1);
            if first > last continue;
            for first..last {
                if (value_mask(item.field, cast(int) (it - address)) &
                    value_mask(prior.field, cast(int) (it - prior.address))) != 0 {
                    conflict = true;
                    break;
                }
            }
            if conflict break;
        }
        if conflict {
            process_freeze_failed(item);
            continue;
        }
        occupied[count] = .{address = address, field = item.field};
        count += 1;
        if item.freeze != .EXACT {
            direction, ordered := compare_value(item.field, value.bytes.data, item.fixed.bytes.data);
            allowed := (item.freeze == .MIN && direction >= 0) || (item.freeze == .MAX && direction <= 0);
            if ordered && allowed {
                item.fixed = value;
                item.freeze_error = false;
                continue;
            }
        }
        write_value(item.field, value.bytes.data, item.fixed.bytes.data);
        if !process_write(region, address, value.bytes.data, item.field.width) {
            process_freeze_failed(item);
            continue;
        }
        item.freeze_error = false;
    }
}

process_freeze_failed :: (item: *Watch) {
    if !item.freeze_error {
        print("Warning: freeze #% could not be enforced (unreadable, unwritable, offline, or overlapping).\n",
              item.id, to_standard_error = true);
    }
    item.freeze_error = true;
}

#scope_file
W :: #import "Windows";
kernel32 :: #system_library "kernel32";
OpenProcess :: (access: u32, inherit: s32, pid: u32) -> W.HANDLE #foreign kernel32;
IsWow64Process :: (process: W.HANDLE, wow64: *s32) -> s32 #foreign kernel32;
ReadProcessMemory :: (process: W.HANDLE, address: *void, buffer: *u8, size: u64, transferred: *u64) -> s32 #foreign kernel32;
WriteProcessMemory :: (process: W.HANDLE, address: *void, buffer: *u8, size: u64, transferred: *u64) -> s32 #foreign kernel32;
CreateToolhelp32Snapshot :: (flags: u32, pid: u32) -> W.HANDLE #foreign kernel32;
Module32FirstW :: (snapshot: W.HANDLE, entry: *Process_Module) -> s32 #foreign kernel32;
Module32NextW :: (snapshot: W.HANDLE, entry: *Process_Module) -> s32 #foreign kernel32;
CompareStringOrdinal :: (a: *u16, a_length: s32, b: *u16, b_length: s32, ignore_case: s32) -> s32 #foreign kernel32;
