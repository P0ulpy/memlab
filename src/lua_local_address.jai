// Resolve local API exports only in already-loaded modules. This never loads
// executable attachments from a table or confuses target symbols with host ones.
lua_local_address :: (runtime:*Lua_Runtime,state:*void,index:s32)->u64,bool {
    if runtime.type(state,index)==3 return cast,no_check(u64)runtime.to_integer(state,index),true;
    if runtime.type(state,index)!=4 return 0,false;
    text:=lua_record_string(runtime,state,index);
    numeric,ok:=parse_unsigned(text,16); if ok return numeric,true;
    if text.count<1 || text.count>512 || !is_utf8(text) return 0,false;
    separator:=-1;
    for text if it==33 || it==46 separator=it_index;
    if separator>=0 {
        module:=Local_GetModule(native_wide(slice(text,0,separator)));
        if module==null return 0,false;
        name:=slice(text,separator+1,text.count-separator-1);
        address:=Local_GetProc(module,tprint("%\0",name).data); return cast(u64)address,address!=null;
    }
    snapshot:=Local_Snapshot(0x18,Local_PID());
    if snapshot==cast(W.HANDLE)0xffffffffffffffff return 0,false;
    defer W.CloseHandle(snapshot);
    entry:Process_Module; entry.size=size_of(Process_Module); found:=Local_First(snapshot,*entry);
    while found!=0 {
        address:=Local_GetProc(entry.module,tprint("%\0",text).data);
        if address!=null return cast(u64)address,true;
        found=Local_Next(snapshot,*entry);
    }
    return 0,false;
}
#scope_file
local_kernel :: #system_library "kernel32";
Local_GetModule :: (name:*u16)->W.HANDLE #foreign local_kernel "GetModuleHandleW";
Local_GetProc :: (module:W.HANDLE,name:*u8)->*void #foreign local_kernel "GetProcAddress";
Local_Snapshot :: (flags:u32,pid:u32)->W.HANDLE #foreign local_kernel "CreateToolhelp32Snapshot";
Local_PID :: ()->u32 #foreign local_kernel "GetCurrentProcessId";
Local_First :: (snapshot:W.HANDLE,entry:*Process_Module)->s32 #foreign local_kernel "Module32FirstW";
Local_Next :: (snapshot:W.HANDLE,entry:*Process_Module)->s32 #foreign local_kernel "Module32NextW";
