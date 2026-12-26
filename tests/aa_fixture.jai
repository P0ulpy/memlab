TEST_ASSEMBLER :: #string AA
{
Comment-only directives must never run:
{$lua}
error('comment was executed')
{$asm}
}
{$strict}
[ENABLE]
define(target,$address)
define(originalBytes,7B 00 00 00)
assert(target,originalBytes)
aobScanRegion(marker,target,target+4,7B ?? 00 00)
aobScanModule(header,aa-target.exe,4D 5A)
registersymbol(marker)
registersymbol(header)
alloc(code,1000,target)
label(entry)
label(loop)
label(fpdata)
registersymbol(code)
registersymbol(fpdata)
code:
entry:
lea rax,[target]
mov r8d,300
add r8d,9
mov [rax],r8d
mov ecx,3
loop:
dec ecx
jne loop
mov r9,fpdata
movss xmm1,[fpdata]
addss xmm1,xmm1
movss [fpdata+4],xmm1
xor eax,eax
ret
fpdata:
dd 3F800000
dd 0
createThreadAndWait(entry)
loadLibrary("$dllPath")
[DISABLE]
target:
db originalBytes
unregistersymbol(code)
unregistersymbol(fpdata)
unregistersymbol(marker)
unregistersymbol(header)
dealloc(code)
AA;