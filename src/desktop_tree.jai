// Win64 common-control layouts. Do not pass undersized buffers to TVM_GETITEMW.
Tree_Item :: struct { mask:u32; handle:*void; state:u32; state_mask:u32; text:*u16; text_max:s32; image:s32; selected_image:s32; children:s32; data:s64; }
Tree_Insert :: struct { parent:*void; after:*void; item:Tree_Item; }
Tree_Header :: struct { window:Wn.HWND; id:u64; code:u32; }
Tree_Key :: struct { header:Tree_Header; key:u16; flags:u32; }
Tree_Change :: struct { header:Tree_Header; action:u32; old:Tree_Item; new:Tree_Item; point:Wn.POINT; }
Tree_Hit :: struct { point:Wn.POINT; flags:u32; handle:*void; }
Tree_Manual :: struct { id:u64; handle:*void; }
#assert size_of(Tree_Item)==56;
#assert size_of(Tree_Insert)==72;
#assert size_of(Tree_Header)==24;
#assert size_of(Tree_Key)==32;
#assert size_of(Tree_Change)==152;
#assert size_of(Tree_Hit)==24;

tree_data :: (window:Wn.HWND,node:*void)->s64 #no_context {
    if node==null return 0;
    item:=Tree_Item.{mask=4,handle=node};
    if desktop_message(window,0x113e,0,cast(s64)*item)==0 return 0;
    return item.data;
}
tree_selected_data :: (ui:*Desktop)->s64 #no_context {
    node:=cast(*void)desktop_message(ui.watches,0x110a,9,0);
    return tree_data(ui.watches,node);
}
desktop_selected_watch :: (ui:*Desktop)->int {
    data:=tree_selected_data(ui); id:u64;
    if data>0 && data<=ui.app.table_entries.count id=cast(u64)ui.app.table_entries[data-1].watch_id;
    else if data<0 id=cast(u64)(-data);
    if id==0 return -1;
    for ui.app.watches.items if it.id==id return it_index;
    return -1;
}
tree_insert :: (window:Wn.HWND,parent:*void,text:string,data:s64)->*void {
    insert:=Tree_Insert.{parent=parent,after=cast(*void)0xffffffffffff0002,item=.{mask=1|4|8,text=native_wide(text),data=data,state=0x1000,state_mask=0xf000}};
    return cast(*void)desktop_message(window,0x1132,0,cast(s64)*insert);
}
tree_set :: (window:Wn.HWND,node:*void,text:string,active:bool) {
    item:=Tree_Item.{mask=1|8,handle=node,text=native_wide(text),state=ifx active then cast(u32)0x2000 else cast(u32)0x1000,state_mask=0xf000};
    desktop_message(window,0x113f,0,cast(s64)*item);
}
tree_hidden :: (ui:*Desktop,index:int)->bool {
    if ui.tree_show_hidden return false;
    if !ui.app.table_entries[index].visible return true;
    parent:=ui.app.table_entries[index].parent;
    while parent>0 && parent<=index {
        entry:=ui.app.table_entries[parent-1];
        if !entry.visible return true;
        if (entry.options&2)!=0 || ((entry.options&1)!=0 && (entry.options&32)==0 && !record_active(ui.app,parent-1)) return true;
        parent=entry.parent;
    }
    return false;
}
desktop_tree_build :: (ui:*Desktop) {
    desktop_set(ui.tree_hidden_button,ifx ui.tree_show_hidden then "Respect hide rules" else "Show hidden children");
    old_selection:=tree_selected_data(ui);
    first:=cast(*void)desktop_message(ui.watches,0x110a,5,0);
    old_top:=tree_data(ui.watches,first);
    same_generation:=ui.tree_generation==ui.app.table_generation;
    if !same_generation { old_selection=0; old_top=0; }
    desktop_message(ui.watches,0xb,0,0);
    desktop_message(ui.watches,0x1101,0,cast(s64)0xffffffffffff0000);
    ui.tree_nodes.count=0; ui.tree_manual.count=0;
    represented:=NewArray(ui.app.watches.items.count,u8);
    defer free(represented.data);
    for *entry:ui.app.table_entries {
        if entry.watch_id>0 { index:=watch_index(*ui.app.watches,cast(u64)entry.watch_id); if index>=0 represented[index]=1; }
        parent:*void;
        if entry.parent>0 && entry.parent<=ui.tree_nodes.count parent=ui.tree_nodes[entry.parent-1];
        if tree_hidden(ui,it_index) { array_add(*ui.tree_nodes,null); continue; }
        title:=tprint("%  |  %",literal_text(entry.label),ifx entry.group then "Group" else ifx entry.script_index>0 then "Script" else entry.kind);
        node:=tree_insert(ui.watches,parent,title,entry.ordinal);
        array_add(*ui.tree_nodes,node);
    }
    for *watch:ui.app.watches.items {
        if represented[it_index]==0 array_add(*ui.tree_manual,.{id=watch.id,handle=tree_insert(ui.watches,null,literal_text(watch.label),-cast(s64)watch.id)});
    }
    for ui.tree_nodes if it!=null && !ui.app.table_entries[it_index].collapsed desktop_message(ui.watches,0x1102,2,cast(s64)it);
    if old_selection>0 && old_selection<=ui.tree_nodes.count && ui.tree_nodes[old_selection-1]!=null desktop_message(ui.watches,0x110b,9,cast(s64)ui.tree_nodes[old_selection-1]);
    if old_selection<0 for manual:ui.tree_manual if manual.id==cast(u64)(-old_selection) desktop_message(ui.watches,0x110b,9,cast(s64)manual.handle);
    if old_top>0 && old_top<=ui.tree_nodes.count && ui.tree_nodes[old_top-1]!=null desktop_message(ui.watches,0x110b,5,cast(s64)ui.tree_nodes[old_top-1]);
    desktop_message(ui.watches,0xb,1,0); desktop_invalidate(ui.watches,null,1);
    ui.tree_revision=ui.app.table_revision; ui.tree_generation=ui.app.table_generation;
    ui.tree_watch_count=ui.app.watches.items.count; ui.tree_dirty=false;
    desktop_set(ui.watch_count,tprint("% records / % values",ui.app.table_entries.count,ui.app.watches.items.count));
}
desktop_tree_refresh :: (ui:*Desktop,snapshot:*Region_Snapshot,live:bool) {
    if ui.tree_dirty || ui.tree_revision!=ui.app.table_revision || ui.tree_watch_count!=ui.app.watches.items.count desktop_tree_build(ui);
    node:=cast(*void)desktop_message(ui.watches,0x110a,5,0);
    visible:=min(1000,max(1,desktop_message(ui.watches,0x1110,0,0))+2);
    for 0..visible-1 {
        if node==null break;
        data:=tree_data(ui.watches,node); watch:*Watch; entry:*Table_Entry_Report;
        if data>0 && data<=ui.app.table_entries.count {
            entry=*ui.app.table_entries[data-1];
            if entry.watch_id>0 watch=watch_find(*ui.app.watches,cast(u64)entry.watch_id);
        } else if data<0 watch=watch_find(*ui.app.watches,cast(u64)(-data));
        if watch!=null {
            value,_,ready:=watch_readout(watch,*ui.app.region,snapshot,live);
            if entry!=null { entry.readable=ready;if ready value=record_dropdown_display(ui.app,cast(int)data-1,value); }
            tree_set(ui.watches,node,tprint("%  |  %  |  %  |  %",literal_text(watch.label),desktop_cell(value,72),type_name(watch.field),freeze_label(watch)),watch.freeze!=.OFF);
        } else if entry!=null {
            active:=record_active(ui.app,cast(int)data-1);
            tree_set(ui.watches,node,tprint("%  |  %",literal_text(entry.label),ifx entry.group then "Group" else ifx entry.script_index>0 then (ifx active then "Script enabled" else "Script inactive") else ifx entry.watch_id>0 then "Value watch removed" else entry.status),active);
        }
        node=cast(*void)desktop_message(ui.watches,0x110a,6,cast(s64)node);
    }
}
desktop_select_watch :: (ui:*Desktop,index:int) {
    if index<0 || index>=ui.app.watches.items.count { desktop_message(ui.watches,0x110b,9,0); return; }
    id:=ui.app.watches.items[index].id; node:*void;
    for entry:ui.app.table_entries if entry.watch_id==cast(int)id {
        node=ui.tree_nodes[it_index];
        if node==null { ui.tree_show_hidden=true; desktop_tree_build(ui); node=ui.tree_nodes[it_index]; }
        break;
    }
    if node==null for manual:ui.tree_manual if manual.id==id { node=manual.handle; break; }
    if node!=null { desktop_message(ui.watches,0x1114,0,cast(s64)node); desktop_message(ui.watches,0x110b,9,cast(s64)node); }
}
desktop_tree_activate :: (ui:*Desktop,data:s64,revision:u64) {
    if revision!=ui.app.table_revision { desktop_set(ui.output,"The table changed; select the record again."); return; }
    T.lock(*ui.app.gate);
    issue:="";
    if data>0 && data<=ui.app.table_entries.count {
        index:=data-1;
        issue=record_set_active(ui.app,index,!record_active(ui.app,index));

    } else if data<0 {
        watch:=watch_find(*ui.app.watches,cast(u64)(-data));
        if watch==null || !watch_freeze(watch,*ui.app.region,ifx watch.freeze==.OFF then Freeze_Mode.EXACT else Freeze_Mode.OFF) issue="watch cannot be toggled";
    } else issue="select a record first";
    T.unlock(*ui.app.gate);
    desktop_set(ui.output,ifx issue=="" then "Record state updated." else tprint("Error: %",issue));
    desktop_watches(ui);
}
desktop_tree_notify :: (_window:Wn.HWND,_wp:Wn.WPARAM,lp:Wn.LPARAM)->s64 #c_call {
    ui:=desktop_window;
    if ui==null || lp==0 return 0;
    header:=cast(*Tree_Header)lp;
    if header.window!=ui.watches return 0;
    code:=cast,no_check(s32)header.code;
    if code== -455 {
        change:=cast(*Tree_Change)lp; index:=change.new.data-1;
        if index>=0 && index<ui.app.table_entries.count ui.app.table_entries[index].collapsed=(change.new.state&0x20)==0;
    }
    if code== -451 native_enqueue(cast(u32)Desktop_Action.WATCH_SELECTED);
    if code== -412 && (cast(*Tree_Key)lp).key==32 {
        native_enqueue(cast(u32)Desktop_Action.TREE_ACTIVATE,tree_selected_data(ui),ui.app.table_revision);
        return 1;
    }
    if code== -2 {
        hit:Tree_Hit;
        Tree_GetCursorPos(*hit.point); Tree_ScreenToClient(ui.watches,*hit.point);
        desktop_message(ui.watches,0x1111,0,cast(s64)*hit);
        if (hit.flags&0x40)!=0 native_enqueue(cast(u32)Desktop_Action.TREE_ACTIVATE,tree_data(ui.watches,hit.handle),ui.app.table_revision);
    }
    return 0;
}

