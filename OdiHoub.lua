-- ══════════════════════════════════════════════════════════════════════════════
-- ODI HUB — Universal ScriptLoader (free)
-- Checks game.PlaceId → loads library ONCE → downloads & runs the right script.
-- Everything is served by the Odi Hub backend worker.
-- ══════════════════════════════════════════════════════════════════════════════

-- ══════════════════════════════════════════════════════════════════════════════
-- CONFIG
-- ══════════════════════════════════════════════════════════════════════════════
local CFG = {
    LIB_URL      = "https://premium-keys.oxide-premium.workers.dev/asset?name=lib.enc",
    -- Base URL for stripped game scripts (served by the worker asset endpoint).
    SCRIPTS_BASE = "https://premium-keys.oxide-premium.workers.dev/asset?name=scripts/",
    -- Fallback script when PlaceId doesn't match any known game
    FALLBACK     = "Universal.lua",
    -- Stats endpoint — reports successful loads + heartbeats for the live page
    TRACK_URL    = "https://premium-keys.oxide-premium.workers.dev/track",
}

-- Pretty game names shown on the statistics page (fallback = script name).
local GAME_NAMES = {
    [83038462357724]   = "Graben und reinigen",
    [94640181989498]   = "Grow a Chicken Fighter",
    [107778070777162]  = "Steal an Egg",
    [100068273119174]  = "Leaf Simulator",
}

-- Always use the stable public library.

-- ══════════════════════════════════════════════════════════════════════════════
-- STATS TRACKING — fire-and-forget, never blocks or errors the load
-- ══════════════════════════════════════════════════════════════════════════════
local function urlencode(s)
    return (string.gsub(tostring(s), "[^%w%-%_%.%~]", function(c)
        return string.format("%%%02X", string.byte(c))
    end))
end

local function GetUserId()
    local ok, plr = pcall(function() return game:GetService("Players").LocalPlayer end)
    if ok and plr then
        local o2, uid = pcall(function() return plr.UserId end)
        if o2 then return tostring(uid) end
    end
    return ""
end

local function GetExecutor()
    local ok, name = pcall(identifyexecutor)
    if ok and type(name) == "string" then return name end
    return ""
end

