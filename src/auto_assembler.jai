AA_Symbol :: struct { name:string; address:u64; size:u64; registered:bool; thread:bool; wait:bool; parameter:u64; library:string; }
AA_Patch :: struct { address:u64; bytes:[]u8; original:[]u8; }
AA_Session :: struct { id:u64; symbols:[..]AA_Symbol; macros:[..]AA_Macro; strict:bool; patches:[..]AA_Patch; threads:[..]W.HANDLE; }
AA_Engine :: struct { native:Native_Resources; sessions:[..]AA_Session; lua:*Lua_Runtime; lua_depth:int; }

aa_lower :: (source:string)->string {
    result:=talloc_string(source.count);
    for source result[it_index]=ifx it>=65 && it<=90 then it+32 else it;
    return result;
}
aa_find :: (session:*AA_Session,name:string)->*AA_Symbol {
    for *symbol:session.symbols if symbol.name==name return symbol;
    return null;
}
aa_number :: (source:string)->u64,bool {
    text:=trim_space(source); base:u64=16;
    if text.count>0 && text[0]==35 { base=10; text=slice(text,1,text.count-1); }
    else if text.count>0 && text[0]==36 text=slice(text,1,text.count-1);
    return parse_unsigned(text,base);
}
aa_address :: (engine:*AA_Engine,session:*AA_Session,region:*Region,source:string,depth:int=0)->u64,bool {
    text:=trim_space(source);
    if text.count==0 || depth>32 return 0,false;
    dot:=false;
    for text if it==46 dot=true;
    if dot {
        module,found:=process_module_base(region,unquote(text));
        if found return module,true;
    }
    brackets:=0; quoted:=false;
    index:=text.count-1;
    while index>0 {
        c:=text[index];
        if c==34 quoted=!quoted;
        if !quoted {
            if c==93 brackets+=1;
            if c==91 brackets-=1;
            if brackets==0 && (c==43 || c==45) {
                a,ok:=aa_address(engine,session,region,slice(text,0,index),depth+1);
                b,valid:=aa_address(engine,session,region,slice(text,index+1,text.count-index-1),depth+1);
                if !ok || !valid return 0,false;
                if c==43 { if b>0xffffffffffffffff-a return 0,false; return a+b,true; }
                if b>a return 0,false;
                return a-b,true;
            }
        }
        index-=1;
    }
    if text[0]==91 && text[text.count-1]==93 {
        pointer,ok:=aa_address(engine,session,region,slice(text,1,text.count-2),depth+1);
        bytes:[8]u8;
        if !ok || !region_read_bytes(region,pointer,bytes.data,region.pointer_width) return 0,false;
        return read_le(bytes.data,region.pointer_width),true;
    }
    symbol:=aa_find(session,text);
    if symbol!=null return symbol.address,true;
    for symbol:engine.native.symbols if symbol.name==text return symbol.address,true;
    for *enabled:engine.sessions for item:enabled.symbols if item.registered && item.name==text return item.address,true;
    if region.view!=null {
        if text=="region" return REGION_BASE,true;
        snapshot:Region_Snapshot;
        if region_snapshot(region,*snapshot) {
            symbols:=published_symbols(*snapshot,region.published_length);
            for 0..symbols.count-1 if symbols.items[it].name==text return symbols.items[it].address,true;
        }
    }
    number,ok:=aa_number(text);
    if ok return number,true;
    path:Watch_Path;
    if parse_module_path(text,*path) return process_module_base(region,path.module);
    return 0,false;
}

aa_put_symbol :: (session:*AA_Session,name:string,address:u64,size:u64=0)->string {
    name:=trim_space(name);
    if name.count==0 || name.count>256 return "invalid symbol name";
    for name if it<=32 || it==40 || it==41 || it==44 return "invalid symbol name";
    if aa_find(session,name)!=null return tprint("duplicate symbol: %",name);
    array_add(*session.symbols,.{name=copy_string(name),address=address,size=size});
    return "";
}

aa_patch_write :: (region:*Region,address:u64,data:*u8,length:int)->bool {
    old:u32;
    if AA_VirtualProtectEx(region.process,cast(*void)address,cast(u64)length,0x40,*old)==0 return false;
    ok:=process_write(region,address,data,length);
    restored:u32;
    flushed:=AA_FlushInstructionCache(region.process,cast(*void)address,cast(u64)length)!=0;
    protected:=AA_VirtualProtectEx(region.process,cast(*void)address,cast(u64)length,old,*restored)!=0;
    return ok && flushed && protected;
}

