Lua_New_State :: #type () -> *void #c_call;
Lua_Open_Libs :: #type (state: *void) #c_call;
Lua_Close :: #type (state: *void) #c_call;
Lua_Load_Buffer :: #type (state: *void, source: *u8, length: u64, name: *u8) -> s32 #c_call;
Lua_PCall :: #type (state: *void, nargs: s32, results: s32, handler: s32) -> s32 #c_call;
Lua_To_String :: #type (state: *void, index: s32, length: *u64) -> *u8 #c_call;
Lua_Set_Top :: #type (state: *void, index: s32) #c_call;
Lua_Get_Top :: #type (state: *void) -> s32 #c_call;
Lua_Type :: #type (state: *void, index: s32) -> s32 #c_call;
Lua_To_Integer :: #type (state: *void, index: s32) -> s64 #c_call;
Lua_Push_Integer :: #type (state: *void, value: s64) #c_call;
Lua_Push_Boolean :: #type (state: *void, value: s32) #c_call;
Lua_Push_Nil :: #type (state: *void) #c_call;
Lua_Push_String :: #type (state: *void, text: *u8, length: u64) -> *u8 #c_call;
Lua_Callback :: #type (state: *void) -> s32 #c_call;
Lua_Push_Closure :: #type (state: *void, callback: Lua_Callback, count: s32) #c_call;
Lua_Set_Field :: #type (state: *void, index: s32, name: *u8) #c_call;
Lua_Get_Field :: #type (state:*void,index:s32,name:*u8) #c_call;
Lua_Number :: #type (state:*void,index:s32)->float64 #c_call;
Lua_Push_Number :: #type (state:*void,value:float64) #c_call;
Lua_Boolean :: #type (state:*void,index:s32)->s32 #c_call;
Lua_Create_Table :: #type (state:*void,array:s32,fields:s32) #c_call;
Lua_Raw_Set :: #type (state:*void,index:s32,key:s32) #c_call;
Lua_Raw_Get :: #type (state:*void,index:s32,key:s32) #c_call;
Lua_Length :: #type (state:*void,index:s32)->u64 #c_call;
Lua_Check_Stack :: #type (state:*void,count:s32)->s32 #c_call;
Lua_Push_Value :: #type (state:*void,index:s32) #c_call;
Lua_New_Userdata :: #type (state:*void,size:u64)->*void #c_call;
Lua_To_Userdata :: #type (state:*void,index:s32)->*void #c_call;
Lua_Set_Metatable :: #type (state:*void,index:s32)->s32 #c_call;

Lua_Runtime :: struct {
    lcl:Lcl_State;
    modern:bool; jit:bool;
    binding53:Lua53_Binding;
    owner:*Inspector;
    main_thread:u32;
    timer_serial:u64;
    has_timers:bool;
    new_userdata:Lua_New_Userdata;
    to_userdata:Lua_To_Userdata;
    set_metatable:Lua_Set_Metatable;
    library: W.HANDLE;
    state: *void;
    new_state: Lua_New_State;
    open_libs: Lua_Open_Libs;
    close: Lua_Close;
    load_buffer: Lua_Load_Buffer;
    pcall: Lua_PCall;
    to_string: Lua_To_String;
    set_top: Lua_Set_Top;
    get_top: Lua_Get_Top;
    type: Lua_Type;
    to_integer: Lua_To_Integer;
    push_integer: Lua_Push_Integer;
    push_boolean: Lua_Push_Boolean;
    push_nil: Lua_Push_Nil;
    push_string: Lua_Push_String;
    push_closure: Lua_Push_Closure;
    set_field: Lua_Set_Field;
    get_field:Lua_Get_Field;
    to_number:Lua_Number;
    push_number:Lua_Push_Number;
    to_boolean:Lua_Boolean;
    create_table:Lua_Create_Table;
    raw_set:Lua_Raw_Set;
    raw_get:Lua_Raw_Get;
    length:Lua_Length;
    check_stack:Lua_Check_Stack;
    push_value:Lua_Push_Value;
    aa_next_id:u64=0x80000000;
}

