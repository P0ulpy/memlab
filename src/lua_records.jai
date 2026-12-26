Lua_Record_Data :: struct { magic:u64=0x4d4c524543303031; index:s64; generation:u64; }
#assert size_of(Lua_Record_Data)==24;
lua_push_record :: (runtime:*Lua_Runtime,state:*void,index:s64)->s32 {
    app:=runtime.owner;
    if app==null || index< -1 || index>=app.table_entries.count { runtime.push_nil(state); return 1; }
    runtime.get_field(state,-10002,"_mlRecordCache\0".data);
    if runtime.type(state,-1)!=5 {
        runtime.set_top(state,-2); runtime.create_table(state,0,0);
        runtime.push_value(state,-1); runtime.set_field(state,-10002,"_mlRecordCache\0".data);
    }
    cache:=runtime.get_top(state);
    runtime.raw_get(state,cache,cast(s32)(index+1));
    if runtime.type(state,-1)==7 && runtime.length(state,-1)==size_of(Lua_Record_Data) {
        existing:=cast(*Lua_Record_Data)runtime.to_userdata(state,-1);
        if existing!=null && existing.magic==0x4d4c524543303031 && (index<0 || existing.generation==app.table_generation) return 1;
    }
    runtime.set_top(state,cache);
    data:=cast(*Lua_Record_Data)runtime.new_userdata(state,size_of(Lua_Record_Data));
    data.*=.{index=index,generation=app.table_generation};
    runtime.get_field(state,-10002,ifx index<0 then "_mlListMeta\0".data else "_mlRecordMeta\0".data);
    if runtime.type(state,-1)!=5 {
        runtime.set_top(state,-3);
        return lua_record_error(runtime,state,"memory-record metatable was replaced");
    }
    runtime.set_metatable(state,-2);
    runtime.push_value(state,-1); runtime.raw_set(state,cache,cast(s32)(index+1));
    return 1;
}
lua_make_record :: (state:*void)->s32 #c_call {
    runtime:=lua_current_runtime(); if runtime==null return 0;
    push_context,defer_pop; context=lua_current_context();
    return lua_push_record(runtime,state,runtime.to_integer(state,1));
}
lua_record_string :: (runtime:*Lua_Runtime,state:*void,index:s32)->string {
    size:u64; data:=runtime.to_string(state,index,*size);
    if data==null || size>MAX_TABLE_BYTES return "";
    return .{count=cast(int)size,data=data};
}
lua_record_error :: (runtime:*Lua_Runtime,state:*void,error:string)->s32 {
    runtime.push_nil(state); runtime.push_string(state,error.data,cast(u64)error.count); return 2;
}
record_type_code :: (entry:*Table_Entry_Report)->s64 {
    if entry.script_index>0 return 11;
    names:=string.["Byte","2 Bytes","4 Bytes","8 Bytes","Float","Double","String"];
    for names if entry.kind==it return it_index;
    if entry.kind=="Array of byte" return 8;
    if entry.kind=="Binary" return 9;
    return 0;
}
lua_record_dispatch :: (state:*void)->s32 #c_call {
    runtime:=lua_current_runtime(); if runtime==null || runtime.owner==null return 0;
    push_context,defer_pop; context=lua_current_context();
    app:=runtime.owner;
    if runtime.type(state,1)!=7 || runtime.length(state,1)!=size_of(Lua_Record_Data) return lua_record_error(runtime,state,"expected a MemLab memory record");
    identity:=cast(*Lua_Record_Data)runtime.to_userdata(state,1);
    if identity==null || identity.magic!=0x4d4c524543303031 return lua_record_error(runtime,state,"invalid memory record userdata");
    index:=identity.index;
    if index>=0 && (identity.generation!=app.table_generation || index>=app.table_entries.count) return lua_record_error(runtime,state,"memory record belongs to a replaced table");
    op:=lua_record_string(runtime,state,2);
    if op=="count" {
        count:=ifx index<0 then app.table_entries.count else 0;
        if index>=0 for entry:app.table_entries if entry.parent==index+1 count+=1;
        runtime.push_integer(state,count); return 1;
    }
    if op=="at" {
        child:=runtime.to_integer(state,3);
        if child<0 { runtime.push_nil(state); return 1; }
        if index<0 return lua_push_record(runtime,state,child);
        for entry:app.table_entries if entry.parent==index+1 {
            if child==0 return lua_push_record(runtime,state,it_index);
            child-=1;
        }
        runtime.push_nil(state); return 1;
    }
    if index<0 {
        if op=="create" {
            created,issue:=record_create(app); if issue!="" return lua_record_error(runtime,state,issue); return lua_push_record(runtime,state,created);
        } else if op=="byid" {
            id:=runtime.to_integer(state,3);
            for entry:app.table_entries {
                value,ok:=parse_unsigned(entry.source_id);
                if ok && id>=0 && value==cast(u64)id return lua_push_record(runtime,state,it_index);
            }
        } else if op=="bydescription" {
            description:=lua_record_string(runtime,state,3);
            // CE's description cache retains the last duplicate description.
            at:=app.table_entries.count;
            while at>0 { at-=1; if app.table_entries[at].label==description return lua_push_record(runtime,state,at); }
        } else return lua_record_error(runtime,state,tprint("unsupported AddressList operation: %",op));
        runtime.push_nil(state); return 1;
    }
    entry:=app.table_entries[index];
    watch:=watch_find(*app.watches,cast(u64)entry.watch_id);
    if op=="stringsize" || op=="stringunicode" || op=="stringcodepage" || op=="=stringsize" || op=="=stringunicode" || op=="=stringcodepage" || op=="binarystartbit" || op=="binarysize" || op=="=binarystartbit" || op=="=binarysize" {
        if watch==null return lua_record_error(runtime,state,"record has no data watch");
        field:=watch.field;binary:=op=="binarystartbit" || op=="binarysize" || op=="=binarystartbit" || op=="=binarysize";
        if binary && field.kind!=.BITS return lua_record_error(runtime,state,"Binary settings require a binary record");
        if !binary && field.kind!=.TEXT && field.kind!=.WIDE return lua_record_error(runtime,state,"String settings require a string record");
        if op[0]!=61 {
            if op=="stringsize" runtime.push_integer(state,field.width/(ifx field.kind==.WIDE then 2 else 1));
            else if op=="binarystartbit" runtime.push_integer(state,field.bit_start);
            else if op=="binarysize" runtime.push_integer(state,field.bit_length);
            else runtime.push_boolean(state,cast(s32)(op=="stringunicode" && field.kind==.WIDE));
            return 1;
        }
        if record_active(app,index) return lua_record_error(runtime,state,"disable record before changing type-specific settings");
        value:=runtime.to_integer(state,3);
        if (op=="=stringsize" || op=="=binarystartbit" || op=="=binarysize") && (runtime.type(state,3)!=3 || runtime.to_number(state,3)!=cast(float64)value) return lua_record_error(runtime,state,"type-specific size/offset requires an integer");
        if op=="=stringsize" {
            unit:=ifx field.kind==.WIDE then 2 else 1;
            if value<1 || value>MAX_VALUE_BYTES/unit return lua_record_error(runtime,state,"string size exceeds value capacity");
            field.width=cast(int)value*unit;
        } else if op=="=stringunicode" {
            count:=field.width/(ifx field.kind==.WIDE then 2 else 1);wide:=runtime.to_boolean(state,3)!=0;
            if wide && count>MAX_VALUE_BYTES/2 return lua_record_error(runtime,state,"Unicode size exceeds value capacity");
            field.kind=ifx wide then .WIDE else .TEXT;field.width=count*(ifx wide then 2 else 1);
        } else if op=="=stringcodepage" {
            if runtime.to_boolean(state,3)!=0 return lua_record_error(runtime,state,"codepage strings are not implemented");
        } else {
            if (op=="=binarystartbit" && (value<0 || value>7)) || (op=="=binarysize" && (value<1 || value>64)) return lua_record_error(runtime,state,"binary range must use start bit 0..7 and size 1..64");
            if op=="=binarystartbit" field.bit_start=cast(int)value;else field.bit_length=cast(int)value;
            field.width=(field.bit_start+field.bit_length+7)/8;
        }
        watch.field=field;app.table_revision+=1;runtime.push_boolean(state,1);return 1;
    }
    if op=="parent" { if entry.parent==0 { runtime.push_nil(state); return 1; } return lua_push_record(runtime,state,entry.parent-1); }
    if op=="id" { id,ok:=parse_unsigned(entry.source_id); runtime.push_integer(state,ifx ok then cast,no_check(s64)id else -1); return 1; }
    if op=="dropdownlinked" { runtime.push_boolean(state,cast(s32)entry.dropdown_linked);return 1; }
    if op=="dropdownlinkedmemrec" { runtime.push_string(state,entry.dropdown_link.data,cast(u64)entry.dropdown_link.count);return 1; }
    if op=="=dropdownlinked" || op=="=dropdownlinkedmemrec" {
        if op=="=dropdownlinked" app.table_entries[index].dropdown_linked=runtime.to_boolean(state,3)!=0;
        else { value:=lua_record_string(runtime,state,3);free(app.table_entries[index].dropdown_link);app.table_entries[index].dropdown_link=copy_string(value); }
        app.table_revision+=1;runtime.push_boolean(state,1);return 1;
    }
    flags:=string.["dropdownreadonly","dropdowndescriptiononly","displayasdropdownlistitem"];
    for flags if op==it || op==tprint("=%",it) {
        bit:=cast(u32)1<<it_index;
        if op==it runtime.push_boolean(state,cast(s32)((entry.dropdown_flags&bit)!=0));
        else { if runtime.to_boolean(state,3)!=0 app.table_entries[index].dropdown_flags|=bit;else app.table_entries[index].dropdown_flags&=~bit;app.table_revision+=1;runtime.push_boolean(state,1); }
        return 1;
    }
    if op=="=dropdown" {
        value:=lua_record_string(runtime,state,3);free(app.table_entries[index].dropdown);app.table_entries[index].dropdown=copy_string(value);app.table_revision+=1;
        runtime.push_boolean(state,1);return 1;
    }
    if op=="dropdown" || op=="dropdownowner" || op=="dropdownstamp" {
        source,issue:=record_dropdown_source(app,cast(int)index);if issue!="" return lua_record_error(runtime,state,issue);
        if op=="dropdownowner" return lua_push_record(runtime,state,source);
        if op=="dropdownstamp" { stamp:=tprint("%:%",source,app.table_revision);runtime.push_string(state,stamp.data,cast(u64)stamp.count);return 1; }
        if op=="dropdown" { value:=app.table_entries[source].dropdown;runtime.push_string(state,value.data,cast(u64)value.count);return 1; }
    }
    if op=="=type" {
        issue:=record_set_type(app,index,runtime.to_integer(state,3));if issue!="" return lua_record_error(runtime,state,issue);runtime.push_boolean(state,1);return 1;
    }
    if op=="=isgroupheader" {
        if record_active(app,index) return lua_record_error(runtime,state,"disable record before changing group state");
        group:=runtime.to_boolean(state,3)!=0;
        if group && entry.watch_id>0 { watch_remove(*app.watches,cast(u64)entry.watch_id);app.table_entries[index].watch_id=0; }
        app.table_entries[index].group=group;app.table_revision+=1;runtime.push_boolean(state,1);return 1;
    }
    if op=="=parent" {
        parent:=runtime.to_integer(state,3);
        if parent< -1 || parent>=index return lua_record_error(runtime,state,"parent must precede child in table order");
        app.table_entries[index].parent=cast(int)(parent+1);app.table_revision+=1;runtime.push_boolean(state,1);return 1;
    }
    if op=="index" { runtime.push_integer(state,index); return 1; }
    if op=="type" { runtime.push_integer(state,ifx watch!=null && watch.field.kind==.WIDE then 7 else record_type_code(*entry)); return 1; }
    if op=="active" { runtime.push_boolean(state,cast(s32)record_active(app,index)); return 1; }
    if op=="isgroupheader" { runtime.push_boolean(state,cast(s32)entry.group); return 1; }
    if op=="aobsize" {
        if watch==null || watch.field.kind!=.BYTES return lua_record_error(runtime,state,"record is not an imported byte array");
        runtime.push_integer(state,watch.field.width); return 1;
    }
    if op=="collapsed" { runtime.push_boolean(state,cast(s32)entry.collapsed); return 1; }
    if op=="visible" { runtime.push_boolean(state,cast(s32)entry.visible); return 1; }
    if op=="isreadable" || op=="isreadableaddress" { runtime.push_boolean(state,cast(s32)entry.readable); return 1; }
    if op=="showashex" { runtime.push_boolean(state,cast(s32)(watch!=null && watch.field.hex)); return 1; }
    if op=="lastaaexecutionfailed" { runtime.push_boolean(state,cast(s32)(entry.last_error!="")); return 1; }
    if op=="offsetcount" { runtime.push_integer(state,ifx watch!=null then watch.path.count else 0); return 1; }
    if op=="offset" {
        offset:=runtime.to_integer(state,3);
        if watch==null || offset<0 || offset>=watch.path.count return lua_record_error(runtime,state,"offset index out of bounds");
        value,ok:=watch_offset(watch,offset,*app.region);
        if !ok return lua_record_error(runtime,state,"offset expression is unresolved");
        runtime.push_integer(state,value); return 1;
    }
    if op=="offsettext" {
        offset:=runtime.to_integer(state,3);
        if watch==null || offset<0 || offset>=watch.path.count return lua_record_error(runtime,state,"offset index out of bounds");
        value:=watch.path.expressions[offset];
        if value=="" value=tprint("%",formatInt(cast,no_check(u32)watch.path.offsets[offset],16));
        runtime.push_string(state,value.data,cast(u64)value.count); return 1;
    }
    if op=="currentaddress" {
        if watch==null { runtime.push_integer(state,0); return 1; }
        bytes:Value_Buffer; address:u64; ok:bool;
        if watch.path.process address,ok=process_read_watch(watch,*app.region,*bytes);
        else address,ok=published_read_watch(watch,*app.region,*bytes);
        runtime.push_integer(state,cast,no_check(s64)(ifx ok then address else 0)); return 1;
    }
    value:string;
    if op=="description" value=entry.label;
    else if op=="address" || op=="addressstring" value=entry.address;
    else if op=="vartype" value=entry.kind;
    else if op=="lastaaexecutionfailedreason" value=entry.last_error;
    else if op=="options" value=record_options(entry.options);
    else if op=="script" {
        if entry.script_index<1 return lua_record_error(runtime,state,"record has no script");
        value=app.scripts[entry.script_index-1].source;
    } else if op=="=script" {
        if entry.script_index<1 || record_active(app,index) return lua_record_error(runtime,state,"Script requires an inactive assembler record");
        text:=lua_record_string(runtime,state,3);free(app.scripts[entry.script_index-1].source);app.scripts[entry.script_index-1].source=copy_string(text);app.table_revision+=1;
        runtime.push_boolean(state,1);return 1;
    } else if op=="value" { readable:bool; value,readable=record_value(app,index); app.table_entries[index].readable=readable; }
    else if op=="=active" {
        issue:=record_set_active(app,index,runtime.to_boolean(state,3)!=0);

        runtime.push_boolean(state,cast(s32)(issue=="")); return 1;
    } else if op=="=value" {
        issue:=record_set_value(app,index,lua_record_string(runtime,state,3));
        if issue!="" return lua_record_error(runtime,state,issue);
        runtime.push_boolean(state,1); return 1;
    } else if op=="=description" {
        text:=lua_record_string(runtime,state,3);
        if text.count>4096 || !is_utf8(text) return lua_record_error(runtime,state,"description exceeds 4096 UTF-8 bytes");
        if text==entry.label { runtime.push_boolean(state,1); return 1; }
        free(app.table_entries[index].label); app.table_entries[index].label=copy_string(text);
        if watch!=null { free(watch.label); watch.label=copy_string(text); }
        app.table_revision+=1; runtime.push_boolean(state,1); return 1;
    } else if op=="=address" {
        issue:=record_set_address(app,index,lua_record_string(runtime,state,3));
        if issue!="" return lua_record_error(runtime,state,issue);
        runtime.push_boolean(state,1); return 1;
    } else if op=="=offsetcount" {
        count:=runtime.to_integer(state,3);
        if watch==null || count<0 || count>MAX_POINTER_OFFSETS return lua_record_error(runtime,state,"offset count must be 0..32 for an imported record");
        old:=watch.path.count;
        if count<old for count..old-1 { free(watch.path.expressions[it]); watch.path.expressions[it]=""; watch.path.offsets[it]=0; }
        if count>old for old..count-1 { watch.path.expressions[it]=""; watch.path.offsets[it]=0; }
        watch.path.count=count; record_offset_metadata(*app.table_entries[index],watch);
        runtime.push_boolean(state,1); return 1;
    } else if op=="=offset" || op=="=offsettext" {
        offset:=runtime.to_integer(state,3);
        if watch==null || offset<0 || offset>=watch.path.count return lua_record_error(runtime,state,"offset index out of bounds");
        if op=="=offset" {
            number:=runtime.to_integer(state,4);
            if number< -0x80000000 || number>0xffffffff return lua_record_error(runtime,state,"offset does not fit 32 bits");
            watch.path.offsets[offset]=cast,no_check(s32)number;
            free(watch.path.expressions[offset]); watch.path.expressions[offset]="";
        } else {
            text:=lua_record_string(runtime,state,4);
            if text.count==0 || text.count>512 return lua_record_error(runtime,state,"invalid offset expression");
            number,ok:=parse_offset(text);
            free(watch.path.expressions[offset]);
            if ok { watch.path.offsets[offset]=number; watch.path.expressions[offset]=""; }
            else watch.path.expressions[offset]=copy_string(text);
        }
        record_offset_metadata(*app.table_entries[index],watch); runtime.push_boolean(state,1); return 1;
    } else if op=="=aobsize" {
        size:=runtime.to_integer(state,3);
        if watch==null || watch.field.kind!=.BYTES || size<0 || size>MAX_VALUE_BYTES return lua_record_error(runtime,state,"byte-array size must be 0..512 for an imported byte-array record");
        previous:=watch.field.width; watch.field.width=cast(int)size;
        if watch.freeze!=.OFF && !watch_freeze(watch,*app.region,watch.freeze) { watch.field.width=previous; return lua_record_error(runtime,state,"cannot resize a frozen unreadable byte array"); }
        runtime.push_boolean(state,1); return 1;
    } else if op=="=collapsed" {
        desired:=runtime.to_boolean(state,3)!=0;
        if desired==entry.collapsed { runtime.push_boolean(state,1); return 1; }
        app.table_entries[index].collapsed=desired;
        app.table_revision+=1; runtime.push_boolean(state,1); return 1;
    } else if op=="=visible" {
        desired:=runtime.to_boolean(state,3)!=0;
        if desired==entry.visible { runtime.push_boolean(state,1); return 1; }
        app.table_entries[index].visible=desired;
        app.table_revision+=1; runtime.push_boolean(state,1); return 1;
    } else if op=="=showashex" {
        if watch==null return lua_record_error(runtime,state,"record has no imported value type");
        watch.field.hex=runtime.to_boolean(state,3)!=0; runtime.push_boolean(state,1); return 1;
    } else if op=="=options" {
        flags,ok:=record_parse_options(lua_record_string(runtime,state,3));
        if !ok return lua_record_error(runtime,state,"unsupported or malformed MemoryRecord options");
        if flags==entry.options { runtime.push_boolean(state,1); return 1; }
        app.table_entries[index].options=flags; app.table_revision+=1;
        runtime.push_boolean(state,1); return 1;
    } else return lua_record_error(runtime,state,tprint("unsupported MemoryRecord property: %",op));
    runtime.push_string(state,value.data,cast(u64)value.count); return 1;
}

