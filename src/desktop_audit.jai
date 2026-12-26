// Every source entry remains inspectable, even when it cannot become a watch.
// Refresh is explicit: a readable address is not proof of gameplay semantics.
audit_entry_status :: (app: *Inspector, entry: *Table_Entry_Report,
                       snapshot: *Region_Snapshot, live: bool) -> string, string {
    if entry.watch_id==0 return entry.status,entry.reason;
    item:=watch_find(*app.watches,cast(u64)entry.watch_id);
    if item==null return "removed","The corresponding watch was removed after import.";
    if !live return "importable","Data definition parsed; no live attachment is available.";
    _,_,ok:=watch_readout(item,*app.region,snapshot,live);
    if ok && item.field.width==0 return "address-only","Zero-length byte-array marker; no value bytes are read.";
    if ok return "live-readable","Original data definition resolves; gameplay semantics are not verified by a memory read.";
    return "unresolved","The imported pointer chain cannot currently be read in this attachment.";
}

audit_contains :: (text: string, query: string) -> bool {
    if query.count==0 return true;
    if query.count>text.count return false;
    for 0..text.count-query.count {
        match:=true;
        for n:0..query.count-1 {
            a:=text[it+n]; b:=query[n];
            if a>=65 && a<=90 a+=32;
            if b>=65 && b<=90 b+=32;
            if a!=b { match=false; break; }
        }
        if match return true;
    }
    return false;
}

desktop_audit :: (ui: *Desktop) {
    T.lock(*ui.app.gate);
    defer T.unlock(*ui.app.gate);
    query:=trim_space(desktop_text(ui.audit_search));
    filter:=desktop_message(ui.audit_filter,0x147,0,0);
    snapshot:Region_Snapshot;
    live:=ifx ui.app.region.process!=null then process_online(*ui.app.region) else region_snapshot(*ui.app.region,*snapshot);
    builder:String_Builder;
    ui.audit_rows.count=0;
    for *entry:ui.app.table_entries {
        status,_:=audit_entry_status(ui.app,entry,*snapshot,live);
        if filter==1 && entry.watch_id==0 continue;
        if filter==2 && entry.script_index==0 continue;
        if filter==3 && status!="metadata-only" continue;
        if filter==4 && status!="unsupported" continue;
        if filter==5 && status!="unresolved" continue;
        if !audit_contains(entry.label,query) && !audit_contains(entry.source_id,query) &&
           !audit_contains(entry.address,query) && !audit_contains(entry.kind,query) && !audit_contains(entry.offsets,query) continue;
        array_add(*ui.audit_rows,it_index);
        print(*builder,"%  [%]  %  %\n",entry.ordinal,status,literal_text(entry.source_id),literal_text(entry.label));
    }
    desktop_list(ui.audit_list,builder_to_string(*builder,,temp),-1);
    desktop_set(ui.audit_count,tprint("% shown / % source entries",ui.audit_rows.count,ui.app.table_entries.count));
    desktop_set(ui.audit_detail,"Select an entry. Scripts are displayed as text, never executed by this browser.");
    ui.audit_revision=ui.app.table_revision;
}

