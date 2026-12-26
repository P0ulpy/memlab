// CE utility APIs. Process discovery uses public Toolhelp APIs; no target code runs.
Utility_Process :: struct {
    size:u32; usage:u32; pid:u32; heap:u64; module:u32; threads:u32;
    parent:u32; priority:s32; flags:u32; name:[260]u16;
}
#assert size_of(Utility_Process)==568;
utility_process_id :: (name:string)->u32 {
    snapshot:=Utility_CreateToolhelp32Snapshot(2,0);
    if snapshot==cast(W.HANDLE)0xffffffffffffffff return 0;
    defer W.CloseHandle(snapshot);
    entry:Utility_Process; entry.size=size_of(Utility_Process);
    found:=Utility_ProcessFirst(snapshot,*entry); wide:=native_wide(name);
    while found!=0 {
        if Utility_CompareStringOrdinal(wide,-1,entry.name.data,-1,1)==2 return entry.pid;
        found=Utility_ProcessNext(snapshot,*entry);
    }
    return 0;
}
utility_wide_text :: (wide:*u16,capacity:int)->string {
    count:=0; while count<capacity && wide[count]!=0 count+=1;
    text,ok:=wide_to_utf8(wide,count); if !ok return ""; return text;
}
lua_utilities_dispatch :: (state:*void)->s32 #c_call {
    runtime:=lua_current_runtime(); if runtime==null || runtime.owner==null return 0;
    push_context,defer_pop; context=lua_current_context();
    app:=runtime.owner; op:=lua_record_string(runtime,state,1);
    if op=="stringlist" || op=="hotkey" {
        data:=cast(*Lua_Component)runtime.new_userdata(state,size_of(Lua_Component)); data.*=.{kind=3};
        runtime.get_field(state,-10002,ifx op=="hotkey" then "_mlHotkeyMeta\0".data else "_mlStringListMeta\0".data);
        if runtime.type(state,-1)!=5 return lua_record_error(runtime,state,"StringList metatable is missing");
        runtime.set_metatable(state,-2); return 1;
    }
    if op=="pid" {
        pid:=utility_process_id(lua_record_string(runtime,state,2));
        if pid==0 runtime.push_nil(state); else runtime.push_integer(state,pid); return 1;
    }
    if op=="open" {
        pid:u64;
        if runtime.type(state,2)==4 pid=utility_process_id(lua_record_string(runtime,state,2));
        else if runtime.type(state,2)==3 pid=cast,no_check(u64)runtime.to_integer(state,2);
        if pid==0 || pid>0xffffffff { runtime.push_nil(state); return 1; }
        if process_online(*app.region) && app.region.process_pid==pid { runtime.push_boolean(state,1); return 1; }
        // Never silently orphan allocations, patches or running calls on a target change.
        if native_resources_pending(*app.assembler) return lua_record_error(runtime,state,"release active scripts and allocations before changing process");
        connected:Region;
        if !process_open(*connected,cast(u32)pid) { runtime.push_nil(state); return 1; }
        detach(app); app.region=connected; app.region.symbols=*app.assembler;
        bind_imported_watches(app,true); runtime.push_boolean(state,1); return 1;
    }
    if op=="target64" { runtime.push_boolean(state,cast(s32)(app.region.pointer_width==8)); return 1; }
    if op=="bits" {
        name:=lua_record_string(runtime,state,2);
        if runtime.type(state,3)!=3 return lua_record_error(runtime,state,"bit operations require integer operands");
        left:=cast,no_check(u64)runtime.to_integer(state,3); right:=cast,no_check(u64)runtime.to_integer(state,4);
        if name!="not" && runtime.type(state,4)!=3 return lua_record_error(runtime,state,"bit operations require two integer operands");
        result:u64;
        if name=="and" result=left&right;
        else if name=="or" result=left|right;
        else if name=="xor" result=left^right;
        else if name=="not" result=~left;
        else if name=="shl" || name=="shr" {
            if right>63 return lua_record_error(runtime,state,"bit shift count must be 0..63");
            result=ifx name=="shl" then left<<right else left>>right;
        } else return lua_record_error(runtime,state,"invalid bit operation");
        runtime.push_integer(state,cast,no_check(s64)result); return 1;
    }
    if op=="modules" {
        pid:=cast(u64)app.region.process_pid;
        if runtime.type(state,2)==3 pid=cast,no_check(u64)runtime.to_integer(state,2);
        if pid==0 || pid>0xffffffff return lua_record_error(runtime,state,"invalid process ID");
        snapshot:=process_snapshot_modules(cast(u32)pid);
        if snapshot==cast(W.HANDLE)0xffffffffffffffff return lua_record_error(runtime,state,"could not enumerate target modules");
        defer W.CloseHandle(snapshot);
        handle:=Utility_OpenProcess(0x10,0,cast(u32)pid); defer if handle!=null W.CloseHandle(handle);
        runtime.create_table(state,0,0); list:=runtime.get_top(state); index:s32=1;
        entry:Process_Module; entry.size=size_of(Process_Module); found:=Utility_Module32FirstW(snapshot,*entry);
        while found!=0 {
            runtime.create_table(state,0,5); at:=runtime.get_top(state);
            name:=utility_wide_text(entry.name.data,entry.name.count); path:=utility_wide_text(entry.path.data,entry.path.count);
            runtime.push_string(state,name.data,cast(u64)name.count); runtime.set_field(state,at,"Name\0".data);
            runtime.push_string(state,path.data,cast(u64)path.count); runtime.set_field(state,at,"PathToFile\0".data);
            runtime.push_integer(state,cast(s64)entry.base); runtime.set_field(state,at,"Address\0".data);
            runtime.push_integer(state,entry.base_size); runtime.set_field(state,at,"Size\0".data);
            // Read only the optional-header magic, rather than assuming a process-wide module bitness.
            is64:bool;
            if handle!=null {
                header:[64]u8; actual:u64;
                if Utility_ReadProcessMemory(handle,entry.base,header.data,64,*actual)!=0 && actual==64 && read_le(header.data,2)==0x5a4d {
                    offset:=read_le(header.data+0x3c,4); magic:[26]u8;
                    if offset<=entry.base_size && entry.base_size-offset>=26 && Utility_ReadProcessMemory(handle,entry.base+offset,magic.data,26,*actual)!=0 && actual==26 && read_le(magic.data,4)==0x4550 is64=read_le(magic.data+24,2)==0x20b;
                }
            }
            runtime.push_boolean(state,cast(s32)is64); runtime.set_field(state,at,"Is64Bit\0".data);
            runtime.raw_set(state,list,index); index+=1; found=Utility_Module32NextW(snapshot,*entry);
        }
        return 1;
    }
    if op=="version" {
        path:=native_wide(lua_record_string(runtime,state,2)); unused:u32;
        size:=Utility_VersionSize(path,*unused);
        if size==0 || size>16*1024*1024 { runtime.push_nil(state); return 1; }
        data:=NewArray(size,u8); defer free(data.data);
        info:*u32; length:u32;
        if Utility_VersionRead(path,0,size,data.data)==0 || Utility_VersionQuery(data.data,native_wide("\\"),*info,*length)==0 || length<52 || info[0]!=0xfeef04bd { runtime.push_nil(state); return 1; }
        version:u64=info[2]; version<<=32; version|=info[3]; runtime.push_integer(state,cast,no_check(s64)version);
        runtime.create_table(state,0,4); at:=runtime.get_top(state);
        keys:=string.["major","minor","release","build"];
        for keys { runtime.push_integer(state,cast(s64)((version>>((3-it_index)*16))&0xffff)); runtime.set_field(state,at,tprint("%\0",it).data); }
        return 2;
    }
    if op=="copy" {
        source,ok:=lua_native_address(runtime,state,2); size:=runtime.to_integer(state,3);
        if !ok || size<=0 || size>16*1024*1024 return lua_record_error(runtime,state,"invalid source or copy size (1..16 MiB)");
        method:=runtime.to_integer(state,5);
        if method!=0 return lua_record_error(runtime,state,"copyMemory currently supports target-to-target copies only");
        // Snapshot the whole source before writing: overlapping copies are well-defined.
        bytes:=NewArray(size,u8); defer free(bytes.data);
        if !region_read_bytes(*app.region,source,bytes.data,size) return lua_record_error(runtime,state,"could not read copy source");
        allocated:bool; destination:u64;
        if runtime.type(state,4)==0 || runtime.type(state,4)== -1 {
            issue:string; destination,issue=native_allocate(*app.assembler,*app.region,cast(u64)size);
            if issue!="" return lua_record_error(runtime,state,issue); allocated=true;
        } else {
            valid:bool; destination,valid=lua_native_address(runtime,state,4);
            if !valid return lua_record_error(runtime,state,"copy destination is unresolved");
        }
        if !region_write_bytes(*app.region,destination,bytes.data,size) {
            if allocated native_deallocate(*app.assembler,*app.region,destination);
            return lua_record_error(runtime,state,"could not write copy destination");
        }
        runtime.push_integer(state,cast,no_check(s64)destination); return 1;
    }
    if op=="encode" || op=="decode" {
        kind:=runtime.to_integer(state,2); widths:=int.[2,4,8,4,8];
        if kind<0 || kind>=widths.count return lua_record_error(runtime,state,"invalid scalar type");
        width:=widths[kind]; value:u64;
        if op=="encode" {
            if runtime.type(state,3)!=3 return lua_record_error(runtime,state,"scalar conversion requires a number");
            if kind<3 value=cast,no_check(u64)runtime.to_integer(state,3);
            else if kind==3 { real:=cast(float32)runtime.to_number(state,3); value=(cast(*u32)*real).*; }
            else { real:=runtime.to_number(state,3); value=(cast(*u64)*real).*; }
            runtime.create_table(state,cast(s32)width,0); at:=runtime.get_top(state);
            for 0..width-1 { runtime.push_integer(state,cast(s64)((value>>(it*8))&255)); runtime.raw_set(state,at,cast(s32)(it+1)); }
            return 1;
        }
        if runtime.type(state,3)!=5 || runtime.length(state,3)<cast(u64)width return lua_record_error(runtime,state,"byte table is too short");
        for 0..width-1 {
            runtime.raw_get(state,3,cast(s32)(it+1)); byte:=runtime.to_integer(state,-1); numeric:=runtime.type(state,-1)==3; runtime.set_top(state,-2);
            if !numeric || byte<0 || byte>255 return lua_record_error(runtime,state,"invalid byte in scalar conversion");
            value|=(cast(u64)byte)<<(it*8);
        }
        if kind<3 {
            if runtime.to_boolean(state,4)!=0 && width<8 && (value&(cast(u64)1<<(width*8-1)))!=0 value|=0xffffffffffffffff<<(width*8);
            runtime.push_integer(state,cast,no_check(s64)value);
        } else if kind==3 { bits:=cast(u32)value; runtime.push_number(state,cast(float64)(cast(*float32)*bits).*); }
        else runtime.push_number(state,(cast(*float64)*value).*);
        return 1;
    }
    return lua_record_error(runtime,state,"unsupported utility operation");
}
lua_utilities_install :: (runtime:*Lua_Runtime)->string {
    runtime.push_closure(runtime.state,lua_utilities_dispatch,0); runtime.set_field(runtime.state,-10002,"_mlUtility\0".data);
    source::#string LUA
function getProcessIDFromProcessName(name) return (_mlUtility('pid',name)) end
function openProcess(id) return _mlUtility('open',id) end
function enumModules(pid) return _mlUtility('modules',pid) end
function targetIs64Bit() return _mlUtility('target64') end
function getFileVersion(path) return _mlUtility('version',path) end
function copyMemory(source,size,destination,method) return _mlUtility('copy',source,size,destination,method or 0) end
local types={'Word','Dword','Qword','Float','Double'}
for i,name in ipairs(types) do
  local k=i-1
  _G[name:sub(1,1):lower()..name:sub(2)..'ToByteTable']=function(value)
    local v,e=_mlUtility('encode',k,value); if e then error(e,2) end; return v
  end
  _G['byteTableTo'..name]=function(bytes,signed)
    local v,e=_mlUtility('decode',k,bytes,signed); if e then error(e,2) end; return v
  end
end
loadstring=loadstring or load
for name,op in pairs({bAnd='and',bOr='or',bXor='xor',bNot='not',bShl='shl',bShr='shr'}) do
  local operation=op
  _G[name]=function(a,b) local v,e=_mlUtility('bits',operation,a,b); if e then error(e,2) end; return v end
end
LUA;
    status:=runtime.load_buffer(runtime.state,source.data,source.count,"CE utilities\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,0,0);
    if status!=0 return "could not initialize CE utilities";
    return "";
}
#scope_file
utility_kernel :: #system_library "kernel32";
utility_version :: #system_library "version";
Utility_CreateToolhelp32Snapshot :: (flags:u32,pid:u32)->W.HANDLE #foreign utility_kernel "CreateToolhelp32Snapshot";
Utility_CompareStringOrdinal :: (a:*u16,an:s32,b:*u16,bn:s32,ignore:s32)->s32 #foreign utility_kernel "CompareStringOrdinal";
Utility_Module32FirstW :: (snapshot:W.HANDLE,entry:*Process_Module)->s32 #foreign utility_kernel "Module32FirstW";
Utility_Module32NextW :: (snapshot:W.HANDLE,entry:*Process_Module)->s32 #foreign utility_kernel "Module32NextW";
Utility_OpenProcess :: (access:u32,inherit:s32,pid:u32)->W.HANDLE #foreign utility_kernel "OpenProcess";
Utility_ReadProcessMemory :: (process:W.HANDLE,address:*void,data:*u8,size:u64,actual:*u64)->s32 #foreign utility_kernel "ReadProcessMemory";
Utility_ProcessFirst :: (snapshot:W.HANDLE,entry:*Utility_Process)->s32 #foreign utility_kernel "Process32FirstW";
Utility_ProcessNext :: (snapshot:W.HANDLE,entry:*Utility_Process)->s32 #foreign utility_kernel "Process32NextW";
Utility_VersionSize :: (path:*u16,handle:*u32)->u32 #foreign utility_version "GetFileVersionInfoSizeW";
Utility_VersionRead :: (path:*u16,handle:u32,size:u32,data:*u8)->s32 #foreign utility_version "GetFileVersionInfoW";
Utility_VersionQuery :: (data:*u8,block:*u16,result:**u32,length:*u32)->s32 #foreign utility_version "VerQueryValueW";
