Prompt_Response :: struct { accepted:bool; index:s64= -1; text:string; error:string; }
Prompt_State :: struct {
    window:Wn.HWND; edit:Wn.HWND; list:Wn.HWND; label:Wn.HWND; ok:Wn.HWND; cancel:Wn.HWND;
    items:[]string; selection:bool; custom:bool; done:bool; accepted:bool;
}
prompt_registered:bool;
prompt_context:#Context;
prompt_text :: (window:Wn.HWND)->string {
    count:=Prompt_TextLength(window); if count<0 || count>4096 return "";
    wide:=cast(*u16)talloc((cast(int)count+1)*2);
    read:=Prompt_ReadText(window,wide,count+1);
    text,ok:=wide_to_utf8(wide,read); if !ok return ""; return text;
}
prompt_filter :: (dialog:*Prompt_State) {
    if dialog.list==null return;
    mark:=get_temporary_storage_mark(); defer set_temporary_storage_mark(mark);
    query:=aa_lower(prompt_text(dialog.edit));
    Prompt_Message(dialog.list,0x0b,0,0); // WM_SETREDRAW
    Prompt_Message(dialog.list,0x184,0,0); // LB_RESETCONTENT
    for dialog.items {
        if query!="" && !Prompt_String.contains(aa_lower(it),query) continue;
        at:=Prompt_Message(dialog.list,0x180,0,cast(s64)native_wide(it));
        if at>=0 Prompt_Message(dialog.list,0x19a,cast(u64)at,it_index); // LB_SETITEMDATA: original index
    }
    Prompt_Message(dialog.list,0x186,0,0); Prompt_Message(dialog.list,0x0b,1,0);
    Prompt_Invalidate(dialog.list,null,1);
}
prompt_layout :: (dialog:*Prompt_State) {
    if dialog.edit==null return;
    bounds:Wn.RECT; Wn.GetClientRect(dialog.window,*bounds);
    width:=bounds.right; height:=bounds.bottom;
    Prompt_Move(dialog.label,20,16,max(cast(s32)20,width-40),48,1);
    Prompt_Move(dialog.edit,20,70,max(cast(s32)20,width-40),28,1);
    if dialog.list!=null Prompt_Move(dialog.list,20,110,max(cast(s32)20,width-40),max(cast(s32)28,height-174),1);
    Prompt_Move(dialog.ok,max(cast(s32)20,width-220),height-48,92,28,1);
    Prompt_Move(dialog.cancel,max(cast(s32)116,width-116),height-48,96,28,1);
}
prompt_window_proc :: (window:Wn.HWND,message:u32,wp:Wn.WPARAM,lp:Wn.LPARAM)->s64 #c_call {
    push_context,defer_pop; context=prompt_context;
    dialog:=cast(*Prompt_State)Prompt_GetLong(window,-21);
    if dialog!=null {
        if message==0x10 { dialog.done=true; return 0; }
        if message==0x05 { prompt_layout(dialog); return 0; }
        if message==0x24 && lp!=0 {
            // MINMAXINFO has five POINT fields, all 32-bit coordinates.
            coordinates:=cast(*s32)lp; coordinates[6]=400; coordinates[7]=cast(s32)(ifx dialog.selection then 320 else 220); return 0;
        }
        if message==0x111 {
            control:=(cast,no_check(u64)wp)&0xffff; notification:=wp>>16;
            if control==101 && notification==0x300 { prompt_filter(dialog); return 0; }
            if control==2 { dialog.done=true; return 0; }
            if control==1 || (control==102 && notification==2) {
                if dialog.selection && !dialog.custom && Prompt_Message(dialog.list,0x188,0,0)<0 return 0;
                dialog.accepted=true; dialog.done=true; return 0;
            }
        }
    }
    return Wn.DefWindowProcW(window,message,wp,lp);
}
native_prompt :: (owner:Wn.HWND,title:string,label:string,initial:string,items:[]string,selection:bool,custom:bool,test:int=0)->Prompt_Response {
    response:Prompt_Response;
    previous_context:=prompt_context; prompt_context=context; defer prompt_context=previous_context;
    if initial.count>4096 || items.count>65536 { response.error="dialog input exceeds limits"; return response; }
    if !prompt_registered {
        wc:Wn.WNDCLASSEXW; wc.cbSize=size_of(Wn.WNDCLASSEXW); wc.lpfnWndProc=prompt_window_proc;
        wc.hInstance=Wn.GetModuleHandleW(null); wc.hCursor=Wn.LoadCursorW(null,cast(*s16)Wn.IDC_ARROW);
        wc.hbrBackground=cast(Wn.HBRUSH)16; wc.lpszClassName=native_wide("MemLabPromptWindow");
        if Wn.RegisterClassExW(*wc)==0 { response.error="could not register dialog window"; return response; }
        prompt_registered=true;
    }
    dialog:Prompt_State; dialog.items=items; dialog.selection=selection; dialog.custom=custom;
    dialog.window=Wn.CreateWindowExW(0x00010001,native_wide("MemLabPromptWindow"),native_wide(title),0x00cf0000|Wn.WS_CLIPCHILDREN,
        150,120,620,cast(s32)(ifx selection then 540 else 240),owner,null,Wn.GetModuleHandleW(null),null);
    if dialog.window==null { response.error="could not create input dialog"; return response; }
    defer Wn.DestroyWindow(dialog.window);
    Prompt_SetLong(dialog.window,-21,cast(s64)*dialog);
    font:=Prompt_GetStockObject(17);
    dialog.label=prompt_control(*dialog,"STATIC",label,0,100,font);
    dialog.edit=prompt_control(*dialog,"EDIT",initial,0x10000|0x80|0x00800000,101,font);
    Prompt_Message(dialog.edit,0xc5,4096,0); // EM_SETLIMITTEXT
    if selection dialog.list=prompt_control(*dialog,"LISTBOX","",0x10000|0x00800000|0x00200000|0x0001|0x0100,102,font);
    dialog.ok=prompt_control(*dialog,"BUTTON","OK",0x10000|1,1,font);
    dialog.cancel=prompt_control(*dialog,"BUTTON","Cancel",0x10000,2,font);
    if dialog.edit==null || dialog.label==null || dialog.ok==null || dialog.cancel==null || (selection && dialog.list==null) {
        response.error="could not create input controls"; return response;
    }
    prompt_filter(*dialog); prompt_layout(*dialog);
    owner_enabled:=owner!=null && Prompt_IsEnabled(owner)!=0;
    if owner_enabled Prompt_Enable(owner,0);
    defer if owner_enabled { Prompt_Enable(owner,1); Prompt_SetForeground(owner); }
    if test==0 Wn.ShowWindow(dialog.window,Wn.SW_SHOW);
    Prompt_SetFocus(dialog.edit); Prompt_Message(dialog.edit,0xb1,0,-1);
    if test!=0 {
        if test==3 Prompt_SetText(dialog.edit,native_wide("tw"));
        if test==4 Prompt_SetText(dialog.edit,native_wide("custom text"));
        // Exercise Enter/Escape through the real dialog keyboard-navigation path.
        Prompt_Post(dialog.edit,0x100,ifx test==2 then 27 else 13,0);
    }
    while !dialog.done {
        message:Wn.MSG; result:=Prompt_GetMessage(*message,null,0,0);
        if result<=0 {
            if result==0 Prompt_PostQuit(cast(s32)message.wParam);
            else response.error="dialog message pump failed";
            break;
        }
        if message.message==0x100 && message.wParam==65 && Wn.GetAsyncKeyState(17)<0 && message.hwnd==dialog.edit {
            Prompt_Message(dialog.edit,0xb1,0,-1); continue;
        }
        if Prompt_IsDialogMessage(dialog.window,*message)==0 { Wn.TranslateMessage(*message); Wn.DispatchMessageW(*message); }
    }
    response.accepted=dialog.accepted;
    if dialog.accepted {
        response.text=prompt_text(dialog.edit);
        if selection {
            row:=Prompt_Message(dialog.list,0x188,0,0);
            if row>=0 {
                at:=Prompt_Message(dialog.list,0x199,cast(u64)row,0);
                if at>=0 && at<items.count { response.index=at; response.text=items[at]; }
            }
        }
    }
    return response;
}
prompt_control :: (dialog:*Prompt_State,class:string,text:string,flags:u32,id:s64,font:Wn.HANDLE)->Wn.HWND {
    window:=Wn.CreateWindowExW(0,native_wide(class),native_wide(text),Wn.WS_CHILD|Wn.WS_VISIBLE|flags,
        0,0,100,24,dialog.window,cast(Wn.HMENU)id,Wn.GetModuleHandleW(null),null);
    if window!=null Prompt_Message(window,0x30,cast(u64)font,1);
    return window;
}
prompt_tests :: ()->bool {
    text:=native_prompt(null,"Input","Enter value","initial value",.{},false,false,1);
    if text.error!="" || !text.accepted || text.text!="initial value" return false;
    cancel:=native_prompt(null,"Input","Cancel","unused",.{},false,false,2);
    if cancel.error!="" || cancel.accepted || cancel.text!="" return false;
    items:=string.["one","two","three"];
    selected:=native_prompt(null,"Select","Search","",items,true,false,3);
    if selected.error!="" || !selected.accepted || selected.index!=1 || selected.text!="two" return false;
    custom:=native_prompt(null,"Select","Custom","",items,true,true,4);
    if custom.error!="" || !custom.accepted || custom.index!= -1 || custom.text!="custom text" return false;
    print("PASS native dialogs: input confirmation/cancellation, filtered selection retains original index, custom text. Actual Win32 controls/message pumps; no injection.\n");
    return true;
}
#scope_file
Prompt_String :: #import "String";
prompt_user :: #system_library "user32";
prompt_gdi :: #system_library "gdi32";
Prompt_Message :: (window:Wn.HWND,message:u32,wp:u64,lp:s64)->s64 #foreign prompt_user "SendMessageW";
Prompt_TextLength :: (window:Wn.HWND)->s32 #foreign prompt_user "GetWindowTextLengthW";
Prompt_ReadText :: (window:Wn.HWND,text:*u16,size:s32)->s32 #foreign prompt_user "GetWindowTextW";
Prompt_SetLong :: (window:Wn.HWND,index:s32,value:s64)->s64 #foreign prompt_user "SetWindowLongPtrW";
Prompt_GetLong :: (window:Wn.HWND,index:s32)->s64 #foreign prompt_user "GetWindowLongPtrW";
Prompt_GetStockObject :: (object:s32)->Wn.HANDLE #foreign prompt_gdi "GetStockObject";
Prompt_Move :: (window:Wn.HWND,x:s32,y:s32,width:s32,height:s32,repaint:s32)->s32 #foreign prompt_user "MoveWindow";
Prompt_Invalidate :: (window:Wn.HWND,rect:*Wn.RECT,erase:s32)->s32 #foreign prompt_user "InvalidateRect";
Prompt_IsEnabled :: (window:Wn.HWND)->s32 #foreign prompt_user "IsWindowEnabled";
Prompt_Enable :: (window:Wn.HWND,enabled:s32)->s32 #foreign prompt_user "EnableWindow";
Prompt_SetFocus :: (window:Wn.HWND)->Wn.HWND #foreign prompt_user "SetFocus";
Prompt_SetForeground :: (window:Wn.HWND)->s32 #foreign prompt_user "SetForegroundWindow";
Prompt_SetText :: (window:Wn.HWND,text:*u16)->s32 #foreign prompt_user "SetWindowTextW";
Prompt_Post :: (window:Wn.HWND,message:u32,wp:u64,lp:s64)->s32 #foreign prompt_user "PostMessageW";
Prompt_PostQuit :: (code:s32) #foreign prompt_user "PostQuitMessage";
Prompt_GetMessage :: (message:*Wn.MSG,window:Wn.HWND,first:u32,last:u32)->s32 #foreign prompt_user "GetMessageW";
Prompt_IsDialogMessage :: (window:Wn.HWND,message:*Wn.MSG)->s32 #foreign prompt_user "IsDialogMessageW";