aa_running :: (session:*AA_Session)->bool {
    for session.threads if W.WaitForSingleObject(it,0)==W.WAIT_TIMEOUT return true;
    return false;
}
aa_dispose :: (session:*AA_Session,region:*Region,release:bool=true) {
    for session.symbols {
        if release && it.size!=0 AA_VirtualFreeEx(region.process,cast(*void)it.address,0,0x8000);
        free(it.name);
        free(it.library);
    }
    for session.macros { free(it.name); free(it.replacement); }
    array_free(session.macros);
    for session.patches { free(it.bytes.data); free(it.original.data); }
    for session.threads W.CloseHandle(it);
    array_free(session.symbols); array_free(session.patches); array_free(session.threads);
    session.*=.{};
}
aa_shutdown :: (engine:*AA_Engine,region:*Region) {
    native_collect(engine,region);
    release:=true; for *session:engine.sessions if aa_running(session) release=false;
    if engine.native.calls.count>0 release=false;
    native_shutdown(engine,region,release);
    for *session:engine.sessions {
        running:=aa_running(session) || !release;
        if !running && process_online(region) {
            index:=session.patches.count;
            while index>0 {
                index-=1; patch:=session.patches[index];
                if patch.original.count>0 && !aa_patch_write(region,patch.address,patch.original.data,patch.original.count)
                    report("Warning: could not restore AA patch at %.\n",show_address(patch.address),to_standard_error=true);
            }
        }
        if running report("Warning: an injected thread is still running; its remote allocations were left intact.\n",to_standard_error=true);
        aa_dispose(session,region,!running);
    }
    runtime:=engine.lua;
    array_free(engine.sessions); engine.*=.{lua=runtime};
}

aa_pattern :: (source:string,scope:*AA_Session=null)->Value_Input,bool {
    rest:=source; count:=0;
    normalized:String_Builder;
    defer reset(*normalized);
    while true {
        token:=word(*rest);
        if token=="" break;
        symbol:=ifx scope!=null then aa_find(scope,token) else null;
        if symbol!=null && symbol.address<=255 {
            if count>0 append(*normalized," ");
            print(*normalized,"%",formatInt(symbol.address,16,2)); count+=1; continue;
        }
        if token.count==1 {
            if count>0 append(*normalized," ");
            c:=token[0];
            if c==63 || c==42 || c==120 || c==88 append(*normalized,"??");
            else if hex_digit(c)>=0 { append(*normalized,"0"); append(*normalized,c); }
            else return .{},false;
            count+=1; continue;
        }
        if token.count%2!=0 return .{},false;
        at:=0;
        while at<token.count {
            if count>=MAX_VALUE_BYTES return .{},false;
            if count>0 append(*normalized," ");
            for n:0..1 {
                c:=token[at+n];
                if c==63 || c==42 || c==120 || c==88 append(*normalized,"?");
                else if hex_digit(c)>=0 append(*normalized,c);
                else return .{},false;
            }
            at+=2; count+=1;
        }
    }
    if count==0 || count>MAX_VALUE_BYTES return .{},false;
    return parse_value(.{kind=.BYTES,width=count},builder_to_string(*normalized,,temp),pattern=true);
}
aa_scan_region :: (region:*Region,first:u64,last:u64,pattern:*Value_Input)->u64,bool {
    if last<=first || last-first>0x40000000 return 0,false;
    bytes:[4096+MAX_VALUE_BYTES]u8;
    cursor:=first;
    while cursor<last {
        width:=cast(int)min(cast(u64)bytes.count,last-cursor);
        ok:=process_read(region,cursor,bytes.data,width);
        if !ok {
            width=cast(int)min(cast(u64)4096,last-cursor);
            ok=process_read(region,cursor,bytes.data,width);
        }
        if ok for offset:0..width-pattern.used {
            match:=true;
            for n:0..pattern.used-1 if (bytes[offset+n]&pattern.mask.bytes[n])!=pattern.value.bytes[n] { match=false; break; }
            if match return cursor+cast(u64)offset,true;
        }
        cursor+=min(cast(u64)4096,last-cursor);
    }
    return 0,false;
}

