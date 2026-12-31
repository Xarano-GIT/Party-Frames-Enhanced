local defaults = {
    name = 8,
    bars = 8,
    width = 30,
    left = 10,
    right = 10,
    mana = 3,
    leaderx = 0,
    leadery = 0,
    firstname = false,
    center = false
}
local db
local pendingWidth = false
local tracked = setmetatable({}, {
    __mode = "k"
})

local function track(obj)
    local e = tracked[obj]
    if not e then
        e = {}
        tracked[obj] = e
    end
    return e
end

local function locked(obj)
    if not obj then
        return false
    end
    local inCombat = InCombatLockdown()
    local ok, reason = pcall(function()
        if obj.IsForbidden and obj:IsForbidden() then
            return "forbidden"
        end
        if obj.IsAnchoringRestricted and obj:IsAnchoringRestricted() then
            return "anchoring restricted"
        end
        if inCombat and obj.IsProtected and obj:IsProtected() then
            return "protected in combat"
        end
        return nil
    end)
    if not ok then
        reason = "check failed"
    end
    if reason and inCombat then
        pendingWidth = true
        return true
    end
    return false
end

local function enforceFont(fs)
    if fs.__pfeFontBusy or not fs.__pfeSize then
        return
    end
    local ok, font, cur, flags = pcall(fs.GetFont, fs)
    if not ok or not font then
        return
    end
    if issecretvalue and (issecretvalue(font) or issecretvalue(cur) or issecretvalue(flags)) then
        return
    end
    if type(cur) == "number" and math.abs(cur - fs.__pfeSize) < 0.05 then
        return
    end
    fs.__pfeFontBusy = true
    pcall(fs.SetFont, fs, font, fs.__pfeSize, flags or "")
    fs.__pfeFontBusy = false
end

local function resize(fs, size)
    if not fs or not fs.GetFont then
        return
    end
    fs.__pfeSize = size
    if not fs.__pfeFontHooked then
        fs.__pfeFontHooked = true
        for _, m in ipairs({"SetFont", "SetFontObject"}) do
            if fs[m] then
                hooksecurefunc(fs, m, enforceFont)
            end
        end
    end
    enforceFont(fs)
end

local function barTexts(bar)
    local n = bar.GetName and bar:GetName()
    return {bar.TextString, bar.LeftText, bar.RightText, n and _G[n .. "Text"], n and _G[n .. "TextLeft"],
            n and _G[n .. "TextRight"]}
end

