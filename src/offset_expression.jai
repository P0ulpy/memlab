// Read-only pointer-offset expressions. This is deliberately not Lua execution:
// opening/refreshing a table must not run arbitrary imported source code.
memory_offset_value :: (region:*Region,source:string,depth:int=0)->s64,bool {
    text:=trim_space(source);
    if text.count==0 || text.count>512 || depth>32 return 0,false;
    for pass:0..1 {
        nested:=0; quoted:u8; index:=text.count-1;
        while index>0 {
            c:=text[index];
            if c==34 || c==39 { if quoted==0 quoted=c; else if quoted==c quoted=0; }
            if quoted==0 {
                if c==41 nested+=1;
                if c==40 nested-=1;
                operator:=ifx pass==0 then c==43 || c==45 else c==42;
                if nested==0 && operator {
                    a,ok:=memory_offset_value(region,slice(text,0,index),depth+1);
                    b,valid:=memory_offset_value(region,slice(text,index+1,text.count-index-1),depth+1);
                    if !ok || !valid return 0,false;
                    value:s64;
                    if c==43 value=a+b;
                    else if c==45 value=a-b;
                    else {
                        am:=ifx a<0 then -a else a; bm:=ifx b<0 then -b else b;
                        if bm!=0 && am>0xffffffff/bm return 0,false;
                        value=a*b;
                    }
                    return value,value>=-0x80000000 && value<=0xffffffff;
                }
            }
            index-=1;
        }
    }
    if text[0]==40 && text[text.count-1]==41 return memory_offset_value(region,slice(text,1,text.count-2),depth+1);
    if text[0]==45 {
        value,ok:=memory_offset_value(region,slice(text,1,text.count-1),depth+1);
        return -value,ok && value>=0 && value<=0x80000000;
    }
    call,call_ok:=aa_call(text);
    if call_ok {
        if call.count!=1 return 0,false;
        width:=0;
        if call.name=="readbyte" width=1;
        if call.name=="readsmallinteger" width=2;
        if call.name=="readinteger" width=4;
        if call.name=="readqword" width=8;
        if call.name=="readpointer" width=region.pointer_width;
        if width==0 return 0,false;
        scope:AA_Session; fallback:AA_Engine;
        engine:=ifx region.symbols!=null then region.symbols else *fallback;
        address,ok:=aa_address(engine,*scope,region,unquote(call.args[0]));
        bytes:[8]u8;
        if !ok || !region_read_bytes(region,address,bytes.data,width) return 0,false;
        value:=read_le(bytes.data,width);
        return cast,no_check(s64)value,value<=0xffffffff;
    }
    value,ok:=aa_number(text);
    if ok return cast,no_check(s64)value,value<=0xffffffff;
    scope:AA_Session; fallback:AA_Engine;
    engine:=ifx region.symbols!=null then region.symbols else *fallback;
    value,ok=aa_address(engine,*scope,region,text);
    return cast,no_check(s64)value,ok && value<=0xffffffff;
}
watch_offset :: (watch:*Watch,index:int,region:*Region)->s32,bool {
    if watch.path.expressions[index]=="" return watch.path.offsets[index],true;
    if region==null return 0,false;
    value,ok:=memory_offset_value(region,watch.path.expressions[index]);
    return cast,no_check(s32)value,ok;
}
