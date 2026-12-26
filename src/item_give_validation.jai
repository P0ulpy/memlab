// This mode is explicit LIVE validation for the user's other computer. It
// invokes the original table's UI callbacks and only READS the inventory oracle.
item_give_validate :: (ui:*Desktop,path:string,pid_text:string,runtime_path:string)->bool {
    pid,valid:=parse_unsigned(pid_text); if !valid || pid>0xffffffff return false;
    if utility_process_id("eldenring.exe")!=0 || utility_process_id("start_protected_game.exe")!=0 || utility_process_id("EasyAntiCheat_EOS.exe")!=0 {
        print("FAIL acceptance: close real game/protected-launcher processes first; this test targets only Cinder Hollow.\n"); return false;
    }
    Wn.ShowWindow(ui.window.handle,Wn.SW_SHOW);
    desktop_set(ui.pid,pid_text); desktop_action(ui,.ATTACH_PID);
    if ui.app.region.process_pid!=pid { print("FAIL acceptance: native PID attachment.\n"); return false; }
    before,readable:=process_inventory_count(*ui.app.region,"eldenring.exe",0x40002776);
    if !readable || before!=0 { print("FAIL acceptance: game-owned inventory must initially contain zero stones.\n"); return false; }
    if !desktop_run(ui,tprint("lua-runtime \"%\"",runtime_path)) || !desktop_run(ui,tprint("open \"%\"",path)) return false;
    for id:string.["1337092247","1337049967","1337316887","601064","1337212878"] {
        index:=item_record(ui.app,id); if index<0 { print("FAIL acceptance: missing record %\n",id); return false; }
        issue:=item_validation_activate(ui,index,true);
        if issue!="" { print("FAIL original record % enable: %\n",id,issue); return false; }
        if ui.app.region.process_pid!=pid { print("FAIL acceptance: table changed the selected PID.\n"); return false; }
        native_pump();
    }
    if !item_validation_lua(ui,#string LUA
assert(type(ItemGib)=='userdata' and ItemGib.Visible)
-- Click the original Goods button; do not call a fixture grant API.
sendMessage(ItemGib.CEButton3.Handle,0xf5,0,0)
LUA) return false;
    if !item_validation_lua(ui,#string LUA
local rows=ItemGib.CEListView1.Items
local found=false
for i=0,rows.Count-1 do
  if rows[i].Caption=='10102' then
    assert(rows[i].SubItems[0]=='Smithing Stone [3]')
    rows[i].Selected=true;found=true;break
  end
end
assert(found,'original Goods list must contain Smithing Stone [3]')
LUA) return false;
    if !item_validation_lua(ui,#string LUA
assert(ItemGib.IDText.Text=='10102','original OnSelectItem must update the ID field')
ItemGib.QuantityText.Text='4'
sendMessage(ItemGib.CEPanel3.Handle,0xf5,0,0)
LUA) return false;
    count,ok:=process_inventory_count(*ui.app.region,"eldenring.exe",0x40002776);
    if !ok || count!=4 { print("FAIL acceptance: actual game inventory is %, expected 4.\n",count); return false; }
    print("PASS acceptance milestone: original ItemGib Give action produced four actual Smithing Stone [3].\n");
    if !item_validation_lua(ui,"sendMessage(ItemGib.CEPanel3.Handle,0xf5,0,0)") return false;
    count,ok=process_inventory_count(*ui.app.region,"eldenring.exe",0x40002776);
    if !ok || count!=8 { print("FAIL acceptance: repeated grant must produce eight.\n"); return false; }
    for id:string.["1337212878","601064","1337316887","1337049967","1337092247"] {
        index:=item_record(ui.app,id); issue:=item_validation_activate(ui,index,false);
        if issue!="" { print("FAIL original record % disable: %\n",id,issue); return false; }
    }
    count,ok=process_inventory_count(*ui.app.region,"eldenring.exe",0x40002776);
    if !ok || count!=8 { print("FAIL acceptance: inventory changed when scripts were disabled.\n"); return false; }
    print("PASS original-table native GUI item-give: correct PID, original scripts and controls, 0->4->8, items survive disable.\n"); return true;
}
item_record :: (app:*Inspector,id:string)->int { for app.table_entries if it.source_id==id return it_index; return -1; }
item_validation_activate :: (ui:*Desktop,index:int,active:bool)->string {
    entry:=ui.app.table_entries[index];
    if entry.script_index>0 {
        desktop_switch(.AUDIT); desktop_set(ui.audit_search,entry.source_id); desktop_action(ui,.AUDIT_REFRESH);
        selected:=-1; for ui.audit_rows if it==index selected=it_index;
        if selected<0 return "script row is not displayed by the real table browser";
        desktop_message(ui.audit_list,0x186,cast(u64)selected,0); desktop_action(ui,.AUDIT_SELECTED);
        desktop_action(ui,ifx active then Desktop_Action.AUDIT_ENABLE else Desktop_Action.AUDIT_DISABLE);
        if record_active(ui.app,index)!=active {
            issue:=ui.app.table_entries[index].last_error;
            return ifx issue!="" then issue else "script did not reach the requested state through the GUI action";
        }
    } else {
        T.lock(*ui.app.gate); issue:=record_set_active(ui.app,index,active); T.unlock(*ui.app.gate);
        if issue!="" return issue;
        desktop_watches(ui);
    }
    return "";
}
item_validation_lua :: (ui:*Desktop,source:string)->bool {
    T.lock(*ui.app.gate); defer T.unlock(*ui.app.gate);
    issue:=lua_execute(*ui.app.lua,*ui.app.region,source,*ui.app.assembler);
    native_pump();
    if issue=="" issue=lua_lcl_pump(ui.app);
    if issue!="" { print("FAIL original ItemGib interaction: %\n",issue); return false; }
    return true;
}
