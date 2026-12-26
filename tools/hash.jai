#import "Basic";
Tools_Windows :: #import "Windows";
tools_wide :: (text:string)->*u16 {
    n:=Tools_Windows.MultiByteToWideChar(65001,8,text.data,cast(s32)text.count,null,0);
    result:=cast(*u16)talloc((cast(int)n+1)*2);
    Tools_Windows.MultiByteToWideChar(65001,8,text.data,cast(s32)text.count,result,n); result[n]=0; return result;
}
tools_hash :: (text:string)->string {
    algorithm:*void;
    if Tools_Open(*algorithm,tools_wide("SHA256"),null,0)<0 return "";
    defer Tools_Close(algorithm,0);
    digest:[32]u8;
    if Tools_Hash(algorithm,null,0,text.data,cast(u32)text.count,digest.data,32)<0 return "";
    builder:String_Builder; defer reset(*builder); for digest print(*builder,"%",formatInt(it,16,2));
    return builder_to_string(*builder,,temp);
}

#scope_file
ct :: #system_library "bcrypt";

Tools_Open :: (algorithm:**void,name:*u16,implementation:*u16,flags:u32)->s32 #foreign ct "BCryptOpenAlgorithmProvider";
Tools_Close :: (algorithm:*void,flags:u32)->s32 #foreign ct "BCryptCloseAlgorithmProvider";
Tools_Hash :: (algorithm:*void,secret:*u8,secret_size:u32,data:*u8,size:u32,out:*u8,out_size:u32)->s32 #foreign ct "BCryptHash";
