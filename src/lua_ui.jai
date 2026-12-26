message_box_buttons :: (mask:u32)->u32,bool {
    if mask==0 || mask==4 return 0,true;
    if mask==(4|8) return 1,true;
    if mask==(1|2) return 4,true;
    if mask==(1|2|8) return 3,true;
    if mask==(16|32|64) return 2,true;
    if mask==(32|8) return 5,true;
    return 0,false;
}
lua_ui_dispatch :: (state:*void)->s32 #c_call {
    runtime:=lua_current_runtime(); if runtime==null return 0;
    push_context,defer_pop; context=lua_current_context();
    op:=lua_record_string(runtime,state,1);
    owner:Wn.HWND;
    if runtime.owner!=null && runtime.owner.desktop && desktop_window!=null owner=desktop_window.window.handle;
    if op=="dark" { runtime.push_boolean(state,cast(s32)(owner!=null)); return 1; }
    if op=="input" || op=="selection" {
        items:[]string; defer if items.data!=null free(items.data);
        initial:string; custom:=false;
        if op=="selection" {
            if runtime.type(state,4)!=5 return lua_record_error(runtime,state,"selection requires a string array");
            count:=runtime.length(state,4); if count>65536 return lua_record_error(runtime,state,"selection exceeds 65536 entries");
            items=NewArray(cast(int)count,string);
            for 0..cast(int)count-1 {
                runtime.raw_get(state,4,cast(s32)(it+1)); items[it]=lua_record_string(runtime,state,-1); runtime.set_top(state,-2);
            }
            custom=runtime.to_boolean(state,5)!=0;
        } else initial=lua_record_string(runtime,state,4);
        response:=native_prompt(owner,lua_record_string(runtime,state,2),lua_record_string(runtime,state,3),initial,items,op=="selection",custom);
        if response.error!="" return lua_record_error(runtime,state,response.error);
        if op=="input" {
            if response.accepted runtime.push_string(state,response.text.data,cast(u64)response.text.count);
            else runtime.push_nil(state);
            return 1;
        }
        runtime.push_integer(state,response.index); runtime.push_string(state,response.text.data,cast(u64)response.text.count); return 2;
    }
    if op=="message" || op=="show" {
        text:=lua_record_string(runtime,state,2); flags:u32;
        if op=="message" {
            kind:=runtime.to_integer(state,3);
            icons:=u32.[0x30,0x10,0x40,0x20,0];
            if kind<0 || kind>=icons.count return lua_record_error(runtime,state,"invalid message type");
            flags=icons[kind]; mask:u32;
            for index:4..cast(int)runtime.get_top(state) {
                button:=runtime.to_integer(state,cast(s32)index);
                if button<0 || button>6 return lua_record_error(runtime,state,"custom dialog button combination is not implemented");
                mask|=(cast(u32)1)<<button;
            }
            buttons,ok:=message_box_buttons(mask);
            if !ok return lua_record_error(runtime,state,"custom dialog button combination is not implemented");
            flags|=buttons;
        }
        result:=UI_MessageBox(owner,native_wide(text),native_wide("MemLab"),flags);
        if op=="show" return 0;
        runtime.push_integer(state,result); return 1;
    }
    if op=="clipboard" {
        UI_Clipboard.os_clipboard_set_text(lua_record_string(runtime,state,2));
        return 0;
    }
    if op=="key" {
        key:=runtime.to_integer(state,2);
        if key<0 || key>255 return lua_record_error(runtime,state,"virtual key must be 0..255");
        runtime.push_boolean(state,cast(s32)(Wn.GetAsyncKeyState(cast(s32)key)<0)); return 1;
    }
    if op=="send" {
        window:=cast(Wn.HWND)runtime.to_integer(state,2); message:=runtime.to_integer(state,3);
        if message<0 || message>0xffffffff return lua_record_error(runtime,state,"invalid window message");
        value:=UI_SendMessage(window,cast(u32)message,cast,no_check(u64)runtime.to_integer(state,4),runtime.to_integer(state,5));
        runtime.push_integer(state,value); return 1;
    }
    if op=="shell" {
        file:=lua_record_string(runtime,state,2); parameters:=lua_record_string(runtime,state,3); directory:=lua_record_string(runtime,state,4);
        show:=ifx runtime.type(state,5)==3 then runtime.to_integer(state,5) else 1;
        if show<0 || show>11 return lua_record_error(runtime,state,"invalid show-window value");
        UI_ShellExecute(owner,native_wide("open"),native_wide(file),native_wide(parameters),ifx directory=="" then null else native_wide(directory),cast(s32)show);
        return 0;
    }
    return lua_record_error(runtime,state,"unsupported UI API operation");
}
lua_ui_install :: (runtime:*Lua_Runtime)->string {
    runtime.push_closure(runtime.state,lua_ui_dispatch,0); runtime.set_field(runtime.state,-10002,"_mlUI\0".data);
    source::#string LUA
function messageDialog(text,kind,...) local v,e=_mlUI('message',text,kind,...); if e then error(e,2) end; return v end
function showMessage(text) _mlUI('show',text) end
ShowMessage=showMessage
function writeToClipboard(text) return _mlUI('clipboard',text) end
function inputQuery(caption,prompt,initial)
  local v,e=_mlUI('input',caption,prompt,initial or ''); if e then error(e,2) end; return v
end
function showSelectionList(caption,prompt,list,custom,formname)
  assert(type(list)=='userdata','showSelectionList expects Strings userdata')
  assert(formname==nil or formname=='','named selection-dialog state persistence is not implemented')
  local items={}; for i=0,list.Count-1 do items[i+1]=list[i] end
  local v,s=_mlUI('selection',caption,prompt,items,not not custom)
  if v==nil then error(s,2) end; return v,s
end
function isKeyPressed(key) return _mlUI('key',key) end
function darkMode() return _mlUI('dark') end
function sendMessage(hwnd,msg,wp,lp) return _mlUI('send',hwnd,msg,wp or 0,lp or 0) end
function shellExecute(file,parameters,directory,show) return _mlUI('shell',file,parameters,directory,show) end
ShellExecute=shellExecute
mtWarning=0; mtError=1; mtInformation=2; mtConfirmation=3; mtCustom=4
mbYes=0; mbNo=1; mbOK=2; mbCancel=3; mbAbort=4; mbRetry=5; mbIgnore=6
mrNone=0; mrOK=1; mrCancel=2; mrAbort=3; mrRetry=4; mrIgnore=5; mrYes=6; mrNo=7
LUA;
    status:=runtime.load_buffer(runtime.state,source.data,source.count,"UI CE API\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,0,0);
    if status!=0 return "could not initialize UI CE API";
    return "";
}
#scope_file
UI_Clipboard :: #import "Clipboard";
ui_user :: #system_library "user32";
ui_shell :: #system_library "shell32";
UI_MessageBox :: (owner:Wn.HWND,text:*u16,caption:*u16,flags:u32)->s32 #foreign ui_user "MessageBoxW";
UI_SendMessage :: (window:Wn.HWND,message:u32,wp:u64,lp:s64)->s64 #foreign ui_user "SendMessageW";
UI_ShellExecute :: (owner:Wn.HWND,op:*u16,file:*u16,parameters:*u16,directory:*u16,show:s32)->*void #foreign ui_shell "ShellExecuteW";
