test_gaps :: () {
    game:Test_Child;test_start(*game,string.["standalone-souls/bin/cinder-hollow.exe","--live-test"]);defer test_close(*game);
    token:=test_session(*game);
    for path:test_runtime_paths() {
        app:Inspector;test_app_open(*app,"",token);defer test_app_close(*app);
        test_lua(*app,path,#string LUA
local a=getAddressList();local n=a.Count
local group=a.createMemoryRecord();group.Description='Dynamic group';group.IsGroupHeader=true
local r=a.createMemoryRecord();r.Description='Dynamic float';r.Type=vtSingle;r.Address='10030000';r.Value='1.25';r.appendToEntry(group)
assert(a.Count==n+2 and group.Child[0]==r and r.Parent==group and r.NumericalValue==1.25)
local log={}
r.OnActivate=function(self,before,current) assert(self==r);log[#log+1]={before,current};return true end
r.OnDeactivate=function(self,before,current) log[#log+1]={before,current};return true end
r.Active=true;assert(r.Active and #log==2 and log[1][1] and not log[1][2] and not log[2][1] and log[2][2])
r.Active=false;assert(not r.Active and #log==4)
r.OnActivate=function() return false end;r.Active=true;assert(not r.Active)
r.OnActivate=nil
r.OnActivate=function() error('owned callback failure') end
r.Active=true;assert(not r.Active and r.LastAAExecutionFailed and r.LastAAExecutionFailedReason:find('owned callback failure',1,true))
r.OnActivate=function(self,before) if before then for i=1,80 do a.createMemoryRecord() end end;return true end
r.Active=true;assert(r.Active and not r.LastAAExecutionFailed);r.Active=false;r.OnActivate=nil
local list=r.DropDownList;assert(type(list)=='userdata')
list.beginUpdate();list.add('1:first');list.add('2:second');list.endUpdate()
assert(r.DropDownList==list and r.DropDownCount==2 and r.DropDownValue[1]=='2' and r.DropDownDescription[0]=='first')
list[0]='3:third';assert(r.DropDownValue[0]=='3');list.clear();assert(r.DropDownCount==0)
local linked=a.createMemoryRecord();linked.Description='Linked dropdown'
linked.DropDownLinkedMemrec=r.Description;linked.DropDownLinked=true
linked.DropDownReadOnly=true;linked.DropDownDescriptionOnly=true;linked.DisplayAsDropDownListItem=true
assert(linked.DropDownReadOnly and linked.DropDownDescriptionOnly and linked.DisplayAsDropDownListItem)
assert(linked.DropDownList==list);list.add('4:fourth');assert(linked.DropDownValue[0]=='4')
list[0]='5:fifth';assert(linked.DropDownValue[0]=='5' and linked.DropDownDescription[0]=='fifth')
r.DropDownLinkedMemrec=linked.Description;r.DropDownLinked=true;assert(not pcall(function() return linked.DropDownCount end))
r.DropDownLinked=false;linked.DropDownLinkedMemrec='No such record';assert(not pcall(function() return linked.DropDownList end))
linked.DropDownLinked=false;assert(linked.DropDownCount==0)
local own=linked.DropDownList;own.add('7:own');linked.DropDownLinkedMemrec=r.Description;linked.DropDownLinked=true
own.add('8:retained own list');assert(linked.DropDownList==list and r.DropDownCount==1)
linked.DropDownLinked=false;assert(linked.DropDownCount==2 and linked.DropDownValue[1]=='8')
linked.DropDownLinked=true;linked.DropDownLinkedMemrec='Created later'
assert(not pcall(function() return linked.DropDownCount end))
local later=a.createMemoryRecord();later.Description='Created later';later.DropDownList.add('9:late')
assert(linked.DropDownList==later.DropDownList and linked.DropDownValue[0]=='9')
local wide=a.createMemoryRecord();wide.Type=vtUnicodeString;assert(wide.Type==vtUnicodeString)
local s=a.createMemoryRecord();s.Type=vtAutoAssembler;s.Script='[ENABLE]'..string.char(10)..'[DISABLE]';s.appendToEntry(group)
assert(s.Type==vtAutoAssembler and s.Script:find('[ENABLE]',1,true) and group.Count==2)
local survivor=a.createMemoryRecord();survivor.Type=vtAutoAssembler;survivor.Script='[ENABLE]\n// survivor\n[DISABLE]'
s.Type=vtDword;s.Address='10030100';s.Value='42';assert(s.Type==vtDword and s.Value=='42' and survivor.Script:find('survivor',1,true))
group.Type=vtString;group.Address='10030120';group.String.Size=16;group.String.Unicode=true;group.Value='Owned UTF16'
assert(group.String.Size==16 and group.String.Unicode and group.Value=='Owned UTF16')
assert(not pcall(function() group.String.Size=257 end));assert(group.String.Size==16)
assert(not pcall(function() group.String.Size=1.5 end))
assert(not pcall(function() group.String.Codepage=true end))
group.String.Unicode=false;group.String.Size=512;assert(not pcall(function() group.String.Unicode=true end));assert(not group.String.Unicode)
local bits=a.createMemoryRecord();bits.Type=vtBinary;bits.Address='10030180';bits.Binary.Startbit=3;bits.Binary.Size=4
writeByte('10030180',0x85);bits.Value='10';assert(readByte('10030180')==0xD5 and bits.Value=='10')
assert(not pcall(function() bits.Binary.Startbit=8 end));assert(bits.Binary.Startbit==3)
bits.Active=true;assert(not pcall(function() bits.Binary.Size=5 end));bits.Active=false
local bytes={};for i=1,65536 do bytes[i]=i%256 end
assert(writeBytes('region+20000',bytes));local read=assert(readBytes('region+20000',65536,true));assert(#read==65536 and read[513]==1 and read[65536]==0)
assert(readBytes('region+20000',1048577,true)==nil)
assert(writeBytes('region+20000',{11,22,33}));local x,y,z=readBytes('region+20000',3);assert(x==11 and y==22 and z==33)
assert(not writeBytes('region+20000',{1.5}));assert(not writeBytes('region+20000',{256}))
local hits=0;local h=createHotkey(function(self) hits=hits+1 end,{VK_CONTROL,VK_F24});assert(type(h)=='userdata')
local k1,k2=h.getKeys();assert(k1==VK_CONTROL and k2==VK_F24)
assert(h.DelayBetweenActivate==0);h.DelayBetweenActivate=100;assert(h.DelayBetweenActivate==100)
_mlHotkeySample(h,true,1000);_mlHotkeySample(h,true,1200);assert(hits==1)
_mlHotkeySample(h,false,1201);_mlHotkeySample(h,true,1300);assert(hits==2)
h.Enabled=false;_mlHotkeySample(h,true,1500);assert(hits==2)
h.Enabled=true;h.setOnHotkey(function() hits=hits+10 end);_mlHotkeySample(h,true,1600);assert(hits==12)
h:setKeys(VK_F23);assert(h.getKeys()==VK_F23);h:setOnHotkey(function() hits=hits+100 end)
_mlHotkeySample(h,true,1800);assert(hits==112)
local getter=h.getKeys;h.destroy();assert(not pcall(getter))
assert(not pcall(createHotkey,function() end,{1,1}))
LUA);
    }
    engine:AA_Engine;session:AA_Session;region:Region;bytes:Value_Buffer;
    cases:=Test_Step.[.{"not rax","48 F7 D0"},.{"neg r8d","41 F7 D8"},.{"shl rax,4","48 C1 E0 04"},.{"sar r9,cl","49 D3 F9"},.{"imul rax,r9","49 0F AF C1"},.{"movsxd r8,eax","4C 63 C0"},
        .{"movzx r8,byte ptr [r9+10]","4D 0F B6 81 10 00 00 00"},.{"movsx eax,word ptr [rsp-4]","0F BF 84 24 FC FF FF FF"},
        .{"movzx eax,byte ptr [100]","0F B6 05 F9 00 00 00"},.{"mov word ptr [r8],1234","66 41 C7 80 00 00 00 00 34 12"},
        .{"mov byte ptr [100],7F","C6 05 F9 00 00 00 7F"},.{"mov word ptr [100],1234","66 C7 05 F7 00 00 00 34 12"},
        .{"movss xmm0,dword ptr [rax]","F3 0F 10 80 00 00 00 00"},.{"movsd qword ptr [r9+10],xmm9","F2 45 0F 11 89 10 00 00 00"}];
    for cases {
        count,issue:=aa_encode_instruction(*engine,*session,*region,it.command,0,1,*bytes);test_require(issue=="",issue);
        expected,ok:=aa_pattern(it.expected);test_require(ok && count==expected.used,"instruction length");
        for i:0..count-1 test_require(bytes.bytes[i]==expected.value.bytes[i],"instruction bytes");
    }
    for line:string.["mov byte ptr [rax],100","mov word ptr [100],10000","movzx eax,dword ptr [rax]","imul rax,eax","shl rax,100","movsxd eax,rax","movss xmm0,byte ptr [rax]","movsd word ptr [rax],xmm1"] {
        count,issue:=aa_encode_instruction(*engine,*session,*region,line,0,1,*bytes);test_require(count==0 && issue!="","reject invalid operand width/count");
    }
}