local function Track(kind)
    local params = {
        kind = kind,
        game = GAME_NAMES[placeId] or scriptName:gsub("%.lua$", ""),
        place_id = tostring(placeId),
        user_id = GetUserId(),
        executor = GetExecutor(),
    }
    local parts = {}
    for k, v in pairs(params) do
        parts[#parts + 1] = k .. "=" .. urlencode(v)
    end
    local url = CFG.TRACK_URL .. "?" .. table.concat(parts, "&")
    pcall(function()
        if type(request) == "function" then
            request({ Url = url, Method = "GET" })
        else
            game:HttpGet(url)
        end
    end)
end

-- ══════════════════════════════════════════════════════════════════════════════
-- PLACE-ID → SCRIPT MAPPING
-- Add new games here: [PlaceId] = "ScriptName.lua"
-- ══════════════════════════════════════════════════════════════════════════════
local GAME_MAP = {
    [83038462357724]   = "GrabenUndReinigen.lua",   -- Graben und reinigen 🧼
    [94640181989498]   = "GrowAChickenFighter.lua", -- Grow a Chicken Fighter 🐔
    [107778070777162]  = "StealAnEgg.lua",          -- Ein Ei stehlen 🥚
    [100068273119174]  = "LeafSimulator.lua",       -- 🍂 Spiel (Leaf Simulator)
}

-- Games that are NOT part of the free hub — they need a paid key (PremiumGate).
local PREMIUM_ONLY = {
    [128736949265057] = "Gakuran.lua", -- Gakuran 🥋 (premium-only)
}

-- ══════════════════════════════════════════════════════════════════════════════
-- FETCH: downloads a text file from a URL
-- ══════════════════════════════════════════════════════════════════════════════
local function FetchText(url)
    local sep = string.find(url, "?", 1, true) and "&" or "?"
    url = url .. sep .. "t=" .. tostring(os.time()) .. tostring(math.random(100000, 999999))

    if type(request) == "function" then
        local ok, req = pcall(request, { Url = url, Method = "GET" })
        if ok and type(req) == "table" and req.StatusCode == 200
            and type(req.Body) == "string" and #req.Body >= 100 then
            return true, req.Body
        end
    end
    local ok, src = pcall(game.HttpGet, game, url)
    if ok and type(src) == "string" and #src >= 100 then
        return true, src
    end
    return false, nil
end

-- ══════════════════════════════════════════════════════════════════════════════
-- BASE64 DECODER
-- ══════════════════════════════════════════════════════════════════════════════
local function b64decode(s)
    local map, alphabet = {}, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    for i = 1, #alphabet do map[alphabet:sub(i, i)] = i - 1 end
    local out, n = {}, 0
    for i = 1, #s, 4 do
        local a, b = map[s:sub(i, i)], map[s:sub(i + 1, i + 1)]
        local c, d = map[s:sub(i + 2, i + 2)], map[s:sub(i + 3, i + 3)]
        if a and b then
            n = n + 1; out[n] = string.char(a * 4 + math.floor(b / 16))
            if c then
                n = n + 1; out[n] = string.char((b % 16) * 16 + math.floor(c / 4))
                if d then
                    n = n + 1; out[n] = string.char((c % 4) * 64 + d)
                end
            end
        end
    end
    return table.concat(out)
end

-- ══════════════════════════════════════════════════════════════════════════════
-- XOR DECRYPT
-- ══════════════════════════════════════════════════════════════════════════════
local function xorDecrypt(b64, key)
    local data = b64decode(b64)
    local out, kl = {}, #key
    for i = 1, #data do
        out[i] = string.char(bit32.bxor(data:byte(i), key:byte(((i - 1) % kl) + 1)))
    end
    return table.concat(out)
end

local LIB_KEY_BYTES = {23, 32, 51, 51, 44, 120, 25, 60, 55, 120, 103, 101, 103, 99, 120, 13, 44, 15, 116}
local function buildLibKey()
    local k = {}
    for i = 1, #LIB_KEY_BYTES do
        k[i] = string.char(bit32.bxor(LIB_KEY_BYTES[i], 85))
    end
    return table.concat(k)
end

-- ══════════════════════════════════════════════════════════════════════════════
-- LOAD LIBRARY
-- ══════════════════════════════════════════════════════════════════════════════
local function LoadLibrary()
    local libUrl = CFG.LIB_URL
    local ok, b64 = FetchText(libUrl)
    if not ok then
        error("[Odi Hub Loader] Failed to download library blob from the backend.", 0)
    end

    local source = xorDecrypt(b64, buildLibKey())
    local chunk, compileErr = loadstring(source)
    if not chunk then
        error("[Odi Hub Loader] Library compile error: " .. tostring(compileErr), 0)
    end

    local ok2, lib = pcall(chunk)
    if not ok2 then
        error("[Odi Hub Loader] Library execution error: " .. tostring(lib), 0)
    end

    if type(lib) ~= "table" or type(lib.CreateWindow) ~= "function" then
        error("[Odi Hub Loader] Library loaded but has no CreateWindow.", 0)
    end

    return lib
end

-- ══════════════════════════════════════════════════════════════════════════════
-- LOAD GAME SCRIPT
-- ══════════════════════════════════════════════════════════════════════════════
local function LoadGameScript(lib, scriptName)
    local url = CFG.SCRIPTS_BASE .. scriptName
    local ok, content = FetchText(url)
    if not ok then
        error("[Odi Hub Loader] Failed to download game script: " .. scriptName, 0)
    end

    local fullSource = "Library = _G.OdiHubLib;\n" .. content

    local chunk, compileErr = loadstring(fullSource)
    if not chunk then
        error("[Odi Hub Loader] Game script compile error (" .. scriptName .. "): " .. tostring(compileErr), 0)
    end

    local ok2, err = pcall(chunk)
    if not ok2 then
        error("[Odi Hub Loader] Game script runtime error (" .. scriptName .. "): " .. tostring(err), 0)
    end
end

-- ══════════════════════════════════════════════════════════════════════════════
-- MAIN
-- ══════════════════════════════════════════════════════════════════════════════
local placeId = game.PlaceId
local gameId = game.GameId
local scriptName = GAME_MAP[placeId] or CFG.FALLBACK

if PREMIUM_ONLY[placeId] then
    print("[Odi Hub Loader] " .. PREMIUM_ONLY[placeId] .. " is premium-only — load PremiumGate.lua with a key instead.")
    return
end

print("[Odi Hub Loader] PlaceId:", placeId, " GameId:", gameId, "→", scriptName)
print("[Odi Hub Loader] Downloading library...")

local Library = LoadLibrary()

-- Expose globally for Odi Hub scripts
_G.OdiHubLib = Library

print("[Odi Hub Loader] Library loaded. Downloading game script: " .. scriptName .. "...")
LoadGameScript(Library, scriptName)

-- Report the successful load
Track("launch")
pcall(task.spawn, function()
    while true do
        task.wait(25)
        Track("heartbeat")
    end
end)

print("[Odi Hub Loader] " .. scriptName .. " is now running.")

