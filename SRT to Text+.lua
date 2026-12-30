local WINDOW_TITLE = "SRT to Text+"
local TEXT_CASES = { "As typed", "UPPER", "lower" }
local CHOOSE_FILE = "SRT file..."
local REMEMBERED_CHOICES = "SRTtoTextPlus"
local FILE_MODE_READ = 1

local HOW_TO_ADD_TEMPLATE = [[There is no Text+ title in the Media Pool to copy.

1. Drag Text+ from Effects > Titles onto the timeline
2. Style it how you want your captions to look
3. Drag it from the timeline into the Media Pool
4. Run this script again]]

local function round(number)
    return math.floor(number + 0.5)
end

local function frame_rate(value)
    return tonumber(tostring(value):match("[%d.]+"))
end

local function dialog_comp()
    if fusion.CurrentComp then
        return fusion.CurrentComp
    end
    local page = resolve:GetCurrentPage()
    resolve:OpenPage("fusion")
    local comp = fusion.CurrentComp
    resolve:OpenPage(page)
    return comp
end

local function show_message(comp, message)
    print(message)
    comp:AskUser(WINDOW_TITLE, {
        { "Message", "Text", Name = "", Default = message, ReadOnly = true, Lines = 9, Wrap = true },
    })
end

local function find_templates(folder, titles, others)
    for _, clip in ipairs(folder:GetClipList()) do
        local kind = clip:GetClipProperty("Type") or ""
        local path = clip:GetClipProperty("File Path") or ""
        if kind:find("Title") or kind:find("Fusion") or kind:find("Generator") then
            table.insert(titles, clip)
        elseif path == "" then
            table.insert(others, clip)
        end
    end
    for _, subfolder in ipairs(folder:GetSubFolderList()) do
        find_templates(subfolder, titles, others)
    end
    return #titles > 0 and titles or others
end

local function subtitle_tracks(timeline)
    local tracks = {}
    for index = 1, timeline:GetTrackCount("subtitle") do
        local items = timeline:GetItemListInTrack("subtitle", index)
        if #items > 0 then
            table.insert(tracks, { index = index, items = items, name = timeline:GetTrackName("subtitle", index) })
        end
    end
    return tracks
end

local function captions_from_track(track)
    local captions = {}
    for _, item in ipairs(track.items) do
        table.insert(captions, { text = item:GetName(), first = round(item:GetStart()), last = round(item:GetEnd()) })
    end
    return captions
end

local function read_lines(path)
    local file = fusion:OpenFile(path, FILE_MODE_READ)
    if not file then
        return nil
    end
    local lines = {}
    local line = file:ReadLine()
    while line do
        table.insert(lines, (line:gsub("[\r\n]+$", "")))
        line = file:ReadLine()
    end
    file:Close()
    return lines
end

local function seconds(hours, minutes, whole, fraction)
    return hours * 3600 + minutes * 60 + whole + tonumber("0." .. fraction)
end

local function captions_from_lines(lines, first_frame, rate)
    local clock = "(%d+):(%d+):(%d+)[,.](%d+)"
    local captions, current = {}, nil
    for _, line in ipairs(lines) do
        local h1, m1, s1, f1, h2, m2, s2, f2 = line:match(clock .. "%s*%-%->%s*" .. clock)
        if h1 then
            current = {
                text = "",
                first = first_frame + round(seconds(h1, m1, s1, f1) * rate),
                last = first_frame + round(seconds(h2, m2, s2, f2) * rate),
            }
            table.insert(captions, current)
        elseif line:match("^%s*$") then
            current = nil
        elseif current then
            current.text = current.text == "" and line or current.text .. "\n" .. line
        end
    end
    return captions
end

local function choose_file()
    local path = fusion:RequestFile("", "", {
        FReqS_Title = "Choose an SRT file",
        FReqS_Filter = "Subtitles (*.srt)|*.srt",
    })
    return path ~= "" and path or nil
end

local function file_name(path)
    return path:match("([^/\\]+)%.[^.]*$") or path
end

local function position_of(wanted, list)
    for position, value in ipairs(list) do
        if value == wanted then
            return position - 1
        end
    end
    return 0
end