lua_open :: (runtime: *Lua_Runtime, path: string) -> string {
    if path.count < 3 || path[1] != #char ":" || (path[2] != #char "\\" && path[2] != #char "/") || !is_utf8(path) {
        return "provide an absolute path to a trusted Lua 5.1/5.3 DLL";
    }
    library := LoadLibraryExW(native_wide(path), null, 0x00000100 | 0x00000800);
    if library == null return tprint("could not load Lua DLL (Windows error %)", W.GetLastError());
    runtime.library = library;
    runtime.jit=lua_symbol(library,"luaJIT_setmode\0")!=null;
    runtime.new_state = cast(Lua_New_State) lua_symbol(library, "luaL_newstate\0");
    runtime.open_libs = cast(Lua_Open_Libs) lua_symbol(library, "luaL_openlibs\0");
    runtime.close = cast(Lua_Close) lua_symbol(library, "lua_close\0");
    runtime.load_buffer = cast(Lua_Load_Buffer) lua_symbol(library, "luaL_loadbuffer\0");
    runtime.pcall = cast(Lua_PCall) lua_symbol(library, "lua_pcall\0");
    runtime.to_string = cast(Lua_To_String) lua_symbol(library, "lua_tolstring\0");
    runtime.set_top = cast(Lua_Set_Top) lua_symbol(library, "lua_settop\0");
    runtime.get_top = cast(Lua_Get_Top) lua_symbol(library, "lua_gettop\0");
    runtime.type = cast(Lua_Type) lua_symbol(library, "lua_type\0");
    runtime.to_integer = cast(Lua_To_Integer) lua_symbol(library, "lua_tointeger\0");
    runtime.push_integer = cast(Lua_Push_Integer) lua_symbol(library, "lua_pushinteger\0");
    runtime.push_boolean = cast(Lua_Push_Boolean) lua_symbol(library, "lua_pushboolean\0");
    runtime.push_nil = cast(Lua_Push_Nil) lua_symbol(library, "lua_pushnil\0");
    runtime.push_string = cast(Lua_Push_String) lua_symbol(library, "lua_pushlstring\0");
    runtime.push_closure = cast(Lua_Push_Closure) lua_symbol(library, "lua_pushcclosure\0");
    runtime.set_field = cast(Lua_Set_Field) lua_symbol(library, "lua_setfield\0");
    runtime.get_field=cast(Lua_Get_Field)lua_symbol(library,"lua_getfield\0");
    runtime.to_number=cast(Lua_Number)lua_symbol(library,"lua_tonumber\0");
    runtime.push_number=cast(Lua_Push_Number)lua_symbol(library,"lua_pushnumber\0");
    runtime.to_boolean=cast(Lua_Boolean)lua_symbol(library,"lua_toboolean\0");
    runtime.create_table=cast(Lua_Create_Table)lua_symbol(library,"lua_createtable\0");
    runtime.raw_set=cast(Lua_Raw_Set)lua_symbol(library,"lua_rawseti\0");
    runtime.raw_get=cast(Lua_Raw_Get)lua_symbol(library,"lua_rawgeti\0");
    runtime.length=cast(Lua_Length)lua_symbol(library,"lua_objlen\0");
    runtime.check_stack=cast(Lua_Check_Stack)lua_symbol(library,"lua_checkstack\0");
    runtime.push_value=cast(Lua_Push_Value)lua_symbol(library,"lua_pushvalue\0");
    runtime.new_userdata=cast(Lua_New_Userdata)lua_symbol(library,"lua_newuserdata\0");
    runtime.to_userdata=cast(Lua_To_Userdata)lua_symbol(library,"lua_touserdata\0");
    runtime.set_metatable=cast(Lua_Set_Metatable)lua_symbol(library,"lua_setmetatable\0");
    if runtime.load_buffer==null && !lua53_configure(runtime) { lua_close_runtime(runtime); return "DLL has neither the Lua 5.1 nor supported Lua 5.3 ABI"; }
    if runtime.new_state == null || runtime.open_libs == null || runtime.close == null ||
       runtime.load_buffer == null || runtime.pcall == null || runtime.to_string == null ||
       runtime.set_top == null || runtime.get_top == null || runtime.type == null ||
       runtime.to_integer == null || runtime.push_integer == null || runtime.push_boolean == null ||
       runtime.push_nil == null || runtime.push_string == null || runtime.push_closure == null ||
       runtime.set_field == null || runtime.get_field==null || runtime.to_number==null || runtime.push_number==null ||
       runtime.to_boolean==null || runtime.create_table==null || runtime.raw_set==null || runtime.raw_get==null || runtime.length==null || runtime.check_stack==null || runtime.push_value==null || runtime.new_userdata==null || runtime.to_userdata==null || runtime.set_metatable==null {
        lua_close_runtime(runtime);
        return "DLL does not expose the required Lua API";
    }
    runtime.state = runtime.new_state();
    if runtime.state == null {
        lua_close_runtime(runtime);
        return "could not create the Lua state";
    }
    if runtime.modern lua53_register(runtime);
    runtime.main_thread=Lua_ThreadID();
    runtime.open_libs(runtime.state);
    names:=string.["readByte","readSmallInteger","readInteger","readQword","readFloat","readDouble","readPointer",
        "writeByte","writeSmallInteger","writeInteger","writeQword","writeFloat","writeDouble",
        "readString","writeString","readBytes","writeBytes","_memlabGetAddress","autoAssemble","sleep","getOpenedProcessID","getTickCount","_mlOnMainThread","_mlClock"];
    for names {
        runtime.push_integer(runtime.state,it_index+1);
        runtime.push_closure(runtime.state,lua_ce_dispatch,1);
        runtime.set_field(runtime.state,-10002,tprint("%\0",it).data);
    }
    bootstrap::"unpack=unpack or table.unpack; function getAddress(a) local v,e=_memlabGetAddress(a); if v==nil then error(e,2) end; return v end; function getAddressSafe(a) return (_memlabGetAddress(a)) end";
    status:=runtime.load_buffer(runtime.state,bootstrap.data,bootstrap.count,"MemLab CE API\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,0,0);
    if status!=0 { lua_close_runtime(runtime); return "could not initialize CE API wrappers"; }
    issue:=lua_records_install(runtime);
    if issue=="" issue=lua_timers_install(runtime);
    if issue=="" issue=lua_native_install(runtime);
    if issue=="" issue=lua_codec_install(runtime);
    if issue=="" issue=lua_ui_install(runtime);
    if issue=="" issue=lua_utilities_install(runtime);
    if issue=="" issue=lua_stringlist_install(runtime);
    if issue=="" issue=lua_scan_install(runtime);
    if issue=="" issue=lua_tablefiles_install(runtime);
    if issue=="" issue=lua_lcl_install(runtime);
    if issue=="" issue=lua_hotkeys_install(runtime);
    if issue!="" { lua_close_runtime(runtime); return issue; }
    return "";
}

