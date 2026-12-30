-- foyer-os Live TV: a channel browser for an M3U playlist (iptv-org and the
-- like), driven by a TV remote. Loaded by `foyer-app iptv` into a plain mpv.
--
--   Up / Down   previous / next channel of the current group; in a list,
--               move the highlight
--   OK          channel list of the current group; in a list, choose the
--               highlighted row
--   Left        group list: Favourites, the playlist's groups, All channels
--   Right       add the playing channel to Favourites, or remove it
--   Back        from a channel list that was reached through the group list,
--               back to the group list; else close the list; without a list,
--               leave Live TV
--
-- OK is Enter or the remote's OK, a mouse button (MBTN_LEFT) with the pointer
-- anywhere on the screen. The remote is an air mouse, its pointer moves with
-- the hand: in a list only Up and Down move the highlight, the pointer does
-- not (but for the first 0.1 s after a list has opened, see select_list).
-- Back is Backspace, the remote's Back key (GO_BACK) or Esc.
--
-- Script options (--script-opts=iptv-NAME=VALUE):
--   playlist   the M3U file (foyer-app keeps a cached copy of the URL in
--              /etc/foyer/iptv.url)
--   state      JSON file for the last channel, last group and favourites
--   skip       comma-separated labels: a channel whose title carries one in
--              square brackets, alone or with others after ";", is left out
--              (iptv-org marks "[Geo-blocked]", "[Not 24/7]" and
--              "[Not 24/7;Geo-blocked]")
--
-- Read from each entry: the title, group-title (several separated by ";", a
-- group named twice counting once) and the #EXTVLCOPT http-user-agent /
-- http-referrer lines, which mpv's own playlist loader ignores. A line of
-- more than 4096 bytes is not read, and an entry whose #EXTINF or URL line is
-- that long is left out.

local msg = require "mp.msg"
local utils = require "mp.utils"
local input = require "mp.input"
local options = require "mp.options"

local o = { playlist = "", state = "", skip = "Geo-blocked,Not 24/7" }
options.read_options(o, "iptv")

local FAV, ALL, OTHER = "Favourites", "All channels", "Other"

