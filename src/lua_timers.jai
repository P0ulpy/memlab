Lua_Component :: struct { magic:u64=0x4d4c434f4d503031; kind:s64; id:u64; }
#assert size_of(Lua_Component)==24;
lua_component_dispatch :: (state:*void)->s32 #c_call {
    runtime:=lua_current_runtime(); if runtime==null || runtime.owner==null return 0;
    push_context,defer_pop; context=lua_current_context();
    op:=lua_record_string(runtime,state,1);
    if op=="activity" { runtime.has_timers=runtime.to_boolean(state,2)!=0; return 0; }
    if op=="timer" || op=="form" {
        if op=="form" && (!runtime.owner.desktop || desktop_window==null) { runtime.push_nil(state); return 1; }
        data:=cast(*Lua_Component)runtime.new_userdata(state,size_of(Lua_Component));
        runtime.timer_serial+=1;
        data.*=.{kind=ifx op=="form" then 1 else 2,id=runtime.timer_serial};
        runtime.get_field(state,-10002,ifx op=="form" then "_mlFormMeta\0".data else "_mlTimerMeta\0".data);
        if runtime.type(state,-1)!=5 { runtime.set_top(state,-3); return lua_record_error(runtime,state,"component metatable is missing"); }
        runtime.set_metatable(state,-2); return 1;
    }
    if !runtime.owner.desktop || desktop_window==null return lua_record_error(runtime,state,"there is no GUI main form in CLI mode");
    window:=desktop_window.window.handle;
    if op=="handle" { runtime.push_integer(state,cast(s64)window); return 1; }
    if op=="caption" { text:=desktop_text(window); runtime.push_string(state,text.data,cast(u64)text.count); return 1; }
    if op=="=caption" { desktop_set(window,lua_record_string(runtime,state,2)); runtime.push_boolean(state,1); return 1; }
    return lua_record_error(runtime,state,tprint("unsupported MainForm operation: %",op));
}
lua_timers_install :: (runtime:*Lua_Runtime)->string {
    runtime.push_closure(runtime.state,lua_component_dispatch,0); runtime.set_field(runtime.state,-10002,"_mlComponent\0".data);
    source::#string LUA
local timers={}
local data=setmetatable({}, {__mode='k'})
local form
function getMainForm()
  if form==nil then form=_mlComponent('form') end
  return form
end
_mlFormMeta={__index=function(self,key)
  local k=string.lower(key)
  if k=='addresslist' then return getAddressList() end
  if k=='handle' or k=='caption' then return _mlComponent(k) end
  if _mlMainFormMember then local v,known=_mlMainFormMember(self,k); if known then return v end end
  error('Unsupported MainForm property: '..key,2)
end,__newindex=function(self,key,value)
  if string.lower(key)=='caption' then _mlComponent('=caption',value); return end
  error('Unsupported MainForm property: '..key,2)
end}
local function destroyed(self)
  local d=data[self]; if not d then error('Timer was destroyed',3) end; return d
end
local function destroy(self)
  timers[self]=nil
  data[self]=nil
end
_mlTimerMeta={__index=function(self,key)
  local k=string.lower(key)
  if k=='destroy' then return function() destroy(self) end end
  local d=destroyed(self)
  if k=='interval' then return d.interval end
  if k=='enabled' then return d.enabled end
  if k=='ontimer' then return d.callback end
  if k=='owner' then return d.owner end
  if k=='tag' then return d.tag end
  if k=='lasterror' then return d.error end
  error('Unsupported Timer property: '..key,2)
end,__newindex=function(self,key,value)
  local d=destroyed(self); local k=string.lower(key)
  if k=='interval' then
    assert(type(value)=='number' and value>=1 and value<=2147483647,'invalid timer interval')
    d.interval=math.floor(value); d.next=_mlClock()+d.interval
  elseif k=='enabled' then d.enabled=not not value; d.next=_mlClock()+d.interval
  elseif k=='ontimer' then assert(value==nil or type(value)=='function','OnTimer must be a function'); d.callback=value
  elseif k=='tag' then d.tag=value
  else error('Unsupported Timer property: '..key,2) end
  if d.enabled then _mlComponent('activity',true) end
end}
function createTimer(owner,enabled,...)
  local t=_mlComponent('timer')
  local d={interval=1000,enabled=enabled~=false,owner=owner,tag=0,error=''}
  if type(owner)=='number' and type(enabled)=='function' then
    assert(owner>=1 and owner<=2147483647,'invalid one-shot interval')
    local args={...}; local n=select('#',...)
    d.interval=math.floor(owner); d.enabled=true; d.owner=nil; d.once=true
    d.callback=function() return enabled(unpack(args,1,n)) end
  else
    assert(owner==nil or owner==getMainForm(),'unsupported Timer owner')
  end
  d.next=_mlClock()+d.interval
  timers[t]=true; data[t]=d
  if d.enabled then _mlComponent('activity',true) end
  return t
end
function _mlPumpTimers(now)
  local pending={}; local any=false
  for timer in pairs(timers) do
    local d=data[timer]
    if d and d.enabled then
      any=true
      if d.callback and d.next<=now and #pending<128 then pending[#pending+1]=timer end
    end
  end
  _mlComponent('activity',any)
  for _,timer in ipairs(pending) do
    local d=data[timer]
    if d and d.enabled then
      d.next=now+d.interval
      local ok,why=pcall(d.callback,timer)
      if d.once then destroy(timer) end
      if not ok then
        if data[timer] then d.enabled=false; d.error=tostring(why) end
        error('Timer callback: '..tostring(why),0)
      end
    end
  end
end
LUA;
    status:=runtime.load_buffer(runtime.state,source.data,source.count,"Timer API\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,0,0);
    if status!=0 return "could not initialize timer API";
    return "";
}
lua_pump_timers :: (app:*Inspector)->string {
    issue:=lua_lcl_pump(app); if issue!="" return issue;
    if app.lua.state==null || !app.lua.has_timers return "";
    return lua_execute(*app.lua,*app.region,"_mlPumpTimers(_mlClock())",*app.assembler);
}

desktop_timer_test :: (ui:*Desktop,table_path:string,runtime_path:string)->bool {
    token,ok:=new_token(); if !ok return false;
    defer free(token);
    path:=tprint("%.%.timer.CT",table_path,token);
    defer F.file_delete(path);
    source::#string XML
<CheatTable><LuaScript>
local form=getMainForm()
assert(type(form)=='userdata' and form.Handle~=0 and form.AddressList==getAddressList())
local timer=createTimer(form,false)
assert(timer.Owner==form)
timer.Interval=10
timer.OnTimer=function(sender)
  assert(_mlOnMainThread())
  form.Caption='MemLab timer test'
  sender.destroy()
end
timer.Enabled=true
</LuaScript></CheatTable>
XML;
    if !F.write_entire_file(path,source) return false;
    if !desktop_run(ui,tprint("lua-runtime \"%\"",runtime_path)) { print("FAIL GUI runtime: %\n",desktop_text(ui.output)); return false; }
    if !desktop_run(ui,tprint("append \"%\"",path)) { print("FAIL GUI timer import: %\n",desktop_text(ui.output)); return false; }
    id:=ui.app.scripts.count;
    if !desktop_run(ui,tprint("script %",id)) || !desktop_run(ui,tprint("run-script % confirm",id)) { print("FAIL GUI timer script: %\n",desktop_text(ui.output)); return false; }
    for 0..15 {
        Wn.Sleep(10);
        T.lock(*ui.app.gate); issue:=lua_pump_timers(ui.app); T.unlock(*ui.app.gate);
        if issue!="" { print("FAIL GUI timer: %\n",issue); return false; }
    }
    if desktop_text(ui.window.handle)!="MemLab timer test" || ui.app.lua.has_timers { print("FAIL GUI timer result: caption=% pending=%\n",desktop_text(ui.window.handle),ui.app.lua.has_timers); return false; }
    print("PASS GUI Lua components: real MainForm handle, owned timer, main-thread callback and destruction.\n");
    return true;
}
