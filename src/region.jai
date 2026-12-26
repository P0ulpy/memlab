// The only memory this protocol exposes is a pagefile-backed, non-executable
// payload allocated by the publisher. Logical addresses are not OS pointers.
#assert OS == .WINDOWS;

REGION_BASE :: 0x10000000;
REGION_SIZE :: 4096;
PUBLISHED_MAX_SIZE :: 1024 * 1024;

Region :: struct {
    symbols:*AA_Engine;
    process: W.HANDLE;
    process_pid: u32;
    pointer_width: int;
    mapping: W.HANDLE;
    mutex: W.HANDLE;
    online: W.HANDLE;  // Owned by the publisher only.
    view: *Region_View;
    online_name: [80] u16;
    published_length: int;
}

Region_View :: struct {
    magic: u64;
    version: u32;
    length: u32;
    bytes: [REGION_SIZE] u8;
}

Region_Snapshot :: struct {
    bytes: [REGION_SIZE] u8;
}

Published_Symbol :: struct { name: string; address: u64; }
Published_Symbols :: struct {
    items: [16] Published_Symbol;
    count: int;
    span := REGION_SIZE;
}

// Optional v1 directory at payload offset C00. Entries are 32-byte ASCII
// names followed by little-endian 64-bit logical addresses, never OS pointers.
published_symbols :: (snapshot: *Region_Snapshot, length: int = REGION_SIZE) -> (symbols: Published_Symbols) {
    symbols.span = length;
    bytes := snapshot.bytes.data;
    if read_le(bytes+0xC00,8) != 0x31534C4F424D5953 return symbols;
    count := read_le(bytes+0xC08,8);
    if count > 16 return symbols;
    for 0..cast(int)count-1 {
        record := bytes+0xC10+it*40;
        length := 0;
        while length < 32 && record[length] != 0 length += 1;
        if length == 0 || length == 32 continue;
        address := read_le(record+32,8);
        if address > 0x7FFFFFFF continue; // Also permits numeric offset constants.
        name := string.{count=length,data=record};
        symbols.items[symbols.count] = .{name,address};
        symbols.count += 1;
    }
    return symbols;
}

region_connect :: (region: *Region, token: string) -> bool {
    if !valid_region_token(token) return false;

    ready := false;
    defer if !ready region_close(region);

    region.online_name = region_object_name(token, "-online");
    mutex_name := region_object_name(token, "-lock");
    region.mutex = OpenMutexW(SYNC_ACCESS | MUTEX_MODIFY_STATE, 0, mutex_name.data);
    if region.mutex == null return false;
    mapping_name := region_object_name(token, "-data");
    region.mapping = W.OpenFileMappingW(W.FILE_MAP_WRITE, 0, mapping_name.data);
    if region.mapping == null return false;
    region.view = cast(*Region_View) W.MapViewOfFile(region.mapping, W.FILE_MAP_WRITE, 0, 0, size_of(Region_View));
    if region.view == null return false;
    length := region.view.length;
    if length < REGION_SIZE || length > PUBLISHED_MAX_SIZE return false;
    region.published_length = cast(int) length;
    region.pointer_width=8;
    if length > REGION_SIZE {
        W.UnmapViewOfFile(region.view);
        region.view = cast(*Region_View) W.MapViewOfFile(region.mapping,W.FILE_MAP_WRITE,0,0,16+cast(u64)length);
        if region.view == null return false;
    }
    if !region_begin(region) return false;
    region_end(region);
    ready = true;
    return true;
}

valid_region_token :: (token: string) -> bool {
    if token.count != 32 return false;
    for token if hex_digit(it) < 0 return false;
    return true;
}

region_close :: (region: *Region) {
    if region.process != null W.CloseHandle(region.process);
    if region.online != null {
        if region_begin(region) {
            region.view.magic = 0;
            region_end(region);
        }
        W.CloseHandle(region.online);
    }
    if region.view != null W.UnmapViewOfFile(region.view);
    if region.mapping != null W.CloseHandle(region.mapping);
    if region.mutex != null W.CloseHandle(region.mutex);
    region.* = .{};
}

