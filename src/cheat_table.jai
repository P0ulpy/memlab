MAX_TABLE_BYTES :: 4 * 1024 * 1024;

Loaded_Table :: struct {
    watches: [..] Watch;
    skipped: int;
    invalid_records: int;
    unsupported_types: int;
    unavailable_addresses: int;
    scripts: int;
    groups: int;
}

// Reads real .CT XML, but translates only recognized data records to watches.
// Neither loading nor saving applies values or restores activation flags.
read_table :: (path: string, table: *Loaded_Table) -> string {
    file, opened := F.file_open(path);
    if !opened return "could not open the table";
    defer F.file_close(*file);
    length, sized := F.file_length(file);
    if !sized || length <= 0 || length > MAX_TABLE_BYTES return "table must be between 1 byte and 4 MiB";
    source := talloc_string(length);
    read_ok, bytes_read := F.file_read(file, source.data, length);
    if !read_ok || bytes_read != length return "could not read the table";

    stream := SHCreateMemStream(source.data, cast(u32) source.count);
    if stream == null return "could not open an XML stream";
    defer stream.vtable.release(stream);
    reader: *Xml_Reader;
    iid := XML_READER_IID;
    hr := CreateXmlReader(*iid, *reader, null);
    if hr != 0 || reader == null return "XmlLite could not create a reader";
    defer reader.vtable.release(reader);
    if reader.vtable.set_property(reader, 4, 0) != 0 ||  // DtdProcessing_Prohibit
       reader.vtable.set_property(reader, 6, MAX_XML_DEPTH) != 0 ||  // MaxElementDepth
       reader.vtable.set_input(reader, stream) != 0 {
        return "XmlLite could not initialize the reader";
    }

    state: Ct_Parse;
    defer array_free(state.entries);
    defer reset(*state.builder);
    while true {
        node: Xml_Node;
        hr = reader.vtable.read(reader, *node);
        if hr == 1 break;  // S_FALSE, end of stream.
        if hr != 0 return tprint("invalid .CT XML (0x%)", formatInt(cast,no_check(u32) hr, 16, 8));
        if node == .DOCTYPE return "document types are not supported";
        depth: u32;
        if reader.vtable.get_depth(reader, *depth) != 0 || depth >= MAX_XML_DEPTH return "invalid XML depth";
        if !read_table_node(*state, reader, node, cast(int) depth) return "invalid or oversized .CT structure";
    }
    if !state.found_root return "expected a CheatTable XML root element";

    table.scripts = state.lua_blocks;
    for *entry: state.entries {
        kind := trim_space(entry.fields[cast(int) Ct_Tag.VARIABLE_TYPE]);
        address_text := entry.fields[cast(int) Ct_Tag.ADDRESS];
        if entry.script || kind == "Auto Assembler Script" {
            table.scripts += 1;
            continue;
        }
        if flag(entry, .GROUP_HEADER) || (kind == "" && address_text == "" && entry.has_children) {
            table.groups += 1;
            continue;
        }
        field, supported := table_type(entry, kind);
        required_width := ifx entry.path.count > 0 then 8 else field.width;
        address, valid_address := table_address(address_text, required_width);
        if entry.invalid || !supported || !valid_address {
            table.skipped += 1;
            if entry.invalid table.invalid_records += 1;
            else if !supported table.unsupported_types += 1;
            else table.unavailable_addresses += 1;
            continue;
        }
        entry.path.base = address;
        label := unquote(entry.fields[cast(int) Ct_Tag.DESCRIPTION]);
        if label == "" label = show_address(address);
        array_add(*table.watches, .{label = label, path = entry.path, field = field});
    }
    return "";
}

// Only static hexadecimal arithmetic within the published region is supported.
table_address :: (source: string, width: int) -> u64, bool {
    text := trim_space(source);
    split := 0;
    while split < text.count && text[split] != #char "+" && text[split] != #char "-" split += 1;
    if split == text.count return parse_address(text, width);
    base_text := trim_space(slice(text, 0, split));
    base: u64 = REGION_BASE;
    if base_text != "region" {
        ok: bool;
        base, ok = parse_unsigned(base_text, 16);
        if !ok || !address_fits(base, 1) return 0, false;
    }
    offset, ok := parse_unsigned(trim_space(slice(text, split + 1, text.count - split - 1)), 16);
    if !ok || offset >= REGION_SIZE return 0, false;
    address := ifx text[split] == #char "+" then base + offset else base - offset;
    return address, address_fits(address, width);
}

