MAX_TABLE_BYTES :: 16 * 1024 * 1024;
Loaded_Table :: struct {
    xml_source:string;
    watches: [..] Watch;
    script_items: [..] Table_Script;
    entries: [..] Table_Entry_Report;
    skipped: int;
    invalid_records: int;
    unsupported_types: int;
    unavailable_addresses: int;
    scripts: int;
    groups: int;
}

Table_Entry_Report :: struct {
    source_path:string;
    options:u32;
    group:bool;
    active:bool;
    collapsed:bool;
    visible:bool = true;
    readable:bool;
    last_error:string;
    ordinal: int;
    parent: int;
    watch_id: int;
    script_index: int;
    source_id: string;
    dropdown:string;
    dropdown_link:string;
    dropdown_linked:bool;
    dropdown_flags:u32;
    label: string;
    kind: string;
    address: string;
    offsets: string;
    status: string;
    reason: string;
}

free_table_assessment :: (entries: *[..] Table_Entry_Report) {
    for entries.* {
        free(it.source_path); free(it.last_error);
        free(it.source_id); free(it.dropdown); free(it.dropdown_link); free(it.label); free(it.kind); free(it.address); free(it.offsets);
        free(it.status); free(it.reason);
    }
    array_free(entries.*);
    entries.* = [..] Table_Entry_Report.{};
}

copy_table_assessment :: (entry: Table_Entry_Report) -> Table_Entry_Report {
    result := entry;
    result.source_path=copy_string(entry.source_path); result.last_error=copy_string(entry.last_error);
    result.source_id=copy_string(entry.source_id); result.label=copy_string(entry.label);
    result.dropdown=copy_string(entry.dropdown);
    result.dropdown_link=copy_string(entry.dropdown_link);
    result.kind=copy_string(entry.kind); result.address=copy_string(entry.address);
    result.offsets=copy_string(entry.offsets);
    result.status=copy_string(entry.status); result.reason=copy_string(entry.reason);
    return result;
}

Table_Script :: struct {
    label: string;
    source: string;
    lua: bool;
}

free_table_scripts :: (scripts: *[..] Table_Script) {
    for *item: scripts.* {
        free(item.label);
        free(item.source);
    }
    array_free(scripts.*);
    scripts.* = [..] Table_Script.{};
}

