// Keep Lua timers on the command thread, including while pipe input is idle.
Console_Event :: struct { kind:u16; pad:u16; payload:[16]u8; }
#assert size_of(Console_Event)==20;
input_ready :: (input:*Line_Input)->bool {
    if input.cursor<input.count return true;
    if input.interactive {
        count:u32;
        if Input_GetEventCount(input.handle,*count)==0 return true;
        if count==0 return false;
        if count>65536 return true;
        events:=NewArray(cast(int)count,Console_Event);
        defer free(events.data);
        received:u32;
        if Input_PeekConsole(input.handle,events.data,count,*received)==0 return true;
        for 0..cast(int)received-1 {
            e:=events[it];
            if e.kind==1 && read_le(e.payload.data,4)!=0 && read_le(e.payload.data+6,2)==13 return true;
        }
        return false;
    }
    if Input_GetFileType(input.handle)!=3 return true;
    count:u32;
    if Input_PeekPipe(input.handle,null,0,null,*count,null)==0 return true;
    return count>0;
}
#scope_file
input_kernel :: #system_library "kernel32";
Input_GetFileType :: (handle:W.HANDLE)->u32 #foreign input_kernel "GetFileType";
Input_PeekPipe :: (handle:W.HANDLE,buffer:*void,size:u32,read:*u32,available:*u32,left:*u32)->s32 #foreign input_kernel "PeekNamedPipe";
Input_GetEventCount :: (handle:W.HANDLE,count:*u32)->s32 #foreign input_kernel "GetNumberOfConsoleInputEvents";
Input_PeekConsole :: (handle:W.HANDLE,records:*Console_Event,count:u32,read:*u32)->s32 #foreign input_kernel "PeekConsoleInputW";
