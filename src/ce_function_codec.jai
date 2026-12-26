CE85_ALPHABET :: "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz!#$%()*+,-./:;=?@[]^_{}";
#assert CE85_ALPHABET.count==85;
ce85_decode :: (source:string)->[]u8,string {
    if source.count==0 || source.count>MAX_TABLE_BYTES || source.count%5==1 return .{},"invalid CE base-85 length";
    output:=NewArray((source.count/5)*4+max(0,source.count%5-1),u8);
    success:=false; defer if !success free(output.data);
    at:=0; written:=0;
    while at<source.count {
        count:=min(5,source.count-at); value:u64;
        for digit:0..4 {
            n:=84;
            if digit<count {
                n= -1;
                for CE85_ALPHABET if it==source[at+digit] { n=it_index; break; }
                if n<0 return .{},"invalid CE base-85 character";
            }
            value=value*85+cast(u64)n;
        }
        if value>0xffffffff return .{},"CE base-85 tuple overflows 32 bits";
        bytes:=ifx count==5 then 4 else count-1;
        for 0..bytes-1 output[written+it]=cast(u8)((value>>((3-it)*8))&255);
        written+=bytes; at+=count;
    }
    success=true; return output,"";
}
ce85_encode :: (source:[]u8)->string {
    output:=alloc_string((source.count/4)*5+(ifx source.count%4==0 then 0 else source.count%4+1));
    at:=0; written:=0;
    while at<source.count {
        count:=min(4,source.count-at); value:u64;
        for 0..3 value=(value<<8)|(ifx it<count then cast(u64)source[at+it] else 0);
        tuple:[5]u8;
        index:=5;
        while index>0 { index-=1; tuple[index]=CE85_ALPHABET[value%85]; value/=85; }
        bytes:=ifx count==4 then 5 else count+1;
        memcpy(output.data+written,tuple.data,bytes);
        written+=bytes; at+=count;
    }
    return output;
}
lua_function_codec :: (state:*void)->s32 #c_call {
    runtime:=lua_current_runtime(); if runtime==null return 0;
    push_context,defer_pop; context=lua_current_context();
    operation:=lua_record_string(runtime,state,1);
    if runtime.type(state,2)!=4 return lua_record_error(runtime,state,"function codec expects a string payload");
    source:=lua_record_string(runtime,state,2);
    if operation=="encode" {
        packed:=CE_Zlib.deflate(.{count=source.count,data=source.data},.ZLIB,9);
        defer free(packed.data);
        encoded:=ce85_encode(packed); defer free(encoded);
        runtime.push_string(state,encoded.data,cast(u64)encoded.count); return 1;
    }
    compressed,issue:=ce85_decode(source);
    if issue!="" return lua_record_error(runtime,state,issue);
    defer free(compressed.data);
    bytes,ok,error:=CE_Zlib.inflate_complete(compressed,.ZLIB,MAX_TABLE_BYTES);
    if !ok return lua_record_error(runtime,state,tprint("invalid compressed function: %",error));
    defer free(bytes.data);
    if operation=="header" { runtime.push_string(state,bytes.data,cast(u64)min(bytes.count,32)); return 1; }
    jit:=bytes.count>=4 && bytes[0]==27 && bytes[1]==76 && bytes[2]==74;
    if jit {
        if !runtime.jit return lua_record_error(runtime,state,"encoded function requires LuaJIT");
    } else {
        if bytes.count<5 || bytes[0]!=27 || bytes[1]!=76 || bytes[2]!=117 || bytes[3]!=97 return lua_record_error(runtime,state,"decoded payload is not Lua bytecode");

        if runtime.jit || (runtime.modern && bytes[4]!=0x53) || (!runtime.modern && bytes[4]!=0x51) return lua_record_error(runtime,state,"encoded function requires a different Lua bytecode version");
    }    status:=runtime.load_buffer(state,bytes.data,cast(u64)bytes.count,"CE decoded function\0".data);
    if status!=0 { message:=lua_record_string(runtime,state,-1); if bytes.count>5 && bytes[5]!=0 return lua_record_error(runtime,state,tprint("selected runtime does not accept this CE-specific bytecode format: %",message)); return lua_record_error(runtime,state,tprint("cannot load decoded function: %",message)); }
    return 1;
}
lua_codec_install :: (runtime:*Lua_Runtime)->string {
    runtime.push_closure(runtime.state,lua_function_codec,0); runtime.set_field(runtime.state,-10002,"_mlFunctionCodec\0".data);
    source::#string LUA
function encodeFunction(fn)
  assert(type(fn)=='function','encodeFunction expects a function')
  local value,why=_mlFunctionCodec('encode',string.dump(fn,true))
  if not value then error(why,2) end
  return value
end
function decodeFunction(encoded)
  local fn,why=_mlFunctionCodec('decode',encoded)
  if not fn then error(why,2) end
  return fn
end
LUA;
    status:=runtime.load_buffer(runtime.state,source.data,source.count,"Function codec API\0".data);
    if status==0 status=runtime.pcall(runtime.state,0,0,0);
    if status!=0 return "could not initialize function codec API";
    return "";
}
#scope_file
CE_Zlib :: #import "Extensions/Deflate";