// Imports recognized data records and retains scripts for inspection only.
// Neither loading nor saving applies values or restores activation flags.
read_table :: (path: string, table: *Loaded_Table, process := false, offline := false,
               symbols: *Published_Symbols = null, retain_source:=false) -> string {
    file, opened := F.file_open(path);
    if !opened return "could not open the table";
    defer F.file_close(*file);
    length, sized := F.file_length(file);
    if !sized || length <= 0 || length > MAX_TABLE_BYTES return "table must be between 1 byte and 16 MiB";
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
    defer array_free(state.lua_sources);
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

    for state.lua_sources {
        array_add(*table.script_items, .{label = copy_string("Table Lua"), source = copy_string(it), lua = true});
    }
    table.scripts = state.lua_sources.count;
    for *entry: state.entries {
        kind := trim_space(entry.fields[cast(int) Ct_Tag.VARIABLE_TYPE]);
        address_text := entry.fields[cast(int) Ct_Tag.ADDRESS];
        ordinal := it_index + 1;
        label := unquote(entry.fields[cast(int) Ct_Tag.DESCRIPTION]);
        offsets_builder:String_Builder;
        for 0..entry.path.count-1 print(*offsets_builder,"%%",ifx it==0 then "" else ",",entry.offset_text[it]);
        row := Table_Entry_Report.{ordinal=ordinal, parent=entry.parent_index+1,
                    source_path=path,options=entry.options,collapsed=(entry.options&1)!=0,group=flag(entry,.GROUP_HEADER) || (kind=="" && address_text=="" && entry.has_children),
                    source_id=entry.fields[cast(int) Ct_Tag.SOURCE_ID],dropdown=entry.fields[cast(int)Ct_Tag.DROPDOWN], label=label, kind=kind, address=address_text,
                    dropdown_link=entry.fields[cast(int)Ct_Tag.DROPDOWN_LINK],dropdown_linked=entry.fields[cast(int)Ct_Tag.DROPDOWN_LINK]!="",dropdown_flags=entry.dropdown_flags,
                    offsets=builder_to_string(*offsets_builder,,temp)};
        // Every XML entry gets a row, including duplicate/missing source IDs.
        array_add(*table.entries, row);
        assessment := *table.entries[table.entries.count-1];
        if !entry.offsets_valid {
            entry.offsets_valid = true;
            for 0..entry.path.count-1 {
                offset,ok:=table_offset_expression(entry.offset_text[it],symbols);
                if !ok { entry.path.expressions[it]=entry.offset_text[it]; continue; }
                entry.path.offsets[it]=offset;
            }
        }
        if entry.script || kind == "Auto Assembler Script" {
            assessment.status = "inspection-only";
            assessment.reason = "Executable script retained; execution compatibility is not provided by the XML loader";
            if entry.invalid {
                table.skipped += 1;
                table.invalid_records += 1;
                assessment.status = "unsupported";
                assessment.reason = "Duplicate scalar field or more than 32 pointer offsets";
                continue;
            }
            table.scripts += 1;
            if label == "" label = "Auto Assembler Script";
            source := entry.fields[cast(int) Ct_Tag.ASSEMBLER];
            array_add(*table.script_items, .{label = copy_string(label), source = copy_string(source)});
            assessment.script_index = table.script_items.count;
            continue;
        }
        field, supported := table_type(entry, kind);
        required_width := ifx entry.path.count > 0 then 8 else ifx supported then max(1,field.width) else 1;
        text := trim_space(address_text);
        address: u64;
        valid_address := false;
        if text.count > 1 && text[0] == #char "+" {
            if entry.parent_index >= 0 {
                parent := *state.entries[entry.parent_index];
                if parent.address_valid {
                    valid_address = relative_table_path(*entry.path, *parent.path,
                                                       slice(text, 1, text.count - 1), required_width,
                                                       ifx symbols!=null then symbols.span else REGION_SIZE);
                    address = entry.path.base;
                }
            }
        } else {
            address, valid_address = table_address(address_text, required_width, process,
                                     ifx symbols!=null then symbols.span else REGION_SIZE);
            if !process && !valid_address && symbols != null {
                address,valid_address = published_symbol_address(address_text,required_width,symbols);
            }
            if process && !valid_address valid_address = parse_module_path(address_text, *entry.path);
            if process && !valid_address && text!="" {
                entry.path.module=text;
                entry.path.expression=true;
                valid_address=true;
            }
            entry.path.process = process;
            if offline {
                if valid_address {
                    logical := text == "region" || (text.count > 6 && slice(text, 0, 6) == "region" &&
                               (text[6] == #char "+" || text[6] == #char " " || text[6] == #char "\t"));
                    entry.path.bind_on_attach = !logical;
                } else {
                    address, valid_address = table_address(address_text, required_width, true);
                    if !valid_address valid_address = parse_module_path(address_text, *entry.path);
                    if valid_address entry.path.process = true;
                }
            }
            entry.path.base = address;
        }
        entry.address_valid = valid_address && !entry.invalid && entry.offsets_valid;
        if flag(entry, .GROUP_HEADER) || (kind == "" && address_text == "" && entry.has_children) {
            table.groups += 1;
            assessment.status = "metadata-only";
            assessment.reason = "Group recognized; parent/child hierarchy retained";
            continue;
        }
        if entry.invalid || !entry.offsets_valid || !supported || !valid_address {
            table.skipped += 1;
            assessment.status = "unsupported";
            if entry.invalid {
                table.invalid_records += 1;
                assessment.reason = "Duplicate scalar field or more than 32 pointer offsets";
            } else if !entry.offsets_valid {
                table.invalid_records += 1;
                assessment.reason = tprint("Offset expression could not be evaluated: %",literal_text(row.offsets));
            } else if !supported {
                table.unsupported_types += 1;
                if kind=="Array of byte" {
                    length_text:=trim_space(entry.fields[cast(int)Ct_Tag.BYTE_LENGTH]);
                    if length_text=="0" assessment.reason="Zero-length byte array requires runtime resizing; dynamic record-size changes are not implemented";
                    else assessment.reason=tprint("Byte-array length is missing, invalid, or exceeds % bytes: %",MAX_VALUE_BYTES,literal_text(length_text));
                } else if kind=="String" assessment.reason=tprint("String length or encoding is invalid or exceeds % bytes of UTF-8/UTF-16 storage",MAX_VALUE_BYTES);
                else if kind=="Binary" assessment.reason="Bit range is invalid or exceeds 64 bits";
                else assessment.reason=tprint("Unsupported VariableType: %",literal_text(kind));
            } else {
                table.unavailable_addresses += 1;
                if text=="" assessment.reason="No address was provided for this data record";
                else if text[0]==#char "+" {
                    if entry.parent_index<0 assessment.reason="Relative address has no parent record";
                    else if !state.entries[entry.parent_index].address_valid {
                        assessment.reason=tprint("Parent record % has no bound address; cannot resolve relative address %",entry.parent_index+1,literal_text(text));
                    } else assessment.reason="Relative offset exceeds supported address or pointer-path bounds";
                } else {
                    _,static_address:=table_address(text,required_width,true);
                    if !process && !offline && static_address assessment.reason=tprint("Native address is outside this published logical region: %",literal_text(text));
                    else assessment.reason=tprint("Address symbol or expression could not be bound: %",literal_text(text));
                }
            }
            continue;
        }
        assessment.status = "importable";
        assessment.reason = "Data definition parsed; live resolution and game behavior are not verified";
        assessment.watch_id = table.watches.count+1;
        if label == "" label = ifx entry.path.module != "" then address_text else show_address(address);
        array_add(*table.watches, .{label = label, path = entry.path, field = field});
    }
    if retain_source table.xml_source=copy_string(source);
    return "";
}