AA_Call :: struct { name:string; args:[4]string; count:int; }
aa_call :: (text:string)->AA_Call,bool {
    result:AA_Call;
    open:=0;
    while open<text.count && text[open]!=40 open+=1;
    if open==text.count || text[text.count-1]!=41 return result,false;
    result.name=aa_lower(trim_space(slice(text,0,open)));
    start:=open+1; quoted:=false; nested:=0;
    for index:open+1..text.count-1 {
        if text[index]==34 quoted=!quoted;
        if !quoted && index<text.count-1 {
            if text[index]==40 nested+=1;
            if text[index]==41 nested-=1;
        }
        if (text[index]==44 && !quoted && nested==0) || index==text.count-1 {
        if result.count==4 return result,false;
        result.args[result.count]=trim_space(slice(text,start,index-start)); result.count+=1; start=index+1;
        }
    }
    return result,true;
}

aa_build :: (engine:*AA_Engine,work:*AA_Session,region:*Region,source:string,enable:bool)->string {
    // Two passes give forward labels fixed addresses before any patch is applied.
    // Allocations made during preparation are released if preparation fails.
    for pass:0..1 {
        cursor:u64; section:=true; has_sections:=false; line_number:=0; position:=0; comment_depth:=0;
        while position<source.count {
            end:=position;
            while end<source.count && source[end]!=10 end+=1;
            line:=trim_space(slice(source,position,end-position)); position=end+1; line_number+=1;
            line=aa_strip_comments(line,*comment_depth);
            lower:=aa_lower(line);
            if lower=="[enable]" { section=enable; has_sections=true; continue; }
            if lower=="[disable]" { section=!enable; has_sections=true; continue; }
            if !section || line=="" continue;
            if !enable && !has_sections continue;
            issue:="";
            if lower=="{$strict}" { work.strict=true; continue; }
            head,is_directive:=aa_call(line);
            if !is_directive || head.name!="define" {
                expanded,problem:=aa_expand_macros(work,line);
                if problem!="" return tprint("AA line %: %",line_number,problem);
                line=trim_space(expanded);
                if line=="" continue;
            }
            call,is_call:=aa_call(line);
            if is_call {
                if call.name=="alloc" || call.name=="allocnx" {
                    if call.count<2 || call.count>3 return tprint("AA line %: alloc expects name, size, optional near address",line_number);
                    if pass==0 {
                        size,ok:=aa_number(call.args[1]);
                        if !ok || size==0 || size>0x4000000 return tprint("AA line %: invalid allocation size",line_number);
                        near:u64;
                        if call.count==3 {
                            near,ok=aa_address(engine,work,region,call.args[2]);
                            if !ok return tprint("AA line %: unknown near address",line_number);
                        }
                        protect:u32=ifx call.name=="allocnx" then 4 else 0x40;
                        address:*void;
                        if near!=0 {
                            anchor:=near&~cast(u64)0xffff;
                            for step:0..32767 {
                                delta:=cast(u64)step*0x10000;
                                if anchor<=0x7fffffffffffffff-delta address=AA_VirtualAllocEx(region.process,cast(*void)(anchor+delta),size,0x3000,protect);
                                if address==null && delta<=anchor address=AA_VirtualAllocEx(region.process,cast(*void)(anchor-delta),size,0x3000,protect);
                                if address!=null break;
                            }
                        } else address=AA_VirtualAllocEx(region.process,null,size,0x3000,protect);
                        if address==null return tprint("AA line %: remote allocation failed",line_number);
                        issue=aa_put_symbol(work,call.args[0],cast(u64)address,size);
                        if issue!="" AA_VirtualFreeEx(region.process,address,0,0x8000);
                    }
                } else if call.name=="loadlibrary" {
                    if !enable || call.count!=1 return "loadLibrary requires one path in ENABLE";
                    if pass==1 {
                        path:=unquote(call.args[0]);
                        if path.count<3 || path.count>32760 || path[1]!=58 || !is_utf8(path) return "loadLibrary requires an absolute UTF-8 DLL path";
                        loader,ok:=aa_remote_export(region,"kernel32.dll","LoadLibraryW");
                        if !ok return "could not resolve target LoadLibraryW";
                        wide:=native_wide(path); count:=0; while wide[count]!=0 count+=1;
                        size:=cast(u64)((count+1)*2);
                        memory:=AA_VirtualAllocEx(region.process,null,size,0x3000,4);
                        if memory==null return "could not allocate DLL path";
                        name:=tprint("@dllpath%",work.symbols.count);
                        issue=aa_put_symbol(work,name,cast(u64)memory,size);
                        if issue!="" { AA_VirtualFreeEx(region.process,memory,0,0x8000); return issue; }
                        data:=NewArray(cast(int)size,u8); memcpy(data.data,wide,cast(int)size);
                        array_add(*work.patches,.{address=cast(u64)memory,bytes=data});
                        issue=aa_put_symbol(work,tprint("@loader%",work.symbols.count),loader);
                        if issue!="" return issue;
                        symbol:=*work.symbols[work.symbols.count-1];
                        symbol.thread=true; symbol.wait=true; symbol.parameter=cast(u64)memory; symbol.library=copy_string(path);
                    }
                } else if call.name=="readmem" {
                    if call.count!=2 || cursor==0 return "readMem requires source, size and a destination label";
                    size,valid:=aa_number(call.args[1]);
                    if !valid || size==0 || size>MAX_VALUE_BYTES || cursor>0xffffffffffffffff-size return "invalid readMem size";
                    if pass==1 {
                        address,ok:=aa_address(engine,work,region,call.args[0]);
                        data:=NewArray(cast(int)size,u8);
                        if !ok || !process_read(region,address,data.data,cast(int)size) { free(data.data); return "readMem source is unreadable"; }
                        array_add(*work.patches,.{address=cursor,bytes=data});
                    }
                    cursor+=size;
                } else if call.name=="define" {
                    if call.count!=2 return "define expects name and address expression";
                    if pass==0 {
                        value,ok:=aa_address(engine,work,region,call.args[1]);
                        if ok issue=aa_put_symbol(work,call.args[0],value);
                        else issue=aa_set_macro(work,call.args[0],call.args[1]);
                    }
                } else if call.name=="label" {
                    if call.count!=1 return "label expects one name";
                    if pass==0 && aa_find(work,call.args[0])==null issue=aa_put_symbol(work,call.args[0],0);
                } else if call.name=="registersymbol" || call.name=="unregistersymbol" {
                    if call.count!=1 return "symbol registration expects one name";
                    if pass==1 {
                        symbol:=aa_find(work,call.args[0]);
                        if symbol==null return tprint("AA line %: unknown symbol %",line_number,call.args[0]);
                        symbol.registered=call.name=="registersymbol";
                    }
                } else if call.name=="dealloc" {
                    if enable || call.count!=1 || aa_find(work,call.args[0])==null return "dealloc requires a known allocation in DISABLE";
                } else if call.name=="assert" || call.name=="aobscanregion" || call.name=="aobscanmodule" || call.name=="aobscan" {
                    if call.name=="assert" {
                        if call.count!=2 return "assert expects address and byte pattern";
                        if pass==1 {
                            address,ok:=aa_address(engine,work,region,call.args[0]);
                            pattern,valid:=aa_pattern(call.args[1],work); bytes:Value_Buffer;
                            if !ok || !valid || !process_read(region,address,bytes.bytes.data,pattern.used) return "assert could not read its address/pattern";
                            for n:0..pattern.used-1 if (bytes.bytes[n]&pattern.mask.bytes[n])!=pattern.value.bytes[n] return tprint("AA line %: assertion failed",line_number);
                        }
                    } else {
                        if call.name=="aobscanregion" && call.count!=4 return "aobscanregion expects name, first, last, pattern";
                        if call.name=="aobscanmodule" && call.count!=3 return "aobscanmodule expects name, module, pattern";
                        if call.name=="aobscan" && call.count!=2 return "aobscan expects name, pattern";
                        if pass==0 {
                            first,last:u64; ok,valid:=true,true;
                            pattern_text:=call.args[call.count-1];
                            if call.name=="aobscanregion" {
                                first,ok=aa_address(engine,work,region,call.args[1]); last,valid=aa_address(engine,work,region,call.args[2]);
                            } else if call.name=="aobscanmodule" {
                                size:u64; first,size,ok=process_module_span(region,unquote(call.args[1])); last=first+size;
                            }
                            pattern,parsed:=aa_pattern(pattern_text,work);
                            if !ok || !valid || !parsed return "invalid AOB range or pattern";
                            address:u64; found:bool;
                            if call.name=="aobscan" address,found=aa_scan_process(region,*pattern);
                            else address,found=aa_scan_region(region,first,last,*pattern);
                            if !found return tprint("AA line %: AOB pattern not found",line_number);
                            issue=aa_put_symbol(work,call.args[0],address);
                        }
                    }
                } else if call.name=="createthread" || call.name=="createthreadandwait" {
                    if call.count!=1 return "thread command expects one entry-point address";
                    if !enable return "thread creation in DISABLE is not implemented";
                    if pass==1 {
                        address,ok:=aa_address(engine,work,region,call.args[0]);
                        if !ok || address==0 return "unknown thread entry point";
                        // Entries are queued as symbols; start only after all patches commit.
                        issue=aa_put_symbol(work,tprint("@thread%",work.symbols.count),address);
                        symbol:=*work.symbols[work.symbols.count-1]; symbol.thread=true; symbol.wait=call.name=="createthreadandwait";
                    }
                } else return tprint("AA line %: unsupported directive %",line_number,call.name);
            } else if line[line.count-1]==58 {
                name:=trim_space(slice(line,0,line.count-1));
                symbol:=aa_find(work,name);
                if symbol!=null && symbol.size==0 && symbol.address==0 { symbol.address=cursor; }
                else {
                    address,ok:=aa_address(engine,work,region,name);
                    if ok cursor=address;
                    else if pass==0 && cursor!=0 && !work.strict issue=aa_put_symbol(work,name,cursor);
                    else return tprint("AA line %: unknown address/label %",line_number,name);
                }
            } else {
                if cursor==0 return tprint("AA line %: instruction needs an address label",line_number);
                if cursor>0x7fffffffffffffff-MAX_VALUE_BYTES return "instruction address is outside native user address space";
                rest:=line; instruction:=aa_lower(word(*rest));
                bytes:Value_Buffer; count:=0;
                if instruction=="db" || instruction=="dd" || instruction=="dq" {
                    width:=ifx instruction=="db" then 1 else ifx instruction=="dd" then 4 else 8;
                    offset:=0; bracket:=0; quoted:=false; start:=0;
                    while offset<=rest.count {
                        boundary:=offset==rest.count;
                        if !boundary {
                            c:=rest[offset];
                            if c==34 quoted=!quoted;
                            if !quoted { if c==91 bracket+=1; if c==93 bracket-=1; }
                            boundary=!quoted && bracket==0 && (c==44 || (width==1 && (c==32 || c==9)));
                        }
                        if boundary {
                            text:=trim_space(slice(rest,start,offset-start));
                            if text!="" {
                                value,ok:=aa_address(engine,work,region,text);
                                if !ok && pass==1 return tprint("AA line %: unknown data expression %",line_number,text);
                                if count+width>MAX_VALUE_BYTES || (width<8 && value>((cast(u64)1)<<(width*8))-1) return "data initializer exceeds its width or 512-byte limit";
                                write_le(bytes.bytes.data+count,width,value); count+=width;
                            }
                            start=offset+1;
                        }
                        offset+=1;
                    }
                    if bracket!=0 || quoted return "unbalanced data expression";
                } else if instruction=="ret" && rest=="" { bytes.bytes[0]=0xc3; count=1; }
                else if instruction=="nop" {
                    repetitions:u64=1; ok:=true;
                    if rest!="" repetitions,ok=aa_number(rest);
                    if !ok || repetitions==0 || repetitions>MAX_VALUE_BYTES return "invalid nop count";
                    count=cast(int)repetitions; for 0..count-1 bytes.bytes[it]=0x90;
                } else if instruction=="xor" && aa_lower(rest)=="eax,eax" { bytes.bytes[0]=0x31; bytes.bytes[1]=0xc0; count=2; }
                else if instruction=="jmp" || instruction=="call" {
                    address,ok:=aa_address(engine,work,region,rest);
                    if address>0x7fffffffffffffff return "branch destination is outside native user address space";
                    delta:=cast,no_check(s64)address-cast(s64)cursor-5;
                    if pass==1 && (!ok || delta< -2147483648 || delta>2147483647) return "relative branch is unresolved or outside rel32 range";
                    bytes.bytes[0]=ifx instruction=="jmp" then 0xe9 else 0xe8;
                    write_le(bytes.bytes.data+1,4,cast,no_check(u64)delta&0xffffffff); count=5;
                } else {
                    count,issue=aa_encode_instruction(engine,work,region,line,cursor,pass,*bytes);
                    if issue!="" return tprint("AA line %: %",line_number,issue);
                }
                if count==0 || cursor>0xffffffffffffffff-cast(u64)count return "empty or overflowing instruction";
                if pass==1 {
                    data:=NewArray(count,u8); memcpy(data.data,bytes.bytes.data,count);
                    array_add(*work.patches,.{address=cursor,bytes=data});
                }
                cursor+=cast(u64)count;
            }
            if issue!="" return tprint("AA line %: %",line_number,issue);
        }
        if comment_depth!=0 return "unterminated AA block comment";
    }
    return "";
}

