// The only memory this protocol exposes is a pagefile-backed, non-executable
// payload allocated by the publisher. Logical addresses are not OS pointers.
#assert OS == .WINDOWS;

REGION_BASE :: 0x10000000;
REGION_SIZE :: 4096;

Region :: struct {
    mapping: W.HANDLE;
    mutex: W.HANDLE;
    online: W.HANDLE;  // Owned by the publisher only.
    view: *Region_View;
    online_name: [80] u16;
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

// Returns a 32-character token stored in the caller's allocator. The caller
// should initialize its payload under region_begin/region_end before sharing it.
region_publish :: (region: *Region) -> token: string, ok: bool {
    key, made_key := new_token();
    if !made_key return "", false;
    defer free(key);

    // Acquire every object before publishing the header. Reusing an existing
    // name, however unlikely, is an error rather than adopting that object.
    ready := false;
    defer if !ready region_close(region);

    mutex_name := region_object_name(key, "-lock");
    region.mutex = CreateMutexW(null, 1, mutex_name.data);
    if region.mutex == null || W.GetLastError() == W.ERROR_ALREADY_EXISTS return "", false;
    defer region_end(region);

    mapping_name := region_object_name(key, "-data");
    region.mapping = W.CreateFileMappingW(W.INVALID_HANDLE_VALUE, null, W.PAGE_READWRITE,
                                         0, size_of(Region_View), mapping_name.data);
    if region.mapping == null || W.GetLastError() == W.ERROR_ALREADY_EXISTS return "", false;
    region.view = cast(*Region_View) W.MapViewOfFile(region.mapping, W.FILE_MAP_WRITE, 0, 0, size_of(Region_View));
    if region.view == null return "", false;

    region.online_name = region_object_name(key, "-online");
    region.online = W.CreateEventW(null, 1, 1, region.online_name.data);
    if region.online == null return "", false;
    if W.GetLastError() == W.ERROR_ALREADY_EXISTS {
        W.CloseHandle(region.online);
        region.online = null;
        return "", false;
    }

    region.view.magic = REGION_MAGIC;
    region.view.version = 1;
    region.view.length = REGION_SIZE;
    ready = true;
    return copy_string(key), true;
}

region_connect :: (region: *Region, token: string) -> bool {
    if token.count != 32 return false;
    for token if hex_digit(it) < 0 return false;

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
    if !region_begin(region) return false;
    region_end(region);
    ready = true;
    return true;
}

region_close :: (region: *Region) {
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
    if region.view.magic != REGION_MAGIC || region.view.version != 1 || region.view.length != REGION_SIZE {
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
    return length > 0 && length <= REGION_SIZE && address >= REGION_BASE &&
           address - REGION_BASE <= cast(u64) (REGION_SIZE - length);
}

region_object_name :: (token: string, suffix: string) -> (wide: [80] u16) {
    prefix :: "Local\\MemLab-v1-";
    for prefix wide[it_index] = cast(u16) it;
    for token wide[prefix.count + it_index] = cast(u16) it;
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
CreateMutexW :: (attributes: *void, initial_owner: s32, name: *u16) -> W.HANDLE #foreign kernel32;
OpenMutexW :: (desired_access: u32, inherit: s32, name: *u16) -> W.HANDLE #foreign kernel32;
ReleaseMutex :: (mutex: W.HANDLE) -> s32 #foreign kernel32;
OpenEventW :: (desired_access: u32, inherit: s32, name: *u16) -> W.HANDLE #foreign kernel32;