published_symbol_address :: (source: string, width: int, symbols: *Published_Symbols) -> u64, bool {
    text := trim_space(source);
    split := 0;
    while split < text.count && text[split] != #char "+" && text[split] != #char "-" split += 1;
    name := trim_space(slice(text,0,split));
    for 0..symbols.count-1 {
        symbol := symbols.items[it];
        if symbol.name != name continue;
        address := symbol.address;
        if split != text.count {
            offset,ok := parse_unsigned(trim_space(slice(text,split+1,text.count-split-1)),16);
            if !ok || offset >= cast(u64)symbols.span return 0,false;
            if text[split] == #char "+" address += offset;
            else {
                if offset > address return 0,false;
                address -= offset;
            }
        }
        return address,address_fits_span(address,width,symbols.span);
    }
    return 0,false;
}

// Bounded arithmetic for offset metadata. It never interprets Lua or assembly.
table_offset_expression :: (text: string, symbols: *Published_Symbols) -> s32, bool {
    value,ok:=offset_integer(text,symbols,0);
    return cast,no_check(s32)value,ok;
}

offset_integer :: (source: string, symbols: *Published_Symbols, depth: int) -> s64, bool {
    text:=trim_space(source);
    if text.count==0 || text.count>256 || depth>16 return 0,false;
    for pass: 0..1 {
        index:=text.count-1;
        while index>0 {
            c:=text[index];
            operator:=ifx pass==0 then c==#char "+" || c==#char "-" else c==#char "*";
            if operator {
                a,ok_a:=offset_integer(slice(text,0,index),symbols,depth+1);
                b,ok_b:=offset_integer(slice(text,index+1,text.count-index-1),symbols,depth+1);
                if !ok_a || !ok_b return 0,false;
                value:s64;
                if c==#char "+" value=a+b;
                else if c==#char "-" value=a-b;
                else {
                    a_magnitude:=ifx a<0 then -a else a;
                    b_magnitude:=ifx b<0 then -b else b;
                    if b!=0 && a_magnitude>0xFFFFFFFF/b_magnitude return 0,false;
                    value=a*b;
                }
                return value,value>=-0x80000000 && value<=0xFFFFFFFF;
            }
            index-=1;
        }
    }
    if text[0]==#char "-" {
        v,ok:=offset_integer(slice(text,1,text.count-1),symbols,depth+1);
        return -v,ok && v>=0 && v<=0x80000000;
    }
    if symbols!=null for 0..symbols.count-1 {
        symbol:=symbols.items[it];
        if symbol.name==text return cast(s64)symbol.address,symbol.address<=0x7FFFFFFF;
    }
    number,ok:=parse_unsigned(text,16);
    return cast,no_check(s64)number,ok && number<=0xFFFFFFFF;
}

