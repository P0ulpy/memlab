// Normalize Lua 5.3's exported C API to the small ABI used by our bridge.
// Registry/upvalue indexes and lua_Integer parameters are not ABI-compatible
// with Lua 5.1; do not cast the differing function pointers directly.
Lua53_Load :: #type (state:*void,data:*u8,size:u64,name:*u8,mode:*u8)->s32 #c_call;
Lua53_PCall :: #type (state:*void,args:s32,results:s32,handler:s32,ctx:s64,continuation:*void)->s32 #c_call;
Lua53_Integer :: #type (state:*void,index:s32,is_number:*s32)->s64 #c_call;
Lua53_Number :: #type (state:*void,index:s32,is_number:*s32)->float64 #c_call;
Lua53_Global_Get :: #type (state:*void,name:*u8)->s32 #c_call;
Lua53_Global_Set :: #type (state:*void,name:*u8) #c_call;
Lua53_Field_Get :: #type (state:*void,index:s32,name:*u8)->s32 #c_call;
Lua53_Raw_Get :: #type (state:*void,index:s32,key:s64)->s32 #c_call;
Lua53_Raw_Set :: #type (state:*void,index:s32,key:s64) #c_call;
Lua53_Binding :: struct {
    state:*void;
    load:Lua53_Load; pcall:Lua53_PCall;
    integer:Lua53_Integer; number:Lua53_Number;
    global_get:Lua53_Global_Get; global_set:Lua53_Global_Set;
    field_get:Lua53_Field_Get; field_set:Lua_Set_Field;
    raw_get:Lua53_Raw_Get; raw_set:Lua53_Raw_Set;
}
lua53_bindings:[..]Lua53_Binding;
lua53_lookup :: (state:*void)->*Lua53_Binding #no_context {
    for *binding:lua53_bindings if binding.state==state return binding;
    return null;
}
lua53_index :: (index:s32)->s32 #no_context {
    if index<= -10003 return -1001000+(index+10002);
    return index;
}
lua53_load :: (state:*void,data:*u8,size:u64,name:*u8)->s32 #c_call {
    b:=lua53_lookup(state); if b==null return 2;
    return b.load(state,data,size,name,null);
}
lua53_pcall :: (state:*void,args:s32,results:s32,handler:s32)->s32 #c_call {
    b:=lua53_lookup(state); if b==null return 2;
    return b.pcall(state,args,results,handler,0,null);
}
lua53_integer :: (state:*void,index:s32)->s64 #c_call {
    b:=lua53_lookup(state); if b==null return 0;
    return b.integer(state,lua53_index(index),null);
}
lua53_number :: (state:*void,index:s32)->float64 #c_call {
    b:=lua53_lookup(state); if b==null return 0;
    return b.number(state,lua53_index(index),null);
}
lua53_get_field :: (state:*void,index:s32,name:*u8) #c_call {
    b:=lua53_lookup(state); if b==null return;
    if index== -10002 b.global_get(state,name);
    else b.field_get(state,lua53_index(index),name);
}
lua53_set_field :: (state:*void,index:s32,name:*u8) #c_call {
    b:=lua53_lookup(state); if b==null return;
    if index== -10002 b.global_set(state,name);
    else b.field_set(state,lua53_index(index),name);
}
lua53_raw_get :: (state:*void,index:s32,key:s32) #c_call {
    b:=lua53_lookup(state); if b==null return;
    b.raw_get(state,lua53_index(index),key);
}
lua53_raw_set :: (state:*void,index:s32,key:s32) #c_call {
    b:=lua53_lookup(state); if b==null return;
    b.raw_set(state,lua53_index(index),key);
}
lua53_configure :: (runtime:*Lua_Runtime)->bool {
    lib:=runtime.library;
    binding:=Lua53_Binding.{
        load=cast(Lua53_Load)Lua53_GetProc(lib,"luaL_loadbufferx\0".data),
        pcall=cast(Lua53_PCall)Lua53_GetProc(lib,"lua_pcallk\0".data),
        integer=cast(Lua53_Integer)Lua53_GetProc(lib,"lua_tointegerx\0".data),
        number=cast(Lua53_Number)Lua53_GetProc(lib,"lua_tonumberx\0".data),
        global_get=cast(Lua53_Global_Get)Lua53_GetProc(lib,"lua_getglobal\0".data),
        global_set=cast(Lua53_Global_Set)Lua53_GetProc(lib,"lua_setglobal\0".data),
        field_get=cast(Lua53_Field_Get)Lua53_GetProc(lib,"lua_getfield\0".data),
        field_set=cast(Lua_Set_Field)Lua53_GetProc(lib,"lua_setfield\0".data),
        raw_get=cast(Lua53_Raw_Get)Lua53_GetProc(lib,"lua_rawgeti\0".data),
        raw_set=cast(Lua53_Raw_Set)Lua53_GetProc(lib,"lua_rawseti\0".data)};
    if binding.load==null || binding.pcall==null || binding.integer==null || binding.number==null ||
       binding.global_get==null || binding.global_set==null || binding.field_get==null || binding.field_set==null ||
       binding.raw_get==null || binding.raw_set==null return false;
    // Lua 5.4 removed this symbol and needs a distinct userdata adapter.
    if runtime.new_userdata==null return false;
    runtime.modern=true; runtime.binding53=binding;
    runtime.load_buffer=lua53_load; runtime.pcall=lua53_pcall;
    runtime.to_integer=lua53_integer; runtime.to_number=lua53_number;
    runtime.get_field=lua53_get_field; runtime.set_field=lua53_set_field;
    runtime.raw_get=lua53_raw_get; runtime.raw_set=lua53_raw_set;
    runtime.length=cast(Lua_Length)Lua53_GetProc(lib,"lua_rawlen\0".data);
    return runtime.length!=null;
}
lua53_register :: (runtime:*Lua_Runtime) {
    binding:=runtime.binding53; binding.state=runtime.state;
    array_add(*lua53_bindings,binding);
}
lua53_unregister :: (state:*void) {
    for lua53_bindings if it.state==state { array_ordered_remove_by_index(*lua53_bindings,it_index); break; }
    if lua53_bindings.count==0 { array_free(lua53_bindings); lua53_bindings=[..]Lua53_Binding.{}; }
}
#scope_file
lua53_kernel :: #system_library "kernel32";
Lua53_GetProc :: (library:W.HANDLE,name:*u8)->*void #foreign lua53_kernel "GetProcAddress";
