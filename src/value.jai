HEX_DIGITS :: "0123456789ABCDEF";
MAX_VALUE_BYTES :: 512;

Value_Kind :: enum { UNSIGNED; SIGNED; FLOAT32; FLOAT64; BITS; BYTES; TEXT; WIDE; }
Value_Type :: struct {
    kind: Value_Kind;
    width: int;
    hex := false;
    zero_terminate := true;
    bit_start := 0;
    bit_length := 0;
    binary := false;
}

Value_Buffer :: struct {
    bytes: [MAX_VALUE_BYTES] u8;
}

Value_Input :: struct {
    value: Value_Buffer;
    mask: Value_Buffer;
    used: int;
}

hex_digit :: (c: u8) -> int {
    if c >= #char "0" && c <= #char "9" return cast(int) (c - #char "0");
    if c >= #char "a" && c <= #char "f" return cast(int) (c - #char "a") + 10;
    if c >= #char "A" && c <= #char "F" return cast(int) (c - #char "A") + 10;
    return -1;
}

parse_unsigned :: (source: string, default_base: u64 = 10) -> u64, bool {
    text := source;
    base := default_base;
    if text.count > 2 && text[0] == #char "0" && (text[1] == #char "x" || text[1] == #char "X") {
        base = 16;
        text = slice(text, 2, text.count - 2);
    }
    if text.count == 0 return 0, false;
    n: u64;
    for text {
        digit := hex_digit(it);
        if digit < 0 || cast(u64) digit >= base return 0, false;
        u := cast(u64) digit;
        if n > (U64_MAX - u) / base return 0, false;
        n = n * base + u;
    }
    return n, true;
}

parse_address :: (source: string, length := 1, span: int = REGION_SIZE) -> u64, bool {
    text := trim_space(source);
    if text == "region" return REGION_BASE, address_fits_span(REGION_BASE,length,span);
    from_base := text.count > 7 && slice(text, 0, 7) == "region+";
    if from_base text = slice(text, 7, text.count - 7);
    address, ok := parse_unsigned(text, 16);
    if !ok return 0, false;
    if from_base {
        if address >= cast(u64)span return 0, false;
        address += REGION_BASE;
    }
    return address, address_fits_span(address, length,span);
}

show_address :: (address: u64) -> string {
    return tprint("0x%", formatInt(address, 16, 8));
}

parse_type :: (text: string) -> Value_Type, bool {
    if text == {
    case "u8";  return .{kind = .UNSIGNED, width = 1}, true;
    case "i8";  return .{kind = .SIGNED, width = 1}, true;
    case "u16"; return .{kind = .UNSIGNED, width = 2}, true;
    case "i16"; return .{kind = .SIGNED, width = 2}, true;
    case "u32"; return .{kind = .UNSIGNED, width = 4}, true;
    case "i32"; return .{kind = .SIGNED, width = 4}, true;
    case "u64"; return .{kind = .UNSIGNED, width = 8}, true;
    case "i64"; return .{kind = .SIGNED, width = 8}, true;
    case "f32"; return .{kind = .FLOAT32, width = 4}, true;
    case "f64"; return .{kind = .FLOAT64, width = 8}, true;
    }

    separator := 0;
    while separator < text.count && text[separator] != #char ":" separator += 1;
    if separator == text.count return .{}, false;
    name := slice(text, 0, separator);
    parameters := slice(text, separator + 1, text.count - separator - 1);
    if name == "bits" {
        split := 0;
        while split < parameters.count && parameters[split] != #char ":" split += 1;
        if split == parameters.count return .{}, false;
        return bit_type(slice(parameters, 0, split), slice(parameters, split + 1, parameters.count - split - 1));
    }
    units, ok := parse_unsigned(parameters);
    if !ok || units == 0 || units > MAX_VALUE_BYTES return .{}, false;
    width := cast(int) units;
    if name == "bytes" return .{kind = .BYTES, width = width}, true;
    if name == "text" return .{kind = .TEXT, width = width}, true;
    if name == "wide" && width <= MAX_VALUE_BYTES / 2 return .{kind = .WIDE, width = width * 2}, true;
    return .{}, false;
}

bit_type :: (start_text: string, length_text: string) -> Value_Type, bool {
    start, start_ok := parse_unsigned(start_text);
    bits, bits_ok := parse_unsigned(length_text);
    if !start_ok || start > 7 || !bits_ok || bits == 0 || bits > 64 return .{}, false;
    return .{kind = .BITS, width = cast(int) ((start + bits + 7) / 8),
             bit_start = cast(int) start, bit_length = cast(int) bits}, true;
}

