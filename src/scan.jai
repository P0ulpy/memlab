Scan_Frame :: struct {
    snapshot: Region_Snapshot;
    offsets: [REGION_SIZE] u16;
    count: int;
}

Scan_State :: struct {
    field: Value_Type;
    current: Scan_Frame;
    prior: Scan_Frame;
    initial: Region_Snapshot;
    started: bool;
    can_undo: bool;
}

Scan_Range :: struct {
    first := 0;
    limit := REGION_SIZE;   // Exclusive, in bytes from the logical base.
    stride := 0;            // 0 selects the type's natural alignment.
}

Scan_Mode :: enum {
    UNKNOWN; EXACT; GREATER; LESS; BETWEEN;
    CHANGED; UNCHANGED; INCREASED; DECREASED; INC_BY; DEC_BY;
}

Scan_Filter :: struct {
    mode: Scan_Mode;
    first: Value_Input;
    second: Value_Input;
    delta: u64;
    float_delta: float64;
    compare_first: bool;
}

parse_filter :: (field: Value_Type, source: string, refine: bool) -> (filter: Scan_Filter, ok: bool) {
    line := source;
    mode := word(*line);
    if refine && mode == "first" {
        filter.compare_first = true;
        mode = word(*line);
    }

    if mode == {
    case "unknown";   filter.mode = .UNKNOWN;
    case "exact";     filter.mode = .EXACT;
    case "gt";        filter.mode = .GREATER;
    case "lt";        filter.mode = .LESS;
    case "between";   filter.mode = .BETWEEN;
    case "changed";   filter.mode = .CHANGED;
    case "unchanged"; filter.mode = .UNCHANGED;
    case "increased"; filter.mode = .INCREASED;
    case "decreased"; filter.mode = .DECREASED;
    case "incby";     filter.mode = .INC_BY;
    case "decby";     filter.mode = .DEC_BY;
    case;             return filter, false;
    }
    uses_history := filter.mode >= .CHANGED;
    if uses_history && !refine return filter, false;
    if filter.compare_first && !uses_history return filter, false;
    if filter.mode == .UNKNOWN return filter, !refine && line == "";
    if filter.mode == .EXACT {
        filter.first, ok = parse_value(field, line, pattern = true);
        return filter, ok;
    }
    if filter.mode == .CHANGED || filter.mode == .UNCHANGED return filter, line == "";
    if !is_numeric(field.kind) return filter, false;
    if filter.mode == .INCREASED || filter.mode == .DECREASED return filter, line == "";
    if filter.mode == .INC_BY || filter.mode == .DEC_BY {
        if field.kind == .FLOAT32 || field.kind == .FLOAT64 {
            parsed, valid := parse_value(field, line);
            if !valid return filter, false;
            filter.float_delta = float_value(field, parsed.value.bytes.data);
            return filter, filter.float_delta > 0;
        }
        filter.delta, ok = parse_unsigned(line);
        return filter, ok && filter.delta != 0;
    }
    if filter.mode == .BETWEEN {
        filter.first, ok = parse_value(field, word(*line));
        if !ok return filter, false;
        filter.second, ok = parse_value(field, word(*line));
        if !ok || line != "" return filter, false;
        direction, ordered := compare_value(field, filter.first.value.bytes.data, filter.second.value.bytes.data);
        return filter, ordered && direction <= 0;
    }
    filter.first, ok = parse_value(field, line);
    return filter, ok;
}

scan_begin :: (scan: *Scan_State, field: Value_Type, range: Scan_Range, filter: *Scan_Filter, snapshot: *Region_Snapshot) {
    scan.field = field;
    scan.current.snapshot = snapshot.*;
    scan.current.count = 0;
    scan.initial = snapshot.*;
    scan.started = true;
    scan.can_undo = false;

    stride := ifx range.stride != 0 then range.stride else value_alignment(field);
    offset := range.first + (stride - range.first % stride) % stride;
    while offset + field.width <= range.limit {
        if scan_matches(field, filter, snapshot.bytes.data + offset, null) {
            scan.current.offsets[scan.current.count] = cast(u16) offset;
            scan.current.count += 1;
        }
        offset += stride;
    }
}

scan_refine :: (scan: *Scan_State, filter: *Scan_Filter, snapshot: *Region_Snapshot) {
    scan.prior = scan.current;
    scan.can_undo = true;
    reference := ifx filter.compare_first then scan.initial.bytes.data else scan.prior.snapshot.bytes.data;
    scan.current.snapshot = snapshot.*;
    scan.current.count = 0;
    for 0..scan.prior.count-1 {
        offset := scan.prior.offsets[it];
        if scan_matches(scan.field, filter, snapshot.bytes.data + offset, reference + offset) {
            scan.current.offsets[scan.current.count] = offset;
            scan.current.count += 1;
        }
    }
}

scan_undo :: (scan: *Scan_State) -> bool {
    if !scan.can_undo return false;
    scan.current = scan.prior;
    scan.can_undo = false;
    return true;
}

#scope_file
scan_matches :: (field: Value_Type, filter: *Scan_Filter, current: *u8, prior: *u8) -> bool {
    if filter.mode == {
    case .UNKNOWN; return true;
    case .EXACT;
        if is_numeric(field.kind) return equal_value(field, current, filter.first.value.bytes.data);
        for 0..filter.first.used-1 {
            if (current[it] & filter.first.mask.bytes[it]) != filter.first.value.bytes[it] return false;
        }
        return true;
    case .CHANGED;   return !equal_value(field, current, prior);
    case .UNCHANGED; return equal_value(field, current, prior);
    case .GREATER; #through;
    case .LESS; #through;
    case .BETWEEN;
        lower, ordered := compare_value(field, current, filter.first.value.bytes.data);
        if !ordered return false;
        if filter.mode == .GREATER return lower > 0;
        if filter.mode == .LESS return lower < 0;
        upper, high_ordered := compare_value(field, current, filter.second.value.bytes.data);
        return high_ordered && lower >= 0 && upper <= 0;
    case;
        direction, ordered := compare_value(field, current, prior);
        if !ordered return false;
        if filter.mode == .INCREASED return direction > 0;
        if filter.mode == .DECREASED return direction < 0;
        if filter.mode == .INC_BY && direction <= 0 return false;
        if filter.mode == .DEC_BY && direction >= 0 return false;

        high, low := current, prior;
        if direction < 0 high, low = prior, current;
        if field.kind != .FLOAT32 && field.kind != .FLOAT64 {
            return ordered_int(field, high) - ordered_int(field, low) == filter.delta;
        }
        delta := float_value(field, high) - float_value(field, low);
        if field.kind == .FLOAT32 return cast(float32) delta == cast(float32) filter.float_delta;
        return delta == filter.float_delta;
    }
}

