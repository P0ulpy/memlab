lua_lcl_install :: (runtime:*Lua_Runtime)->string {
    runtime.push_closure(runtime.state,lua_lcl_dispatch,0); runtime.set_field(runtime.state,-10002,"_mlLcl\0".data);
    native_external_command_hook=lcl_host_command;
    native_external_dialog_hook=lcl_dialog_message;
    source::#string LUA
local state=setmetatable({}, {__mode='k'})
local objects={}
local main={}
local loading=false
local function native(op,...)
  local a,b,c,d=_mlLcl(op,...); if a==nil and b then error(b,3) end; return a,b,c,d
end
local function data(self) local d=state[self]; assert(d,'CE component was destroyed'); return d end
local function callback(self,event,...)
  local fn=data(self).props[event]
  if type(fn)=='string' then fn=_G[fn] end
  if fn~=nil then assert(type(fn)=='function','event handler is not callable'); return fn(self,...) end
end
local host
local function create(class,parent,owner)
  local publicparent=parent
  if parent~=nil and parent==getMainForm() then parent=host('main') end
  owner=owner or parent
  assert(not parent or not data(parent).destroying,'parent is being destroyed')
  assert(not owner or not data(owner).destroying,'owner is being destroyed')
  local id=parent and data(parent).id or 0
  local self=native('create',class,id)
  local d={id=native('id',self),class=class,parent=parent,publicparent=publicparent,owner=owner,props={left=0,top=0,width=100,height=24,visible=true,enabled=true,tag=0},children={},components={},rows={}}
  state[self]=d; objects[d.id]=self
  if parent then data(parent).children[#data(parent).children+1]=self end
  if owner then local list=data(owner).components;list[#list+1]=self end
  return self
end
host=function(name)
  if main[name] then return main[name] end
  local self=native('host',name)
  local d={id=native('id',self),class=name=='menu' and 'TMenuRoot' or 'TPanel',host=true,props={},children={},components={}}
  state[self]=d; objects[d.id]=self; main[name]=self; return self
end
function _mlMainFormMember(self,key)
  if key=='edit3' then return nil,true end
  if key=='menu' then return {Items=host('menu')},true end
  if key=='panel4' or key=='panel5' or key=='splitter1' then return host(key),true end
end
local function move(self)
  local p=data(self).props; native('move',self,math.floor(p.left or 0),math.floor(p.top or 0),math.floor(p.width or 100),math.floor(p.height or 24))
end
local function lines(self)
  local d=data(self)
  if d.lines then return d.lines end
  local list=createStringList()
  local proxy=setmetatable({}, {__index=function(_,k)
    if k=='Text' or k=='text' then return self.Text end
    if k=='setText' or k=='settext' then return function(value) self.Text=value end end
    return list[k]
  end,__newindex=function(_,k,v) if k=='Text' or k=='text' then self.Text=v else list[k]=v end end})
  d.lines=proxy; return proxy
end
local function items(self)
  local d=data(self); if d.items then return d.items end
  if d.class:find('ComboBox',1,true) or d.class:find('ListBox',1,true) then
    local list=createStringList()
    for i=0,native('stringscount',self)-1 do list.add(native('stringitem',self,i)) end
    _mlBindStringList(list,function()
      local selected=native('index',self);local previous=selected>=0 and native('stringitem',self,selected) or nil
      native('stringsclear',self);for i=0,list.Count-1 do native('comboadd',self,list[i]) end
      if previous then
        local restored=selected<list.Count and list[selected]==previous and selected or list.indexOf(previous)
        if restored>=0 then native('setindex',self,restored) end
      end
    end)
    d.items=list;return list
  end
  local list={}
  local function add()
    local index=native('listadd',self); assert(index>=0,'cannot add list item')
    local row={}; local r={caption='',index=index,sub=''}
    local sub=setmetatable({}, {__index=function(_,key) if key=='Count' then return r.sub~='' and 1 or 0 end; if key==0 then return r.sub end; if key=='Text' or key=='text' then return r.sub end; error('unsupported SubItems property '..tostring(key),2) end,
      __newindex=function(_,key,value) assert(key=='Text' or key=='text' or key==0,'unsupported SubItems property'); r.sub=tostring(value); native('listtext',self,index,1,r.sub) end})
    setmetatable(row,{__index=function(_,key)
      local k=type(key)=='string' and key:lower() or key
      if k=='caption' then return r.caption end
      if k=='getcaption' then return function() return r.caption end end
      if k=='subitems' then return sub end
      if k=='selected' then return native('selected',self,index) end
      if k=='index' then return index end
      error('unsupported ListItem property '..tostring(key),2)
    end,__newindex=function(_,key,value)
      local k=key:lower()
      if k=='caption' then r.caption=tostring(value); native('listtext',self,index,0,r.caption)
      elseif k=='selected' then if value then native('setindex',self,index) end
      else error('unsupported ListItem property '..key,2) end
    end})
    d.rows[index+1]=row; return row
  end
  setmetatable(list,{__index=function(_,key)
    if type(key)=='number' then assert(key>=0 and key<#d.rows,'list item index out of bounds'); return d.rows[key+1] end
    local k=key:lower()
    if k=='count' then return #d.rows end
    if k=='add' then return add end
    if k=='clear' then return function() native('listclear',self); d.rows={} end end
    error('unsupported ListItems property '..key,2)
  end})
  d.items=list; return list
end
local methods={}
local function unlink(list,child) for i=#list,1,-1 do if list[i]==child then table.remove(list,i) end end end
local function reparent(self,parent)
  local d=data(self);local public=parent
  assert(parent~=nil,'nil parent is not implemented')
  if parent==getMainForm() then parent=host('main') end
  assert(not data(parent).destroying,'parent is being destroyed')
  native('parent',self,data(parent).id)
  if d.parent then unlink(data(d.parent).children,self) end
  d.parent=parent;d.publicparent=public;local list=data(parent).children;list[#list+1]=self;move(self)
end
function methods.destroy(self)
  local d=data(self);assert(not d.host,'cannot destroy a MemLab host control');assert(not d.destroying,'recursive control destruction')
  d.destroying=true
  local pending,seen={},{}
  for _,list in ipairs({d.components,d.children}) do for _,child in ipairs(list) do if not seen[child] then seen[child]=true;pending[#pending+1]=child end end end
  local ok,why=pcall(callback,self,'ondestroy')
  for _,child in ipairs(pending) do if state[child] then local childok,childwhy=pcall(methods.destroy,child);if not childok and ok then ok=false;why=childwhy end end end
  native('destroy',self)
  if type(d.items)=='userdata' then d.items.destroy() end
  if d.parent and state[d.parent] then unlink(data(d.parent).children,self) end
  if d.owner and state[d.owner] then unlink(data(d.owner).components,self) end
  objects[d.id]=nil;state[self]=nil
  if not ok then error(why,0) end
end
function methods.show(self) native('show',self); data(self).props.visible=true; callback(self,'onshow') end
function methods.hide(self) native('hide',self); data(self).props.visible=false end
function methods.bringtofront(self) native('focus',self) end
methods.setfocus=methods.bringtofront
function methods.centerscreen(self) self.Left=120; self.Top=100 end
function methods.beginupdate(self) native('redraw',self,false) end
function methods.endupdate(self) native('redraw',self,true) end
function methods.add(self,child) native('addmenu',self,child); data(self).children[#data(self).children+1]=child end
function methods.click(self) return callback(self,'onclick') end
function methods.setposition(self,x,y) local d=data(self);d.props.left=x;d.props.top=y;move(self) end
function methods.setsize(self,w,h) local d=data(self);d.props.width=w;d.props.height=h;move(self) end
function methods.getposition(self) data(self);return self.Left,self.Top end
function methods.getsize(self) data(self);return self.Width,self.Height end
function methods.getparent(self) data(self);return self.Parent end
methods.setparent=reparent
local metadata={align=true,anchors=true,autosize=true,borderstyle=true,scrollbars=true,readonly=true,donotsaveintable=true,shortcut=true,cursor=true,doublebuffered=true,parentdoublebuffered=true,designtimeppi=true,activeselection=true,formstyle=true}
_mlLclMeta={__index=function(self,key)
  local d=data(self); local k=type(key)=='string' and key:lower() or key
  if methods[k] then return function(...) if select(1,...)==self then return methods[k](self,select(2,...)) end; return methods[k](self,...) end end
  if d.named and d.named[key] then return d.named[key] end
  if k=='handle' then return native('handle',self) end
  if k=='parent' then return d.publicparent or d.parent end
  if k=='owner' then if d.owner and d.owner==main.main then return getMainForm() end;return d.owner end
  if k=='caption' or k=='text' then return native('text',self) end
  if k=='visible' then return native('visible',self) end
  if k=='enabled' then return native('enabled',self) end
  if k=='readonly' then return native('getreadonly',self) end
  if k=='checked' then return native('checked',self) end
  if k=='itemindex' then return native('index',self) end
  if k=='componentcount' then return #d.components end
  if k=='component' then return setmetatable({}, {__index=function(_,index) assert(index>=0 and index<#d.components,'component index out of bounds'); return d.components[index+1] end}) end
  if k=='items' then if d.class=='TMenuRoot' then return self end; return items(self) end
  if k=='font' then
    d.font=d.font or {Color=0xffffff}
    return setmetatable({}, {__index=function(_,field) return d.font[field] end,__newindex=function(_,field,v) d.font[field]=v; if field:lower()=='color' then native('fontcolor',self,v) end end})
  end
  if k=='lines' then return lines(self) end
  if k=='constraints' or k=='anchorsideright' or k=='anchorsidebottom' then d[k]=d[k] or {}; return d[k] end
  if k=='left' or k=='top' or k=='width' or k=='height' then
    if d.class=='TCEForm' or d.class=='TForm' then local x,y,w,h=native('bounds',self); return ({left=x,top=y,width=w,height=h})[k] end
  end
  if d.props[k]~=nil then return d.props[k] end
  if k:sub(1,2)=='on' then return nil end
  error('Unsupported CE component property: '..tostring(key),2)
end,__newindex=function(self,key,value)
  local d=data(self); local k=key:lower()
  if k=='name' then d.props.name=tostring(value); return end
  if k=='caption' or k=='text' then native('settext',self,tostring(value)); d.props[k]=tostring(value); return end
  if k=='left' or k=='top' or k=='width' or k=='height' then d.props[k]=tonumber(value); move(self); return end
  if k=='clientwidth' then d.props.width=tonumber(value)+16; move(self); return end
  if k=='clientheight' then d.props.height=tonumber(value)+39; move(self); return end
  if k=='visible' then native(value and 'show' or 'hide',self); d.props[k]=not not value; return end
  if k=='enabled' then native('setenabled',self,not not value);return end
  if k=='checked' then native('setchecked',self,not not value);return end
  if k=='readonly' then native('readonly',self,not not value);d.props[k]=not not value;return end
  if k=='itemindex' then native('setindex',self,value); return end
  if k=='color' then native('color',self,value); d.props[k]=value; return end
  if k=='formstyle' then native('topmost',self,value==fsStayOnTop); d.props[k]=value; return end
  if k:sub(1,2)=='on' then assert(type(value)=='string' or type(value)=='function' or value==nil,'invalid event callback'); d.props[k]=value; return end
  if k=='parent' then reparent(self,value);return end
  if metadata[k] or d.props[k]~=nil then d.props[k]=value; return end
  error('Unsupported CE component property: '..key,2)
end}
local function utf8(code)
  if code<128 then return string.char(code) end
  if code<2048 then return string.char(192+math.floor(code/64),128+code%64) end
  if code<65536 then return string.char(224+math.floor(code/4096),128+math.floor(code/64)%64,128+code%64) end
  return string.char(240+math.floor(code/262144),128+math.floor(code/4096)%64,128+math.floor(code/64)%64,128+code%64)
end
function _mlLclParse(bytes)
  assert(bytes:sub(1,4)=='TPF0','unsupported serialized form signature')
  local at=5; local nodes={}; local value
  local function read(n) assert(n>=0 and at+n-1<=#bytes,'truncated serialized form'); local s=bytes:sub(at,at+n-1); at=at+n; return s end
  local function integer(n,signed) local b=read(n);local v=0;for i=n,1,-1 do v=v*256+b:byte(i) end; if signed and b:byte(n)>=128 then v=v-2^(n*8) end; return v end
  local function short() return read(integer(1)) end
  local function properties()
    local p={}; while true do local key=short(); if key=='' then return p end; p[key]=value() end
  end
  value=function()
    local t=integer(1)
    if t==0 or t==13 then return nil end
    if t==1 then local list={}; while bytes:byte(at)~=0 do list[#list+1]=value() end; read(1);return list end
    if t==2 then return integer(1,true) end
    if t==3 then return integer(2,true) end
    if t==4 then return integer(4,true) end
    if t==6 or t==7 then return short() end
    if t==8 then return false end; if t==9 then return true end
    if t==10 or t==12 or t==20 then return read(integer(4)) end
    if t==11 then local set={};while true do local s=short();if s=='' then break end;set[#set+1]=s end;return set end
    if t==14 then local list={};while bytes:byte(at)~=0 do assert(integer(1)==1,'unsupported collection item');list[#list+1]=properties() end;read(1);return list end
    if t==18 or t==21 then
      local count=integer(4);local out={};local i=0
      while i<count do local c=integer(2);i=i+1;if c>=55296 and c<=56319 then local low=integer(2);i=i+1;assert(low>=56320 and low<=57343,'invalid UTF16');c=65536+(c-55296)*1024+low-56320 end;out[#out+1]=utf8(c) end
      return table.concat(out)
    end
    if t==19 then return integer(8,true) end
    if t==15 then local n=integer(4);local sign=n>=2147483648 and -1 or 1;local e=math.floor(n/8388608)%256;return sign*(n%8388608/8388608+(e==0 and 0 or 1))*2^((e==0 and 1 or e)-127) end
    if t==16 then return integer(8,true)/10000 end
    if t==17 then local lo=integer(4);local hi=integer(4);local sign=hi>=2147483648 and -1 or 1;local e=math.floor(hi/1048576)%2048;return sign*((hi%1048576+lo/4294967296)/1048576+(e==0 and 0 or 1))*2^((e==0 and 1 or e)-1023) end
    if t==5 then local low=integer(4);local high=integer(4);local exp=integer(2);return (exp>=32768 and -1 or 1)*(high*4294967296+low)*2^(exp%32768-16383-63) end
    error('unsupported form value tag '..t)
  end
  local function object(parent)
    local flag=bytes:byte(at); if flag>=240 then flag=integer(1)%16; assert(flag==0,'inherited form objects not implemented') end
    local class=short();local name=short();assert(class~='' and name~='','invalid component header')
    local node={class=class,name=name,parent=parent,props=properties()};nodes[#nodes+1]=node;local id=#nodes
    while bytes:byte(at)~=0 do assert(#nodes<8192,'form component limit');object(id) end;read(1)
  end
  object(0);assert(at==#bytes+1,'trailing serialized form bytes');return nodes
end
local function import(name,bytes)
  local specs=_mlLclParse(bytes);local root;local built={}
  for i,node in ipairs(specs) do
    local self=create(node.class,node.parent>0 and built[node.parent] or nil,root);built[i]=self;local d=data(self);d.props.name=node.name
    if not root then root=self;data(root).named={} end
    data(root).named[node.name]=self
    for key,v in pairs(node.props) do
      local k=key:lower()
      if k=='left' or k=='top' or k=='width' or k=='height' or k=='caption' or k=='text' or k=='color' or k=='checked' or k=='enabled' or k=='readonly' then self[key]=v
      elseif k=='items.strings' then for _,s in ipairs(v) do native('comboadd',self,s) end
      elseif k=='font.color' then self.Font.Color=type(v)=='number' and v or 0xffffff
      else d.props[k]=v end
    end
    move(self)
  end
  _G[name]=root;return root
end
local prior=getmetatable(_G) or {};local oldindex=prior.__index
local missing={};local source_stamp
prior.__index=function(t,key)
  if type(key)=='string' and not loading then
    local stamp=_mlLcl('stamp');if source_stamp~=stamp then source_stamp=stamp;missing={} end
    if missing[key] then
      if type(oldindex)=='function' then return oldindex(t,key) end
      if type(oldindex)=='table' then return oldindex[key] end
      return nil
    end
    loading=true;local bytes,why=_mlLcl('formdata',key);loading=false
    if why then error(why,2) end
    if bytes then return import(key,bytes) end
    missing[key]=true
  end
  if type(oldindex)=='function' then return oldindex(t,key) end
  if type(oldindex)=='table' then return oldindex[key] end
end
setmetatable(_G,prior)
function createMenuItem(parent) return create('TMenuItem',parent) end
function createForm(visible) local form=create('TCEForm');if visible~=false then form.show() end;return form end
function createMemo(parent) return create('TCEMemo',parent) end
function createComponentClass(class,parent) return create(class,parent) end
function createButton(parent) return create('TCEButton',parent) end
function createEdit(parent) return create('TCEEdit',parent) end
function createLabel(parent) return create('TCELabel',parent) end
function createPanel(parent) return create('TCEPanel',parent) end
function createCheckBox(parent) return create('TCECheckBox',parent) end
function createRadioButton(parent) return create('TCERadioButton',parent) end
function createGroupBox(parent) return create('TCEGroupBox',parent) end
function createComboBox(parent) return create('TCEComboBox',parent) end
function createListBox(parent) return create('TCEListBox',parent) end
function createListView(parent) return create('TCEListView',parent) end
function _mlLclEvent(id,kind,index)
  local self=objects[id];if not self then return end
  if kind==0 then callback(self,'onclick')
  elseif kind==1 then callback(self,'onchange')
  elseif kind==2 then local row=data(self).rows[index+1];if row then callback(self,'onselectitem',row,row.Selected) end
  elseif kind==3 then callback(self,'onclose');if state[self] then methods.hide(self) end end
end
fsNormal=0;fsStayOnTop=3;bsSizeable=2;bsNone=0;ssAutoBoth=3;alClient=5;asrBottom=1
LUA;
    status:=runtime.load_buffer(runtime.state,source.data,source.count,"CE forms and controls\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,0,0);
    if status!=0 return "could not initialize CE form model";
    return "";
}