aa_enable :: (engine:*AA_Engine,region:*Region,id:u64,source:string)->string {
    if !process_online(region) return "Auto Assembler requires an attached native process";
    if region.pointer_width!=8 return "Auto Assembler currently requires a 64-bit target";
    for engine.sessions if it.id==id return "script is already enabled";
    work:=AA_Session.{id=id}; committed:=false;
    defer if !committed aa_dispose(*work,region);
    expanded,issue:=aa_expand_lua(engine,region,source,true);
    if issue!="" return issue;
    issue=aa_build(engine,*work,region,expanded,true);
    if issue!="" return issue;
    written:=0;
    for *patch:work.patches {
        patch.original=NewArray(patch.bytes.count,u8);
        if !process_read(region,patch.address,patch.original.data,patch.original.count) { issue="cannot read patch destination"; break; }
        // Include the current patch in rollback even if a partial write fails.
        written+=1;
        if !aa_patch_write(region,patch.address,patch.bytes.data,patch.bytes.count) { issue="cannot apply/protect patch"; break; }
    }
    if issue!="" {
        while written>0 { written-=1; patch:=work.patches[written];
            if !aa_patch_write(region,patch.address,patch.original.data,patch.original.count) report("Warning: AA rollback failed at %.\n",show_address(patch.address),to_standard_error=true);
        }
        return issue;
    }
    committed=true;
    array_add(*engine.sessions,work);
    session:=*engine.sessions[engine.sessions.count-1];
    for symbol:session.symbols if symbol.thread {
        thread:=AA_CreateRemoteThread(region.process,null,0,cast(*void)symbol.address,cast(*void)symbol.parameter,0,null);
        if thread==null return "patches enabled, but thread creation failed; disable the script to release them";
        array_add(*session.threads,thread);
        if symbol.wait && W.WaitForSingleObject(thread,5000)!=W.WAIT_OBJECT_0 return "script remains enabled: injected thread has not completed within five seconds";
        if symbol.library!="" {
            _,loaded:=process_module_base(region,symbol.library);
            if !loaded return "script remains enabled: LoadLibraryW did not load the requested DLL";
        }
    }
    return "";
}

