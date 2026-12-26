MAX_WATCHES :: 16384;
MAX_POINTER_OFFSETS :: 32;
MAX_SEARCH_HOPS :: 8;
MAX_FOUND_PATHS :: 50;

Watch_Path :: struct {
    base: u64;
    process: bool;
    bind_on_attach: bool;
    module: string;
    expression:bool;
    module_offset: u64;
    module_subtract: bool;
    offsets: [MAX_POINTER_OFFSETS] s32;
    expressions:[MAX_POINTER_OFFSETS]string;
    count: int;
}

Freeze_Mode :: enum { OFF; EXACT; MIN; MAX; }

Watch :: struct {
    id: u64;
    label: string;
    path: Watch_Path;
    field: Value_Type;
    freeze: Freeze_Mode;
    fixed: Value_Buffer;
    freeze_error: bool;
}

Watch_List :: struct {
    items: [..] Watch;
    next_id: u64 = 1;
}

watch_add :: (list: *Watch_List, watch: Watch) -> u64, bool {
    if list.items.count >= MAX_WATCHES return 0, false;
    item := watch;
    item.id = list.next_id;
    item.label = copy_string(watch.label);
    item.path.module = copy_string(watch.path.module);
    for 0..watch.path.count-1 item.path.expressions[it]=copy_string(watch.path.expressions[it]);
    array_add(*list.items, item);
    list.next_id += 1;
    return item.id, true;
}

// IDs stay sorted: append assigns increasing IDs; removal preserves order.
watch_index :: (list:*Watch_List,id:u64)->int {
    first:=0; last:=list.items.count;
    while first<last {
        middle:=first+(last-first)/2;
        if list.items[middle].id<id first=middle+1;
        else last=middle;
    }
    if first<list.items.count && list.items[first].id==id return first;
    return -1;
}
watch_find :: (list:*Watch_List,id:u64)->*Watch {
    index:=watch_index(list,id);
    if index<0 return null;
    return *list.items[index];
}
watch_remove :: (list: *Watch_List, id: u64) -> bool {
    for *item: list.items {
        if item.id != id continue;
        free(item.label);
        free(item.path.module);
        for 0..item.path.count-1 free(item.path.expressions[it]);
        array_ordered_remove_by_index(*list.items, it_index);
        return true;
    }
    return false;
}

watch_deinit :: (list: *Watch_List) {
    for list.items {
        free(it.label);
        free(it.path.module);
        for index:0..it.path.count-1 free(it.path.expressions[index]);
    }
    array_free(list.items);
}