local function ask_options(comp, sources, templates)
    local template_names = {}
    for _, template in ipairs(templates) do
        table.insert(template_names, template:GetName())
    end
    local remembered = fusion:GetData(REMEMBERED_CHOICES) or {}
    local answers = comp:AskUser(WINDOW_TITLE, {
        { "Source", "Dropdown", Name = "Captions", Options = sources, Default = 0 },
        { "Style", "Dropdown", Name = "Style", Options = template_names, Default = position_of(remembered.Style, template_names) },
        { "Case", "Multibutton", Name = "Letters", Options = TEXT_CASES, Default = remembered.Case or 0 },
        { "Gap", "Slider", Name = "Close gaps (frames)", Default = remembered.Gap or 0, Min = 0, Max = 60, Integer = true },
        { "OneLine", "Checkbox", Name = "One line", Default = remembered.OneLine or 0, NumAcross = 2 },
        { "NoPunctuation", "Checkbox", Name = "Trim end , .", Default = remembered.NoPunctuation or 0, NumAcross = 2 },
    })
    if not answers then
        return nil
    end
    fusion:SetData(REMEMBERED_CHOICES, {
        Style = template_names[answers.Style + 1],
        Case = answers.Case,
        Gap = answers.Gap,
        OneLine = answers.OneLine,
        NoPunctuation = answers.NoPunctuation,
    })
    return {
        source = answers.Source + 1,
        template = templates[answers.Style + 1],
        text_case = TEXT_CASES[answers.Case + 1],
        largest_gap = round(answers.Gap),
        one_line = answers.OneLine == 1,
        no_punctuation = answers.NoPunctuation == 1,
    }
end

local function change_case(text, text_case)
    if text_case == "UPPER" then
        return (text:upper():gsub("\195([\160-\182\184-\190])", function(accented)
            return "\195" .. string.char(accented:byte() - 32)
        end))
    elseif text_case == "lower" then
        return (text:lower():gsub("\195([\128-\150\152-\158])", function(accented)
            return "\195" .. string.char(accented:byte() + 32)
        end))
    end
    return text
end

local function clean_text(text, options)
    text = text:gsub("\r\n?", "\n"):gsub("\226\128\168", "\n")
    text = text:gsub("<[bB][rR]%s*/?>", "\n"):gsub("</?[biuBIU]>", ""):gsub("</?[fF][oO][nN][tT][^>]*>", "")
    text = text:gsub("{\\[^}]*}", "")
    if options.one_line then
        text = text:gsub("%s*\n%s*", " ")
    end
    text = text:match("^%s*(.-)%s*$")
    if options.no_punctuation and not text:find("%.%.$") then
        text = text:gsub("[.,]$", "")
    end
    return change_case(text, options.text_case)
end

