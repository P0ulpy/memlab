// Game-owned inventory. No MemLab types, broker or command-based grant API.
STONE_THREE :: 0x40002776;
Inventory_Stack :: struct { item:u32; reserved:u32; count:u64; }
Game_Inventory :: struct {
    magic:u64=0x31564e494843; lock:u64;
    stacks:[256]Inventory_Stack;
    grants:u64;
}
inventory_apply :: (inventory:*Game_Inventory,request:*u8,size:u32)->u64 #no_context {
    if inventory==null || inventory.magic!=0x31564e494843 || request==null || size<4 return 0;
    count:=(cast(*u32)request).*;
    if count==0 || count>64 || size<4+count*16 return 0;
    // Stage the entire batch: overflow or capacity failure changes nothing.
    staged:=inventory.stacks;
    for index:0..cast(int)count-1 {
        entry:=request+4+index*16;
        item:=(cast(*u32)entry).*; quantity:=(cast(*s32)(entry+4)).*;
        if item==0 || quantity<=0 || quantity>999999 return 0;
        slot:*Inventory_Stack;
        for *stack:staged if stack.item==item { slot=stack; break; }
        if slot==null for *stack:staged if stack.item==0 { slot=stack; break; }
        if slot==null return 0;
        if slot.count>999999-cast(u64)quantity return 0;
        slot.item=item; slot.count+=cast(u64)quantity;
    }
    inventory.stacks=staged; inventory.grants+=count;
    return 1;
}
inventory_callback :: (inventory:*Game_Inventory,request:*u8,size:u32)->u64 #c_call {
    return inventory_apply(inventory,request,size);
}
inventory_count :: (inventory:*Game_Inventory,item:u32)->u64 {
    Inventory_LockShared(*inventory.lock); defer Inventory_UnlockShared(*inventory.lock);
    for stack:inventory.stacks if stack.item==item return stack.count;
    return 0;
}
inventory_take :: (inventory:*Game_Inventory,item:u32,quantity:u64)->bool {
    Inventory_Lock(*inventory.lock); defer Inventory_Unlock(*inventory.lock);
    if quantity==0 return false;
    for *stack:inventory.stacks if stack.item==item && stack.count>=quantity { stack.count-=quantity; return true; }
    return false;
}
inventory_test :: ()->bool {
    inventory:Game_Inventory; request:[20]u8;
    (cast(*u32)request.data).*=1; (cast(*u32)(request.data+4)).*=STONE_THREE;
    (cast(*u32)(request.data+8)).*=4;
    if inventory_count(*inventory,STONE_THREE)!=0 return false;
    if inventory_apply(*inventory,request.data,request.count)!=1 || inventory_count(*inventory,STONE_THREE)!=4 return false;
    if inventory_apply(*inventory,request.data,request.count)!=1 || inventory_count(*inventory,STONE_THREE)!=8 return false;
    if !inventory_take(*inventory,STONE_THREE,2) || inventory_count(*inventory,STONE_THREE)!=6 return false;
    (cast(*s32)(request.data+8)).*= -1;
    if inventory_apply(*inventory,request.data,request.count)!=0 || inventory_count(*inventory,STONE_THREE)!=6 return false;
    fresh:Game_Inventory; if inventory_count(*fresh,STONE_THREE)!=0 return false;
    region:Region; token,ok:=region_publish(*region); if !ok return false;
    defer free(token); defer region_close(*region);
    world:World; world.inventory=*fresh; setup(*world,*region);
    (cast(*u32)(request.data+8)).*=4;
    if inventory_apply(*fresh,request.data,request.count)!=1 return false;
    damage:=world.damage; step(*world,*region,.{upgrade=true},1.0/60.0); step(*world,*region,.{},1.0/60.0);
    if world.damage!=damage+2 || inventory_count(*fresh,STONE_THREE)!=2 return false;
    print("PASS Cinder inventory: real request decoding, 0->4->8, consumption, invalid quantity rejection and new-game reset. No injection.\n"); return true;
}
#scope_file
ik :: #system_library "kernel32";
Inventory_Lock :: (lock:*u64) #foreign ik "AcquireSRWLockExclusive";
Inventory_Unlock :: (lock:*u64) #foreign ik "ReleaseSRWLockExclusive";
Inventory_LockShared :: (lock:*u64) #foreign ik "AcquireSRWLockShared";
Inventory_UnlockShared :: (lock:*u64) #foreign ik "ReleaseSRWLockShared";