lua_close_runtime :: (runtime: *Lua_Runtime) {
    lua_lcl_close(runtime);
    if runtime.state != null {
        state:=runtime.state; runtime.close(state);
        if runtime.modern lua53_unregister(state);
    }
    if runtime.library != null FreeLibrary(runtime.library);
    runtime.* = .{};
}

lua_execute :: (runtime: *Lua_Runtime, region: *Region, source: string, engine:*AA_Engine=null) -> string {
    if runtime.state == null return "configure a trusted Lua 5.1/5.3 DLL first with lua-runtime";
    active_lua = runtime;
    active_region = region;
    active_engine=engine;
    active_context = context;
    defer {
        active_lua = null;
        active_region = null;
        active_engine=null;
        runtime.set_top(runtime.state, 0);
    }
    status := runtime.load_buffer(runtime.state, source.data, cast(u64) source.count, "CT Lua\0".data);
    if status == 0 status = runtime.pcall(runtime.state, 0, 0, 0);
    if status == 0 return "";
    size: u64;
    error := runtime.to_string(runtime.state, -1, *size);
    if error == null return "Lua failed with a non-string error";
    return tprint("Lua error: %", literal_text(.{data = error, count = cast(int) size}));
}

#scope_file
W :: #import "Windows";
kernel32 :: #system_library "kernel32";
active_lua: *Lua_Runtime;
active_region: *Region;
active_engine:*AA_Engine;
active_context: #Context;

