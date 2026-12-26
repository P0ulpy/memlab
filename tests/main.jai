#load "../src/inspector.jai";
#load "support.jai";
#load "lua_fixtures.jai";
#load "aa_fixture.jai";
#load "native_fixture.jai";
#load "suites.jai";
#load "report.jai";
#load "forms.jai";
#load "item_give.jai";
#load "gaps.jai";
main :: () {
    args:=get_command_line_arguments();
    test_require(args.count>=2,"usage: memlab-tests GROUP [INSPECTOR]");
    test_root=get_working_directory();
    test_inspector=test_absolute(ifx args.count>=3 then args[2] else "bin/memlab.exe");
    test_require(F.make_directory_if_it_does_not_exist(".build"),"create test scratch directory");
    test_suite(args[1]);
    print("PASS Jai suite: %\n",args[1]);
}
