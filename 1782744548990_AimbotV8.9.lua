-- =====================================================================
-- MonetLoader: KaZzA Elite Auto Accept (V10.9.2 - Ultimate ID Fix)
-- Themed: Dark Purple & Black | Resizable | Image Background
-- Creator: _rayynn | WhatsApp: +216 26 409 316
-- =====================================================================

local sampev = require('samp.events')
local inicfg = require('inicfg')
local os = require('os')
local bit = require('bit')
local imgui = require('mimgui')
local ffi = require('ffi')

-- =================[ CONFIGURATION & SAVING ]=================
local ini_file = "KaZzA_Ultimate_Config.ini"
local default_ini = {
    Stats = { Date = os.date("%Y-%m-%d"), AdminAccepted = 0, HelperAccepted = 0 },
    Settings = { DelayMin = 100, DelayMax = 5000, AdminCommand = "/ar", HelperCommand = "/accepthelp", EnableSounds = true },
    HUD = { Show = true, PosX = 30, PosY = 250, FontSize = 10 },
    Keywords = {
        AdminSuccess = "you can use /rr,report accepted",
        HelperSuccess = "has accepted help,successfully accepted,you accepted,helping,now assisting",
        Fail = "already,taken,invalid,offline",
        AdminResume = "closed the report,report closed,closed by"
    },
    Toggles = { ShowAdmin = true, ShowHelper = true, PosX = 300, PosY = 300, SizeX = 80, SizeY = 40, AdminText = "Admin", HelperText = "Helper" },
    AutoReply = { AdminEnable = false, AdminMsg = "How can I help you?", AdminDelay = 2000, HelperEnable = false, HelperMsg = "How can I help you?", HelperDelay = 2000 },
    MacrosCount = { Count = 0 },
    ActionsCount = { Count = 0 }
}

local mainIni = inicfg.load(default_ini, ini_file)
if mainIni.Stats.Date ~= os.date("%Y-%m-%d") then
    mainIni.Stats.Date = os.date("%Y-%m-%d"); mainIni.Stats.AdminAccepted = 0; mainIni.Stats.HelperAccepted = 0
    inicfg.save(mainIni, ini_file)
end

-- =================[ DYNAMIC UI STRUCTS ]=================
local function createDynamicEntry(label, msg, show, x, y, w, h)
    return {
        ui_label = imgui.new.char[64](label),
        ui_msg = imgui.new.char[128](msg),
        ui_show = imgui.new.bool(show),
        ui_x = imgui.new.int(x), ui_y = imgui.new.int(y),
        ui_w = imgui.new.int(w), ui_h = imgui.new.int(h)
    }
end

local ui_macros = {}
for i = 1, (tonumber(mainIni.MacrosCount.Count) or 0) do
    local sec = mainIni["Macro_"..i]
    if sec then table.insert(ui_macros, createDynamicEntry(sec.Label, sec.Msg, sec.Show == "true" or sec.Show == true, tonumber(sec.X) or 100, tonumber(sec.Y) or 100, tonumber(sec.W) or 80, tonumber(sec.H) or 40)) end
end

local ui_actions = {}
for i = 1, (tonumber(mainIni.ActionsCount.Count) or 0) do
    local sec = mainIni["Action_"..i]
    if sec then table.insert(ui_actions, createDynamicEntry(sec.Label, sec.Msg, sec.Show == "true" or sec.Show == true, tonumber(sec.X) or 100, tonumber(sec.Y) or 100, tonumber(sec.W) or 80, tonumber(sec.H) or 40)) end
end

-- =================[ HELPER FUNCTIONS & TABLES ]=================
local function splitByComma(str)
    local t = {}
    if str == nil or str == "" then return t end
    for s in string.gmatch(str, "([^,]+)") do table.insert(t, s:match("^%s*(.-)%s*$"):lower()) end
    return t
end

local kw_admin_list = splitByComma(mainIni.Keywords.AdminSuccess)
local kw_helper_list = splitByComma(mainIni.Keywords.HelperSuccess)
local kw_fail_list = splitByComma(mainIni.Keywords.Fail)
local kw_resume_list = splitByComma(mainIni.Keywords.AdminResume)

-- =================[ VARIABLES & STATES ]=================
local scan_mode, last_mode = "off", "off"
local stats_admin, stats_helper = tonumber(mainIni.Stats.AdminAccepted) or 0, tonumber(mainIni.Stats.HelperAccepted) or 0
local delay_min, delay_max = tonumber(mainIni.Settings.DelayMin) or 100, tonumber(mainIni.Settings.DelayMax) or 5000
local render_font, manual_stop, welcome_shown = nil, true, false
local last_response_time, pending_ids, last_cmd_tick = 0, {}, 0 
local is_processing, last_process_tick, last_refresh_tick = false, 0, 0 
local need_save, last_save_tick, bg_texture = false, 0, nil
local current_hud_font_size = tonumber(mainIni.HUD.FontSize) or 10

local trigger_admin_toggle = false
local trigger_helper_toggle = false
local show_floating_buttons = true 

local active_player_id = "id"
local last_sent_pid = "id"

local custom_audio = {}
local function initCustomAudio()
    local dir = getWorkingDirectory() .. "/resource/sounds/"
    local files = { welcome = "welcome.mp3", active = "active.mp3", off = "off.mp3", refused = "refused.mp3", success = "success.mp3" }
    for k, v in pairs(files) do
        if doesFileExist(dir .. v) then pcall(function() custom_audio[k] = loadAudioStream(dir .. v) end) end
    end
end

local function PlaySafeSound(custom_key, default_id)
    if not mainIni.Settings.EnableSounds then return end
    if custom_audio[custom_key] then setAudioStreamState(custom_audio[custom_key], 1)
    else if default_id then addOneOffSound(0.0, 0.0, 0.0, default_id) end end
end

-- =================[ IMGUI VARIABLES ]=================
local renderWindow = imgui.new.bool(false)
local active_tab = 1