lua_symbol :: (library: W.HANDLE, name: string) -> *void {
    return GetProcAddress(library, name.data);
}

lua_failure :: (state: *void, message: string) -> s32 {
    active_lua.push_nil(state);
    active_lua.push_string(state, message.data, cast(u64) message.count);
    return 2;
}

lua_ce_address :: (state:*void,index:s32)->u64,bool {
    if active_lua.type(state,index)==3 return cast,no_check(u64)active_lua.to_integer(state,index),true;
    if active_lua.type(state,index)!=4 || active_engine==null return 0,false;
    size:u64; data:=active_lua.to_string(state,index,*size);
    if data==null || size>4096 return 0,false;
    scope:AA_Session;
    return aa_address(active_engine,*scope,active_region,string.{count=cast(int)size,data=data});
}

lua_ce_dispatch :: (state:*void)->s32 #c_call {
    if active_lua==null || active_region==null return 0;
    push_context,defer_pop;
    context=active_context;
    mode:=active_lua.to_integer(state,-10003);
    if mode==20 {
        milliseconds:=active_lua.to_integer(state,1);
        if milliseconds<0 || milliseconds>60000 return lua_failure(state,"sleep requires 0..60000 milliseconds");
        W.Sleep(cast(s32)milliseconds); return 0;
    }
    if mode==21 { active_lua.push_integer(state,active_region.process_pid); return 1; }
    if mode==22 { active_lua.push_integer(state,Lua_TickCount()); return 1; }
    if mode==23 { active_lua.push_boolean(state,cast(s32)(active_lua.main_thread==Lua_ThreadID())); return 1; }
    if mode==24 { active_lua.push_number(state,cast(float64)Lua_Clock()); return 1; }
    if mode==19 {
        if active_engine==null || active_lua.type(state,1)!=4 return lua_failure(state,"autoAssemble expects script text");
        if active_lua.to_boolean(state,2)!=0 { active_lua.push_boolean(state,0); active_lua.push_string(state,"targetself is not implemented".data,29); return 2; }
        size:u64; data:=active_lua.to_string(state,1,*size);
        if size>MAX_TABLE_BYTES return lua_failure(state,"AA source exceeds limit");
        source:=string.{count=cast(int)size,data=data};
        id:=active_lua.aa_next_id; issue:string;
        if active_lua.type(state,3)==5 {
            active_lua.get_field(state,3,"__memlab_aa\0".data);
            id=cast,no_check(u64)active_lua.to_integer(state,-1); active_lua.set_top(state,-2);
            issue=aa_disable(active_engine,active_region,id,source);
        } else {
            active_lua.aa_next_id+=1;
            issue=aa_enable(active_engine,active_region,id,source);
        }
        active_lua.push_boolean(state,cast(s32)(ifx issue=="" then 1 else 0));
        if issue!="" { active_lua.push_string(state,issue.data,cast(u64)issue.count); return 2; }
        active_lua.create_table(state,0,1); active_lua.push_integer(state,cast(s64)id);
        active_lua.set_field(state,-2,"__memlab_aa\0".data);
        return 2;
    }
    address,ok:=lua_ce_address(state,1);
    if !ok return lua_failure(state,"unresolved CE address");
    if mode==18 { active_lua.push_integer(state,cast(s64)address); return 1; }
    bytes:Value_Buffer;
    if mode>=1 && mode<=13 {
        write:=mode>=8;
        index:=ifx write then mode-8 else mode-1;
        widths:=int.[1,2,4,8,4,8,active_region.pointer_width];
        width:=widths[index];
        field:=Value_Type.{kind=ifx index==4 then .FLOAT32 else ifx index==5 then .FLOAT64 else .UNSIGNED,width=width};
        if write {
            if active_lua.type(state,2)!=3 return lua_failure(state,"write expects a numeric value");
            if index==4 {
                value:=cast(float32)active_lua.to_number(state,2);
                write_le(bytes.bytes.data,4,(cast(*u32)*value).*);
            } else if index==5 {
                value:=active_lua.to_number(state,2);
                write_le(bytes.bytes.data,8,(cast(*u64)*value).*);
            } else {
                value:=active_lua.to_integer(state,2);
                if width<8 && (value<-(cast(s64)1<<(width*8-1)) || value>cast(s64)((cast(u64)1<<(width*8))-1)) return lua_failure(state,"integer exceeds storage width");
                write_le(bytes.bytes.data,width,cast,no_check(u64)value);
            }
            if !region_write_bytes(active_region,address,bytes.bytes.data,width) return lua_failure(state,"cannot write process memory");
            active_lua.push_boolean(state,1); return 1;
        }
        if !region_read_bytes(active_region,address,bytes.bytes.data,width) return lua_failure(state,"cannot read process memory");
        if index==4 || index==5 active_lua.push_number(state,float_value(field,bytes.bytes.data));
        else {
            value:=read_le(bytes.bytes.data,width);
            if index<=2 && active_lua.to_boolean(state,2)!=0 {
                shift:=(8-width)*8;
                active_lua.push_integer(state,(cast,no_check(s64)(value<<shift))>>shift);
            }
            else active_lua.push_integer(state,cast,no_check(s64)value);
        }
        return 1;
    }
    if mode==16 || mode==17 {
        count:int;
        table_input:=mode==17 && active_lua.type(state,2)==5;
        if mode==16 count=cast(int)active_lua.to_integer(state,2);
        else if table_input count=cast(int)active_lua.length(state,2);
        else count=active_lua.get_top(state)-1;
        if count<=0 || count>1024*1024 return lua_failure(state,"byte count must be 1..1048576");
        transfer:=NewArray(count,u8); defer free(transfer.data);
        if mode==17 {
            for 0..count-1 {
                index:=cast(s32)(it+2);
                if table_input { active_lua.raw_get(state,2,cast(s32)(it+1)); index= -1; }
                value:=active_lua.to_integer(state,index); valid:=active_lua.type(state,index)==3 && value>=0 && value<=255 && active_lua.to_number(state,index)==cast(float64)value;
                if table_input active_lua.set_top(state,-2);
                if !valid return lua_failure(state,"invalid byte value");
                transfer[it]=cast(u8)value;
            }
            if !region_write_bytes(active_region,address,transfer.data,count) return lua_failure(state,"cannot write bytes");
            active_lua.push_boolean(state,1); return 1;
        }
        if !region_read_bytes(active_region,address,transfer.data,count) return lua_failure(state,"cannot read bytes");
        as_table:=active_lua.to_boolean(state,3)!=0;
        if !as_table && active_lua.check_stack(state,cast(s32)(count+1))==0 return lua_failure(state,"cannot grow Lua result stack");
        if as_table active_lua.create_table(state,cast(s32)count,0);
        for 0..count-1 {
            active_lua.push_integer(state,transfer[it]);
            if as_table active_lua.raw_set(state,-2,cast(s32)(it+1));
        }
        return ifx as_table then 1 else cast(s32)count;
    }
    if mode==14 || mode==15 {
        wide:=active_lua.to_boolean(state,3)!=0;
        unit:=ifx wide then 2 else 1;
        if mode==15 {
            if active_lua.type(state,2)!=4 return lua_failure(state,"writeString expects a string");
            size:u64; data:=active_lua.to_string(state,2,*size);
            count:=0;
            if wide {
                if size>MAX_VALUE_BYTES*4 return lua_failure(state,"UTF-8 input exceeds string limit");
                if size!=0 {
                    units:=W.MultiByteToWideChar(65001,8,data,cast(s32)size,cast(*u16)bytes.bytes.data,MAX_VALUE_BYTES/2);
                    if units<=0 return lua_failure(state,"invalid UTF-8 or UTF-16 output exceeds 512 bytes");
                    count=cast(int)units*2;
                }
            } else {
                if size>MAX_VALUE_BYTES return lua_failure(state,"string exceeds 512-byte limit");
                count=cast(int)size;
                if count>0 memcpy(bytes.bytes.data,data,count);
            }
            // CE writeString writes the exact payload, without a terminator.
            if count>0 && !region_write_bytes(active_region,address,bytes.bytes.data,count) return lua_failure(state,"cannot write string");
            active_lua.push_boolean(state,1); return 1;
        }
        limit:=ifx active_lua.type(state,2)==3 then active_lua.to_integer(state,2) else 50;
        if limit<1 || limit>MAX_VALUE_BYTES/unit return lua_failure(state,"invalid string length");
        count:=0;
        while count<limit*unit {
            if address>0xffffffffffffffff-cast(u64)count || !region_read_bytes(active_region,address+cast(u64)count,bytes.bytes.data+count,unit) return lua_failure(state,"cannot read string");
            if read_le(bytes.bytes.data+count,unit)==0 break;
            count+=unit;
        }
        value:=string.{count=count,data=bytes.bytes.data};
        if wide {
            valid:bool; value,valid=wide_to_utf8(cast(*u16)bytes.bytes.data,count/2);
            if !valid return lua_failure(state,"invalid UTF-16 string");
        }
        active_lua.push_string(state,value.data,cast(u64)value.count); return 1;
    }
    return lua_failure(state,"unknown CE API operation");
}