table_report :: (path: string, region: *Region = null) -> string {
    table: Loaded_Table;
    defer array_free(table.watches);
    defer array_free(table.entries);
    defer free_table_scripts(*table.script_items);
    symbols: Published_Symbols;
    snapshot: Region_Snapshot;
    live := region != null && region_snapshot(region,*snapshot);
    if live symbols=published_symbols(*snapshot,region.published_length);
    // Assess only data from a cooperating publisher, not executable scripts.
    issue := read_table(path,*table,offline=region==null || (region.view==null && region.process==null),symbols=*symbols);
    if issue != "" return issue;
    report("ordinal\tparent_ordinal\tsource_id\tdescription\ttype\taddress\toffsets\twatch_id\tstatus\treason\n");
    for *entry: table.entries {
        status:=entry.status;
        reason:=entry.reason;
        if live && entry.watch_id != 0 {
            buffer: Value_Buffer;
            _,ok:=published_read_watch(*table.watches[entry.watch_id-1],region,*buffer);
            marker:=table.watches[entry.watch_id-1].field.width==0;
            status=ifx !ok then "unresolved" else ifx marker then "address-only" else "live-readable";
            reason=ifx ok then "Original data definition resolves in this published snapshot; game semantics unverified"
                          else "Definition parsed but the pointer chain does not resolve in this snapshot";
            if ok && marker reason="Zero-length byte-array marker: address resolves, but the record contains no value bytes";
        }
        report("%\t%\t%\t%\t%\t%\t%\t%\t%\t%\n",entry.ordinal,entry.parent,
            literal_text(entry.source_id),literal_text(entry.label),literal_text(entry.kind),
            literal_text(entry.address),literal_text(entry.offsets),entry.watch_id,status,reason);
    }
    return "";
}

relative_table_path :: (path: *Watch_Path, parent: *Watch_Path, offset_text: string, width: int,
                       span: int = REGION_SIZE) -> bool {
    offset, ok := parse_unsigned(trim_space(offset_text), 16);
    if !ok || path.count + parent.count > MAX_POINTER_OFFSETS return false;
    result := parent.*;
    if result.count != 0 {
        if offset > 0xffffffff return false;
        combined := cast(s64) result.offsets[0] + cast(s64) offset;
        if combined < -2147483648 || combined > 2147483647 return false;
        result.offsets[0] = cast(s32) combined;
        if result.expressions[0]!="" result.expressions[0]=tprint("(%)+0x%",result.expressions[0],formatInt(offset,16));
    } else if result.module != "" {
        if result.module_subtract {
            if offset <= result.module_offset result.module_offset -= offset;
            else {
                result.module_offset = offset - result.module_offset;
                result.module_subtract = false;
            }
        } else {
            if result.module_offset > 0xffffffffffffffff - offset return false;
            result.module_offset += offset;
        }
    } else {
        if result.base > 0xffffffffffffffff - offset return false;
        result.base += offset;
        if result.process || result.bind_on_attach {
            if !process_address_fits(result.base, width) return false;
        } else if !address_fits_span(result.base, width, span) return false;
    }
    if path.count != 0 {
        combined := result;
        memcpy(combined.offsets.data,path.offsets.data,path.count*size_of(s32));
        memcpy(combined.expressions.data,path.expressions.data,path.count*size_of(string));
        for 0..result.count-1 { combined.offsets[path.count+it]=result.offsets[it]; combined.expressions[path.count+it]=result.expressions[it]; }
        combined.count = path.count + result.count;
        result = combined;
    }
    path.* = result;
    return true;
}

// Only static hexadecimal arithmetic is supported.
table_address :: (source: string, width: int, process: bool, span: int = REGION_SIZE) -> u64, bool {
    text := trim_space(source);
    split := 0;
    while split < text.count && text[split] != #char "+" && text[split] != #char "-" split += 1;
    if split == text.count {
        if !process return parse_address(text, width,span);
        address, ok := parse_unsigned(text, 16);
        return address, ok && process_address_fits(address, width);
    }
    base_text := trim_space(slice(text, 0, split));
    base: u64 = REGION_BASE;
    if process && base_text == "region" return 0, false;
    if base_text != "region" {
        ok: bool;
        base, ok = parse_unsigned(base_text, 16);
        if !ok || (!process && !address_fits_span(base, 1,span)) return 0, false;
    }
    offset, ok := parse_unsigned(trim_space(slice(text, split + 1, text.count - split - 1)), 16);
    if !ok || (!process && offset >= cast(u64)span) return 0, false;
    if text[split] == #char "+" && base > 0xffffffffffffffff - offset return 0, false;
    if text[split] == #char "-" && base < offset return 0, false;
    address := ifx text[split] == #char "+" then base + offset else base - offset;
    if process return address, process_address_fits(address, width);
    return address, address_fits_span(address, width,span);
}