local ui_cmd_admin = imgui.new.char[128](mainIni.Settings.AdminCommand)
local ui_cmd_helper = imgui.new.char[128](mainIni.Settings.HelperCommand)
local ui_delay_min = imgui.new.int(mainIni.Settings.DelayMin)
local ui_delay_max = imgui.new.int(mainIni.Settings.DelayMax)

local ui_enable_sounds = imgui.new.bool(mainIni.Settings.EnableSounds)
local ui_show_hud = imgui.new.bool(mainIni.HUD.Show)
local ui_hud_x = imgui.new.int(mainIni.HUD.PosX)
local ui_hud_y = imgui.new.int(mainIni.HUD.PosY)
local ui_hud_size = imgui.new.int(current_hud_font_size)

local input_kw_admin, input_kw_helper = imgui.new.char[128](""), imgui.new.char[128]("")
local input_kw_fail, input_kw_resume = imgui.new.char[128](""), imgui.new.char[128]("")

local ui_toggles_show_admin = imgui.new.bool(mainIni.Toggles.ShowAdmin)
local ui_toggles_show_helper = imgui.new.bool(mainIni.Toggles.ShowHelper)
local ui_toggles_x = imgui.new.int(mainIni.Toggles.PosX)
local ui_toggles_y = imgui.new.int(mainIni.Toggles.PosY)
local ui_toggles_w = imgui.new.int(mainIni.Toggles.SizeX)
local ui_toggles_h = imgui.new.int(mainIni.Toggles.SizeY)
local ui_toggles_txt_admin = imgui.new.char[64](mainIni.Toggles.AdminText)
local ui_toggles_txt_helper = imgui.new.char[64](mainIni.Toggles.HelperText)

local ui_reply_admin_en = imgui.new.bool(mainIni.AutoReply.AdminEnable)
local ui_reply_admin_msg = imgui.new.char[128](mainIni.AutoReply.AdminMsg)
local ui_reply_admin_delay = imgui.new.int(mainIni.AutoReply.AdminDelay)

local ui_reply_helper_en = imgui.new.bool(mainIni.AutoReply.HelperEnable)
local ui_reply_helper_msg = imgui.new.char[128](mainIni.AutoReply.HelperMsg)
local ui_reply_helper_delay = imgui.new.int(mainIni.AutoReply.HelperDelay)

local function IM_COL32(r, g, b, a) return bit.bor(r, bit.lshift(g, 8), bit.lshift(b, 16), bit.lshift(a or 255, 24)) end

local function DrawCustomIcon(draw_list, type, p_min, p_max, color)
    local center = imgui.ImVec2(p_min.x + (p_max.x - p_min.x) / 2, p_min.y + (p_max.y - p_min.y) / 2)
    local r = 10
    if type == "gear" then
        draw_list:AddCircle(center, r, color, 16, 2.0)
        draw_list:AddCircleFilled(center, r - 4, color, 16)
    elseif type == "target" then
        draw_list:AddCircle(center, r + 2, color, 32, 2.0)
        draw_list:AddCircleFilled(center, 3, color, 16)
        draw_list:AddLine(imgui.ImVec2(center.x - r - 4, center.y), imgui.ImVec2(center.x + r + 4, center.y), color, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x, center.y - r - 4), imgui.ImVec2(center.x, center.y + r + 4), color, 2.0)
    elseif type == "display" then
        draw_list:AddRect(imgui.ImVec2(center.x - 12, center.y - 10), imgui.ImVec2(center.x + 12, center.y + 8), color, 2.0, 15, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x - 6, center.y + 12), imgui.ImVec2(center.x + 6, center.y + 12), color, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x, center.y + 8), imgui.ImVec2(center.x, center.y + 12), color, 2.0)
    elseif type == "bolt" then
        draw_list:AddLine(imgui.ImVec2(center.x + 2, center.y - 10), imgui.ImVec2(center.x - 4, center.y + 2), color, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x - 4, center.y + 2), imgui.ImVec2(center.x + 4, center.y + 2), color, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x + 4, center.y + 2), imgui.ImVec2(center.x - 2, center.y + 10), color, 2.0)
    elseif type == "chat" then
        draw_list:AddRect(imgui.ImVec2(center.x - 12, center.y - 8), imgui.ImVec2(center.x + 12, center.y + 6), color, 2.0, 15, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x - 6, center.y + 6), imgui.ImVec2(center.x - 10, center.y + 12), color, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x - 10, center.y + 12), imgui.ImVec2(center.x, center.y + 6), color, 2.0)
    elseif type == "list" then
        draw_list:AddLine(imgui.ImVec2(center.x - 8, center.y - 6), imgui.ImVec2(center.x + 8, center.y - 6), color, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x - 8, center.y), imgui.ImVec2(center.x + 8, center.y), color, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x - 8, center.y + 6), imgui.ImVec2(center.x + 8, center.y + 6), color, 2.0)
    elseif type == "star" then
        draw_list:AddLine(imgui.ImVec2(center.x, center.y - 10), imgui.ImVec2(center.x + 4, center.y + 8), color, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x + 4, center.y + 8), imgui.ImVec2(center.x - 10, center.y - 4), color, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x - 10, center.y - 4), imgui.ImVec2(center.x + 10, center.y - 4), color, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x + 10, center.y - 4), imgui.ImVec2(center.x - 4, center.y + 8), color, 2.0)
        draw_list:AddLine(imgui.ImVec2(center.x - 4, center.y + 8), imgui.ImVec2(center.x, center.y - 10), color, 2.0)
    end
end

