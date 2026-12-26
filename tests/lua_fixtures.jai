TEST_UTILITIES :: #string LUA
assert(getProcessIDFromProcessName('MemLab_missing_process_9945.exe')==nil)
local modules=enumModules(TEST_PID); assert(type(modules)=='table' and #modules>0)
for _,v in ipairs(modules) do
  assert(type(v.Name)=='string' and v.Name~='' and type(v.PathToFile)=='string')
  assert(v.Address>0 and v.Size>0 and type(v.Is64Bit)=='boolean')
end
assert(openProcess(TEST_PID)==true and getOpenedProcessID()==TEST_PID)
assert(openProcess(TEST_PID)==true and targetIs64Bit()==true)
assert(openProcess('MemLab_missing_process_9945.exe')==nil and getOpenedProcessID()==TEST_PID)
assert(#enumModules()==#modules)
local version,parts=getFileVersion(TEST_KERNEL)
assert(version==TEST_VERSION and parts.major==TEST_MAJOR, tostring(version).." / "..tostring(TEST_VERSION).." / "..tostring(parts.major))
assert(getFileVersion('Z:/MemLab_missing_version_file.exe')==nil)
assert(byteTableToWord(wordToByteTable(0xBEEF))==0xBEEF)
assert(byteTableToWord(wordToByteTable(-2),true)==-2)
assert(byteTableToDword(dwordToByteTable(0xF1234567))==0xF1234567)
assert(byteTableToDword(dwordToByteTable(-17),true)==-17)
assert(byteTableToQword(qwordToByteTable(0x12345678))==0x12345678)
assert(byteTableToFloat(floatToByteTable(1.25))==1.25)
assert(byteTableToDouble(doubleToByteTable(-98.125))==-98.125)
assert(not pcall(byteTableToWord,{1}))
assert(not pcall(byteTableToWord,{1,256}))
assert(not pcall(floatToByteTable,'not numeric'))
assert(loadstring('return 42')()==42)
assert(bAnd(0xF0,0xCC)==0xC0 and bOr(0x80,1)==0x81 and bXor(0xFF,0xF0)==15)
assert(bNot(0)==-1 and bShl(1,40)==1099511627776 and bShr(1099511627776,40)==1)
assert(not pcall(bShl,1,64))
local value,why=executeCodeEx(0,1,1,{type=1,value='not numeric'})
assert(value==nil and why:find('must contain a number',1,true))
local s=createStringlist(); assert(type(s)=='userdata')
s.beginUpdate(); assert(s.add('Beta',9)==0); assert(s:add('alpha',7)==1); s.endUpdate()
assert(s.Count==2 and s[0]=='Beta' and s.String[1]=='alpha' and s.Data[0]==9)
s.Data[1]=11; s.insert(1,'middle'); assert(s.Count==3 and s.getString(1)=='middle')
assert(s.indexOf('ALPHA')==2); s.CaseSensitive=true; assert(s.indexOf('ALPHA')==-1)
s.CaseSensitive=false; s.Sorted=true; assert(s[0]=='alpha' and s.Data[0]==11)
assert(s.add('Alpha')==0 and s.Count==3)
s.Duplicates=dupError; assert(not pcall(s.add,'ALPHA'))
s.Duplicates=dupAccept; s.add('Alpha'); assert(s.Count==4)
s.Sorted=false; s.clear(); s.Text='one\r\ntwo\nthree\r'
assert(s.Count==3 and s.Text=='one\r\ntwo\r\nthree\r\n')
s[1]='second'; s.exchange(0,2); s.move(2,0)
assert(s[0]=='one' and s[1]=='three' and s[2]=='second')
s.remove('THREE'); assert(s.Count==2)
local t=createStringList(); t.assign(s); t.addStrings(s); assert(t.Count==4)
t.Text='name=value\r\nother=second\r\n'; assert(t.Names[0]=='name' and t.Values.name=='value')
t.Values.name='new'; assert(t.Values.name=='new'); t.Values.name=''; assert(t.indexOfName('name')==-1)
t.CommaText='one,"two,too","a""b",'; assert(t.Count==4 and t[1]=='two,too' and t[2]=='a"b' and t[3]=='')
local csv=t.CommaText; t.CommaText=csv; assert(t.Count==4 and t[2]=='a"b')
t.Delimiter=';'; t.StrictDelimiter=true; t.DelimitedText=' a ;"b;c";'; assert(t[0]==' a ' and t[1]=='b;c' and t[2]=='')
assert(not pcall(function() return s[-1] end)); assert(not pcall(s.endUpdate))
s.destroy(); assert(not pcall(function() return s.Count end)); t:destroy()
print('UTILITIES_OK')
LUA;
TEST_SCANS :: #string LUA
local a,b=0x1002fffe,0x10031000
assert(writeBytes(a,0xD3,0x9A,0,0xF1,0x7E,0x42,0xD5))
local pattern='D3 9? ?? F1 7E 42 D5'
local s=AOBScan(pattern,'+W-X-C'); assert(type(s)=='userdata' and s.Count==1 and tonumber(s[0],16)==a); s.destroy()
assert(AOBScanUnique(pattern)==a)
assert(AOBScanUnique(pattern,'+X')==nil)
assert(AOBScanUnique(pattern,'-W')==nil)
assert(AOBScanUnique(pattern,'+W',1,'2')==a)
assert(AOBScanUnique(pattern,'+W',1,'4')==nil)
assert(AOBScanUnique(pattern,'+W',2,'FFFE')==a)
assert(not pcall(AOBScanUnique,pattern,'+Q'))
assert(not pcall(AOBScanUnique,pattern,'',1,'0'))
assert(copyMemory(a,7,b)==b)
assert(AOBScanUnique(pattern)==nil)
s=AOBScan(0xD3,0x9A,999,0xF1,0x7E,0x42,0xD5); assert(s.Count==2); s.destroy()
local ms=createMemScan(); assert(type(ms)=='userdata'); ms.setOnlyOneResult(true)
local done=0; ms.OnScanDone=function(sender) assert(sender==ms); done=done+1 end
ms.firstScan(soExactValue,vtByteArray,nil,pattern,nil,0x1002f000,0x10031fff,'+W',fsmNotAligned,'1',true,false,false,false)
ms.waitTillDone(); assert(ms.getOnlyResult()==a and ms.Result==a and done==1)
ms.newScan(); assert(ms.Result==0)
ms:firstScan(soExactValue,vtByteArray,nil,pattern,nil,a,a+5,'',fsmNotAligned,'1',true,false,false,false)
assert(ms.Result==0 and done==2)
assert(not pcall(ms.firstScan,soUnknownValue,vtByteArray,nil,pattern,nil,a,b,'',0,'',true,false,false,false))
ms.destroy(); assert(not pcall(function() return ms.Result end))
-- Copy overlap must read the source snapshot before writing the destination.
assert(copyMemory(b,7,b+1)==b+1 and readByte(b+1)==0xD3 and readByte(b+7)==0xD5)
print('SCANS_OK')
LUA;
TEST_RECORDS :: #string LUA
local a=getAddressList()
assert(type(a)=='userdata' and a.Count==12906)
local hp=a.getMemoryRecordByID(1337192613)
_oldHP=hp
assert(hp~=nil and hp.Type==vtDword and hp.Value=='314')
assert(hp.Parent~=nil and hp.Parent.Count>0)
assert(hp.OffsetCount==5 and hp.Offset[0]==0x138)
local address,offsets=hp.getAddress()
assert(address=='WorldChrMan' and #offsets==5 and offsets[5]==0x10EF8)
assert(hp.CurrentAddress==0x10017138)
assert(getAddress('GameDataMan')==0x10000100)
assert(readPointer('GameDataMan')==0x10000200)
assert(readPointer('[GameDataMan]+8')==0x10000300)
assert(readInteger(hp.CurrentAddress)==314)
assert(writeInteger(hp.CurrentAddress,315)); assert(readInteger(hp.CurrentAddress)==315)
assert(writeInteger(hp.CurrentAddress,314))
assert(writeFloat('region+30008',1.25)); assert(readFloat('region+30008')==1.25)
assert(not writeInteger('region+3FFFF',1))
if math.type then
  assert(writeQword('region+30000',0x7FFFFFFFFFFFFFFF))
  assert(readQword('region+30000')==0x7FFFFFFFFFFFFFFF)
end
local old=hp.Description
hp.Description='_MemLab_HP_test'
assert(a.getMemoryRecordByDescription('_MemLab_HP_test')==hp)
hp.Value='315'; assert(hp.Value=='315'); hp.Value='314'; hp.Description=old
hp.Active=true; assert(hp.Active); hp.Active=false; assert(not hp.Active)
local name=a.getMemoryRecordByID(1337191982)
assert(name.Value=='Traveler')
local marker=a.getMemoryRecordByDescription('_ZeroMarker')
assert(marker and marker.Aob.Size==0 and marker.Value=='')
assert(marker.CurrentAddress==0x10030020)
marker.Active=true; assert(marker.Active)
marker.Aob.Size=4; marker.Value='DE AD BE EF'; assert(marker.Value=='DE AD BE EF')
assert(readByte('region+30020')==0xDE)
marker.Active=false; marker.Aob.Size=0; assert(marker.Value=='')
assert(not pcall(function() marker.Aob.Size=513 end))
assert(writeQword('region+30060',0x10030080))
assert(writeByte('region+30040',1))
assert(writeInteger('region+30094',111)); assert(writeInteger('region+30098',222))
local dynamic=a.getMemoryRecordByDescription('_DynamicOffset')
assert(dynamic and dynamic.Value=='111' and dynamic.CurrentAddress==0x10030094)
assert(writeByte('region+30040',2))
assert(dynamic.Value=='222' and dynamic.CurrentAddress==0x10030098)
dynamic.Value='333'; assert(readInteger('region+30098')==333)
local bulk=a.getMemoryRecordByDescription('_BulkGroup')
assert(bulk and bulk.Count==2)
bulk.Value='17'; assert(readInteger('region+30100')==17 and readInteger('region+30104')==17)
assert(writeByte('region+30040',1)); assert(dynamic.Value=='111')
dynamic.Address='10030094'; dynamic.OffsetCount=0; assert(dynamic.Value=='111')
dynamic.setAddress('10030060',{0x18}); assert(dynamic.Value=='333')
dynamic.Offset[0]=0x14; assert(dynamic.Value=='111')
dynamic.OffsetText[0]='0x10+(4*readByte("region+30040"))'
assert(dynamic.Value=='111')
LUA;
TEST_ASSEMBLER_LUA :: #string LUA
assert(readInteger(getAddress('code')) ~= nil)
assert(getOpenedProcessID()>0)
local tick=getTickCount(); sleep(1); assert(getTickCount()>=tick)
assert(synchronize(function(a,b) return a+b end,4,5)==9)
local list=getAddressList()
assert(type(list)=='userdata' and list==getAddressList() and list==AddressList)
assert(list.Count==3 and list.getMemoryRecordByID(99)==list[0])
local group=list[0]; local child=group.Child[1]
assert(group.IsGroupHeader and group.Parent==nil and group.Count==2)
assert(child.Parent==group and group.Child[0].ID==1 and group.Child[0].Type==vtAutoAssembler)
assert(list.getMemoryRecordByDescription('Allocated data')==child)
assert(child.getAddress()=='code+100' and child.getCurrentAddress()==getAddress('code+100'))
child.Description='Edited byte'; assert(child.getDescription()=='Edited byte')
child.Value='7'; assert(child.Value=='7' and readByte('code+100')==7)
child.ShowAsHex=true; assert(child.Value=='0x07'); child.ShowAsHex=false
assert(group.Options:find('moActivateChildrenAsWell',1,true))
group.Collapsed=false; assert(not group.Collapsed)
assert(not pcall(function() return child.UnimplementedProperty end))
oldRecord=child
assert(getAddressSafe('missing_name') == nil)
assert(not pcall(getAddress, 'missing_name'))
assert(readSmallInteger('header')==0x5A4D)
assert(readSmallInteger('aa-fixture.dll')==0x5A4D)
assert(readFloat('fpdata+4')==2.0)
assert(writeByte('code+100', 255)); assert(readByte('code+100') == 255)
assert(writeSmallInteger('code+102', 513)); assert(readSmallInteger('code+102') == 513)
assert(writeInteger('code+104', -123)); assert(readInteger('code+104',true) == -123); assert(readInteger('code+104')==4294967173)
assert(writeQword('code+108', 1099511627776)); assert(readQword('code+108') == 1099511627776)
assert(writeFloat('code+110', 1.25)); assert(readFloat('code+110') == 1.25)
assert(writeDouble('code+118', 3.125)); assert(readDouble('code+118') == 3.125)
assert(writeString('code+140', 'Cinder')); assert(readString('code+140') == 'Cinder')
assert(writeBytes('code+160',{0,0,0,170})); assert(writeString('code+160',' X '))
assert(readString('code+160',3)==' X ' and readBytes('code+163',1)==170)
assert(writeSmallInteger('code+102',65535)); assert(readSmallInteger('code+102',true)==-1 and readSmallInteger('code+102')==65535)
assert(writeString('code+180', 'Hollow', true)); assert(readString('code+180', 32, true) == 'Hollow')
assert(writeBytes('code+200', {1,2,255})); local a,b,c=readBytes('code+200',3); assert(a==1 and b==2 and c==255)
local bytes=readBytes('code+200',3,true); assert(#bytes==3 and bytes[3]==255)
local many={}; for i=1,512 do many[i]=i%256 end
assert(writeBytes('code+400',many)); assert(select('#',readBytes('code+400',512))==512)
local script=[[
[ENABLE]
{$lua}
if syntaxcheck then return end
return 'alloc(nested,100)\nregistersymbol(nested)\nnested:\ndd 2A'
{$asm}
[DISABLE]
unregistersymbol(nested)
dealloc(nested)
]]
local ok,info=autoAssemble(script,false); assert(ok and type(info)=='table')
assert(readInteger('nested')==42)
assert(autoAssemble(script,false,info)); assert(getAddressSafe('nested')==nil)
aaChildren={}
local outer=[[
[ENABLE]
alloc(outer,10)
[DISABLE]
{$lua}
for i=1,20 do
  local name='child'..i
  local text='[ENABLE]\nalloc('..name..',10)\nregistersymbol('..name..')\n[DISABLE]\nunregistersymbol('..name..')\ndealloc('..name..')'
  local ok,info=autoAssemble(text,false); assert(ok)
  aaChildren[#aaChildren+1]={text,info}
end
{$asm}
dealloc(outer)
]]
local ok,outerInfo=autoAssemble(outer,false); assert(ok)
assert(autoAssemble(outer,false,outerInfo))
assert(getAddressSafe('child20')~=nil)
for _,child in ipairs(aaChildren) do assert(autoAssemble(child[1],false,child[2])) end
aaChildren=nil
assert(getAddressSafe('child20')==nil)
local group=getAddressList().getMemoryRecordByID(99)
group.Active=true; assert(group.Active and group.Child[0].Active and group.Child[1].Active)
group.Active=false; assert(not group.Active and not group.Child[0].Active and not group.Child[1].Active)
group.Child[0].Active=true; assert(group.Child[0].Active and not group.Child[0].LastAAExecutionFailed)
group.Child[1].Description='Allocated data'
assert(writeByte('code+100',255))
LUA;
TEST_CODEC :: #string LUA
local source=function(a,b) return a*2+b end
local encoded=encodeFunction(source)
assert(type(encoded)=='string' and decodeFunction(encoded)(4,3)==11)
assert(not pcall(decodeFunction,'!'))
assert(not pcall(decodeFunction,'~~~~~'))
assert(not pcall(decodeFunction,'00000'))
local symbol=0x10000100
registerSymbol('_CodecTest',symbol,true)
assert(getAddress('_CodecTest')==symbol)
unregisterSymbol('_CodecTest'); assert(getAddressSafe('_CodecTest')==nil)
LUA;
