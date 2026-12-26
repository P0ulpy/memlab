desktop_script_action :: (ui:*Desktop,enable:bool) {
    selected:=desktop_message(ui.audit_list,0x188,0,0);
    if selected<0 || selected>=ui.audit_rows.count { desktop_set(ui.output,"Select a script entry first."); return; }
    entry:=ui.app.table_entries[ui.audit_rows[selected]];
    if entry.script_index<1 || entry.script_index>ui.app.scripts.count { desktop_set(ui.output,"This entry has no executable script."); return; }
    script:=ui.app.scripts[entry.script_index-1];
    if script.lua {
        desktop_set(ui.output,"Table Lua is run through script preview and run-script in Commands; it has no automatic disable action."); return;
    }
    desktop_run(ui,tprint("% %",ifx enable then "enable-script" else "disable-script",entry.script_index));
    desktop_audit_detail(ui);
}