local function drawKeywordBox(title, list, buffer, height, color)
    local changed = false
    imgui.BeginChild(title, imgui.ImVec2(0, height), true, imgui.WindowFlags.NoBackground)
    imgui.TextColored(color, title)
    imgui.Separator()
    imgui.BeginChild(title.."_scroll", imgui.ImVec2(0, height - 60), false, imgui.WindowFlags.NoBackground)
    for i, v in ipairs(list) do
        if imgui.Button("X##" .. i .. title) then table.remove(list, i); changed = true; break end
        imgui.SameLine(); imgui.Text(v)
    end
    imgui.EndChild()
    imgui.PushItemWidth(imgui.GetContentRegionAvail().x - 50)
    if imgui.InputText("##in" .. title, buffer, 128) then changed = true end
    imgui.PopItemWidth(); imgui.SameLine()
    if imgui.Button("Add##" .. title) then
        local str = ffi.string(buffer):match("^%s*(.-)%s*$")
        if str then str = str:lower() end
        if str and str ~= "" then table.insert(list, str); buffer[0] = 0; changed = true end
    end
    imgui.EndChild()
    return changed
end

-- =================[ IMGUI UI RENDERING ]=================
imgui.OnInitialize(function()
    local style = imgui.GetStyle()
    local colors = style.Colors
    
    colors[imgui.Col.WindowBg] = imgui.ImVec4(0.05, 0.02, 0.08, 0.85) 
    colors[imgui.Col.TitleBg] = imgui.ImVec4(0.35, 0.10, 0.80, 0.90) 
    colors[imgui.Col.TitleBgActive] = imgui.ImVec4(0.45, 0.15, 0.95, 1.00)
    colors[imgui.Col.Button] = imgui.ImVec4(0.40, 0.10, 0.80, 0.40) 
    colors[imgui.Col.ButtonHovered] = imgui.ImVec4(0.50, 0.20, 0.95, 0.70)
    colors[imgui.Col.ButtonActive] = imgui.ImVec4(0.60, 0.30, 1.00, 0.90)
    colors[imgui.Col.FrameBg] = imgui.ImVec4(0.15, 0.05, 0.30, 0.50)
    colors[imgui.Col.FrameBgHovered] = imgui.ImVec4(0.25, 0.10, 0.45, 0.70)
    colors[imgui.Col.ChildBg] = imgui.ImVec4(0.0, 0.0, 0.0, 0.30) 
    colors[imgui.Col.Text] = imgui.ImVec4(1.0, 1.0, 1.0, 1.0)
    
    style.WindowRounding = 10.0
    style.ChildRounding = 8.0
    style.FrameRounding = 6.0
    
    local img_path = getWorkingDirectory() .. "/resource/375344.jpg"
    if doesFileExist(img_path) then pcall(function() bg_texture = imgui.CreateTextureFromFile(img_path) end) end
end)

local function DrawButtonWithBackground(label, size_x, size_y, bg_vec4, action_func)
    local p = imgui.GetCursorScreenPos()
    local size = imgui.ImVec2(size_x, size_y)
    local p_max = imgui.ImVec2(p.x + size.x, p.y + size.y)
    local dl = imgui.GetWindowDrawList()
    
    local r = math.floor(bg_vec4.x * 255)
    local g = math.floor(bg_vec4.y * 255)
    local b = math.floor(bg_vec4.z * 255)
    local a = math.floor(bg_vec4.w * 255)
    local direct_color = IM_COL32(r, g, b, a)

    if bg_texture then
        dl:AddImageRounded(bg_texture, p, p_max, imgui.ImVec2(0, 0), imgui.ImVec2(1, 1), IM_COL32(255, 255, 255, 255), 6.0)
    end
    
    dl:AddRectFilled(p, p_max, direct_color, 6.0) 
    dl:AddRect(p, p_max, IM_COL32(180, 100, 255, 100), 6.0, 15, 1.5)
    
    imgui.PushStyleColor(imgui.Col.Button, imgui.ImVec4(0, 0, 0, 0))
    imgui.PushStyleColor(imgui.Col.ButtonHovered, imgui.ImVec4(1, 1, 1, 0.2))
    imgui.PushStyleColor(imgui.Col.ButtonActive, imgui.ImVec4(1, 1, 1, 0.3))
    
    if imgui.Button(label, size) then
        if action_func then action_func() end
    end
    
    imgui.PopStyleColor(3)
end

local renderFloatingHUD = imgui.OnFrame(
    function() return show_floating_buttons end,
    function(player)
        local flags = bit.bor(imgui.WindowFlags.NoTitleBar, imgui.WindowFlags.NoResize, imgui.WindowFlags.NoBackground, imgui.WindowFlags.AlwaysAutoResize, imgui.WindowFlags.NoFocusOnAppearing)
        
        if mainIni.Toggles.ShowAdmin or mainIni.Toggles.ShowHelper then
            imgui.SetNextWindowPos(imgui.ImVec2(mainIni.Toggles.PosX, mainIni.Toggles.PosY), imgui.Cond.Always)
            imgui.Begin("KaZzA_Toggles_HUD", nil, flags)
            
            if mainIni.Toggles.ShowAdmin then
                local color = scan_mode == "admin" and imgui.ImVec4(0.0, 1.0, 0.0, 0.6) or imgui.ImVec4(1.0, 0.0, 0.0, 0.6)
                DrawButtonWithBackground(mainIni.Toggles.AdminText, mainIni.Toggles.SizeX, mainIni.Toggles.SizeY, color, function() trigger_admin_toggle = true end)
            end
            
            if mainIni.Toggles.ShowAdmin and mainIni.Toggles.ShowHelper then imgui.Spacing() end
            
            if mainIni.Toggles.ShowHelper then
                local color = scan_mode == "helper" and imgui.ImVec4(0.0, 1.0, 1.0, 0.6) or imgui.ImVec4(1.0, 0.0, 0.0, 0.6)
                DrawButtonWithBackground(mainIni.Toggles.HelperText, mainIni.Toggles.SizeX, mainIni.Toggles.SizeY, color, function() trigger_helper_toggle = true end)
            end
            imgui.End()
        end
        
        for i, m in ipairs(ui_macros) do
            if m.ui_show[0] then
                imgui.SetNextWindowPos(imgui.ImVec2(m.ui_x[0], m.ui_y[0]), imgui.Cond.Always)
                imgui.Begin("Macro_HUD_"..i, nil, flags)
                
                local color = imgui.ImVec4(0.40, 0.10, 0.80, 0.60)
                DrawButtonWithBackground(ffi.string(m.ui_label), m.ui_w[0], m.ui_h[0], color, function() sampSendChat(ffi.string(m.ui_msg)) end)
                
                imgui.End()
            end
        end
        
        for i, a in ipairs(ui_actions) do
            if a.ui_show[0] then
                imgui.SetNextWindowPos(imgui.ImVec2(a.ui_x[0], a.ui_y[0]), imgui.Cond.Always)
                imgui.Begin("Action_HUD_"..i, nil, flags)
                
                -- دعم الحروف الكبيرة والصغيرة (id و ID)
                local display_label = ffi.string(a.ui_label):gsub("id", active_player_id):gsub("ID", active_player_id)
                local color = active_player_id == "id" and imgui.ImVec4(0.5, 0.5, 0.5, 0.6) or imgui.ImVec4(0.8, 0.6, 0.1, 0.6)
                
                DrawButtonWithBackground(display_label, a.ui_w[0], a.ui_h[0], color, function() 
                    local cmd = ffi.string(a.ui_msg):gsub("id", active_player_id):gsub("ID", active_player_id)
                    sampSendChat(cmd)
                end)
                
                imgui.End()
            end
        end
    end
)

