local SCRIPT = "SRT to Text+.lua"
local failures = 0

local function check(label, actual, expected)
    if actual == expected then
        print("ok    " .. label)
    else
        failures = failures + 1
        print(string.format("FAIL  %s: expected [%s], got [%s]", label, tostring(expected), tostring(actual)))
    end
end

local function text_tool(name, follower)
    local tool = { Name = name, inputs = {} }
    function tool:SetInput(key, value) self.inputs[key] = value end
    function tool:GetInput(key) return self.inputs[key] end
    tool.StyledText = {
        GetConnectedOutput = function()
            return follower and { GetTool = function() return follower end } or nil
        end,
    }
    return tool
end

local function run(setup)
    local seen = { messages = {}, remembered = setup.remembered, video = { {} }, subtitle_enabled = true, page = "edit" }
    local subtitles = {}
    for _, caption in ipairs(setup.captions or {}) do
        table.insert(subtitles, {
            GetStart = function() return caption[1] end,
            GetEnd = function() return caption[2] end,
            GetName = function() return caption[3] end,
        })
    end
    local function pool_clip(name, properties)
        return {
            GetName = function() return name end,
            GetClipProperty = function(_, key) return properties[key] end,
        }
    end
    local style = pool_clip("My style", { Type = "Fusion Title", ["File Path"] = "", FPS = setup.template_rate or 25 })
    local footage = pool_clip("a.mov", { Type = "Video", ["File Path"] = "/a.mov", FPS = 25 })
    local nested = { GetClipList = function() return setup.no_template and {} or { style } end, GetSubFolderList = function() return {} end }
    local root = { GetClipList = function() return { footage } end, GetSubFolderList = function() return { nested } end }

    local timeline = {
        GetTrackCount = function(_, kind) return kind == "video" and #seen.video or 1 end,
        GetStartFrame = function() return 90000 end,
        GetTrackName = function() return "Subtitle 1" end,
        SetTrackName = function(_, _, _, name) seen.track_name = name end,
        GetItemListInTrack = function(_, kind, index) return kind == "video" and seen.video[index] or subtitles end,
        GetSetting = function() return setup.timeline_rate or "25" end,
        AddTrack = function() table.insert(seen.video, {}) return true end,
        DeleteTrack = function(_, _, index) table.remove(seen.video, index) return true end,
        SetTrackEnable = function(_, _, _, enabled) seen.subtitle_enabled = enabled end,
    }
    local media_pool = {
        GetRootFolder = function() return root end,
        AppendToTimeline = function(_, requests)
            for position, request in ipairs(requests) do
                for key, value in pairs(request) do
                    if type(value) == "number" then
                        assert(value == math.floor(value), key .. " must be a whole frame")
                    end
                end
                if position ~= setup.blocked_caption then
                    local rate = tonumber(tostring(setup.timeline_rate or "25"):match("[%d.]+"))
                    local length = math.floor(request.endFrame * rate / (setup.template_rate or 25) + 0.5)
                    local tools = setup.not_text_plus and {} or { text_tool("Shadow"), text_tool("Template", setup.follower and text_tool("Follower")) }
                    table.insert(seen.video[request.trackIndex], {
                        tools = tools,
                        GetStart = function() return request.recordFrame end,
                        GetEnd = function() return request.recordFrame + length end,
                        GetFusionCompByIndex = function() return { GetToolList = function() return tools end } end,
                    })
                end
            end
        end,
    }
    local project = { GetCurrentTimeline = function() return timeline end, GetMediaPool = function() return media_pool end }
    local comp = {
        AskUser = function(_, _, controls)
            if controls[1][1] == "Message" then
                table.insert(seen.messages, controls[1].Default)
                return {}
            end
            seen.controls = controls
            if setup.cancel then return nil end
            local answers = {}
            for _, control in ipairs(controls) do
                answers[control[1]] = (setup.answers or {})[control[1]] or control.Default
            end
            return answers
        end,
    }
    local fake_fusion = {
        CurrentComp = not setup.starts_without_comp and comp or nil,
        GetData = function() return seen.remembered end,
        SetData = function(_, _, value) seen.remembered = value end,
        RequestFile = function() return setup.srt_path end,
        OpenFile = function(_, _, mode)
            assert(mode == 1, "opens files for reading only")
            if not setup.srt then return nil end
            local rest = setup.srt
            return {
                ReadLine = function()
                    if rest == "" then return nil end
                    local line, remainder = rest:match("^([^\n]*\n?)(.*)$")
                    rest = remainder
                    return line
                end,
                Close = function() end,
            }
        end,
    }
    local free_version_globals = {
        resolve = {
            GetProjectManager = function() return { GetCurrentProject = function() return project end } end,
            GetCurrentPage = function() return seen.page end,
            OpenPage = function(_, page)
                seen.page = page
                fake_fusion.CurrentComp = comp
            end,
        },
        fusion = fake_fusion,
        print = function() end,
        string = string, table = table, math = math,
        ipairs = ipairs, pairs = pairs, tonumber = tonumber, tostring = tostring,
    }
    setmetatable(free_version_globals, { __index = function(_, name) error("not available in free Resolve: " .. name) end })
    setfenv(assert(loadfile(SCRIPT)), free_version_globals)()
    seen.captions = seen.video[2] or {}
    seen.message = seen.messages[1]
    return seen
end

local function text_of(item)
    return item.tools[2].inputs.StyledText
end

local basic = { { 90000, 90025, "Hello" }, { 90030, 90060, "world" } }

