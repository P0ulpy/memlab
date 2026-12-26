// Explicit LIVE acceptance. No test-only inventory write or grant shortcut.
test_item_give :: () {
    test_require(utility_process_id("cinder-hollow.exe")==0,"close existing Cinder Hollow before fresh-game validation");
    for name:string.["eldenring.exe","start_protected_game.exe","EasyAntiCheat_EOS.exe"] test_require(utility_process_id(name)==0,"real/protected game processes must not be running");
    before:=test_read(TEST_TABLE);
    test_require(tools_hash(before)=="b083aafa642051003da8ed4aa7495a0619fc1680651b093d7f9e7b7ac0829e2d","acceptance requires the exact original table hash");
    {
        game:Test_Child; test_start(*game,string.["standalone-souls/bin/cinder-hollow.exe"]); defer test_close(*game);
        test_session(*game);
        pid:=game.process.info.dwProcessId; test_require(pid!=0,"fresh standalone game PID");
        observer:Region; test_require(process_open(*observer,pid),"independent inventory observer"); defer region_close(*observer);
        quantity,ok:=process_inventory_count(*observer,"eldenring.exe",0x40002776); test_require(ok && quantity==0,"fresh game inventory is zero");
        test_require(test_exec(string.[test_inspector,"--gui-table-test",TEST_TABLE,tprint("item-give:%",pid),test_absolute("bin/lua53.dll")]),"unchanged-table native GUI item-give acceptance");
        quantity,ok=process_inventory_count(*observer,"eldenring.exe",0x40002776); test_require(ok && quantity==8,"independent observer sees eight after inspector exits");
    }
    {
        fresh:Test_Child; test_start(*fresh,string.["standalone-souls/bin/cinder-hollow.exe"]); defer test_close(*fresh); test_session(*fresh);
        observer:Region; test_require(process_open(*observer,fresh.process.info.dwProcessId),"fresh-process observer"); defer region_close(*observer);
        quantity,ok:=process_inventory_count(*observer,"eldenring.exe",0x40002776); test_require(ok && quantity==0,"new process resets inventory to zero");
    }
    test_require(test_read(TEST_TABLE)==before,"original CT hash/content unchanged");
    print("PASS strict item-give acceptance: standalone GUI game first, native PID attach, trusted Lua 5.3, unchanged table, original scripts and Give control, 0->4->8, disable/inspector-exit persistence, fresh-process zero.\n");
}
test_contract_readonly :: () {
    game:Test_Child; test_start(*game,string.["standalone-souls/bin/cinder-hollow.exe"]); defer test_close(*game); test_session(*game);
    observer:Region; test_require(process_open(*observer,game.process.info.dwProcessId,read_only=true),"read-only process handle to this test's own child"); defer region_close(*observer);
    base,size,loaded:=process_module_span(*observer,"eldenring.exe");
    if !loaded {
        done,result:=P.get_process_result(*game.process,1000);
        print("Native startup diagnostic: PID %, online %, query %, result %, exit %\n",observer.process_pid,process_online(*observer),done,result.type,result.exit_code);
        stdout:[4096]u8; stderr:[4096]u8; _,n,e:=P.read_from_process(*game.process,stdout,stderr,10);
        print("%\n%\n",string.{count=n,data=stdout.data},string.{count=e,data=stderr.data});
        if process_online(*observer) {
            diagnostic:Inspector; test_app_open(*diagnostic); defer test_app_close(*diagnostic);
            test_lua(*diagnostic,test_absolute("bin/lua53.dll"),tprint("local mods,why=enumModules(%);assert(mods,why);for _,m in ipairs(mods) do print('MODULE',m.Name,m.PathToFile) end",observer.process_pid));
        }
    }
    test_require(loaded,"real game-owned PE module is loaded");
    patterns:=string.[
        "44 8B 61 1C 41 8B FC C1 EF 07 40 80 E7 01 41 C1 EC 08 41 80 E4 01 48 8B 0D",
        "40 55 56 57 41 54 41 55 41 56 41 57 48 8D AC 24 70 FF FF FF 48 81 EC 90 01 00 00 48 C7 45 C8 FE FF FF FF 48 89 9C 24 D8 01 00 00 48 8B 05",
        "48 8B 0D ?? ?? ?? ?? ?? ?? ?? ?? ?? ?? ?? ?? ?? E8 ?? ?? ?? ?? 48 85 C0 0F 84 ?? ?? ?? ?? 48 8B 80 80 00 00 00 48 8B 90 80 00 00 00"
    ];
    results:[3]u64;
    for patterns {
        pattern,ok:=aa_pattern(it); test_require(ok,"original signature parses");
        found,issue:=scan_patterns(*observer,base,base+size-1,*pattern,.{executable=1},2); defer array_free(found);
        test_require(issue=="" && found.count==1,"exactly one executable signature match"); results[it_index]=found[0];
    }
    scalar:[8]u8;
    test_require(process_read(*observer,results[0]+0x19,scalar.data,4),"inventory accessor displacement");
    disp:=cast(s64)(cast,no_check(s32)read_le(scalar.data,4));
    slot:=cast(u64)(cast(s64)results[0]+0x1d+disp);
    exported,ok:=process_export(*observer,"eldenring.exe","ch_inventory_state"); test_require(ok && slot==exported,"original RIP-relative accessor resolves actual exported inventory slot");
    count,readable:=process_inventory_count(*observer,"eldenring.exe",0x40002776); test_require(readable && count==0,"fresh actual inventory is zero");
    {
        imported:Inspector; test_app_open(*imported); defer test_app_close(*imported);
        test_require(process_open(*imported.region,observer.process_pid,read_only=true),"native table inspection handle");
        imported.region.symbols=*imported.assembler;
        test_require(open_table(*imported,TEST_TABLE,true)=="","ordinary Open Table on native PID");
        test_require(imported.region.view==null && imported.table_entries.count==12901 && imported.scripts.count==794,"native Open Table retains original definitions");
        test_require(imported.assembler.sessions.count==0 && imported.assembler.native.allocations.count==0 && imported.lua.state==null,"Open Table has no implicit execution or remapping");
        for entry:imported.table_entries if entry.source_id=="601066" test_require(entry.address=="itembuffer+24","original item address remains unchanged");
    }
    test_require(process_read(*observer,results[2]+3,scalar.data,4),"parameter displacement");
    disp=cast(s64)(cast,no_check(s32)read_le(scalar.data,4));
    slot=cast(u64)(cast(s64)results[2]+7+disp);
    test_require(process_read(*observer,slot,scalar.data,8),"parameter base slot"); parameter:=read_le(scalar.data,8);
    for index:int.[0,3,14,184] {
        test_require(process_read(*observer,parameter+0x88+cast(u64)(index*72),scalar.data,8),"parameter header"); header:=read_le(scalar.data,8);
        test_require(process_read(*observer,header+0x80,scalar.data,8),"parameter indirection"); node:=read_le(scalar.data,8);
        test_require(process_read(*observer,node+0x80,scalar.data,8),"parameter table"); table:=read_le(scalar.data,8);
        test_require(process_read(*observer,table+10,scalar.data,2) && read_le(scalar.data,2)==1,"parameter count uses original layout");
    }
    print("PASS read-only native contract: normal standalone startup, actual module, all three original executable signatures unique, RIP-relative slots and parameter chains, zero inventory. No scripts enabled, no injection, no give code executed.\n");
}