parse_offset :: (source: string) -> s32, bool {
    text := trim_space(source);
    negative := text.count > 0 && text[0] == #char "-";
    if negative || (text.count > 0 && text[0] == #char "+") text = slice(text, 1, text.count - 1);
    magnitude, ok := parse_unsigned(text, 16);
    if !ok || magnitude > 0xffffffff return 0, false;
    if negative {
        if magnitude > 0x80000000 return 0, false;
        return cast(s32) -cast(s64) magnitude, true;
    }
    return cast,no_check(s32) magnitude, true;
}

find_pointer_paths :: (snapshot: *Scan_Snapshot, target: u64, depth: int, max_offset: s64) -> int {
    search := Pointer_Search.{hop_limit = depth, max_offset = max_offset};
    defer array_free(search.slots);
    search.addresses[0] = target;
    for 0..(snapshot.bytes.count / 8)-1 {
        start := it * 8;
        value := read_le(snapshot.bytes.data + start, 8);
        if !address_fits_span(value,1,snapshot.bytes.count) continue;
        array_add(*search.slots,.{address = REGION_BASE + cast(u64) start, value = value});
        search.slot_count += 1;
    }
    search_pointers(*search, 0);
    return search.found;
}

resolve_watch :: (watch: *Watch, bytes: *u8, span: int = REGION_SIZE, region:*Region=null) -> (address: u64, ok: bool) {
    address = watch.path.base;
    // Cheat tables store offsets last hop first. Every intermediate read and
    // its source pointer must stay within the published logical region.
    index := watch.path.count;
    while index > 0 {
        index -= 1;
        if !address_fits_span(address, 8, span) return 0, false;
        pointer := read_le(bytes + (address - REGION_BASE), 8);
        if !address_fits_span(pointer, 1, span) return 0, false;
        offset,valid_offset:=watch_offset(watch,index,region);
        if !valid_offset return 0,false;
        resolved := cast(s64) pointer + offset;
        if resolved < REGION_BASE return 0, false;
        address = cast(u64) resolved;
    }
    return address, address_fits_span(address, max(1,watch.field.width), span);
}

published_read_watch :: (item: *Watch, region: *Region, value: *Value_Buffer) -> u64, bool {
    if !region_begin(region) return 0,false;
    defer region_end(region);
    address,ok := resolve_watch(item,region.view.bytes.data,region.published_length,region);
    if !ok return 0,false;
    source:=region.view.bytes.data+(address-REGION_BASE);
    memcpy(value.bytes.data,source,item.field.width);
    return address,true;
}

write_watch :: (item: *Watch, region: *Region, value: *Value_Buffer) -> bool {
    if item.path.process return process_write_watch(item, region, value);
    if region.process != null return false;
    if !region_begin(region) return false;
    defer region_end(region);
    bytes := region.view.bytes.data;
    address, ok := resolve_watch(item, bytes,region.published_length,region);
    if !ok return false;
    target := bytes + (address - REGION_BASE);
    write_value(item.field, target, value.bytes.data);
    if item.freeze != .OFF item.fixed = value.*;
    return true;
}

watch_freeze :: (item: *Watch, region: *Region, mode: Freeze_Mode) -> bool {
    if mode == .OFF {
        item.freeze = .OFF;
        item.freeze_error = false;
        return true;
    }
    if mode != .EXACT && !is_numeric(item.field.kind) return false;
    if item.path.process {
        source: Value_Buffer;
        _, ok := process_read_watch(item, region, *source);
        if !ok return false;
        if mode != .EXACT {
            _, ordered := compare_value(item.field, source.bytes.data, source.bytes.data);
            if !ordered return false;
        }
        item.fixed = source;
        item.freeze = mode;
        item.freeze_error = false;
        return true;
    }
    if region.process != null return false;
    if !region_begin(region) return false;
    defer region_end(region);
    bytes := region.view.bytes.data;
    address, ok := resolve_watch(item, bytes,region.published_length,region);
    if !ok return false;
    source := bytes + (address - REGION_BASE);
    if mode != .EXACT {
        _, ordered := compare_value(item.field, source, source);
        if !ordered return false;
    }
    memcpy(item.fixed.bytes.data,source,item.field.width);
    item.freeze = mode;
    return true;
}

enforce_freezes :: (list: *Watch_List, region: *Region) {
    if region.process != null {
        process_enforce_freezes(list, region);
        return;
    }
    any := false;
    for *item: list.items {
        if item.freeze == .OFF || item.path.process || item.field.width==0 continue;
        any = true;
        break;
    }
    if !any || !region_begin(region) return;
    defer region_end(region);

    occupied := NewArray(region.published_length,u8);
    defer free(occupied.data);
    bytes := region.view.bytes.data;
    for *item: list.items {
        if item.freeze == .OFF || item.path.process || item.field.width==0 continue;
        address, ok := resolve_watch(item, bytes,region.published_length,region);
        if !ok continue;
        offset := cast(int) (address - REGION_BASE);
        target := bytes + offset;
        // Moving pointer chains can cause watches to overlap. The earlier
        // watch wins that tick instead of two rules silently undoing each other.
        conflict := false;
        for 0..item.field.width-1 if (occupied[offset + it] & value_mask(item.field, it)) != 0 conflict = true;
        if conflict continue;
        for 0..item.field.width-1 occupied[offset + it] |= value_mask(item.field, it);

        if item.freeze != .EXACT {
            direction, ordered := compare_value(item.field, target, item.fixed.bytes.data);
            allowed := (item.freeze == .MIN && direction >= 0) || (item.freeze == .MAX && direction <= 0);
            if ordered && allowed {
                memcpy(item.fixed.bytes.data,target,item.field.width);
                continue;
            }
        }
        write_value(item.field, target, item.fixed.bytes.data);
    }
}

#scope_file
#import "Basic";

Pointer_Slot :: struct {
    address: u64;
    value: u64;
}

Pointer_Search :: struct {
    slots: [..] Pointer_Slot;
    slot_count: int;
    addresses: [MAX_SEARCH_HOPS + 1] u64;
    offsets: [MAX_SEARCH_HOPS] s64;
    hop_limit: int;
    max_offset: s64;
    found: int;
}

search_pointers :: (search: *Pointer_Search, hop: int) {
    for 0..search.slot_count-1 {
        if search.found == MAX_FOUND_PATHS return;
        candidate := search.slots[it];
        offset := cast(s64) search.addresses[hop] - cast(s64) candidate.value;
        if offset < -search.max_offset || offset > search.max_offset continue;
        cycle := false;
        for 0..hop if search.addresses[it] == candidate.address cycle = true;
        if cycle continue;

        search.offsets[hop] = offset;
        search.addresses[hop + 1] = candidate.address;
        offsets: String_Builder;
        for 0..hop {
            if it != 0 append(*offsets, ",");
            delta := search.offsets[it];
            magnitude := delta;
            if delta < 0 {
                append(*offsets, "-");
                magnitude = -delta;
            }
            print(*offsets, "%", formatInt(magnitude, 16));
        }
        report("  %  offsets=%\n", show_address(candidate.address), builder_to_string(*offsets,, temp));
        search.found += 1;
        if hop + 1 < search.hop_limit search_pointers(search, hop + 1);
    }
}
