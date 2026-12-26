// Read exported data/functions from a target PE image without loading that image
// or executing its entry point in MemLab.
process_export :: (region:*Region,module:string,name:string)->u64,bool {
    base,size,loaded:=process_module_span(region,module); if !loaded || size<256 return 0,false;
    dos:[64]u8; if !process_read(region,base,dos.data,dos.count) || read_le(dos.data,2)!=0x5a4d return 0,false;
    offset:=read_le(dos.data+0x3c,4); if offset>size || size-offset<256 return 0,false;
    nt:[256]u8; if !process_read(region,base+offset,nt.data,nt.count) || read_le(nt.data,4)!=0x4550 return 0,false;
    magic:=read_le(nt.data+24,2); directory:=ifx magic==0x20b then 0x88 else ifx magic==0x10b then 0x78 else -1;
    if directory<0 return 0,false;
    rva:=read_le(nt.data+directory,4); span:=read_le(nt.data+directory+4,4);
    if rva==0 || rva>=size || span<40 || span>size-rva return 0,false;
    exports:[40]u8; if !process_read(region,base+rva,exports.data,40) return 0,false;
    functions:=read_le(exports.data+20,4); names:=read_le(exports.data+24,4);
    function_table:=read_le(exports.data+28,4); name_table:=read_le(exports.data+32,4); ordinal_table:=read_le(exports.data+36,4);
    if names>65536 || functions>65536 || function_table>=size || functions*4>size-function_table || name_table>=size || names*4>size-name_table || ordinal_table>=size || names*2>size-ordinal_table return 0,false;
    scalar:[4]u8;
    for index:0..cast(int)names-1 {
        if !process_read(region,base+name_table+cast(u64)(index*4),scalar.data,4) return 0,false;
        address:=read_le(scalar.data,4); if address>=size continue;
        if name.count>512 || cast(u64)(name.count+1)>size-address continue;
        text:[513]u8; if !process_read(region,base+address,text.data,name.count+1) continue;
        if text[name.count]!=0 || string.{count=name.count,data=text.data}!=name continue;
        if !process_read(region,base+ordinal_table+cast(u64)(index*2),scalar.data,2) return 0,false;
        ordinal:=read_le(scalar.data,2); if ordinal>=functions return 0,false;
        if !process_read(region,base+function_table+ordinal*4,scalar.data,4) return 0,false;
        target:=read_le(scalar.data,4);
        // Forwarded exports need separate module/symbol resolution, not a
        // pointer into a forwarding-name string.
        if target==0 || target>=size || (target>=rva && target-rva<span) return 0,false;
        return base+target,true;
    }
    return 0,false;
}
process_inventory_count :: (region:*Region,module:string,item:u32)->u64,bool {
    symbol,ok:=process_export(region,module,"ch_inventory_state"); if !ok return 0,false;
    bytes:[16]u8; if !process_read(region,symbol,bytes.data,8) return 0,false;
    inventory:=read_le(bytes.data,8);
    if !process_read(region,inventory,bytes.data,8) || read_le(bytes.data,8)!=0x31564e494843 return 0,false;
    for index:0..255 {
        if !process_read(region,inventory+16+cast(u64)(index*16),bytes.data,16) return 0,false;
        if read_le(bytes.data,4)==item return read_le(bytes.data+8,8),true;
    }
    return 0,true;
}
