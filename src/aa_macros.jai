AA_Macro :: struct { name:string; replacement:string; }

aa_set_macro :: (session:*AA_Session,name:string,value:string)->string {
    if name.count==0 || name.count>256 || aa_find(session,name)!=null return "invalid or duplicate macro name";
    for session.macros if it.name==name return "duplicate macro name";
    for name if !((it>=65 && it<=90) || (it>=97 && it<=122) || (it>=48 && it<=57) || it==95) return "macro names must be identifiers";
    array_add(*session.macros,.{name=copy_string(name),replacement=copy_string(value)});
    return "";
}

aa_expand_macros :: (session:*AA_Session,source:string)->string,string {
    text:=source;
    for 0..15 {
        builder:String_Builder;
        defer reset(*builder);
        position:=0; changed:=false; quoted:=false;
        while position<text.count {
            byte:=text[position];
            if byte==34 { quoted=!quoted; append(*builder,byte); position+=1; continue; }
            previous:=ifx position==0 then cast(u8)0 else text[position-1];
            boundary:=position==0 || !((previous>=65 && previous<=90) || (previous>=97 && previous<=122) || (previous>=48 && previous<=57) || previous==95);
            identifier:=boundary && !quoted && ((byte>=65 && byte<=90) || (byte>=97 && byte<=122) || byte==95);
            if !identifier { append(*builder,byte); position+=1; continue; }
            end:=position+1;
            while end<text.count {
                c:=text[end];
                if !((c>=65 && c<=90) || (c>=97 && c<=122) || (c>=48 && c<=57) || c==95) break;
                end+=1;
            }
            token:=slice(text,position,end-position); replacement:=token;
            for macro:session.macros if macro.name==token { replacement=macro.replacement; changed=true; break; }
            append(*builder,replacement); position=end;
        }
        if !changed return text,"";
        text=builder_to_string(*builder,,temp);
        if text.count>4096 return "","macro-expanded line exceeds 4096 bytes";
    }
    return "","macro expansion is cyclic or exceeds sixteen levels";
}

aa_strip_comments :: (source:string,depth:*int)->string {
    builder:String_Builder;
    defer reset(*builder);
    quoted:=false; position:=0;
    while position<source.count {
        c:=source[position];
        if depth.*>0 {
            if c==123 depth.*+=1;
            if c==125 depth.*-=1;
            position+=1; continue;
        }
        if c==34 quoted=!quoted;
        if !quoted {
            if c==47 && position+1<source.count && source[position+1]==47 break;
            if c==123 && (position+1==source.count || source[position+1]!=36) { depth.*=1; position+=1; append(*builder,cast(u8)32); continue; }
        }
        append(*builder,c); position+=1;
    }
    return trim_space(builder_to_string(*builder,,temp));
}