aa_disable :: (engine:*AA_Engine,region:*Region,id:u64,source:string)->string {
    native_collect(engine,region);
    if engine.native.calls.count>0 return "a native call may still use script allocations; wait and use native-collect before disabling";
    for *session:engine.sessions if session.id==id {
        if aa_running(session) return "injected thread is still running; allocations cannot be freed";
        // DISABLE resolves the enabled session's local symbols but owns no allocations.
        work:AA_Session; work.strict=session.strict;
        for symbol:session.symbols array_add(*work.symbols,.{name=copy_string(symbol.name),address=symbol.address});
        for macro:session.macros array_add(*work.macros,.{name=copy_string(macro.name),replacement=copy_string(macro.replacement)});
        defer aa_dispose(*work,region);
        expanded,issue:=aa_expand_lua(engine,region,source,false);
        if issue!="" return issue;
        issue=aa_build(engine,*work,region,expanded,false);
        if issue!="" return issue;
        // Embedded Lua can enable another script and grow the sessions array.
        // Reacquire by identity; never dereference the pre-expansion pointer.
        current:*AA_Session; current_index:= -1;
        for *candidate:engine.sessions if candidate.id==id { current=candidate; current_index=it_index; break; }
        if current==null return "script was disabled by embedded Lua before DISABLE completed";
        if aa_running(current) return "an injected thread started during DISABLE";
        written:=0;
        for *patch:work.patches {
            patch.original=NewArray(patch.bytes.count,u8);
            if !process_read(region,patch.address,patch.original.data,patch.original.count) { issue="cannot read DISABLE destination"; break; }
            written+=1;
            if !aa_patch_write(region,patch.address,patch.bytes.data,patch.bytes.count) { issue="DISABLE write failed"; break; }
        }
        if issue!="" {
            while written>0 { written-=1; patch:=work.patches[written]; aa_patch_write(region,patch.address,patch.original.data,patch.original.count); }
            return issue;
        }
        aa_dispose(current,region);
        array_ordered_remove_by_index(*engine.sessions,current_index);
        return "";
    }
    return "script is not enabled";
}