render_table :: (list: *Watch_List, scripts: *[..] Table_Script) -> string {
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
        append(*builder, "      <Address>");
        if item.path.expression {
            xml_escape(*builder,item.path.module);
        } else if item.path.module != "" {
            append(*builder, "&quot;");
            xml_escape(*builder, item.path.module);
            append(*builder, "&quot;");
            if item.path.module_offset != 0 {
                print(*builder, "%%", ifx item.path.module_subtract then "-" else "+", formatInt(item.path.module_offset, 16));
            }
        } else {
            print(*builder, "%", formatInt(item.path.base, 16, 8));
        }
        append(*builder, "</Address>\n");
        if item.path.count != 0 {
            append(*builder, "      <Offsets>\n");
            for 0..item.path.count-1 {
                offset := cast,no_check(u32) item.path.offsets[it];
                append(*builder,"        <Offset>");
                if item.path.expressions[it]!="" xml_escape(*builder,item.path.expressions[it]);
                else print(*builder,"%",formatInt(offset,16));
                append(*builder,"</Offset>\n");
            }
            append(*builder, "      </Offsets>\n");
        }
        append(*builder, "    </CheatEntry>\n");
    }
    next_id := list.next_id;
    for *item: scripts.* {
        if item.lua continue;
        print(*builder, "    <CheatEntry>\n      <ID>%</ID>\n      <Description>&quot;", next_id);
        next_id += 1;
        xml_escape(*builder, item.label);
        append(*builder, "&quot;</Description>\n      <VariableType>Auto Assembler Script</VariableType>\n      <AssemblerScript>");
        xml_escape(*builder, item.source);
        append(*builder, "</AssemblerScript>\n    </CheatEntry>\n");
    }
    append(*builder, "  </CheatEntries>\n");
    for *item: scripts.* {
        if !item.lua continue;
        append(*builder, "  <LuaScript>");
        xml_escape(*builder, item.source);
        append(*builder, "</LuaScript>\n");
    }
    append(*builder, "</CheatTable>\n");
    return builder_to_string(*builder,, temp);
}