local function plan_captions(raw_captions, options)
    table.sort(raw_captions, function(a, b)
        return a.first < b.first
    end)
    local captions = {}
    for _, raw in ipairs(raw_captions) do
        local text = clean_text(raw.text, options)
        local previous = captions[#captions]
        if text ~= "" and previous and previous.first == raw.first then
            previous.text = previous.text .. "\n" .. text
            previous.last = math.max(previous.last, raw.last)
        elseif text ~= "" then
            table.insert(captions, { text = text, first = raw.first, last = math.max(raw.last, raw.first + 1) })
        end
    end
    for index = 1, #captions - 1 do
        local caption, following = captions[index], captions[index + 1]
        if following.first - caption.last <= options.largest_gap then
            caption.last = following.first
        end
    end
    return captions
end

local function clip_requests(captions, template, track_index, timeline_rate, template_rate)
    local requests = {}
    for _, caption in ipairs(captions) do
        local length = (caption.last - caption.first) * template_rate / timeline_rate
        table.insert(requests, {
            mediaPoolItem = template,
            mediaType = 1,
            startFrame = 0,
            endFrame = math.max(1, math.floor(length + 0.001)),
            recordFrame = caption.first,
            trackIndex = track_index,
        })
    end
    return requests
end

local function write_text(item, text)
    local comp = item:GetFusionCompByIndex(1)
    if not comp then
        return false
    end
    local text_tools = comp:GetToolList(false, "TextPlus")
    local tool = text_tools[1]
    for _, candidate in pairs(text_tools) do
        if candidate.Name == "Template" then
            tool = candidate
        end
    end
    if not tool then
        return false
    end
    local modifier_output = tool.StyledText:GetConnectedOutput()
    if modifier_output then
        local modifier = modifier_output:GetTool()
        modifier:SetInput("Text", text)
        return modifier:GetInput("Text") == text
    end
    tool:SetInput("StyledText", text)
    return tool:GetInput("StyledText") == text
end

local function fill_track(timeline, track_index, captions)
    local placed = {}
    for _, item in ipairs(timeline:GetItemListInTrack("video", track_index)) do
        placed[round(item:GetStart())] = item
    end
    local result = { written = 0, missing = 0, without_text = 0, wrong_length = 0 }
    for _, caption in ipairs(captions) do
        local item = placed[caption.first]
        if not item then
            result.missing = result.missing + 1
        elseif not write_text(item, caption.text) then
            result.without_text = result.without_text + 1
        else
            result.written = result.written + 1
            if round(item:GetEnd()) ~= caption.last then
                result.wrong_length = result.wrong_length + 1
            end
        end
    end
    return result
end

local function describe(result, track_index, rates_differ)
    local lines = { string.format("%d Text+ captions are on video track %d.", result.written, track_index) }
    if result.missing > 0 then
        table.insert(lines, string.format("%d captions could not be placed by Resolve.", result.missing))
    end
    if result.without_text > 0 then
        table.insert(lines, string.format("%d clips did not accept their text.", result.without_text))
    end
    if result.wrong_length > 0 then
        table.insert(lines, string.format("%d clips are not exactly as long as their subtitle.", result.wrong_length))
        if rates_differ then
            table.insert(lines, "The Text+ style has another frame rate than this timeline. "
                .. "Make the style again from this timeline for exact lengths.")
        end
    end
    return table.concat(lines, "\n\n")
end

local function main()
    local project = resolve:GetProjectManager():GetCurrentProject()
    local timeline = project:GetCurrentTimeline()
    if not timeline then
        print("Open a timeline, then run this script again.")
        return
    end
    local comp = dialog_comp()
    if not comp then
        print("Move the playhead over a video clip, then run this script again.")
        return
    end
    local media_pool = project:GetMediaPool()
    local templates = find_templates(media_pool:GetRootFolder(), {}, {})
    if #templates == 0 then
        return show_message(comp, HOW_TO_ADD_TEMPLATE)
    end

    local tracks = subtitle_tracks(timeline)
    local sources = {}
    for _, track in ipairs(tracks) do
        table.insert(sources, track.name)
    end
    local path
    if #tracks == 0 then
        path = choose_file()
        if not path then
            return
        end
        table.insert(sources, file_name(path))
    else
        table.insert(sources, CHOOSE_FILE)
    end

    local options = ask_options(comp, sources, templates)
    if not options then
        return
    end
    local track = tracks[options.source]
    if not track and not path then
        path = choose_file()
        if not path then
            return
        end
    end

    local timeline_rate = frame_rate(timeline:GetSetting("timelineFrameRate"))
    local template_rate = frame_rate(options.template:GetClipProperty("FPS")) or timeline_rate
    local raw_captions
    if track then
        raw_captions = captions_from_track(track)
    else
        local lines = read_lines(path)
        if not lines then
            return show_message(comp, "Resolve could not open this file:\n\n" .. path)
        end
        raw_captions = captions_from_lines(lines, timeline:GetStartFrame(), timeline_rate)
    end
    local captions = plan_captions(raw_captions, options)
    if #captions == 0 then
        return show_message(comp, "There are no captions in " .. (track and track.name or file_name(path)) .. ".")
    end

    if not timeline:AddTrack("video") then
        return show_message(comp, "Resolve could not add a video track. Nothing was changed.")
    end
    local track_index = timeline:GetTrackCount("video")
    timeline:SetTrackName("video", track_index, "Text+ " .. (track and track.name or file_name(path)))
    media_pool:AppendToTimeline(clip_requests(captions, options.template, track_index, timeline_rate, template_rate))

    local result = fill_track(timeline, track_index, captions)
    if result.written == 0 then
        timeline:DeleteTrack("video", track_index)
        return show_message(comp, string.format(
            "No captions were made, so the new track was removed.\n\n"
                .. "Check that \"%s\" is a Text+ title. %d clips could not be placed, %d had no Text+ inside.",
            options.template:GetName(), result.missing, result.without_text))
    end
    if track then
        timeline:SetTrackEnable("subtitle", track.index, false)
    end
    local summary = describe(result, track_index, template_rate ~= timeline_rate)
    if result.written == #captions and result.wrong_length == 0 then
        print(summary)
    else
        show_message(comp, summary)
    end
end

main()
