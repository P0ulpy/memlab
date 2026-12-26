test_native_calls :: () {
    target:Test_Child; test_start(*target,string.["bin/aa-target.exe"]); defer test_close(*target);
    words:=test_line(*target); word(*words); pid:=word(*words); test_require(pid!="","owned target PID");
    rest:=test_command(*target,"functions","^FUNCTIONS SUM="); word(*rest);
    source:=TEST_NATIVE;
    // Replace longer names first: $sum is a prefix of $sum16.
    keys,values:[..]string; defer array_free(keys); defer array_free(values);
    while rest!="" { pair:=word(*rest); at:=0; while at<pair.count && pair[at]!=61 at+=1; test_require(at<pair.count,"function address"); array_add(*keys,aa_lower(slice(pair,0,at))); array_add(*values,slice(pair,at+1,pair.count-at-1)); }
    index:=keys.count; while index>0 { index-=1; source=test_replace(source,tprint("$%",keys[index]),values[index]); }
    ini:=test_absolute(tprint(".build/native-profile-%.ini",Test_PID())); defer F.file_delete(ini); source=test_replace(source,"$ini",ini);
    app:Inspector; test_app_open(*app); defer test_app_close(*app);
    test_require(run_command(*app,"attach-pid",pid)=="","native PID attachment");
    test_lua(*app,test_absolute("bin/lua53.dll"),source);
    native_collect(*app.assembler,*app.region); test_require(app.assembler.native.calls.count==0,"completed async calls collected");
}
test_assembler :: () {
    target:Test_Child; test_start(*target,string.["bin/aa-target.exe"]); defer test_close(*target);
    rest:=test_line(*target); word(*rest); pid:=word(*rest); word(*rest); address:=word(*rest);
    source:=test_replace(TEST_ASSEMBLER,"$address",address); source=test_replace(source,"$dllPath",test_absolute("bin/aa-fixture.dll"));
    builder:String_Builder; defer reset(*builder);
    append(*builder,"<CheatTable><CheatEntries><CheatEntry><ID>99</ID><Description>Fixture group</Description><GroupHeader>1</GroupHeader><Options moHideChildren=\"1\" moActivateChildrenAsWell=\"1\" moDeactivateChildrenAsWell=\"1\"/><CheatEntries><CheatEntry><ID>1</ID><Description>Native thread</Description><VariableType>Auto Assembler Script</VariableType><AssemblerScript>");
    test_xml_escape(*builder,source);
    append(*builder,"</AssemblerScript></CheatEntry><CheatEntry><Description>Allocated data</Description><VariableType>Byte</VariableType><Address>code+100</Address></CheatEntry></CheatEntries></CheatEntry></CheatEntries><LuaScript>");
    test_xml_escape(*builder,TEST_ASSEMBLER_LUA); append(*builder,"</LuaScript></CheatTable>");
    table_path:=test_file("aa.CT",builder_to_string(*builder,,temp)); defer F.file_delete(table_path);
    app:Inspector; test_app_open(*app); defer test_app_close(*app);
    test_require(run_command(*app,"attach-pid",pid)=="" && open_table(*app,table_path,true)=="","native table");
    app.lua.owner=*app; test_require(lua_open(*app.lua,test_absolute("bin/lua53.dll"))=="","native runtime"); app.assembler.lua=*app.lua;
    test_require(run_command(*app,"enable-script","2")=="","AA enable"); test_command(*target,"show","^value=777$");
    test_lua(*app,test_absolute("bin/lua53.dll"),TEST_ASSEMBLER_LUA);
    test_require(run_command(*app,"disable-script","2")=="","AA disable"); test_command(*target,"show","^value=123$");
    test_require(test_exec(string.[test_inspector,"--gui-table-test",table_path,tprint("pid:%",pid),test_absolute("bin/lua53.dll")]),"native GUI enable/disable");
    for failure:string.["[ENABLE]\nnotAnOpcode rax,rax\n[DISABLE]","[ENABLE]\nassert(10000,00)\n[DISABLE]"] test_require(aa_enable(*app.assembler,*app.region,99,failure)!="","invalid assembler rejected");
    test_require(open_table(*app,"examples/native-injection.CT",true)=="","owned example");
    test_require(run_command(*app,"enable-script","1")=="","owned example enable"); test_command(*target,"show","^value=777$");
    test_require(run_command(*app,"disable-script","1")=="","owned example disable"); test_command(*target,"show","^value=123$");
}
