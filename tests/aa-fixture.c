/* Test-only DLL: no imports, CRT, threads, or external effects. */
__declspec(dllexport) unsigned fixture_value = 0x5eed1234;
int __stdcall DllMain(void *module, unsigned reason, void *reserved) {
    (void)module; (void)reason; (void)reserved;
    return 1;
}
