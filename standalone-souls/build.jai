#import "Compiler";
#import "Basic";
B :: #import "BuildCpp";
F :: #import "File";
#load "src/main.jai";
#load "version_resource.jai";
#run {
    assert(F.make_directory_if_it_does_not_exist(tprint("%/bin",#filepath)));
    resource:=tprint("%/bin/cinder-native.res",#filepath); assert(write_contract_version(resource));
    assert(B.build_cpp_dynamic_lib(tprint("%/bin/cinder-native",#filepath),tprint("%/src/native_contract.c",#filepath),library_files=string.[resource]));
    module,read:=F.read_entire_file(tprint("%/bin/cinder-native.dll",#filepath)); assert(read);
    assert(F.write_entire_file(tprint("%/bin/eldenring.exe",#filepath),module)); free(module);
    name := "cinder-hollow";
    for get_toplevel_command_line() {
        if it.count<=5 continue;
        if string.{count=5,data=it.data}!="name=" continue;
        name=string.{count=it.count-5,data=it.data+5};
        assert(name.count<=64);
        for name assert((it>=65 && it<=90) || (it>=97 && it<=122) || (it>=48 && it<=57) || it==45 || it==95);
    }
    set_build_options_dc(.{output_executable_name=name,output_path=tprint("%/bin",#filepath)});
}