local seen = run({ captions = basic })
check("makes one clip per caption", #seen.captions, 2)
check("writes the text", text_of(seen.captions[1]), "Hello")
check("keeps the start", seen.captions[2]:GetStart(), 90030)
check("keeps the end", seen.captions[1]:GetEnd(), 90025)
check("names the new track", seen.track_name, "Text+ Subtitle 1")
check("hides the subtitles", seen.subtitle_enabled, false)
check("shows no pop-up after a clean run", #seen.messages, 0)

check("leaves gaps above the limit", run({ captions = basic, answers = { Gap = 4 } }).captions[1]:GetEnd(), 90025)
check("closes gaps up to the limit", run({ captions = basic, answers = { Gap = 5 } }).captions[1]:GetEnd(), 90030)

local function converted(text, answers)
    return text_of(run({ captions = { { 0, 10, text } }, answers = answers }).captions[1])
end
check("removes srt formatting", converted('{\\an8}<i>Hi</i> <font color="#fff">you</font>'), "Hi you")
check("keeps ordinary angle brackets", converted("I <3 you, 5 > 4"), "I <3 you, 5 > 4")
check("keeps line breaks", converted("a\r\nb"), "a\nb")
check("reads Resolve line breaks", converted("a\226\128\168b"), "a\nb")
check("joins lines", converted("a\nb", { OneLine = 1 }), "a b")
check("removes a final full stop", converted("Done.", { NoPunctuation = 1 }), "Done")
check("keeps an ellipsis", converted("Wait...", { NoPunctuation = 1 }), "Wait...")
check("uppercases accents", converted("caf\195\169 \195\183", { Case = 1 }), "CAF\195\137 \195\183")
check("lowercases accents", converted("CAF\195\137 \195\151", { Case = 2 }), "caf\195\169 \195\151")

check("writes into a Follower", run({ captions = basic, follower = true }).captions[1].tools[2].StyledText.GetConnectedOutput().GetTool().inputs.Text, "Hello")

seen = run({ captions = { { 0, 100, "a" } }, timeline_rate = "50", template_rate = 25 })
check("converts frame rates", seen.captions[1]:GetEnd(), 100)
check("reads drop frame rates", run({ captions = basic, timeline_rate = "29.97 DF", template_rate = 29.97 }).captions[1]:GetEnd(), 90025)
seen = run({ captions = { { 0, 101, "a" } }, timeline_rate = "50", template_rate = 25 })
check("reports inexact lengths", seen.message:find("another frame rate", 1, true) ~= nil, true)

seen = run({ captions = basic, blocked_caption = 1 })
check("matches text to the right clip when one is blocked", text_of(seen.captions[1]), "world")
check("reports blocked captions", seen.message:find("1 captions could not be placed", 1, true) ~= nil, true)

seen = run({ captions = basic, not_text_plus = true })
check("removes its track when the style is not Text+", #seen.video, 1)
check("leaves subtitles visible after a failure", seen.subtitle_enabled, true)

check("cancel changes nothing", #run({ captions = basic, cancel = true }).video, 1)
local srt = "\239\187\1911\r\n00:00:01,000 --> 00:00:02,000\r\nHello\r\nthere\r\n\r\n2\r\n00:00:01,500 --> 00:00:03,000\r\nworld"
seen = run({ srt = srt, srt_path = "/clips/my.talk.srt" })
check("reads an srt file", #seen.captions, 2)
check("reads two line captions", text_of(seen.captions[1]), "Hello\nthere")
check("offsets srt times by the timeline start", seen.captions[1]:GetStart(), 90025)
check("shortens overlapping captions", seen.captions[1]:GetEnd(), 90038)
check("reads the last caption without a final line break", text_of(seen.captions[2]), "world")
check("names the track after the file", seen.track_name, "Text+ my.talk")
check("shows the chosen file in the window", seen.controls[1].Options[1], "my.talk")
seen = run({ captions = basic, srt = srt, srt_path = "/a.srt", answers = { Source = 1 } })
check("can use a file when the timeline has subtitles", text_of(seen.captions[2]), "world")
check("leaves the subtitle track alone when using a file", seen.subtitle_enabled, true)
check("closing the file picker changes nothing", #run({}).video, 1)
check("explains an unreadable file", run({ srt_path = "/a.srt" }).message:find("could not open", 1, true) ~= nil, true)
check("explains an empty file", run({ srt_path = "/a.srt", srt = "hi" }).message, "There are no captions in a.")
seen = run({ srt_path = "/a.srt", srt = "00:00:01,000 --> 00:00:02,000\na\n\n00:00:01,000 --> 00:00:02,000\nb\n" })
check("joins captions that start together", text_of(seen.captions[1]), "a\nb")
seen = run({ captions = basic, answers = { Case = 1, Gap = 7 } })
check("remembers the choices", seen.remembered.Case .. seen.remembered.Gap .. seen.remembered.Style, "17My style")
check("starts from the remembered choices", run({ captions = basic, remembered = { Case = 1 } }).captions[1].tools[2].inputs.StyledText, "HELLO")

if REAL_SRT then
    local file = assert(io.open(REAL_SRT, "rb"))
    local text = file:read("*a")
    file:close()
    local _, expected = text:gsub("%-%->", "")
    check("reads every caption of " .. REAL_SRT, #run({ srt = text, srt_path = REAL_SRT, timeline_rate = "60", template_rate = 60 }).captions, expected)
end
check("explains a missing style", run({ captions = basic, no_template = true }).message:find("no Text+ title", 1, true) ~= nil, true)

seen = run({ captions = basic, starts_without_comp = true })
check("works when no Fusion clip is open", #seen.captions, 2)
check("returns to the page you were on", seen.page, "edit")

print(failures == 0 and "\nAll checks passed" or "\n" .. failures .. " checks failed")
assert(failures == 0, "tests failed")