render_table :: (list: *Watch_List) -> string {
    builder: String_Builder;
    append(*builder, "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<CheatTable CheatEngineTableVersion=\"45\">\n  <CheatEntries>\n");
    for *item: list.items {
        append(*builder, "    <CheatEntry>\n");
        print(*builder, "      <ID>%</ID>\n      <Description>&quot;", item.id);
        xml_escape(*builder, item.label);
        append(*builder, "&quot;</Description>\n");
        print(*builder, "      <VariableType>%</VariableType>\n", type_for_table(item.field));
        if item.field.kind == .SIGNED append(*builder, "      <ShowAsSigned>1</ShowAsSigned>\n");
        if item.field.hex append(*builder, "      <ShowAsHex>1</ShowAsHex>\n");
        if item.field.kind == .BYTES {
            print(*builder, "      <ByteLength>%</ByteLength>\n", item.field.width);
        }
        if item.field.kind == .BITS {
            print(*builder, "      <BitStart>%</BitStart>\n      <BitLength>%</BitLength>\n      <ShowAsBinary>%</ShowAsBinary>\n",
                  item.field.bit_start, item.field.bit_length, ifx item.field.binary then 1 else 0);
        }
        if item.field.kind == .TEXT || item.field.kind == .WIDE {
            wide := item.field.kind == .WIDE;
            units := ifx wide then item.field.width / 2 else item.field.width;
            print(*builder, "      <Length>%</Length>\n      <Unicode>%</Unicode>\n      <ZeroTerminate>%</ZeroTerminate>\n",
                  units, ifx wide then 1 else 0, ifx item.field.zero_terminate then 1 else 0);
        }
        print(*builder, "      <Address>%</Address>\n", formatInt(item.path.base, 16, 8));
        if item.path.count != 0 {
            append(*builder, "      <Offsets>\n");
            for 0..item.path.count-1 {
                offset := cast,no_check(u32) item.path.offsets[it];
                print(*builder, "        <Offset>%</Offset>\n", formatInt(offset, 16));
            }
            append(*builder, "      </Offsets>\n");
        }
        append(*builder, "    </CheatEntry>\n");
    }
    append(*builder, "  </CheatEntries>\n</CheatTable>\n");
    return builder_to_string(*builder,, temp);
}

#scope_file
#import "Basic";
F :: #import "File";
W :: #import "Windows";

MAX_XML_DEPTH :: 64;
MAX_CT_RECORDS :: 4096;
MAX_FIELD_BYTES :: 4096;

Ct_Tag :: enum {
    IGNORE; TABLE; ENTRIES; ENTRY; OFFSETS; OFFSET; ASSEMBLER; LUA;
    DESCRIPTION; VARIABLE_TYPE; ADDRESS; GROUP_HEADER; SHOW_SIGNED; SHOW_HEX;
    LENGTH; BYTE_LENGTH; UNICODE; CODE_PAGE; ZERO_TERMINATE; BIT_START; BIT_LENGTH; SHOW_BINARY;
}

Ct_Record :: struct {
    fields: [cast(int) Ct_Tag.SHOW_BINARY + 1] string;
    seen: u32;
    path: Watch_Path;
    script: bool;
    has_children: bool;
    invalid: bool;
}

Ct_Parse :: struct {
    roles: [MAX_XML_DEPTH] Ct_Tag;
    entry_at_depth: [MAX_XML_DEPTH] int;
    entries: [..] Ct_Record;
    found_root: bool;
    lua_blocks: int;
    field_depth := -1;
    field_size: int;
    builder: String_Builder;
}

