Lcl_Node :: struct {
    destroyed:bool;
    window:Wn.HWND; menu:*void; parent:int; kind:int;
    owned:bool; caption:string; color:u32=0xf0f0f0; foreground:u32=0x202020; brush:Wn.HBRUSH;
    prior_proc:*void;
}
Lcl_Event :: struct { id:int; kind:int; index:int; }
Lcl_State :: struct {
    nodes:[..]Lcl_Node; events:[256]Lcl_Event; count:int; overflow:bool;
    menu:*void; prior_menu:*void; context:#Context;
}
lcl_runtime:*Lua_Runtime;
lcl_registered:bool;
LCL_COMMAND :: 0x4000;
lcl_enqueue :: (id:int,kind:int,index:int=0) #no_context {
    if lcl_runtime==null || id<=0 || id>lcl_runtime.lcl.nodes.count return;
    state:=*lcl_runtime.lcl;
    if kind!=0 for *event:state.events if it_index<state.count && event.id==id && event.kind==kind { event.index=index; return; }
    if state.count>=state.events.count { state.overflow=true; return; }
    state.events[state.count]=.{id,kind,index}; state.count+=1;
}
lcl_host_command :: (window:Wn.HWND,wp:Wn.WPARAM,lp:Wn.LPARAM)->bool #c_call {
    id:=(cast,no_check(u64)wp)&0xffff;
    if id<=LCL_COMMAND || id>LCL_COMMAND+8192 return false;
    lcl_enqueue(cast(int)(id-LCL_COMMAND),0); return true;
}
lcl_window_proc :: (window:Wn.HWND,message:u32,wp:Wn.WPARAM,lp:Wn.LPARAM)->s64 #c_call {
    id:=Lcl_GetLong(window,-21);
    if lcl_runtime!=null && id>0 && id<=lcl_runtime.lcl.nodes.count {
        if message==0x10 { lcl_enqueue(id,3); Lcl_Show(window,0); return 0; }
        if message==0x111 {
            control:=(cast,no_check(u64)wp)&0xffff; notification:=wp>>16;
            if control==2 { lcl_enqueue(id,3); Lcl_Show(window,0); return 0; }
            if control>LCL_COMMAND && control<=LCL_COMMAND+8192 {
                kind:=ifx notification==0x300 || notification==1 then 1 else 0;
                component:=cast(int)(control-LCL_COMMAND);lcl_enqueue(component,kind);
                if notification==0 && component>0 && component<=lcl_runtime.lcl.nodes.count {
                    type:=lcl_runtime.lcl.nodes[component-1].kind;
                    if type==11 || type==12 lcl_enqueue(component,1);
                }
                return 0;
            }
        }
        if message==0x4e && lp!=0 {
            header:=cast(*Tree_Header)lp;
            if header.code==0xffffff9b {
                data:=cast(*Lcl_List_Notify)lp;
                if (data.changed&8)!=0 && ((data.old_state^data.new_state)&2)!=0 lcl_enqueue(cast(int)(header.id-LCL_COMMAND),2,data.item);
            }
        }
        if message==0x14 {
            node:=lcl_runtime.lcl.nodes[id-1];
            if node.brush!=null { rect:Wn.RECT; Wn.GetClientRect(window,*rect); Lcl_Fill(cast(*void)wp,*rect,node.brush); return 1; }
        }
        if message>=0x132 && message<=0x138 {
            for *node:lcl_runtime.lcl.nodes if node.window==cast(Wn.HWND)lp {
                Lcl_TextColor(cast(*void)wp,node.foreground); Lcl_BackColor(cast(*void)wp,node.color);
                if node.brush!=null return cast(s64)node.brush;
            }
        }
    }
    return Wn.DefWindowProcW(window,message,wp,lp);
}
lcl_control_proc :: (window:Wn.HWND,message:u32,wp:Wn.WPARAM,lp:Wn.LPARAM)->s64 #c_call {
    id:=Lcl_GetLong(window,-21);
    if lcl_runtime!=null && id>0 && id<=lcl_runtime.lcl.nodes.count {
        node:=lcl_runtime.lcl.nodes[id-1]; parent:=node.parent;
        if message==0x111 || message==0x4e || (message>=0x132 && message<=0x138) {
            while parent>0 && parent<=lcl_runtime.lcl.nodes.count {
                owner:=lcl_runtime.lcl.nodes[parent-1];
                if owner.kind==1 return Lcl_Send(owner.window,message,wp,lp);
                parent=owner.parent;
            }
        }
        if node.prior_proc!=null return Lcl_CallProc(node.prior_proc,window,message,wp,lp);
    }
    return Wn.DefWindowProcW(window,message,wp,lp);
}
lcl_dialog_message :: (message:*Wn.MSG)->bool {
    if lcl_runtime==null return false;
    root:=Lcl_Ancestor(message.hwnd,2);
    for node:lcl_runtime.lcl.nodes if node.kind==1 && node.window==root return Lcl_DialogMessage(root,message)!=0;
    return false;
}
Lcl_List_Notify :: struct { header:Tree_Header; item:s32; subitem:s32; new_state:u32; old_state:u32; changed:u32; x:s32; y:s32; param:s64; }
#assert size_of(Lcl_List_Notify)==64;
Lcl_List_Item :: struct { mask:u32; item:s32; subitem:s32; state:u32; state_mask:u32; text:*u16; max:s32; image:s32; param:s64; indent:s32; group:s32; columns:u32; column:*u32; formats:*s32; index:s32; }
#assert size_of(Lcl_List_Item)==88;
Lcl_Column :: struct { mask:u32; format:s32; width:s32; text:*u16; max:s32; subitem:s32; image:s32; order:s32; min:s32; default:s32; ideal:s32; }
lua_lcl_dispatch :: (state:*void)->s32 #c_call {
    runtime:=lua_current_runtime(); if runtime==null || runtime.owner==null return 0;
    push_context,defer_pop; context=lua_current_context();
    app:=runtime.owner; op:=lua_record_string(runtime,state,1);
    if op=="stamp" { value:=tprint("%:%",app.table_generation,app.table_sources.count); runtime.push_string(state,value.data,cast(u64)value.count); return 1; }
    if op=="formdata" {
        name:=lua_record_string(runtime,state,2);
        for app.table_sources {
            bytes,found,issue:=table_file_payload(it.xml,name,"Forms");
            if issue!="" return lua_record_error(runtime,state,issue);
            if found { defer free(bytes.data); runtime.push_string(state,bytes.data,cast(u64)bytes.count); return 1; }
        }
        runtime.push_nil(state); return 1;
    }
    if !app.desktop || desktop_window==null return lua_record_error(runtime,state,"CE controls require GUI mode");
    lcl_runtime=runtime; runtime.lcl.context=context;
    if op=="create" || op=="host" {
        if runtime.lcl.nodes.count>=8192 return lua_record_error(runtime,state,"CE component limit exceeded");
        name:=lua_record_string(runtime,state,2); parent:=runtime.to_integer(state,3);
        if parent<0 || parent>runtime.lcl.nodes.count return lua_record_error(runtime,state,"invalid component parent");
        node:Lcl_Node; node.parent=parent;
        owner:=desktop_window.window.handle;
        if op=="host" {
            if name=="menu" {
                if runtime.lcl.menu==null {
                    runtime.lcl.prior_menu=Lcl_GetMenu(owner); runtime.lcl.menu=Lcl_CreateMenu(); Lcl_SetMenu(owner,runtime.lcl.menu);
                }
                node.menu=runtime.lcl.menu; node.kind=2;
            } else if name=="main" node.window=owner;
            else if name=="panel4" node.window=desktop_tab_buttons[cast(int)Desktop_Tab.SCAN];
            else if name=="panel5" node.window=desktop_tab_buttons[cast(int)Desktop_Tab.MEMORY];
            else if name=="splitter1" {
                node.window=Wn.CreateWindowExW(0,native_wide("STATIC"),native_wide(""),Wn.WS_CHILD|Wn.WS_VISIBLE|0x1000,560,212,2,393,owner,null,Wn.GetModuleHandleW(null),null);
                node.owned=true; node.kind=10;
            }
            else return lua_record_error(runtime,state,"unknown host component");
        } else if name=="TMenuItem" node.kind=3;
        else {
            class:=name; style:u32=Wn.WS_CHILD|Wn.WS_VISIBLE|0x10000; ex:u32;
            if name=="TCEForm" || name=="TForm" {
                if !lcl_registered {
                    wc:Wn.WNDCLASSEXW; wc.cbSize=size_of(Wn.WNDCLASSEXW); wc.lpfnWndProc=lcl_window_proc; wc.hInstance=Wn.GetModuleHandleW(null);
                    wc.hCursor=Wn.LoadCursorW(null,cast(*s16)Wn.IDC_ARROW); wc.hbrBackground=cast(Wn.HBRUSH)16; wc.lpszClassName=native_wide("MemLabCEForm");
                    if Wn.RegisterClassExW(*wc)==0 return lua_record_error(runtime,state,"cannot register CE form class");
                    lcl_registered=true;
                }
                class="MemLabCEForm"; style=Wn.WS_OVERLAPPEDWINDOW|Wn.WS_CLIPCHILDREN; node.kind=1;
            } else {
                if parent>0 owner=runtime.lcl.nodes[parent-1].window;
                if name=="TCEListView" || name=="TListView" { class="SysListView32"; style|=1|8|0x800000|0x200000; node.kind=4; }
                else if name=="TCEEdit" || name=="TEdit" { class="EDIT"; style|=0x80|0x800000; node.kind=5; }
                else if name=="TCEMemo" || name=="TMemo" { class="EDIT"; style|=0x4|0x40|0x80|0x1000|0x800000|0x300000; node.kind=6; }
                else if name=="TCEComboBox" || name=="TComboBox" { class="COMBOBOX"; style|=3|0x200000; node.kind=7; }
                else if name=="TCEButton" || name=="TButton" || name=="TCEPanel" || name=="TPanel" {
                    class="BUTTON"; node.kind=8;
                    if name=="TCEPanel" || name=="TPanel" ex|=0x10000;
                }
                else if name=="TCELabel" || name=="TLabel" { class="STATIC"; style&=~cast(u32)0x10000; node.kind=9; }
                else if name=="TCECheckBox" || name=="TCheckBox" { class="BUTTON";style|=3;node.kind=11; }
                else if name=="TCERadioButton" || name=="TRadioButton" { class="BUTTON";style|=9;node.kind=12; }
                else if name=="TCEGroupBox" || name=="TGroupBox" { class="BUTTON";style|=7;ex|=0x10000;node.kind=13; }
                else if name=="TCEListBox" || name=="TListBox" { class="LISTBOX";style|=1|0x800000|0x200000;node.kind=14; }
                else return lua_record_error(runtime,state,tprint("unsupported CE component class: %",name));
            }
            node.window=Wn.CreateWindowExW(ex,native_wide(class),native_wide(""),style,80,80,300,120,owner,ifx node.kind==1 then null else cast(Wn.HMENU)(LCL_COMMAND+runtime.lcl.nodes.count+1),Wn.GetModuleHandleW(null),null);
            if node.window==null return lua_record_error(runtime,state,tprint("cannot create CE control: %",name));
            node.owned=true;
            if node.kind==1 Lcl_SetLong(node.window,-21,runtime.lcl.nodes.count+1);
            Lcl_Send(node.window,0x30,cast(u64)desktop_theme.text,1);
            if node.kind==4 {
                column:Lcl_Column; column.mask=1|2|4; column.width=120; column.text=native_wide("ID");
                Lcl_Send(node.window,0x1061,0,cast(s64)*column); column.width=360; column.text=native_wide("Name"); Lcl_Send(node.window,0x1061,1,cast(s64)*column);
                Lcl_Send(node.window,0x1036,0x20,0x20); // full-row selection
            }
        }
        array_add(*runtime.lcl.nodes,node);
        if node.owned && node.kind!=1 {
            Lcl_SetLong(node.window,-21,runtime.lcl.nodes.count);
            runtime.lcl.nodes[runtime.lcl.nodes.count-1].prior_proc=cast(*void)Lcl_SetLong(node.window,-4,cast(s64)cast(*void)lcl_control_proc);
        }
        data:=cast(*Lua_Component)runtime.new_userdata(state,size_of(Lua_Component)); data.*=.{kind=7,id=cast(u64)runtime.lcl.nodes.count};
        runtime.get_field(state,-10002,"_mlLclMeta\0".data); runtime.set_metatable(state,-2); return 1;
    }
    if runtime.type(state,2)!=7 || runtime.length(state,2)!=size_of(Lua_Component) return lua_record_error(runtime,state,"expected a CE component");
    identity:=cast(*Lua_Component)runtime.to_userdata(state,2);
    if identity==null || identity.magic!=0x4d4c434f4d503031 || identity.kind!=7 || identity.id==0 || identity.id>cast(u64)runtime.lcl.nodes.count return lua_record_error(runtime,state,"invalid CE component");
    node:=*runtime.lcl.nodes[identity.id-1]; window:=node.window;
    if node.destroyed return lua_record_error(runtime,state,"CE component was destroyed");
    if op=="destroy" {
        if !node.owned && node.kind!=3 return lua_record_error(runtime,state,"cannot destroy a MemLab host control");
        if node.kind==3 && node.menu!=null { Lcl_DeleteMenu(node.menu,cast(u32)(LCL_COMMAND+identity.id),0);Lcl_DrawMenu(desktop_window.window.handle); }
        else if window!=null && Lcl_IsWindow(window)!=0 && Wn.DestroyWindow(window)==0 return lua_record_error(runtime,state,"cannot destroy native control");
        node.destroyed=true;node.owned=false;node.window=null;node.menu=null;
        free(node.caption);node.caption="";if node.brush!=null { Wn.DeleteObject(node.brush);node.brush=null; }
        runtime.push_boolean(state,1);return 1;
    }
    if op=="parent" {
        parent:=runtime.to_integer(state,3);
        if !node.owned || node.kind==1 || node.kind==3 || parent<1 || parent>runtime.lcl.nodes.count return lua_record_error(runtime,state,"invalid live control parent");
        target:=runtime.lcl.nodes[parent-1];
        if target.destroyed || target.window==null || (target.kind!=0 && target.kind!=1 && target.kind!=8 && target.kind!=13) return lua_record_error(runtime,state,"parent must be a live window container");
        cursor:=cast(int)parent;steps:=0;
        while cursor>0 {
            if cursor==cast(int)identity.id || steps>=8192 return lua_record_error(runtime,state,"cyclic control parent");
            cursor=runtime.lcl.nodes[cursor-1].parent;steps+=1;
        }
        if Lcl_SetParent(window,target.window)==null return lua_record_error(runtime,state,"native reparent failed");
        node.parent=cast(int)parent;runtime.push_boolean(state,1);return 1;
    }
    if op=="id" { runtime.push_integer(state,cast(s64)identity.id); return 1; }
    if op=="handle" { runtime.push_integer(state,cast(s64)window); return 1; }
    if op=="text" {
        value:=ifx window==null then node.caption else desktop_text(window);
        runtime.push_string(state,value.data,cast(u64)value.count); return 1;
    }
    if op=="settext" {
        value:=lua_record_string(runtime,state,3); free(node.caption); node.caption=copy_string(value);
        if window!=null Lcl_SetText(window,native_wide(value));
        if node.kind==3 && node.menu!=null { Lcl_ModifyMenu(node.menu,cast(u32)(LCL_COMMAND+identity.id),0,LCL_COMMAND+identity.id,native_wide(value)); Lcl_DrawMenu(desktop_window.window.handle); }
    } else if op=="addmenu" {
        child:=cast(*Lua_Component)runtime.to_userdata(state,3);
        if node.kind!=2 || child==null || child.id==0 || child.id>cast(u64)runtime.lcl.nodes.count return lua_record_error(runtime,state,"invalid menu item");
        item:=*runtime.lcl.nodes[child.id-1]; item.menu=node.menu;
        Lcl_AppendMenu(node.menu,0,LCL_COMMAND+child.id,native_wide(item.caption)); Lcl_DrawMenu(desktop_window.window.handle);
    } else if op=="show" || op=="hide" Lcl_Show(window,cast(s32)(ifx op=="show" then 5 else 0));
    else if op=="focus" { Lcl_Foreground(window); Lcl_Focus(window); }
    else if op=="topmost" Lcl_Position(window,cast(Wn.HWND)(ifx runtime.to_boolean(state,3)!=0 then -1 else -2),0,0,0,0,3);
    else if op=="visible" { runtime.push_boolean(state,cast(s32)((Lcl_GetLong(window,-16)&Wn.WS_VISIBLE)!=0)); return 1; }
    else if op=="enabled" { runtime.push_boolean(state,cast(s32)((Lcl_GetLong(window,-16)&0x8000000)==0));return 1; }
    else if op=="setenabled" Lcl_Enable(window,runtime.to_boolean(state,3));
    else if op=="getreadonly" {
        if node.kind!=5 && node.kind!=6 && node.kind!=4 return lua_record_error(runtime,state,"ReadOnly requires an edit, memo or list view");
        style:=Lcl_GetLong(window,-16);
        runtime.push_boolean(state,cast(s32)(ifx node.kind==4 then (style&0x200)==0 else (style&0x800)!=0));return 1;
    }
    else if op=="readonly" {
        if node.kind!=5 && node.kind!=6 && node.kind!=4 return lua_record_error(runtime,state,"ReadOnly requires an edit, memo or list view");
        if node.kind==4 {
            style:=Lcl_GetLong(window,-16);readonly:=runtime.to_boolean(state,3)!=0;
            Lcl_SetLong(window,-16,ifx readonly then style&~cast(s64)0x200 else style|0x200);
        } else Lcl_Send(window,0xcf,cast(u64)(runtime.to_boolean(state,3)!=0),0);
    }
    else if op=="checked" {
        if node.kind!=11 && node.kind!=12 return lua_record_error(runtime,state,"Checked requires a checkbox or radio button");
        runtime.push_boolean(state,cast(s32)(Lcl_Send(window,0xf0,0,0)==1));return 1;
    }
    else if op=="setchecked" {
        if node.kind!=11 && node.kind!=12 return lua_record_error(runtime,state,"Checked requires a checkbox or radio button");
        value:=cast(u64)(runtime.to_boolean(state,3)!=0);old:=Lcl_Send(window,0xf0,0,0);Lcl_Send(window,0xf1,value,0);
        if node.kind==12 && value!=0 for *other:runtime.lcl.nodes if other!=node && other.kind==12 && other.parent==node.parent && Lcl_Send(other.window,0xf0,0,0)!=0 {
            Lcl_Send(other.window,0xf1,0,0);lcl_enqueue(it_index+1,1);
        }
        if old!=cast(s64)value lcl_enqueue(cast(int)identity.id,1);
    }
    else if op=="bounds" {
        rect:Wn.RECT; Wn.GetWindowRect(window,*rect);
        for value:s32.[rect.left,rect.top,rect.right-rect.left,rect.bottom-rect.top] runtime.push_integer(state,value); return 4;
    } else if op=="move" {
        x:=runtime.to_integer(state,3); y:=runtime.to_integer(state,4); width:=runtime.to_integer(state,5); height:=runtime.to_integer(state,6);
        if x< -32768 || x>32767 || y< -32768 || y>32767 || width<0 || width>32767 || height<0 || height>32767 return lua_record_error(runtime,state,"invalid CE component bounds");
        if node.kind==7 height=max(height,cast(s64)260);
        Lcl_Move(window,cast(s32)x,cast(s32)y,cast(s32)width,cast(s32)height,1);
    } else if op=="color" || op=="fontcolor" {
        value:=cast,no_check(u32)runtime.to_integer(state,3); if (value&0x80000000)!=0 value=0x202020;
        if op=="color" { node.color=value; if node.brush!=null Wn.DeleteObject(node.brush); node.brush=Wn.CreateSolidBrush(value); }
        else node.foreground=value;
        if node.kind==4 { Lcl_Send(window,0x1024,0,node.foreground); Lcl_Send(window,0x1026,0,node.color); Lcl_Send(window,0x1001,0,node.color); }
        Lcl_Invalidate(window,null,1);
    } else if op=="index" {
        value:=ifx node.kind==7 then Lcl_Send(window,0x147,0,0) else ifx node.kind==14 then Lcl_Send(window,0x188,0,0) else Lcl_Send(window,0x100c,0xffffffffffffffff,2);
        runtime.push_integer(state,value); return 1;
    } else if op=="setindex" {
        index:=runtime.to_integer(state,3);
        if node.kind==7 Lcl_Send(window,0x14e,cast,no_check(u64)index,0);
        else if node.kind==14 Lcl_Send(window,0x186,cast,no_check(u64)index,0);
        else { item:Lcl_List_Item; item.state_mask=3; item.state=3; Lcl_Send(window,0x102b,cast,no_check(u64)index,cast(s64)*item); }
    } else if op=="comboadd" Lcl_Send(window,ifx node.kind==14 then cast(u32)0x180 else cast(u32)0x143,0,cast(s64)native_wide(lua_record_string(runtime,state,3)));
    else if op=="stringsclear" Lcl_Send(window,ifx node.kind==14 then cast(u32)0x184 else cast(u32)0x14b,0,0);
    else if op=="stringscount" { runtime.push_integer(state,Lcl_Send(window,ifx node.kind==14 then cast(u32)0x18b else cast(u32)0x146,0,0));return 1; }
    else if op=="stringitem" {
        index:=runtime.to_integer(state,3);if index<0 return lua_record_error(runtime,state,"invalid item index");
        length:=Lcl_Send(window,ifx node.kind==14 then cast(u32)0x18a else cast(u32)0x149,cast(u64)index,0);
        if length<0 || length>32767 return lua_record_error(runtime,state,"item index/length out of bounds");
        wide:=cast(*u16)talloc((length+1)*2);Lcl_Send(window,ifx node.kind==14 then cast(u32)0x189 else cast(u32)0x148,cast(u64)index,cast(s64)wide);
        text,ok:=wide_to_utf8(wide,length);if !ok return lua_record_error(runtime,state,"invalid item text");runtime.push_string(state,text.data,cast(u64)text.count);return 1;
    }
    else if op=="listclear" Lcl_Send(window,0x1009,0,0);
    else if op=="listadd" {
        item:Lcl_List_Item; item.mask=1; item.item=cast(s32)Lcl_Send(window,0x1004,0,0); item.text=native_wide("");
        value:=Lcl_Send(window,0x104d,0,cast(s64)*item); runtime.push_integer(state,value); return 1;
    } else if op=="listtext" {
        index:=runtime.to_integer(state,3); sub:=runtime.to_integer(state,4); text:=lua_record_string(runtime,state,5);
        item:Lcl_List_Item; item.subitem=cast(s32)sub; item.text=native_wide(text); Lcl_Send(window,0x1074,cast(u64)index,cast(s64)*item);
    } else if op=="selected" {
        value:=Lcl_Send(window,0x102c,cast,no_check(u64)runtime.to_integer(state,3),2); runtime.push_boolean(state,cast(s32)(value!=0)); return 1;
    } else if op=="redraw" {
        redraw:=runtime.to_boolean(state,3)!=0; Lcl_Send(window,0xb,cast(u64)redraw,0);
        if redraw Lcl_Invalidate(window,null,1);
    }
    else return lua_record_error(runtime,state,tprint("unsupported native CE control operation: %",op));
    runtime.push_boolean(state,1); return 1;
}
lua_lcl_pump :: (app:*Inspector)->string {
    runtime:=*app.lua; if runtime.state==null return "";
    if runtime.lcl.overflow { runtime.lcl.overflow=false; runtime.lcl.count=0; return "CE control event queue overflow"; }
    count:=runtime.lcl.count; events:=runtime.lcl.events; runtime.lcl.count=0;
    for 0..count-1 {
        event:=events[it]; issue:=lua_execute(runtime,*app.region,tprint("_mlLclEvent(%,%,%)",event.id,event.kind,event.index),*app.assembler);
        if issue!="" return issue;
    }
    return "";
}
lua_lcl_close :: (runtime:*Lua_Runtime) {
    if runtime.lcl.menu!=null {
        if desktop_window!=null && Lcl_IsWindow(desktop_window.window.handle)!=0 Lcl_SetMenu(desktop_window.window.handle,runtime.lcl.prior_menu);
        Lcl_DestroyMenu(runtime.lcl.menu);
    }
    for node:runtime.lcl.nodes if node.owned && node.kind==1 && Lcl_IsWindow(node.window)!=0 Wn.DestroyWindow(node.window);
    for node:runtime.lcl.nodes if node.owned && node.kind!=1 && Lcl_IsWindow(node.window)!=0 Wn.DestroyWindow(node.window);
    for node:runtime.lcl.nodes { free(node.caption); if node.brush!=null Wn.DeleteObject(node.brush); }
    array_free(runtime.lcl.nodes); runtime.lcl=.{};
    if lcl_runtime==runtime { lcl_runtime=null; native_external_command_hook=null; native_external_dialog_hook=null; }
}
lua_lcl_gui_test :: (ui:*Desktop,path:string,runtime_path:string)->bool {
    if !desktop_run(ui,tprint("lua-runtime \"%\"",runtime_path)) || !desktop_run(ui,tprint("open \"%\"",path)) return false;
    source::#string LUA
local f=ItemGib
assert(type(f)=='userdata' and f.ComponentCount>=25 and f.Handle~=0)
assert(type(getMainForm().Menu.Items)=='userdata')
local m=createMenuItem(getMainForm().Menu.Items);m.Caption='Owned test';getMainForm().Menu.Items.add(m)
local items=f.CEListView1.Items;items.Clear();local row=items.Add();row.Caption='10102';row.SubItems.Text='Smithing Stone [3]'
assert(items.Count==1 and items[0].Caption=='10102' and items[0].SubItems[0]=='Smithing Stone [3]')
f.CEComboBox1.ItemIndex=3; f.QuantityText.Text='4';f.IDText.Text='10102'
assert(f.CEComboBox1.ItemIndex==3 and f.QuantityText.Text=='4' and f.IDText.Text=='10102')
owned_clicks=0
f.CEPanel3.OnClick=function(sender) assert(sender==f.CEPanel3); owned_clicks=owned_clicks+1 end
sendMessage(f.CEPanel3.Handle,0xf5,0,0)
owned_form=createForm(false);owned_form.Caption='Owned control regression'
owned_group=createGroupBox(owned_form);owned_group.Caption='State';owned_group.Width=260;owned_group.Height=160
owned_check=createCheckBox(owned_group);owned_check.Caption='Enabled';owned_check.Width=150
owned_changes=0;owned_checks=0
owned_check.OnClick=function(sender) assert(sender==owned_check);owned_checks=owned_checks+1 end
owned_check.OnChange=function(sender) assert(sender==owned_check);owned_changes=owned_changes+1 end
assert(owned_check.Parent==owned_group and not owned_check.Checked)
owned_check.Checked=true;assert(owned_check.Checked)
owned_check.Enabled=false;assert(not owned_check.Enabled);owned_check.Enabled=true;assert(owned_check.Enabled)
owned_radio=createRadioButton(owned_group);owned_radio.Top=35;owned_radio.Checked=true;assert(owned_radio.Checked)
owned_radio2=createRadioButton(owned_group);owned_radio2.Top=55;owned_radio2.Checked=true;assert(owned_radio2.Checked and not owned_radio.Checked)
owned_edit=createEdit(owned_group);owned_edit.Top=70;owned_edit.ReadOnly=true
assert(owned_edit.ReadOnly)
sendMessage(owned_edit.Handle,0x102,65,0);assert(owned_edit.Text=='')
owned_edit.ReadOnly=false;sendMessage(owned_edit.Handle,0x102,65,0);assert(owned_edit.Text=='A' and not owned_edit.ReadOnly)
owned_combo=createComboBox(owned_form);owned_combo.Top=180;owned_combo.Items.Text='first\nsecond'
owned_combo.ItemIndex=1;assert(owned_combo.ItemIndex==1 and owned_combo.Items.Count==2)
assert(sendMessage(owned_combo.Handle,0x146,0,0)==2)
owned_list=createListBox(owned_form);owned_list.Top=220;owned_list.Items.add('one');owned_list.Items.add('two')
owned_list.ItemIndex=1;assert(owned_list.ItemIndex==1 and sendMessage(owned_list.Handle,0x18b,0,0)==2)
owned_list.Items[1]='replaced';assert(owned_list.Items[1]=='replaced')
owned_other=createForm(false);owned_other.Caption='Reparent regression'
owned_host=createButton(getMainForm());assert(owned_host.Owner==getMainForm());owned_host.destroy()
owned_life=createGroupBox(owned_form);owned_child=createButton(owned_life);owned_child.setPosition(12,13);owned_child.setSize(90,25)
local x,y=owned_child.getPosition();local w,h=owned_child.getSize();assert(x==12 and y==13 and w==90 and h==25)
local prior=owned_life.ComponentCount;owned_child.Parent=owned_other
assert(owned_child.Parent==owned_other and owned_child.Owner==owned_life and owned_life.ComponentCount==prior)
owned_child.setParent(owned_life);assert(owned_child.Parent==owned_life)
assert(not pcall(function() owned_life.Parent=owned_child end))
owned_child.Parent=owned_other
owned_dead=0;owned_child.OnDestroy=function() owned_dead=owned_dead+1 end
owned_life.destroy();assert(owned_dead==1 and not pcall(function() return owned_child.Handle end))
owned_extra=createListBox(owned_other);owned_extra.Items.add('owned');owned_strings=owned_extra.Items
owned_other.destroy();assert(not pcall(function() return owned_strings.Count end))
owned_bad=createForm(false);owned_bad_child=createButton(owned_bad)
owned_bad_child.OnDestroy=function() error('owned destruction error') end
assert(not pcall(owned_bad.destroy));assert(not pcall(function() return owned_bad.Handle end))
assert(not pcall(createComponentClass,'NoSuchComponent',owned_form))
LUA;
    issue:=lua_execute(*ui.app.lua,*ui.app.region,source,*ui.app.assembler);
    if issue=="" issue=lua_lcl_pump(ui.app);
    if issue=="" issue=lua_execute(*ui.app.lua,*ui.app.region,"assert(owned_clicks==1 and owned_changes==1);sendMessage(owned_check.Handle,0xf5,0,0)",*ui.app.assembler);
    if issue=="" issue=lua_lcl_pump(ui.app);
    if issue=="" issue=lua_execute(*ui.app.lua,*ui.app.region,"assert(not owned_check.Checked and owned_checks==1 and owned_changes==2);owned_form.destroy()",*ui.app.assembler);
    if issue=="" {
        inline_source:=item_inline_source(ui.app); ui.app.assembler.lua=*ui.app.lua;
        if inline_source=="" issue="original initializer LuaCall not found";
        else { _,problem:=aa_expand_lua(*ui.app.assembler,*ui.app.region,inline_source,true); issue=problem; }
        if issue=="" issue=lua_execute(*ui.app.lua,*ui.app.region,"assert(compactmenuitem.Caption=='Full View Mode'); assert(not getMainForm().Panel4.Visible); sendMessage(getMainForm().Handle,0x111,0x4000+_mlLcl('id',compactmenuitem),0)",*ui.app.assembler);
        if issue=="" issue=lua_lcl_pump(ui.app);
        if issue=="" issue=lua_execute(*ui.app.lua,*ui.app.region,"assert(compactmenuitem.Caption=='Compact View Mode' and getMainForm().Panel4.Visible and getMainForm().Panel5.Visible)",*ui.app.assembler);
    }
    if issue=="" && ui.app.lua.modern {
        // Reviewed UI-only section; never invoke original Give on this host.
        original:=item_ui_source(ui.app);
        if original=="" issue="original ItemGib UI section not found";
        else issue=lua_execute(*ui.app.lua,*ui.app.region,original,*ui.app.assembler);
        if issue=="" issue=lua_execute(*ui.app.lua,*ui.app.region,"ItemGib.Show(); sendMessage(ItemGib.CEButton3.Handle,0xf5,0,0)",*ui.app.assembler);
        if issue=="" issue=lua_lcl_pump(ui.app);
        if issue=="" issue=lua_execute(*ui.app.lua,*ui.app.region,"ItemGib.CEEdit1.Text='10102'; sendMessage(ItemGib.CEPanel1.Handle,0xf5,0,0)",*ui.app.assembler);
        if issue=="" issue=lua_lcl_pump(ui.app);
        if issue=="" issue=lua_execute(*ui.app.lua,*ui.app.region,"local rows=ItemGib.CEListView1.Items;assert(rows.Count==1 and rows[0].Caption=='10102' and rows[0].SubItems[0]=='Smithing Stone [3]'); assert(ItemGib.CEComboBox2.ItemIndex==0 and ItemGib.CEComboBox3.ItemIndex==0 and ConvertTypeIndexTable[4]==4); rows[0].Selected=true",*ui.app.assembler);
        if issue=="" issue=lua_lcl_pump(ui.app);
        if issue=="" issue=lua_execute(*ui.app.lua,*ui.app.region,"assert(ItemGib.IDText.Text=='10102'); ItemGib.Hide()",*ui.app.assembler);
    }
    if issue!="" { print("FAIL CE form GUI: %\n",issue); return false; }
    print("PASS original ItemGib form: real controls/menu, dropdowns, rows, edits, queued owned Give event; Lua 5.3 also validates original Show/Goods/Search/selection callbacks. No native grant executed.\n");
    return true;
}
item_ui_source :: (app:*Inspector)->string {
    for entry:app.table_entries if entry.source_id=="1337092247" && entry.script_index>0 {
        source:=app.scripts[entry.script_index-1].source; first:= -1;
        start::"ConvertTypeIndexTable = {"; finish::"function GetParamBasePtr()";
        for 0..source.count-1 {
            if first<0 && it+start.count<=source.count && slice(source,it,start.count)==start first=it;
            if first>=0 && it+finish.count<=source.count && slice(source,it,finish.count)==finish return slice(source,first,it-first);
        }
    }
    return "";
}
item_inline_source :: (app:*Inspector)->string {
    for entry:app.table_entries if entry.source_id=="1337092247" && entry.script_index>0 {
        source:=app.scripts[entry.script_index-1].source; at:=0;
        while at<source.count {
            end:=at; while end<source.count && source[end]!=10 end+=1;
            line:=trim_space(slice(source,at,end-at)); at=end+1;
            if line.count>8 && aa_lower(slice(line,0,8))=="luacall(" return line;
        }
    }
    return "";
}
#scope_file
lcuser :: #system_library "user32";
lcgdi :: #system_library "gdi32";
Lcl_Send :: (window:Wn.HWND,message:u32,wp:u64,lp:s64)->s64 #foreign lcuser "SendMessageW";
Lcl_Ancestor :: (window:Wn.HWND,flags:u32)->Wn.HWND #foreign lcuser "GetAncestor";
Lcl_DialogMessage :: (window:Wn.HWND,message:*Wn.MSG)->s32 #foreign lcuser "IsDialogMessageW";
Lcl_CallProc :: (previous:*void,window:Wn.HWND,message:u32,wp:u64,lp:s64)->s64 #foreign lcuser "CallWindowProcW";
Lcl_GetLong :: (window:Wn.HWND,index:s32)->s64 #foreign lcuser "GetWindowLongPtrW";
Lcl_SetLong :: (window:Wn.HWND,index:s32,value:s64)->s64 #foreign lcuser "SetWindowLongPtrW";
Lcl_SetText :: (window:Wn.HWND,text:*u16)->s32 #foreign lcuser "SetWindowTextW";
Lcl_Move :: (window:Wn.HWND,x:s32,y:s32,w:s32,h:s32,repaint:s32)->s32 #foreign lcuser "MoveWindow";
Lcl_Show :: (window:Wn.HWND,show:s32)->s32 #foreign lcuser "ShowWindow";
Lcl_Focus :: (window:Wn.HWND)->Wn.HWND #foreign lcuser "SetFocus";
Lcl_Enable :: (window:Wn.HWND,enabled:s32)->s32 #foreign lcuser "EnableWindow";
Lcl_SetParent :: (window:Wn.HWND,parent:Wn.HWND)->Wn.HWND #foreign lcuser "SetParent";
Lcl_DeleteMenu :: (menu:*void,item:u32,flags:u32)->s32 #foreign lcuser "DeleteMenu";
Lcl_Foreground :: (window:Wn.HWND)->s32 #foreign lcuser "SetForegroundWindow";
Lcl_Position :: (window:Wn.HWND,after:Wn.HWND,x:s32,y:s32,w:s32,h:s32,flags:u32)->s32 #foreign lcuser "SetWindowPos";
Lcl_CreateMenu :: ()->*void #foreign lcuser "CreateMenu";
Lcl_GetMenu :: (window:Wn.HWND)->*void #foreign lcuser "GetMenu";
Lcl_SetMenu :: (window:Wn.HWND,menu:*void)->s32 #foreign lcuser "SetMenu";
Lcl_DestroyMenu :: (menu:*void)->s32 #foreign lcuser "DestroyMenu";
Lcl_AppendMenu :: (menu:*void,flags:u32,id:u64,text:*u16)->s32 #foreign lcuser "AppendMenuW";
Lcl_ModifyMenu :: (menu:*void,item:u32,flags:u32,id:u64,text:*u16)->s32 #foreign lcuser "ModifyMenuW";
Lcl_DrawMenu :: (window:Wn.HWND)->s32 #foreign lcuser "DrawMenuBar";
Lcl_IsWindow :: (window:Wn.HWND)->s32 #foreign lcuser "IsWindow";
Lcl_IsVisible :: (window:Wn.HWND)->s32 #foreign lcuser "IsWindowVisible";
Lcl_Invalidate :: (window:Wn.HWND,rect:*Wn.RECT,erase:s32)->s32 #foreign lcuser "InvalidateRect";
Lcl_Fill :: (dc:*void,rect:*Wn.RECT,brush:Wn.HBRUSH)->s32 #foreign lcuser "FillRect";
Lcl_TextColor :: (dc:*void,color:u32)->u32 #foreign lcgdi "SetTextColor";
Lcl_BackColor :: (dc:*void,color:u32)->u32 #foreign lcgdi "SetBkColor";