local function memberFrames()
    local list = {}
    for i = 1, 4 do
        local f = _G["PartyMemberFrame" .. i] or (PartyFrame and PartyFrame["MemberFrame" .. i])
        if f then
            list[#list + 1] = f
        end
    end
    return list
end

local function parts(f)
    local n = f:GetName()
    return f.name or f.Name or (n and _G[n .. "Name"]), f.healthbar or f.HealthBar or (n and _G[n .. "HealthBar"]) or
        (f.HealthBarContainer and f.HealthBarContainer.HealthBar), f.manabar or f.ManaBar or (n and _G[n .. "ManaBar"])
end

local function widen(obj, extra)
    if not obj or not obj.GetWidth then
        return
    end
    if not obj.__pfeWidth then
        local w = obj:GetWidth()
        if not w or w <= 0 then
            return
        end
        obj.__pfeWidth = w
    end
    if locked(obj) then
        return
    end
    obj:SetWidth(obj.__pfeWidth + extra)
    track(obj).w = obj.__pfeWidth + extra
end

local SPLIT = 0.72

local function sliceArt(tex, extra)
    if not tex or not tex.GetAtlas or locked(tex) then
        return
    end
    local s = tex.__pfe
    if not s then
        local atlas = tex:GetAtlas()
        if not atlas then
            return
        end
        local parent = tex:GetParent()
        local layer, sub = tex:GetDrawLayer()
        s = {
            atlas = atlas,
            w = tex:GetWidth(),
            h = tex:GetHeight(),
            mid = parent:CreateTexture(nil, layer, nil, sub),
            right = parent:CreateTexture(nil, layer, nil, sub)
        }
        tex.__pfe = s
        s.sync = function()
            for _, piece in ipairs({s.mid, s.right}) do
                piece:SetShown(tex:IsShown() and db and db.width > 0)
                piece:SetAlpha(tex:GetAlpha())
                piece:SetVertexColor(tex:GetVertexColor())
                piece:SetBlendMode(tex:GetBlendMode())
            end
        end

        for _, m in ipairs({"Show", "Hide", "SetShown", "SetAlpha", "SetVertexColor"}) do
            hooksecurefunc(tex, m, s.sync)
        end
        hooksecurefunc(tex, "SetAtlas", function(_, newAtlas)
            if s.busy or not db then
                return
            end
            if newAtlas then
                s.atlas = newAtlas
            end
            pcall(sliceArt, tex, db.width)
        end)
    end

    s.busy = true
    tex:SetAtlas(s.atlas)
    s.busy = false
    tex:SetSize(s.w, s.h)

    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(s.atlas)
    local file = info and (info.file or info.filename)
    if extra <= 0 or not file then
        s.mid:Hide()
        s.right:Hide()
        return
    end

    local L, R, T, B = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local px = (R - L) / s.w
    local cut = math.floor(s.w * SPLIT)
    local c1, c2 = L + px * cut, L + px * (cut + 2)

    tex:SetTexture(file)
    tex:SetTexCoord(L, c1, T, B)
    tex:SetWidth(cut)

    s.mid:SetTexture(file)
    s.mid:SetTexCoord(c1, c2, T, B)
    s.mid:ClearAllPoints()
    s.mid:SetPoint("TOPLEFT", tex, "TOPRIGHT")
    s.mid:SetSize(extra + 2, s.h)

    s.right:SetTexture(file)
    s.right:SetTexCoord(c2, R, T, B)
    s.right:ClearAllPoints()
    s.right:SetPoint("TOPLEFT", s.mid, "TOPRIGHT")
    s.right:SetSize(s.w - cut - 2, s.h)

    s.sync()
end

local function readPoints(obj)
    local ok, pts = pcall(function()
        local t = {}
        for i = 1, obj:GetNumPoints() do
            local pt, rel, relPt, x, y = obj:GetPoint(i)
            if issecretvalue and
                (issecretvalue(pt) or issecretvalue(rel) or issecretvalue(relPt) or issecretvalue(x) or issecretvalue(y)) then
                error("secret")
            end
            t[i] = {pt, rel, relPt, x or 0, y or 0}
        end
        return t
    end)
    if ok and pts and #pts > 0 then
        return pts
    end
end

local function shift(obj, dx, fallback, dy)
    if not obj or not obj.GetNumPoints then
        return
    end
    if not obj.__pfePoints then
        if locked(obj) then
            return
        end
        obj.__pfePoints = readPoints(obj) or fallback
    end
    if not obj.__pfePoints or locked(obj) then
        return
    end
    local new = {}
    for i, p in ipairs(obj.__pfePoints) do
        local d = type(dx) == "function" and dx(p[1], p[3]) or dx
        new[i] = {p[1], p[2], p[3], p[4] + d, p[5] + (dy or 0)}
    end
    obj:ClearAllPoints()
    for _, p in ipairs(new) do
        obj:SetPoint(unpack(p))
    end
    track(obj).p = new[1]
end

local function keepText(bar, L, R, dy, rel)
    if not bar then
        return
    end
    rel = rel or bar
    local texts = {{bar.LeftText, {{"LEFT", rel, "LEFT", 2, 0}}}, {bar.RightText, {{"RIGHT", rel, "RIGHT", -2, 0}}},
                   {bar.TextString, {{"CENTER", rel, "CENTER", 0, 0}}}}
    local seen = {}
    for _, t in ipairs(texts) do
        if t[1] and not seen[t[1]] then
            seen[t[1]] = true
            pcall(shift, t[1], function(_, relPt)
                relPt = relPt or ""
                if relPt:find("LEFT") then
                    return L
                end
                if relPt:find("RIGHT") then
                    return -R
                end
                return (L - R) / 2
            end, t[2], dy)
        end
    end
end

local function alignMana(hp, mp, hc)
    if not (hp and mp) then
        return
    end
    for _, key in ipairs({"LeftText", "RightText", "TextString"}) do
        local h, m = hp[key], mp[key]
        local hpt = h and h.__pfePoints and h.__pfePoints[1]
        local mpt = m and m.__pfePoints and m.__pfePoints[1]
        if hpt and mpt and not locked(m) then
            pcall(function()
                local rel = hpt[2] or hc or hp
                local relPt = hpt[3] or hpt[1]
                local base
                if relPt:find("LEFT") then
                    base = rel:GetLeft() - mp:GetLeft()
                elseif relPt:find("RIGHT") then
                    base = rel:GetRight() - mp:GetRight()
                else
                    base = (rel:GetLeft() + rel:GetRight() - mp:GetLeft() - mp:GetRight()) / 2
                end
                if issecretvalue and issecretvalue(base) then
                    return
                end
                m:ClearAllPoints()
                m:SetPoint(hpt[1], mp, relPt, hpt[4] + base, mpt[5])
                track(m).p = {hpt[1], mp, relPt, hpt[4] + base, mpt[5]}
            end)
        end
    end
end

local function placeLeader(f, x)
    local o = f.PartyMemberOverlay or f
    for _, icon in ipairs({o.LeaderIcon, f.LeaderIcon, o.GuideIcon, f.GuideIcon}) do
        pcall(shift, icon, function(_, relPt)
            relPt = relPt or ""
            local auto = relPt:find("LEFT") and 0 or (relPt:find("RIGHT") and -x or -x / 2)
            return auto + db.leaderx
        end, nil, db.leadery)
    end
end

local function shortName(fs)
    local full = fs.__pfeFull
    if type(full) ~= "string" or (issecretvalue and issecretvalue(full)) then
        return
    end
    local text = db.firstname and (full:match("^(%S+)") or full) or full
    fs.__pfeBusy = true
    fs:SetText(text)
    fs.__pfeBusy = false
end

local function applyNames()
    for _, f in ipairs(memberFrames()) do
        local name = parts(f)
        if name then
            name:SetJustifyH(db.center and "CENTER" or "LEFT")
            if not name.__pfeHooked then
                name.__pfeHooked = true
                name.__pfeFull = name:GetText()
                hooksecurefunc(name, "SetText", function(fs, text)
                    if fs.__pfeBusy then
                        return
                    end
                    fs.__pfeFull = text
                    if db.firstname then
                        shortName(fs)
                    end
                end)
            end
            pcall(shortName, name)
        end
    end
end

local function applyFonts()
    for _, f in ipairs(memberFrames()) do
        local name, hp, mp = parts(f)
        resize(name, db.name)
        for _, bar in pairs({hp, mp}) do
            for _, fs in pairs(barTexts(bar)) do
                resize(fs, db.bars)
            end
        end
    end
end

local busy = false
local queued = false
local applyWidth

local function queueLayout(reason)
    if busy or queued or not db then
        return
    end
    queued = true
    C_Timer.After(0, function()
        queued = false
        pcall(applyFonts)
        applyWidth(reason or "queued")
    end)
end

local function watch(obj, methods)
    if not obj or obj.__pfeWatched then
        return
    end
    obj.__pfeWatched = true
    for _, m in ipairs(methods) do
        if obj[m] then
            hooksecurefunc(obj, m, function()
                if busy then
                    return
                end
                queueLayout("blizzard " .. m)
            end)
        end
    end
end

local function try(fn, ...)
    pcall(fn, ...)
end

local function layoutFrame(i, f, x, bx, inCombat)
    local name, hp, mp = parts(f)
    local hc = f.HealthBarContainer
    local mmask = mp and mp.ManaBarMask
    watch(f,
        {"ToPlayerArt", "ToVehicleArt", "UpdateArt", "UpdateMember", "UpdateNameTextAnchors",
         "UpdateHealthBarTextAnchors", "UpdateManaBarTextAnchors"})
    for _, o in pairs({hc, hp, mp}) do
        watch(o, {"SetPoint", "SetAllPoints", "SetWidth", "SetSize"})
    end
    watch(hc and hc.HealthBarMask, {"SetAtlas", "SetPoint", "SetWidth", "SetSize"})
    watch(mmask, {"SetAtlas", "SetPoint", "SetWidth", "SetSize"})
    for _, bar in pairs({hp, mp}) do
        for _, fs in pairs(barTexts(bar)) do
            watch(fs, {"SetPoint", "ClearAllPoints"})
        end
    end
    if not inCombat then
        try(widen, f, x)
        if tracked[f] then
            tracked[f].ooc = true
        end
    end
    local ml = db.left - db.mana
    try(widen, name, x)
    try(widen, hc, x)
    try(shift, hp, -db.left)
    try(widen, hp, bx)
    try(shift, hc and hc.HealthBarMask, -db.left)
    try(widen, hc and hc.HealthBarMask, bx)
    try(shift, mp, -ml)
    try(widen, mp, x + ml + db.right)
    try(shift, mmask, -ml)
    try(widen, mmask, x + ml + db.right)
    try(keepText, hp, 0, 0, 0, hc)
    try(keepText, mp, ml, db.right, 0)
    try(placeLeader, f, x)
    try(alignMana, hp, mp, hc)
    C_Timer.After(0, function()
        busy = true
        pcall(alignMana, hp, mp, hc)
        busy = false
    end)
    try(sliceArt, f.Texture, x)
    try(sliceArt, f.VehicleTexture, x)
    try(sliceArt, f.threatIndicator, x)
    try(sliceArt, f.PartyMemberOverlay and f.PartyMemberOverlay.Status, x)
end

local function layoutAll(reason)
    local inCombat = InCombatLockdown()
    pendingWidth = inCombat
    local x = db.width
    local bx = x + db.left + db.right
    for i, f in ipairs(memberFrames()) do
        try(layoutFrame, i, f, x, bx, inCombat)
    end
end

function applyWidth(reason)
    if not db or busy then
        return
    end
    busy = true
    local ok, err = pcall(layoutAll, reason)
    busy = false
    if not ok then
        geterrorhandler()(err)
    end
end

local function apply()
    if not db then
        return
    end
    for _, e in pairs(tracked) do
        e.skip = nil
        e.miss = 0
    end
    applyFonts()
    applyNames()
    applyWidth("settings/apply")
end

local FREEZE_EVENTS = {"GROUP_ROSTER_UPDATE", "UPDATE_ACTIVE_BATTLEFIELD", "UNIT_PHASE", "UNIT_CONNECTION",
                       "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE", "UNIT_OTHER_PARTY_CHANGED", "PARTY_MEMBER_ENABLE",
                       "PARTY_MEMBER_DISABLE", "UNIT_CTR_OPTIONS", "INSTANCE_GROUP_SIZE_CHANGED", "UNIT_PET"}
local frozen = {}

local function freezeTargets()
    local list = {}
    if PartyFrame then
        list[#list + 1] = PartyFrame
    end
    for _, f in ipairs(memberFrames()) do
        list[#list + 1] = f
    end
    return list
end

local function freeze()
    if not db or #frozen > 0 then
        return
    end
    for _, f in ipairs(freezeTargets()) do
        for _, e in ipairs(FREEZE_EVENTS) do
            local ok, isReg, u1, u2 = pcall(f.IsEventRegistered, f, e)
            if ok and isReg then
                local done = pcall(f.UnregisterEvent, f, e)
                if done then
                    frozen[#frozen + 1] = {f, e, u1, u2}
                end
            end
        end
    end
end

local function unfreeze()
    if #frozen == 0 then
        return
    end
    for _, r in ipairs(frozen) do
        local f, e, u1, u2 = r[1], r[2], r[3], r[4]
        if type(u1) == "string" and f.RegisterUnitEvent then
            if type(u2) == "string" then
                pcall(f.RegisterUnitEvent, f, e, u1, u2)
            else
                pcall(f.RegisterUnitEvent, f, e, u1)
            end
        else
            pcall(f.RegisterEvent, f, e)
        end
    end
    wipe(frozen)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= "PartyFramesEnhanced" then
            return
        end
        PartyFramesEnhancedDB = PartyFramesEnhancedDB or {}
        db = PartyFramesEnhancedDB
        for k, v in pairs(defaults) do
            if db[k] == nil then
                db[k] = v
            end
        end
        db.debug = nil
        db.log = nil
        db.freeze = nil
        if db.width < 1 then
            db.width = 1
        end
        if PartyMemberFrame_UpdateMember then
            hooksecurefunc("PartyMemberFrame_UpdateMember", apply)
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if db then
            freeze()
        end
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        if db then
            unfreeze()
            pcall(applyFonts)
            applyWidth("combat ended")
        end
        return
    elseif event ~= "PLAYER_ENTERING_WORLD" and event ~= "GROUP_ROSTER_UPDATE" then
        if type(arg1) == "string" and not (issecretvalue and issecretvalue(arg1)) and arg1 ~= "player" and
            not arg1:find("^party") then
            return
        end
        queueLayout(event)
        return
    end
    apply()
end)

for _, e in ipairs({"UNIT_CONNECTION", "UNIT_PHASE", "PARTY_LEADER_CHANGED", "UNIT_ENTERED_VEHICLE",
                    "UNIT_EXITED_VEHICLE", "UNIT_PET", "PLAYER_ROLES_ASSIGNED", "UNIT_FLAGS",
                    "UNIT_OTHER_PARTY_CHANGED", "INSTANCE_GROUP_SIZE_CHANGED", "UNIT_THREAT_SITUATION_UPDATE",
                    "UNIT_THREAT_LIST_UPDATE", "UNIT_IN_RANGE_UPDATE", "UNIT_DISPLAYPOWER", "UNIT_MAXHEALTH",
                    "PLAYER_REGEN_DISABLED", "ZONE_CHANGED_NEW_AREA"}) do
    pcall(ev.RegisterEvent, ev, e)
end

local function drifted(obj, e, inCombat)
    if (e.skipUntil and GetTime() < e.skipUntil) or (inCombat and e.ooc) then
        return false
    end
    local ok, bad = pcall(function()
        if e.w then
            local w = obj:GetWidth()
            if issecretvalue and issecretvalue(w) then
                return "secret"
            end
            if math.abs(w - e.w) > 0.5 then
                return true
            end
        end
        if e.p then
            local pt, rel, _, px, py = obj:GetPoint(1)
            if issecretvalue and (issecretvalue(pt) or issecretvalue(rel) or issecretvalue(px) or issecretvalue(py)) then
                return "secret"
            end
            if pt ~= e.p[1] or (e.p[2] and rel ~= e.p[2]) then
                return true
            end
            if math.abs((px or 0) - e.p[4]) > 0.5 or math.abs((py or 0) - e.p[5]) > 0.5 then
                return true
            end
        end
        return false
    end)
    if not ok then
        return false
    end
    return bad
end

local watchdog = CreateFrame("Frame")
local elapsedSince, ticks = 0, 0
watchdog:SetScript("OnUpdate", function(_, elapsed)
    elapsedSince = elapsedSince + elapsed
    if elapsedSince < 0.5 then
        return
    end
    elapsedSince = 0
    ticks = ticks + 1
    if not db or busy or queued then
        return
    end
    local inCombat = InCombatLockdown()
    local found, secret = false, false
    for obj, e in pairs(tracked) do
        local bad = drifted(obj, e, inCombat)
        if bad == true then
            found = true
            if not inCombat then
                e.miss = (e.miss or 0) + 1
                if e.miss >= 5 then
                    e.miss = 0
                    e.skipUntil = GetTime() + 5
                end
            end
        elseif bad == "secret" then
            secret = true
        else
            e.miss = 0
        end
    end
    if found then
        pcall(applyFonts)
        applyWidth("watchdog drift")
    elseif secret and not inCombat and ticks % 2 == 0 then
        applyWidth("watchdog secret")
    end
end)

local panel = CreateFrame("Frame")
panel.name = "Party Frames Enhanced"
local controls, refreshing = {}, false

local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", 16, -16)
title:SetText("Party Frames Enhanced")
local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
sub:SetText("Changes apply instantly. Width changes made in combat apply once combat ends.")

local function slider(key, label, minV, maxV, x, y)
    local s = CreateFrame("Slider", nil, panel, "BackdropTemplate")
    s:SetOrientation("HORIZONTAL")
    s:SetSize(220, 17)
    s:SetPoint("TOPLEFT", x, y)
    s:SetBackdrop({
        bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
        edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
        tile = true,
        tileSize = 8,
        edgeSize = 8,
        insets = {
            left = 3,
            right = 3,
            top = 6,
            bottom = 6
        }
    })
    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(1)
    s:SetObeyStepOnDrag(true)

    local text = s:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    text:SetPoint("BOTTOMLEFT", s, "TOPLEFT", 0, 4)
    text:SetText(label)
    local value = s:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    value:SetPoint("BOTTOMRIGHT", s, "TOPRIGHT", 0, 4)
    local lo = s:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    lo:SetPoint("TOPLEFT", s, "BOTTOMLEFT", 0, -2)
    lo:SetText(minV)
    local hi = s:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hi:SetPoint("TOPRIGHT", s, "BOTTOMRIGHT", 0, -2)
    hi:SetText(maxV)

    s:SetScript("OnValueChanged", function(self, v)
        v = math.floor(v + 0.5)
        value:SetText(v)
        if refreshing or not db or db[key] == v then
            return
        end
        db[key] = v
        apply()
    end)
    s.refresh = function()
        s:SetValue(db[key]);
        value:SetText(db[key])
    end
    controls[#controls + 1] = s
end

local function checkbox(key, label, x, y)
    local c = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    c:SetPoint("TOPLEFT", x, y)
    local text = c.Text or c.text or c:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    text:ClearAllPoints()
    text:SetPoint("LEFT", c, "RIGHT", 2, 1)
    text:SetFontObject("GameFontHighlight")
    text:SetText(label)
    c:SetScript("OnClick", function(self)
        if not db then
            return
        end
        db[key] = self:GetChecked() and true or false
        apply()
    end)
    c.refresh = function()
        c:SetChecked(db[key])
    end
    controls[#controls + 1] = c
end

local function header(label, x, y)
    local h = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    h:SetPoint("TOP", panel, "TOPLEFT", x + 110, y)
    h:SetText(label)
    local line = panel:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 0.82, 0, 0.35)
    line:SetSize(220, 1)
    line:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y - h:GetStringHeight() - 3)
end

local function column(x, items)
    local y, first = -64, true
    for _, it in ipairs(items) do
        if it[1] == "header" then
            if not first then
                y = y - 12
            end
            header(it[2], x, y)
            y = y - 52
        elseif it[1] == "slider" then
            slider(it[2], it[3], it[4], it[5], x, y)
            y = y - 60
        else
            checkbox(it[2], it[3], x - 4, y + 12)
            y = y - 26
        end
        first = false
    end
    return y
end

local leftEnd = column(20, {{"header", "Frame"}, {"slider", "width", "Frame width", 1, 150},
                            {"slider", "leaderx", "Leader crown: X offset", -50, 50},
                            {"slider", "leadery", "Leader crown: Y offset", -30, 30}, {"header", "Bars"},
                            {"slider", "left", "Extend left:", 0, 30}, {"slider", "right", "Extend right:", 0, 30},
                            {"slider", "mana", "Mana bar offset", -10, 10}})
local rightEnd = column(320,
    {{"header", "Text"}, {"slider", "name", "Name scale:", 5, 20}, {"slider", "bars", "Health/Mana scale:", 5, 20},
     {"header", "Name"}, {"check", "firstname", "Hide surname"}, {"check", "center", "Centre name"}})

local function refreshPanel()
    if not db then
        return
    end
    refreshing = true
    for _, c in ipairs(controls) do
        c.refresh()
    end
    refreshing = false
end
panel:SetScript("OnShow", refreshPanel)

local resetBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
resetBtn:SetSize(140, 24)
resetBtn:SetPoint("TOPLEFT", 16, math.min(leftEnd, rightEnd) - 16)
resetBtn:SetText("Reset to defaults")
resetBtn:SetScript("OnClick", function()
    for k, v in pairs(defaults) do
        db[k] = v
    end
    apply()
    refreshPanel()
end)

local settingsCategory
if Settings and Settings.RegisterCanvasLayoutCategory then
    settingsCategory = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(settingsCategory)
elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
end

local function openSettings()
    if settingsCategory and Settings.OpenToCategory then
        Settings.OpenToCategory(settingsCategory.GetID and settingsCategory:GetID() or settingsCategory.ID)
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end

local function say(m)
    print("|cff33ff99Party Frames Enhanced|r: " .. m)
end

SLASH_PARTYFRAMESENHANCED1 = "/pfe"
SlashCmdList.PARTYFRAMESENHANCED = function(msg)
    if not db then
        return
    end
    local key, val, val2 = msg:lower():match("^(%S*)%s*(-?%d*)%s*(-?%d*)$")
    val, val2 = tonumber(val), tonumber(val2)
    if (key == "name" or key == "bars") and val and val >= 5 and val <= 20 then
        db[key] = val
        apply()
        say(("%s set to %d"):format(key == "name" and "Name scale" or "Health/Mana scale", val))
    elseif key == "width" and val and val >= 1 and val <= 150 then
        db.width = val
        apply()
        say(("Frame width set to %d%s"):format(val, InCombatLockdown() and " (applies after combat)" or ""))
    elseif (key == "left" or key == "right") and val and val <= 30 then
        db[key] = val
        apply()
        say(("Extend %s set to %d"):format(key, val))
    elseif key == "mana" and val and val >= -10 and val <= 10 then
        db.mana = val
        apply()
        say(("Mana bar offset set to %d"):format(val))
    elseif key == "leader" and val then
        db.leaderx, db.leadery = val, val2 or db.leadery
        apply()
        say(("Leader crown offset set to X %d, Y %d"):format(db.leaderx, db.leadery))
    elseif key == "first" then
        db.firstname = not db.firstname
        apply()
        say("Hide surname: " .. (db.firstname and "On" or "Off"))
    elseif key == "center" or key == "centre" then
        db.center = not db.center
        apply()
        say("Centre name: " .. (db.center and "On" or "Off"))
    elseif key == "reset" then
        for k, v in pairs(defaults) do
            db[k] = v
        end
        apply()
        refreshPanel()
        say("Reset to defaults. /reload to fully restore.")
    elseif key == "" or key == "config" or key == "options" then
        openSettings()
    else
        say(
            "Usage: /pfe (opens settings), /pfe name <5-20>, /pfe bars <5-20>, /pfe width <1-150>, /pfe left <0-30>, /pfe right <0-30>, /pfe mana <-10..10>, /pfe leader <x> [y], /pfe first, /pfe center, /pfe reset")
        say(
            ("Current: Name scale %d, Health/Mana scale %d, Frame width %d, Extend left %d, Extend right %d, Mana bar offset %d, Leader crown X %d, Y %d"):format(
                db.name, db.bars, db.width, db.left, db.right, db.mana, db.leaderx, db.leadery))
    end
    if panel:IsShown() then
        refreshPanel()
    end
end
