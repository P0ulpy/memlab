Table_Source :: struct { path:string; xml:string; }
table_sources_clear :: (app:*Inspector) {
    for app.table_sources { free(it.path); free(it.xml); }
    array_free(app.table_sources); app.table_sources=[..]Table_Source.{};
}
lua_tablefile_dispatch :: (state:*void)->s32 #c_call {
    runtime:=lua_current_runtime(); if runtime==null || runtime.owner==null return 0;
    push_context,defer_pop; context=lua_current_context();
    app:=runtime.owner; op:=lua_record_string(runtime,state,1);
    if op=="generation" { runtime.push_integer(state,cast(s64)app.table_generation); return 1; }
    if op=="new" {
        kind:=runtime.to_integer(state,2);
        data:=cast(*Lua_Component)runtime.new_userdata(state,size_of(Lua_Component)); data.*=.{kind=kind};
        runtime.get_field(state,-10002,ifx kind==5 then "_mlTableFileMeta\0".data else "_mlTableStreamMeta\0".data);
        if runtime.type(state,-1)!=5 return lua_record_error(runtime,state,"TableFile metatable is missing");
        runtime.set_metatable(state,-2); return 1;
    }
    if op=="find" {
        wanted:=lua_record_string(runtime,state,2);
        for app.table_sources {
            bytes,found,issue:=table_file_payload(it.xml,wanted);
            if issue!="" return lua_record_error(runtime,state,issue);
            if found { defer free(bytes.data); runtime.push_string(state,bytes.data,cast(u64)bytes.count); return 1; }
        }
        runtime.push_nil(state); return 1;
    }
    if op=="save" {
        filename:=lua_record_string(runtime,state,2); bytes:=lua_record_string(runtime,state,3);
        if filename=="" || !is_utf8(filename) return lua_record_error(runtime,state,"invalid export filename");
        if !F.write_entire_file(filename,bytes) return lua_record_error(runtime,state,"could not save embedded-file bytes");
        runtime.push_boolean(state,1); return 1;
    }
    return lua_record_error(runtime,state,"unsupported TableFile operation");
}
lua_tablefiles_install :: (runtime:*Lua_Runtime)->string {
    runtime.push_closure(runtime.state,lua_tablefile_dispatch,0); runtime.set_field(runtime.state,-10002,"_mlTableFile\0".data);
    source::#string LUA
local files=setmetatable({}, {__mode='k'})
local streams=setmetatable({}, {__mode='k'})
local cache={}; local generation
local function data(self)
  local d=files[self] or streams[self]
  assert(d and d.generation==_mlTableFile('generation'),'TableFile belongs to a replaced table')
  return d
end
local function stream(self)
  local d=data(self)
  if not d.stream then local v,e=_mlTableFile('new',6); assert(v,e); d.stream=v; streams[v]=d end
  return d.stream
end
local function save(self,path)
  local d=data(self); local ok,e=_mlTableFile('save',path or d.name,d.bytes); assert(ok,e)
end
local function read(self,count)
  local d=data(self); assert(type(count)=='number' and count>=0 and count<=16777216 and count==math.floor(count),'invalid stream read size')
  assert(count<=#d.bytes-d.position,'read extends beyond embedded stream')
  local out={}; for i=1,count do out[i]=d.bytes:byte(d.position+i) end
  d.position=d.position+count; return out
end
local function position(self,value)
  local d=data(self); assert(type(value)=='number' and value>=0 and value<=#d.bytes and value==math.floor(value),'stream position out of bounds'); d.position=value
end
local function bound(self,method)
  return function(...) if select(1,...)==self then return method(self,select(2,...)) end; return method(self,...) end
end
_mlTableFileMeta={__index=function(self,key)
  local d=data(self); local k=string.lower(key)
  if k=='name' then return d.name end
  if k=='stream' then return stream(self) end
  if k=='getdata' then return bound(self,stream) end
  if k=='savetofile' then return bound(self,save) end
  error('Unsupported TableFile property: '..key,2)
end,__newindex=function(_,key) error('TableFile property is read-only: '..key,2) end}
_mlTableStreamMeta={__index=function(self,key)
  local d=data(self); local k=string.lower(key)
  if k=='size' then return #d.bytes end
  if k=='position' then return d.position end
  if k=='read' then return bound(self,read) end
  if k=='savetofile' then return bound(self,save) end
  if k=='getsize' then return function() return #data(self).bytes end end
  if k=='getposition' then return function() return data(self).position end end
  if k=='setposition' then return bound(self,position) end
  local widths={readByte=1,readWord=2,readDword=4,readQword=8,readFloat=4,readDouble=8}
  for name,width in pairs(widths) do if string.lower(name)==k then return function()
    local bytes=read(self,width)
    if width==1 then return bytes[1] end
    return _G['byteTableTo'..name:sub(5)](bytes)
  end end end
  error('Unsupported embedded Stream property: '..key,2)
end,__newindex=function(self,key,value)
  if string.lower(key)=='position' then position(self,value); return end
  error('Embedded stream is read-only except Position: '..key,2)
end}
function findTableFile(name)
  local current=_mlTableFile('generation')
  if generation~=current then cache={}; generation=current end
  local existing=cache[name]
  if existing then data(existing).position=0; return existing end
  local bytes,e=_mlTableFile('find',name); if e then error(e,2) end; if not bytes then return nil end
  local self,why=_mlTableFile('new',5); assert(self,why)
  files[self]={bytes=bytes,position=0,name=name,generation=current}
  cache[name]=self; return self
end
function tablefile_getData(file) return stream(file) end
function tablefile_saveToFile(file,path) return save(file,path) end
LUA;
    status:=runtime.load_buffer(runtime.state,source.data,source.count,"CE table files\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,0,0);
    if status!=0 return "could not initialize TableFile API";
    return "";
}
