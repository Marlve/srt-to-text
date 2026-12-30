local WINDOW_TITLE = "SRT to Text+"
local TEXT_CASES = { "Keep as is", "UPPERCASE", "lowercase" }

local HOW_TO_ADD_SUBTITLES = [[This timeline has no subtitles yet.

1. Drag your .srt file into the Media Pool
2. Drag it from there onto the timeline
3. Run this script again]]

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
            local name = timeline:GetTrackName("subtitle", index)
            table.insert(tracks, {
                index = index,
                items = items,
                name = name,
                label = string.format("%d: %s (%d captions)", index, name, #items),
            })
        end
    end
    return tracks
end

local function ask_options(comp, tracks, templates)
    local track_labels, template_labels = {}, {}
    for _, track in ipairs(tracks) do
        table.insert(track_labels, track.label)
    end
    for _, template in ipairs(templates) do
        table.insert(template_labels, template:GetName())
    end
    local answers = comp:AskUser(WINDOW_TITLE, {
        { "Track", "Dropdown", Name = "Subtitles", Options = track_labels, Default = 0 },
        { "Template", "Dropdown", Name = "Text+ style", Options = template_labels, Default = 0 },
        { "Case", "Dropdown", Name = "Letters", Options = TEXT_CASES, Default = 0 },
        { "Gap", "Slider", Name = "Close gaps up to (frames)", Default = 0, Min = 0, Max = 60, Integer = true },
        { "OneLine", "Checkbox", Name = "Put each caption on one line", Default = 0 },
        { "NoPunctuation", "Checkbox", Name = "Remove commas and full stops at the end", Default = 0 },
        { "HideSubtitles", "Checkbox", Name = "Hide the subtitle track when done", Default = 1 },
    })
    if not answers then
        return nil
    end
    return {
        track = tracks[answers.Track + 1],
        template = templates[answers.Template + 1],
        text_case = TEXT_CASES[answers.Case + 1],
        largest_gap = round(answers.Gap),
        one_line = answers.OneLine == 1,
        no_punctuation = answers.NoPunctuation == 1,
        hide_subtitles = answers.HideSubtitles == 1,
    }
end

local function change_case(text, text_case)
    if text_case == "UPPERCASE" then
        return (text:upper():gsub("\195([\160-\182\184-\190])", function(accented)
            return "\195" .. string.char(accented:byte() - 32)
        end))
    elseif text_case == "lowercase" then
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

local function plan_captions(options)
    local captions = {}
    for _, item in ipairs(options.track.items) do
        table.insert(captions, {
            text = clean_text(item:GetName(), options),
            first = round(item:GetStart()),
            last = round(item:GetEnd()),
        })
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
    local tracks = subtitle_tracks(timeline)
    if #tracks == 0 then
        return show_message(comp, HOW_TO_ADD_SUBTITLES)
    end
    local media_pool = project:GetMediaPool()
    local templates = find_templates(media_pool:GetRootFolder(), {}, {})
    if #templates == 0 then
        return show_message(comp, HOW_TO_ADD_TEMPLATE)
    end
    local options = ask_options(comp, tracks, templates)
    if not options then
        return
    end

    local timeline_rate = frame_rate(timeline:GetSetting("timelineFrameRate"))
    local template_rate = frame_rate(options.template:GetClipProperty("FPS")) or timeline_rate
    local captions = plan_captions(options)

    if not timeline:AddTrack("video") then
        return show_message(comp, "Resolve could not add a video track. Nothing was changed.")
    end
    local track_index = timeline:GetTrackCount("video")
    timeline:SetTrackName("video", track_index, "Text+ " .. options.track.name)
    media_pool:AppendToTimeline(clip_requests(captions, options.template, track_index, timeline_rate, template_rate))

    local result = fill_track(timeline, track_index, captions)
    if result.written == 0 then
        timeline:DeleteTrack("video", track_index)
        return show_message(comp, string.format(
            "No captions were made, so the new track was removed.\n\n"
                .. "Check that \"%s\" is a Text+ title. %d clips could not be placed, %d had no Text+ inside.",
            options.template:GetName(), result.missing, result.without_text))
    end
    if options.hide_subtitles then
        timeline:SetTrackEnable("subtitle", options.track.index, false)
    end
    show_message(comp, describe(result, track_index, template_rate ~= timeline_rate))
end

main()
