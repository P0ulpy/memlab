// StringList is real Lua userdata; its private, GC-managed state is not a fake table object.
lua_stringlist_install :: (runtime:*Lua_Runtime)->string {
    source::#string LUA
local state=setmetatable({}, {__mode='k'})
local methods={}
local function notify(self)
  local d=state[self];if d and d.notify and d.updates==0 then d.notify(self) end
end
local MAX_COUNT=65536
local function data(self)
  local d=state[self]; assert(d,'StringList was destroyed'); return d
end
local function text(value)
  assert(type(value)=='string' or type(value)=='number','expected a string')
  value=tostring(value); assert(#value<=16777216,'string exceeds 16 MiB'); return value
end
local function index(d,i,allowend)
  assert(type(i)=='number' and i==math.floor(i) and i>=0 and i<#d.items+(allowend and 1 or 0),'StringList index out of bounds')
  return i+1
end
local function compare(d,a,b)
  if not d.casesensitive then a,b=string.lower(a),string.lower(b) end
  if a==b then return 0 end; return a<b and -1 or 1
end
local function sort(d)
  table.sort(d.items,function(a,b) return compare(d,a.text,b.text)<0 end)
end
local function insert(d,i,s,v)
  assert(#d.items<MAX_COUNT,'StringList exceeds 65536 entries')
  table.insert(d.items,i,{text=text(s),value=v or 0})
end
function methods.add(self,s,v)
  local d=data(self); s=text(s)
  if d.sorted then
    local lo,hi=1,#d.items+1
    while lo<hi do local m=math.floor((lo+hi)/2); if compare(d,d.items[m].text,s)<0 then lo=m+1 else hi=m end end
    if lo<=#d.items and compare(d,d.items[lo].text,s)==0 then
      if d.duplicates==0 then return lo-1 end
      assert(d.duplicates~=2,'StringList duplicate string')
    end
    insert(d,lo,s,v); return lo-1
  end
  insert(d,#d.items+1,s,v); return #d.items-1
end
function methods.clear(self) data(self).items={} end
function methods.delete(self,i) local d=data(self); table.remove(d.items,index(d,i)) end
function methods.insert(self,i,s) local d=data(self); assert(not d.sorted,'cannot insert into a sorted list'); insert(d,index(d,i,true),s) end
function methods.indexOf(self,s)
  local d=data(self); s=text(s)
  for i,v in ipairs(d.items) do if compare(d,v.text,s)==0 then return i-1 end end
  return -1
end
function methods.remove(self,s) local i=methods.indexOf(self,s); if i>=0 then methods.delete(self,i) end end
function methods.getString(self,i) local d=data(self); return d.items[index(d,i)].text end
function methods.setString(self,i,s) local d=data(self); assert(not d.sorted,'cannot replace a string in a sorted list'); d.items[index(d,i)].text=text(s) end
function methods.getCount(self) return #data(self).items end
function methods.getText(self)
  local d=data(self); local out={}; local n=0
  for i,v in ipairs(d.items) do n=n+#v.text+#d.linebreak; assert(n<=16777216,'StringList Text exceeds 16 MiB'); out[i]=v.text..d.linebreak end
  return table.concat(out)
end
function methods.addText(self,s)
  s=text(s); local start=1
  while start<=#s do
    local p=s:find('[\r\n]',start)
    if not p then methods.add(self,s:sub(start)); break end
    methods.add(self,s:sub(start,p-1)); start=p+1
    if s:sub(p,p)=='\r' and s:sub(p+1,p+1)=='\n' then start=start+1 end
  end
end
function methods.setText(self,s) s=text(s); methods.clear(self); methods.addText(self,s) end
function methods.beginUpdate(self) local d=data(self); d.updates=d.updates+1 end
function methods.endUpdate(self) local d=data(self); assert(d.updates>0,'unbalanced endUpdate'); d.updates=d.updates-1 end
function methods.sort(self) sort(data(self)) end
function methods.getSorted(self) return data(self).sorted end
function methods.setSorted(self,v) local d=data(self); d.sorted=not not v; if d.sorted then sort(d) end end
function methods.getCaseSensitive(self) return data(self).casesensitive end
function methods.setCaseSensitive(self,v) local d=data(self); d.casesensitive=not not v; if d.sorted then sort(d) end end
function methods.getDuplicates(self) return data(self).duplicates end
function methods.setDuplicates(self,v) assert(v==0 or v==1 or v==2,'invalid duplicate policy'); data(self).duplicates=v end
function methods.assign(self,other)
  local target=data(self); local source=data(other)
  if target==source then return end
  target.items={}; for _,v in ipairs(source.items) do methods.add(self,v.text,v.value) end
end
function methods.addStrings(self,other)
  local source=data(other); local items={}; for i,v in ipairs(source.items) do items[i]=v end
  for _,v in ipairs(items) do methods.add(self,v.text,v.value) end
end
function methods.exchange(self,a,b)
  local d=data(self); assert(not d.sorted,'cannot reorder a sorted list'); a,b=index(d,a),index(d,b); d.items[a],d.items[b]=d.items[b],d.items[a]
end
function methods.move(self,a,b)
  local d=data(self); assert(not d.sorted,'cannot reorder a sorted list'); a,b=index(d,a),index(d,b); local item=table.remove(d.items,a); table.insert(d.items,b,item)
end
function methods.indexOfName(self,name)
  local d=data(self); name=text(name)
  for i,v in ipairs(d.items) do local p=v.text:find(d.separator,1,true); if p and compare(d,v.text:sub(1,p-1),name)==0 then return i-1 end end
  return -1
end
local function delimited(self,delimiter,quote)
  local d=data(self); local out={}
  for i,v in ipairs(d.items) do
    local s=v.text
    if s=='' or s:find(delimiter,1,true) or s:find(quote,1,true) or (not d.strict and s:find('%s')) then
      s=quote..s:gsub(quote:gsub('(%W)','%%%1'),quote..quote)..quote
    end
    out[i]=s
  end
  return table.concat(out,delimiter)
end
local function setdelimited(self,s,delimiter,quote)
  s=text(s); local d=data(self); local items={}; local i=1
  while i<=#s do
    if not d.strict then while i<=#s and s:sub(i,i):match('%s') do i=i+1 end end
    if i>#s then break end
    local out={}
    if s:sub(i,i)==quote then
      i=i+1
      while i<=#s do
        local c=s:sub(i,i); i=i+1
        if c==quote then if s:sub(i,i)==quote then out[#out+1]=quote; i=i+1 else break end else out[#out+1]=c end
      end
    else
      while i<=#s and s:sub(i,i)~=delimiter and (d.strict or not s:sub(i,i):match('%s')) do out[#out+1]=s:sub(i,i); i=i+1 end
    end
    assert(#items<MAX_COUNT,'StringList exceeds 65536 entries'); items[#items+1]=table.concat(out)
    if not d.strict then while i<=#s and s:sub(i,i):match('%s') do i=i+1 end end
    if s:sub(i,i)==delimiter then i=i+1; if i>#s then items[#items+1]='' end end
  end
  methods.clear(self); for _,v in ipairs(items) do methods.add(self,v) end
end
function methods.loadFromFile(self,path,ignoreencoding)
  local f,e=io.open(path,'rb'); assert(f,e); local s=f:read(16777217); f:close(); s=s or ''; assert(#s<=16777216,'file exceeds 16 MiB')
  if ignoreencoding==false then
    assert(s:sub(1,2)~='\255\254' and s:sub(1,2)~='\254\255','UTF-16 StringList files are not implemented')
    if s:sub(1,3)=='\239\187\191' then s=s:sub(4) end
  end
  methods.setText(self,s)
end
function methods.saveToFile(self,path) local s=methods.getText(self); local f,e=io.open(path,'wb'); assert(f,e); local ok,why=f:write(s); local closeok,closewhy=f:close(); assert(ok,why); assert(closeok,closewhy) end
function methods.destroy(self) state[self]=nil end
local aliases={getcount='getCount',getstring='getString',setstring='setString',gettext='getText',settext='setText',addtext='addText',indexof='indexOf',indexofname='indexOfName',beginupdate='beginUpdate',endupdate='endUpdate',getsorted='getSorted',setsorted='setSorted',getcasesensitive='getCaseSensitive',setcasesensitive='setCaseSensitive',getduplicates='getDuplicates',setduplicates='setDuplicates',addstrings='addStrings',loadfromfile='loadFromFile',savetofile='saveToFile'}
_mlStringListMeta={__index=function(self,key)
  local d=data(self)
  if type(key)=='number' then return methods.getString(self,key) end
  local k=string.lower(key); local method=methods[aliases[k] or k]
  if method then return function(...)
    local result
    if select(1,...)==self then result=method(self,select(2,...)) else result=method(self,...) end
    if k=='endupdate' or k=='add' or k=='clear' or k=='delete' or k=='insert' or k=='remove' or k=='sort' or k=='assign' or k=='move' or k=='exchange' or k:sub(1,3)=='set' or k=='addtext' or k=='addstrings' or k=='loadfromfile' then notify(self) end
    return result
  end end
  if k=='count' then return #d.items end
  if k=='text' then return methods.getText(self) end
  if k=='string' or k=='strings' then return self end
  if k=='sorted' or k=='casesensitive' or k=='duplicates' then return d[k] end
  if k=='linebreak' then return d.linebreak end
  if k=='delimiter' then return d.delimiter end
  if k=='quotechar' then return d.quote end
  if k=='strictdelimiter' then return d.strict end
  if k=='namevalueseparator' then return d.separator end
  if k=='delimitedtext' then return delimited(self,d.delimiter,d.quote) end
  if k=='commatext' then return delimited(self,',','"') end
  if k=='data' or k=='names' or k=='values' then
    return setmetatable({}, {__index=function(_,i)
      local current=data(self)
      if k=='data' then return current.items[index(current,i)].value end
      if k=='names' then local s=methods.getString(self,i); local p=s:find(current.separator,1,true); return p and s:sub(1,p-1) or '' end
      local at=methods.indexOfName(self,i); if at<0 then return '' end; local s=methods.getString(self,at); return s:sub(s:find(current.separator,1,true)+1)
    end,__newindex=function(_,i,v)
      local current=data(self)
      if k=='data' then assert(type(v)=='number','Data requires an integer'); current.items[index(current,i)].value=v; return end
      assert(k=='values','Names is read-only'); local at=methods.indexOfName(self,i); v=text(v)
      if at>=0 then methods.delete(self,at) end
      if v~='' then methods.add(self,text(i)..current.separator..v) end
      notify(self)
    end})
  end
  error('Unsupported StringList property: '..key,2)
end,__newindex=function(self,key,v)
  local d=data(self)
  if type(key)=='number' then methods.setString(self,key,v);notify(self);return end
  local k=string.lower(key)
  if k=='text' then methods.setText(self,v)
  elseif k=='sorted' then methods.setSorted(self,v)
  elseif k=='casesensitive' then methods.setCaseSensitive(self,v)
  elseif k=='duplicates' then methods.setDuplicates(self,v)
  elseif k=='linebreak' then v=text(v); assert(#v>0,'empty line break'); d.linebreak=v
  elseif k=='delimiter' or k=='quotechar' or k=='namevalueseparator' then
    v=text(v); assert(#v==1,'separator must be one byte'); d[({delimiter='delimiter',quotechar='quote',namevalueseparator='separator'})[k]]=v
  elseif k=='strictdelimiter' then d.strict=not not v
  elseif k=='delimitedtext' then setdelimited(self,v,d.delimiter,d.quote)
  elseif k=='commatext' then setdelimited(self,v,',','"')
  else error('Unsupported or read-only StringList property: '..key,2) end
  notify(self)
end}
function createStringList()
  local self,e=_mlUtility('stringlist'); assert(self,e)
  state[self]={items={},sorted=false,casesensitive=false,duplicates=0,linebreak='\r\n',delimiter=',',quote='"',strict=false,separator='=',updates=0}
  return self
end
createStringlist=createStringList
function _mlBindStringList(self,callback) assert(type(callback)=='function','invalid list listener');data(self).notify=callback end
dupIgnore=0; dupAccept=1; dupError=2
LUA;
    status:=runtime.load_buffer(runtime.state,source.data,source.count,"CE StringList\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,0,0);
    if status!=0 return "could not initialize StringList API";
    return "";
}