local newFrame = imgui.OnFrame(
    function() return renderWindow[0] end,
    function(player)
        local ui_changed = false

        imgui.SetNextWindowSizeConstraints(imgui.ImVec2(650, 400), imgui.ImVec2(2000, 2000))
        imgui.SetNextWindowPos(imgui.ImVec2(imgui.GetIO().DisplaySize.x / 2, imgui.GetIO().DisplaySize.y / 2), imgui.Cond.FirstUseEver, imgui.ImVec2(0.5, 0.5))
        imgui.SetNextWindowSize(imgui.ImVec2(650, 500), imgui.Cond.FirstUseEver)
        
        imgui.Begin("KaZzA Ultimate Settings", renderWindow, imgui.WindowFlags.NoCollapse)
        
        local p = imgui.GetWindowPos()
        local s = imgui.GetWindowSize()
        local dl = imgui.GetWindowDrawList()
        
        if bg_texture then
            dl:AddImageRounded(bg_texture, p, imgui.ImVec2(p.x + s.x, p.y + s.y), imgui.ImVec2(0, 0), imgui.ImVec2(1, 1), IM_COL32(255, 255, 255, 255), 10.0)
            dl:AddRectFilled(p, imgui.ImVec2(p.x + s.x, p.y + s.y), IM_COL32(10, 5, 20, 180), 10.0) 
        end
        
        local color_active = IM_COL32(180, 100, 255, 255)
        local color_inactive = IM_COL32(100, 100, 100, 200)

        imgui.BeginGroup()
        imgui.BeginChild("Sidebar", imgui.ImVec2(60, 0), true, imgui.WindowFlags.NoBackground)
        
        local icons = {"gear", "target", "display", "bolt", "chat", "list", "star"}
        for i, icon in ipairs(icons) do
            local cur_p = imgui.GetCursorScreenPos()
            if imgui.Button("##t"..i, imgui.ImVec2(45, 45)) then active_tab = i end
            DrawCustomIcon(dl, icon, cur_p, imgui.ImVec2(cur_p.x + 45, cur_p.y + 45), active_tab == i and color_active or color_inactive)
            imgui.Spacing()
        end

        imgui.EndChild()
        imgui.EndGroup()
        imgui.SameLine()
        
        imgui.BeginGroup()
        imgui.BeginChild("Content", imgui.ImVec2(0, 0), true, imgui.WindowFlags.NoBackground)
        
        if active_tab == 1 then
            imgui.Spacing()
            imgui.TextColored(imgui.ImVec4(0.7, 0.4, 1.0, 1.0), "Core Automation Settings")
            imgui.Separator()
            if imgui.InputText("Admin Command", ui_cmd_admin, 128) then ui_changed = true end
            if imgui.InputText("Helper Command", ui_cmd_helper, 128) then ui_changed = true end
            imgui.Spacing(); imgui.Spacing()
            
            imgui.TextColored(imgui.ImVec4(0.7, 0.4, 1.0, 1.0), "Processing Speed (MS)")
            imgui.Separator()
            if imgui.SliderInt("Min Delay", ui_delay_min, 100, 5000) then ui_changed = true end
            if imgui.SliderInt("Max Delay", ui_delay_max, 100, 10000) then ui_changed = true end
            if ui_delay_min[0] > ui_delay_max[0] then ui_delay_min[0] = ui_delay_max[0] end
            
        elseif active_tab == 2 then
            imgui.Columns(2, "KW_Cols", false)
            if drawKeywordBox("Admin Success", kw_admin_list, input_kw_admin, 160, imgui.ImVec4(0.5, 0.9, 0.5, 1.0)) then ui_changed = true end
            if drawKeywordBox("Request Failed", kw_fail_list, input_kw_fail, 160, imgui.ImVec4(1.0, 0.4, 0.4, 1.0)) then ui_changed = true end
            imgui.NextColumn()
            if drawKeywordBox("Helper Success", kw_helper_list, input_kw_helper, 160, imgui.ImVec4(0.4, 0.8, 1.0, 1.0)) then ui_changed = true end
            if drawKeywordBox("Report Closed", kw_resume_list, input_kw_resume, 160, imgui.ImVec4(0.9, 0.7, 0.3, 1.0)) then ui_changed = true end
            imgui.Columns(1)
            
        elseif active_tab == 3 then
            imgui.Spacing()
            imgui.TextColored(imgui.ImVec4(0.7, 0.4, 1.0, 1.0), "Visuals & Audio")
            imgui.Separator()
            if imgui.Checkbox("Enable Script Sounds", ui_enable_sounds) then ui_changed = true end
            if imgui.Checkbox("Show HUD Display", ui_show_hud) then ui_changed = true end
            imgui.Spacing(); imgui.Spacing()
            
            imgui.TextColored(imgui.ImVec4(0.7, 0.4, 1.0, 1.0), "HUD Appearance & Position")
            imgui.Separator()
            if imgui.SliderInt("HUD Font Size", ui_hud_size, 8, 24) then ui_changed = true end
            if imgui.SliderInt("X Position", ui_hud_x, 0, 2000) then ui_changed = true end
            if imgui.SliderInt("Y Position", ui_hud_y, 0, 2000) then ui_changed = true end

        elseif active_tab == 4 then
            imgui.Spacing()
            imgui.TextColored(imgui.ImVec4(0.7, 0.4, 1.0, 1.0), "Floating Toggles (Quick Touch)")
            imgui.Separator()
            if imgui.Checkbox("Show Admin Button", ui_toggles_show_admin) then ui_changed = true end
            if imgui.InputText("Admin Button Text", ui_toggles_txt_admin, 64) then ui_changed = true end
            imgui.Spacing()
            if imgui.Checkbox("Show Helper Button", ui_toggles_show_helper) then ui_changed = true end
            if imgui.InputText("Helper Button Text", ui_toggles_txt_helper, 64) then ui_changed = true end
            
            imgui.Spacing(); imgui.Spacing()
            imgui.TextColored(imgui.ImVec4(0.7, 0.4, 1.0, 1.0), "Toggles Appearance & Position")
            imgui.Separator()
            if imgui.SliderInt("Button Width", ui_toggles_w, 40, 300) then ui_changed = true end
            if imgui.SliderInt("Button Height", ui_toggles_h, 20, 150) then ui_changed = true end
            if imgui.SliderInt("Toggles X Position", ui_toggles_x, 0, 2000) then ui_changed = true end
            if imgui.SliderInt("Toggles Y Position", ui_toggles_y, 0, 2000) then ui_changed = true end

        elseif active_tab == 5 then
            imgui.Spacing()
            imgui.TextColored(imgui.ImVec4(0.7, 0.4, 1.0, 1.0), "Auto-Greeting (Auto Reply)")
            imgui.Separator()
            imgui.TextColored(imgui.ImVec4(0.5, 0.9, 0.5, 1.0), "Admin Auto Reply Settings:")
            if imgui.Checkbox("Enable Admin Auto Reply", ui_reply_admin_en) then ui_changed = true end
            if imgui.InputText("Admin Reply Message", ui_reply_admin_msg, 128) then ui_changed = true end
            if imgui.SliderInt("Admin Delay (ms)", ui_reply_admin_delay, 0, 10000) then ui_changed = true end
            imgui.Spacing(); imgui.Spacing()
            imgui.TextColored(imgui.ImVec4(0.4, 0.8, 1.0, 1.0), "Helper Auto Reply Settings:")
            if imgui.Checkbox("Enable Helper Auto Reply", ui_reply_helper_en) then ui_changed = true end
            if imgui.InputText("Helper Reply Message", ui_reply_helper_msg, 128) then ui_changed = true end
            if imgui.SliderInt("Helper Delay (ms)", ui_reply_helper_delay, 0, 10000) then ui_changed = true end

        elseif active_tab == 6 then
            imgui.Spacing()
            imgui.TextColored(imgui.ImVec4(0.7, 0.4, 1.0, 1.0), "Custom Quick Macros (Floating Chat Buttons)")
            imgui.Separator()
            if imgui.Button("+ Add New Macro") then 
                table.insert(ui_macros, createDynamicEntry("Macro", "Message!", true, 400, 300, 80, 40))
                ui_changed = true 
            end
            imgui.Spacing()
            for i, m in ipairs(ui_macros) do
                imgui.PushIDInt(i)
                imgui.BeginChild("MacroChild_"..i, imgui.ImVec2(0, 85), true, imgui.WindowFlags.NoBackground)
                if imgui.Button("-") then table.remove(ui_macros, i); ui_changed = true; imgui.EndChild(); imgui.PopID(); break end
                imgui.SameLine(); if imgui.Checkbox("Show", m.ui_show) then ui_changed = true end
                imgui.SameLine(); imgui.PushItemWidth(100); if imgui.InputText("Label", m.ui_label, 64) then ui_changed = true end; imgui.PopItemWidth()
                imgui.SameLine(); imgui.PushItemWidth(200); if imgui.InputText("Chat Message", m.ui_msg, 128) then ui_changed = true end; imgui.PopItemWidth()
                imgui.PushItemWidth(80)
                if imgui.SliderInt("X", m.ui_x, 0, 2000) then ui_changed = true end; imgui.SameLine()
                if imgui.SliderInt("Y", m.ui_y, 0, 2000) then ui_changed = true end; imgui.SameLine()
                if imgui.SliderInt("W", m.ui_w, 20, 300) then ui_changed = true end; imgui.SameLine()
                if imgui.SliderInt("H", m.ui_h, 20, 150) then ui_changed = true end
                imgui.PopItemWidth()
                imgui.EndChild()
                imgui.PopID()
            end

        elseif active_tab == 7 then
            imgui.Spacing()
            imgui.TextColored(imgui.ImVec4(1.0, 0.8, 0.2, 1.0), "Dynamic ID Action Buttons (Auto Player ID)")
            imgui.Separator()
            imgui.TextColored(imgui.ImVec4(0.8, 0.8, 0.8, 1.0), "Use the word 'id' in Label and Command. It auto-changes to Player ID!")
            if imgui.Button("+ Add New Action") then 
                table.insert(ui_actions, createDynamicEntry("Slap id", "/slap id", true, 500, 300, 80, 40))
                ui_changed = true 
            end
            imgui.Spacing()
            for i, a in ipairs(ui_actions) do
                imgui.PushIDInt(i)
                imgui.BeginChild("ActionChild_"..i, imgui.ImVec2(0, 85), true, imgui.WindowFlags.NoBackground)
                if imgui.Button("-") then table.remove(ui_actions, i); ui_changed = true; imgui.EndChild(); imgui.PopID(); break end
                imgui.SameLine(); if imgui.Checkbox("Show", a.ui_show) then ui_changed = true end
                imgui.SameLine(); imgui.PushItemWidth(100); if imgui.InputText("Label", a.ui_label, 64) then ui_changed = true end; imgui.PopItemWidth()
                imgui.SameLine(); imgui.PushItemWidth(200); if imgui.InputText("Command", a.ui_msg, 128) then ui_changed = true end; imgui.PopItemWidth()
                imgui.PushItemWidth(80)
                if imgui.SliderInt("X", a.ui_x, 0, 2000) then ui_changed = true end; imgui.SameLine()
                if imgui.SliderInt("Y", a.ui_y, 0, 2000) then ui_changed = true end; imgui.SameLine()
                if imgui.SliderInt("W", a.ui_w, 20, 300) then ui_changed = true end; imgui.SameLine()
                if imgui.SliderInt("H", a.ui_h, 20, 150) then ui_changed = true end
                imgui.PopItemWidth()
                imgui.EndChild()
                imgui.PopID()
            end
        end
        
        imgui.EndChild()
        imgui.EndGroup()

        if ui_changed then
            mainIni.Settings.AdminCommand, mainIni.Settings.HelperCommand = ffi.string(ui_cmd_admin), ffi.string(ui_cmd_helper)
            mainIni.Settings.DelayMin, mainIni.Settings.DelayMax = ui_delay_min[0], ui_delay_max[0]
            mainIni.Settings.EnableSounds = ui_enable_sounds[0]
            mainIni.HUD.Show, mainIni.HUD.PosX, mainIni.HUD.PosY, mainIni.HUD.FontSize = ui_show_hud[0], ui_hud_x[0], ui_hud_y[0], ui_hud_size[0]
            mainIni.Keywords.AdminSuccess, mainIni.Keywords.HelperSuccess = table.concat(kw_admin_list, ","), table.concat(kw_helper_list, ",")
            mainIni.Keywords.Fail, mainIni.Keywords.AdminResume = table.concat(kw_fail_list, ","), table.concat(kw_resume_list, ",")
            
            mainIni.Toggles.ShowAdmin, mainIni.Toggles.ShowHelper = ui_toggles_show_admin[0], ui_toggles_show_helper[0]
            mainIni.Toggles.PosX, mainIni.Toggles.PosY = ui_toggles_x[0], ui_toggles_y[0]
            mainIni.Toggles.SizeX, mainIni.Toggles.SizeY = ui_toggles_w[0], ui_toggles_h[0]
            mainIni.Toggles.AdminText, mainIni.Toggles.HelperText = ffi.string(ui_toggles_txt_admin), ffi.string(ui_toggles_txt_helper)
            
            mainIni.AutoReply.AdminEnable, mainIni.AutoReply.HelperEnable = ui_reply_admin_en[0], ui_reply_helper_en[0]
            mainIni.AutoReply.AdminMsg, mainIni.AutoReply.HelperMsg = ffi.string(ui_reply_admin_msg), ffi.string(ui_reply_helper_msg)
            mainIni.AutoReply.AdminDelay, mainIni.AutoReply.HelperDelay = ui_reply_admin_delay[0], ui_reply_helper_delay[0]
            
            mainIni.MacrosCount.Count = #ui_macros
            for i, m in ipairs(ui_macros) do
                mainIni["Macro_"..i] = { Label = ffi.string(m.ui_label), Msg = ffi.string(m.ui_msg), Show = m.ui_show[0], X = m.ui_x[0], Y = m.ui_y[0], W = m.ui_w[0], H = m.ui_h[0] }
            end
            
            mainIni.ActionsCount.Count = #ui_actions
            for i, a in ipairs(ui_actions) do
                mainIni["Action_"..i] = { Label = ffi.string(a.ui_label), Msg = ffi.string(a.ui_msg), Show = a.ui_show[0], X = a.ui_x[0], Y = a.ui_y[0], W = a.ui_w[0], H = a.ui_h[0] }
            end
            
            need_save = true
            last_save_tick = os.clock()
        end

        imgui.End()
    end
)