#scope_file
tree_controls :: #system_library "comctl32";
tree_user :: #system_library "user32";
Tree_Init :: (config:*Tree_Init_Config)->s32 #foreign tree_controls "InitCommonControlsEx";
Tree_Init_Config :: struct { size:u32=8; classes:u32=2; }
Tree_GetCursorPos :: (point:*Wn.POINT)->s32 #foreign tree_user "GetCursorPos";
Tree_ScreenToClient :: (window:Wn.HWND,point:*Wn.POINT)->s32 #foreign tree_user "ScreenToClient";

#scope_module
desktop_tree_init :: ()->bool { config:Tree_Init_Config; return Tree_Init(*config)!=0; }

Tree_Guarded_Item :: struct { before:u64=0x9acd123490abcdef; item:Tree_Item; after:u64=0x1234feed9876abcd; }
#assert size_of(Tree_Guarded_Item)==72;
desktop_tree_stress :: (ui:*Desktop)->bool {
    if ui.tree_nodes.count!=ui.app.table_entries.count return false;
    selected:=cast(*void)desktop_message(ui.watches,0x110a,9,0);
    first:=cast(*void)desktop_message(ui.watches,0x110a,5,0);
    if selected==null return false;
    identity:=tree_data(ui.watches,selected);
    long_label:=talloc_string(4096); for long_label long_label[it_index]=65+cast(u8)(it_index%26);
    for 0..250 {
        mark:=get_temporary_storage_mark();
        defer set_temporary_storage_mark(mark);
        probe:=Tree_Guarded_Item.{item=.{mask=4|8,handle=selected,state_mask=0xffff}};
        if desktop_message(ui.watches,0x113e,0,cast(s64)*probe.item)==0 return false;
        if probe.before!=0x9acd123490abcdef || probe.after!=0x1234feed9876abcd || probe.item.data!=identity return false;
        tree_set(ui.watches,selected,long_label,false);
        desktop_watches(ui);
        if cast(*void)desktop_message(ui.watches,0x110a,9,0)!=selected || cast(*void)desktop_message(ui.watches,0x110a,5,0)!=first return false;
    }
    print("PASS Table tree stress: % records, stable handles/scroll through 251 refreshes, 4096-byte labels and guarded Win64 item buffers.\n",ui.app.table_entries.count);
    return true;
}