desktop_audit_detail :: (ui: *Desktop) {
    selected:=desktop_message(ui.audit_list,0x188,0,0);
    if selected<0 || selected>=ui.audit_rows.count return;
    T.lock(*ui.app.gate);
    defer T.unlock(*ui.app.gate);
    row:=ui.audit_rows[selected];
    if row>=ui.app.table_entries.count return;
    entry:=*ui.app.table_entries[row];
    snapshot:Region_Snapshot;
    live:=ifx ui.app.region.process!=null then process_online(*ui.app.region) else region_snapshot(*ui.app.region,*snapshot);
    status,reason:=audit_entry_status(ui.app,entry,*snapshot,live);
    builder:String_Builder;
    print(*builder,"File: %\nEntry: %    Parent entry: %\nOriginal ID: %\nDescription: %\nType: %\nAddress: %\nOriginal offsets (final first): %\nStatus: %\n%\n",
        literal_text(entry.source_path),entry.ordinal,entry.parent,literal_text(entry.source_id),
        literal_text(entry.label),literal_text(entry.kind),literal_text(entry.address),literal_text(entry.offsets),status,reason);
    if entry.dropdown_linked || entry.dropdown!="" {
        source,issue:=record_dropdown_source(ui.app,row);
        print(*builder,"\nDropdown: %\n",ifx entry.dropdown_linked then tprint("linked to %",literal_text(entry.dropdown_link)) else "own list");
        if issue!="" print(*builder,"Dropdown unresolved: %\n",literal_text(issue));
        else print(*builder,"Dropdown source entry: %\n",source+1);
        print(*builder,"Read-only choices: %    Description-only: %    Display as item: %\nUse Choose value in the Table tab to select a value.\n",(entry.dropdown_flags&1)!=0,(entry.dropdown_flags&2)!=0,(entry.dropdown_flags&4)!=0);
    }
    if entry.watch_id!=0 {
        item:=watch_find(*ui.app.watches,cast(u64)entry.watch_id);
        if item!=null {
            value,address,_:=watch_readout(item,*ui.app.region,*snapshot,live);
            print(*builder,"\nWatch ID: %\nResolved address: %\nLive value: %\n",entry.watch_id,address,value);
            if item.path.count>0 {
                print(*builder,"Offsets (final hop first): ");
                for 0..item.path.count-1 print(*builder,"%0x%",ifx it==0 then "" else ", ",formatInt(cast,no_check(u32)item.path.offsets[it],16));
                print(*builder,"\n");
            }
            print(*builder,"Use Edit selected watch to change or freeze this value.\n");
        }
    }
    if entry.script_index>0 && entry.script_index<=ui.app.scripts.count {
        enabled:=false;
        for ui.app.assembler.sessions if it.id==cast(u64)entry.script_index enabled=true;
        print(*builder,"\nNative script state: %\n",ifx enabled then "ENABLED" else "not enabled");
        script:=ui.app.scripts[entry.script_index-1];
        print(*builder,"\n--- Script %: retained source, not executed by import ---\n%",entry.script_index,desktop_script_source(script.source));
    }
    desktop_set(ui.audit_detail,builder_to_string(*builder,,temp));
}

desktop_script_source :: (source:string) -> string {
    builder:String_Builder;
    for source {
        if (it<32 && it!=9 && it!=10 && it!=13) || it==127 print(*builder,"\\x%",formatInt(it,16,2));
        else append(*builder,it);
    }
    return builder_to_string(*builder,,temp);
}

desktop_audit_watch :: (ui: *Desktop) {
    selected:=desktop_message(ui.audit_list,0x188,0,0);
    if selected<0 || selected>=ui.audit_rows.count { desktop_set(ui.output,"Select a data entry first."); return; }
    entry:=ui.app.table_entries[ui.audit_rows[selected]];
    for ui.app.watches.items if it.id==cast(u64)entry.watch_id {
        desktop_select_watch(ui,it_index);
        desktop_switch(.TABLE);
        desktop_watches(ui);
        return;
    }
    desktop_set(ui.output,"This entry has no editable watch. Its definition and support status are shown in Table entries.");
}