// Read one embedded file as inert bytes. Never load or execute it during import.
table_file_payload :: (source:string,wanted:string,container:string="Files")->[]u8,bool,string {
    if source.count<1 || source.count>MAX_TABLE_BYTES return .{},false,"source table exceeds size limits";
    stream:=SHCreateMemStream(source.data,cast(u32)source.count); if stream==null return .{},false,"could not create XML stream";
    defer stream.vtable.release(stream);
    reader:*Xml_Reader; iid:=XML_READER_IID;
    if CreateXmlReader(*iid,*reader,null)!=0 || reader==null return .{},false,"could not create XML reader";
    defer reader.vtable.release(reader);
    if reader.vtable.set_property(reader,4,0)!=0 || reader.vtable.set_property(reader,6,MAX_XML_DEPTH)!=0 || reader.vtable.set_input(reader,stream)!=0 return .{},false,"could not configure XML reader";
    in_files:bool; collecting:bool; ascii85:bool; builder:String_Builder; defer reset(*builder);
    while true {
        node:Xml_Node; status:=reader.vtable.read(reader,*node);
        if status==1 break;
        if status!=0 || node==.DOCTYPE return .{},false,"invalid table XML";
        depth:u32; if reader.vtable.get_depth(reader,*depth)!=0 || depth>=MAX_XML_DEPTH return .{},false,"invalid XML depth";
        if node==.START {
            name:*u16; length:u32;
            if reader.vtable.get_local_name(reader,*name,*length)!=0 return .{},false,"invalid XML element";
            text,ok:=wide_to_utf8(name,cast(int)length); if !ok return .{},false,"invalid XML name";
            if depth==0 && text!="CheatTable" return .{},false,"expected CheatTable";
            if depth==1 in_files=text==container;
            if in_files && depth==2 {
                filename:=text; encoding:string;
                attribute:=reader.vtable.first_attribute(reader);
                while attribute==0 {
                    key:*u16; key_count:u32; value:*u16; value_count:u32;
                    if reader.vtable.get_local_name(reader,*key,*key_count)!=0 || reader.vtable.get_value(reader,*value,*value_count)!=0 return .{},false,"invalid embedded-file attribute";
                    key_text,key_ok:=wide_to_utf8(key,cast(int)key_count); value_text,value_ok:=wide_to_utf8(value,cast(int)value_count);
                    if !key_ok || !value_ok return .{},false,"invalid embedded-file attribute encoding";
                    if key_text=="Name" filename=value_text;
                    if key_text=="Encoding" encoding=value_text;
                    attribute=reader.vtable.next_attribute(reader);
                }
                if attribute!=1 || reader.vtable.move_to_element(reader)!=0 return .{},false,"invalid XML attributes";
                collecting=filename==wanted; ascii85=encoding=="Ascii85";
                if collecting && encoding!="" && !ascii85 return .{},false,"unsupported embedded-file encoding";
            } else if collecting && depth>2 return .{},false,"nested element in embedded-file data";
        }
        if collecting && (node==.TEXT || node==.CDATA || node==.WHITESPACE) && depth==3 {
            value:*u16; length:u32;
            if reader.vtable.get_value(reader,*value,*length)!=0 || length>MAX_TABLE_BYTES return .{},false,"invalid embedded-file content";
            text,ok:=wide_to_utf8(value,cast(int)length); if !ok return .{},false,"invalid embedded-file text";
            append(*builder,text);
        }
        if collecting && node==.FINISH && depth==3 {
            payload:=trim_space(builder_to_string(*builder,,temp)); packed:[]u8;
            if ascii85 {
                issue:string; packed,issue=ce85_decode(payload); if issue!="" return .{},false,issue;
            } else {
                if payload.count%2!=0 return .{},false,"invalid embedded-file hexadecimal length";
                packed=NewArray(payload.count/2,u8);
                for packed {
                    hi:=hex_digit(payload[it_index*2]); lo:=hex_digit(payload[it_index*2+1]);
                    if hi<0 || lo<0 { free(packed.data); return .{},false,"invalid embedded-file hexadecimal data"; }
                    packed[it_index]=cast(u8)(hi*16+lo);
                }
            }
            defer free(packed.data);
            bytes,ok,error:=Table_Deflate.inflate_complete(packed,.RAW,MAX_TABLE_BYTES+4);
            if !ok return .{},false,tprint("invalid embedded-file compression: %",error);
            if ascii85 {
                if bytes.count<4 || read_le(bytes.data,4)!=cast(u64)(bytes.count-4) { free(bytes.data); return .{},false,"embedded-file length does not match data"; }
                for 0..bytes.count-5 bytes[it]=bytes[it+4];
                bytes.count-=4;
            }
            return bytes,true,"";
        }
    }
    return .{},false,"";
}

#scope_file
Table_Deflate :: #import "Extensions/Deflate";
#import "Basic";
F :: #import "File";
W :: #import "Windows";

MAX_XML_DEPTH :: 64;
MAX_CT_RECORDS :: 32768;
MAX_FIELD_BYTES :: 4096;

Ct_Tag :: enum {
    IGNORE; TABLE; ENTRIES; ENTRY; OFFSETS; OFFSET; ASSEMBLER; LUA; OPTIONS;
    DESCRIPTION; VARIABLE_TYPE; ADDRESS; GROUP_HEADER; SHOW_SIGNED; SHOW_HEX;
    LENGTH; BYTE_LENGTH; UNICODE; CODE_PAGE; ZERO_TERMINATE; BIT_START; BIT_LENGTH; SHOW_BINARY; DROPDOWN; DROPDOWN_LINK; SOURCE_ID;
}

Ct_Record :: struct {
    options:u32;
    dropdown_flags:u32;
    fields: [cast(int) Ct_Tag.SOURCE_ID + 1] string;
    seen: u32;
    path: Watch_Path;
    offset_text: [MAX_POINTER_OFFSETS] string;
    offsets_valid := true;
    script: bool;
    has_children: bool;
    invalid: bool;
    parent_index := -1;
    address_valid: bool;
}

Ct_Parse :: struct {
    roles: [MAX_XML_DEPTH] Ct_Tag;
    entry_at_depth: [MAX_XML_DEPTH] int;
    entries: [..] Ct_Record;
    found_root: bool;
    lua_sources: [..] string;
    field_depth := -1;
    field_size: int;
    builder: String_Builder;
}

