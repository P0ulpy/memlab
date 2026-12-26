/* Cinder Hollow's own native ABI module for the supplied table. This is not
   Elden Ring code: signature prefixes supplied in the CT lead to our dispatcher
   and game-owned Jai inventory. Never load it into another application's PID. */
#include <windows.h>
#include <stdint.h>
#include <string.h>
#include <wchar.h>
typedef uint64_t (__cdecl *inventory_sink)(void *,const unsigned char *,uint32_t);
__declspec(dllexport) void *ch_inventory_state;
static inventory_sink sink;
static uint64_t unused_slot;
static unsigned char param_base[0x88+185*72];
static unsigned char headers[185][256], nodes[185][256], tables[185][256];
static wchar_t names[185][32];
static void *param_base_slot=param_base;
#pragma section(".chabi",read,write)
__declspec(allocate(".chabi")) static unsigned char code[4096];
static void ptr(void *at,const void *value) { memcpy(at,&value,sizeof value); }
static void dword(void *at,uint32_t value) { memcpy(at,&value,4); }
static void relative(unsigned char *at,const void *destination) {
    intptr_t displacement=(const unsigned char *)destination-(at+4);
    int32_t value=(int32_t)displacement; memcpy(at,&value,4);
}
static size_t pattern(unsigned char *out,const char *hex) {
    size_t n=0;
    while(*hex) { char a=*hex++; if(a==' ')continue; char b=*hex++;
        int x=a>='A'?a-'A'+10:a-'0', y=b>='A'?b-'A'+10:b-'0'; out[n++]=(unsigned char)((x<<4)|y);
    } return n;
}
static uint64_t __cdecl dispatch(void *context,const unsigned char *request,void *output,void *unused) {
    unsigned char copy[4+64*16]; SIZE_T read=0; uint32_t count;
    (void)output;(void)unused;
    if(context!=ch_inventory_state || !sink || !request) return 0;
    if(!ReadProcessMemory(GetCurrentProcess(),request,&count,4,&read) || read!=4 || !count || count>64) return 0;
    uint32_t size=4+count*16;
    if(!ReadProcessMemory(GetCurrentProcess(),request,copy,size,&read) || read!=size) return 0;
    PSRWLOCK lock=(PSRWLOCK)((unsigned char *)context+8);
    AcquireSRWLockExclusive(lock); uint64_t result=sink(context,copy,size); ReleaseSRWLockExclusive(lock);
    return result;
}
__declspec(dllexport) int ch_initialize(void *inventory,inventory_sink callback) {
    if(!inventory || !callback || ch_inventory_state) return 0;
    ch_inventory_state=inventory; sink=callback;
    for(unsigned i=0;i<185;i++) {
        ptr(param_base+0x88+i*72,headers[i]); ptr(headers[i]+0x80,nodes[i]); ptr(nodes[i]+0x80,tables[i]);
        _snwprintf_s(names[i],32,_TRUNCATE,L"CinderParam%u",i); ptr(headers[i]+24,names[i]);
        tables[i][10]=1; dword(tables[i]+64,0); dword(tables[i]+72,0x80); dword(tables[i]+96,0xA0);
    }
    memset(code,0x90,sizeof code);
    unsigned char *accessor=code;
    size_t n=pattern(accessor,"44 8B 61 1C 41 8B FC C1 EF 07 40 80 E7 01 41 C1 EC 08 41 80 E4 01 48 8B 0D");
    relative(accessor+n,&ch_inventory_state);
    unsigned char *add=code+256;
    n=pattern(add,"40 55 56 57 41 54 41 55 41 56 41 57 48 8D AC 24 70 FF FF FF 48 81 EC 90 01 00 00 48 C7 45 C8 FE FF FF FF 48 89 9C 24 D8 01 00 00 48 8B 05");
    relative(add+n,&unused_slot); n+=4;
    add[n++]=0x48; add[n++]=0xB8; ptr(add+n,(const void *)dispatch); n+=8;
    n+=pattern(add+n,"FF D0 48 8B 9C 24 D8 01 00 00 48 81 C4 90 01 00 00 41 5F 41 5E 41 5D 41 5C 5F 5E 5D C3");
    unsigned char *param=code+512;
    n=pattern(param,"48 8B 0D 00 00 00 00 90 90 90 90 90 90 90 90 90 E8 00 00 00 00 48 85 C0 0F 84 00 00 00 00 48 8B 80 80 00 00 00 48 8B 90 80 00 00 00");
    (void)n; relative(param+3,&param_base_slot);
    DWORD old; if(!VirtualProtect(code,sizeof code,PAGE_EXECUTE_READ,&old)) return 0;
    return FlushInstructionCache(GetCurrentProcess(),code,sizeof code)!=0;
}
