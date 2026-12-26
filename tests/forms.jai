test_forms :: () {
    for path:test_runtime_paths() {
        app:Inspector; test_app_open(*app,TEST_TABLE); defer test_app_close(*app);
        test_lua(*app,path,tprint("local version=getFileVersion([==[%]==]); assert(version==0x2000700010000,'game-owned native ABI module version')",test_absolute("standalone-souls/bin/eldenring.exe")));
        test_lua(*app,path,#string LUA
local bytes=assert(_mlLcl('formdata','ItemGib'))
local nodes=_mlLclParse(bytes)
assert(nodes[1].class=='TCEForm' and nodes[1].name=='ItemGib')
assert(#nodes>=25)
local names={}; for _,node in ipairs(nodes) do names[node.name]=node.class end
assert(names.IDText=='TCEEdit' and names.QuantityText=='TCEEdit')
assert(names.CEListView1=='TCEListView' and names.CEPanel3=='TCEPanel')
assert(not pcall(_mlLclParse,bytes:sub(1,#bytes-1)))
local goods=assert(getAddressList().getMemoryRecordByID(22032403))
assert(goods.DropDownCount>100)
local found=false
for i=0,goods.DropDownCount-1 do
  if goods.DropDownValue[i]=='10102' then assert(goods.DropDownDescription[i]=='Smithing Stone [3]'); found=true end
end
assert(found)
local a=getAddressList();local links,resolved,pending=0,0,0
for i=0,a.Count-1 do
  local r=a[i]
  if r.DropDownLinked then
    links=links+1
    local source=a.getMemoryRecordByDescription(r.DropDownLinkedMemrec)
    local ok,list=pcall(function() return r.DropDownList end)
    if ok then
      resolved=resolved+1;assert(type(list)=='userdata')
      if source and not source.DropDownLinked then assert(list==source.DropDownList and r.DropDownCount==source.DropDownCount) end
    else pending=pending+1;assert(tostring(list):find('dropdown',1,true)) end
  end
end
assert(links==1350,'retain every original dropdown link: '..links)
assert(resolved==1304 and pending==46,'original dropdown-resolution baseline')
print('Original dropdown links',links,'resolved',resolved,'unresolved at import',pending)
LUA);
        native_table:Loaded_Table; issue:=read_table(TEST_TABLE,*native_table,process=true);
        test_require(issue=="",issue); defer array_free(native_table.entries); defer array_free(native_table.watches); defer free_table_scripts(*native_table.script_items);
        for entry:native_table.entries {
            id,ok:=parse_unsigned(entry.source_id);
            if ok && id>=4030000 && id<=4031842 && id%10<=2 test_require(entry.watch_id>0,tprint("parameter record % accepts native address reassignment",id));
        }
        test_require(test_exec(string.[test_inspector,"--gui-table-test",TEST_TABLE,"forms-only",path]),"original serialized form / real GUI controls");
    }
    test_require(test_exec(string.["standalone-souls/bin/cinder-hollow.exe","--inventory-test"]),"game-owned inventory semantics");
    test_require(test_exec(string.["bin/memlab-tests.exe","item-stub",test_inspector]),"unchanged original item stub assembles offline");
    pattern,ok:=aa_pattern("48 8B05 ???????? 0FB6 x 4? ?F"); test_require(ok && pattern.used==12,"packed CE AOB syntax");
    engine:AA_Engine; session:AA_Session; region:Region; bytes:Value_Buffer;
    count,issue:=aa_encode_instruction(*engine,*session,*region,"cdqe",0,1,*bytes);
    test_require(issue=="" && count==2 && bytes.bytes[0]==0x48 && bytes.bytes[1]==0x98,"cdqe encoding");
}
test_item_stub :: () {
    table:Loaded_Table; issue:=read_table(TEST_TABLE,*table,offline=true); test_require(issue=="",issue);
    defer free_table_scripts(*table.script_items); defer array_free(table.entries); defer array_free(table.watches);
    source:=table.script_items[0].source; first:= -1; last:= -1;
    for 0..source.count-12 {
        if first<0 && slice(source,it,11)=="itembuffer:" first=it;
        else if first>=0 && slice(source,it,6)=="{$lua}" { last=it; break; }
    }
    test_require(first>=0 && last>first,"original item-buffer/stub range");
    engine:AA_Engine; session:AA_Session; region:Region;
    defer aa_dispose(*session,*region,false);
    test_require(aa_put_symbol(*session,"itembuffer",0x10000000,4096)=="","stub base");
    for name:string.["itemgib","itemgib1","exit"] test_require(aa_put_symbol(*session,name,0)=="","forward label");
    test_require(aa_put_symbol(*session,"InventoryAccessor",0x10010000)=="" && aa_put_symbol(*session,"AddItemFunc",0x10020000)=="","native fixture symbols");
    issue=aa_build(*engine,*session,*region,slice(source,first,last-first),true); test_require(issue=="",issue);
    test_require(session.patches.count>1 && session.patches[0].bytes.count==80,"original ten-qword item buffer");
    test_require(aa_find(*session,"itemgib").address==0x10000050,"original stub follows exact buffer layout");
    print("PASS unchanged original ItemGib buffer and assembly stub encoded offline; no target code executed.\n");
}
