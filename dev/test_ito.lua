-- Ito uses the guarded, cancellable resident-speech path, never a different voice.
package.loaded.logger=setmetatable({},{__index=function() return function() end end})
package.loaded.audiobook_gettext=function(s) return s end
package.loaded.device={isAndroid=function() return false end,isPocketBook=function() return true end,isKindle=function() return false end,model='PB700'}
package.loaded['ui/uimanager']={scheduleIn=function() end}
package.loaded['ui/time']={}
package.loaded['ui/widget/infomessage']={}
package.loaded['ffi/util']={template=function(s) return s end}
local E=dofile('ttsengine.lua');local S=dofile('rhvoicesettings.lua');local I=dofile('itosettings.lua')
local Menu=dofile('menubuilder.lua')
local n=0;local function check(v,m)n=n+1;assert(v,m)end
check(I.prepare('$1,250.75 and 3.05.',S.options(nil))=='1250 dollars and 75 cents and 3 point zero five.','currency, grouped numbers and decimals keep their meaning')
check(I.prepare('1,000,000 items; 1,25 is punctuation.',S.options(nil))=='1000000 items; 1,25 is punctuation.','large grouped numbers normalize without guessing malformed grouping')
check(I.prepare('Dr. Brown met Mr. Smith.',S.options(nil))=='doctor Brown met mister Smith.','titles do not become false sentence endings')
check(I.prepare('“ﬁne”',S.options(nil))=='fine','Ito frontend normalizes ligatures and removes double quotes')
check(I.prepare('$1.01, $1.00, $0.01, $0.50 and $12.5',{})=='1 dollar and 1 cent, 1 dollar, 1 cent, 50 cents and 12 dollars and 50 cents','currency agreement and fractional dollars')
check(I.prepare('At 3:05 p.m. we left.',{})=='At 3 oh 5 P M we left.','clock time is not a pause or a decimal')
check(I.prepare('By 8:00am, then at 3:05pm.',{})=='By 8 eigh em, then at 3 oh 5 pm.','attached times')
check(I.prepare('Wait… wait... go.',{})=='Wait… wait… go.','use one native pause token for an ellipsis')
check(I.prepare('By 8:00 a.m. he left.',{})=='By 8 eigh em he left.','explicit meridiem at the hour')
check(I.prepare('12:45, 99:12, 12:34:56',{})=='12 45, 99:12, 12:34:56','leave invalid or three-component times intact')
check(I.prepare('Dr. J. R. Smith went to the U.S.A.',{})=='doctor J R Smith went to the U S eigh.','titles, initials and dotted abbreviations')
check(I.prepare('Try e.g. oranges, i.e. citrus.',{})=='Try for example oranges, that is citrus.','common Latin abbreviations')
check(I.prepare('I read it yesterday. I read it every day.',{})=='I red it yesterday. I read it every day.','past and present stay distinct')
check(I.prepare('She will read it. Yesterday I left.',{})=='She will read it. Yesterday I left.','no cues across sentence breaks')
check(I.prepare('The lead pipe and the lead singer.',{})=='The led pipe and the lead singer.','metal and leadership stay distinct')
check(I.prepare('Wind the clock. The wind blew.',{})=='wined the clock. The wind blew.','clock and weather')
check(I.prepare('The lead pipe.',{natural=false})=='The lead pipe.','context rules can be disabled')
local function word(w,before,after,expected,mode,options)
    local result,format=I.request(w,options or {},{before=before,after=after})
    check(result==expected and format==(mode or 'text'),'word '..w..' -> '..result..' ('..format..')')
