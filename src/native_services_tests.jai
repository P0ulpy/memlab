native_image_tests :: ()->bool {
    arguments:[16]Native_Argument;
    for 0..15 {
        arguments[it]=.{kind=it%5,bits=cast(u64)(it+1),text="test"};
    }
    for count:0..16 {
        bytes,issue:=native_call_image(0x10000000,0x12345678,.{count=count,data=arguments.data});
        if issue!="" { print("FAIL native frame: %\n",issue); return false; }
        defer free(bytes.data);
        if bytes.count<4128 || bytes[0]!=0x48 || bytes[1]!=0x81 || bytes[2]!=0xec return false;
        frame:=read_le(bytes.data+3,4);
        if frame%16!=8 || frame<cast(u64)(32+max(0,count-4)*8) return false;
        // Call/return code stays wholly in its RX page. Data/result are RW.
        found_call,found_completion,found_return:=false,false,false;
        for offset:0..4095 {
            if offset+2<4096 && bytes[offset]==0x41 && bytes[offset+1]==0xff && bytes[offset+2]==0xd3 found_call=true;
            if offset+7<4096 && bytes[offset]==0x41 && bytes[offset+1]==0xc7 && bytes[offset+2]==0x42 && bytes[offset+3]==8 && read_le(bytes.data+offset+4,4)==1 found_completion=true;
            if bytes[offset]==0xc3 found_return=true;
        }
        if !found_call || !found_completion || !found_return || read_le(bytes.data+4104,4)!=0 return false;
    }
    too_many:[17]Native_Argument;
    _,error:=native_call_image(0x10000,0x1234,too_many);
    if error=="" return false;
    wide:=Native_Argument.{kind=4,text="AΩ"};
    image,wide_error:=native_call_image(0x10000000,0x1234,.{count=1,data=*wide});
    if wide_error!="" return false;
    defer free(image.data);
    if read_le(image.data+4128,2)!=65 || read_le(image.data+4130,2)!=937 || read_le(image.data+4132,2)!=0 return false;
    invalid:u8=255; wide.text=.{count=1,data=*invalid};
    _,invalid_error:=native_call_image(0x10000000,0x1234,.{count=1,data=*wide});
    if invalid_error=="" return false;
    symbols:AA_Engine;
    defer { for symbol:symbols.native.symbols free(symbol.name); array_free(symbols.native.symbols); }
    if native_register_symbol(*symbols,"example",0x1234,true)!="" return false;
    if native_register_symbol(*symbols,"example",0x5678,false)!="" || symbols.native.symbols.count!=1 return false;
    native_unregister_symbol(*symbols,"example"); if symbols.native.symbols.count!=0 return false;
    print("PASS native marshalling: 0..16 argument frames, Win64 alignment/shadow space, RX/RW separation, completion marker, bounds and symbol ownership. No target code executed.\n");
    return true;
}
