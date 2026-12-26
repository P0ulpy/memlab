Tools_Archive :: #import "Extensions/Archive";
Tools_String :: #import "String";
#load "hash.jai";
tools_lua :: ()->bool {
    if !Task_File.make_directory_if_it_does_not_exist(".build") return false;
    archive:=".build/lua-5.3.6.tar.gz";
    if !task_exists(archive) && !task_exec(string.["curl.exe","--fail","--location","--proto","=https","--tlsv1.2","--output",archive,"https://www.lua.org/ftp/lua-5.3.6.tar.gz"]) return false;
    if task_options.dry return true;
    bytes,ok:=Task_File.read_entire_file(archive); if !ok return false; defer free(bytes);
    if tools_hash(bytes)!="fc5fd69bb8736323f026672b1b7235da613d7177e72558893a0bdcd320466d60" {
        print("Lua source SHA256 mismatch.\n",to_standard_error=true); return false;
    }
    // Validate the bounded archive in Jai. Windows uses its native tar reader;
    // the stdlib's filesystem extractor currently supports only Unix hosts.
    a,error:=Tools_Archive.read_archive(cast([]u8)bytes,.TAR_GZIP); if error.kind!=.NONE return false;
    defer Tools_Archive.free_archive(*a);
    for entry:a.entries {
        if !Tools_String.begins_with(entry.name,"lua-5.3.6/") || Tools_String.contains(entry.name,"..") || Tools_String.contains(entry.name,"\\") return false;
        if entry.kind!=.FILE && entry.kind!=.DIRECTORY return false;
    }
    if !task_exec(string.["tar.exe","-xf",archive,"-C",".build"]) return false;
    return task_exec(string.["jaic","tools/build_c.jai","-","lua"]);
}
tools_package :: ()->bool {
    if task_options.dry { print("[task] Jai ZIP archive and SHA256 manifest\n"); return true; }
    paths:=string.["bin/memlab.exe","bin/memlab-tests.exe","bin/memlab-tasks.exe","bin/aa-target.exe","bin/aa-fixture.dll","bin/lua53.dll","bin/lua53-license-and-readme.html","standalone-souls/bin/cinder-hollow.exe","standalone-souls/bin/eldenring.exe","examples/native-injection.CT","real-tables/eldenring_all-in-one_Hexinton-v8.0.4.CT","docs/commands.md","docs/native-test-handoff.md","docs/execution-engine.md","docs/hexinton-status.md","docs/item-give-acceptance.md","tests/acceptance/item-give.json","reports/hexinton-lua-dependencies.tsv","reports/hexinton-lua53-syntax.txt","reports/hexinton-dropdown-links.tsv"];
    items:[..]Tools_Archive.Archive_Item; contents:[..]string;
    defer { for contents free(it); array_free(contents); array_free(items); }
    manifest:String_Builder; defer reset(*manifest); append(*manifest,"{\"native_execution_tested\":false,\"files\":[");
    for path:paths {
        source:=ifx path=="bin/memlab.exe" then tprint("bin/%.exe",task_options.name) else path;
        bytes,ok:=Task_File.read_entire_file(source); if !ok { print("Missing %\n",source,to_standard_error=true); return false; }
        array_add(*contents,bytes); array_add(*items,.{name=path,data=cast([]u8)bytes,method=.DEFLATE});
        if it_index>0 append(*manifest,",");
        print(*manifest,"{\"path\":\"%\",\"bytes\":%,\"sha256\":\"%\"}",path,bytes.count,tools_hash(bytes));
    }
    append(*manifest,"]}");
    array_add(*items,.{name="manifest.json",data=cast([]u8)builder_to_string(*manifest,,temp)});
    readme::"MemLab native tests\n\nExtract all files together. Run bin/memlab-tasks.exe inject\nFor the original-table four-stone gate alone: bin/memlab-tasks.exe test item-give\n\nThis runs only owned-target tests. The kit includes Cinder Hollow and its game-owned eldenring.exe native ABI module; keep the two game files together. Native original-Give validation is pending on your test host. Full CE compatibility is not certified. See docs/native-test-handoff.md.\n";
    array_add(*items,.{name="README.txt",data=cast([]u8)readme});
    packed,error:=Tools_Archive.encode_archive(items,.ZIP); if error.kind!=.NONE return false;
    defer free(packed.data);
    verified,verify_error:=Tools_Archive.read_archive(packed,.ZIP); if verify_error.kind!=.NONE return false;
    defer Tools_Archive.free_archive(*verified);
    if verified.entries.count!=items.count return false;
    for item:items {
        value,problem:=Tools_Archive.read_entry(*verified,it_index); if problem.kind!=.NONE return false;
        defer Tools_Archive.free_archive(*value);
        if cast(string)value.bytes!=cast(string)item.data return false;
    }
    filename:=tprint("bin/memlab-native-tests-%.zip",Tools_Tick());
    if !Task_File.write_entire_file(filename,cast(string)packed) return false;
    print("Packaged % (SHA256 %)\n",filename,tools_hash(cast(string)packed)); return true;
}
#scope_file
kt :: #system_library "kernel32";
Tools_Tick :: ()->u64 #foreign kt "GetTickCount64";
