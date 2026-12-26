lua_hotkeys_install :: (runtime:*Lua_Runtime)->string {
    source::#string LUA
local all={};local state=setmetatable({}, {__mode='k'});local poller
local function data(self) local d=state[self];assert(d,'Hotkey was destroyed');return d end
local function keys(value,...)
  local list=type(value)=='table' and value or {value,...};assert(#list>=1 and #list<=5,'hotkey needs one to five keys')
  local copy,seen={},{}
  for i,key in ipairs(list) do assert(type(key)=='number' and key==math.floor(key) and key>=1 and key<=255 and not seen[key],'invalid or duplicate key');seen[key]=true;copy[i]=key end
  return copy
end
local function sample(self,down,now)
  local d=data(self)
  if d.enabled and down and not d.down and (d.last==nil or now-d.last>=(d.delay==0 and 100 or d.delay)) then d.last=now;d.callback(self) end
  if state[self] then d.down=down end
end
_mlHotkeyMeta={__index=function(self,key)
  local d=data(self);local k=key:lower()
  if k=='destroy' then return function() all[self]=nil;state[self]=nil;if next(all)==nil and poller then poller.destroy();poller=nil end end end
  if k=='setkeys' then return function(value,...) local current=data(self);current.keys=value==self and keys(...) or keys(value,...);current.down=false end end
  if k=='getkeys' then return function() return unpack(data(self).keys) end end
  if k=='getonhotkey' then return function() return data(self).callback end end
  if k=='setonhotkey' then return function(fn,other) if fn==self then fn=other end;assert(type(fn)=='function','callback must be a function');data(self).callback=fn end end
  if k=='onhotkey' then return d.callback end
  if k=='delaybetweenactivate' then return d.delay end
  if k=='enabled' then return d.enabled end
  if k=='lasterror' then return d.error or '' end
  error('Unsupported Hotkey property: '..key,2)
end,__newindex=function(self,key,value)
  local d=data(self);local k=key:lower()
  if k=='onhotkey' then assert(type(value)=='function','OnHotkey must be a function');d.callback=value
  elseif k=='enabled' then d.enabled=not not value;d.down=false
  elseif k=='delaybetweenactivate' then assert(type(value)=='number' and value>=0 and value<=2147483647,'invalid delay');d.delay=math.floor(value)
  else error('Unsupported Hotkey property: '..key,2) end
end}
function createHotkey(callback,key,...)
  assert(type(callback)=='function','hotkey callback must be a function')
  local combination=keys(key,...);local self,e=_mlUtility('hotkey');assert(self,e)
  state[self]={keys=combination,callback=callback,enabled=true,delay=0,down=false};all[self]=true
  if not poller then
    poller=createTimer(nil,false);poller.Interval=20
    poller.OnTimer=function()
      local pending={};for h in pairs(all) do pending[#pending+1]=h end
      for _,h in ipairs(pending) do if state[h] then
        local down=true;for _,vk in ipairs(state[h].keys) do if not isKeyPressed(vk) then down=false;break end end
        local ok,why=pcall(sample,h,down,getTickCount())
        if not ok and state[h] then state[h].enabled=false;state[h].error=tostring(why) end
      end end
    end
    poller.Enabled=true
  end
  return self
end
function _mlHotkeySample(self,down,now) sample(self,not not down,now) end
VK_CONTROL=17;VK_SHIFT=16;VK_MENU=18;VK_SPACE=32;VK_RETURN=13;VK_ESCAPE=27
for i=1,24 do _G['VK_F'..i]=111+i end
LUA;
    status:=runtime.load_buffer(runtime.state,source.data,source.count,"CE hotkeys\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,0,0);
    return ifx status==0 then "" else "could not initialize hotkeys";
}
