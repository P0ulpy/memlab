// Win32 VERSIONINFO resource for the native table-contract ABI, not a claim
// about the original game's implementation. ABI version expected by this CT.
write_contract_version :: (path:string)->bool {
    bytes:[156]u8;
    put :: (data:*u8,at:int,width:int,value:u64) { for 0..width-1 data[at+it]=cast(u8)((value>>(8*it))&255); }
    put(bytes.data,4,4,32); put(bytes.data,8,2,0xffff); put(bytes.data,12,2,0xffff);
    base:=32;
    put(bytes.data,base,4,92); put(bytes.data,base+4,4,32);
    put(bytes.data,base+8,2,0xffff); put(bytes.data,base+10,2,16);
    put(bytes.data,base+12,2,0xffff); put(bytes.data,base+14,2,1);
    put(bytes.data,base+20,2,0x30); put(bytes.data,base+22,2,0x409);
    data:=base+32; put(bytes.data,data,2,92); put(bytes.data,data+2,2,52);
    for "VS_VERSION_INFO" put(bytes.data,data+6+it_index*2,2,it);
    values:=u32.[0xfeef04bd,0x10000,0x20007,0x10000,0x20007,0x10000,0x3f,0,0x40004,2,0,0,0];
    for values put(bytes.data,data+40+it_index*4,4,it);
    return F.write_entire_file(path,string.{count=bytes.count,data=bytes.data});
}