type_name :: (field: Value_Type) -> string {
    if field.kind == {
    case .UNSIGNED; return tprint("u%", field.width * 8);
    case .SIGNED;   return tprint("i%", field.width * 8);
    case .FLOAT32;  return "f32";
    case .FLOAT64;  return "f64";
    case .BITS;     return tprint("bits:%:%", field.bit_start, field.bit_length);
    case .BYTES;    return tprint("bytes:%", field.width);
    case .TEXT;     return tprint("text:%", field.width);
    case .WIDE;     return tprint("wide:%", field.width / 2);
    }
    return "";
}

is_numeric :: (kind: Value_Kind) -> bool {
    return kind == .UNSIGNED || kind == .SIGNED || kind == .FLOAT32 || kind == .FLOAT64 || kind == .BITS;
}

value_alignment :: (field: Value_Type) -> int {
    if field.kind == .BITS return 1;
    if is_numeric(field.kind) return field.width;
    if field.kind == .WIDE return 2;
    return 1;
}

parse_value :: (field: Value_Type, source: string, pattern := false) -> (input: Value_Input, ok: bool) {
    text := source;
    input.used = field.width;
    for *byte: input.mask.bytes byte.* = 255;
    if field.kind == {
    case .UNSIGNED; #through;
    case .SIGNED;
        bits, valid := parse_integer_value(field, text);
        if !valid return input, false;
        write_le(input.value.bytes.data, field.width, bits);
    case .FLOAT32;
        value, valid, remainder := string_to_float(text);
        if !valid || remainder.count != 0 || M.is_nan_is_inf(value) return input, false;
        bits := (cast(*u32) *value).*;
        write_le(input.value.bytes.data, field.width, bits);
    case .FLOAT64;
        value, valid, remainder := string_to_float64(text);
        if !valid || remainder.count != 0 || M.is_nan_is_inf(value) return input, false;
        bits := (cast(*u64) *value).*;
        write_le(input.value.bytes.data, field.width, bits);
    case .BITS;
        base: u64 = ifx field.binary then 2 else 10;
        if text.count > 2 && (slice(text, 0, 2) == "0b" || slice(text, 0, 2) == "0B") {
            base = 2;
            text = slice(text, 2, text.count - 2);
        }
        bits, valid := parse_unsigned(text, base);
        if !valid || bits > U64_MAX >> (64 - field.bit_length) return input, false;
        for 0..field.bit_length-1 {
            position := field.bit_start + it;
            bit := cast(u8) ((bits >> it) & 1);
            input.value.bytes[position / 8] |= bit << (position % 8);
        }
    case .TEXT; #through;
    case .WIDE;
        text = unquote(text);
        for text if it == 0 return input, false;
        unit_width := ifx field.kind == .WIDE then 2 else 1;
        if field.kind == .TEXT {
            if text.count > field.width return input, false;
            input.used = text.count;
            for text input.value.bytes[it_index] = it;
        } else {
            wide: [MAX_VALUE_BYTES / 2] u16;
            if text.count == 0 {
                input.used = 0;
            } else {
                count := W.MultiByteToWideChar(W.CP_UTF8, 8, text.data, cast(s32) text.count,
                                              wide.data, cast(s32) (field.width / 2));
                if count <= 0 return input, false;
                input.used = cast(int) count * 2;
                for 0..input.used-1 input.value.bytes[it] = (cast(*u8) wide.data)[it];
            }
        }
        if pattern return input, input.used != 0;
        if field.zero_terminate && input.used > field.width - unit_width return input, false;
        input.used = field.width;
    case .BYTES;
        for 0..field.width-1 {
            token := word(*text);
            if token.count != 2 return input, false;
            bits: u8;
            mask: u8;
            for digit:token {
                bits <<= 4;
                mask <<= 4;
                if pattern && digit == #char "?" continue;
                nibble := hex_digit(digit);
                if nibble < 0 return input, false;
                bits |= cast(u8) nibble;
                mask |= 15;
            }
            input.value.bytes[it] = bits;
            input.mask.bytes[it] = mask;
        }
        if text != "" return input, false;
    }
    return input, true;
}

read_le :: (bytes: *u8, length: int) -> u64 {
    value: u64;
    for 0..length-1 value |= (cast(u64) bytes[it]) << (8 * it);
    return value;
}

write_le :: (bytes: *u8, length: int, value: u64) {
    for 0..length-1 bytes[it] = cast,no_check(u8) (value >> (8 * it));
}

value_mask :: (field: Value_Type, byte_index: int) -> u8 {
    if field.kind != .BITS return 255;
    first := max(field.bit_start - 8 * byte_index, 0);
    last := min(field.bit_start + field.bit_length - 8 * byte_index, 8);
    return cast(u8) (((1 << (last - first)) - 1) << first);
}

write_value :: (field: Value_Type, target: *u8, value: *u8) {
    for 0..field.width-1 {
        mask := value_mask(field, it);
        target[it] = (target[it] & ~mask) | (value[it] & mask);
    }
}