-- =================[ MAIN THREAD ]=================
function main()
    if not isSampLoaded() or not isSampfuncsLoaded() then return end
    while not isSampAvailable() do wait(100) end
    render_font = renderCreateFont("Tahoma", current_hud_font_size, 5) 
    initCustomAudio()
    last_refresh_tick = os.clock()
    
    sampRegisterChatCommand("smenu", function() renderWindow[0] = not renderWindow[0] end)
    
    sampRegisterChatCommand("stoggle", function()
        show_floating_buttons = not show_floating_buttons
        sampAddChatMessage(show_floating_buttons and "{00FF00}✔ [KaZzA]: All Buttons & HUD ON" or "{FF0000}✖ [KaZzA]: All Buttons & HUD OFF", -1)
    end)
    
    sampRegisterChatCommand("sa", function()
        scan_mode = scan_mode == "admin" and "off" or "admin"
        last_mode = scan_mode == "off" and "off" or "admin"
        manual_stop, pending_ids = scan_mode == "off", scan_mode == "off" and {} or pending_ids
        sampAddChatMessage(scan_mode == "admin" and "{00FF00}✔ [KaZzA]: Admin Mode ACTIVE" or "{FF0000}✖ [KaZzA]: Admin Mode OFF", -1)
        PlaySafeSound(scan_mode == "admin" and "active" or "off", scan_mode == "admin" and 1057 or 1055)
    end)

    sampRegisterChatCommand("sh", function()
        scan_mode = scan_mode == "helper" and "off" or "helper"
        last_mode = scan_mode == "off" and "off" or "helper"
        manual_stop, pending_ids = scan_mode == "off", scan_mode == "off" and {} or pending_ids
        sampAddChatMessage(scan_mode == "helper" and "{00FFFF}✔ [KaZzA]: Helper Mode ACTIVE" or "{FF0000}✖ [KaZzA]: Helper Mode OFF", -1)
        PlaySafeSound(scan_mode == "helper" and "active" or "off", scan_mode == "helper" and 1149 or 1055)
    end)
    
    while true do
        wait(0) 
        local current_time = os.clock()
        
        if trigger_admin_toggle then
            trigger_admin_toggle = false
            scan_mode = scan_mode == "admin" and "off" or "admin"
            last_mode = scan_mode == "off" and "off" or "admin"
            manual_stop, pending_ids = scan_mode == "off", scan_mode == "off" and {} or pending_ids
            sampAddChatMessage(scan_mode == "admin" and "{00FF00}✔ [KaZzA]: Admin Mode ACTIVE" or "{FF0000}✖ [KaZzA]: Admin Mode OFF", -1)
            PlaySafeSound(scan_mode == "admin" and "active" or "off", scan_mode == "admin" and 1057 or 1055)
        end
        
        if trigger_helper_toggle then
            trigger_helper_toggle = false
            scan_mode = scan_mode == "helper" and "off" or "helper"
            last_mode = scan_mode == "off" and "off" or "helper"
            manual_stop, pending_ids = scan_mode == "off", scan_mode == "off" and {} or pending_ids
            sampAddChatMessage(scan_mode == "helper" and "{00FFFF}✔ [KaZzA]: Helper Mode ACTIVE" or "{FF0000}✖ [KaZzA]: Helper Mode OFF", -1)
            PlaySafeSound(scan_mode == "helper" and "active" or "off", scan_mode == "helper" and 1149 or 1055)
        end
        
        if need_save and (current_time - last_save_tick > 1.0) then
            delay_min, delay_max = mainIni.Settings.DelayMin, mainIni.Settings.DelayMax
            if current_hud_font_size ~= mainIni.HUD.FontSize then
                current_hud_font_size = mainIni.HUD.FontSize
                render_font = renderCreateFont("Tahoma", current_hud_font_size, 5)
            end
            inicfg.save(mainIni, ini_file)
            need_save = false
        end

        if current_time - last_refresh_tick > 60.0 then
            last_refresh_tick, is_processing, last_process_tick = current_time, false, current_time
            if #pending_ids > 15 then pending_ids = {} end
        end

        if is_processing and (current_time - last_process_tick > (delay_max / 1000) + 3.0) then is_processing = false end

        if scan_mode ~= "off" and not is_processing and #pending_ids > 0 then
            is_processing, last_process_tick = true, os.clock()
            local target = table.remove(pending_ids, 1)
            local current_thread_mode = scan_mode 
            
            lua_thread.create(function()
                wait(math.random(delay_min, delay_max)) 
                if scan_mode ~= current_thread_mode then 
                    is_processing = false 
                    return 
                end
                if (os.clock() - last_cmd_tick) < 0.6 then wait(600) end
                sampSendChat((current_thread_mode == "admin" and mainIni.Settings.AdminCommand or mainIni.Settings.HelperCommand) .. " " .. target.rid)
                last_sent_pid = target.pid 
                last_cmd_tick = os.clock()
                wait(1500) 
                is_processing = false 
            end)
        end

        if mainIni.HUD.Show and show_floating_buttons and render_font then
            pcall(function()
                local x, y = mainIni.HUD.PosX, mainIni.HUD.PosY
                local t_admin = scan_mode == "admin" and "ACTIVE" or "OFF"
                local t_help = scan_mode == "helper" and "ACTIVE" or "OFF"
                local pulse_alpha = math.floor((math.sin(os.clock() * 6) + 1) * 70) + 100
                local color_active = bit.bor(0x00FF00, bit.lshift(pulse_alpha, 24)) 
                local color_off = 0xFFFF0000 
                local c_admin = scan_mode == "admin" and color_active or color_off
                local c_help = scan_mode == "helper" and color_active or color_off
                
                local cur_x = x
                renderFontDrawText(render_font, "KaZzA Scanner | ", cur_x, y, 0xFFB266FF)
                cur_x = cur_x + renderGetFontDrawTextLength(render_font, "KaZzA Scanner | ")
                renderFontDrawText(render_font, "Admin: ", cur_x, y, 0xFFFFFFFF)
                cur_x = cur_x + renderGetFontDrawTextLength(render_font, "Admin: ")
                renderFontDrawText(render_font, t_admin, cur_x, y, c_admin)
                cur_x = cur_x + renderGetFontDrawTextLength(render_font, t_admin)
                renderFontDrawText(render_font, " | Helper: ", cur_x, y, 0xFFFFFFFF)
                cur_x = cur_x + renderGetFontDrawTextLength(render_font, " | Helper: ")
                renderFontDrawText(render_font, t_help, cur_x, y, c_help)
                
                local gap = current_hud_font_size + 4
                renderFontDrawText(render_font, "Pending Requests: " .. #pending_ids .. " | Admin: " .. stats_admin .. " | Helper: " .. stats_helper, x, y + gap, 0xFFAAAAAA)
                renderFontDrawText(render_font, "Active Target ID: [" .. active_player_id .. "] | Ping: " .. last_response_time .. "ms", x, y + (gap * 2), 0xFF888888)
            end)
        end
    end
end

-- =================[ COMMAND HOOK FOR MANUAL ACCEPT ]=================
-- وظيفة مخفية لتتبع القبول اليدوي حتى لا يفقد السكربت الايدي إذا كتبته بنفسك
function sampev.onSendCommand(command)
    local cmd_lower = command:lower()
    local admin_esc = mainIni.Settings.AdminCommand:lower():gsub("%p", "%%%0")
    local helper_esc = mainIni.Settings.HelperCommand:lower():gsub("%p", "%%%0")
    
    local rid = cmd_lower:match("^" .. admin_esc .. "%s+(%d+)") or 
                cmd_lower:match("^" .. helper_esc .. "%s+(%d+)")
                
    if rid then
        for _, v in ipairs(pending_ids) do
            if v.rid == rid then
                last_sent_pid = v.pid
                break
            end
        end
    end
end

-- =================[ SERVER MESSAGE HOOK ]=================
function sampev.onServerMessage(color, text)
    local clean_text = text:gsub("{%x%x%x%x%x%x}", "")
    local lower_text = clean_text:lower() 
    
    -- تم تقييد التعرف على كلمة الدخول لتجنب انطفاء السكربت عند كتابة كلمة welcome في الشات العام
    if lower_text:find("^welcome to ") or lower_text:find("^connected%. joining") then
        scan_mode, last_mode, pending_ids, manual_stop, is_processing, active_player_id = "off", "off", {}, true, false, "id"
        if not welcome_shown then
            welcome_shown = true
            lua_thread.create(function() 
                wait(2000)
                sampAddChatMessage("{B266FF}✦ KaZzA Ultimate V10.9.2 Loaded! {FFFFFF}| Created by: {B266FF}_rayynn", -1)
                sampAddChatMessage("{FFFFFF}Discord: {B266FF}_rayynn {FFFFFF}| WhatsApp: {00FF00}+216 26 409 316", -1)
                sampAddChatMessage("{FFFFFF}Commands: {B266FF}/smenu {FFFFFF}(Menu) | {00FF00}/sa {FFFFFF}(Admin) | {00FFFF}/sh {FFFFFF}(Helper) | {FFAA00}/stoggle {FFFFFF}(Hide/Show Buttons)", -1)
                PlaySafeSound("welcome", 1057)
            end)
        end
    end

    for _, word in ipairs(kw_admin_list) do
        if word ~= "" and lower_text:find(word, 1, true) then
            if scan_mode == "admin" then
                -- التقاط الايدي مباشرة من رسالة النجاح لضمان عدم ضياعه
                local direct_pid = clean_text:match("%[(%d+)%]") or clean_text:match("%((%d+)%)")
                scan_mode, pending_ids = "off", {}
                active_player_id = direct_pid or last_sent_pid or "id" 
                
                if last_cmd_tick > 0 then last_response_time = math.max(0, math.floor((os.clock() - last_cmd_tick) * 1000)) end
                stats_admin = stats_admin + 1; mainIni.Stats.AdminAccepted = stats_admin; inicfg.save(mainIni, ini_file)
                sampAddChatMessage("{00FF00}✔ [KaZzA]: Report Accepted Successfully!", -1); PlaySafeSound("success", 1058)
                
                if mainIni.AutoReply.AdminEnable and mainIni.AutoReply.AdminMsg ~= "" then
                    local reply_msg = mainIni.AutoReply.AdminMsg
                    local reply_delay = mainIni.AutoReply.AdminDelay
                    lua_thread.create(function() wait(reply_delay); sampSendChat(reply_msg) end)
                end
            end
            break
        end
    end

    for _, word in ipairs(kw_helper_list) do
        if word ~= "" and lower_text:find(word, 1, true) then
            if scan_mode == "helper" then 
                local direct_pid = clean_text:match("%[(%d+)%]") or clean_text:match("%((%d+)%)")
                scan_mode, pending_ids = "off", {}
                active_player_id = direct_pid or last_sent_pid or "id" 
                
                if last_cmd_tick > 0 then last_response_time = math.max(0, math.floor((os.clock() - last_cmd_tick) * 1000)) end
                stats_helper = stats_helper + 1; mainIni.Stats.HelperAccepted = stats_helper; inicfg.save(mainIni, ini_file)
                sampAddChatMessage("{00FFFF}✔ [KaZzA]: Help Accepted Successfully!", -1); PlaySafeSound("success", 1058)
                
                if mainIni.AutoReply.HelperEnable and mainIni.AutoReply.HelperMsg ~= "" then
                    local reply_msg = mainIni.AutoReply.HelperMsg
                    local reply_delay = mainIni.AutoReply.HelperDelay
                    lua_thread.create(function() wait(reply_delay); sampSendChat(reply_msg) end)
                end
            end
            break
        end
    end

    for _, word in ipairs(kw_fail_list) do
        if word ~= "" and lower_text:find(word, 1, true) and scan_mode ~= "off" then
            active_player_id = "id" 
            sampAddChatMessage("{FF0000}⚠ [KaZzA]: Request invalid or taken!", -1)
            PlaySafeSound("refused", 1055)
            break
        end
    end

    for _, word in ipairs(kw_resume_list) do
        if word ~= "" and lower_text:find(word, 1, true) then
            active_player_id = "id" 
            if scan_mode == "off" and not manual_stop then
                if last_mode == "admin" then
                    scan_mode = "admin"
                    sampAddChatMessage("{00FF00}✔ [KaZzA]: Admin Mode Auto-Resumed.", -1); PlaySafeSound("active", 1057)
                elseif last_mode == "helper" then
                    scan_mode = "helper"
                    sampAddChatMessage("{00FFFF}✔ [KaZzA]: Helper Mode Auto-Resumed.", -1); PlaySafeSound("active", 1057)
                end
            end
            break
        end
    end

    if scan_mode == "off" then return end
    
    local rid = scan_mode == "admin" and lower_text:match("rid%s*:%s*(%d+)") or (lower_text:find("help request") and clean_text:match("%[(%d+)%]"))
    if rid then
        local pid = clean_text:match("%[(%d+)%]") or clean_text:match("%((%d+)%)") or "id"
        local exists = false
        for _, v in ipairs(pending_ids) do if v.rid == rid then exists = true break end end
        if not exists and #pending_ids < 10 then table.insert(pending_ids, {rid = rid, pid = pid}) end
    end
end
