#import "Compiler";
#load "aa-target.jai";
#run {
    set_build_options_dc(.{output_executable_name="aa-target",output_path=tprint("%/../bin",#filepath)});
}