ordered_int :: (field: Value_Type, data: *u8) -> u64 {
    if field.kind == .BITS {
        bits: u64;
        for 0..field.bit_length-1 {
            position := field.bit_start + it;
            bit := (data[position / 8] >> (position % 8)) & 1;
            bits |= (cast(u64) bit) << it;
        }
        return bits;
    }
    bits := read_le(data, field.width);
    if field.kind == .SIGNED bits ^= 1 << (field.width * 8 - 1);
    return bits;
}

float_value :: (field: Value_Type, data: *u8) -> float64 {
    bits := read_le(data, field.width);
    if field.kind == .FLOAT64 return (cast(*float64) *bits).*;
    low := cast(u32) bits;
    return cast(float64) (cast(*float32) *low).*;
}

compare_value :: (field: Value_Type, current: *u8, other: *u8) -> (direction: int, ordered: bool) {
    if field.kind == .FLOAT32 || field.kind == .FLOAT64 {
        a := float_value(field, current);
        b := float_value(field, other);
        if a < b return -1, true;
        if a > b return 1, true;
        return 0, a == b;
    }
    if is_numeric(field.kind) {
        a := ordered_int(field, current);
        b := ordered_int(field, other);
        if a < b return -1, true;
        if a > b return 1, true;
        return 0, true;
    }
    return 0, false;
}

equal_value :: (field: Value_Type, current: *u8, other: *u8) -> bool {
    equal_bytes := true;
    for 0..field.width-1 {
        mask := value_mask(field, it);
        if (current[it] & mask) != (other[it] & mask) {
            equal_bytes = false;
            break;
        }
    }
    if equal_bytes return true;
    if field.kind != .FLOAT32 && field.kind != .FLOAT64 return false;
    direction, ordered := compare_value(field, current, other);
    return ordered && direction == 0;  // +0 and -0 are the same numeric value.
}

format_value :: (field: Value_Type, data: *u8) -> string {
    if field.kind == {
    case .SIGNED; #through;
    case .UNSIGNED;
        bits := read_le(data, field.width);
        if field.hex return tprint("0x%", formatInt(bits, 16, field.width * 2));
        if field.kind == .UNSIGNED return tprint("%", bits);
        shift := (8 - field.width) * 8;
        return tprint("%", (cast,no_check(s64) (bits << shift)) >> shift);
    case .FLOAT32; #through;
    case .FLOAT64;
        if field.kind == .FLOAT64 return tprint("%", formatFloat(float_value(field, data), mode = .SHORTEST));
        return tprint("%", formatFloat(cast(float32) float_value(field, data), mode = .SHORTEST));
    case .BITS;
        bits := ordered_int(field, data);
        if field.binary return tprint("0b%", formatInt(bits, 2, field.bit_length));
        return tprint("%", bits);
    case .TEXT;
        length := 0;
        while length < field.width && (!field.zero_terminate || data[length] != 0) length += 1;
        return tprint("\"%\"", literal_text(.{count = length, data = data}));
    case .WIDE;
        wide: [MAX_VALUE_BYTES / 2] u16;
        count := field.width / 2;
        for 0..count-1 {
            wide[it] = cast(u16) read_le(data + 2 * it, 2);
            if field.zero_terminate && wide[it] == 0 {
                count = it;
                break;
            }
        }
        text, ok := wide_to_utf8(wide.data, count);
        if !ok return "(invalid UTF-16)";
        return tprint("\"%\"", literal_text(text));
    case .BYTES;
        builder: String_Builder;
        for 0..field.width-1 {
            if it != 0 append(*builder, cast(u8) #char " ");
            append(*builder, HEX_DIGITS[data[it] >> 4]);
            append(*builder, HEX_DIGITS[data[it] & 15]);
        }
        return builder_to_string(*builder,, temp);
    }
    return "";
}

#scope_file
#import "Basic";
M :: #import "Math";
W :: #import "Windows";
U64_MAX :: cast(u64) 0xffffffffffffffff;

parse_integer_value :: (field: Value_Type, source: string) -> u64, bool {
    text := source;
    negative := text.count != 0 && text[0] == #char "-";
    if text.count != 0 && (text[0] == #char "+" || negative) text = slice(text, 1, text.count - 1);

    base: u64 = ifx field.hex && !negative then 16 else 10;
    magnitude, ok := parse_unsigned(text, base);
    if !ok return 0, false;
    unsigned_limit := U64_MAX >> ((8 - field.width) * 8);
    if field.kind == .UNSIGNED return magnitude, !negative && magnitude <= unsigned_limit;
    signed_limit := unsigned_limit >> 1;
    if negative {
        if magnitude > signed_limit + 1 return 0, false;
        if magnitude == 0 return 0, true;
        return ((~magnitude) + 1) & unsigned_limit, true;
    }
    hex_literal := text.count > 2 && text[0] == #char "0" && (text[1] == #char "x" || text[1] == #char "X");
    limit := ifx field.hex || hex_literal then unsigned_limit else signed_limit;
    return magnitude, magnitude <= limit;
}

