Contract_Init :: #type (inventory:*Game_Inventory,callback:*void)->s32 #c_call;
inventory_contract_module:*void;
inventory_contract_open :: (inventory:*Game_Inventory)->bool {
    wide:[32768]u16; count:=Contract_Path(null,wide.data,wide.count);
    if count==0 || count>=wide.count return false;
    last:=cast(int)count; while last>0 && wide[last-1]!=92 && wide[last-1]!=47 last-=1;
    suffix::"eldenring.exe";
    if last+suffix.count>=wide.count return false;
    for suffix wide[last+it_index]=it; wide[last+suffix.count]=0;
    module:=Contract_Load(wide.data,null,0x100|0x800);
    if module==null return false;
    initialize:=cast(Contract_Init)Contract_Proc(module,"ch_initialize\0".data);
    if initialize==null || initialize(inventory,cast(*void)inventory_callback)==0 return false;
    inventory_contract_module=module; return true;
}
#scope_file
ck :: #system_library "kernel32";
Contract_Path :: (module:*void,path:*u16,size:u32)->u32 #foreign ck "GetModuleFileNameW";
Contract_Load :: (path:*u16,file:*void,flags:u32)->*void #foreign ck "LoadLibraryExW";
Contract_Proc :: (module:*void,name:*u8)->*void #foreign ck "GetProcAddress";