read_table_node :: (state: *Ct_Parse, reader: *Xml_Reader, node: Xml_Node, depth: int) -> bool {
    if node == .START {
        name_ptr: *u16;
        uri: *u16;
        ns_size: u32;
        name_size: u32;
        if reader.vtable.get_namespace_uri(reader, *uri, *ns_size) != 0 ||
           reader.vtable.get_local_name(reader, *name_ptr, *name_size) != 0 return false;
        name := "";
        if ns_size == 0 && name_size <= 32 {
            name, _ = wide_to_utf8(name_ptr, cast(int) name_size);
        }

        parent := Ct_Tag.IGNORE;
        index := -1;
        if depth > 0 {
            parent = state.roles[depth - 1];
            index = state.entry_at_depth[depth - 1];
        }
        tag := ct_tag(parent, name);
        if depth == 0 {
            if name != "CheatTable" return false;
            tag = .TABLE;
            state.found_root = true;
        }
        if state.field_depth >= 0 {
            // Scalar fields cannot smuggle additional elements into their value.
            state.entries[index].invalid = true;
            tag = .IGNORE;
        }
        if tag == .ENTRY {
            if state.entries.count >= MAX_CT_RECORDS return false;
            if index >= 0 state.entries[index].has_children = true;
            index = state.entries.count;
            array_add(*state.entries, .{});
        }
        if tag == .ASSEMBLER state.entries[index].script = true;
        if tag == .LUA state.lua_blocks += 1;
        state.roles[depth] = tag;
        state.entry_at_depth[depth] = index;
        if tag == .OFFSET || tag >= .DESCRIPTION {
            if reader.vtable.is_empty_element(reader) != 0 {
                store_ct_field(*state.entries[index], tag, "");
            } else {
                state.field_depth = depth;
                state.field_size = 0;
            }
        }
    }
    // XmlLite reports the closing tag while its element still contributes to depth.
    if node == .FINISH && state.field_depth >= 0 && depth == state.field_depth + 1 {
        level := state.field_depth;
        text := builder_to_string(*state.builder,, temp);
        store_ct_field(*state.entries[state.entry_at_depth[level]], state.roles[level], text);
        state.field_depth = -1;
    }
    if state.field_depth >= 0 && depth == state.field_depth + 1 &&
       (node == .TEXT || node == .CDATA || node == .WHITESPACE) {
        value: *u16;
        length: u32;
        if reader.vtable.get_value(reader, *value, *length) != 0 || length > MAX_FIELD_BYTES return false;
        text, ok := wide_to_utf8(value, cast(int) length);
        if !ok || state.field_size + text.count > MAX_FIELD_BYTES return false;
        state.field_size += text.count;
        append(*state.builder, text);
    }
    return true;
}

ct_tag :: (parent: Ct_Tag, name: string) -> Ct_Tag {
    if parent == .TABLE {
        if name == "CheatEntries" return .ENTRIES;
        if name == "LuaScript" return .LUA;
    }
    if parent == .ENTRIES && name == "CheatEntry" return .ENTRY;
    if parent == .OFFSETS && name == "Offset" return .OFFSET;
    if parent != .ENTRY return .IGNORE;
    if name == {
    case "CheatEntries";    return .ENTRIES;
    case "Offsets";         return .OFFSETS;
    case "AssemblerScript"; return .ASSEMBLER;
    case "Description";     return .DESCRIPTION;
    case "VariableType";    return .VARIABLE_TYPE;
    case "Address";         return .ADDRESS;
    case "GroupHeader";     return .GROUP_HEADER;
    case "ShowAsSigned";    return .SHOW_SIGNED;
    case "ShowAsHex";       return .SHOW_HEX;
    case "Length";          return .LENGTH;
    case "ByteLength";      return .BYTE_LENGTH;
    case "Unicode";         return .UNICODE;
    case "CodePage";        return .CODE_PAGE;
    case "ZeroTerminate";   return .ZERO_TERMINATE;
    case "BitStart";        return .BIT_START;
    case "BitLength";       return .BIT_LENGTH;
    case "ShowAsBinary";    return .SHOW_BINARY;
    }
    return .IGNORE;
}

store_ct_field :: (entry: *Ct_Record, tag: Ct_Tag, content: string) {
    if tag == .OFFSET {
        offset, ok := parse_offset(content);
        if !ok || entry.path.count >= MAX_POINTER_OFFSETS {
            entry.invalid = true;
            return;
        }
        entry.path.offsets[entry.path.count] = offset;
        entry.path.count += 1;
        return;
    }
    slot := cast(int) tag;
    mask := (cast(u32) 1) << slot;
    if (entry.seen & mask) != 0 entry.invalid = true;
    entry.seen |= mask;
    entry.fields[slot] = content;
}

flag :: (entry: *Ct_Record, tag: Ct_Tag) -> bool {
    return trim_space(entry.fields[cast(int) tag]) == "1";
}

