#load "full_table.jai";
#load "native_tests.jai";
test_suite :: (name:string) {
    if name=="utilities" {
        for path:test_runtime_paths() {
            app:Inspector; test_app_open(*app); defer test_app_close(*app);
            // Check high version bits against a mandatory Windows resource;
            // there is no .NET or other test-framework dependency.
            wide:[32768]u16; length:=Test_SystemDirectory(wide.data,wide.count);
            test_require(length>0 && length<wide.count,"Windows system directory");
            directory,converted:=wide_to_utf8(wide.data,length); test_require(converted,"system-directory UTF-8");
            prefix:=tprint("TEST_PID=%; TEST_KERNEL=[==[%/kernel32.dll]==]; local v,p=getFileVersion(TEST_KERNEL); assert(v and p and p.major>=6); assert(v==p.major*281474976710656+p.minor*4294967296+p.release*65536+p.build); TEST_VERSION=v; TEST_MAJOR=p.major;\n",Test_PID(),directory);
            test_lua(*app,path,tprint("%\n%",prefix,TEST_UTILITIES));
        }
    } else if name=="scans" {
        for path:test_runtime_paths() {
            child:Test_Child; test_start(*child,string.["standalone-souls/bin/cinder-hollow.exe","--live-test"]); defer test_close(*child);
            token:=test_session(*child); app:Inspector; test_app_open(*app,"",token); defer test_app_close(*app);
            test_lua(*app,path,TEST_SCANS);
        }
    } else if name=="lua-expansion" || name=="gui" {
        for path:test_runtime_paths() {
            if name=="lua-expansion" test_require(test_exec(string.[test_inspector,"--lua-expand-test",path]),"LuaCall regression");
            else test_require(test_exec(string.[test_inspector,"--gui-table-test",".build/gui-lua-check","gui-only",path]),"GUI Lua regression");
        }
    } else if name=="codec" test_codec();
    else if name=="files" test_files();
    else if name=="full-table" test_full_table();
    else if name=="games" test_games();
    else if name=="integration" test_integration();
    else if name=="native-calls" test_native_calls();
    else if name=="assembler" test_assembler();
    else if name=="tasks" test_tasks();
    else if name=="report" test_report();
    else if name=="forms" test_forms();
    else if name=="item-stub" test_item_stub();
    else if name=="item-give" test_item_give();
    else if name=="contract-readonly" test_contract_readonly();
    else if name=="gaps" test_gaps();
    else test_require(false,tprint("unknown Jai suite %",name));
}
test_session :: (child:*Test_Child)->string {
    text:=test_line(child); test_require(text.count==41 && slice(text,0,9)=="Session: ",text); return slice(text,9,32);
}
test_codec :: () {
    table:Loaded_Table; issue:=read_table(TEST_TABLE,*table,offline=true);
    test_require(issue=="",issue); defer free_table_scripts(*table.script_items); defer array_free(table.entries); defer array_free(table.watches);
    for path:test_runtime_paths() {
        app:Inspector; test_app_open(*app); defer test_app_close(*app);
        test_lua(*app,path,TEST_CODEC);
        if !S.contains(path,"lua53") continue;
        count,standard,custom:=0,0,0;
        // Literal strings are extracted as inert data; original functions are
        // loaded but never invoked. The two CE-specific formats remain errors.
        re,ok,error:=R.compile("decodeFunction\\s*\\(\\s*(?:\\[\\[(.*?)\\]\\]|\"([^\"\\r\\n]*)\"|'([^'\\r\\n]*)')\\s*\\)",.{dot_all=true});
        test_require(ok,error.message); defer R.free_regex(*re);
        for script:table.script_items {
            for match:R.find_all(*re,script.source) {
                literal:=match.text; start:=0; while start<literal.count && literal[start]!=40 start+=1; start+=1;
                while start<literal.count && (literal[start]==32 || literal[start]==10 || literal[start]==13) start+=1;
                quoted:=literal[start]!=91; first:=start+(ifx quoted then 1 else 2);
                last:=literal.count-1; while last>first && (literal[last]==41 || literal[last]==32 || literal[last]==10 || literal[last]==13) last-=1;
                blob:=slice(literal,first,last-first-(ifx quoted then 0 else 1));
                compressed,problem:=ce85_decode(blob); test_require(problem=="",problem); defer free(compressed.data);
                bytes,valid,err:=Test_Zlib.inflate_complete(compressed,.ZLIB,MAX_TABLE_BYTES); test_require(valid,err); defer free(bytes.data);
                count+=1;
                if bytes.count>5 && bytes[5]==0 {
                    standard+=1; test_lua(*app,path,tprint("assert(type(decodeFunction([==[%]==]))=='function')",blob));
                } else {
                    custom+=1; test_lua(*app,path,tprint("local ok,e=pcall(decodeFunction,[==[%]==]); assert(not ok and tostring(e):find('CE-specific bytecode format',1,true))",blob));
                }
            }
        }
        test_require(count==10 && standard==8 && custom==2,tprint("encoded payload counts %, %, %",count,standard,custom));
    }
}
test_files :: () {
    own:="MemLab embedded\0file\n";
    packed:=Test_Zlib.deflate(cast([]u8)own,.RAW); defer free(packed.data);
    hex:String_Builder; defer reset(*hex); for packed print(*hex,"%",formatInt(it,16,2));
    helper:=test_file("files.CT",tprint("<CheatTable><Files><File Name=\"own.bin\">%</File></Files></CheatTable>",builder_to_string(*hex,,temp)));
    defer F.file_delete(helper);
    original:=test_read(TEST_TABLE); bytes,found,problem:=table_file_payload(original,"File");
    test_require(found && problem=="" && bytes.count==60928,"original embedded file"); defer free(bytes.data);
    test_require(tools_hash(cast(string)bytes)=="13a1c8b7fd5d5c084a616402a5b0379217f28bdeb748e2973965c1c7834f6667","independent original attachment SHA256 oracle");
    for path:test_runtime_paths() {
        app:Inspector; test_app_open(*app,helper); defer test_app_close(*app);
        test_require(open_table(*app,TEST_TABLE,false)=="","append original source");
        export_path:=test_absolute(tprint(".build/test-%-own.bin",Test_PID())); defer F.file_delete(export_path);
        test_lua(*app,path,tprint(#string LUA
assert(findTableFile('not_present_991.bin')==nil)
local own=assert(findTableFile('own.bin')); assert(type(own)=='userdata' and own.Name=='own.bin')
local s=own.getData(); assert(s.Size==21 and s.readByte()==77 and s.Position==1); s.Position=0
own.saveToFile([==[%]==])
oldFile=assert(findTableFile('File')); assert(oldFile.Stream.Size==60928)
local first=oldFile.Stream.read(16); assert(#first==16)
assert(findTableFile('File')==oldFile and oldFile.Stream.Position==0)
oldFile.Stream.Position=oldFile.Stream.Size; assert(not pcall(oldFile.Stream.readByte))
assert(not pcall(function() oldFile.Stream.Position=-1 end))
LUA,export_path));
        test_require(test_read(export_path)==own,"legacy file export bytes");
        empty:=test_file("empty.CT","<CheatTable/>"); defer F.file_delete(empty);
        test_require(open_table(*app,empty,true)=="","replace table");
        test_lua(*app,path,"assert(not pcall(function() return oldFile.Stream.Size end)); assert(findTableFile('File')==nil)");
    }
}
test_tasks :: () {
    for arguments:string.["help","inject --dry-run","test safe --dry-run"] {
        args:=P.break_command_into_strings(arguments); defer array_free(args);
        all:[..]string; defer array_free(all); array_add(*all,"bin/memlab-tasks.exe"); for args array_add(*all,it);
        result,output,error,timed:=P.run_command(..all,capture_and_return_output=true,timeout_ms=10000);
        defer free(output); defer free(error); test_require(!timed && result.exit_code==0,"task plan");
        if arguments=="inject --dry-run" test_require(S.contains(output,"native-calls") && S.contains(output,"assembler"),"both live suites selected");
        if arguments=="test safe --dry-run" test_require(!S.contains(output,"native-calls") && !S.contains(output,"[assembler]") && !S.contains(output,"[item-give]"),"safe suite never injects");
    }
    result,_,_,_:=P.run_command("bin/memlab-tasks.exe","nonsense",capture_and_return_output=true);
    test_require(result.exit_code==2,"unknown commands rejected");
    root:=tprint(".build/tasks path %",Test_PID()); bin:=tprint("%/bin",root);
    test_require(F.make_directory_if_it_does_not_exist(bin,true),"portable path with spaces");
    runner:=tprint("%/memlab-tasks.exe",bin); executable:=tprint("%/memlab.exe",bin);
    test_require(F.write_entire_file(runner,test_read("bin/memlab-tasks.exe")) && F.write_entire_file(executable,test_read(test_inspector)),"copy portable binaries");
    defer { F.file_delete(runner); F.file_delete(executable); F.delete_directory(bin); F.delete_directory(root); }
    result,_,_,_ = P.run_command(test_absolute(runner),"inject","--dry-run",working_directory="C:/Windows",capture_and_return_output=true);
    test_require(result.exit_code==0,"portable runner resolves own root");
    result,_,_,_ = P.run_command(test_absolute(runner),"cli","memlab_missing_session_991",capture_and_return_output=true);
    test_require(result.exit_code==1,"child failure propagated");
    result,_,_,_ = P.run_command("bin/memlab-tasks.exe","build","name=../escape",capture_and_return_output=true);
    test_require(result.exit_code==2,"unsafe basename rejected");
    result,_,_,_ = P.run_command("bin/memlab-tasks.exe","test","fixture",capture_and_return_output=true);
    test_require(result.exit_code==2,"retired duel task is not registered");
    app:Inspector; test_app_open(*app); defer test_app_close(*app);
    for retired:string.["open-duel-fixture","inspect-table","load"] test_require(run_command(*app,retired,"unused.CT")!="","retired table entry points reject use");
}
#scope_file
Test_Zlib :: #import "Extensions/Deflate";