// Hold this lock whenever the payload is read or written. Only the publisher
// keeps an online handle, so surviving readers also notice a killed publisher.
region_begin :: (region: *Region) -> bool {
    if region.view == null return false;
    result := W.WaitForSingleObject(region.mutex, 500);
    if result == ABANDONED_MUTEX {
        // A dead writer could have left a partial update. Require a fresh region.
        region.view.magic = 0;
        region_end(region);
        return false;
    }
    if result != W.WAIT_OBJECT_0 return false;
    if region.view.magic != REGION_MAGIC || region.view.version != 1 || region.view.length != region.published_length {
        region_end(region);
        return false;
    }
    if region.online == null {
        presence := OpenEventW(SYNC_ACCESS, 0, region.online_name.data);
        if presence == null {
            region_end(region);
            return false;
        }
        W.CloseHandle(presence);
    }
    return true;
}

region_end :: (region: *Region) {
    ReleaseMutex(region.mutex);
}

region_snapshot :: (region: *Region, snapshot: *Region_Snapshot) -> bool {
    if !region_begin(region) return false;
    snapshot.bytes = region.view.bytes;
    region_end(region);
    return true;
}

address_fits :: (address: u64, length: int) -> bool {
    return address_fits_span(address,length,REGION_SIZE);
}

region_read_bytes :: (region:*Region,address:u64,data:*u8,length:int)->bool {
    if region.process!=null return process_read(region,address,data,length);
    if !region_begin(region) return false;
    defer region_end(region);
    if !address_fits_span(address,length,region.published_length) return false;
    memcpy(data,region.view.bytes.data+(address-REGION_BASE),length);
    return true;
}
region_write_bytes :: (region:*Region,address:u64,data:*u8,length:int)->bool {
    if region.process!=null return process_write(region,address,data,length);
    if !region_begin(region) return false;
    defer region_end(region);
    if !address_fits_span(address,length,region.published_length) return false;
    memcpy(region.view.bytes.data+(address-REGION_BASE),data,length);
    return true;
}

address_fits_span :: (address: u64, length: int, span: int) -> bool {
    return span >= REGION_SIZE && span <= PUBLISHED_MAX_SIZE && length > 0 && length <= span &&
           address >= REGION_BASE && address - REGION_BASE <= cast(u64)(span-length);
}

region_object_name :: (token: string, suffix: string) -> (wide: [80] u16) {
    prefix :: "Local\\MemLab-v1-";
    for prefix wide[it_index] = cast(u16) it;
    for token wide[prefix.count + it_index] = cast(u16) HEX_DIGITS[hex_digit(it)];
    for suffix wide[prefix.count + token.count + it_index] = cast(u16) it;
    return wide;
}

new_token :: () -> string, bool {
    guid: W.GUID;
    if CoCreateGuid(*guid) != 0 return "", false;
    key := alloc_string(32);
    guid_bytes := cast(*u8) *guid;
    for 0..15 {
        key[2 * it] = HEX_DIGITS[guid_bytes[it] >> 4];
        key[2 * it + 1] = HEX_DIGITS[guid_bytes[it] & 15];
    }
    return key, true;
}

#scope_file
W :: #import "Windows";
REGION_MAGIC :: 0x3142414c4d454d;
SYNC_ACCESS :: 0x00100000;
MUTEX_MODIFY_STATE :: 0x0001;
ABANDONED_MUTEX :: 0x80;
kernel32 :: #system_library "kernel32";
ole32 :: #system_library "ole32";

CoCreateGuid :: (guid: *W.GUID) -> s32 #foreign ole32;
OpenMutexW :: (desired_access: u32, inherit: s32, name: *u16) -> W.HANDLE #foreign kernel32;
ReleaseMutex :: (mutex: W.HANDLE) -> s32 #foreign kernel32;
OpenEventW :: (desired_access: u32, inherit: s32, name: *u16) -> W.HANDLE #foreign kernel32;

