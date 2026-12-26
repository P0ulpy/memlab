// Track Lua strings/comments so AA section tags inside [[assembly text]] do not
// terminate the containing Lua block. No table code is executed by this lexer.
Lua_Lex_State :: struct { quote:u8; escaped:bool; long_equals:int = -1; }
lua_long_open :: (text:string,start:int)->int,int {
    if start>=text.count || text[start]!=91 return -1,0;
    at:=start+1; while at<text.count && text[at]==61 at+=1;
    if at<text.count && text[at]==91 return at-start-1,at-start+1;
    return -1,0;
}
lua_lex_feed :: (state:*Lua_Lex_State,text:string) {
    position:=0;
    while position<text.count {
        c:=text[position];
        if state.long_equals>=0 {
            if c==93 {
                at:=position+1; count:=0;
                while at<text.count && text[at]==61 { at+=1; count+=1; }
                if count==state.long_equals && at<text.count && text[at]==93 { state.long_equals= -1; position=at+1; continue; }
            }
            position+=1; continue;
        }
        if state.quote!=0 {
            if state.escaped state.escaped=false;
            else if c==92 state.escaped=true;
            else if c==state.quote state.quote=0;
            position+=1; continue;
        }
        if c==34 || c==39 { state.quote=c; position+=1; continue; }
        if c==45 && position+1<text.count && text[position+1]==45 {
            equals,count:=lua_long_open(text,position+2);
            if equals<0 break;
            state.long_equals=equals; position+=2+count; continue;
        }
        equals,count:=lua_long_open(text,position);
        if equals>=0 { state.long_equals=equals; position+=count; continue; }
        position+=1;
    }
    state.escaped=false;
}
lua_check_chunk :: (runtime:*Lua_Runtime,source:string)->string {
    top:=runtime.get_top(runtime.state);
    defer runtime.set_top(runtime.state,top);
    status:=runtime.load_buffer(runtime.state,source.data,cast(u64)source.count,"CT Lua syntax\0".data);
    if status==0 return "";
    size:u64; data:=runtime.to_string(runtime.state,-1,*size);
    if data==null return "Lua syntax check returned a non-string error";
    return literal_text(.{count=cast(int)size,data=data});
}
lua_check_table :: (app:*Inspector)->string {
    if app.lua.state==null return "configure a trusted Lua runtime before checking syntax";
    passed:=0; failed:=0; sections:=0; no_lua:=0;
    for *script:app.scripts {
        issue:string; chunks:=0;
        if script.lua { chunks=1; issue=lua_check_chunk(*app.lua,script.source); }
        else {
            _,issue=aa_expand_lua(*app.assembler,*app.region,script.source,true,syntax_only=true,section_count=*chunks);
            if issue=="" _,issue=aa_expand_lua(*app.assembler,*app.region,script.source,false,syntax_only=true,section_count=*chunks);
        }
        sections+=chunks;
        if chunks==0 { no_lua+=1; continue; }
        if issue=="" passed+=1;
        else { failed+=1; report("Script % (%): %\n",it_index+1,literal_text(script.label),issue); }
    }
    report("Lua syntax only: % section checks; % script entries passed, % failed, % entries contain no Lua. No table scripts executed. Runtime APIs, assembly and target addresses are not certified.\n",sections,passed,failed,no_lua);
    if failed>0 return "Lua syntax check failed for this runtime";
    return "";
}