#scope_file
aa_remote_export :: (region:*Region,module:string,name:string)->u64,bool {
    local_module:=W.GetModuleHandleW(native_wide(module));
    if local_module==null return 0,false;
    address:=AA_GetProcAddress(local_module,tprint("%\0",name).data);
    if address==null return 0,false;
    actual_module:W.HANDLE;
    if AA_GetModuleHandleExW(6,cast(*u16)address,*actual_module)==0 return 0,false;
    wide:[32768]u16;
    length:=AA_GetModuleFileNameW(actual_module,wide.data,wide.count);
    if length==0 || length>=wide.count return 0,false;
    path,ok:=wide_to_utf8(wide.data,length);
    if !ok return 0,false;
    first:=0; for path if it==92 || it==47 first=it_index+1;
    remote,found:=process_module_base(region,slice(path,first,path.count-first));
    if !found || cast(u64)address<cast(u64)actual_module return 0,false;
    offset:=cast(u64)address-cast(u64)actual_module;
    if remote>0xffffffffffffffff-offset return 0,false;
    return remote+offset,true;
}
AA_Memory_Info :: struct {
    base:*void; allocation:*void; allocation_protect:u32; alignment:u32;
    size:u64; state:u32; protect:u32; kind:u32; alignment2:u32;
}
aa_scan_process :: (region:*Region,pattern:*Value_Input)->u64,bool {
    cursor:u64;
    while cursor<0x7FFFFFFF0000 {
        info:AA_Memory_Info;
        if AA_VirtualQueryEx(region.process,cast(*void)cursor,*info,size_of(AA_Memory_Info))==0 break;
        first:=cast(u64)info.base;
        if info.size==0 || first>0xffffffffffffffff-info.size break;
        last:=first+info.size;
        if last<=cursor break;
        if info.state==0x1000 && (info.protect&0x101)==0 {
            at:=first;
            while at<last {
                limit:=at+min(last-at,cast(u64)0x40000000);
                address,found:=aa_scan_region(region,at,limit,pattern);
                if found return address,true;
                if limit==last break;
                at=limit-cast(u64)(pattern.used-1);
            }
        }
        cursor=last;
    }
    return 0,false;
}
aa_kernel :: #system_library "kernel32";
AA_GetProcAddress :: (module:W.HANDLE,name:*u8)->*void #foreign aa_kernel "GetProcAddress";
AA_GetModuleHandleExW :: (flags:u32,address:*u16,module:*W.HANDLE)->s32 #foreign aa_kernel "GetModuleHandleExW";
AA_GetModuleFileNameW :: (module:W.HANDLE,path:*u16,count:u32)->u32 #foreign aa_kernel "GetModuleFileNameW";
AA_VirtualQueryEx :: (process:W.HANDLE,address:*void,info:*AA_Memory_Info,size:u64)->u64 #foreign aa_kernel "VirtualQueryEx";
AA_VirtualAllocEx :: (process:W.HANDLE,address:*void,size:u64,kind:u32,protect:u32)->*void #foreign aa_kernel "VirtualAllocEx";
AA_VirtualFreeEx :: (process:W.HANDLE,address:*void,size:u64,kind:u32)->s32 #foreign aa_kernel "VirtualFreeEx";
AA_VirtualProtectEx :: (process:W.HANDLE,address:*void,size:u64,protect:u32,old:*u32)->s32 #foreign aa_kernel "VirtualProtectEx";
AA_FlushInstructionCache :: (process:W.HANDLE,address:*void,size:u64)->s32 #foreign aa_kernel "FlushInstructionCache";
AA_CreateRemoteThread :: (process:W.HANDLE,attributes:*void,stack:u64,start:*void,parameter:*void,flags:u32,id:*u32)->W.HANDLE #foreign aa_kernel "CreateRemoteThread";