read_ct_options :: (reader:*Xml_Reader,options:*u32,dropdown:=false)->bool {
    status:=reader.vtable.first_attribute(reader);
    if status==1 return true;
    if status!=0 return false;
    while status==0 {
        name:*u16; name_count:u32; value:*u16; value_count:u32;
        if reader.vtable.get_local_name(reader,*name,*name_count)!=0 || reader.vtable.get_value(reader,*value,*value_count)!=0 return false;
        if name_count<=64 && value_count==1 && value[0]==49 {
            text,ok:=wide_to_utf8(name,cast(int)name_count);
            if !ok return false;
            if dropdown {
                if text=="ReadOnly" options.*|=1;
                if text=="DescriptionOnly" options.*|=2;
                if text=="DisplayValueAsItem" options.*|=4;
            } else {
                if text=="moHideChildren" options.*|=1;
                if text=="moAlwaysHideChildren" options.*|=2;
                if text=="moActivateChildrenAsWell" options.*|=4;
                if text=="moDeactivateChildrenAsWell" options.*|=8;
                if text=="moRecursiveSetValue" options.*|=16;
                if text=="moAllowManualCollapseAndExpand" options.*|=32;
                if text=="moManualExpandCollapse" options.*|=64;
            }
        }
        status=reader.vtable.next_attribute(reader);
    }
    return status==1 && reader.vtable.move_to_element(reader)==0;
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
            if state.entry_at_depth[state.field_depth] < 0 return false;
            state.entries[index].invalid = true;
            tag = .IGNORE;
        }
        if tag == .ENTRY {
            if state.entries.count >= MAX_CT_RECORDS return false;
            if index >= 0 state.entries[index].has_children = true;
            parent_index := index;
            index = state.entries.count;
            array_add(*state.entries, .{parent_index = parent_index});
        }
        if tag == .ASSEMBLER state.entries[index].script = true;
        if tag==.OPTIONS && index>=0 {
            if !read_ct_options(reader,*state.entries[index].options) return false;
        }
        if tag==.DROPDOWN && index>=0 {
            if !read_ct_options(reader,*state.entries[index].dropdown_flags,true) return false;
        }
        state.roles[depth] = tag;
        state.entry_at_depth[depth] = index;
        if tag == .OFFSET || tag == .ASSEMBLER || tag == .LUA || tag >= .DESCRIPTION {
            if reader.vtable.is_empty_element(reader) != 0 {
                if tag == .LUA array_add(*state.lua_sources, "");
                else store_ct_field(*state.entries[index], tag, "");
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
        if state.roles[level] == .LUA array_add(*state.lua_sources, text);
        else store_ct_field(*state.entries[state.entry_at_depth[level]], state.roles[level], text);
        state.field_depth = -1;
    }
    if state.field_depth >= 0 && depth == state.field_depth + 1 &&
       (node == .TEXT || node == .CDATA || node == .WHITESPACE) {
        value: *u16;
        length: u32;
        if reader.vtable.get_value(reader, *value, *length) != 0 || length > MAX_TABLE_BYTES return false;
        text, ok := wide_to_utf8(value, cast(int) length);
        limit := ifx state.roles[state.field_depth] == .LUA || state.roles[state.field_depth] == .ASSEMBLER || state.roles[state.field_depth]==.DROPDOWN
                 then MAX_TABLE_BYTES else MAX_FIELD_BYTES;
        if !ok || state.field_size + text.count > limit return false;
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
    case "Options";         return .OPTIONS;
    case "AssemblerScript"; return .ASSEMBLER;
    case "Description";     return .DESCRIPTION;
    case "ID";              return .SOURCE_ID;
    case "DropDownList";    return .DROPDOWN;
    case "DropDownListLink";return .DROPDOWN_LINK;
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
        if entry.path.count >= MAX_POINTER_OFFSETS {
            entry.invalid = true;
            return;
        }
        entry.offset_text[entry.path.count] = content;
        if !ok entry.offsets_valid=false;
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
        if !valid || units > MAX_VALUE_BYTES return field, false;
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
    first_attribute: #type (self:*Xml_Reader)->s32 #c_call;
    next_attribute: #type (self:*Xml_Reader)->s32 #c_call;
    attribute_by_name: *void;
    move_to_element: #type (self:*Xml_Reader)->s32 #c_call;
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