table_type :: (entry: *Ct_Record, kind: string) -> (field: Value_Type, ok: bool) {
    if kind == {
    case "Byte";    field.width = 1;
    case "2 Bytes"; field.width = 2;
    case "4 Bytes"; field.width = 4;
    case "8 Bytes"; field.width = 8;
    case "Float";   return .{kind = .FLOAT32, width = 4}, true;
    case "Double";  return .{kind = .FLOAT64, width = 8}, true;
    case "Binary";
        field, ok = bit_type(trim_space(entry.fields[cast(int) Ct_Tag.BIT_START]),
                             trim_space(entry.fields[cast(int) Ct_Tag.BIT_LENGTH]));
        field.binary = flag(entry, .SHOW_BINARY);
        return field, ok;
    case "Array of byte";
        units, valid := parse_unsigned(trim_space(entry.fields[cast(int) Ct_Tag.BYTE_LENGTH]));
        if !valid || units == 0 || units > MAX_VALUE_BYTES return field, false;
        return .{kind = .BYTES, width = cast(int) units}, true;
    case "String";
        if flag(entry, .CODE_PAGE) return field, false;
        units, valid := parse_unsigned(trim_space(entry.fields[cast(int) Ct_Tag.LENGTH]));
        wide := flag(entry, .UNICODE);
        scale := ifx wide then 2 else 1;
        if !valid || units == 0 || units > cast(u64) (MAX_VALUE_BYTES / scale) return field, false;
        field.kind = ifx wide then .WIDE else .TEXT;
        field.width = cast(int) units * scale;
        field.zero_terminate = trim_space(entry.fields[cast(int) Ct_Tag.ZERO_TERMINATE]) != "0";
        return field, true;
    case;
        return field, false;
    }
    field.kind = ifx flag(entry, .SHOW_SIGNED) then .SIGNED else .UNSIGNED;
    field.hex = flag(entry, .SHOW_HEX);
    return field, true;
}

type_for_table :: (field: Value_Type) -> string {
    if field.kind == .FLOAT32 return "Float";
    if field.kind == .FLOAT64 return "Double";
    if field.kind == .BITS return "Binary";
    if field.kind == .BYTES return "Array of byte";
    if field.kind == .TEXT || field.kind == .WIDE return "String";
    if field.width == 1 return "Byte";
    return tprint("% Bytes", field.width);
}

xml_escape :: (builder: *String_Builder, label: string) {
    for label {
        if it == {
        case #char "&";  append(builder, "&amp;");
        case #char "<";  append(builder, "&lt;");
        case #char ">";  append(builder, "&gt;");
        case #char "\""; append(builder, "&quot;");
        case #char "\r"; append(builder, "&#13;");
        case #char "\n"; append(builder, "&#10;");
        case #char "\t"; append(builder, "&#9;");
        case;
            if it >= 32 append(builder, it);
        }
    }
}

// The vtable layout is from the Windows SDK's xmllite.h. Unused methods are
// placeholders so only the calls made by this module need bindings.
Xml_Node :: enum u32 { START :: 1; TEXT :: 3; CDATA :: 4; DOCTYPE :: 10; WHITESPACE :: 13; FINISH :: 15; }
Xml_Stream :: struct { vtable: *Xml_Stream_Vtable; }
Xml_Stream_Vtable :: struct {
    query_interface: *void;
    add_ref: *void;
    release: #type (self: *Xml_Stream) -> u32 #c_call;
}
Xml_Reader :: struct { vtable: *Xml_Reader_Vtable; }
Xml_Reader_Vtable :: struct {
    query_interface: *void;
    add_ref: *void;
    release: #type (self: *Xml_Reader) -> u32 #c_call;
    set_input: #type (self: *Xml_Reader, stream: *Xml_Stream) -> s32 #c_call;
    get_property: *void;
    set_property: #type (self: *Xml_Reader, name: u32, value: s64) -> s32 #c_call;
    read: #type (self: *Xml_Reader, node: *Xml_Node) -> s32 #c_call;
    node_type: *void;
    first_attribute: *void;
    next_attribute: *void;
    attribute_by_name: *void;
    move_to_element: *void;
    qualified_name: *void;
    get_namespace_uri: #type (self: *Xml_Reader, value: **u16, length: *u32) -> s32 #c_call;
    get_local_name: #type (self: *Xml_Reader, value: **u16, length: *u32) -> s32 #c_call;
    get_prefix: *void;
    get_value: #type (self: *Xml_Reader, value: **u16, length: *u32) -> s32 #c_call;
    read_value_chunk: *void;
    get_base_uri: *void;
    is_default: *void;
    is_empty_element: #type (self: *Xml_Reader) -> s32 #c_call;
    get_line_number: *void;
    get_line_position: *void;
    get_attribute_count: *void;
    get_depth: #type (self: *Xml_Reader, depth: *u32) -> s32 #c_call;
}

XML_READER_IID :: W.GUID.{0x7279fc81, 0x709d, 0x4095, .[0xb6, 0x3d, 0x69, 0xfe, 0x4b, 0x0d, 0x90, 0x30]};
xmllite :: #system_library "xmllite";
shlwapi :: #system_library "shlwapi";
CreateXmlReader :: (iid: *W.GUID, reader: **Xml_Reader, allocator: *void) -> s32 #foreign xmllite;
SHCreateMemStream :: (bytes: *u8, count: u32) -> *Xml_Stream #foreign shlwapi;