desktop_audit_test :: (ui: *Desktop, path: string, token: string, runtime_path:string="") -> s32 {
    if token=="forms-only" return cast(s32)(ifx lua_lcl_gui_test(ui,path,runtime_path) then 0 else 1);
    if token.count>10 && slice(token,0,10)=="item-give:" return cast(s32)(ifx item_give_validate(ui,path,slice(token,10,token.count-10),runtime_path) then 0 else 1);
    if token=="gui-only" {
        return cast(s32)(ifx runtime_path!="" && desktop_timer_test(ui,path,runtime_path) then 0 else 1);
    }
    if token.count>4 && slice(token,0,4)=="pid:" {
        desktop_set(ui.pid,slice(token,4,token.count-4));
        desktop_action(ui,.ATTACH_PID);
        if ui.app.region.process==null || !desktop_run(ui,tprint("open \"%\"",path)) { print("FAIL native GUI attach/load: %\n",desktop_text(ui.output)); return 1; }
        desktop_switch(.AUDIT);
        if ui.audit_rows.count==0 return 1;
        script_row:=0;
        for entry:ui.app.table_entries if entry.script_index>0 { script_row=it_index; break; }
        desktop_message(ui.audit_list,0x186,cast(u64)script_row,0);
        desktop_action(ui,.AUDIT_SELECTED);
        desktop_action(ui,.AUDIT_ENABLE);
        if ui.app.assembler.sessions.count!=1 { print("FAIL native GUI enable: %\n",desktop_text(ui.output)); return 1; }

        if runtime_path!="" && !desktop_timer_test(ui,path,runtime_path) return 1;
        desktop_message(ui.audit_list,0x186,cast(u64)script_row,0);
        desktop_action(ui,.AUDIT_DISABLE);
        if ui.app.assembler.sessions.count!=0 { print("FAIL native GUI disable: %\n",desktop_text(ui.output)); return 1; }
        print("PASS Native Jai execution GUI: PID attachment, script enable, injection and disable.\n");
        return 0;
    }
    if token!="" && !desktop_run(ui,tprint("attach %",token)) return 1;
    if !desktop_run(ui,tprint("open \"%\"",path)) return 1;
    desktop_switch(.AUDIT);
    count:=ui.app.table_entries.count;
    if count==0 || ui.audit_rows.count!=count || desktop_message(ui.audit_list,0x18B,0,0)!=count return 1;
    // The test uses the real source table, not a second hand-built GUI fixture.
    script_row:=-1;
    for ui.app.table_entries if it.script_index!=0 { script_row=it_index; break; }
    if script_row<0 return 1;
    desktop_message(ui.audit_list,0x186,cast(u64)script_row,0);
    desktop_action(ui,.AUDIT_SELECTED);
    if !audit_contains(desktop_text(ui.audit_detail),"retained source, not executed") return 1;
    desktop_set(ui.audit_search,"1337192613");
    desktop_action(ui,.AUDIT_REFRESH);
    if ui.audit_rows.count!=1 return 1;
    desktop_message(ui.audit_list,0x186,0,0);
    desktop_action(ui,.AUDIT_SELECTED);
    if token!="" {
        if !audit_contains(desktop_text(ui.audit_detail),"live-readable") return 1;
        desktop_action(ui,.AUDIT_WATCH);
        if desktop_current_tab!=.TABLE || ui.selected_watch==0 return 1;
    }
    // Appending uses stable watch IDs, not the parser's local row numbers.
    prior_scripts:=ui.app.scripts.count;
    prior_next_id:=ui.app.watches.next_id;
    if !desktop_run(ui,tprint("append \"%\"",path)) return 1;
    if ui.app.table_entries.count!=count*2 || ui.audit_rows.count!=2 return 1;
    for count..ui.app.table_entries.count-1 if ui.app.table_entries[it].script_index!=0 && ui.app.table_entries[it].script_index<=prior_scripts return 1;
    desktop_message(ui.audit_list,0x186,1,0);
    desktop_action(ui,.AUDIT_SELECTED);
    if token!="" {
        desktop_action(ui,.AUDIT_WATCH);
        if ui.selected_watch<prior_next_id return 1;
    }
    desktop_switch(.AUDIT);
    before,after,frame:Wn.RECT;
    Wn.GetWindowRect(ui.audit_list,*before);
    Wn.GetWindowRect(ui.window.handle,*frame);
    desktop_move(ui.window.handle,frame.left,frame.top,frame.right-frame.left+140,frame.bottom-frame.top+80,0);
    Wn.GetWindowRect(ui.audit_list,*after);
    if after.right-after.left<=before.right-before.left || after.bottom-after.top<=before.bottom-before.top return 1;
    if !desktop_tree_stress(ui) return 1;
    if token!="" && !desktop_dropdown_test(ui) return 1;
    print("PASS Native Jai table browser: % source entries, script preview, search, append IDs, watch navigation and resizable panes.\n",count);
    return 0;
}
