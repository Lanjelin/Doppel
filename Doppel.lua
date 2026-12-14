-- Doppel: shared, named profiles for settings that are stored per character.
--
-- DoppelDB = {
--   profiles = { [name] = { rev=n, savedAt=, savedBy=, sel={[key]=bool}, data={[key]=payload} } },
--   chars    = { ["Name-Realm"] = { profile=name, autoApply=bool, appliedProfile=, appliedRev=, sel={[key]=bool} } },
-- }
-- Keys: built-ins (options, nameplates, actionbars, keybinds, macros, editmode) and "addon:<AddOnName>".
local ADDON = ...
local PREFIX = "|cff66ccffDoppel|r: "
local function say(msg) print(PREFIX .. tostring(msg)) end

local function realmName()
    local r = (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName() or ""
    if r == "" then r = GetCVar("realmName") or "" end
    if r == "" then local g = UnitGUID("player"); r = g and g:match("%-(%x+)$") or "?" end
    return r
end
local function charKey() return UnitName("player") .. "-" .. realmName() end

-- Forever reports no realm name, so keys end in a GUID fragment (e.g. "Thili-00DA7A08"). Hide that when showing names.
local function displayName(key)
    if type(key) ~= "string" then return key end
    local name, suffix = key:match("^(.-)%-([0-9A-F]+)$")
    if name and #suffix >= 6 and suffix:find("%d") then return name end
    return key
end
local function classToken() return select(2, UnitClass("player")) end
local function inCombat() return InCombatLockdown() end

------------------------------------------------------------------------
-- Table helpers
------------------------------------------------------------------------
local function deepcopy(src, active)
    local t = type(src)
    if t == "function" or t == "userdata" or t == "thread" then return nil end
    if t ~= "table" then return src end
    active = active or {}
    if active[src] then return nil end -- cycle: SavedVariables cannot store it
    active[src] = true
    local dst = {}
    for k, v in pairs(src) do
        local kt = type(k)
        if kt == "string" or kt == "number" or kt == "boolean" then dst[k] = deepcopy(v, active) end
    end
    active[src] = nil
    return dst
end

local function replaceInPlace(dst, src)
    for k in pairs(dst) do dst[k] = nil end
    for k, v in pairs(src) do dst[k] = deepcopy(v) end
end

local function countKeys(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

local function deepEqual(a, b)
    if a == b then return true end
    if type(a) ~= type(b) then return false end
    if type(a) == "number" then return math.abs(a - b) < 1e-6 end
    if type(a) ~= "table" then return false end
    for k, v in pairs(a) do if not deepEqual(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

------------------------------------------------------------------------
-- CVar helpers
------------------------------------------------------------------------
local function cvarInfo(name)
    local fn = (C_CVar and C_CVar.GetCVarInfo) or GetCVarInfo
    if not fn then return end
    local ok, value, default, acct, char, locked, secure, ro = pcall(fn, name)
    if not ok then return end
    return value, default, acct, char, locked, secure, ro
end

local SKIP_CATEGORY = {}
do
    local c = Enum and Enum.ConsoleCategory
    if c then
        for _, k in ipairs({ "Graphics", "Net", "Gm", "Reveal", "Console" }) do
            if c[k] then SKIP_CATEGORY[c[k]] = true end
        end
    end
end

-- Machine/account specific, never synced.
local SKIP_CVAR = {
    "^gx", "^Sound_Output", "^Sound_Input", "^audioDevice", "^voice", "^VoiceChat",
    "^textLocale", "^audioLocale", "^portal", "^realm", "^lastCharacter", "^account",
    "^hardwareCursor", "^screenshot", "^checkAddonVersion", "^lastVoiceSessionCfg",
    "^wowNetwork", "^recentCommunities", "^lastAddonVersion", "^Cinematic", "^movie",
    "^mouseSpeed", "^processAffinity", "^useUiScale$", "^uiScale$", "^lastTalkedTo",
    "^tracked", "^hardTracked", "^collapsed", "Collapsed$", "^closedInfoFrames", "^numReputation", "^numCurrency",
    "^EJ", "^lastSelected", "^minimapTracked", "^minimapZoom", "^cameraSaved", "^GamepadCameraSaved", "^flaggedTutorials",
    "^performed", "^lfgSelected", "Tutorial", "^petJournal", "^toyBox", "^reputations", "^minimapShapeshift", "^playerIdentity",
    "^playerColor", "^perks", "^auctionHouse", "^closedInfoFramesAccountWide",
}
-- Synced even when stored client-side.
local RESOURCE_PATTERNS = { "^nameplateShowSelf", "^nameplatePersonal", "^personalResource", "^nameplateResource", "^nameplateSelf" }
-- Read by name with GetCVar: the console command list is not reliable on this client.
local CV = {
    resources = { "nameplateShowSelf", "nameplateResourceOnTarget", "nameplatePersonalShowAlways", "nameplatePersonalShowInCombat",
        "nameplatePersonalShowWithTarget", "nameplatePersonalHideDelayAlpha", "nameplatePersonalHideDelaySeconds",
        "nameplatePersonalClickThrough", "nameplateSelfScale", "nameplateSelfAlpha", "nameplateSelfTopInset", "nameplateSelfBottomInset" },
    damagemeter = { "damageMeterEnabled", "damageMeterResetOnNewInstance" },
    cooldown = { "cooldownViewerEnabled" },
    nameplates = { "nameplateShowEnemies", "nameplateShowFriends", "nameplateShowAll", "nameplateMotion", "nameplateMotionSpeed",
        "nameplateMaxDistance", "nameplateTargetBehindMaxDistance", "nameplateMinScale", "nameplateMaxScale", "nameplateSelectedScale",
        "nameplateLargerScale", "nameplateSelectedAlpha", "nameplateMinAlpha", "nameplateMinAlphaDistance", "nameplateMaxAlpha",
        "nameplateMaxAlphaDistance", "nameplateOtherAtBase", "nameplateOtherTopInset", "nameplateOtherBottomInset",
        "nameplateOverlapH", "nameplateOverlapV", "nameplateOccludedAlphaMult", "nameplateShowEnemyMinions", "nameplateShowEnemyMinus",
        "nameplateShowEnemyGuardians", "nameplateShowEnemyTotems", "nameplateShowEnemyPets", "nameplateShowFriendlyNPCs",
        "nameplateShowFriendlyMinions", "nameplateShowFriendlyGuardians", "nameplateShowFriendlyTotems", "nameplateShowFriendlyPets",
        "nameplateShowDebuffsOnFriendly", "nameplateTargetRadialPosition", "NamePlateHorizontalScale", "NamePlateVerticalScale",
        "nameplateClassResourceTopInset", "ShowClassColorInNameplate", "ShowClassColorInFriendlyNameplate" },
    options = { "enableMultiActionBars", "showQuestLevel", "showTargetOfTarget", "statusText", "statusTextDisplay",
        "raidFramesDisplayClassColor", "raidFramesDisplayPowerBars", "raidFramesDisplayOnlyDispellableDebuffs",
        "raidFramesHealthText", "raidFramesDisplayAggroHighlight", "raidFramesDisplayBorder", "raidFramesDisplayIncomingHeals",
        "questPOI", "autoLootDefault", "lockActionBars", "alwaysShowActionBars", "countdownForCooldowns", "showSwingTimer",
        "floatingCombatTextCombatDamage", "floatingCombatTextCombatHealing", "enableFloatingCombatText", "ActionButtonUseKeyDown",
        "SoftTargetInteract", "SoftTargetEnemy", "SoftTargetFriend", "autoSelfCast", "UnitNamePlayerGuild", "UnitNameOwn" },
}
local function matchAny(name, patterns)
    for _, p in ipairs(patterns) do if name:find(p) then return true end end
end

local function listCVars()
    local out = {}
    local cmds = C_Console and C_Console.GetAllCommands and C_Console.GetAllCommands() or {}
    for _, c in ipairs(cmds) do
        if c.commandType == Enum.ConsoleCommandType.Cvar
            and not SKIP_CATEGORY[c.category] and not matchAny(c.command, SKIP_CVAR) then
            out[#out + 1] = c.command
        end
    end
    return out
end

local function isNameplate(n) return n:lower():find("^nameplate") ~= nil end

-- Settings that only take full effect after a UI reload. Everything else applies live.
local RELOAD_CVARS = { enableMultiActionBars = true, damageMeterEnabled = true, cooldownViewerEnabled = true }
local reloadNeeded = false -- set by apply functions when a real change needs a reload

local function applyCVars(t)
    local n = 0
    for name, value in pairs(t) do
        if GetCVar(name) ~= value and pcall(SetCVar, name, value) then
            n = n + 1
            if RELOAD_CVARS[name] then reloadNeeded = true end
        end
    end
    return n
end

------------------------------------------------------------------------
-- Built-in categories. capture(existing) -> payload, count. apply(payload) -> count, notes
------------------------------------------------------------------------
local Categories = {}
local builtinOrder = { "options", "nameplates", "resources", "cooldownmanager", "damagemeter", "actionbars", "keybinds", "macros", "editmode", "chat", "framepos", "addons" }

local function gather(names, patterns, exclude, extraEnumerated)
    local set = {}
    for _, n in ipairs(names) do set[n] = true end
    if patterns or extraEnumerated then
        for _, n in ipairs(listCVars()) do
            if (patterns and matchAny(n, patterns)) then set[n] = true
            elseif extraEnumerated and extraEnumerated(n) then set[n] = true end
        end
    end
    local t, n = {}, 0
    for name in pairs(set) do
        if not (exclude and exclude(name)) and not matchAny(name, SKIP_CVAR) then
            local v = GetCVar(name)
            if v ~= nil then t[name] = v; n = n + 1 end
        end
    end
    return t, n
end

local function isResourceCVar(n) return matchAny(n, RESOURCE_PATTERNS) end
local function isSpecialCVar(n) return isNameplate(n) or n:find("^cooldownViewer") or n:find("^damageMeter") end

Categories.options = {
    label = "Game options (action bar toggles, raid frames, misc)",
    capture = function()
        return gather(CV.options, nil, isSpecialCVar, function(n)
            if isSpecialCVar(n) then return false end
            local value, _, acct, char, locked, secure, ro = cvarInfo(n)
            return value ~= nil and char and not acct and not locked and not secure and not ro
        end)
    end,
    apply = applyCVars,
}

Categories.nameplates = {
    label = "Nameplates",
    capture = function()
        return gather(CV.nameplates, { "^[Nn]ame[Pp]late" }, function(n) return isResourceCVar(n) end)
    end,
    apply = applyCVars,
}

-- Action bars (stored per class so one shared profile works for every class)
local SLOTS = {}
for i = 1, 120 do SLOTS[#SLOTS + 1] = i end
for i = 145, 180 do SLOTS[#SLOTS + 1] = i end

local function findMountDisplayIndex(mountID)
    if not (C_MountJournal and C_MountJournal.GetNumDisplayedMounts) then return end
    for i = 1, C_MountJournal.GetNumDisplayedMounts() do
        local _, _, _, _, _, _, _, _, _, _, _, id = C_MountJournal.GetDisplayedMountInfo(i)
        if id == mountID then return i end
    end
end

Categories.actionbars = {
    label = "Action bars (per class)",
    capture = function(existing)
        local t, n = {}, 0
        for _, slot in ipairs(SLOTS) do
            local kind, id, sub = GetActionInfo(slot)
            if kind then
                local e = { kind = kind, id = id, sub = sub }
                if kind == "macro" then e.name = (GetMacroInfo(id))
                elseif kind == "equipmentset" then e.name = id end
                t[slot] = e; n = n + 1
            end
        end
        local payload = existing or {}
        payload[classToken()] = t
        return payload, n
    end,
    apply = function(payload)
        local t = payload[classToken()]
        if not t then return 0, { "no bars saved for " .. classToken() } end
        if inCombat() then return 0, { "in combat" } end
        local placed, missing = 0, {}
        ClearCursor()
        for _, slot in ipairs(SLOTS) do
            local e = t[slot]
            if not e then
                if GetActionInfo(slot) then PickupAction(slot); ClearCursor() end
            else
                ClearCursor()
                local ok = false
                if e.kind == "spell" then
                    if IsPlayerSpell(e.id) or (IsSpellKnown and IsSpellKnown(e.id)) then
                        (C_Spell and C_Spell.PickupSpell or PickupSpell)(e.id); ok = true
                    end
                elseif e.kind == "item" then
                    (C_Item and C_Item.PickupItem or PickupItem)(e.id); ok = true
                elseif e.kind == "macro" then
                    local idx = e.name and GetMacroIndexByName(e.name) or 0
                    if idx > 0 then PickupMacro(idx); ok = true end
                elseif e.kind == "summonmount" then
                    local i = findMountDisplayIndex(e.id)
                    if i then C_MountJournal.Pickup(i); ok = true end
                elseif e.kind == "summonpet" then
                    C_PetJournal.PickupPet(e.id); ok = true
                elseif e.kind == "equipmentset" then
                    local sid = C_EquipmentSet and C_EquipmentSet.GetEquipmentSetID(e.name)
                    if sid then C_EquipmentSet.PickupEquipmentSet(sid); ok = true end
                end
                if ok and GetCursorInfo() then PlaceAction(slot); placed = placed + 1
                else missing[#missing + 1] = ("slot %d (%s %s)"):format(slot, e.kind, tostring(e.name or e.id)) end
                ClearCursor()
            end
        end
        return placed, missing
    end,
}

-- Keybinds: general bindings are shared, spell/macro/item bindings are per class
local function isClassCommand(cmd) return cmd:find("^SPELL ") or cmd:find("^MACRO ") or cmd:find("^ITEM ") or cmd:find("^CLICK ") end

Categories.keybinds = {
    label = "Keybindings (spell/macro binds per class)",
    capture = function(existing)
        local payload = existing or {}
        payload.class = payload.class or {}
        local general, cls, n = {}, {}, 0
        for i = 1, GetNumBindings() do
            local command, _, k1, k2, k3 = GetBinding(i)
            if command and not command:find("^HEADER_") and (k1 or k2) then
                (isClassCommand(command) and cls or general)[command] = { k1, k2, k3 }; n = n + 1
            end
        end
        payload.general = general
        payload.class[classToken()] = cls
        return payload, n
    end,
    apply = function(payload)
        if inCombat() then return 0, { "in combat" } end
        local set = {}
        for c, k in pairs(payload.general or {}) do set[c] = k end
        for c, k in pairs((payload.class or {})[classToken()] or {}) do set[c] = k end
        for i = 1, GetNumBindings() do
            local command, _, k1, k2, k3 = GetBinding(i)
            if command and set[command] then
                for _, k in ipairs({ k1 or false, k2 or false, k3 or false }) do if k then SetBinding(k) end end
            end
        end
        local n = 0
        for command, keys in pairs(set) do
            for _, k in pairs(keys) do if k and SetBinding(k, command) then n = n + 1 end end
        end
        SaveBindings(GetCurrentBindingSet())
        return n
    end,
}

Categories.macros = {
    label = "Character macros",
    capture = function()
        local t, n = {}, 0
        local _, numChar = GetNumMacros()
        for i = 121, 120 + numChar do
            local name, icon, body = GetMacroInfo(i)
            if name then t[#t + 1] = { name = name, icon = icon, body = body }; n = n + 1 end
        end
        return t, n
    end,
    apply = function(t)
        if inCombat() then return 0, { "in combat" } end
        local n, fail = 0, {}
        for _, m in ipairs(t) do
            local idx = GetMacroIndexByName(m.name)
            local ok
            if idx and idx > 0 then ok = pcall(EditMacro, idx, m.name, m.icon, m.body)
            else ok = pcall(CreateMacro, m.name, m.icon, m.body, true) end
            if ok then n = n + 1 else fail[#fail + 1] = m.name end
        end
        return n, fail
    end,
}

local function editModeLayouts()
    if not (C_EditMode and C_EditMode.GetLayouts) then return end
    local info = C_EditMode.GetLayouts()
    local list = {}
    if EditModePresetLayoutManager and EditModePresetLayoutManager.GetCopyOfPresetLayouts then
        for _, l in ipairs(EditModePresetLayoutManager:GetCopyOfPresetLayouts()) do list[#list + 1] = l end
    end
    for _, l in ipairs(info.layouts or {}) do list[#list + 1] = l end
    return list, info.activeLayout
end

Categories.editmode = {
    label = "Edit Mode: switch to saved layout",
    capture = function()
        local list, active = editModeLayouts()
        if not list or not list[active] then return nil, 0 end
        return { name = list[active].layoutName }, 1
    end,
    apply = function(t)
        if inCombat() then return 0, { "in combat" } end
        local list = editModeLayouts()
        if not list then return 0, { "Edit Mode API unavailable" } end
        local _, active = editModeLayouts()
        for i, l in ipairs(list) do
            if l.layoutName == t.name then
                if active == i then return 0, { "already active" } end
                C_EditMode.SetActiveLayout(i); return 1
            end
        end
        return 0, { "layout '" .. tostring(t.name) .. "' not found" }
    end,
}

------------------------------------------------------------------------
-- Blizzard Cooldown Manager, resources, damage meter (WoW built-ins only)
------------------------------------------------------------------------
local function specKey()
    local i = GetSpecialization and GetSpecialization()
    local id = i and GetSpecializationInfo(i)
    return classToken() .. "-" .. tostring(id or 0)
end

Categories.cooldownmanager = {
    label = "Cooldown Manager (layout per spec + settings)",
    capture = function(existing)
        local payload = existing or {}
        payload.cvars = gather(CV.cooldown, { "^cooldownViewer" })
        payload.layouts = payload.layouts or {}
        local n = countKeys(payload.cvars)
        if C_CooldownViewer and C_CooldownViewer.GetLayoutData then
            local ok, data = pcall(C_CooldownViewer.GetLayoutData)
            if ok and data then payload.layouts[specKey()] = data; n = n + 1 end
        end
        return payload, n
    end,
    apply = function(payload)
        local n = applyCVars(payload.cvars or {})
        local notes = {}
        local data = (payload.layouts or {})[specKey()]
        if data and C_CooldownViewer and C_CooldownViewer.SetLayoutData then
            if pcall(C_CooldownViewer.SetLayoutData, data) then n = n + 1
            else notes[#notes + 1] = "layout rejected by the game" end
        elseif not data then notes[#notes + 1] = "no layout saved for " .. specKey() end
        return n, notes
    end,
}

Categories.resources = {
    label = "Resources (personal resource display, class resource bars)",
    capture = function() return gather(CV.resources, RESOURCE_PATTERNS) end,
    apply = applyCVars,
}

Categories.damagemeter = {
    label = "Damage Meter (windows)",
    capture = function()
        local v = _G.DamageMeterPerCharacterSettings
        local payload = { settings = type(v) == "table" and deepcopy(v) or nil, cvars = gather(CV.damagemeter, { "^damageMeter" }) }
        return payload, countKeys(payload.cvars) + (payload.settings and 1 or 0)
    end,
    apply = function(payload)
        local n = applyCVars(payload.cvars or {})
        local v = _G.DamageMeterPerCharacterSettings
        if payload.settings and not (type(v) == "table" and deepEqual(v, payload.settings)) then
            if type(v) == "table" then replaceInPlace(v, payload.settings) else _G.DamageMeterPerCharacterSettings = deepcopy(payload.settings) end
            n = n + 1
            reloadNeeded = true
        end
        return n
    end,
}


-- Chat windows: tabs, names, message types, channels, colours, size/position, dock order
local function chatMessages(i, frame)
    if GetChatWindowMessageTypes then return { GetChatWindowMessageTypes(i) } end
    local t = {}
    for _, g in ipairs(frame.messageTypeList or {}) do t[#t + 1] = g end
    return t
end
local function chatChannels(i, frame)
    local t = {}
    if GetChatWindowChannels then
        local v = { GetChatWindowChannels(i) }
        for k = 1, #v, 2 do t[#t + 1] = v[k] end
    else
        for _, name in ipairs(frame.channelList or {}) do t[#t + 1] = name end
    end
    return t
end

Categories.chat = {
    label = "Chat windows (tabs, channels, message types, layout)",
    capture = function()
        local t, n = { windows = {}, colors = {}, dock = {} }, 0
        for i = 1, NUM_CHAT_WINDOWS or 10 do
            local frame = _G["ChatFrame" .. i]
            if frame then
                local okInfo, name, size, r, g, b, a, shown, locked, docked, uninteractable = pcall(GetChatWindowInfo, i)
                if okInfo and name and name ~= "" and (shown or docked) then
                    local w = { id = i, name = name, size = size, r = r, g = g, b = b, a = a, shown = shown,
                        locked = locked, docked = docked, uninteractable = uninteractable }
                    w.messages = chatMessages(i, frame)
                    w.channels = chatChannels(i, frame)
                    w.width, w.height = frame:GetSize()
                    if not docked or i == 1 then
                        local point, rel, relPoint, x, y = frame:GetPoint()
                        local relName = rel and rel.GetName and rel:GetName() or "UIParent"
                        w.point, w.rel, w.relPoint, w.x, w.y = point, relName, relPoint, x, y
                    end
                    t.windows[#t.windows + 1] = w; n = n + 1
                end
            end
        end
        local dockList = GENERAL_CHAT_DOCK and GENERAL_CHAT_DOCK.DOCKED_CHAT_FRAMES
        if dockList then for _, f in ipairs(dockList) do t.dock[#t.dock + 1] = f:GetID() end end
        for k, v in pairs(ChatTypeInfo or {}) do
            if type(v) == "table" and v.r then t.colors[k] = { v.r, v.g, v.b } end
        end
        return t, n
    end,
    apply = function(t)
        if inCombat() then return 0, { "in combat" } end
        local n, notes = 0, {}
        local function inUse(i)
            local name, _, _, _, _, _, shown, _, docked = GetChatWindowInfo(i)
            return name and name ~= "" and (shown or docked)
        end
        local claimed, frames = {}, {}
        for _, w in ipairs(t.windows or {}) do
            local ok, err = pcall(function()
                local frame
                if w.id <= 2 or inUse(w.id) then frame = _G["ChatFrame" .. w.id]
                else frame = FCF_OpenNewWindow(w.name, true) end
                if not frame then error("could not open window '" .. tostring(w.name) .. "'") end
                claimed[frame:GetID()] = true
                frames[w.id] = frame
                FCF_SetWindowName(frame, w.name)
                if w.size then FCF_SetChatWindowFontSize(nil, frame, w.size) end
                if w.r then FCF_SetWindowColor(frame, w.r, w.g, w.b) end
                if w.a then FCF_SetWindowAlpha(frame, w.a) end
                FCF_SetLocked(frame, w.locked and true or false)
                if FCF_SetUninteractable then FCF_SetUninteractable(frame, w.uninteractable and true or false) end
                if w.id ~= 2 then -- combat log keeps its own filters
                    ChatFrame_RemoveAllMessageGroups(frame)
                    for _, g in ipairs(w.messages or {}) do ChatFrame_AddMessageGroup(frame, g) end
                    ChatFrame_RemoveAllChannels(frame)
                    for _, name in ipairs(w.channels or {}) do pcall(ChatFrame_AddChannel, frame, name) end
                end
            end)
            if ok then n = n + 1 else notes[#notes + 1] = tostring(err) end
        end
        -- close extra windows that are not in the profile (never the first two)
        for i = 3, NUM_CHAT_WINDOWS or 10 do
            if inUse(i) and not claimed[i] then pcall(FCF_Close, _G["ChatFrame" .. i]) end
        end
        -- docking, then position/size (never for ChatFrame1 or Edit Mode managed frames: their layout owns them)
        for _, w in ipairs(t.windows or {}) do
            local frame = frames[w.id]
            if frame then
                pcall(function()
                    if w.id ~= 1 then
                        if w.docked and not frame.isDocked then
                            FCF_DockFrame(frame, #GENERAL_CHAT_DOCK.DOCKED_CHAT_FRAMES + 1, true)
                        elseif not w.docked and frame.isDocked then
                            FCF_UnDockFrame(frame)
                        end
                    end
                    local managed = (w.id == 1) or frame.system ~= nil
                    if not managed and not w.docked then
                        if w.width and w.height then frame:SetSize(w.width, w.height) end
                        if w.point then
                            frame:ClearAllPoints()
                            frame:SetPoint(w.point, _G[w.rel or "UIParent"] or UIParent, w.relPoint or w.point, w.x or 0, w.y or 0)
                        end
                        FCF_SavePositionAndDimensions(frame)
                    end
                end)
            end
        end
        for k, c in pairs(t.colors or {}) do pcall(ChangeChatColor, k, c[1], c[2], c[3]) end
        if FCF_DockUpdate then pcall(FCF_DockUpdate) end
        pcall(FCF_SelectDockFrame, ChatFrame1)
        -- safety: the main chat window must not stay hidden after an apply
        local main = ChatFrame1
        for _, w in ipairs(t.windows or {}) do
            if w.id == 1 and w.shown and main and main.IsShown and not main:IsShown() then pcall(main.Show, main) end
        end
        return n, notes
    end,
}


-- Addon frame positions: every named frame the client already tracks as user-placed
-- (the same set the game keeps in layout-local.txt). No per-addon code.
local FRAME_SKIP = { "^ChatFrame", "^Doppel", "^Minimap", "^GameMenu", "^EditMode", "^Settings", "^Cooldown" }

local isSecret = issecretvalue or function() return false end

-- Call a frame method safely; returns nil if it errors or the value is a protected "secret" value.
local function val(f, method, ...)
    local fn = f[method]
    if type(fn) ~= "function" then return nil end
    local ok, a = pcall(fn, f, ...)
    if not ok or isSecret(a) then return nil end
    return a
end

local function placedFrames()
    local list = {}
    for name, f in pairs(_G) do
        if type(name) == "string" and type(f) == "table" and not matchAny(name, FRAME_SKIP) then
            local okType, looksLikeFrame = pcall(function()
                return type(f.GetObjectType) == "function" and type(f.IsUserPlaced) == "function"
            end)
            if okType and looksLikeFrame and val(f, "IsForbidden") ~= true
                and val(f, "IsUserPlaced") == true and val(f, "GetName") == name
                and f.system == nil and (val(f, "GetNumPoints") or 0) > 0 then
                list[#list + 1] = name
            end
        end
    end
    table.sort(list)
    return list
end

-- Snapshot one frame; returns nil if any value is secret/unavailable.
local function snapshotFrame(f)
    local ok, e = pcall(function()
        local snap = { points = {}, scale = val(f, "GetScale") }
        for i = 1, val(f, "GetNumPoints") or 0 do
            local point, rel, relPoint, x, y = f:GetPoint(i)
            if isSecret(point) or isSecret(rel) or isSecret(relPoint) or isSecret(x) or isSecret(y) then return nil end
            local relName = "UIParent"
            if rel ~= nil then
                relName = val(rel, "GetName")
                if not relName then return nil end
            end
            snap.points[#snap.points + 1] = { point, relName, relPoint, x, y }
        end
        if #snap.points == 0 then return nil end
        if val(f, "IsResizable") == true then
            local w, h = f:GetSize()
            if not isSecret(w) and not isSecret(h) then snap.w, snap.h = w, h end
        end
        return snap
    end)
    return ok and e or nil
end

Categories.framepos = {
    label = "Addon frame positions",
    capture = function()
        local t, n = {}, 0
        for _, name in ipairs(placedFrames()) do
            local snap = snapshotFrame(_G[name])
            if snap then t[name] = snap; n = n + 1 end
        end
        return t, n
    end,
    apply = function(t)
        local n, notes = 0, {}
        local missing, deferred = 0, 0
        for name, e in pairs(t) do
            local f = _G[name]
            if not f or type(f.SetPoint) ~= "function" then missing = missing + 1
            elseif inCombat() and (val(f, "IsProtected") ~= false) then deferred = deferred + 1
            else
                local ok = pcall(function()
                    f:ClearAllPoints()
                    for _, p in ipairs(e.points) do
                        local rel = _G[p[2]] or UIParent
                        f:SetPoint(p[1], rel, p[3], p[4], p[5])
                    end
                    if e.scale and f.SetScale then f:SetScale(e.scale) end
                    if e.w and e.h and f.IsResizable and f:IsResizable() then f:SetSize(e.w, e.h) end
                    if f.SetUserPlaced then f:SetUserPlaced(true) end
                end)
                if ok then n = n + 1 end
            end
        end
        if missing > 0 then notes[#notes + 1] = missing .. " frames not found (addon not loaded or not installed here)" end
        if deferred > 0 then notes[#notes + 1] = deferred .. " protected frames skipped in combat" end
        return n, notes
    end,
}

-- Addon enable/disable list for this character (optional; off by default)
local addonChar
local function addonState(name, ch)
    local ok, s = pcall(C_AddOns.GetAddOnEnableState, name, ch)
    if ok and s ~= nil then return s end
end
local function pickAddonChar()
    if addonChar ~= nil then return addonChar end
    for _, ch in ipairs({ UnitGUID("player"), UnitName("player"), UnitName("player") .. "-" .. realmName() }) do
        local s = addonState(ADDON, ch)
        if s and s > 0 then addonChar = ch; return ch end
    end
    addonChar = false
    return false
end
local function addonEnabled(name)
    local ch = pickAddonChar()
    local s = addonState(name, ch or nil)
    return s ~= nil and s > 0
end
local function addonExists(name)
    if C_AddOns.DoesAddOnExist then return C_AddOns.DoesAddOnExist(name) end
    return (C_AddOns.GetAddOnInfo(name)) ~= nil
end

Categories.addons = {
    label = "Addons: enabled/disabled list (reload required)",
    capture = function()
        local t, n = {}, 0
        for i = 1, C_AddOns.GetNumAddOns() do
            local name = C_AddOns.GetAddOnInfo(i)
            if name and not name:find("^Blizzard_") and name ~= ADDON then
                t[name] = addonEnabled(name); n = n + 1
            end
        end
        return t, n
    end,
    apply = function(t)
        local n, skipped = 0, 0
        local ch = pickAddonChar() or nil
        for name, want in pairs(t) do
            if name ~= ADDON then
                if not addonExists(name) then skipped = skipped + 1
                elseif addonEnabled(name) ~= want then
                    if want then C_AddOns.EnableAddOn(name, ch) else C_AddOns.DisableAddOn(name, ch) end
                    n = n + 1
                end
            end
        end
        if C_AddOns.SaveAddOns then pcall(C_AddOns.SaveAddOns) end
        if n > 0 then reloadNeeded = true end
        return n, skipped > 0 and { skipped .. " addons not installed here" } or nil
    end,
}

------------------------------------------------------------------------
-- Profile model
------------------------------------------------------------------------
local db
local function profiles() return db.profiles end
local function getProfile(name) return name and db.profiles[name] end
local function myChar()
    local k = charKey()
    db.chars[k] = db.chars[k] or {}
    return db.chars[k]
end

local function sortedProfileNames()
    local names = {}
    for k in pairs(db.profiles) do names[#names + 1] = k end
    table.sort(names, function(a, b) return a:lower() < b:lower() end)
    return names
end

local function defaultSel()
    local sel = {}
    for _, k in ipairs(builtinOrder) do sel[k] = true end
    sel.actionbars = false -- spells differ per class; tick it manually if wanted
    sel.addons = false -- user decides per profile
    sel.framepos = false
    return sel
end

local function createProfile(name, fromName)
    if not name or name == "" then say("Enter a profile name."); return end
    if db.profiles[name] then say("Profile already exists: " .. name); return end
    local src = getProfile(fromName)
    db.profiles[name] = src and {
        rev = 1, savedAt = src.savedAt, savedBy = src.savedBy, sel = deepcopy(src.sel), data = deepcopy(src.data),
    } or { rev = 0, sel = defaultSel(), data = {} }
    return name
end

local function renameProfile(old, new)
    if not getProfile(old) or not new or new == "" or db.profiles[new] then say("Can't rename."); return end
    db.profiles[new] = db.profiles[old]; db.profiles[old] = nil
    for _, c in pairs(db.chars) do
        if c.profile == old then c.profile = new end
        if c.appliedProfile == old then c.appliedProfile = new end
    end
    return new
end

local function deleteProfile(name)
    db.profiles[name] = nil
    for _, c in pairs(db.chars) do
        if c.profile == name then c.profile = nil; c.autoApply = false end
    end
end

local function allKeys()
    local keys = {}
    for _, k in ipairs(builtinOrder) do keys[#keys + 1] = k end
    return keys
end

-- Capture the ticked categories from this character into the profile.
local function saveProfile(name, sel, quiet)
    local p = getProfile(name)
    if not p then say("No such profile: " .. tostring(name)); return end
    local parts = {}
    for _, key in ipairs(allKeys()) do
        if sel[key] then
            local payload, n
            local ok, a, b = pcall(Categories[key].capture, p.data[key])
            if ok then payload, n = a, b else say(Categories[key].label .. ": capture error - " .. tostring(a)) end
            if payload then
                p.data[key] = payload
                parts[#parts + 1] = ("%s:%d"):format(key, n)
            end
        end
    end
    p.sel = deepcopy(sel)
    p.rev = (p.rev or 0) + 1
    p.savedAt = date("%Y-%m-%d %H:%M")
    p.savedBy = charKey()
    local c = myChar()
    if c.profile == name then c.appliedProfile, c.appliedRev = name, p.rev end
    if not quiet then say(("Saved '%s' rev %d (%s)"):format(name, p.rev, table.concat(parts, ", "))) end
end

-- Add or refresh only this character's class data (action bars, Cooldown Manager layout, class keybinds).
-- Shared groups and other classes' data are left exactly as they are.
local function saveClassData(name)
    local p = getProfile(name)
    if not p then say("No such profile: " .. tostring(name)); return end
    local class, spec = classToken(), specKey()
    local done = {}

    local ok, ab = pcall(Categories.actionbars.capture, p.data.actionbars)
    if ok and ab then p.data.actionbars = ab; done[#done + 1] = "action bars" end

    local okk, kb = pcall(Categories.keybinds.capture, deepcopy(p.data.keybinds))
    if okk and kb then
        p.data.keybinds = p.data.keybinds or { general = kb.general, class = {} }
        p.data.keybinds.class = p.data.keybinds.class or {}
        p.data.keybinds.class[class] = kb.class[class]
        done[#done + 1] = "class keybinds"
    end

    local okc, cm = pcall(Categories.cooldownmanager.capture, deepcopy(p.data.cooldownmanager))
    if okc and cm and cm.layouts and cm.layouts[spec] then
        p.data.cooldownmanager = p.data.cooldownmanager or { cvars = cm.cvars, layouts = {} }
        p.data.cooldownmanager.layouts = p.data.cooldownmanager.layouts or {}
        p.data.cooldownmanager.layouts[spec] = cm.layouts[spec]
        done[#done + 1] = "Cooldown Manager layout"
    end

    p.rev = (p.rev or 0) + 1
    p.savedAt = date("%Y-%m-%d %H:%M")
    p.savedBy = charKey()
    say(("Saved %s data into '%s' (%s). Shared settings untouched."):format(class, name, #done > 0 and table.concat(done, ", ") or "nothing captured"))
end

-- Apply the ticked categories. Returns true if a reload is advisable.
local function applyProfile(name, sel, quiet)
    local p = getProfile(name)
    if not p then say("No such profile: " .. tostring(name)); return end
    if inCombat() then say("Can't apply in combat."); return end
    reloadNeeded = false
    for _, key in ipairs(allKeys()) do
        if sel[key] then
            local payload = p.data[key]
            local label = Categories[key].label
            if not payload then
                if not quiet then say(label .. ": not stored in this profile") end
            else
                -- skip groups that already match the saved state: nothing to change, nothing to reload
                local okc, cur = pcall(Categories[key].capture, deepcopy(payload))
                if okc and cur ~= nil and deepEqual(cur, payload) then
                    if not quiet then say(label .. ": already up to date") end
                else
                    local ok, n, notes = pcall(Categories[key].apply, payload)
                    if not ok then say(label .. ": error - " .. tostring(n))
                    elseif not quiet then
                        local extra = (type(notes) == "table" and #notes > 0)
                            and (" |cffff8800(" .. #notes .. " issues: " .. table.concat(notes, "; ", 1, math.min(#notes, 4)) .. ")|r") or ""
                        say(("%s: %d applied%s"):format(label, n or 0, extra))
                    end
                end
            end
        end
    end
    local c = myChar()
    if c.profile == name then c.appliedProfile, c.appliedRev = name, p.rev end
    return reloadNeeded
end

-- Apply a profile and, if anything needs it, reload the UI without further prompts.
local reloadFromPopup = false -- true while ReloadUI is called from our own Reload button

local function loadAndReload(name, sel)
    local needReload = applyProfile(name, sel)
    if needReload then
        say("Loaded. A setting needs a reload, reloading the UI...")
        -- Must run inside the click that confirmed the popup: ReloadUI is blocked after a timer or any
        -- other code path without a hardware event. If it is blocked anyway, ADDON_ACTION_BLOCKED below
        -- shows a Reload button.
        ReloadUI()
    else
        say("Loaded. No reload needed.")
    end
end

StaticPopupDialogs["DOPPEL_RELOAD"] = {
    text = "Doppel changed settings that need a UI reload.\nClick Reload, or type /reload.",
    button1 = "Reload", button2 = "Later", timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function() reloadFromPopup = true; ReloadUI() end,
}

------------------------------------------------------------------------
-- UI: profile list (left), Load / Characters tabs (right)
------------------------------------------------------------------------
local frame
local UI = { rows = {}, charRows = {}, items = {} }
local selectedName, activeTab = nil, "load"

local function fullSel() local s = {} for _, k in ipairs(builtinOrder) do s[k] = true end return s end
local function mySel()
    local c = myChar()
    if not c.sel then c.sel = defaultSel() end
    for _, k in ipairs(builtinOrder) do if c.sel[k] == nil then c.sel[k] = false end end
    return c.sel
end

local GROUPS = {
    { "Layout", {
        { "editmode", "Edit Mode layout", "HUD positions: cast bar, unit frames, minimap, bars. Switches to the saved layout." },
        { "chat", "Chat windows", "Tabs, channels, message types, colours, size and position." } } },
    { "Combat", {
        { "cooldownmanager", "Cooldown Manager", "Layout (per class and spec) and settings." },
        { "damagemeter", "Damage meter", "Built-in damage meter windows and settings." },
        { "resources", "Resource display", "Health/mana resource bar visibility (personal resource display)." },
        { "nameplates", "Nameplates", "Nameplate options: distance, scale, visibility, minions and more." } } },
    { "Controls", {
        { "keybinds", "Keybindings", "General binds are shared; spell and macro binds are stored per class." },
        { "macros", "Character macros", "Created or updated by name." },
        { "actionbars", "Action bar contents", "Spells are per class: only data saved from your own class is loaded." } } },
    { "Game", {
        { "options", "Game options", "Action bar toggles, raid frame options and other per-character settings." } } },
    { "Addons", {
        { "framepos", "Addon frame positions", "Positions of addon windows and buttons the game already remembers per character (layout-local.txt). Works for any addon that makes its frame movable; addons that store their own position may override it." },
        { "addons", "Addon on/off list", "Only which addons are enabled, not their settings. Needs a reload." } } },
}

local MODES = {
    { "off", "Not linked" },
    { "load", "Load at login" },
}
local function modeOf(c, name) if name and c.profile == name and c.autoApply then return "load" end return "off" end
local function modeText(mode) for _, m in ipairs(MODES) do if m[1] == mode then return m[2] end end end
local function setMode(c, name, mode)
    if mode == "off" then
        if c.profile == name then c.autoApply, c.profile = false, nil end
    else
        c.profile, c.autoApply = name, true
    end
end

local function linkedChars(name)
    local list = {}
    for key, c in pairs(db.chars) do if c.profile == name and c.autoApply then list[#list + 1] = key end end
    table.sort(list)
    return list
end

local function coloredName(key, class)
    local shown = displayName(key)
    local col = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if col and col.colorStr then return "|c" .. col.colorStr .. shown .. "|r" end
    return shown
end

local function itemStatus(p, key)
    local d = p.data[key]
    if d == nil then return "|cff777777not saved|r" end
    if key == "actionbars" and d[classToken()] == nil then return "|cffff9944none for your class|r" end
    if key == "cooldownmanager" and not (d.layouts and d.layouts[specKey()]) then return "|cffff9944settings only, no layout for your class|r" end
    if key == "keybinds" and not (d.class and d.class[classToken()]) then return "|cff55dd55shared binds|r |cffff9944(no class binds)|r" end
    return "|cff55dd55saved|r"
end

local function panel(parent)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    f:SetBackdropColor(0.05, 0.05, 0.07, 0.85)
    f:SetBackdropBorderColor(0.28, 0.28, 0.34, 1)
    return f
end

local function button(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, h or 24); b:SetText(text)
    return b
end

StaticPopupDialogs["DOPPEL_RELOAD"] = StaticPopupDialogs["DOPPEL_RELOAD"]

local function askName(kind, text, default)
    StaticPopup_Show("DOPPEL_NAME", text, nil, { kind = kind, default = default })
end

StaticPopupDialogs["DOPPEL_NAME"] = {
    text = "%s", button1 = ACCEPT, button2 = CANCEL, hasEditBox = 1, maxLetters = 40,
    timeout = 0, whileDead = true, hideOnEscape = true,
    OnShow = function(self, data)
        local eb = self.EditBox or self.editBox
        eb:SetText(data and data.default or ""); eb:HighlightText()
    end,
    OnAccept = function(self, data)
        local eb = self.EditBox or self.editBox
        local name = strtrim(eb:GetText())
        local result
        if data.kind == "new" then
            result = createProfile(name)
            if result then saveProfile(result, fullSel()) end
        elseif data.kind == "copy" then result = createProfile(name, selectedName)
        elseif data.kind == "rename" then result = renameProfile(selectedName, name) end
        if result then selectedName = result; UI.refresh() end
    end,
    EditBoxOnEnterPressed = function(self) self:GetParent().button1:Click() end,
}

StaticPopupDialogs["DOPPEL_DELETE"] = {
    text = "Delete profile '%s'? Characters linked to it are unlinked.", button1 = YES, button2 = NO,
    timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(_, data) deleteProfile(data); selectedName = nil; UI.refresh() end,
}

StaticPopupDialogs["DOPPEL_UPDATE"] = {
    text = "Overwrite profile '%s' with everything from this character?\nYou still choose what each character loads.",
    button1 = YES, button2 = NO, timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(_, data) saveProfile(data, fullSel()); UI.refresh() end,
}

StaticPopupDialogs["DOPPEL_LOAD"] = {
    text = "Load %s selected groups from '%s' into this character?\nThe UI only reloads if a changed setting needs it.",
    button1 = "Load", button2 = CANCEL, timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(_, data)
        loadAndReload(data, mySel())
        UI.refresh()
    end,
}

local function openModeMenu(owner, key, c)
    local name = selectedName
    if not name then return end
    local function choose(mode) setMode(c, name, mode); UI.refresh() end
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, function(_, root)
            root:CreateTitle(displayName(key))
            for _, m in ipairs(MODES) do
                root:CreateRadio(m[2], function() return modeOf(c, name) == m[1] end, function() choose(m[1]) end)
            end
        end)
    else
        local idx = 1
        for i, m in ipairs(MODES) do if m[1] == modeOf(c, name) then idx = i end end
        choose(MODES[(idx % #MODES) + 1][1])
    end
end

local function openMoreMenu(owner)
    if not (selectedName and MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateButton("Rename", function() askName("rename", "Rename '" .. selectedName .. "' to:", selectedName) end)
        root:CreateButton("Duplicate", function() askName("copy", "Copy '" .. selectedName .. "' to:", selectedName .. " copy") end)
        root:CreateButton("Save this class only", function() saveClassData(selectedName); UI.refresh() end)
        root:CreateDivider()
        root:CreateButton("|cffff6666Delete|r", function() StaticPopup_Show("DOPPEL_DELETE", selectedName, nil, selectedName) end)
    end)
end

local function setTab(tab)
    activeTab = tab
    UI.loadPane:SetShown(tab == "load")
    UI.charPane:SetShown(tab == "chars")
    if tab == "load" then UI.tabLoad:LockHighlight(); UI.tabChars:UnlockHighlight()
    else UI.tabChars:LockHighlight(); UI.tabLoad:UnlockHighlight() end
end

local function newProfileRow(i)
    local row = CreateFrame("Button", nil, UI.listContent)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 40); row:SetPoint("TOPRIGHT", 0, -(i - 1) * 40); row:SetHeight(38)
    row.bg = row:CreateTexture(nil, "BACKGROUND"); row.bg:SetAllPoints(); row.bg:SetColorTexture(0.2, 0.45, 0.85, 0.35); row.bg:Hide()
    row:SetHighlightTexture("Interface\\Buttons\\WHITE8x8"); row:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.title:SetPoint("TOPLEFT", 8, -6); row.title:SetPoint("RIGHT", -6, 0); row.title:SetJustifyH("LEFT")
    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.sub:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
    row:SetScript("OnClick", function(self) selectedName = self.name; UI.refresh() end)
    UI.rows[i] = row
    return row
end

local function newCharRow(i)
    local row = CreateFrame("Frame", nil, UI.charContent)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 40); row:SetPoint("TOPRIGHT", 0, -(i - 1) * 40); row:SetHeight(38)
    row.bg = row:CreateTexture(nil, "BACKGROUND"); row.bg:SetAllPoints(); row.bg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.04 or 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", 8, -6)
    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.forget = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    row.forget:SetSize(24, 24); row.forget:SetPoint("RIGHT", -2, 0)
    row.forget:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText("Forget this character"); GameTooltip:Show() end)
    row.forget:SetScript("OnLeave", GameTooltip_Hide)
    row.mode = button(row, "", 210, 24)
    row.mode:SetPoint("RIGHT", row.forget, "LEFT", -4, 0)
    UI.charRows[i] = row
    return row
end

function UI.refresh()
    if not frame or not db then return end
    local me = myChar()
    local names = sortedProfileNames()
    if selectedName and not getProfile(selectedName) then selectedName = nil end
    if not selectedName then selectedName = getProfile(me.profile) and me.profile or names[1] end
    local p = getProfile(selectedName)

    -- profile list
    for _, row in ipairs(UI.rows) do row:Hide() end
    for i, n in ipairs(names) do
        local row = UI.rows[i] or newProfileRow(i)
        row.name = n
        row.title:SetText(n)
        local linked = #linkedChars(n)
        local mine = (me.profile == n and me.autoApply) and "  |cff55dd55(this character)|r" or ""
        row.sub:SetText((linked == 0 and "no linked characters" or (linked .. " linked character" .. (linked > 1 and "s" or ""))) .. mine)
        row.bg:SetShown(n == selectedName)
        row:Show()
    end
    UI.listContent:SetHeight(math.max(#names * 40, 1))

    UI.empty:SetShown(p == nil)
    UI.detail:SetShown(p ~= nil)
    if not p then return end

    -- header
    UI.title:SetText(selectedName)
    if (p.rev or 0) > 0 then
        UI.subtitle:SetText(("Revision %d, saved %s from %s"):format(p.rev, p.savedAt or "?", displayName(p.savedBy) or "?"))
    else
        UI.subtitle:SetText("Empty profile. Press \"Update from this character\" to fill it.")
    end

    -- load pane
    local sel = mySel()
    local count = 0
    for key, it in pairs(UI.items) do
        it.cb:SetChecked(sel[key])
        it.status:SetText(itemStatus(p, key))
        if sel[key] and p.data[key] ~= nil then count = count + 1 end
    end
    UI.loadBtn:SetEnabled(count > 0)
    UI.loadBtn.count = count
    UI.modeBtn:SetText(modeText(modeOf(me, selectedName)))

    -- characters pane
    local keys = {}
    for k in pairs(db.chars) do keys[#keys + 1] = k end
    local mykey = charKey()
    table.sort(keys, function(a, b)
        if a == mykey then return true elseif b == mykey then return false end
        return a:lower() < b:lower()
    end)
    for _, row in ipairs(UI.charRows) do row:Hide() end
    for i, key in ipairs(keys) do
        local c = db.chars[key]
        local row = UI.charRows[i] or newCharRow(i)
        row.name:SetText(coloredName(key, c.class) .. (key == mykey and "  |cff55dd55(this character)|r" or ""))
        if c.profile and c.profile ~= selectedName and c.autoApply then
            row.sub:SetText("linked to profile '" .. c.profile .. "'")
        else
            row.sub:SetText(c.lastSeen and ("last seen " .. c.lastSeen) or "")
        end
        row.mode:SetText(modeText(modeOf(c, selectedName)))
        row.mode:SetScript("OnClick", function(self) openModeMenu(self, key, c) end)
        row.forget:SetScript("OnClick", function() db.chars[key] = nil; UI.refresh() end)
        row:Show()
    end
    UI.charContent:SetHeight(math.max(#keys * 40, 1))
    UI.charHint:SetText(#keys <= 1 and "Other characters appear here after they log in once with Doppel enabled." or "")
end

local function buildUI()
    frame = CreateFrame("Frame", "DoppelFrame", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(790, 668)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG") -- above the Cooldown Manager and other HUD elements
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true); frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    tinsert(UISpecialFrames, "DoppelFrame")
    frame.TitleText:SetText("Doppel")
    frame:SetScript("OnShow", function() UI.refresh() end)

    -- left: profiles
    local left = panel(frame)
    left:SetPoint("TOPLEFT", 12, -32); left:SetPoint("BOTTOMLEFT", 12, 12); left:SetWidth(230)
    local lt = left:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    lt:SetPoint("TOPLEFT", 10, -10); lt:SetText("Profiles")
    local scroll = CreateFrame("ScrollFrame", nil, left, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -36); scroll:SetPoint("BOTTOMRIGHT", -26, 56)
    UI.listContent = CreateFrame("Frame", nil, scroll)
    UI.listContent:SetSize(196, 10)
    scroll:SetScrollChild(UI.listContent)
    local newBtn = button(left, "Save this character as new", 214, 28)
    newBtn:SetPoint("BOTTOM", 0, 14)
    newBtn:SetScript("OnClick", function() askName("new", "Name for the new profile (saves everything from this character):", UnitName("player")) end)
    newBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Save everything from this character into a new profile")
        GameTooltip:AddLine("You choose what to load later, on each character.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    newBtn:SetScript("OnLeave", GameTooltip_Hide)

    -- right
    local right = panel(frame)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0); right:SetPoint("BOTTOMRIGHT", -12, 12)

    UI.empty = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    UI.empty:SetPoint("CENTER", 0, 20); UI.empty:SetWidth(400)
    UI.empty:SetText("No profiles yet.\n\nLog in on the character that has your setup, then press |cffffd100Save this character as new|r.")

    UI.detail = CreateFrame("Frame", nil, right)
    UI.detail:SetAllPoints()

    UI.title = UI.detail:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    UI.title:SetPoint("TOPLEFT", 16, -14)
    UI.subtitle = UI.detail:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    UI.subtitle:SetPoint("TOPLEFT", UI.title, "BOTTOMLEFT", 0, -4)
    UI.subtitle:SetPoint("RIGHT", UI.detail, "RIGHT", -16, 0)
    UI.subtitle:SetJustifyH("LEFT")

    UI.more = button(UI.detail, "...", 30, 26)
    UI.more:SetPoint("TOPRIGHT", -12, -62)
    UI.more:SetScript("OnClick", function(self) openMoreMenu(self) end)
    UI.update = button(UI.detail, "Update from this character", 190, 26)
    UI.update:SetPoint("RIGHT", UI.more, "LEFT", -4, 0)
    UI.update:SetScript("OnClick", function() if selectedName then StaticPopup_Show("DOPPEL_UPDATE", selectedName, nil, selectedName) end end)

    UI.tabLoad = button(UI.detail, "Load settings", 130, 26)
    UI.tabLoad:SetPoint("TOPLEFT", 12, -62)
    UI.tabLoad:SetScript("OnClick", function() setTab("load") end)
    UI.tabChars = button(UI.detail, "Characters", 110, 26)
    UI.tabChars:SetPoint("LEFT", UI.tabLoad, "RIGHT", 4, 0)
    UI.tabChars:SetScript("OnClick", function() setTab("chars"); UI.refresh() end)

    -- load pane
    UI.loadPane = CreateFrame("Frame", nil, UI.detail)
    UI.loadPane:SetPoint("TOPLEFT", 10, -96); UI.loadPane:SetPoint("BOTTOMRIGHT", -10, 8)
    local ml = UI.loadPane:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    ml:SetPoint("TOPLEFT", 4, -9); ml:SetText("Auto-load on this character")
    UI.modeBtn = button(UI.loadPane, "", 260, 24)
    UI.modeBtn:SetPoint("TOPRIGHT", -6, -4)
    UI.modeBtn:SetScript("OnClick", function(self) openModeMenu(self, charKey(), myChar()) end)
    UI.modeBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Load this profile at login")
        GameTooltip:AddLine("When the profile has changed since this character last loaded it, your ticked groups are applied at login.", 1, 1, 1, true)
        GameTooltip:AddLine("Doppel never writes to a profile by itself. Use \"Update from this character\" to save.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    UI.modeBtn:SetScript("OnLeave", GameTooltip_Hide)
    local y = -38
    for _, g in ipairs(GROUPS) do
        local h = UI.loadPane:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        h:SetPoint("TOPLEFT", 4, y - 4); h:SetText(g[1])
        local line = UI.loadPane:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(1, 0.82, 0, 0.25); line:SetHeight(1)
        line:SetPoint("LEFT", h, "RIGHT", 8, 0); line:SetPoint("RIGHT", UI.loadPane, "RIGHT", -6, 0)
        y = y - 24
        for _, it in ipairs(g[2]) do
            local key, label, hint = it[1], it[2], it[3]
            local cb = CreateFrame("CheckButton", nil, UI.loadPane, "UICheckButtonTemplate")
            cb:SetPoint("TOPLEFT", 14, y + 2); cb:SetSize(24, 24)
            cb.Text = cb.Text or cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            cb.Text:SetText(label); cb.Text:ClearAllPoints(); cb.Text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
            local status = UI.loadPane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            status:SetPoint("TOPRIGHT", -12, y - 5)
            cb:SetScript("OnClick", function(self) mySel()[key] = self:GetChecked() and true or false; UI.refresh() end)
            cb:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(label); GameTooltip:AddLine(hint, 1, 1, 1, true); GameTooltip:Show()
            end)
            cb:SetScript("OnLeave", GameTooltip_Hide)
            UI.items[key] = { cb = cb, status = status }
            y = y - 24
        end
        y = y - 4
    end

    local sep = UI.loadPane:CreateTexture(nil, "ARTWORK")
    sep:SetColorTexture(1, 1, 1, 0.12); sep:SetHeight(1)
    sep:SetPoint("BOTTOMLEFT", 4, 54); sep:SetPoint("BOTTOMRIGHT", -4, 54)

    local all = button(UI.loadPane, "All", 50, 24)
    all:SetPoint("BOTTOMLEFT", 6, 8)
    all:SetScript("OnClick", function() local s = mySel() for _, k in ipairs(builtinOrder) do s[k] = true end UI.refresh() end)
    local none = button(UI.loadPane, "None", 50, 24)
    none:SetPoint("LEFT", all, "RIGHT", 4, 0)
    none:SetScript("OnClick", function() local s = mySel() for _, k in ipairs(builtinOrder) do s[k] = false end UI.refresh() end)
    local def = button(UI.loadPane, "Recommended", 100, 24)
    def:SetPoint("LEFT", none, "RIGHT", 4, 0)
    def:SetScript("OnClick", function() myChar().sel = defaultSel(); UI.refresh() end)
    def:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText("Everything except action bar contents and the addon list"); GameTooltip:Show()
    end)
    def:SetScript("OnLeave", GameTooltip_Hide)

    UI.loadBtn = button(UI.loadPane, "Load selected", 190, 34)
    UI.loadBtn:SetPoint("BOTTOMRIGHT", -6, 6)
    UI.loadBtn:SetScript("OnClick", function(self)
        if selectedName then StaticPopup_Show("DOPPEL_LOAD", tostring(self.count or 0), selectedName, selectedName) end
    end)

    -- characters pane
    UI.charPane = CreateFrame("Frame", nil, UI.detail)
    UI.charPane:SetPoint("TOPLEFT", 10, -96); UI.charPane:SetPoint("BOTTOMRIGHT", -10, 8)
    local ch = UI.charPane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ch:SetPoint("TOPLEFT", 6, -4); ch:SetWidth(480); ch:SetJustifyH("LEFT")
    ch:SetText("Characters linked to this profile load it at login, using the groups ticked on that character.")
    local cscroll = CreateFrame("ScrollFrame", nil, UI.charPane, "UIPanelScrollFrameTemplate")
    cscroll:SetPoint("TOPLEFT", 0, -28); cscroll:SetPoint("BOTTOMRIGHT", -26, 24)
    UI.charContent = CreateFrame("Frame", nil, cscroll)
    UI.charContent:SetSize(470, 10)
    cscroll:SetScrollChild(UI.charContent)
    UI.charHint = UI.charPane:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    UI.charHint:SetPoint("BOTTOMLEFT", 6, 4)

    setTab("load")
end

local function toggle()
    if not frame then buildUI() end
    frame:SetShown(not frame:IsShown())
end

------------------------------------------------------------------------
-- Minimap button: left-click opens, right-click hides, drag to move
------------------------------------------------------------------------
local LOGO = "Interface\\AddOns\\Doppel\\Textures\\Logo"
local mmButton
local SHAPES = {
    ROUND = { true, true, true, true }, SQUARE = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true }, ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false }, ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true }, ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true }, ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true }, ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true }, ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local function mmPlace()
    if not mmButton then return end
    local angle = db.minimap.angle or math.rad(225)
    local x, y = math.cos(angle), math.sin(angle)
    local q = 1
    if x < 0 then q = q + 1 end
    if y > 0 then q = q + 2 end
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    local quad = SHAPES[shape] or SHAPES.ROUND
    local w, h = Minimap:GetWidth() / 2 + 5, Minimap:GetHeight() / 2 + 5
    if quad[q] then
        x, y = x * w, y * h
    else
        local dw, dh = math.sqrt(2 * w * w) - 10, math.sqrt(2 * h * h) - 10
        x = math.max(-w, math.min(x * dw, w)); y = math.max(-h, math.min(y * dh, h))
    end
    mmButton:ClearAllPoints()
    mmButton:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function mmDragUpdate()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    db.minimap.angle = (math.atan2 or math.atan)(py - my, px - mx)
    mmPlace()
end

local function mmRefresh()
    if not mmButton then return end
    mmButton:SetShown(not db.minimap.hide)
    mmPlace()
end

local function mmCreate()
    if mmButton or not Minimap then return end
    local b = CreateFrame("Button", "DoppelMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM"); b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20); bg:SetPoint("TOPLEFT", 7, -5); bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(19, 19); icon:SetPoint("TOPLEFT", 6, -5); icon:SetTexture(LOGO)
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53); border:SetPoint("TOPLEFT"); border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            db.minimap.hide = true
            mmRefresh()
            say("Minimap icon hidden. Type |cffffd100/doppel minimap|r to show it again.")
        else
            toggle()
        end
    end)
    b:SetScript("OnDragStart", function(self)
        self:LockHighlight()
        self:SetScript("OnUpdate", mmDragUpdate)
        GameTooltip:Hide()
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        self:UnlockHighlight()
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Doppel")
        GameTooltip:AddLine("Your setup, cloned to every character.", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cffffd100Left-click|r  open profiles", 1, 1, 1)
        GameTooltip:AddLine("|cffffd100Right-click|r  hide this icon", 1, 1, 1)
        GameTooltip:AddLine("|cffffd100Drag|r  move around the minimap", 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    mmButton = b
    mmRefresh()
end

function Doppel_OnCompartmentClick() toggle() end


------------------------------------------------------------------------
-- Options > AddOns page: open the window, show/hide the minimap icon
------------------------------------------------------------------------
local function buildOptionsPanel()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
    local panel = CreateFrame("Frame")
    panel.name = "Doppel"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", 16, -16); title:SetText("Doppel")
    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    sub:SetWidth(560); sub:SetJustifyH("LEFT")
    sub:SetText("Your setup, cloned to every character. Save once, then load what you tick on any other character.")

    local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    open:SetSize(160, 26); open:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -16); open:SetText("Open Doppel")
    open:SetScript("OnClick", function()
        if HideUIPanel and SettingsPanel then HideUIPanel(SettingsPanel) end
        if not (DoppelFrame and DoppelFrame:IsShown()) then toggle() end
    end)

    local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", open, "BOTTOMLEFT", -4, -12)
    local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", cb, "RIGHT", 4, 0); label:SetText("Show minimap icon")
    cb:SetScript("OnClick", function(self)
        db.minimap.hide = not self:GetChecked()
        mmCreate(); mmRefresh()
    end)
    panel:SetScript("OnShow", function() cb:SetChecked(not db.minimap.hide) end)

    local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", 4, -10)
    hint:SetText("Commands: /doppel (open), /doppel minimap (toggle icon), /doppel help")

    local category = Settings.RegisterCanvasLayoutCategory(panel, "Doppel")
    Settings.RegisterAddOnCategory(category)
end

------------------------------------------------------------------------
-- Events: init, auto-load on login, minimap button
------------------------------------------------------------------------
-- number of ticked groups whose stored state differs from this character's current state
local function changedCount(p)
    local sel, n = mySel(), 0
    for _, k in ipairs(builtinOrder) do
        local payload = p.data[k]
        if sel[k] and payload ~= nil then
            local ok, cur = pcall(Categories[k].capture, deepcopy(payload))
            if not (ok and cur ~= nil and deepEqual(cur, payload)) then n = n + 1 end
        end
    end
    return n
end

StaticPopupDialogs["DOPPEL_AUTOLOAD"] = {
    text = "Doppel: profile '%s' has changed.\nLoad your selected settings (%s)? The UI only reloads if a changed setting needs it.",
    button1 = "Load", button2 = "Later", button3 = "Skip this change",
    timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(_, data) loadAndReload(data.name, mySel()) end,
    OnAlt = function(_, data)
        local c, p = myChar(), getProfile(data.name)
        if p then c.appliedProfile, c.appliedRev = data.name, p.rev end
        say("Skipped. You'll be asked again when the profile changes.")
    end,
}

local function autoApplyOnLogin()
    local c = myChar()
    local p = getProfile(c.profile)
    if not (c.autoApply and p) then return end
    if c.appliedProfile == c.profile and c.appliedRev == p.rev then return end
    if inCombat() then return end
    local n = changedCount(p)
    if n == 0 then -- nothing ticked, stored or different: nothing to ask about
        c.appliedProfile, c.appliedRev = c.profile, p.rev
        return
    end
    StaticPopup_Show("DOPPEL_AUTOLOAD", c.profile, ("revision %d, %d group%s"):format(p.rev or 0, n, n == 1 and "" or "s"), { name = c.profile })
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("ADDON_ACTION_BLOCKED")
ev:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        DoppelDB = DoppelDB or {}
        db = DoppelDB
        db.profiles = db.profiles or {}
        db.chars = db.chars or {}
        db.minimap = db.minimap or { hide = false, angle = math.rad(225) }
        for _, c in pairs(db.chars) do c.autoSave = nil end -- auto-save was removed
        buildOptionsPanel()
    elseif event == "PLAYER_LOGIN" then
        local c = myChar()
        c.class, c.lastSeen = classToken(), date("%Y-%m-%d")
        mmCreate()
        C_Timer.After(5, autoApplyOnLogin) -- let other addons finish loading first
    elseif event == "ADDON_ACTION_BLOCKED" and arg1 == ADDON and arg2 == "ReloadUI" then
        if reloadFromPopup then
            reloadFromPopup = false
            say("The game blocked the reload. Please type |cffffd100/reload|r.")
        else
            say("The game blocked the automatic reload.")
            StaticPopup_Show("DOPPEL_RELOAD")
        end
    end
end)

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------
SLASH_DOPPEL1 = "/doppel"
SLASH_DOPPEL2 = "/dop"
SlashCmdList.DOPPEL = function(msg)
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    if cmd == "minimap" then
        db.minimap.hide = not db.minimap.hide
        mmCreate(); mmRefresh()
        say("Minimap icon " .. (db.minimap.hide and "hidden." or "shown."))
    elseif cmd == "save" then
        local name = rest ~= "" and rest or myChar().profile
        if name and not getProfile(name) then createProfile(name) end
        if name then saveProfile(name, fullSel()) else say("Usage: /doppel save <profile>") end
    elseif cmd == "saveclass" then
        local name = rest ~= "" and rest or myChar().profile
        if getProfile(name) then saveClassData(name) else say("Usage: /doppel saveclass <profile>") end
    elseif cmd == "apply" then
        local name = rest ~= "" and rest or myChar().profile
        if getProfile(name) then
            if applyProfile(name, mySel()) then StaticPopup_Show("DOPPEL_RELOAD") end
        else say("Usage: /doppel apply <profile>") end
    elseif cmd == "use" then
        if getProfile(rest) then local c = myChar(); c.profile = rest; c.autoApply = true; say("This character now uses " .. rest)
        else say("No such profile.") end
    elseif cmd == "list" then
        say(#sortedProfileNames() > 0 and table.concat(sortedProfileNames(), ", ") or "no profiles")
    elseif cmd == "debug" then
        say(("console commands: %d, realm '%s', spec %s"):format(#listCVars(), realmName(), specKey()))
        for _, key in ipairs(builtinOrder) do
            local ok, payload, n = pcall(Categories[key].capture)
            say(("%s: %s"):format(key, ok and (tostring(n) .. " items") or ("ERROR " .. tostring(payload))))
        end
        say(("nameplateShowSelf=%s damageMeterEnabled=%s cooldownViewerEnabled=%s enableMultiActionBars=%s"):format(
            tostring(GetCVar("nameplateShowSelf")), tostring(GetCVar("damageMeterEnabled")),
            tostring(GetCVar("cooldownViewerEnabled")), tostring(GetCVar("enableMultiActionBars"))))
    elseif cmd == "help" or cmd == "?" then
        say("/doppel opens the window. Commands: minimap, save <profile>, saveclass <profile>, apply <profile>, use <profile>, list, debug")
    else
        toggle()
    end
end
