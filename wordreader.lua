-- One selected word, one audio clip, no sentence/page-advance callbacks.
local WordReader = {}
WordReader.__index = WordReader

function WordReader:new(o)
    assert(o and o.engine, "WordReader requires a TTS engine")
    o.generation = 0
    o.active = false
    return setmetatable(o, self)
end

function WordReader.selectedWord(text)
    if type(text) ~= "string" then return nil end
    return text:match("%S+")
end

function WordReader.dictionaryText(popup)
    local selected = popup.highlight and popup.highlight.selected_text
    return selected and selected.text or popup.word or popup.lookupword
end

function WordReader:stop()
    self.generation = self.generation + 1
    self.pending_word = nil
    if self.active then
        self.active = false
        self.engine:stop()
        local done=self._on_done;self._on_done=nil
        if done then done(nil) end
    end
end

function WordReader:isPending(text)
    return self.pending_word ~= nil and self.pending_word == self.selectedWord(text)
end

function WordReader:read(text, context)
    local word = self.selectedWord(text)
    if not word then return false end
    if self:isPending(word) then return true end
    self.last_word = word
    return self:_speak(word, nil, word, context or {})
end

function WordReader:repeatLast()
    if not self.last_word then return false end
    return self:read(self.last_word)
end

function WordReader:preview(text,on_done)
    return self:_speak(text, on_done)
end

function WordReader:_speak(text, on_done, pending_word, context)
    self:stop()
    self.generation = self.generation + 1
    self._on_done=on_done
    local generation = self.generation
    self.active = true
    self.engine:stop()
    self.pending_word = pending_word
    local function current()
        return self.active and self.generation == generation
    end
    local function finish(ok)
        if not current() then return end
        self.active = false
        self.pending_word = nil
        self.engine:stop()
        self._on_done=nil
        if on_done then on_done(ok~=false) end
    end
    local started = true
    local result = self.engine:synthesize(text, function(ok)
        if not current() then return end
        self.pending_word = nil
        if not ok then started = false; finish(false); return end
        -- Play the engine's temporary file directly. Its normal cleanup owns it.
        local failure_serial=self.engine._failure_serial
        if not self.engine:play(nil,function() finish(true) end,function() finish(false) end) then
            started=false
            if self.engine.recordAudioFailure and self.engine._failure_serial==failure_serial then
                self.engine:recordAudioFailure("playback","Could not open the selected audio output")
            end
            finish(false)
        end
    end, context)
    if result == false then started = false; finish(false) end
    return started
end

return WordReader
