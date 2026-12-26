#load "tasks.jai";
main :: () {
    wide:[32768]u16; count:=Task_ModulePath(null,wide.data,wide.count);
    if count==0 || count>=wide.count exit(1);
    path:=alloc_string(cast(int)count*4); defer free(path);
    size:=Task_UTF8(65001,0,wide.data,cast(s32)count,path.data,cast(s32)path.count,null,null);
    if size<=0 exit(1);
    text:=string.{count=size,data=path.data};
    if !set_working_directory(task_parent(task_parent(text))) exit(1);
    args:=get_command_line_arguments();
    exit(task_main(.{count=args.count-1,data=args.data+1},task_recompile));
}
task_recompile :: (name:string)->bool {
    return task_exec(string.["jaic","build.jai","-D","warnings","-","build",tprint("name=%",name),"--skip-runner"]);
}
#scope_file
tk :: #system_library "kernel32";
Task_ModulePath :: (module:*void,path:*u16,size:u32)->u32 #foreign tk "GetModuleFileNameW";
Task_UTF8 :: (page:u32,flags:u32,wide:*u16,count:s32,text:*u8,size:s32,default:*u8,used:*s32)->s32 #foreign tk "WideCharToMultiByte";