end
word('read','I had ',' it','ɹˈɛd .','ipa')
word('read','I will ',' it','read.')
word('record','I want to ',' it','ɹᵻkˈɔːɹd .','ipa')
word('record','a ',' was broken','record.')
word('record','to ',nil,'my spelling.','text',{corrections={record='my spelling'}})
word('record','to ',nil,'record.','text',{natural=false})
word('live','They ',' here','lˈɪv .','ipa')
word('live','A ',' show','live.')
word('lives','She ',' in London','lˈɪvz .','ipa')
word('lead',nil,' pipe','lˈɛd .','ipa')
word('wind','to ',' a clock','wˈaɪnd .','ipa16',{precise=true})
word('minute','in ',' detail','maɪnˈuːt .','ipa')
word('wound','the ',' healed','wound.')
word('cat,',nil,nil,'cat.')
word('cat.',nil,nil,'cat.','text16',{precise=true})
word('mother-in-law',nil,nil,'mother-in-law.')
word('can’t',nil,nil,"can't.")
check(I.needsContext('“Record,”') and not I.needsContext('recorder'),'ordinary selections do not access document context')
local settings={rhvoice_voice='Bdl',rhvoice_pitch=.9,rhvoice_corrections={reader='reeder'}}
local plugin={getSetting=function(_,k,d)if settings[k]~=nil then return settings[k]end;return d end,setSetting=function(_,k,v)settings[k]=v end,stopReadAlong=function() end}
local engine=setmetatable({plugin=plugin,backend='ito',ito_bin='/reader/ito/ito-speak',rhvoice_bin='/reader/rhvoice/rhvoice-slt',rate=.5,volume=.25,plugin_dir='/reader'}, {__index=E})
plugin.tts_engine=engine
engine.supportsPocketBookSpeaker=function()return true end;engine.getPocketBookAudioDevice=function()return 'era-speaker'end
local requested
local client={binary=engine.ito_bin,request=function(_,text,output,rate,volume,lead,current,done,options)
    requested={text=text,output=output,rate=rate,volume=volume,lead=lead,options=options};return {cancel=function()end}
end}
plugin._rhvoice_service=client
local opts=engine:getRHVoiceOptions()
check(opts.voice=='ItoFemale' and opts.pitch==1 and settings.rhvoice_voice=='Bdl' and settings.rhvoice_pitch==.9,'Ito uses its female model without overwriting RHVoice settings')
check(engine:_getRHVoiceClient()==client,'resident worker uses Ito binary')
engine:_requestRHVoice('reader costs $1.25','/tmp/not-generated.wav',function()return true end,function()end)
check(requested.text=='reeder costs 1 dollar and 25 cents' and requested.options.format=='text','Ito receives corrected plain text and proper numbers')
check(requested.rate==.5 and requested.volume==.25 and requested.lead==350,'selected speed, volume and speaker guard reach actual synthesis')
check(requested.options.voice=='ItoFemale' and requested.options.pitch==1,'a saved RHVoice override cannot select the wrong Ito voice')
local signature=engine:_rhvoiceSignature('reader');engine.volume=.5
check(signature~=engine:_rhvoiceSignature('reader'),'prefetch identity follows volume')
signature=engine:_rhvoiceSignature('reader');settings.rhvoice_corrections.reader='reed er'
check(signature~=engine:_rhvoiceSignature('reader'),'Ito prefetch follows pronunciation corrections')
local selected,preview
plugin.previewVoice=function(_,id)preview=id end
engine.espeak_lib_path='test';engine._nativeHelperConfigured=function()return false end;engine.getSntJpStatus=function()return {complete=false}end
engine.setBackend=function(self,b)self.backend=b;selected=b end
local rows=Menu.buildEngineSelectMenu(plugin);local found
for i,row in ipairs(rows)do if row.text=='Ito (offline English neural voice)' then found=i end end
check(found and rows[found+1].text:find('Preview'),'Ito offers engine selection and an adjacent preview')
rows[found+1].callback();check(preview=='ito' and settings.tts_backend==nil,'preview leaves saved reading engine unchanged')
rows[found].callback();check(selected=='ito' and settings.tts_backend=='ito','explicit selection persists Ito')
local menu=Menu.buildItoMenu(plugin);menu[2].callback();check(preview=='ito','Ito settings preview uses its own voice')
plugin.toggleSetting=function(self,k,d) self:setSetting(k,not self:getSetting(k,d)) end
local precision=menu[3]
local oldsignature=engine:_rhvoiceSignature('record')
check(not precision.checked_func(),'keep normal precision by default')
precision.callback()
check(precision.checked_func() and oldsignature~=engine:_rhvoiceSignature('record'),'precision invalidates prefetch')
local reader=dofile('wordreader.lua'):new{engine=engine}
engine._piper={cleanQueue=function()end}
reader:read('record',{before='I want to ',after=' a song'})
check(requested.text=='ɹᵻkˈɔːɹd .' and requested.options.format=='ipa16','read word passes only selected pronunciation through real engine')
reader:stop()
reader:preview('Hello there.')
check(requested.text=='Hello there.' and requested.options.format=='text16','a preview does not inherit word context')
reader:stop()
precision.callback()
reader:read('record')
check(requested.text=='record.' and requested.options.format=='text','normal word uses a sentence ending and default precision')
reader:stop()
engine.ito_bin=nil;local absent=true
for _,row in ipairs(Menu.buildEngineSelectMenu(plugin)) do if row.text=='Ito (offline English neural voice)' then absent=false end end
check(absent,'missing Ito model/runtime is not offered as a working engine')
print('ok - '..n..' Ito frontend, engine, preview, settings and pronunciation checks passed')
