RECORD_OPTION_NAMES :: string.["moHideChildren","moAlwaysHideChildren","moActivateChildrenAsWell","moDeactivateChildrenAsWell","moRecursiveSetValue","moAllowManualCollapseAndExpand","moManualExpandCollapse"];
record_dropdown_source :: (app:*Inspector,index:int)->int,string {
    visited:[32]int;count:=0;
    while index>=0 && index<app.table_entries.count {
        if count==visited.count return -1,"dropdown link nesting exceeds 32";
        for 0..count-1 if visited[it]==index return -1,"cyclic dropdown link";
        visited[count]=index;count+=1;
        row:=app.table_entries[index];if !row.dropdown_linked return index,"";
        next:= -1;
        for app.table_entries if it.label==row.dropdown_link next=it_index;
        if next<0 return -1,tprint("dropdown source not found: %",row.dropdown_link);
        index=next;
    }
    return -1,"invalid dropdown record";
}
record_dropdown_line :: (text:string,at:*int)->string,string,bool {
    while at.*<text.count {
        start:=at.*;while at.*<text.count && text[at.*]!=10 && text[at.*]!=13 at.*+=1;
        line:=slice(text,start,at.*-start);while at.*<text.count && (text[at.*]==10 || text[at.*]==13) at.*+=1;
        if line=="" continue;
        for line if it==58 return slice(line,0,it_index),slice(line,it_index+1,line.count-it_index-1),true;
        return line,"",true;
    }
    return "","",false;
}
record_dropdown_equal :: (field:Value_Type,actual:string,candidate:string)->bool {
    if actual==candidate return true;
    left,ok:=parse_value(field,actual);if !ok return false;
    right,valid:=parse_value(field,candidate);return valid && equal_value(field,left.value.bytes.data,right.value.bytes.data);
}
record_dropdown_display :: (app:*Inspector,index:int,value:string)->string {
    if index<0 || index>=app.table_entries.count || (app.table_entries[index].dropdown_flags&4)==0 return value;
    source,issue:=record_dropdown_source(app,index);if issue!="" return value;
    watch:=watch_find(*app.watches,cast(u64)app.table_entries[index].watch_id);if watch==null return value;
    text:=app.table_entries[source].dropdown;at:=0;
    while true {
        candidate,description,ok:=record_dropdown_line(text,*at);if !ok break;
        if record_dropdown_equal(watch.field,value,candidate) {
            if (app.table_entries[index].dropdown_flags&2)!=0 return description;
            return tprint("%:%",candidate,description);
        }
    }
    return value;
}
record_create :: (app:*Inspector)->int,string {
    if app.table_entries.count>=65536 || app.watches.items.count>=MAX_WATCHES return -1,"record limit exceeded";
    id:u64=1;
    for app.table_entries { value,ok:=parse_unsigned(it.source_id); if ok && value>=id { if value==0xffffffffffffffff return -1,"record ID exhausted"; id=value+1; } }
    field:=Value_Type.{kind=.UNSIGNED,width=4}; path:Watch_Path;
    path.process=app.region.process!=null; path.bind_on_attach=app.region.process==null && app.region.view==null;
    watch_id,ok:=watch_add(*app.watches,.{label="New record",path=path,field=field}); if !ok return -1,"watch limit exceeded";
    row:=Table_Entry_Report.{ordinal=app.table_entries.count+1,source_id=tprint("%",id),label="New record",kind="4 Bytes",address="0",watch_id=cast(int)watch_id,status="importable",reason="Created through AddressList"};
    array_add(*app.table_entries,copy_table_assessment(row)); app.table_revision+=1;
    return app.table_entries.count-1,"";
}
record_set_type :: (app:*Inspector,index:int,code:s64)->string {
    if index<0 || index>=app.table_entries.count || record_active(app,index) return "disable the record before changing type";
    entry:=*app.table_entries[index]; watch:=watch_find(*app.watches,cast(u64)entry.watch_id);
    if app.assembler.lua_depth>0 return "cannot change record types while assembler Lua is running";
    if code==11 {
        if entry.script_index==0 { array_add(*app.scripts,.{label=copy_string(entry.label),source=copy_string("[ENABLE]\n[DISABLE]\n")}); entry.script_index=app.scripts.count; }
        if watch!=null { watch_remove(*app.watches,cast(u64)entry.watch_id); entry.watch_id=0; }
        free(entry.kind);entry.kind=copy_string("Auto Assembler Script");entry.group=false;app.table_revision+=1;return "";
    }
    names:=string.["u8","u16","u32","u64","f32","f64","text:50","wide:50","bytes:1","bits:0:1"];
    if code<0 || code>=names.count return "unsupported record type";
    field,ok:=parse_type(names[code]); if !ok return "invalid record type";
    if entry.script_index!=0 && app.assembler.sessions.count!=0 return "disable all assembler scripts before converting an assembler record to data";
    if watch==null {
        path:Watch_Path;path.process=app.region.process!=null;path.bind_on_attach=app.region.process==null && app.region.view==null;
        id,added:=watch_add(*app.watches,.{label=entry.label,path=path,field=field});if !added return "watch limit exceeded";
        entry.watch_id=cast(int)id;watch=watch_find(*app.watches,id);
        // A new data address is required; script text is not an address definition.
        free(entry.address);entry.address=copy_string("0");free(entry.offsets);entry.offsets="";
    }
    if entry.script_index!=0 {
        removed:=entry.script_index;script:=app.scripts[removed-1];free(script.label);free(script.source);
        array_ordered_remove_by_index(*app.scripts,removed-1);
        for *row:app.table_entries if row.script_index>removed row.script_index-=1;
        entry.script_index=0;
    }
    kinds:=string.["Byte","2 Bytes","4 Bytes","8 Bytes","Float","Double","String","String","Array of byte","Binary"];
    watch.field=field; free(entry.kind);entry.kind=copy_string(kinds[code]);entry.group=false;app.table_revision+=1; return "";
}
record_activation_event :: (app:*Inspector,index:int,active:bool,before:bool,current:bool)->bool,string {
    if app.lua.state==null return true,"";
    source:=tprint("if _mlRecordActivation then return _mlRecordActivation(%,%,%,%) end",index,ifx active then "true" else "false",ifx before then "true" else "false",ifx current then "true" else "false");
    result,issue:=lua_assembly_block(*app.lua,*app.region,*app.assembler,source);
    return result!="blocked",issue;
}
record_set_address :: (app:*Inspector,index:int,text:string)->string {
    if index<0 || index>=app.table_entries.count || text.count==0 || text.count>4096 || !is_utf8(text) return "invalid record address";
    watch:=watch_find(*app.watches,cast(u64)app.table_entries[index].watch_id);
    if watch==null return "record has no imported address definition";
    if app.table_entries[index].address==text return "";
    if app.region.process!=null || watch.path.process || watch.path.bind_on_attach {
        free(watch.path.module); watch.path.module=copy_string(text); watch.path.expression=true;
        watch.path.module_offset=0; watch.path.module_subtract=false; watch.path.base=0;
    } else {
        required:=ifx watch.path.count>0 then 8 else max(1,watch.field.width);
        span:=max(REGION_SIZE,app.region.published_length);
        address,ok:=table_address(text,required,false,span);
        if !ok {
            snapshot:Region_Snapshot;
            if region_snapshot(*app.region,*snapshot) { symbols:=published_symbols(*snapshot,span); address,ok=published_symbol_address(text,required,*symbols); }
        }
        if !ok return "published address is unresolved or outside the data region";
        free(watch.path.module); watch.path.module=""; watch.path.expression=false; watch.path.base=address;
    }
    free(app.table_entries[index].address); app.table_entries[index].address=copy_string(text);
    app.table_revision+=1;
    return "";
}
record_offset_metadata :: (entry:*Table_Entry_Report,watch:*Watch) {
    builder:String_Builder;
    for 0..watch.path.count-1 {
        if it>0 append(*builder,",");
        if watch.path.expressions[it]!="" append(*builder,watch.path.expressions[it]);
        else print(*builder,"%",formatInt(cast,no_check(u32)watch.path.offsets[it],16));
    }
    text:=builder_to_string(*builder,,temp); free(entry.offsets); entry.offsets=copy_string(text);
}
record_options :: (flags:u32)->string {
    builder:String_Builder; append(*builder,"["); first:=true;
    for RECORD_OPTION_NAMES if (flags&((cast(u32)1)<<it_index))!=0 {
        if !first append(*builder,","); append(*builder,it); first=false;
    }
    append(*builder,"]"); return builder_to_string(*builder,,temp);
}
record_parse_options :: (source:string)->u32,bool {
    text:=trim_space(source); result:u32;
    if text.count<2 || text[0]!=91 || text[text.count-1]!=93 return 0,false;
    rest:=trim_space(slice(text,1,text.count-2));
    while rest!="" {
        end:=0; while end<rest.count && rest[end]!=44 end+=1;
        name:=trim_space(slice(rest,0,end)); found:=false;
        for RECORD_OPTION_NAMES if name==it { result|=(cast(u32)1)<<it_index; found=true; break; }
        if !found return 0,false;
        if end==rest.count break;
        rest=trim_space(slice(rest,end+1,rest.count-end-1));
    }
    return result,true;
}
record_active :: (app:*Inspector,index:int)->bool {
    if index<0 || index>=app.table_entries.count return false;
    entry:=app.table_entries[index];
    if entry.script_index>0 { for app.assembler.sessions if it.id==cast(u64)entry.script_index return true; return false; }
    if entry.watch_id>0 { watch:=watch_find(*app.watches,cast(u64)entry.watch_id); return watch!=null && watch.freeze!=.OFF; }
    return entry.active;
}
record_set_active :: (app:*Inspector,index:int,active:bool,depth:int=0)->string {
    if index<0 || index>=app.table_entries.count || depth>32 return "invalid or excessively nested record";
    // Keep indexes, not pointers, across AA/Lua calls that can mutate the model.
    entry:=app.table_entries[index];
    before:=record_active(app,index);
    if before==active return "";
    generation:=app.table_generation;
    allowed,event_issue:=record_activation_event(app,index,active,true,before);
    if generation!=app.table_generation || index>=app.table_entries.count return "table replaced during activation callback";
    if event_issue!="" {
        free(app.table_entries[index].last_error);app.table_entries[index].last_error=copy_string(event_issue);return event_issue;
    }
    if !allowed return "";
    entry=app.table_entries[index];
    issue:="";
    if record_active(app,index)!=active {
        if entry.script_index>0 {
            script:=app.scripts[entry.script_index-1];
            if script.lua return "table Lua has no automatic enable/disable section";
            issue=ifx active then aa_enable(*app.assembler,*app.region,cast(u64)entry.script_index,script.source)
                  else aa_disable(*app.assembler,*app.region,cast(u64)entry.script_index,script.source);
        } else if entry.watch_id>0 {
            watch:=watch_find(*app.watches,cast(u64)entry.watch_id);
            if watch==null || !watch_freeze(watch,*app.region,ifx active then Freeze_Mode.EXACT else Freeze_Mode.OFF) issue="record cannot be frozen in the current attachment";
        } else if entry.group app.table_entries[index].active=active;
        else if active issue="this record has no supported editable value or executable script";
    }
    if before!=record_active(app,index) && (entry.options&3)!=0 {
        if (entry.options&1)!=0 app.table_entries[index].collapsed=!record_active(app,index);
        app.table_revision+=1;
    }
    if issue=="" && (entry.options & (ifx active then cast(u32)4 else cast(u32)8))!=0 {
        for child:index+1..app.table_entries.count-1 if app.table_entries[child].parent==index+1 {
            issue=record_set_active(app,child,active,depth+1);
            if issue!="" { issue=tprint("Child %: %. Earlier changes remain active; inspect individual records.",child+1,issue); break; }
        }
    }
    free(app.table_entries[index].last_error);
    app.table_entries[index].last_error=copy_string(issue);
    if issue=="" {
        _,event_error:=record_activation_event(app,index,active,false,record_active(app,index));
        if generation!=app.table_generation || index>=app.table_entries.count return "table replaced during activation callback";
        if event_error!="" { free(app.table_entries[index].last_error);app.table_entries[index].last_error=copy_string(event_error);return event_error; }
    }
    return issue;
}
record_value :: (app:*Inspector,index:int)->string,bool {
    if index<0 || index>=app.table_entries.count return "",false;
    watch:=watch_find(*app.watches,cast(u64)app.table_entries[index].watch_id);
    if watch==null return "??",false;
    bytes:Value_Buffer;
    address:u64; ok:bool;
    if watch.path.process address,ok=process_read_watch(watch,*app.region,*bytes);
    else address,ok=published_read_watch(watch,*app.region,*bytes);
    if !ok return "??",false;
    if watch.field.kind==.TEXT {
        count:=0; while count<watch.field.width && bytes.bytes[count]!=0 count+=1;
        result:=talloc_string(count);
        if count>0 memcpy(result.data,bytes.bytes.data,count);
        return result,true;
    }
    if watch.field.kind==.WIDE {
        count:=0; while count+1<watch.field.width && read_le(bytes.bytes.data+count,2)!=0 count+=2;
        return wide_to_utf8(cast(*u16)bytes.bytes.data,count/2);
    }
    return format_value(watch.field,bytes.bytes.data),true;
}
record_set_value :: (app:*Inspector,index:int,source:string,depth:int=0,recursive:bool=false)->string {
    if index<0 || index>=app.table_entries.count || depth>32 return "invalid record value target";
    entry:=app.table_entries[index];
    watch:=watch_find(*app.watches,cast(u64)entry.watch_id);
    propagate:=recursive || (entry.options&16)!=0;
    if watch==null && (!entry.group || !propagate) return "record has no supported value";
    if watch!=null {
    text:=source;
    if watch.field.kind==.TEXT || watch.field.kind==.WIDE text=tprint("\"%\"",source);
    parsed,ok:=parse_value(watch.field,text);
    if !ok return "value does not fit the record type";
    if !write_watch(watch,*app.region,*parsed.value) return "record address is unresolved or unwritable";
    }
    if propagate for child:index+1..app.table_entries.count-1 if app.table_entries[child].parent==index+1 {
        issue:=record_set_value(app,child,source,depth+1,recursive=true); if issue!="" return issue;
    }
    return "";
}