Lua_Clock :: ()->u64 #foreign kernel32 "GetTickCount64";
Lua_ThreadID :: ()->u32 #foreign kernel32 "GetCurrentThreadId";
Lua_TickCount :: ()->u32 #foreign kernel32 "GetTickCount";
LoadLibraryExW :: (path: *u16, file: W.HANDLE, flags: u32) -> W.HANDLE #foreign kernel32;
FreeLibrary :: (library: W.HANDLE) -> s32 #foreign kernel32;
GetProcAddress :: (library: W.HANDLE, name: *u8) -> *void #foreign kernel32;

#scope_module
lua_current_runtime :: ()->*Lua_Runtime #no_context { return active_lua; }
lua_current_context :: ()->#Context #no_context { return active_context; }
aa_expand_lua :: (engine:*AA_Engine,region:*Region,source:string,enable:bool,syntax_only:bool=false,section_count:*int=null)->string,string {
    result:String_Builder;
    defer reset(*result);
    position:=0; selected:=true; comment_depth:=0;
    while position<source.count {
        end:=position; while end<source.count && source[end]!=10 end+=1;
        line:=slice(source,position,end-position); position=end+1;
        // LuaCall is Lua, not AA: do not strip Lua table braces or quoted
        // comment markers using the assembler's comment lexer.
        raw:=trim_space(line); inline_lua:=aa_lower(raw);
        if comment_depth==0 && raw.count>7 && slice(inline_lua,0,7)=="luacall" && (raw[7]==40 || raw[7]==32 || raw[7]==9) {
            if !selected continue;
            open:=7; while open<raw.count && (raw[open]==32 || raw[open]==9) open+=1;
            if open>=raw.count || raw[open]!=40 || raw[raw.count-1]!=41 return "","LuaCall requires a complete parenthesized inline Lua chunk";
            body:=slice(raw,open+1,raw.count-open-2);
            if section_count!=null section_count.*+=1;
            if engine.lua==null || engine.lua.state==null return "","configure a trusted Lua runtime before using LuaCall";
            if syntax_only {
                issue:=lua_check_chunk(engine.lua,body); if issue!="" return "",issue;
            } else {
                if engine.lua_depth>=8 return "","nested Lua/AA expansion exceeds eight levels";
                engine.lua_depth+=1;
                _,issue:=lua_assembly_block(engine.lua,region,engine,body,discard_result=true);
                engine.lua_depth-=1;
                if issue!="" return "",issue;
            }
            continue;
        }
        tag:=aa_lower(aa_strip_comments(line,*comment_depth));
        if tag=="[enable]" selected=enable;
        if tag=="[disable]" selected=!enable;
        if tag!="{$lua}" { append(*result,line); append(*result,"\n"); continue; }
        body:String_Builder;
        defer reset(*body);
        lex:Lua_Lex_State;
        while position<source.count {
            start:=position;
            end=position; while end<source.count && source[end]!=10 end+=1;
            line=slice(source,position,end-position); position=end+1;
            marker:=aa_lower(trim_space(line));
            if lex.quote==0 && lex.long_equals<0 {
                if marker=="{$asm}" break;
                if marker=="[enable]" || marker=="[disable]" || marker=="{$lua}" { position=start; break; }
            }
            append(*body,line); append(*body,"\n");
            lua_lex_feed(*lex,line);
        }
        if !selected continue;
        if section_count!=null section_count.*+=1;
        if engine.lua==null || engine.lua.state==null return "","configure a trusted Lua runtime before using {$lua}";
        if engine.lua_depth>=8 return "","nested Lua/AA expansion exceeds eight levels";
        if syntax_only {
            issue:=lua_check_chunk(engine.lua,builder_to_string(*body,,temp));
            if issue!="" return "",issue;
            continue;
        }
        engine.lua_depth+=1;
        expanded,issue:=lua_assembly_block(engine.lua,region,engine,builder_to_string(*body,,temp));
        engine.lua_depth-=1;
        if issue!="" return "",issue;
        append(*result,expanded); append(*result,"\n");
    }
    expanded:=builder_to_string(*result,,temp);
    if expanded.count>MAX_TABLE_BYTES return "","expanded AA source exceeds 16 MiB";
    return expanded,"";
}

