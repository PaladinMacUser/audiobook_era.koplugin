-- American English input for Ito. All edits affect only the synthesis copy.
local dir=debug.getinfo(1,'S').source:match('^@(.*/)') or './'
local Settings=dofile(dir..'rhvoicesettings.lua')
local English=dofile(dir..'englishspeech.lua')
local Ito={}

local titles={mr='mister',mrs='missus',ms='miz',dr='doctor',prof='professor',rev='reverend',
    capt='captain',lt='lieutenant',col='colonel',gen='general',sgt='sergeant'}
local digits={'one','two','three','four','five','six','seven','eight','nine',[0]='zero'}
local function money(dollars, cents)
    local d = dollars..(tonumber(dollars)==1 and ' dollar' or ' dollars')
    local n = tonumber(cents) or 0
    if n==0 then return d end
    local c = n..(n==1 and ' cent' or ' cents')
    return tonumber(dollars)==0 and c or d..' and '..c
end

local function abbreviations(text)
    text=text:gsub('%f[%a]([%a]+)%.(%s+)(%u)',function(title,space,name)
        return (titles[title:lower()] or (title..'.'))..space..name
    end)
    text=text:gsub('%f[%a][Ee]%.[Gg]%.','for example'):gsub('%f[%a][Ii]%.[Ee]%.','that is')
    -- Strip internal dots that Ito would otherwise use as sentence boundaries.
    text=text:gsub('%f[%a]([AaPp])%.[Mm]%.()',function(period,pos)
        local suffix=text:sub(pos):match('^%s+%a') or text:sub(pos,pos):match('[,;:!?]')
        return (period:lower()=='a' and 'eigh em' or 'P M')..(suffix and '' or '.')
    end)
    text=text:gsub('%f[%a](%u%.%u%.[%u%.]*)()',function(abbr,pos)
        if abbr:gsub('%u%.','')~='' then return abbr end
        local letters={}
        for letter in abbr:gmatch('%u') do letters[#letters+1]=letter=='A' and 'eigh' or letter end
        local stop = pos>#text
        return table.concat(letters,' ')..(stop and '.' or '')
    end)
    -- Replace initials before names without consuming the next initial.
    return (text:gsub('%f[%a]([A-HJ-UW-Z])%.()',function(letter,pos)
        if text:sub(pos):match('^%s+%u') then return letter=='A' and 'eigh' or letter end
    end))
end

local function clock(text)
    -- Separate attached time suffixes before expanding the hours and minutes.
    text=text:gsub('(%d:%d%d)([AaPp]%.?[Mm])%f[%A]','%1 %2')
    text=text:gsub('()(%d%d?):(%d%d)()',function(start,h,m,finish)
        if start>1 and text:sub(start-1,start-1):find('[%w:]') or text:sub(finish,finish):find('[%d:]')
                or tonumber(h)>23 or tonumber(m)>59 then return end
        local hour=tostring(tonumber(h))
        if m=='00' then
            if text:sub(finish):match('^%s*[AaPp]%.?[Mm]%f[%A]') then return hour end
            return hour.." o'clock"
        end
        return hour..(tonumber(m)<10 and ' oh ' or ' ')..tonumber(m)
    end)
    return (text:gsub('(%d%s+)[Aa][Mm]%f[%A]','%1eigh em'))
end

-- Pronunciations in Ito's own stressed IPA alphabet, verified against the
-- reference front end in verb phrases. Only select a variant for strong cues.
local verbs={
    record='ɹᵻkˈɔːɹd', present='pɹɪzˈɛnt', project='pɹədʒˈɛkt', object='ɑːbdʒˈɛkt',
    conduct='kəndˈʌkt', permit='pɚmˈɪt', suspect='səspˈɛkt', protest='pɹətˈɛst',
    progress='pɹəɡɹˈɛs', contract='kəntɹˈækt', increase='ɪŋkɹˈiːs', rebel='ɹᵻbˈɛl',
    wind='wˈaɪnd', close='klˈoʊz', live='lˈɪv', use='jˈuːz', tear='tˈɛɹ', bow='bˈaʊ',
    house='hˈaʊz', abuse='ɐbjˈuːz', perfect='pɚfˈɛkt', desert='dᵻzˈɜːt',
}
local modal={to=true,will=true,would=true,can=true,could=true,should=true,must=true,
    shall=true,might=true,may=true,did=true,does=true,['do']=true}
local metal={pipe=true,pipes=true,paint=true,poisoning=true,bullet=true,bullets=true,
    ore=true,ingot=true,ingots=true,weights=true,metal=true}
local function bare(word)
    return English.prepare(word):match('^%s*[%p]*([%a]+)[%p]*%s*$')
end
function Ito.needsContext(word)
    local w=(bare(word) or ''):lower()
    return verbs[w]~=nil or w=='read' or w=='lead' or w=='lives' or w=='wound' or w=='minute'
end
local function variant(w,left,right)
    local prev=left:match("([%a']+)%s*$") or ''
    local nextword=right:match('^%s*(%a+)') or ''
    if w=='lead' and metal[nextword] then return 'lˈɛd','led' end
    if w=='minute' and (nextword=='details' or nextword=='detail') then return 'maɪnˈuːt' end
    if w=='read' then
        if prev=='had' or prev=='has' or prev=='have' or prev=="i've" or prev=="we've"
                or prev=="they've" or prev=="you've"
                or left:match('%f[%a]had%s+just%s*$') or left:match('%f[%a]had%s+already%s*$') then return 'ɹˈɛd','red' end
        if (prev=='he' or prev=='she' or prev=='i' or prev=='we' or prev=='they') then
            local clause=right:match('^[^,%.;:!?]*'):sub(1,60)
            if clause:match('%f[%a]yesterday%f[%A]') or clause:match('%f[%a]last%s+night%f[%A]') then
                return 'ɹˈɛd','red'
            end
        end
    end
    if w=='wind' and (right:match('^%s*the%s+clock%f[%A]') or nextword=='up') then
        return verbs.wind,'wined'
    end
    if w=='wound' and (prev=='had' or prev=='have' or prev=='has' or nextword=='around') then return 'wˈaʊnd' end
    if w=='live' and (prev=='i' or prev=='we' or prev=='they' or prev=='you') then return verbs.live end
    if w=='lives' and (prev=='he' or prev=='she' or prev=='it') then return 'lˈɪvz' end
    if modal[prev] then return verbs[w] end
end

local function phrasing(text,options)
    local lower=text:lower()
    return (text:gsub('()%f[%a]([%a]+)()',function(start,w,finish)
        local word=w:lower()
        if word~='read' and word~='lead' and word~='wind' then return end
        if start>1 and lower:sub(start-1,start-1):match("[%w_']") or lower:sub(finish,finish):match("[%w_']") then return end
        if type(options.corrections)=='table' and options.corrections[word] then return end
        local _,spoken=variant(word,lower:sub(math.max(1,start-100),start-1),lower:sub(finish,finish+100))
        return spoken
    end))
end

function Ito.prepare(text,options)
    text=Settings.prepare(text,options):gsub('"','')
    if options.natural~=false then
        text=phrasing(text,options)
        text=abbreviations(clock(text)):gsub('%.%.%.+', '…')
    end
    local previous
    repeat previous=text;text=text:gsub('(%d),(%d%d%d)%f[%D]','%1%2') until text==previous
    text=text:gsub('%$(%d+)%.(%d%d)%f[%D]',money)
        :gsub('%$(%d+)%.(%d)%f[%D]',function(d,c) return money(d,c..'0') end)
        :gsub('%$(%d+)',money)
    return (text:gsub('(%d+)%.(%d+)',function(a,b)
        return a..' point '..b:gsub('%d',function(d) return digits[tonumber(d)]..' ' end):gsub(' $','')
    end))
end

function Ito.request(text,options,context)
    local suffix=options.precise and '16' or ''
    if context then
        local plain=English.prepare(text)
        local word=bare(text)
        -- Manual pronunciations always win. Use the original text for numbers,
        -- contractions, compounds and any customized spelling.
        if word and Ito.needsContext(word) and options.natural~=false and Settings.prepare(text,options)==plain
                and not (type(options.corrections)=='table' and options.corrections[word:lower()]) then
            local ipa=variant(word:lower(),English.prepare(context.before or ''):lower(),
                English.prepare(context.after or ''):lower())
            if ipa then return ipa..' .','ipa'..suffix end
        end
    end
    local prepared=Ito.prepare(text,options)
    if context then
        -- A sentence-final token lets the model finish the last consonant.
        prepared=prepared:gsub('[,;:!?.%s]+$','')
        if prepared~='' then prepared=prepared..'.' end
    end
    return prepared,'text'..suffix
end
return Ito
