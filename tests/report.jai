Report_Call :: struct { name:string; count:int; declared:bool; }
report_mask :: (source:string)->string {
    out:String_Builder; defer reset(*out); at:=0;
    while at<source.count {
        c:=source[at];
        if c==34 || c==39 {
            quote:=c; at+=1;
            while at<source.count { v:=source[at]; at+=1; if v==92 && at<source.count at+=1; else if v==quote break; }
            append(*out," "); continue;
        }
        comment:=at+1<source.count && ((c==45 && source[at+1]==45)||(c==47 && source[at+1]==47));
        long_start:=at+(ifx comment then 2 else 0);
        equals,width:=lua_long_open(source,long_start);
        if equals>=0 {
            at=long_start+width;
            while at<source.count {
                if source[at]==93 {
                    end:=at+1; while end<source.count && source[end]==61 end+=1;
                    if end-at-1==equals && end<source.count && source[end]==93 { at=end+1; break; }
                }
                at+=1;
            }
            append(*out," "); continue;
        }
        if comment { while at<source.count && source[at]!=10 at+=1; append(*out,"\n"); continue; }
        append(*out,c); at+=1;
    }
    return builder_to_string(*out,,temp);
}
test_report :: () {
    app:Inspector; test_app_open(*app,TEST_TABLE); defer test_app_close(*app);
    app.lua.owner=*app; test_require(lua_open(*app.lua,test_absolute("bin/lua53.dll"))=="","report runtime");
    names:[..]Report_Call; defer array_free(names);
    re,ok,error:=R.compile("[A-Za-z_][A-Za-z_0-9]*\\s*\\("); test_require(ok,error.message); defer R.free_regex(*re);
    for script:app.scripts {
        masked:=report_mask(script.source);
        for match:R.find_all(*re,masked) {
            if match.start>0 && (masked[match.start-1]==46 || masked[match.start-1]==58) continue;
            token:=match.text; length:=0; while length<token.count && token[length]!=40 && token[length]!=32 && token[length]!=9 && token[length]!=10 && token[length]!=13 length+=1;
            name:=slice(token,0,length); excluded:=false;
            for string.["function","if","elseif","for","while","until","return","alloc","allocnx","dealloc","label","define","assert","registersymbol","unregistersymbol","aobscan","aobscanmodule","aobscanregion","readmem","createthread","createthreadandwait","loadlibrary","luacall"] if aa_lower(name)==it excluded=true;
            if excluded continue;
            at:=match.start-1; while at>=0 && (masked[at]==32 || masked[at]==9 || masked[at]==10 || masked[at]==13) at-=1;
            end:=at+1; while at>=0 && ((masked[at]>=65 && masked[at]<=90)||(masked[at]>=97 && masked[at]<=122)||masked[at]==95) at-=1;
            declared:=slice(masked,at+1,end-at-1)=="function";
            found:=false;
            for *call:names if call.name==name { call.count+=1; call.declared|=declared; found=true; break; }
            if !found array_add(*names,.{name=name,count=1,declared=declared});
        }
    }
    builder:String_Builder; defer reset(*builder); append(*builder,"name\tcall_sites\ttriage\n");
    for call:names {
        app.lua.get_field(app.lua.state,-10002,tprint("%\0",call.name).data); present:=app.lua.type(app.lua.state,-1)==6; app.lua.set_top(app.lua.state,-2);
        status:=ifx present then "runtime-global-present" else ifx call.declared then "declared-in-table" else "unprovided-or-dynamic";
        print(*builder,"%\t%\t%\n",call.name,call.count,status);
    }
    test_require(F.write_entire_file("reports/hexinton-lua-dependencies.tsv",builder_to_string(*builder,,temp)),"write dependency report");
    print("Conservative textual dependency triage: % names; literals/comments masked, dynamic dependencies unresolved. No original code executed.\n",names.count);
    dropdowns:String_Builder;defer reset(*dropdowns);
    append(*dropdowns,"ordinal\tid\tdescription\tlinked_description\tstatus\treason\n");resolved,unresolved:=0,0;
    for row:app.table_entries if row.dropdown_linked {
        source,issue:=record_dropdown_source(*app,it_index);
        if issue=="" resolved+=1;else unresolved+=1;
        print(*dropdowns,"%\t%\t%\t%\t%\t%\n",row.ordinal,literal_text(row.source_id),literal_text(row.label),literal_text(row.dropdown_link),
            ifx issue=="" then "resolved-at-import" else "unresolved-at-import",ifx issue=="" then tprint("source entry %",source+1) else literal_text(issue));
    }
    test_require(resolved+unresolved==1350,"original linked-dropdown count");
    test_require(F.write_entire_file("reports/hexinton-dropdown-links.tsv",builder_to_string(*dropdowns,,temp)),"write linked-dropdown report");
    print("Dropdown links: % resolved, % unresolved at import. Scripts were not activated; unresolved names are retained for runtime resolution.\n",resolved,unresolved);
}