-- The playlist is remote data, and mpv's own guard against unsafe playlist
-- entries does not cover entries a script loads: take network streams only
-- (no file://, lavfi, device or other local protocols), and of those only
-- protocols that mpv itself marks as safe network protocols (safe_protos in
-- its stream_lavf.c). What arrives over one of them can in turn only point
-- to network streams. udp:// is not among them and stays out: mpv treats
-- what it receives on that port like a file the user opened, so whoever can
-- send the box a datagram could make it open local files.
local SCHEMES = { http = true, https = true, rtmp = true, rtmps = true, rtsp = true, rtsps = true,
                  rtp = true, srt = true, mms = true, mmsh = true }

local channels = {}      -- { name, url, groups = {...}, ua, referrer }
local by_url = {}        -- url -> index in channels
local groups = {}        -- group name -> list of indices in channels
local group_names = {}   -- menu order
local state = { last = nil, group = nil, favourites = {} }
local cur_group = nil    -- name of the group Up/Down move in
local cur_pos = 0        -- position of the playing channel in that group, 0 = not in it
local current = nil      -- index in channels of the playing channel

-- Without the blanks at both ends. In one pass from each end: a pattern like
-- "%s+$" starts anew at every blank of a run inside the line, and the time
-- for a long run grows with the square of its length.
local function trim(s)
    local first = s:find("%S")
    if not first then return "" end
    local last = #s
    while s:find("^%s", last) do last = last - 1 end
    return s:sub(first, last)
end

-- Titles and group names are remote data too, and they go to the OSD and the
-- lists: no control characters. That includes the C1 ones (U+0080 to U+009F,
-- two bytes in UTF-8): the OSD of mpv 0.41 reads U+0092 as the start of its
-- own escape code, with which a title could switch on ASS styling tags, and
-- U+0091 as the mark of an OSD symbol. mpv 0.40 (the Debian images) has
-- single bytes in their place: 0xFD and 0xFE for the escape code, 0xFF for
-- the symbol. So the bytes that never occur in UTF-8 go as well (0xC0, 0xC1
-- and 0xF5 to 0xFF); text that is valid UTF-8 holds none of them and stays
-- as it is. Each one is replaced by a blank, not taken out: the bytes on
-- both sides of a removed character could join to a new one. A playlist in
-- Latin-1 instead of UTF-8 shows its accented letters wrongly: 0xC0, 0xC1
-- and 0xF5 to 0xFF become blanks (ü is 0xFC), the others stay as they are,
-- which is not UTF-8 (é is 0xE9). iptv-org's lists are UTF-8.
local function clean(s)
    return (s:gsub("\194[\128-\159]", " "):gsub("[%c\192\193\245-\255]", " "))
end

-- A playlist line of more than this many bytes is not read.
local MAX_LINE = 4096

-- The script option skip as a set of labels.
local skip_labels = {}
for part in o.skip:gmatch("[^,]+") do
    local label = trim(part)
    if label ~= "" then skip_labels[label] = true end
end

-- Does the title carry one of the skip labels? Square brackets can hold
-- several labels, separated by ";" ("[Not 24/7;Geo-blocked]"): each one is
-- looked up. Other text in brackets ("[HD]") leaves no channel out.
local function skipped(title)
    for inside in title:gmatch("%[([^%[%]]*)%]") do
        for part in inside:gmatch("[^;]+") do
            if skip_labels[trim(part)] then return true end
        end
    end
    return false
end

-- The title and the attributes of an #EXTINF line. The attributes follow
-- the duration, each after a blank: key="value", or key=value without quotes
-- (a value without blanks, commas and quotes of either kind then). They are
-- stepped over one by one: a quoted value can hold commas and a title can
-- hold quotes, so neither the first comma nor the last quote of the line
-- marks the place. The title is what follows the comma after them; without
-- attributes, what follows the first comma. Of a key that comes twice the
-- first value counts. The stepping ends at the first attribute of another
-- shape (a key without a value, a value in single quotes or an unquoted one
-- with a quote in it, no blank before it): that attribute and the ones after
-- it are not in the table.
local function extinf(line)
    local attrs = {}
    local _, pos = line:find("^#EXTINF:[^%s,]*")
    while true do
        local _, last, k, v = line:find('^%s+([^%s=",]+)="([^"]*)"', pos + 1)
        if not last then
            _, last, k, v = line:find("^%s+([^%s=\",]+)=([^%s,\"']*)", pos + 1)
            -- cut short by a quote: an attribute of another shape, not read
            if last and line:find("^[\"']", last + 1) then last = nil end
        end
        if not last then break end
        if attrs[k] == nil then attrs[k] = v end
        pos = last
    end
    local comma = line:find(",", pos + 1, true)
    return comma and line:sub(comma + 1) or "", attrs
end

local function parse(path)
    local f = io.open(path, "r")
    if not f then return false end
    local title, grp, ua, ref
    while true do
        -- Line by line with f:read, which returns a read error (the path is
        -- a directory, the disk fails). f:lines() raises it, and an error
        -- ends the script and with it every key binding. The error is
        -- logged, and the channels read up to there stay.
        local raw, err = f:read("*l")
        if not raw then
            if err then msg.error("cannot read '" .. path .. "': " .. err) end
            break
        end
        local line = trim(raw)
        if #raw > MAX_LINE then
            -- Too long to be read. As the #EXTINF line or the URL line it
            -- takes its entry with it: the entry's other lines must not
            -- make a channel with the title of another entry. Any other
            -- line (#EXTVLCOPT, a comment) is left out by itself.
            if line:sub(1, 8) == "#EXTINF:" or (line ~= "" and line:sub(1, 1) ~= "#") then
                title, grp, ua, ref = nil, nil, nil, nil
            end
        elseif line:sub(1, 8) == "#EXTINF:" then
            local t, attrs = extinf(line)
            title = trim(clean(t))
            -- the group from the attributes; when they hold none (also on a
            -- line whose stepping ended early), from group-title="..."
            -- anywhere on the line, as before r25
            grp = clean(attrs["group-title"] or line:match('group%-title="([^"]*)"') or "")
            ua, ref = nil, nil
        elseif line:sub(1, 11) == "#EXTVLCOPT:" then
            -- these two go into the HTTP request: no control characters either
            local k, v = line:match("^#EXTVLCOPT:([%w%-]+)=(.*)$")
            if k == "http-user-agent" then ua = trim(clean(v))
            elseif k == "http-referrer" then ref = trim(clean(v)) end
        elseif line ~= "" and line:sub(1, 1) ~= "#" then
            local scheme = line:match("^(%a[%w+.-]*)://")
            -- the scheme in lower case: ffmpeg knows no protocol "HTTP"
            local url = scheme and scheme:lower() .. line:sub(#scheme + 1)
            if scheme and SCHEMES[scheme:lower()] and title and title ~= ""
               and not skipped(title) and not by_url[url] then
                local c = { name = title, url = url, ua = ua, referrer = ref, groups = {} }
                local seen = {}
                for part in (grp or ""):gmatch("[^;]+") do
                    local g = trim(part)
                    -- these two names belong to the built-in lists
                    if g == FAV or g == ALL then g = g .. " (playlist)" end
                    -- a group named twice lists the channel once
                    if g ~= "" and g ~= "Undefined" and not seen[g] then
                        seen[g] = true
                        table.insert(c.groups, g)
                    end
                end
                if #c.groups == 0 then c.groups = { OTHER } end
                table.insert(channels, c)
                by_url[url] = #channels
            end
            title, grp, ua, ref = nil, nil, nil, nil
        end
    end
    f:close()
    return #channels > 0
end

local function favourites_group()
    local list = {}
    for i, c in ipairs(channels) do
        if state.favourites[c.url] then table.insert(list, i) end
    end
    groups[FAV] = list
end

local function build_groups()
    local names = {}
    groups = {}
    for i, c in ipairs(channels) do
        for _, g in ipairs(c.groups) do
            if not groups[g] then groups[g] = {}; table.insert(names, g) end
            table.insert(groups[g], i)
        end
    end
    table.sort(names)
    groups[ALL] = {}
    for i = 1, #channels do groups[ALL][i] = i end
    favourites_group()
    group_names = { FAV }
    for _, g in ipairs(names) do table.insert(group_names, g) end
    table.insert(group_names, ALL)
end

local function position_in(group, idx)
    for p, i in ipairs(groups[group] or {}) do
        if i == idx then return p end
    end
    return 0
end

local function load_state()
    if o.state == "" then return end
    local f = io.open(o.state, "r")
    if not f then return end
    local t = utils.parse_json(f:read("*a") or "")
    f:close()
    if type(t) ~= "table" then return end
    if type(t.last) == "string" then state.last = t.last end
    if type(t.group) == "string" then state.group = t.group end
    if type(t.favourites) == "table" then
        for url, on in pairs(t.favourites) do
            if type(url) == "string" and on then state.favourites[url] = true end
        end
    end
end

local function save_state()
    if o.state == "" then return end
    local out = { last = state.last, group = state.group }
    -- an empty Lua table would be written as a JSON array
    if next(state.favourites) then out.favourites = state.favourites end
    local json = utils.format_json(out)
    if not json then return end
    local tmp = o.state .. ".tmp"
    local f = io.open(tmp, "w")
    if not f then msg.warn("cannot write " .. o.state); return end
    -- A full disk shows in the write or, the output being buffered, only in
    -- the close: a file that is not complete must not replace the old one.
    local written = f:write(json)
    local closed = f:close()
    if not (written and closed) then
        os.remove(tmp)
        msg.warn("cannot write " .. o.state)
        return
    end
    -- the rename can fail too (the state path is taken by a directory)
    local renamed, err = os.rename(tmp, o.state)
    if not renamed then
        os.remove(tmp)
        msg.warn("cannot write " .. o.state .. ": " .. tostring(err))
    end
end

local function show(text, seconds) mp.osd_message(text, seconds or 4) end

-- plain ASCII: the OSD font on the box has no star glyph
local function star(c) return state.favourites[c.url] and "* " or "" end

local function tune(idx)
    local c = channels[idx]
    if not c then return end
    current = idx
    local cmd = { "loadfile", c.url, "replace" }
    local per_file = {}
    if c.ua then per_file["user-agent"] = c.ua end
    if c.referrer then per_file["referrer"] = c.referrer end
    if next(per_file) then cmd[4] = -1; cmd[5] = per_file end
    mp.command_native(cmd)
    mp.set_property("force-media-title", c.name)
    state.last, state.group = c.url, cur_group
    save_state()
    local list = groups[cur_group] or {}
    show(string.format("%s%s\n%s  %d/%d", star(c), c.name, cur_group or "", cur_pos, #list))
    msg.info(string.format("channel: %s [%s %d/%d]", c.name, cur_group or "", cur_pos, #list))
end

local function step(d)
    local list = groups[cur_group] or {}
    if #list == 0 then show((cur_group or "Live TV") .. ": no channels"); return end
    if cur_pos == 0 then cur_pos = d > 0 and 1 or #list
    else cur_pos = (cur_pos - 1 + d) % #list + 1 end
    tune(list[cur_pos])
end

-- The lists are mpv's console (mp.input). While one is open the console's key
-- section lies above this script's and takes the keys. Up, Down, Enter and
-- Esc do the right thing there; the remote's Back, OK and pointer do not:
-- Backspace only edits the console's search line, GO_BACK is not bound there,
-- OK is a click at the pointer, which chooses the row under it or, anywhere
-- else, closes the list without choosing, and a pointer that moves over a
-- row takes the highlight to that row (MOUSE_MOVE; with an air mouse the
-- pointer moves whenever the hand does). So while a list is open a section
-- of our own lies above the console's: Back closes the list, OK is Enter,
-- which chooses the highlighted row, and pointer movement is taken and does
-- nothing, so that the highlight stays where Up and Down have put it.
local LIST_KEYS = "iptv-list"
local lists = 0     -- number of lists opened so far

local function list_open()
    return mp.get_property_native("user-data/mpv/console/open") == true
end

-- Back: close the open list (channel_menu's closed handler then opens the
-- group list again if that is where it came from); without a list, leave
-- Live TV.
local function back()
    if list_open() then input.terminate() else mp.command("quit") end
end

mp.register_script_message("list-back", back)
mp.commandv("define-section", LIST_KEYS,
    "BS script-message-to " .. mp.get_script_name() .. " list-back\n" ..
    "GO_BACK script-message-to " .. mp.get_script_name() .. " list-back\n" ..
    "MOUSE_MOVE ignore\n" ..
    "MBTN_LEFT keypress ENTER\n", "force")

-- input.select with LIST_KEYS in force while the list is open.
local function select_list(t)
    lists = lists + 1
    local id = lists
    local closed = t.closed
    t.opened = function()
        -- The section enabled last lies on top, and the console enables its
        -- own once more when it goes idle after sending this event: ours has
        -- to follow that, and only if this list is still the open one. A key
        -- pressed before then gets the console's meaning, and so does the
        -- pointer: for these 0.1 s a pointer that moves over a row still
        -- takes the highlight there.
        mp.add_timeout(0.1, function()
            if id == lists and list_open() then mp.commandv("enable-section", LIST_KEYS) end
        end)
    end
    t.closed = function()
        mp.commandv("disable-section", LIST_KEYS)
        if closed then closed() end
    end
    input.select(t)
end

local group_menu

-- from_groups: opened by choosing a group. Leaving the list without choosing
-- a channel then leads back to the group list, whichever key closed it (the
-- remote's Back arrives as Esc from Foyer, which mpv's console handles).
local function channel_menu(from_groups)
    local list = groups[cur_group] or {}
    if #list == 0 then
        -- back to the groups at once: with no list open, Back would leave Live TV
        if from_groups then group_menu() end
        show(cur_group == FAV and "No favourites yet: press Right on a channel to add it"
                               or (cur_group or "Live TV") .. ": no channels", 5)
        return
    end
    local items = {}
    for n, idx in ipairs(list) do items[n] = star(channels[idx]) .. channels[idx].name end
    local chosen = false
    select_list({
        prompt = cur_group .. ":",
        items = items,
        default_item = cur_pos > 0 and cur_pos or 1,
        submit = function(n)
            chosen = true
            cur_pos = n
            tune(list[n])
        end,
        -- not from inside this callback: see group_menu
        closed = function()
            if from_groups and not chosen then mp.add_timeout(0, group_menu) end
        end,
    })
end

function group_menu()
    local items, default = {}, 1
    for n, g in ipairs(group_names) do
        items[n] = string.format("%s  (%d)", g, #groups[g])
        if g == cur_group then default = n end
    end
    local chosen = false
    select_list({
        prompt = "Live TV:",
        items = items,
        default_item = default,
        submit = function(n)
            cur_group = group_names[n]
            cur_pos = current and position_in(cur_group, current) or 0
            chosen = true
        end,
        -- The group's channel list follows when this list has closed. Not
        -- from inside this callback: right after it mp.input drops the
        -- handler for list events, and would drop the new list's.
        closed = function()
            if chosen then mp.add_timeout(0, function() channel_menu(true) end) end
        end,
    })
end

local function toggle_favourite()
    local c = current and channels[current]
    if not c then return end
    if state.favourites[c.url] then
        state.favourites[c.url] = nil
        show("Removed from Favourites\n" .. c.name)
    else
        state.favourites[c.url] = true
        show("Added to Favourites\n" .. c.name)
    end
    favourites_group()
    if cur_group == FAV then cur_pos = position_in(FAV, current) end
    save_state()
end

-- A live stream that ends by itself leaves the same black screen as one that
-- fails. Not a signal lost: a channel change (stop), leaving (quit), and a
-- URL that only points to the stream (redirect).
mp.register_event("end-file", function(e)
    if (e.reason == "error" or e.reason == "eof") and current and channels[current] then
        show("No signal\n" .. channels[current].name, 6)
        msg.warn("no signal: " .. channels[current].name)
    end
end)

mp.add_forced_key_binding("UP", "iptv-prev", function() step(-1) end)
mp.add_forced_key_binding("DOWN", "iptv-next", function() step(1) end)
local function open_channels() channel_menu(false) end
mp.add_forced_key_binding("ENTER", "iptv-channels", open_channels)
mp.add_forced_key_binding("KP_ENTER", "iptv-channels-kp", open_channels)
mp.add_forced_key_binding("MBTN_LEFT", "iptv-channels-ok", open_channels)
mp.add_forced_key_binding("LEFT", "iptv-groups", group_menu)
mp.add_forced_key_binding("RIGHT", "iptv-favourite", toggle_favourite)
mp.add_forced_key_binding("ESC", "iptv-quit", function() mp.command("quit") end)
mp.add_forced_key_binding("BS", "iptv-back-bs", back)
mp.add_forced_key_binding("GO_BACK", "iptv-back", back)

load_state()
if not parse(o.playlist) then
    msg.error("no channels in '" .. o.playlist .. "'")
    mp.add_timeout(0.5, function() show("Live TV: no channels in the playlist", 15) end)
else
    build_groups()
    msg.info(string.format("%d channels in %d groups from %s", #channels, #group_names - 2, o.playlist))
    local idx = state.last and by_url[state.last]
    if idx then
        -- resume the last channel, in the group it was watched in
        cur_group = (state.group and groups[state.group]) and state.group or channels[idx].groups[1]
        cur_pos = position_in(cur_group, idx)
        if cur_pos == 0 then
            cur_group = channels[idx].groups[1]
            cur_pos = position_in(cur_group, idx)
        end
        mp.add_timeout(0.1, function() tune(idx) end)
    else
        -- first start: show the groups
        cur_group = #groups[FAV] > 0 and FAV or (groups["News"] and "News" or group_names[2])
        mp.add_timeout(0.5, group_menu)
    end
end
