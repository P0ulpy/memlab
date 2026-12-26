#load "../tools/hash.jai";
P :: #import "Process";
S :: #import "String";
R :: #import "Extensions/Regex";
test_inspector:string;
test_root:string;
TEST_TABLE :: "real-tables/eldenring_all-in-one_Hexinton-v8.0.4.CT";
test_require :: (ok:bool,message:string,loc:=#caller_location) {
    if !ok { print("FAIL %:%: %\n",loc.fully_pathed_filename,loc.line_number,message,to_standard_error=true); exit(1); }
}
test_replace :: (text:string,from:string,to:string)->string {
    builder:String_Builder; defer reset(*builder); at:=0;
    while at<text.count {
        if at+from.count<=text.count && slice(text,at,from.count)==from { append(*builder,to); at+=from.count; }
        else { append(*builder,text[at]); at+=1; }
    }
    return builder_to_string(*builder,,temp);
}
test_xml_escape :: (builder:*String_Builder,text:string) {
    for text {
        if it==38 append(builder,"&amp;"); else if it==60 append(builder,"&lt;"); else if it==62 append(builder,"&gt;");
        else if it==34 append(builder,"&quot;"); else append(builder,it);
    }
}
test_absolute :: (path:string)->string {
    result,ok:=F.get_absolute_path(path); test_require(ok,tprint("resolve %",path)); defer free(result); return test_temp_copy(result);
}
test_file :: (name:string,content:string)->string {
    path:=tprint(".build/test-%-%",Test_PID(),name);
    test_require(F.write_entire_file(path,content),tprint("write %",path)); return path;
}
test_read :: (path:string)->string {
    bytes,ok:=F.read_entire_file(path); test_require(ok,tprint("read %",path)); defer free(bytes); return test_temp_copy(bytes);
}
test_temp_copy :: (text:string)->string {
    result:=talloc_string(text.count); if text.count>0 memcpy(result.data,text.data,text.count); return result;
}
test_exec :: (args:[]string)->bool {
    result,output,error,timed:=P.run_command(..args,capture_and_return_output=true,timeout_ms=60000);
    defer free(output); defer free(error);
    if output!="" print("%",output); if error!="" print("%",error,to_standard_error=true);
    return !timed && result.type==.EXITED && result.exit_code==0;
}
Test_Child :: struct { process:P.Process; pending:String_Builder; errors:String_Builder; }
test_start :: (child:*Test_Child,args:[]string) {
    test_require(P.create_process(*child.process,..args,capture_and_return_output=true),tprint("start %",args[0]));
}
test_line :: (child:*Test_Child,timeout:int=10000)->string {
    deadline:=Test_Tick()+cast(u64)timeout;
    while Test_Tick()<deadline {
        text:=builder_to_string(*child.pending,,temp);
        for text if it==10 {
            line:=trim_space(slice(text,0,it_index)); rest:=copy_string(slice(text,it_index+1,text.count-it_index-1));
            reset(*child.pending); append(*child.pending,rest); free(rest); return line;
        }
        output:[4096]u8; errors:[4096]u8;
        ok,n,e:=P.read_from_process(*child.process,output,errors,50);
        if n>0 append(*child.pending,string.{count=n,data=output.data});
        if e>0 { append(*child.errors,string.{count=e,data=errors.data}); print("%",string.{count=e,data=errors.data},to_standard_error=true); }
        if !ok break;
    }
    test_require(false,"child EOF/timeout"); return "";
}
test_send :: (child:*Test_Child,line:string) {
    data:=tprint("%\n",line); ok,n:=P.write_to_process(*child.process,cast([]u8)data); test_require(ok && n==data.count,"child stdin write");
}
test_command :: (child:*Test_Child,line:string,expected:string)->string {
    test_send(child,line); actual:=test_line(child);
    re,ok,error:=R.compile(expected,.{case_insensitive=true}); test_require(ok,error.message); defer R.free_regex(*re);
    test_require(R.is_match(*re,actual),tprint("command [%] expected /%/ got [%]",line,expected,actual)); return actual;
}
test_expect :: (child:*Test_Child,expected:string) {
    actual:=test_line(child); re,ok,error:=R.compile(expected,.{case_insensitive=true}); test_require(ok,error.message); defer R.free_regex(*re);
    test_require(R.is_match(*re,actual),tprint("expected /%/ got [%]",expected,actual));
}
test_wait :: (child:*Test_Child,command:string,expected:string) {
    re,ok,error:=R.compile(expected,.{case_insensitive=true}); test_require(ok,error.message); defer R.free_regex(*re);
    for 0..100 { test_send(child,command); line:=test_line(child); if R.is_match(*re,line) return; W.Sleep(25); }
    test_require(false,tprint("wait for %",expected));
}
test_close :: (child:*Test_Child) {
    // Closing a Process job also terminates descendants if a test failed.
    P.kill_process(*child.process); P.get_process_result(*child.process,1000);
    P.deinit(*child.process); reset(*child.pending); reset(*child.errors);
}
test_runtime_paths :: ()->[]string {
    paths:[..]string;
    optional:="C:/Program Files/Neovim/bin/lua51.dll";
    file,ok:=F.file_open(optional); if ok { F.file_close(*file); array_add(*paths,optional); }
    else print("SKIP optional Lua 5.1 runtime (not installed).\n");
    array_add(*paths,test_absolute("bin/lua53.dll"));
    return .{count=paths.count,data=paths.data};
}
test_app_open :: (app:*Inspector,path:string="",token:string="") {
    T.init(*app.gate);
    if token!="" test_require(attach(app,token),"attach published target");
    if path!="" test_require(open_table(app,path,true)=="","append original table");
}
test_app_close :: (app:*Inspector) {
    lua_close_runtime(*app.lua); aa_shutdown(*app.assembler,*app.region); region_close(*app.region);
    watch_deinit(*app.watches); scan_clear(*app.scan); free_table_scripts(*app.scripts); free_table_assessment(*app.table_entries);
    table_sources_clear(app); free(app.table_path); T.destroy(*app.gate);
}
test_lua :: (app:*Inspector,path:string,source:string) {
    if app.lua.state==null { app.lua.owner=app; test_require(lua_open(*app.lua,path)=="","append trusted Lua"); app.assembler.lua=*app.lua; }
    issue:=lua_execute(*app.lua,*app.region,source,*app.assembler); test_require(issue=="",issue);
}
#scope_module
tk :: #system_library "kernel32";
Test_PID :: ()->u32 #foreign tk "GetCurrentProcessId";
Test_Tick :: ()->u64 #foreign tk "GetTickCount64";
Test_SystemDirectory :: (buffer:*u16,size:u32)->u32 #foreign tk "GetSystemDirectoryW";