lua_assembly_block :: (runtime:*Lua_Runtime,region:*Region,engine:*AA_Engine,source:string,discard_result:=false)->string,string {
    previous_runtime:=active_lua; previous_region:=active_region; previous_engine:=active_engine; previous_context:=active_context;
    top:=runtime.get_top(runtime.state);
    active_lua=runtime; active_region=region; active_engine=engine; active_context=context;
    runtime.get_field(runtime.state,-10002,"syntaxcheck\0".data);
    runtime.push_boolean(runtime.state,0); runtime.set_field(runtime.state,-10002,"syntaxcheck\0".data);
    defer {
        runtime.push_value(runtime.state,top+1); runtime.set_field(runtime.state,-10002,"syntaxcheck\0".data);
        runtime.set_top(runtime.state,top);
        active_lua=previous_runtime; active_region=previous_region; active_engine=previous_engine; active_context=previous_context;
    }
    status:=runtime.load_buffer(runtime.state,source.data,cast(u64)source.count,"Auto Assembler Lua\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,1,0);
    if status!=0 {
        size:u64; error:=runtime.to_string(runtime.state,-1,*size);
        return "",ifx error==null then "embedded Lua raised a non-string error" else tprint("AA Lua error: %",literal_text(.{count=cast(int)size,data=error}));
    }
    if discard_result || runtime.type(runtime.state,-1)==0 return "","";
    if runtime.type(runtime.state,-1)!=4 return "","embedded Lua must return assembly text or nil";
    size:u64; data:=runtime.to_string(runtime.state,-1,*size);
    if size>MAX_TABLE_BYTES return "","embedded Lua result exceeds 16 MiB";
    result:=talloc_string(cast(int)size);
    if size>0 memcpy(result.data,data,cast(int)size);
    return result,"";
}
