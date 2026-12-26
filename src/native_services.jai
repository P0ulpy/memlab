Native_Allocation :: struct { address:u64; size:u64; }
Native_Symbol :: struct { name:string; address:u64; dontsave:bool; }
Native_Call :: struct { thread:W.HANDLE; allocation:Native_Allocation; }
Native_Resources :: struct { allocations:[..]Native_Allocation; symbols:[..]Native_Symbol; calls:[..]Native_Call; paused:[..]W.HANDLE; }
Native_Argument :: struct { kind:int; bits:u64; text:string; }
Native_Code :: struct { bytes:[4096]u8; count:int; }
native_byte :: (code:*Native_Code,value:u8) { assert(code.count<code.bytes.count); code.bytes[code.count]=value; code.count+=1; }
native_integer :: (code:*Native_Code,value:u64,width:int) {
    assert(code.count+width<=code.bytes.count); write_le(code.bytes.data+code.count,width,value); code.count+=width;
}
native_call_image :: (base:u64,address:u64,args:[]Native_Argument)->[]u8,string {
    if args.count>16 return .{},"native calls support at most sixteen parameters";
    total:=4128;
    for args {
        if it.kind==3 total+=it.text.count+1;
        else if it.kind==4 {
            if !is_utf8(it.text) return .{},"wide parameter must contain valid UTF-8";
            if it.text.count>32760 return .{},"wide parameter exceeds limit";
            wide:=native_wide(it.text); count:=0; while wide[count]!=0 count+=1;
            total+=(count+1)*2;
        } else if it.kind<0 || it.kind>4 return .{},"unsupported native parameter type";
    }
    if total>1024*1024 || base>0x7fffffffffffffff-cast(u64)total return .{},"native call image exceeds limits";
    image:=NewArray(total,u8); code:Native_Code;
    stack:=max(0,args.count-4)*8+32;
    frame:=((stack+7)/16)*16+8;
    native_byte(*code,0x48); native_byte(*code,0x81); native_byte(*code,0xec); native_integer(*code,cast(u64)frame,4);
    data_offset:=4128;
    for argument:args {
        index:=it_index; value:=argument.bits;
        if argument.kind==3 {
            value=base+cast(u64)data_offset;
            memcpy(image.data+data_offset,argument.text.data,argument.text.count);
            data_offset+=argument.text.count+1;
        } else if argument.kind==4 {
            value=base+cast(u64)data_offset;
            wide:=native_wide(argument.text); count:=0; while wide[count]!=0 count+=1;
            memcpy(image.data+data_offset,wide,(count+1)*2); data_offset+=(count+1)*2;
        }
        // R10 is volatile. Duplicate FP arguments into their positional GPR,
        // as required for Win64 varargs; also populate the positional XMM register.
        native_byte(*code,0x49); native_byte(*code,0xba); native_integer(*code,value,8);
        if index<4 {
            native_byte(*code,ifx index>=2 then cast(u8)0x4d else cast(u8)0x4c);
            native_byte(*code,0x89); native_byte(*code,ifx index%2==0 then cast(u8)(ifx index==0 then 0xd1 else 0xd0) else cast(u8)(ifx index==1 then 0xd2 else 0xd1));
            if argument.kind==1 || argument.kind==2 {
                native_byte(*code,0x66); native_byte(*code,ifx argument.kind==1 then cast(u8)0x41 else cast(u8)0x49);
                native_byte(*code,0x0f); native_byte(*code,0x6e); native_byte(*code,cast(u8)(0xc2|(index<<3)));
            }
        } else {
            native_byte(*code,0x4c); native_byte(*code,0x89); native_byte(*code,0x94); native_byte(*code,0x24);
            native_integer(*code,cast(u64)(32+(index-4)*8),4);
        }
    }
    native_byte(*code,0x49); native_byte(*code,0xbb); native_integer(*code,address,8);
    native_byte(*code,0x41); native_byte(*code,0xff); native_byte(*code,0xd3);
    native_byte(*code,0x49); native_byte(*code,0xba); native_integer(*code,base+4096,8);
    native_byte(*code,0x49); native_byte(*code,0x89); native_byte(*code,0x02);
    // Completion is separate from RAX=0, which is a valid function result.
    for value:u8.[0x41,0xc7,0x42,0x08,1,0,0,0] native_byte(*code,value);
    native_byte(*code,0x31); native_byte(*code,0xc0);
    native_byte(*code,0x48); native_byte(*code,0x81); native_byte(*code,0xc4); native_integer(*code,cast(u64)frame,4);
    native_byte(*code,0xc3);
    memcpy(image.data,code.bytes.data,code.count);
    return image,"";
}
native_allocate :: (engine:*AA_Engine,region:*Region,size:u64,preferred:u64=0,protection:u32=0x40)->u64,string {
    if !process_online(region) return 0,"allocateMemory requires a native process attachment";
    if size==0 || size>64*1024*1024 return 0,"allocation size must be 1..64 MiB";
    memory:*void;
    if preferred==0 memory=NS_Alloc(region.process,null,size,0x3000,protection);
    else {
        anchor:=preferred&~cast(u64)0xffff;
        for step:0..32767 {
            delta:=cast(u64)step*0x10000;
            if anchor<=0x7fffffffffffffff-delta memory=NS_Alloc(region.process,cast(*void)(anchor+delta),size,0x3000,protection);
            if memory==null && delta<=anchor memory=NS_Alloc(region.process,cast(*void)(anchor-delta),size,0x3000,protection);
            if memory!=null break;
        }
    }
    if memory==null return 0,tprint("allocation failed (Windows error %)",W.GetLastError());
    address:=cast(u64)memory; array_add(*engine.native.allocations,.{address,size}); return address,"";
}
native_deallocate :: (engine:*AA_Engine,region:*Region,address:u64)->bool {
    for *session:engine.sessions if aa_running(session) return false;
    for call:engine.native.calls if W.WaitForSingleObject(call.thread,0)!=W.WAIT_OBJECT_0 return false;
    for allocation:engine.native.allocations if allocation.address==address {
        if NS_Free(region.process,cast(*void)address,0,0x8000)==0 return false;
        array_ordered_remove_by_index(*engine.native.allocations,it_index); return true;
    }
    return false;
}
native_register_symbol :: (engine:*AA_Engine,name:string,address:u64,dontsave:bool)->string {
    if name.count==0 || name.count>256 || !is_utf8(name) return "invalid symbol name";
    for *symbol:engine.native.symbols if symbol.name==name { symbol.address=address; symbol.dontsave=dontsave; return ""; }
    array_add(*engine.native.symbols,.{name=copy_string(name),address=address,dontsave=dontsave}); return "";
}
native_unregister_symbol :: (engine:*AA_Engine,name:string) {
    for symbol:engine.native.symbols if symbol.name==name { free(symbol.name); array_ordered_remove_by_index(*engine.native.symbols,it_index); break; }
    for *session:engine.sessions for *symbol:session.symbols if symbol.name==name symbol.registered=false;
}
native_collect :: (engine:*AA_Engine,region:*Region) {
    index:=engine.native.calls.count;
    while index>0 { index-=1; call:=engine.native.calls[index];
        if process_online(region) && W.WaitForSingleObject(call.thread,0)!=W.WAIT_OBJECT_0 continue;
        NS_Free(region.process,cast(*void)call.allocation.address,0,0x8000); W.CloseHandle(call.thread);
        array_ordered_remove_by_index(*engine.native.calls,index);
    }
}
native_execute :: (engine:*AA_Engine,region:*Region,address:u64,args:[]Native_Argument,timeout:s64)->u64,bool,string {
    if !process_online(region) || region.pointer_width!=8 return 0,false,"native calls currently require a 64-bit target";
    if engine.native.paused.count>0 return 0,false,"unpause the target before executing native calls";
    if address==0 || timeout< -1 || timeout>0xfffffffe return 0,false,"invalid native address or timeout";
    native_collect(engine,region);
    if engine.native.calls.count>=1024 return 0,false,"too many pending native calls; wait and use native-collect";
    preview,issue:=native_call_image(0x10000,address,args);
    if issue!="" return 0,false,issue;
    size:=preview.count; free(preview.data);
    memory:=NS_Alloc(region.process,null,cast(u64)size,0x3000,4);
    if memory==null return 0,false,"could not allocate native-call image";
    base:=cast(u64)memory; retained:=false;
    defer if !retained NS_Free(region.process,memory,0,0x8000);
    image,problem:=native_call_image(base,address,args);
    if problem!="" return 0,false,problem;
    defer free(image.data);
    if !process_write(region,base,image.data,image.count) return 0,false,"could not write native-call image";
    old:u32;
    if NS_Protect(region.process,memory,4096,0x20,*old)==0 || NS_Flush(region.process,memory,4096)==0 return 0,false,"could not prepare executable call page";
    thread:=NS_Thread(region.process,null,0,memory,null,0,null);
    if thread==null return 0,false,tprint("native thread creation failed (Windows error %)",W.GetLastError());
    wait:=W.WaitForSingleObject(thread,ifx timeout<0 then cast(u32)0xffffffff else cast(u32)timeout);
    if wait!=W.WAIT_OBJECT_0 {
        retained=true; array_add(*engine.native.calls,.{thread=thread,allocation=.{base,cast(u64)size}});
        if timeout==0 return 0,false,"";
        return 0,false,"native call has not completed; its memory remains tracked";
    }
    defer W.CloseHandle(thread);
    bytes:[16]u8;
    if !process_read(region,base+4096,bytes.data,16) return 0,false,"could not read native-call result";
    if read_le(bytes.data+8,4)!=1 return 0,false,"target thread ended without completing the call";
    return read_le(bytes.data,8),true,"";
}
native_resources_pending :: (engine:*AA_Engine)->bool {
    return engine.sessions.count>0 || engine.native.allocations.count>0 || engine.native.calls.count>0 || engine.native.paused.count>0;
}
Native_Thread_Info :: struct { size:u32; usage:u32; id:u32; owner:u32; priority:s32; delta:s32; flags:u32; }
#assert size_of(Native_Thread_Info)==28;
native_unpause :: (engine:*AA_Engine)->string {
    index:=engine.native.paused.count;
    while index>0 {
        index-=1; thread:=engine.native.paused[index];
        if NS_Resume(thread)==0xffffffff && W.WaitForSingleObject(thread,0)!=W.WAIT_OBJECT_0 continue;
        W.CloseHandle(thread); array_ordered_remove_by_index(*engine.native.paused,index);
    }
    if engine.native.paused.count>0 return "could not resume all owned thread suspensions; retry unpause before detaching";
    return "";
}
native_pause :: (engine:*AA_Engine,region:*Region)->string {
    if !process_online(region) return "pause requires a live native process";
    if region.process_pid==NS_CurrentPID() return "MemLab cannot suspend its own process";
    if engine.native.paused.count>0 return "";
    native_collect(engine,region);
    if engine.native.calls.count>0 return "wait for pending native calls before pausing";
    for *session:engine.sessions if aa_running(session) return "wait for injected threads before pausing";
    snapshot:=NS_Snapshot(4,0);
    if snapshot==cast(W.HANDLE)0xffffffffffffffff return "could not enumerate target threads";
    defer W.CloseHandle(snapshot);
    entry:Native_Thread_Info; entry.size=size_of(Native_Thread_Info); found:=NS_ThreadFirst(snapshot,*entry); issue:string;
    while found!=0 {
        if entry.owner==region.process_pid {
            thread:=NS_OpenThread(0x00100802,0,entry.id);
            if thread==null {
                if W.GetLastError()!=87 { issue="could not open a target thread for suspension"; break; }
            } else if NS_Suspend(thread)==0xffffffff {
                exited:=W.WaitForSingleObject(thread,0)==W.WAIT_OBJECT_0; W.CloseHandle(thread);
                if !exited { issue="could not suspend a target thread"; break; }
            } else array_add(*engine.native.paused,thread);
        }
        found=NS_ThreadNext(snapshot,*entry);
    }
    if issue=="" && W.GetLastError()!=18 issue="target thread enumeration ended unexpectedly";
    if issue!="" {
        rollback:=native_unpause(engine);
        if rollback!="" return tprint("%; %",issue,rollback);
        return issue;
    }
    if engine.native.paused.count==0 return "no running target threads were suspended";
    return "";
}
// Local calls run synchronously on the caller's thread, not in a remote thread.
// Keep this execution path out of local non-injecting regression suites.
Native_Local_Entry :: #type (parameter:*void)->u32 #c_call;
native_execute_local :: (address:u64,args:[]Native_Argument)->u64,bool,string {
    if address==0 return 0,false,"local native function address is null";
    preview,issue:=native_call_image(0x10000,address,args);
    if issue!="" return 0,false,issue;
    size:=preview.count; free(preview.data);
    process:=NS_CurrentProcess(); memory:=NS_Alloc(process,null,cast(u64)size,0x3000,4);
    if memory==null return 0,false,"could not allocate local call image";
    defer NS_Free(process,memory,0,0x8000);
    base:=cast(u64)memory; image,problem:=native_call_image(base,address,args);
    if problem!="" return 0,false,problem;
    defer free(image.data);
    memcpy(memory,image.data,size); old:u32;
    if NS_Protect(process,memory,4096,0x20,*old)==0 || NS_Flush(process,memory,4096)==0 return 0,false,"could not prepare local executable page";
    entry:=cast(Native_Local_Entry)memory; entry(null);
    data:=cast(*u8)memory;
    if read_le(data+4104,4)!=1 return 0,false,"local call did not complete";
    return read_le(data+4096,8),true,"";
}
native_shutdown :: (engine:*AA_Engine,region:*Region,release:bool) {
    resumed:=native_unpause(engine);
    if resumed!="" report("Warning: %\n",resumed,to_standard_error=true);
    for engine.native.paused W.CloseHandle(it);
    native_collect(engine,region);
    running:=engine.native.calls.count>0;
    for call:engine.native.calls W.CloseHandle(call.thread);
    if running report("Warning: pending native-call memory retained in target.\n",to_standard_error=true);
    for allocation:engine.native.allocations if release && !running NS_Free(region.process,cast(*void)allocation.address,0,0x8000);
    if !release && engine.native.allocations.count>0 report("Warning: Lua allocations retained while target threads may use them.\n",to_standard_error=true);
    for symbol:engine.native.symbols free(symbol.name);
    array_free(engine.native.calls); array_free(engine.native.allocations); array_free(engine.native.symbols); array_free(engine.native.paused);
    engine.native=.{};
}
#scope_file
ns_kernel :: #system_library "kernel32";
NS_Alloc :: (process:W.HANDLE,address:*void,size:u64,kind:u32,protection:u32)->*void #foreign ns_kernel "VirtualAllocEx";
NS_Free :: (process:W.HANDLE,address:*void,size:u64,kind:u32)->s32 #foreign ns_kernel "VirtualFreeEx";
NS_Protect :: (process:W.HANDLE,address:*void,size:u64,protection:u32,old:*u32)->s32 #foreign ns_kernel "VirtualProtectEx";
NS_Flush :: (process:W.HANDLE,address:*void,size:u64)->s32 #foreign ns_kernel "FlushInstructionCache";
NS_Thread :: (process:W.HANDLE,attrs:*void,stack:u64,start:*void,param:*void,flags:u32,id:*u32)->W.HANDLE #foreign ns_kernel "CreateRemoteThread";
NS_CurrentProcess :: ()->W.HANDLE #foreign ns_kernel "GetCurrentProcess";
NS_CurrentPID :: ()->u32 #foreign ns_kernel "GetCurrentProcessId";
NS_Snapshot :: (flags:u32,pid:u32)->W.HANDLE #foreign ns_kernel "CreateToolhelp32Snapshot";
NS_ThreadFirst :: (snapshot:W.HANDLE,entry:*Native_Thread_Info)->s32 #foreign ns_kernel "Thread32First";
NS_ThreadNext :: (snapshot:W.HANDLE,entry:*Native_Thread_Info)->s32 #foreign ns_kernel "Thread32Next";
NS_OpenThread :: (access:u32,inherit:s32,id:u32)->W.HANDLE #foreign ns_kernel "OpenThread";
NS_Suspend :: (thread:W.HANDLE)->u32 #foreign ns_kernel "SuspendThread";
NS_Resume :: (thread:W.HANDLE)->u32 #foreign ns_kernel "ResumeThread";
