lua_native_dispatch :: (state:*void)->s32 #c_call {
    runtime:=lua_current_runtime(); if runtime==null || runtime.owner==null return 0;
    push_context,defer_pop; context=lua_current_context();
    app:=runtime.owner; engine:=*app.assembler; region:=*app.region;
    operation:=lua_record_string(runtime,state,1);
    if operation=="pause" || operation=="unpause" {
        issue:=ifx operation=="pause" then native_pause(engine,region) else native_unpause(engine);
        if issue!="" return lua_record_error(runtime,state,issue);
        return 0;
    }
    if operation=="allocate" {
        size:=runtime.to_integer(state,2); preferred:u64;
        if size<=0 return lua_record_error(runtime,state,"allocation size must be positive");
        if runtime.type(state,3)!=0 && runtime.type(state,3)!= -1 {
            ok:bool; preferred,ok=lua_native_address(runtime,state,3);
            if !ok return lua_record_error(runtime,state,"invalid preferred address");
        }
        protection:u32=0x40;
        if runtime.type(state,4)==3 {
            value:=runtime.to_integer(state,4);
            if value<0 || value>0xffffffff return lua_record_error(runtime,state,"invalid memory protection");
            protection=cast(u32)value;
        } else if runtime.type(state,4)==4 {
            text:=aa_lower(lua_record_string(runtime,state,4));
            if text=="rwx" || text=="page_execute_readwrite" protection=0x40;
            else if text=="rw" || text=="page_readwrite" protection=4;
            else if text=="rx" || text=="page_execute_read" protection=0x20;
            else if text=="r" || text=="page_readonly" protection=2;
            else return lua_record_error(runtime,state,"unsupported protection string");
        }
        address,issue:=native_allocate(engine,region,cast(u64)size,preferred,protection);
        if issue!="" return lua_record_error(runtime,state,issue);
        runtime.push_integer(state,cast(s64)address); return 1;
    }
    if operation=="free" {
        address,ok:=lua_native_address(runtime,state,2);
        runtime.push_boolean(state,cast(s32)(ok && native_deallocate(engine,region,address))); return 1;
    }
    if operation=="register" {
        name:=lua_record_string(runtime,state,2); address,ok:=lua_native_address(runtime,state,3);
        if !ok return lua_record_error(runtime,state,"symbol address is unresolved");
        issue:=native_register_symbol(engine,name,address,runtime.to_boolean(state,4)!=0);
        if issue!="" return lua_record_error(runtime,state,issue);
        runtime.push_boolean(state,1); return 1;
    }
    if operation=="unregister" { native_unregister_symbol(engine,lua_record_string(runtime,state,2)); return 0; }
    if operation=="modulesize" || operation=="uniquescan" {
        first,size,ok:=process_module_span(region,lua_record_string(runtime,state,2));
        if !ok return lua_record_error(runtime,state,"target module is not loaded");
        if operation=="modulesize" { runtime.push_integer(state,cast(s64)size); return 1; }
        if runtime.type(state,4)!= -1 && runtime.type(state,4)!=0 return lua_record_error(runtime,state,"custom scan protection filters are not implemented");
        pattern,valid:=aa_pattern(lua_record_string(runtime,state,3));
        if !valid return lua_record_error(runtime,state,"invalid AOB pattern");
        address,found:=aa_scan_region(region,first,first+size,*pattern);
        if !found { runtime.push_nil(state); return 1; }
        _,duplicate:=aa_scan_region(region,address+1,first+size,*pattern);
        if duplicate { runtime.push_nil(state); return 1; }
        runtime.push_integer(state,cast(s64)address); return 1;
    }
    if operation=="execute" || operation=="executelocal" {
        method:=runtime.to_integer(state,2);
        if method!=0 && method!=1 return lua_record_error(runtime,state,"unsupported calling convention");
        timeout:s64= -1;
        if runtime.type(state,3)!=0 && runtime.type(state,3)!= -1 timeout=runtime.to_integer(state,3);
        address:u64; ok:bool;
        if operation=="executelocal" address,ok=lua_local_address(runtime,state,4);
        else address,ok=lua_native_address(runtime,state,4);
        if !ok return lua_record_error(runtime,state,"native function address is unresolved");
        count:=runtime.get_top(state)-4;
        if count>16 return lua_record_error(runtime,state,"native calls support at most sixteen parameters");
        arguments:[16]Native_Argument;
        for 0..cast(int)count-1 {
            slot:=cast(s32)(it+5); kind:=0; explicit:=runtime.type(state,slot)==5;
            if explicit {
                runtime.get_field(state,slot,"type\0".data); kind=cast(int)runtime.to_integer(state,-1); runtime.set_top(state,-2);
                runtime.get_field(state,slot,"value\0".data); slot= -1;
            } else if runtime.type(state,slot)==4 kind=3;
            else if runtime.type(state,slot)==3 {
                integer:=runtime.to_integer(state,slot); number:=runtime.to_number(state,slot);
                if number!=cast(float64)integer kind=2;
            }
            argument:=*arguments[it]; argument.kind=kind;
            if kind==0 {
                value,valid:=lua_native_address(runtime,state,slot);
                if !valid return lua_record_error(runtime,state,"invalid integer/pointer parameter");
                argument.bits=value;
            } else if kind==1 {
                if runtime.type(state,slot)!=3 return lua_record_error(runtime,state,"float parameter must contain a number");
                value:=cast(float32)runtime.to_number(state,slot); argument.bits=(cast(*u32)*value).*;
            } else if kind==2 {
                if runtime.type(state,slot)!=3 return lua_record_error(runtime,state,"double parameter must contain a number");
                value:=runtime.to_number(state,slot); argument.bits=(cast(*u64)*value).*;
            } else if kind==3 || kind==4 {
                if runtime.type(state,slot)!=4 return lua_record_error(runtime,state,"string parameter must contain a string");
                length:u64; runtime.to_string(state,slot,*length);
                if length>1024*1024 return lua_record_error(runtime,state,"native string parameter exceeds 1 MiB");
                argument.text=lua_record_string(runtime,state,slot);
            } else return lua_record_error(runtime,state,"unsupported native parameter type");
            if explicit runtime.set_top(state,-2);
        }
        value:u64; complete:bool; issue:string;
        if operation=="executelocal" value,complete,issue=native_execute_local(address,.{count=count,data=arguments.data});
        else value,complete,issue=native_execute(engine,region,address,.{count=count,data=arguments.data},timeout);
        if !complete {
            runtime.push_nil(state);
            if issue!="" { runtime.push_string(state,issue.data,cast(u64)issue.count); return 2; }
            return 1;
        }
        runtime.push_integer(state,cast,no_check(s64)value); return 1;
    }
    return lua_record_error(runtime,state,"unknown native-service operation");
}
lua_native_address :: (runtime:*Lua_Runtime,state:*void,index:s32)->u64,bool {
    if runtime.type(state,index)==3 return cast,no_check(u64)runtime.to_integer(state,index),true;
    if runtime.type(state,index)!=4 return 0,false;
    scope:AA_Session;
    return aa_address(*runtime.owner.assembler,*scope,*runtime.owner.region,lua_record_string(runtime,state,index));
}
lua_native_install :: (runtime:*Lua_Runtime)->string {
    runtime.push_closure(runtime.state,lua_native_dispatch,0); runtime.set_field(runtime.state,-10002,"_mlNative\0".data);
    source::#string LUA
function allocateMemory(size,base,protection) return _mlNative('allocate',size,base,protection) end
function deAlloc(address) return _mlNative('free',address) end
function registerSymbol(name,address,dontsave)
  local ok,why=_mlNative('register',name,address,dontsave)
  if not ok then error(why,2) end
end
function unregisterSymbol(name) _mlNative('unregister',name) end
function getModuleSize(name) return _mlNative('modulesize',name) end
function AOBScanModuleUnique(module,pattern,flags) return _mlNative('uniquescan',module,pattern,flags) end
function executeCodeEx(method,timeout,address,...) return _mlNative('execute',method,timeout,address,...) end
function executeCode(address,parameter,timeout) return executeCodeEx(0,timeout or 5000,address,parameter or 0) end
function executeCodeLocalEx(address,...) return _mlNative('executelocal',0,-1,address,...) end
function executeCodeLocal(address,parameter) return executeCodeLocalEx(address,parameter or 0) end
function pause() local _,e=_mlNative('pause'); if e then error(e,2) end end
function unpause() local _,e=_mlNative('unpause'); if e then error(e,2) end end
LUA;
    status:=runtime.load_buffer(runtime.state,source.data,source.count,"Native CE API\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,0,0);
    if status!=0 return "could not initialize native CE API";
    return "";
}