lua_records_install :: (runtime:*Lua_Runtime)->string {
    runtime.push_closure(runtime.state,lua_make_record,0); runtime.set_field(runtime.state,-10002,"_mlMakeRecord\0".data);
    runtime.push_closure(runtime.state,lua_record_dispatch,0); runtime.set_field(runtime.state,-10002,"_mlRecord\0".data);
    source::#string LUA
_mlRecordCache={}
local function checked(self,op,arg)
  local value,why=_mlRecord(self,op,arg)
  if why then error(why,3) end
  return value
end
local function bound(self,op)
  return function(a,b) if a==self then a=b end; return checked(self,op,a) end
end
local function children(self)
  return setmetatable({}, {__index=function(_,i) return checked(self,'at',i) end})
end
local dropdowns=setmetatable({}, {__mode='k'})
local dropdown_lists=setmetatable({}, {__mode='k'})
local events=setmetatable({}, {__mode='k'})
local busy=setmetatable({}, {__mode='k'})
function _mlRecordActivation(index,active,before,current)
  local self=_mlMakeRecord(index);local e=events[self];local fn=e and e[active and 'onactivate' or 'ondeactivate']
  if not fn then return nil end
  assert(not busy[self],'recursive activation callback')
  busy[self]=true;local ok,result=pcall(fn,self,before,current);busy[self]=nil
  if not ok then error(result,0) end
  if before and result~=true then return 'blocked' end
end
local function dropdown(self)
  checked(self,'id') -- reject cached metadata from a replaced table
  local stamp=checked(self,'dropdownstamp')
  if dropdowns[self] and dropdowns[self].stamp==stamp then return dropdowns[self] end
  local d={values={},descriptions={},stamp=stamp}
  for line in checked(self,'dropdown'):gmatch('[^\r\n]+') do
    local at=line:find(':',1,true)
    d.values[#d.values+1]=at and line:sub(1,at-1) or line
    d.descriptions[#d.descriptions+1]=at and line:sub(at+1) or ''
  end
  dropdowns[self]=d; return d
end
_mlListMeta={__index=function(self,key)
  if type(key)=='number' then return checked(self,'at',key) end
  local k=string.lower(key)
  if k=='count' then return checked(self,'count') end
  if k=='memoryrecord' then return children(self) end
  if k=='getmemoryrecordbyid' then return bound(self,'byid') end
  if k=='getmemoryrecordbydescription' then return bound(self,'bydescription') end
  if k=='getmemoryrecord' then return bound(self,'at') end
  if k=='creatememoryrecord' then return function() return checked(self,'create') end end
  error('Unsupported AddressList property: '..key,2)
end}
_mlRecordMeta={__index=function(self,key)
  if type(key)=='number' then return checked(self,'at',key) end
  local k=string.lower(key)
  if k=='onactivate' or k=='ondeactivate' then checked(self,'id');local e=events[self];return e and e[k] end
  if k=='dropdownlist' then
    checked(self,'id')
    local owner=checked(self,'dropdownowner');if owner~=self then return owner.DropDownList end
    if not dropdown_lists[self] then
      local list=createStringList();list.Text=checked(self,'dropdown')
      _mlBindStringList(list,function() checked(self,'=dropdown',list.Text);dropdowns[self]=nil end)
      dropdown_lists[self]=list
    end
    return dropdown_lists[self]
  end
  if k=='appendtoentry' then return function(parent) checked(self,'=parent',checked(parent,'index')) end end
  if k=='getvalue' then return function() return checked(self,'value') end end
  if k=='setvalue' then return bound(self,'=value') end
  if k=='numericalvalue' then return tonumber(checked(self,'value')) end
  if k=='string' or k=='binary' then return setmetatable({}, {
    __index=function(_,field) return checked(self,k..field:lower()) end,
    __newindex=function(_,field,value) checked(self,'='..k..field:lower(),value) end
  }) end
  if k=='dropdowncount' then return #dropdown(self).values end
  if k=='dropdownvalue' or k=='dropdowndescription' then
    return setmetatable({}, {__index=function(_,i)
      assert(type(i)=='number' and i>=0 and i==math.floor(i),'invalid dropdown index')
      local d=dropdown(self); local list=k=='dropdownvalue' and d.values or d.descriptions
      assert(i<#list,'dropdown index out of bounds'); return list[i+1]
    end})
  end
  if k=='aob' then return setmetatable({}, {
    __index=function(_,field) if string.lower(field)=='size' then return checked(self,'aobsize') end; error('Unsupported Aob property: '..field,2) end,
    __newindex=function(_,field,value) if string.lower(field)=='size' then checked(self,'=aobsize',value); return end; error('Unsupported Aob property: '..field,2) end
  }) end
  if k=='child' then return children(self) end
  if k=='offset' or k=='offsettext' then return setmetatable({}, {
    __index=function(_,i) return checked(self,k,i) end,
    __newindex=function(_,i,value) local ok,why=_mlRecord(self,'='..k,i,value); if why then error(why,2) end end
  }) end
  if k=='setoffset' then return function(a,b,c) if a==self then a,b=b,c end; local ok,why=_mlRecord(self,'=offset',a,b); if why then error(why,2) end end end
  if k=='getoffset' then return bound(self,'offset') end
  if k=='getoffsetcount' then return function() return checked(self,'offsetcount') end end
  if k=='setoffsetcount' then return bound(self,'=offsetcount') end
  if k=='setaddress' then return function(a,b,c)
    if a==self then a,b=b,c end
    checked(self,'=address',a)
    if b~=nil then checked(self,'=offsetcount',#b); for i,v in ipairs(b) do local ok,why=_mlRecord(self,'=offset',i-1,v); if why then error(why,2) end end end
  end end
  if k=='getaddress' then return function()
    local address=checked(self,'address'); local count=checked(self,'offsetcount')
    if count==0 then return address end
    local offsets={}; for i=0,count-1 do offsets[#offsets+1]=checked(self,'offset',i) end
    return address,offsets
  end end
  if k=='getcurrentaddress' then return function() return checked(self,'currentaddress') end end
  if k=='getdescription' then return function() return checked(self,'description') end end
  if k=='setdescription' then return bound(self,'=description') end
  if k=='getchild' then return bound(self,'at') end
  if k=='getparent' then return function() return checked(self,'parent') end end
  return checked(self,k)
end,__newindex=function(self,key,value)
  local k=string.lower(key)
  if k=='onactivate' or k=='ondeactivate' then
    checked(self,'id');assert(value==nil or type(value)=='function','event must be a function')
    events[self]=events[self] or {};events[self][k]=value;return
  end
  if k=='parent' then checked(self,'=parent',value and checked(value,'index') or -1);return end
  -- CE exposes activation failure through Active / LastAAExecutionFailed.
  if k=='active' then checked(self,'=active',value); return end
  checked(self,'='..k,value)
end}
function getAddressList() return _mlMakeRecord(-1) end
function synchronize(fn,...)
  assert(_mlOnMainThread(),'foreign-thread Lua is not supported by this runtime')
  assert(type(fn)=='function','synchronize expects a function')
  return fn(...)
end
function memoryrecord_unfreeze(record) record.Active=false end
vtByte=0; vtWord=1; vtDword=2; vtQword=3; vtSingle=4; vtDouble=5;
vtString=6; vtUnicodeString=7; vtByteArray=8; vtBinary=9; vtAll=10;
vtAutoAssembler=11; vtPointer=12; vtCustom=13; vtGrouped=14;
LUA;
    status:=runtime.load_buffer(runtime.state,source.data,source.count,"MemoryRecord API\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,0,0);
    if status!=0 return "could not initialize MemoryRecord Lua bridge";
    return "";
}
