Scan_Protection :: struct { executable:s8; writable:s8; copy:s8; alignment:int; step:u64=1; suffix:u64; mask:u64; }
Scan_Memory_Info :: struct {
    base:*void; allocation:*void; allocation_protect:u32; alignment:u32;
    size:u64; state:u32; protect:u32; kind:u32; alignment2:u32;
}
#assert size_of(Scan_Memory_Info)==48;
scan_protection :: (text:string,alignment:int,parameter:string)->Scan_Protection,string {
    result:Scan_Protection; result.alignment=alignment;
    pos:=0;
    while pos<text.count {
        op:=text[pos]; pos+=1;
        if op==32 || op==9 continue;
        if (op!=43 && op!=45 && op!=42) || pos>=text.count return result,"invalid protection flags: use +X-W*C notation";
        flag:=text[pos]; pos+=1; value:=cast(s8)(ifx op==43 then 1 else ifx op==45 then -1 else 0);
        if flag==88 || flag==120 result.executable=value;
        else if flag==87 || flag==119 result.writable=value;
        else if flag==67 || flag==99 result.copy=value;
        else return result,"invalid memory protection flag";
    }
    if alignment==1 {
        step,ok:=parse_unsigned(parameter,16);
        if !ok || step==0 return result,"alignment must be a positive hexadecimal integer";
        result.step=step;
    } else if alignment==2 {
        if parameter.count==0 || parameter.count>15 return result,"address suffix must have 1..15 hexadecimal digits";
        suffix,ok:=parse_unsigned(parameter,16); if !ok return result,"invalid address suffix";
        result.suffix=suffix; result.mask=(cast(u64)1<<(parameter.count*4))-1;
    } else if alignment!=0 return result,"invalid alignment method";
    return result,"";
}
scan_protection_matches :: (filter:Scan_Protection,protection:u32)->bool {
    if (protection&0x101)!=0 return false;
    executable:=(protection&0xf0)!=0; writable:=(protection&0xcc)!=0; copy:=(protection&0x88)!=0;
    return (filter.executable==0 || executable==(filter.executable>0)) &&
        (filter.writable==0 || writable==(filter.writable>0)) && (filter.copy==0 || copy==(filter.copy>0));
}
scan_address_matches :: (filter:Scan_Protection,address:u64)->bool {
    if filter.alignment==1 return address%filter.step==0;
    if filter.alignment==2 return (address&filter.mask)==filter.suffix;
    return true;
}
scan_patterns :: (region:*Region,first:u64,last:u64,pattern:*Value_Input,filter:Scan_Protection,limit:int)->[..]u64,string {
    results:[..]u64;
    if pattern.used<1 || last<first || last==0xffffffffffffffff || limit<1 || limit>65536 return results,"invalid scan range, pattern or result limit";
    stop:=last+1; cursor:=first; read_total:u64;
    bytes:=NewArray(65536+MAX_VALUE_BYTES,u8); defer free(bytes.data);
    published:=region.process==null;
    if published {
        if region.view==null return results,"attach a process or published target before scanning";
        cursor=max(cursor,cast(u64)REGION_BASE); stop=min(stop,cast(u64)(REGION_BASE+region.published_length));
    } else if !process_online(region) return results,"target process is not running";
    while cursor<stop {
        region_last:=stop; permitted:=scan_protection_matches(filter,4);
        if !published {
            info:Scan_Memory_Info;
            if Scan_Query(region.process,cast(*void)cursor,*info,size_of(Scan_Memory_Info))==0 break;
            base:=cast(u64)info.base;
            if info.size==0 || base>0xffffffffffffffff-info.size || base+info.size<=cursor return results,"invalid queried memory region";
            region_last=min(stop,base+info.size); permitted=info.state==0x1000 && scan_protection_matches(filter,info.protect);
        }
        if permitted while cursor<region_last {
            step:=min(cast(u64)65536,region_last-cursor);
            width:=cast(int)min(step+cast(u64)(pattern.used-1),stop-cursor);
            if read_total>0x40000000-cast(u64)width return results,"scan exceeds the 1 GiB read budget";
            read_total+=cast(u64)width;
            ok:=region_read_bytes(region,cursor,bytes.data,width);
            if !ok {
                // Retry a page-sized window. This also handles partial/inaccessible pages.
                step=min(cast(u64)(4096-(cursor&4095)),region_last-cursor);
                width=cast(int)min(step+cast(u64)(pattern.used-1),stop-cursor);
                ok=region_read_bytes(region,cursor,bytes.data,width);
                if !ok { width=cast(int)min(step,stop-cursor); ok=region_read_bytes(region,cursor,bytes.data,width); }
            }
            if ok && width>=pattern.used for offset:0..min(width-pattern.used,cast(int)step-1) {
                address:=cursor+cast(u64)offset;
                if !scan_address_matches(filter,address) continue;
                match:=true;
                for n:0..pattern.used-1 if (bytes[offset+n]&pattern.mask.bytes[n])!=pattern.value.bytes[n] { match=false; break; }
                if match {
                    array_add(*results,address);
                    if results.count==limit return results,"";
                }
            }
            cursor+=step;
        }
        cursor=region_last;
    }
    return results,"";
}
lua_scan_dispatch :: (state:*void)->s32 #c_call {
    runtime:=lua_current_runtime(); if runtime==null || runtime.owner==null return 0;
    push_context,defer_pop; context=lua_current_context();
    op:=lua_record_string(runtime,state,1); region:=*runtime.owner.region;
    if op=="new" {
        data:=cast(*Lua_Component)runtime.new_userdata(state,size_of(Lua_Component)); data.*=.{kind=4};
        runtime.get_field(state,-10002,"_mlScanMeta\0".data);
        if runtime.type(state,-1)!=5 return lua_record_error(runtime,state,"MemScan metatable is missing");
        runtime.set_metatable(state,-2); return 1;
    }
    if op=="module" {
        first,size,ok:=process_module_span(region,lua_record_string(runtime,state,2));
        if !ok return lua_record_error(runtime,state,"target module is not loaded");
        runtime.push_integer(state,cast(s64)first); runtime.push_integer(state,cast(s64)(first+size-1)); return 2;
    }
    if op=="scan" {
        pattern,ok:=aa_pattern(lua_record_string(runtime,state,2)); if !ok return lua_record_error(runtime,state,"invalid AOB pattern");
        first,first_ok:=lua_native_address(runtime,state,3); last,last_ok:=lua_native_address(runtime,state,4);
        if !first_ok || !last_ok return lua_record_error(runtime,state,"unresolved scan range");
        filter,issue:=scan_protection(lua_record_string(runtime,state,5),cast(int)runtime.to_integer(state,6),lua_record_string(runtime,state,7));
        if issue!="" return lua_record_error(runtime,state,issue);
        limit:=runtime.to_integer(state,8);
        results,problem:=scan_patterns(region,first,last,*pattern,filter,cast(int)limit);
        defer array_free(results);
        if problem!="" return lua_record_error(runtime,state,problem);
        runtime.create_table(state,cast(s32)results.count,0); list:=runtime.get_top(state);
        for results { runtime.push_integer(state,cast(s64)it); runtime.raw_set(state,list,cast(s32)(it_index+1)); }
        return 1;
    }
    return lua_record_error(runtime,state,"unsupported scan operation");
}
lua_scan_install :: (runtime:*Lua_Runtime)->string {
    runtime.push_closure(runtime.state,lua_scan_dispatch,0); runtime.set_field(runtime.state,-10002,"_mlScan\0".data);
    source::#string LUA
soUnknownValue=0; soExactValue=1; soValueBetween=2; soBiggerThan=3; soSmallerThan=4
fsmNotAligned=0; fsmAligned=1; fsmLastDigits=2
local scans=setmetatable({}, {__mode='k'})
local function check(self) local d=scans[self]; assert(d,'MemScan was destroyed'); return d end
local function scan(pattern,first,last,flags,alignment,parameter,limit)
  local v,e=_mlScan('scan',pattern,first,last,flags or '',alignment or 0,parameter or '',limit)
  assert(v,e); return v
end
function AOBScanModuleUnique(module,pattern,flags)
  local first,last=_mlScan('module',module); if not first then return nil,last end
  local r=scan(pattern,first,last,flags,0,'',2); if #r==1 then return r[1] end
end
function AOBScanUnique(pattern,flags,alignment,parameter)
  local r=scan(pattern,0,0x7ffffffeffff,flags,alignment,parameter,2); if #r==1 then return r[1] end
end
function AOBScan(pattern,flags,alignment,parameter,...)
  if type(pattern)~='string' then
    local values={pattern,flags,alignment,parameter,...}; local count=select('#',pattern,flags,alignment,parameter,...)
    while count>0 and values[count]==nil do count=count-1 end
    local parts={}; for i=1,count do local v=values[i]; parts[i]=(type(v)=='number' and v==math.floor(v) and v>=0 and v<=255) and string.format('%02X',v) or '??' end
    pattern=table.concat(parts,' '); flags=nil; alignment=nil; parameter=nil
  end
  local r=scan(pattern,0,0x7ffffffeffff,flags,alignment,parameter,65536)
  assert(#r<65536,'AOBScan reached the 65536-result limit')
  if #r==0 then return nil end
  local s=createStringList(); for _,v in ipairs(r) do s.add(string.format('%X',v)) end; return s
end
local methods={}
function methods.setOnlyOneResult(self,value) check(self).only=not not value end
function methods.getOnlyResult(self) local d=check(self); assert(d.only,'OnlyOneResult is not enabled'); return d.result end
function methods.waitTillDone(self) check(self) end
function methods.firstScan(self,option,vartype,rounding,value,value2,first,last,flags,alignment,parameter,ishex,notbinary,unicode,casesensitive)
  local d=check(self)
  assert(option==soExactValue and vartype==vtByteArray,'MemScan currently implements exact byte-array first scans only')
  assert(d.only,'enable OnlyOneResult: FoundList/multi-result MemScan is not implemented')
  assert(type(value)=='string','byte pattern must be a string')
  local r=scan(value,first,last,flags,alignment,parameter,1)
  d.result=r[1] or 0; d.value=value; d.started=true
  if d.done then d.done(self) end
end
function methods.newScan(self) local d=check(self); d.result=0; d.started=false; d.value='' end
function methods.destroy(self) scans[self]=nil end
local aliases={setonlyoneresult='setOnlyOneResult',getonlyresult='getOnlyResult',waittilldone='waitTillDone',firstscan='firstScan',newscan='newScan'}
_mlScanMeta={__index=function(self,key)
  local d=check(self); local k=string.lower(key); local method=methods[aliases[k] or k]
  if method then return function(...) if select(1,...)==self then return method(self,select(2,...)) end; return method(self,...) end end
  if k=='onlyoneresult' then return d.only end
  if k=='result' then return d.result end
  if k=='lastscanvalue' then return d.value end
  if k=='onscandone' then return d.done end
  error('Unsupported MemScan property: '..key,2)
end,__newindex=function(self,key,value)
  local d=check(self); local k=string.lower(key)
  if k=='onlyoneresult' then d.only=not not value
  elseif k=='onscandone' then assert(value==nil or type(value)=='function','OnScanDone must be a function'); d.done=value
  else error('Unsupported or read-only MemScan property: '..key,2) end
end}
function createMemScan(progressbar)
  assert(progressbar==nil,'MemScan progress-bar binding is not implemented')
  local self,e=_mlScan('new'); assert(self,e); scans[self]={only=false,result=0,started=false,value=''}; return self
end
LUA;
    status:=runtime.load_buffer(runtime.state,source.data,source.count,"CE byte scans\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,0,0);
    if status!=0 return "could not initialize byte scan API";
    return "";
}
#scope_file
scan_kernel :: #system_library "kernel32";
Scan_Query :: (process:W.HANDLE,address:*void,info:*Scan_Memory_Info,size:u64)->u64 #foreign scan_kernel "VirtualQueryEx";
