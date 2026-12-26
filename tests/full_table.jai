#load "integration_steps.jai";
test_record :: (app:*Inspector,id:string)->*Table_Entry_Report {
    for *entry:app.table_entries if entry.source_id==id return entry;
    test_require(false,tprint("missing record %",id)); return null;
}
test_set :: (app:*Inspector,id:string,value:string) {
    entry:=test_record(app,id); issue:=record_set_value(app,entry.ordinal-1,value);
    test_require(issue=="",tprint("record %: %",id,issue));
}
test_full_table :: () {
    before:=test_read(TEST_TABLE);
    for mode:string.["--combat-test","--scene-test","--render-test"] test_require(test_exec(string.["standalone-souls/bin/cinder-hollow.exe",mode]),mode);
    game:Test_Child; test_start(*game,string.["standalone-souls/bin/cinder-hollow.exe","--live-test"]); defer test_close(*game);
    token:=test_session(*game);
    test_require(test_exec(string.[test_inspector,"--gui-table-test",TEST_TABLE,token]),"original table GUI and 25802-node stress");
    app:Inspector; test_app_open(*app,TEST_TABLE,token); defer test_app_close(*app);
    test_require(app.table_entries.count==12901 && app.watches.items.count==681,"original record counts");
    hp_watch:=test_record(*app,"1337192613").watch_id;
    test_set(*app,"1337191982","Traveler");
    ids:=string.["1337192612","1337193300","1337193301","1337193302","1337193303","1337317243","1337192037","1337192041","1337192613","1337192614","1337192615","1337193290","1337193294","1337193297"];
    values:=string.["42","20","15","17","25","7","5000","6000","314","22","65","400","50","150"];
    for ids test_set(*app,it,values[it_index]);
    output:=test_command(*game,"show","Name=Traveler Level=42 Vigor=20 Mind=15 Endurance=17 Strength=25 Deaths=7");
    test_require(S.contains(output,"HP=314 FP=22 Stamina=65"),"game observes original table writes");
    face:=test_record(*app,"1337193262"); test_require(face.offsets=="754,08","264-byte original offsets");
    bytes:String_Builder; defer reset(*bytes); append(*bytes,"A5"); for 1..262 append(*bytes," 00"); append(*bytes," 5A");
    test_set(*app,"1337193262",builder_to_string(*bytes,,temp));
    memory:Value_Buffer; test_require(region_read_bytes(*app.region,REGION_BASE+0xA54,memory.bytes.data,264) && memory.bytes[0]==0xA5 && memory.bytes[263]==0x5A,"original 264-byte FaceData");
    chain:=test_record(*app,"1337193585"); chain_watch:=watch_find(*app.watches,cast(u64)chain.watch_id);
    test_require(chain_watch!=null && chain_watch.path.count==20,"original 20-hop definition");
    cursor:u64=0x10015178; block:u64=0x10020000;
    index:=chain_watch.path.count-4;
    while index>=0 {
        write_le(memory.bytes.data,8,block); test_require(region_write_bytes(*app.region,cursor,memory.bytes.data,8),"chain fixture pointer");
        cursor=block+cast(u64)chain_watch.path.offsets[index]; block+=0x100; index-=1;
    }
    write_le(memory.bytes.data,4,12345); test_require(region_write_bytes(*app.region,cursor,memory.bytes.data,4),"chain fixture value");
    test_set(*app,"1337193585","54321"); test_require(region_read_bytes(*app.region,cursor,memory.bytes.data,4) && read_le(memory.bytes.data,4)==54321,"original 20-hop write");
    write_le(memory.bytes.data,8,0); test_require(region_write_bytes(*app.region,0x10015178,memory.bytes.data,8),"clear fixture chain");
    extra::#string XML
<CheatTable><CheatEntries><CheatEntry><ID>2000000001</ID><Description>_ZeroMarker</Description><VariableType>Array of byte</VariableType><ByteLength>0</ByteLength><Address>10030020</Address></CheatEntry><CheatEntry><ID>2000000002</ID><Description>_DynamicOffset</Description><VariableType>4 Bytes</VariableType><Address>10030060</Address><Offsets><Offset>0x10+(4*readByte(&quot;region+30040&quot;))</Offset></Offsets></CheatEntry><CheatEntry><Description>_BulkGroup</Description><GroupHeader>1</GroupHeader><Options moRecursiveSetValue="1"/><CheatEntries><CheatEntry><Description>_BulkA</Description><VariableType>4 Bytes</VariableType><Address>10030100</Address></CheatEntry><CheatEntry><Description>_BulkB</Description><VariableType>4 Bytes</VariableType><Address>10030104</Address></CheatEntry></CheatEntries></CheatEntry></CheatEntries></CheatTable>
XML;
    path:=test_file("records.CT",extra); defer F.file_delete(path);
    for runtime:test_runtime_paths() {
        lua_close_runtime(*app.lua); app.lua.owner=*app;
        test_require(open_table(*app,TEST_TABLE,true)=="" && open_table(*app,path,false)=="","reload record fixtures");
        test_set(*app,"1337191982","Traveler"); test_set(*app,"1337192613","314");
        test_lua(*app,runtime,TEST_RECORDS);
        test_require(open_table(*app,test_file("empty.CT","<CheatTable/>"),true)=="","replace references");
        test_lua(*app,runtime,"assert(not pcall(function() return _oldHP.Description end)); assert(not pcall(function() _oldHP.Value='99' end));assert(not pcall(function() _oldHP.Active=true end))");
    }
    // Exercise the real background freeze worker in a separate inspector.
    holder:Test_Child; test_start(*holder,string.[test_inspector,token]); defer test_close(*holder); test_line(*holder);
    test_command(*holder,tprint("open \"%\"",TEST_TABLE),"^Loaded 681");
    test_command(*holder,tprint("set % 50",hp_watch),"^Wrote"); test_command(*holder,tprint("freeze % exact",hp_watch),"^Freeze");
    write_le(memory.bytes.data,4,17); test_require(region_write_bytes(*app.region,REGION_BASE+0x17138,memory.bytes.data,4),"concurrent HP mutation");
    test_wait(*game,"show","^HP=50 ");
    test_command(*holder,tprint("freeze % off",hp_watch),"^Freeze");
    write_le(memory.bytes.data,4,123456789); test_require(region_write_bytes(*app.region,REGION_BASE+0x3fff8,memory.bytes.data,4),"extended scratch write");
    test_require(run_command(*app,"scan","u32 exact 123456789")=="" && app.scan.current.count==1,"scan covers full 256 KiB span");
    write_le(memory.bytes.data,4,987654321); test_require(region_write_bytes(*app.region,REGION_BASE+0x3fff8,memory.bytes.data,4),"extended scratch change");
    test_require(run_command(*app,"next","changed")=="" && app.scan.current.count==1,"extended refinement");
    test_require(run_command(*app,"undo","")=="","scan snapshot undo");
    test_require(!region_write_bytes(*app.region,REGION_BASE+0x3ffff,memory.bytes.data,4),"extended bounds rejection");
    test_require(test_read(TEST_TABLE)==before,"source CT unchanged");
}
test_games :: () {
    test_require(test_exec(string.[test_inspector,"--gui-test"]),"GUI smoke");
    for game:string.["orbit-salvage","alpine-slalom","foundry-siege","tide-survey","canopy-courier","prism-lab","metro-switch","glider-ring-run","relay-defense","crater-rally"] {
        executable:=tprint("games/bin/%.exe",game); test_require(test_exec(string.[executable,"--render-test"]),game);
        copied:=tprint(".build/%-standalone.exe",game); test_require(F.write_entire_file(copied,test_read(executable)),"copy standalone binary"); defer F.file_delete(copied);
        publisher:Test_Child; test_start(*publisher,string.[test_absolute(copied),"--live-test"]); defer test_close(*publisher);
        token:=test_session(*publisher); test_require(test_exec(string.[test_inspector,"--gui-test",token]),"GUI independently discovers game");
        reader:Test_Child; test_start(*reader,string.[test_inspector,token]); defer test_close(*reader); test_line(*reader);
        test_command(*publisher,"show","^Score=0 Resource=79 Time=0$");
        test_command(*reader,tprint("open games/tables/%.CT",game),"^Loaded 14 data watches; skipped 0");
        for cmd:string.["set 12 77","set 13 9.5","set 9 1","set 10 1","set 6 12.5"] test_command(*reader,cmd,"^Wrote");
        test_command(*reader,"peek f32 region+8","= 9\\.5$"); test_command(*reader,"peek u8 region+12","= 7$");
        test_command(*publisher,"tick","^Score=0 Resource=77 Time=12\\.5$");
        test_command(*publisher,"relocate","^Score=0 Resource=77 Time=12\\.5$");
        test_command(*reader,"get 12","0x10000000 via 0x10000040");
        for cmd:string.["set 12 2","set 5 10","set 10 0"] test_command(*reader,cmd,"^Wrote");
        test_command(*reader,"peek u8 region+12","= 5$"); test_command(*publisher,"tick","^Score=2 Resource=77 Time=12\\.51");
    }
}
test_integration :: () {
    publisher:Test_Child; test_start(*publisher,string.["games/bin/memlab-demo.exe"]); defer test_close(*publisher);
    token:=test_session(*publisher);
    test_expect(*publisher,"^Commands:");
    test_command(*publisher,"show","^health=100 gold=25 speed=1\\.5 temperature=-3\\.25");
    reader:Test_Child; test_start(*reader,string.[test_inspector,token]); defer test_close(*reader); test_line(*reader);
    test_integration_steps(*reader,*publisher);
    path:=test_absolute(tprint(".build/integration-% round trip.CT",Test_PID())); defer F.file_delete(path);
    test_command(*reader,tprint("save \"%\"",path),"^Saved");
    test_command(*reader,tprint("open \"%\"",path),"^Loaded [0-9]+");
    for xml:string.["<CheatTable>","<!DOCTYPE CheatTable [<!ENTITY x SYSTEM 'file:///never'>]><CheatTable/>"] {
        malformed:=test_file("bad.CT",xml); defer F.file_delete(malformed);
        test_command(*reader,tprint("open \"%\"",malformed),"^Error:");
    }
    test_command(*reader,"poke u32 region+FFF 1","^Error:");
    test_native_memory();
}
test_native_memory :: () {
    target:Test_Child; test_start(*target,string.["bin/aa-target.exe"]); defer test_close(*target); test_line(*target);
    fields:=test_command(*target,"memory","^MEMORY "); word(*fields); pid:=word(*fields); address:=word(*fields); pointer:=word(*fields); module:=word(*fields);
    app:Inspector; test_app_open(*app); defer test_app_close(*app);
    test_require(run_command(*app,"attach-pid",pid)=="","native memory attach");
    test_require(run_command(*app,"watch",tprint("u32 % Native",address))=="","native watch");
    test_require(run_command(*app,"set","1 456")=="","native write"); test_command(*target,"show-memory","^memory=456$");
    test_require(run_command(*app,"pointer",tprint("u32 % 0 NativePointer",pointer))=="","native pointer watch");
    test_require(run_command(*app,"set","2 789")=="","native pointer write"); test_command(*target,"show-memory","^memory=789$");
    test_require(run_command(*app,"freeze","1 exact")=="","native freeze"); test_command(*target,"change","^memory=12$");
    enforce_freezes(*app.watches,*app.region); test_command(*target,"show-memory","^memory=789$");
    bytes:[2]u8; base,ok:=parse_unsigned(module,16); test_require(ok && process_read(*app.region,base,bytes.data,2) && bytes[0]==77 && bytes[1]==90,"native module MZ header");
    test_require(!process_read(*app.region,0,bytes.data,2),"invalid native address rejected");
}
Test_Step :: struct { command:string; expected:string; }
