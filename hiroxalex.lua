--// HIROxALEX // RBXM EXTRACTOR + PLACE SAVER (STUDIO LITE / DELTA MOBILE)
--// Engine sendiri (.rbxm/.rbxmx) + mode PLACE (.rbxlx via saveinstance bawaan executor / library opsional) + Dump Script + Panel resizable + Animasi

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")
local TweenService = game:GetService("TweenService")
local LP = Players.LocalPlayer

local CFG = {
    Title = "HIROxALEX",
    Sub = "RBXM EXTRACTOR · STUDIO LITE",
    GuiName = "HIROxALEX_RBXMExtractor",
    ExportDir = "HIROxALEX_Exports",
    DefaultName = "StudioLite_Map",
    Budget = 0.004,
    FlushBytes = 65536,
    BaseW = 540,
    BaseH = 312,
    MinScale = 0.35,
    MaxScale = 1.3,
}

local hasWrite = type(writefile) == "function"
local hasAppend = type(appendfile) == "function"
local hasMakeFolder = type(makefolder) == "function"
local hasIsFolder = type(isfolder) == "function"

local STATE = {
    running = false,
    job = nil,
    cancel = false,
    mode = "map",
    fullWorkspace = true,
    selected = {},
    ext = ".rbxm",
    includeScripts = true,
    skipChars = true,
    onlyAnchored = false,
    forceAnchor = true,
    includeServices = true,
    includeExtra = true,
    anim = true,
    anchoredCount = 0,
    fy_noscripts = false,
    fy_cache = true,
    fy_bytecode = false,
    fy_defaults = true,
    fy_safe = false,
    fyUrl = "", -- kosong = pakai saveinstance bawaan executor
}

local SKIP_CLASSES = { Camera = true, Terrain = true, TouchTransmitter = true }
local BAD_SRC = "failed to get script bytecode"

local MODE_ORDER = { "map", "optimized", "full", "scripts" }
local MODE_LABEL = {
    map = "MAP .rbxm",
    optimized = "PLACE · OPT",
    full = "PLACE · FULL",
    scripts = "PLACE · SCRIPTS",
}

local C = {}
for k, v in pairs({
    bg = "#0D0E12", side = "#14161B", card = "#1A1D24", card2 = "#232733",
    stroke = "#2B303B", text = "#F2F3F5", sub = "#8D93A0", accent = "#E8E9EE",
    ok = "#2ECC71", bad = "#FF6B6B", warn = "#F1C40F",
}) do C[k] = Color3.fromHex(v) end

local function getGuiParent()
    local ok, h = pcall(function()
        if type(gethui) == "function" then return gethui() end
        return nil
    end)
    if ok and typeof(h) == "Instance" then return h end
    local okCore = pcall(function() local _ = CoreGui:GetChildren() end)
    if okCore then return CoreGui end
    return LP:WaitForChild("PlayerGui")
end

local guiParent = getGuiParent()
pcall(function()
    local old = guiParent:FindFirstChild(CFG.GuiName)
    if old then old:Destroy() end
end)

--// Helper dasar
local function safeGet(inst, prop)
    local ok, val = pcall(function() return inst[prop] end)
    if ok then return val end
    return nil
end

local function xmlEscape(s)
    s = tostring(s or "")
    s = string.gsub(s, "[%z\1-\8\11\12\14-\31]", "")
    s = string.gsub(s, "&", "&amp;")
    s = string.gsub(s, "<", "&lt;")
    s = string.gsub(s, ">", "&gt;")
    s = string.gsub(s, '"', "&quot;")
    s = string.gsub(s, "'", "&apos;")
    return s
end

local function fmtFloat(n)
    if n ~= n then return "0" end
    if n == math.huge then return "INF" end
    if n == -math.huge then return "-INF" end
    if n == 0 then return "0" end
    return string.format("%.7g", n)
end

local function fmtInt(n)
    if n ~= n or n == math.huge or n == -math.huge then return "0" end
    return string.format("%.0f", math.floor(n + 0.5))
end

local function fmtBytes(b)
    if b < 1024 then return string.format("%d B", b) end
    if b < 1048576 then return string.format("%.1f KB", b / 1024) end
    return string.format("%.2f MB", b / 1048576)
end

local function sanitizeFileName(raw)
    raw = tostring(raw or "")
    raw = string.gsub(raw, "%.rbxm[x]?$", "")
    raw = string.gsub(raw, "%.rbxl[x]?$", "")
    raw = string.gsub(raw, '[\\/:*?"<>|%%]', "_")
    raw = string.gsub(raw, "^%s+", "")
    raw = string.gsub(raw, "%s+$", "")
    if raw == "" then raw = CFG.DefaultName end
    return raw
end

local function getCharacterSet()
    local set = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr.Character then set[plr.Character] = true end
    end
    return set
end

local function validSrc(s)
    return type(s) == "string" and s ~= "" and not string.find(s, BAD_SRC, 1, true)
end

local function getStudioLiteRawSource(inst)
    local src = safeGet(inst, "Source")
    if validSrc(src) then return src, "Source" end

    local ok, rawTbl = pcall(function() return rawget(_G, "ACS_RAW_SOURCES") end)
    if ok and type(rawTbl) == "table" then
        local byInst = rawTbl[inst]
        if validSrc(byInst) then return byInst, "RAW" end
        local okPath, path = pcall(function() return inst:GetFullName() end)
        if okPath and validSrc(rawTbl[path]) then
            return rawTbl[path], "RAW"
        end
    end

    if type(decompile) == "function" then
        local okD, res = pcall(decompile, inst)
        if okD and validSrc(res) then return res, "decompile" end
    end
    return "", "gagal"
end

--// XML Property Writers (Roblox XML v4)
local W = {}

function W.string(push, name, v)
    if type(v) ~= "string" then return end
    push('<string name="' .. name .. '">' .. xmlEscape(v) .. "</string>\n")
end

function W.protectedString(push, name, v)
    if type(v) ~= "string" then return end
    if v == "" then
        push('<ProtectedString name="' .. name .. '"></ProtectedString>\n')
        return
    end
    if string.find(v, "]]>", 1, true) or string.find(v, "[%z\1-\8\11\12\14-\31]") then
        push('<ProtectedString name="' .. name .. '">' .. xmlEscape(v) .. "</ProtectedString>\n")
    else
        push('<ProtectedString name="' .. name .. '"><![CDATA[' .. v .. "]]></ProtectedString>\n")
    end
end

function W.bool(push, name, v)
    if type(v) ~= "boolean" then return end
    push('<bool name="' .. name .. '">' .. (v and "true" or "false") .. "</bool>\n")
end

function W.int(push, name, v)
    if type(v) ~= "number" then return end
    push('<int name="' .. name .. '">' .. fmtInt(v) .. "</int>\n")
end

function W.int64(push, name, v)
    if type(v) ~= "number" then return end
    push('<int64 name="' .. name .. '">' .. fmtInt(v) .. "</int64>\n")
end

function W.float(push, name, v)
    if type(v) ~= "number" then return end
    push('<float name="' .. name .. '">' .. fmtFloat(v) .. "</float>\n")
end

function W.double(push, name, v)
    if type(v) ~= "number" then return end
    push('<double name="' .. name .. '">' .. fmtFloat(v) .. "</double>\n")
end

function W.token(push, name, v)
    if typeof(v) == "EnumItem" then
        push('<token name="' .. name .. '">' .. tostring(v.Value) .. "</token>\n")
    elseif type(v) == "number" then
        push('<token name="' .. name .. '">' .. fmtInt(v) .. "</token>\n")
    end
end

function W.content(push, name, v)
    if type(v) ~= "string" or v == "" then
        push('<Content name="' .. name .. '"><null></null></Content>\n')
    else
        push('<Content name="' .. name .. '"><url>' .. xmlEscape(v) .. "</url></Content>\n")
    end
end

function W.ref(push, name, target, refMap)
    local r = (target and refMap[target]) or "null"
    push('<Ref name="' .. name .. '">' .. r .. "</Ref>\n")
end

function W.vector2(push, name, v)
    if typeof(v) ~= "Vector2" then return end
    push('<Vector2 name="' .. name .. '"><X>' .. fmtFloat(v.X) .. "</X><Y>" .. fmtFloat(v.Y) .. "</Y></Vector2>\n")
end

function W.vector3(push, name, v)
    if typeof(v) ~= "Vector3" then return end
    push('<Vector3 name="' .. name .. '"><X>' .. fmtFloat(v.X) .. "</X><Y>" .. fmtFloat(v.Y) .. "</Y><Z>" .. fmtFloat(v.Z) .. "</Z></Vector3>\n")
end

function W.cframe(push, name, v)
    if typeof(v) ~= "CFrame" then return end
    local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = v:GetComponents()
    push(
        '<CoordinateFrame name="' .. name .. '">'
        .. "<X>" .. fmtFloat(x) .. "</X><Y>" .. fmtFloat(y) .. "</Y><Z>" .. fmtFloat(z) .. "</Z>"
        .. "<R00>" .. fmtFloat(r00) .. "</R00><R01>" .. fmtFloat(r01) .. "</R01><R02>" .. fmtFloat(r02) .. "</R02>"
        .. "<R10>" .. fmtFloat(r10) .. "</R10><R11>" .. fmtFloat(r11) .. "</R11><R12>" .. fmtFloat(r12) .. "</R12>"
        .. "<R20>" .. fmtFloat(r20) .. "</R20><R21>" .. fmtFloat(r21) .. "</R21><R22>" .. fmtFloat(r22) .. "</R22>"
        .. "</CoordinateFrame>\n"
    )
end

function W.color3(push, name, v)
    if typeof(v) ~= "Color3" then return end
    push('<Color3 name="' .. name .. '"><R>' .. fmtFloat(v.R) .. "</R><G>" .. fmtFloat(v.G) .. "</G><B>" .. fmtFloat(v.B) .. "</B></Color3>\n")
end

function W.color3uint8(push, name, v)
    if typeof(v) ~= "Color3" then return end
    local r = math.clamp(math.floor(v.R * 255 + 0.5), 0, 255)
    local g = math.clamp(math.floor(v.G * 255 + 0.5), 0, 255)
    local b = math.clamp(math.floor(v.B * 255 + 0.5), 0, 255)
    local packed = 4278190080 + (r * 65536) + (g * 256) + b
    push('<Color3uint8 name="' .. name .. '">' .. string.format("%.0f", packed) .. "</Color3uint8>\n")
end

function W.udim(push, name, v)
    if typeof(v) ~= "UDim" then return end
    push('<UDim name="' .. name .. '"><S>' .. fmtFloat(v.Scale) .. "</S><O>" .. fmtInt(v.Offset) .. "</O></UDim>\n")
end

function W.udim2(push, name, v)
    if typeof(v) ~= "UDim2" then return end
    push(
        '<UDim2 name="' .. name .. '">'
        .. "<XS>" .. fmtFloat(v.X.Scale) .. "</XS><XO>" .. fmtInt(v.X.Offset) .. "</XO>"
        .. "<YS>" .. fmtFloat(v.Y.Scale) .. "</YS><YO>" .. fmtInt(v.Y.Offset) .. "</YO>"
        .. "</UDim2>\n"
    )
end

function W.numberRange(push, name, v)
    if typeof(v) ~= "NumberRange" then return end
    push('<NumberRange name="' .. name .. '">' .. fmtFloat(v.Min) .. " " .. fmtFloat(v.Max) .. " </NumberRange>\n")
end

function W.numberSequence(push, name, v)
    if typeof(v) ~= "NumberSequence" then return end
    local out = {}
    for _, kp in ipairs(v.Keypoints) do
        out[#out + 1] = fmtFloat(kp.Time) .. " " .. fmtFloat(kp.Value) .. " " .. fmtFloat(kp.Envelope)
    end
    push('<NumberSequence name="' .. name .. '">' .. table.concat(out, " ") .. " </NumberSequence>\n")
end

function W.colorSequence(push, name, v)
    if typeof(v) ~= "ColorSequence" then return end
    local out = {}
    for _, kp in ipairs(v.Keypoints) do
        local c = kp.Value
        out[#out + 1] = fmtFloat(kp.Time) .. " " .. fmtFloat(c.R) .. " " .. fmtFloat(c.G) .. " " .. fmtFloat(c.B) .. " 0"
    end
    push('<ColorSequence name="' .. name .. '">' .. table.concat(out, " ") .. " </ColorSequence>\n")
end

function W.physicalProperties(push, name, v)
    if typeof(v) ~= "PhysicalProperties" then return end
    push(
        '<PhysicalProperties name="' .. name .. '"><CustomPhysics>true</CustomPhysics>'
        .. "<Density>" .. fmtFloat(v.Density) .. "</Density>"
        .. "<Friction>" .. fmtFloat(v.Friction) .. "</Friction>"
        .. "<Elasticity>" .. fmtFloat(v.Elasticity) .. "</Elasticity>"
        .. "<FrictionWeight>" .. fmtFloat(v.FrictionWeight) .. "</FrictionWeight>"
        .. "<ElasticityWeight>" .. fmtFloat(v.ElasticityWeight) .. "</ElasticityWeight>"
        .. "<AcousticAbsorption>" .. fmtFloat(safeGet(v, "AcousticAbsorption") or 1) .. "</AcousticAbsorption>"
        .. "</PhysicalProperties>\n"
    )
end

function W.font(push, name, v)
    if typeof(v) ~= "Font" then return end
    local fam = (type(v.Family) == "string" and v.Family ~= "") and v.Family or "rbxasset://fonts/families/SourceSansPro.json"
    local wt = (typeof(v.Weight) == "EnumItem") and v.Weight.Value or 400
    local st = (typeof(v.Style) == "EnumItem") and v.Style.Name or "Normal"
    push(
        '<Font name="' .. name .. '">'
        .. "<Family><url>" .. xmlEscape(fam) .. "</url></Family>"
        .. "<Weight>" .. fmtInt(wt) .. "</Weight>"
        .. "<Style>" .. xmlEscape(st) .. "</Style>"
        .. "</Font>\n"
    )
end

function W.brickColor(push, name, v)
    if typeof(v) == "BrickColor" then W.int(push, name, v.Number) end
end

local function emit(inst, push, xmlName, propName, writer)
    local v = safeGet(inst, propName)
    if v ~= nil then writer(push, xmlName, v) end
end

--// Serializer properti per class
local function serializeProperties(inst, push, refMap, includeScripts)
    W.string(push, "Name", inst.Name)

    if inst:IsA("BasePart") then
        if STATE.forceAnchor then
            W.bool(push, "Anchored", true)
            STATE.anchoredCount += 1
        else
            emit(inst, push, "Anchored", "Anchored", W.bool)
        end
        emit(inst, push, "BackSurface", "BackSurface", W.token)
        emit(inst, push, "BottomSurface", "BottomSurface", W.token)
        emit(inst, push, "CanCollide", "CanCollide", W.bool)
        emit(inst, push, "CanQuery", "CanQuery", W.bool)
        emit(inst, push, "CanTouch", "CanTouch", W.bool)
        emit(inst, push, "CastShadow", "CastShadow", W.bool)
        emit(inst, push, "CollisionGroup", "CollisionGroup", W.string)
        emit(inst, push, "CFrame", "CFrame", W.cframe)
        emit(inst, push, "Color3uint8", "Color", W.color3uint8)
        local cpp = safeGet(inst, "CustomPhysicalProperties")
        if cpp ~= nil then W.physicalProperties(push, "CustomPhysicalProperties", cpp) end
        emit(inst, push, "FrontSurface", "FrontSurface", W.token)
        emit(inst, push, "LeftSurface", "LeftSurface", W.token)
        emit(inst, push, "Locked", "Locked", W.bool)
        emit(inst, push, "Massless", "Massless", W.bool)
        emit(inst, push, "Material", "Material", W.token)
        emit(inst, push, "MaterialVariant", "MaterialVariant", W.string)
        emit(inst, push, "Reflectance", "Reflectance", W.float)
        emit(inst, push, "RightSurface", "RightSurface", W.token)
        emit(inst, push, "TopSurface", "TopSurface", W.token)
        emit(inst, push, "Transparency", "Transparency", W.float)
        emit(inst, push, "size", "Size", W.vector3)

        if inst:IsA("Part") then
            local ff = safeGet(inst, "FormFactor")
            W.token(push, "formFactorRaw", ff ~= nil and ff or 1)
            emit(inst, push, "shape", "Shape", W.token)
        elseif inst:IsA("MeshPart") then
            emit(inst, push, "MeshId", "MeshId", W.content)
            emit(inst, push, "TextureID", "TextureID", W.content)
            emit(inst, push, "DoubleSided", "DoubleSided", W.bool)
            emit(inst, push, "RenderFidelity", "RenderFidelity", W.token)
            emit(inst, push, "CollisionFidelity", "CollisionFidelity", W.token)
            local initSz = safeGet(inst, "MeshSize") or safeGet(inst, "Size")
            if initSz ~= nil then W.vector3(push, "InitialSize", initSz) end
        elseif inst:IsA("TrussPart") then
            emit(inst, push, "Style", "Style", W.token)
        elseif inst:IsA("SpawnLocation") then
            emit(inst, push, "AllowTeamChangeOnTouch", "AllowTeamChangeOnTouch", W.bool)
            emit(inst, push, "Duration", "Duration", W.int)
            emit(inst, push, "Enabled", "Enabled", W.bool)
            emit(inst, push, "Neutral", "Neutral", W.bool)
            emit(inst, push, "TeamColor", "TeamColor", W.brickColor)
        elseif inst:IsA("VehicleSeat") then
            emit(inst, push, "Disabled", "Disabled", W.bool)
            emit(inst, push, "MaxSpeed", "MaxSpeed", W.float)
            emit(inst, push, "Torque", "Torque", W.float)
            emit(inst, push, "TurnSpeed", "TurnSpeed", W.float)
        elseif inst:IsA("Seat") then
            emit(inst, push, "Disabled", "Disabled", W.bool)
        end
        return
    end

    if inst:IsA("Model") then
        emit(inst, push, "LevelOfDetail", "LevelOfDetail", W.token)
        emit(inst, push, "ModelStreamingMode", "ModelStreamingMode", W.token)
        local pp = safeGet(inst, "PrimaryPart")
        W.ref(push, "PrimaryPart", pp, refMap)
        if inst:IsA("Tool") then
            emit(inst, push, "CanBeDropped", "CanBeDropped", W.bool)
            emit(inst, push, "Enabled", "Enabled", W.bool)
            emit(inst, push, "Grip", "Grip", W.cframe)
            emit(inst, push, "ManualActivationOnly", "ManualActivationOnly", W.bool)
            emit(inst, push, "RequiresHandle", "RequiresHandle", W.bool)
            emit(inst, push, "ToolTip", "ToolTip", W.string)
        end
        return
    end

    if includeScripts and inst:IsA("LuaSourceContainer") then
        if inst:IsA("Script") or inst:IsA("LocalScript") then
            emit(inst, push, "Disabled", "Disabled", W.bool)
        end
        if inst:IsA("Script") then
            emit(inst, push, "RunContext", "RunContext", W.token)
        end
        W.content(push, "LinkedSource", "")
        local src = getStudioLiteRawSource(inst)
        W.protectedString(push, "Source", src)
        return
    end

    if inst:IsA("SpecialMesh") or inst:IsA("FileMesh") then
        emit(inst, push, "MeshId", "MeshId", W.content)
        emit(inst, push, "TextureId", "TextureId", W.content)
        emit(inst, push, "MeshType", "MeshType", W.token)
        emit(inst, push, "Offset", "Offset", W.vector3)
        emit(inst, push, "Scale", "Scale", W.vector3)
        emit(inst, push, "VertexColor", "VertexColor", W.vector3)
        return
    end

    if inst:IsA("BlockMesh") or inst:IsA("CylinderMesh") then
        emit(inst, push, "Offset", "Offset", W.vector3)
        emit(inst, push, "Scale", "Scale", W.vector3)
        emit(inst, push, "VertexColor", "VertexColor", W.vector3)
        return
    end

    if inst:IsA("Decal") then
        emit(inst, push, "Color3", "Color3", W.color3)
        emit(inst, push, "Face", "Face", W.token)
        emit(inst, push, "Texture", "Texture", W.content)
        emit(inst, push, "Transparency", "Transparency", W.float)
        emit(inst, push, "ZIndex", "ZIndex", W.int)
        if inst:IsA("Texture") then
            emit(inst, push, "OffsetStudsU", "OffsetStudsU", W.float)
            emit(inst, push, "OffsetStudsV", "OffsetStudsV", W.float)
            emit(inst, push, "StudsPerTileU", "StudsPerTileU", W.float)
            emit(inst, push, "StudsPerTileV", "StudsPerTileV", W.float)
        end
        return
    end

    if inst:IsA("SurfaceAppearance") then
        emit(inst, push, "AlphaMode", "AlphaMode", W.token)
        emit(inst, push, "Color", "Color", W.color3)
        emit(inst, push, "ColorMap", "ColorMap", W.content)
        emit(inst, push, "MetalnessMap", "MetalnessMap", W.content)
        emit(inst, push, "NormalMap", "NormalMap", W.content)
        emit(inst, push, "RoughnessMap", "RoughnessMap", W.content)
        return
    end

    if inst:IsA("Attachment") then
        emit(inst, push, "CFrame", "CFrame", W.cframe)
        emit(inst, push, "Visible", "Visible", W.bool)
        return
    end

    if inst:IsA("WeldConstraint") then
        emit(inst, push, "Enabled", "Enabled", W.bool)
        local p0, p1 = safeGet(inst, "Part0"), safeGet(inst, "Part1")
        W.ref(push, "Part0Internal", p0, refMap)
        W.ref(push, "Part1Internal", p1, refMap)
        -- Offset relatif kedua part, supaya weld tetap nyambung saat dibuka
        if typeof(p0) == "Instance" and typeof(p1) == "Instance" then
            local ok0, rel0 = pcall(function() return p0.CFrame:ToObjectSpace(p1.CFrame) end)
            if ok0 then W.cframe(push, "CFrame0", rel0) end
            local ok1, rel1 = pcall(function() return p1.CFrame:ToObjectSpace(p0.CFrame) end)
            if ok1 then W.cframe(push, "CFrame1", rel1) end
        end
        return
    end

    if inst:IsA("JointInstance") then
        emit(inst, push, "C0", "C0", W.cframe)
        emit(inst, push, "C1", "C1", W.cframe)
        emit(inst, push, "Enabled", "Enabled", W.bool)
        W.ref(push, "Part0", safeGet(inst, "Part0"), refMap)
        W.ref(push, "Part1", safeGet(inst, "Part1"), refMap)
        return
    end

    if inst:IsA("Light") then
        emit(inst, push, "Brightness", "Brightness", W.float)
        emit(inst, push, "Color", "Color", W.color3)
        emit(inst, push, "Enabled", "Enabled", W.bool)
        emit(inst, push, "Range", "Range", W.float)
        emit(inst, push, "Shadows", "Shadows", W.bool)
        if inst:IsA("SpotLight") or inst:IsA("SurfaceLight") then
            emit(inst, push, "Angle", "Angle", W.float)
            emit(inst, push, "Face", "Face", W.token)
        end
        return
    end

    if inst:IsA("Sound") then
        emit(inst, push, "Looped", "Looped", W.bool)
        emit(inst, push, "PlaybackSpeed", "PlaybackSpeed", W.float)
        emit(inst, push, "Playing", "Playing", W.bool)
        emit(inst, push, "RollOffMaxDistance", "RollOffMaxDistance", W.float)
        emit(inst, push, "RollOffMinDistance", "RollOffMinDistance", W.float)
        emit(inst, push, "RollOffMode", "RollOffMode", W.token)
        emit(inst, push, "SoundId", "SoundId", W.content)
        emit(inst, push, "Volume", "Volume", W.float)
        return
    end

    if inst:IsA("ParticleEmitter") then
        emit(inst, push, "Acceleration", "Acceleration", W.vector3)
        emit(inst, push, "Brightness", "Brightness", W.float)
        emit(inst, push, "Color", "Color", W.colorSequence)
        emit(inst, push, "Drag", "Drag", W.float)
        emit(inst, push, "EmissionDirection", "EmissionDirection", W.token)
        emit(inst, push, "Enabled", "Enabled", W.bool)
        emit(inst, push, "Lifetime", "Lifetime", W.numberRange)
        emit(inst, push, "LightEmission", "LightEmission", W.float)
        emit(inst, push, "LightInfluence", "LightInfluence", W.float)
        emit(inst, push, "LockedToPart", "LockedToPart", W.bool)
        emit(inst, push, "Rate", "Rate", W.float)
        emit(inst, push, "Rotation", "Rotation", W.numberRange)
        emit(inst, push, "RotSpeed", "RotSpeed", W.numberRange)
        emit(inst, push, "Size", "Size", W.numberSequence)
        emit(inst, push, "Speed", "Speed", W.numberRange)
        emit(inst, push, "SpreadAngle", "SpreadAngle", W.vector2)
        emit(inst, push, "Texture", "Texture", W.content)
        emit(inst, push, "Transparency", "Transparency", W.numberSequence)
        emit(inst, push, "ZOffset", "ZOffset", W.float)
        return
    end

    if inst:IsA("Beam") then
        W.ref(push, "Attachment0", safeGet(inst, "Attachment0"), refMap)
        W.ref(push, "Attachment1", safeGet(inst, "Attachment1"), refMap)
        emit(inst, push, "Brightness", "Brightness", W.float)
        emit(inst, push, "Color", "Color", W.colorSequence)
        emit(inst, push, "CurveSize0", "CurveSize0", W.float)
        emit(inst, push, "CurveSize1", "CurveSize1", W.float)
        emit(inst, push, "Enabled", "Enabled", W.bool)
        emit(inst, push, "FaceCamera", "FaceCamera", W.bool)
        emit(inst, push, "LightEmission", "LightEmission", W.float)
        emit(inst, push, "LightInfluence", "LightInfluence", W.float)
        emit(inst, push, "Segments", "Segments", W.int)
        emit(inst, push, "Texture", "Texture", W.content)
        emit(inst, push, "TextureLength", "TextureLength", W.float)
        emit(inst, push, "TextureMode", "TextureMode", W.token)
        emit(inst, push, "TextureSpeed", "TextureSpeed", W.float)
        emit(inst, push, "Transparency", "Transparency", W.numberSequence)
        emit(inst, push, "Width0", "Width0", W.float)
        emit(inst, push, "Width1", "Width1", W.float)
        emit(inst, push, "ZOffset", "ZOffset", W.float)
        return
    end

    if inst:IsA("Highlight") then
        W.ref(push, "Adornee", safeGet(inst, "Adornee"), refMap)
        emit(inst, push, "DepthMode", "DepthMode", W.token)
        emit(inst, push, "Enabled", "Enabled", W.bool)
        emit(inst, push, "FillColor", "FillColor", W.color3)
        emit(inst, push, "FillTransparency", "FillTransparency", W.float)
        emit(inst, push, "OutlineColor", "OutlineColor", W.color3)
        emit(inst, push, "OutlineTransparency", "OutlineTransparency", W.float)
        return
    end

    if inst:IsA("SelectionBox") then
        W.ref(push, "Adornee", safeGet(inst, "Adornee"), refMap)
        emit(inst, push, "Color3", "Color3", W.color3)
        emit(inst, push, "LineThickness", "LineThickness", W.float)
        emit(inst, push, "SurfaceColor3", "SurfaceColor3", W.color3)
        emit(inst, push, "SurfaceTransparency", "SurfaceTransparency", W.float)
        emit(inst, push, "Transparency", "Transparency", W.float)
        emit(inst, push, "Visible", "Visible", W.bool)
        return
    end

    if inst:IsA("Fire") then
        emit(inst, push, "Color", "Color", W.color3)
        emit(inst, push, "Enabled", "Enabled", W.bool)
        emit(inst, push, "Heat", "Heat", W.float)
        emit(inst, push, "SecondaryColor", "SecondaryColor", W.color3)
        emit(inst, push, "Size", "Size", W.float)
        emit(inst, push, "TimeScale", "TimeScale", W.float)
        return
    end

    if inst:IsA("Smoke") then
        emit(inst, push, "Color", "Color", W.color3)
        emit(inst, push, "Enabled", "Enabled", W.bool)
        emit(inst, push, "Opacity", "Opacity", W.float)
        emit(inst, push, "RiseVelocity", "RiseVelocity", W.float)
        emit(inst, push, "Size", "Size", W.float)
        emit(inst, push, "TimeScale", "TimeScale", W.float)
        return
    end

    if inst:IsA("Sparkles") then
        emit(inst, push, "Enabled", "Enabled", W.bool)
        emit(inst, push, "SparkleColor", "SparkleColor", W.color3)
        emit(inst, push, "TimeScale", "TimeScale", W.float)
        return
    end

    if inst:IsA("ProximityPrompt") then
        emit(inst, push, "ActionText", "ActionText", W.string)
        emit(inst, push, "ClickablePrompt", "ClickablePrompt", W.bool)
        emit(inst, push, "Enabled", "Enabled", W.bool)
        emit(inst, push, "Exclusivity", "Exclusivity", W.token)
        emit(inst, push, "GamepadKeyCode", "GamepadKeyCode", W.token)
        emit(inst, push, "HoldDuration", "HoldDuration", W.float)
        emit(inst, push, "KeyboardKeyCode", "KeyboardKeyCode", W.token)
        emit(inst, push, "MaxActivationDistance", "MaxActivationDistance", W.float)
        emit(inst, push, "ObjectText", "ObjectText", W.string)
        emit(inst, push, "RequiresLineOfSight", "RequiresLineOfSight", W.bool)
        emit(inst, push, "Style", "Style", W.token)
        emit(inst, push, "UIOffset", "UIOffset", W.vector2)
        return
    end

    if inst:IsA("ClickDetector") then
        emit(inst, push, "CursorIcon", "CursorIcon", W.content)
        emit(inst, push, "MaxActivationDistance", "MaxActivationDistance", W.float)
        return
    end

    if inst:IsA("LayerCollector") then
        emit(inst, push, "Enabled", "Enabled", W.bool)
        if inst:IsA("BillboardGui") then
            emit(inst, push, "Active", "Active", W.bool)
            W.ref(push, "Adornee", safeGet(inst, "Adornee"), refMap)
            emit(inst, push, "AlwaysOnTop", "AlwaysOnTop", W.bool)
            emit(inst, push, "Brightness", "Brightness", W.float)
            emit(inst, push, "ClipsDescendants", "ClipsDescendants", W.bool)
            emit(inst, push, "ExtentsOffset", "ExtentsOffset", W.vector3)
            emit(inst, push, "ExtentsOffsetWorldSpace", "ExtentsOffsetWorldSpace", W.vector3)
            emit(inst, push, "LightInfluence", "LightInfluence", W.float)
            emit(inst, push, "MaxDistance", "MaxDistance", W.float)
            emit(inst, push, "Size", "Size", W.udim2)
            emit(inst, push, "StudsOffset", "StudsOffset", W.vector3)
            emit(inst, push, "StudsOffsetWorldSpace", "StudsOffsetWorldSpace", W.vector3)
        elseif inst:IsA("SurfaceGui") then
            emit(inst, push, "Active", "Active", W.bool)
            W.ref(push, "Adornee", safeGet(inst, "Adornee"), refMap)
            emit(inst, push, "AlwaysOnTop", "AlwaysOnTop", W.bool)
            emit(inst, push, "Brightness", "Brightness", W.float)
            emit(inst, push, "CanvasSize", "CanvasSize", W.vector2)
            emit(inst, push, "ClipsDescendants", "ClipsDescendants", W.bool)
            emit(inst, push, "Face", "Face", W.token)
            emit(inst, push, "LightInfluence", "LightInfluence", W.float)
            emit(inst, push, "PixelsPerStud", "PixelsPerStud", W.float)
            emit(inst, push, "SizingMode", "SizingMode", W.token)
            emit(inst, push, "ZIndexBehavior", "ZIndexBehavior", W.token)
        elseif inst:IsA("ScreenGui") then
            emit(inst, push, "DisplayOrder", "DisplayOrder", W.int)
            emit(inst, push, "IgnoreGuiInset", "IgnoreGuiInset", W.bool)
            emit(inst, push, "ResetOnSpawn", "ResetOnSpawn", W.bool)
            emit(inst, push, "ZIndexBehavior", "ZIndexBehavior", W.token)
        end
        return
    end

    if inst:IsA("GuiObject") then
        emit(inst, push, "Active", "Active", W.bool)
        emit(inst, push, "AnchorPoint", "AnchorPoint", W.vector2)
        emit(inst, push, "BackgroundColor3", "BackgroundColor3", W.color3)
        emit(inst, push, "BackgroundTransparency", "BackgroundTransparency", W.float)
        emit(inst, push, "BorderColor3", "BorderColor3", W.color3)
        emit(inst, push, "BorderSizePixel", "BorderSizePixel", W.int)
        emit(inst, push, "ClipsDescendants", "ClipsDescendants", W.bool)
        emit(inst, push, "LayoutOrder", "LayoutOrder", W.int)
        emit(inst, push, "Position", "Position", W.udim2)
        emit(inst, push, "Rotation", "Rotation", W.float)
        emit(inst, push, "Size", "Size", W.udim2)
        emit(inst, push, "Visible", "Visible", W.bool)
        emit(inst, push, "ZIndex", "ZIndex", W.int)
        if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
            emit(inst, push, "FontFace", "FontFace", W.font)
            emit(inst, push, "RichText", "RichText", W.bool)
            emit(inst, push, "Text", "Text", W.string)
            emit(inst, push, "TextColor3", "TextColor3", W.color3)
            emit(inst, push, "TextScaled", "TextScaled", W.bool)
            emit(inst, push, "TextSize", "TextSize", W.float)
            emit(inst, push, "TextStrokeColor3", "TextStrokeColor3", W.color3)
            emit(inst, push, "TextStrokeTransparency", "TextStrokeTransparency", W.float)
            emit(inst, push, "TextTransparency", "TextTransparency", W.float)
            emit(inst, push, "TextWrapped", "TextWrapped", W.bool)
            emit(inst, push, "TextXAlignment", "TextXAlignment", W.token)
            emit(inst, push, "TextYAlignment", "TextYAlignment", W.token)
        end
        if inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
            emit(inst, push, "Image", "Image", W.content)
            emit(inst, push, "ImageColor3", "ImageColor3", W.color3)
            emit(inst, push, "ImageTransparency", "ImageTransparency", W.float)
            emit(inst, push, "ScaleType", "ScaleType", W.token)
        end
        return
    end

    if inst:IsA("UICorner") then
        emit(inst, push, "CornerRadius", "CornerRadius", W.udim)
    elseif inst:IsA("UIStroke") then
        emit(inst, push, "ApplyStrokeMode", "ApplyStrokeMode", W.token)
        emit(inst, push, "Color", "Color", W.color3)
        emit(inst, push, "Enabled", "Enabled", W.bool)
        emit(inst, push, "LineJoinMode", "LineJoinMode", W.token)
        emit(inst, push, "Thickness", "Thickness", W.float)
        emit(inst, push, "Transparency", "Transparency", W.float)
    elseif inst:IsA("UIGradient") then
        emit(inst, push, "Color", "Color", W.colorSequence)
        emit(inst, push, "Enabled", "Enabled", W.bool)
        emit(inst, push, "Offset", "Offset", W.vector2)
        emit(inst, push, "Rotation", "Rotation", W.float)
        emit(inst, push, "Transparency", "Transparency", W.numberSequence)
    elseif inst:IsA("UIAspectRatioConstraint") then
        emit(inst, push, "AspectRatio", "AspectRatio", W.float)
        emit(inst, push, "AspectType", "AspectType", W.token)
        emit(inst, push, "DominantAxis", "DominantAxis", W.token)
    elseif inst:IsA("UIScale") then
        emit(inst, push, "Scale", "Scale", W.float)
    elseif inst:IsA("StringValue") then
        emit(inst, push, "Value", "Value", W.string)
    elseif inst:IsA("BoolValue") then
        emit(inst, push, "Value", "Value", W.bool)
    elseif inst:IsA("IntValue") then
        emit(inst, push, "Value", "Value", W.int64)
    elseif inst:IsA("NumberValue") then
        emit(inst, push, "Value", "Value", W.double)
    elseif inst:IsA("Color3Value") then
        emit(inst, push, "Value", "Value", W.color3)
    elseif inst:IsA("Vector3Value") then
        emit(inst, push, "Value", "Value", W.vector3)
    elseif inst:IsA("CFrameValue") then
        emit(inst, push, "Value", "Value", W.cframe)
    elseif inst:IsA("BrickColorValue") then
        emit(inst, push, "Value", "Value", W.brickColor)
    elseif inst:IsA("ObjectValue") then
        W.ref(push, "Value", safeGet(inst, "Value"), refMap)
    end
end

--// ================= UI =================
local function mk(cls, props, parent)
    local o = Instance.new(cls)
    for k, v in pairs(props) do o[k] = v end
    if parent then o.Parent = parent end
    return o
end
local function corner(o, r) return mk("UICorner", { CornerRadius = UDim.new(0, r) }, o) end
local function stroke(o, col, th) return mk("UIStroke", { Color = col or C.stroke, Thickness = th or 1 }, o) end
local function label(parent, props)
    props.BackgroundTransparency = 1
    props.Font = props.Font or Enum.Font.Gotham
    props.TextColor3 = props.TextColor3 or C.text
    props.TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left
    return mk("TextLabel", props, parent)
end

local Screen = mk("ScreenGui", {
    Name = CFG.GuiName, ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling, IgnoreGuiInset = true,
}, guiParent)

local Main = mk("Frame", {
    Name = "Main",
    Size = UDim2.new(0, CFG.BaseW, 0, CFG.BaseH),
    Position = UDim2.new(0.5, -CFG.BaseW / 2, 0.5, -CFG.BaseH / 2),
    BackgroundColor3 = C.bg, BackgroundTransparency = 0.03,
    BorderSizePixel = 0, Active = true,
}, Screen)
corner(Main, 18)
local MainStroke = stroke(Main, C.stroke, 1.5)
mk("UIGradient", {
    Color = ColorSequence.new(Color3.fromHex("#14161C"), Color3.fromHex("#0A0B0E")),
    Rotation = 90,
}, Main)

local MainScale = mk("UIScale", { Scale = 1 }, Main)

do
    local cam = workspace.CurrentCamera
    if cam then
        local vp = cam.ViewportSize
        MainScale.Scale = math.clamp(math.min(vp.X / 580, vp.Y / 340), 0.55, 1.0)
    end
end

-- Animasi: garis tepi bercahaya berputar + kilau cahaya yang melintas
local StrokeGrad = mk("UIGradient", {
    Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, C.stroke),
        ColorSequenceKeypoint.new(0.5, C.accent),
        ColorSequenceKeypoint.new(1, C.stroke),
    }),
    Rotation = 0,
}, MainStroke)

local StrokeTween = TweenService:Create(
    StrokeGrad,
    TweenInfo.new(5, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1),
    { Rotation = 360 }
)

local Shine = mk("Frame", {
    Name = "Shine", Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
    BorderSizePixel = 0, ClipsDescendants = true, ZIndex = 10, Active = false,
}, Main)
local Streak = mk("Frame", {
    Size = UDim2.new(0, 90, 1.8, 0), AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(-0.3, 0, 0.5, 0), Rotation = 18,
    BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0,
    BorderSizePixel = 0, ZIndex = 10, Active = false,
}, Shine)
mk("UIGradient", {
    Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 1),
        NumberSequenceKeypoint.new(0.5, 0.82),
        NumberSequenceKeypoint.new(1, 1),
    }),
}, Streak)

local function applyAnim()
    Shine.Visible = STATE.anim
    if STATE.anim then
        StrokeTween:Play()
    else
        StrokeTween:Pause()
        StrokeGrad.Rotation = 0
    end
end
applyAnim()

task.spawn(function()
    while Screen.Parent do
        if STATE.anim and Main.Visible then
            Streak.Position = UDim2.new(-0.2, 0, 0.5, 0)
            local tw = TweenService:Create(
                Streak,
                TweenInfo.new(1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
                { Position = UDim2.new(1.2, 0, 0.5, 0) }
            )
            tw:Play()
            tw.Completed:Wait()
        end
        local waited = 0
        while waited < 2.4 and Screen.Parent do
            task.wait(0.2)
            waited += 0.2
        end
    end
end)

-- Header
local Header = mk("Frame", {
    Size = UDim2.new(1, 0, 0, 46), BackgroundTransparency = 1, Active = true,
}, Main)
local Logo = mk("TextLabel", {
    Size = UDim2.new(0, 30, 0, 30), Position = UDim2.new(0, 12, 0, 8),
    BackgroundColor3 = C.accent, Text = "H", TextColor3 = C.bg,
    Font = Enum.Font.GothamBlack, TextSize = 16, BorderSizePixel = 0,
}, Header)
corner(Logo, 15)
label(Header, {
    Size = UDim2.new(0, 220, 0, 20), Position = UDim2.new(0, 50, 0, 5),
    Text = CFG.Title, Font = Enum.Font.GothamBlack, TextSize = 16,
})
label(Header, {
    Size = UDim2.new(0, 240, 0, 14), Position = UDim2.new(0, 50, 0, 25),
    Text = CFG.Sub, TextColor3 = C.sub, TextSize = 9, Font = Enum.Font.GothamBold,
})

local SizeBtn = mk("TextButton", {
    Size = UDim2.new(0, 50, 0, 32), Position = UDim2.new(1, -128, 0, 7),
    BackgroundColor3 = C.card, Text = "100%", TextColor3 = C.text,
    Font = Enum.Font.GothamBold, TextSize = 10, BorderSizePixel = 0,
}, Header)
corner(SizeBtn, 10); stroke(SizeBtn)

local MinBtn = mk("TextButton", {
    Size = UDim2.new(0, 32, 0, 32), Position = UDim2.new(1, -74, 0, 7),
    BackgroundColor3 = C.card, Text = "–", TextColor3 = C.text,
    Font = Enum.Font.GothamBold, TextSize = 16, BorderSizePixel = 0,
}, Header)
corner(MinBtn, 10); stroke(MinBtn)
local CloseBtn = mk("TextButton", {
    Size = UDim2.new(0, 32, 0, 32), Position = UDim2.new(1, -40, 0, 7),
    BackgroundColor3 = C.card, Text = "X", TextColor3 = C.text,
    Font = Enum.Font.GothamBold, TextSize = 12, BorderSizePixel = 0,
}, Header)
corner(CloseBtn, 10); stroke(CloseBtn)

-- Atur ukuran panel
local function setUserScale(s)
    s = math.clamp(s, CFG.MinScale, CFG.MaxScale)
    MainScale.Scale = s
    SizeBtn.Text = string.format("%d%%", math.floor(s * 100 + 0.5))
end
setUserScale(MainScale.Scale)

local presets = { 0.5, 0.75, 1.0 }
SizeBtn.MouseButton1Click:Connect(function()
    local cur = MainScale.Scale
    local nextVal = presets[1]
    for _, p in ipairs(presets) do
        if cur < p - 0.02 then nextVal = p break end
        nextVal = presets[1]
    end
    setUserScale(nextVal)
end)

-- Floating button
local FloatBtn = mk("TextButton", {
    Name = "FloatBtn", Size = UDim2.new(0, 46, 0, 46), Position = UDim2.new(0, 18, 0.45, 0),
    BackgroundColor3 = C.bg, BorderSizePixel = 0, Text = "HA", TextColor3 = C.text,
    Font = Enum.Font.GothamBlack, TextSize = 14, Visible = false, AutoButtonColor = false,
}, Screen)
corner(FloatBtn, 23); stroke(FloatBtn, C.accent, 1.5)

local function makeDraggable(handle, target, scaleObj, onClickNoDrag)
    local dragging, dragInput, dragStart, startPos, moved = false, nil, nil, nil, 0
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = target.Position
            moved = 0
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    if dragging and onClickNoDrag and moved < 8 then onClickNoDrag() end
                    dragging = false
                end
            end)
        end
    end)
    handle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and input == dragInput and dragStart and startPos then
            local sc = (scaleObj and scaleObj.Scale > 0) and scaleObj.Scale or 1
            local d = input.Position - dragStart
            moved = math.max(moved, d.Magnitude)
            target.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + (d.X / sc),
                startPos.Y.Scale, startPos.Y.Offset + (d.Y / sc)
            )
        end
    end)
end

makeDraggable(Header, Main, MainScale)
makeDraggable(FloatBtn, FloatBtn, nil, function()
    Main.Visible = true
    FloatBtn.Visible = false
end)
MinBtn.MouseButton1Click:Connect(function()
    Main.Visible = false
    FloatBtn.Visible = true
end)
CloseBtn.MouseButton1Click:Connect(function()
    STATE.cancel = true
    Screen:Destroy()
end)

-- Sidebar
local Side = mk("Frame", {
    Size = UDim2.new(0, 128, 0, 206), Position = UDim2.new(0, 10, 0, 52),
    BackgroundColor3 = C.side, BorderSizePixel = 0,
}, Main)
corner(Side, 14); stroke(Side)

local Brand = mk("Frame", {
    Size = UDim2.new(1, -16, 0, 36), Position = UDim2.new(0, 8, 0, 8),
    BackgroundColor3 = C.card2, BorderSizePixel = 0,
}, Side)
corner(Brand, 18)
local BrandDot = mk("TextLabel", {
    Size = UDim2.new(0, 26, 0, 26), Position = UDim2.new(0, 5, 0, 5),
    BackgroundColor3 = C.accent, Text = "H", TextColor3 = C.bg,
    Font = Enum.Font.GothamBlack, TextSize = 12, BorderSizePixel = 0,
}, Brand)
corner(BrandDot, 13)
label(Brand, {
    Size = UDim2.new(1, -38, 1, 0), Position = UDim2.new(0, 36, 0, 0),
    Text = "HIROxALEX", Font = Enum.Font.GothamBlack, TextSize = 11,
    TextTruncate = Enum.TextTruncate.AtEnd,
})

label(Side, {
    Size = UDim2.new(1, -16, 0, 14), Position = UDim2.new(0, 12, 0, 54),
    Text = "MENU", TextColor3 = C.sub, TextSize = 9, Font = Enum.Font.GothamBold,
})

local tabButtons, pages = {}, {}
local function showTab(name)
    for n, p in pairs(pages) do p.Visible = (n == name) end
    for n, b in pairs(tabButtons) do
        local on = (n == name)
        b.BackgroundColor3 = on and C.card2 or C.side
        b.TextColor3 = on and C.text or C.sub
    end
end
local function makeTab(name, text, y)
    local b = mk("TextButton", {
        Size = UDim2.new(1, -16, 0, 34), Position = UDim2.new(0, 8, 0, y),
        BackgroundColor3 = C.side, BorderSizePixel = 0, Text = "   " .. text,
        TextColor3 = C.sub, Font = Enum.Font.GothamBold, TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left, AutoButtonColor = false,
    }, Side)
    corner(b, 10)
    tabButtons[name] = b
    b.MouseButton1Click:Connect(function() showTab(name) end)
end
makeTab("dash", "D   Dashboard", 72)
makeTab("opsi", "O   Opsi", 110)

label(Side, {
    Size = UDim2.new(1, -16, 0, 30), Position = UDim2.new(0, 12, 1, -36),
    Text = "Server script tidak bisa diambil dari client", TextColor3 = C.sub,
    TextSize = 8, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
})

-- Area konten
local Content = mk("Frame", {
    Size = UDim2.new(0, 384, 0, 206), Position = UDim2.new(0, 146, 0, 52),
    BackgroundTransparency = 1,
}, Main)

-- Search + user card
local SearchWrap = mk("Frame", {
    Size = UDim2.new(0, 246, 0, 30), BackgroundColor3 = C.card, BorderSizePixel = 0,
}, Content)
corner(SearchWrap, 15); stroke(SearchWrap)
label(SearchWrap, {
    Size = UDim2.new(0, 22, 1, 0), Position = UDim2.new(0, 10, 0, 0),
    Text = "Q", Font = Enum.Font.GothamBlack, TextSize = 12, TextColor3 = C.sub,
})
local SearchBox = mk("TextBox", {
    Size = UDim2.new(1, -40, 1, 0), Position = UDim2.new(0, 32, 0, 0),
    BackgroundTransparency = 1, Text = "", PlaceholderText = "Cari objek...",
    PlaceholderColor3 = C.sub, TextColor3 = C.text, Font = Enum.Font.Gotham,
    TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false,
}, SearchWrap)

local UserCard = mk("Frame", {
    Size = UDim2.new(0, 132, 0, 30), Position = UDim2.new(1, -132, 0, 0),
    BackgroundColor3 = C.card, BorderSizePixel = 0,
}, Content)
corner(UserCard, 15); stroke(UserCard)
local Avatar = mk("ImageLabel", {
    Size = UDim2.new(0, 22, 0, 22), Position = UDim2.new(0, 4, 0, 4),
    BackgroundColor3 = C.card2, BorderSizePixel = 0, Image = "",
}, UserCard)
corner(Avatar, 11)
label(UserCard, {
    Size = UDim2.new(1, -34, 0, 14), Position = UDim2.new(0, 30, 0, 3),
    Text = LP and LP.DisplayName or "Player", Font = Enum.Font.GothamBold, TextSize = 9,
    TextTruncate = Enum.TextTruncate.AtEnd,
})
label(UserCard, {
    Size = UDim2.new(1, -34, 0, 12), Position = UDim2.new(0, 30, 0, 15),
    Text = "@" .. (LP and LP.Name or "player"), TextColor3 = C.sub, TextSize = 8,
    TextTruncate = Enum.TextTruncate.AtEnd,
})
task.spawn(function()
    if not LP then return end
    local ok, img = pcall(function()
        return Players:GetUserThumbnailAsync(LP.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
    end)
    if ok and img then Avatar.Image = img end
end)

-- Page: Dashboard
local PageDash = mk("Frame", {
    Size = UDim2.new(1, 0, 0, 168), Position = UDim2.new(0, 0, 0, 38), BackgroundTransparency = 1,
}, Content)
pages.dash = PageDash

local ListFrame = mk("ScrollingFrame", {
    Size = UDim2.new(0, 222, 0, 168), BackgroundColor3 = C.card, BorderSizePixel = 0,
    ScrollBarThickness = 3, ScrollBarImageColor3 = C.card2,
    AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(0, 0, 0, 0),
}, PageDash)
corner(ListFrame, 12); stroke(ListFrame)
mk("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, ListFrame)
mk("UIPadding", {
    PaddingTop = UDim.new(0, 5), PaddingBottom = UDim.new(0, 5),
    PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 6),
}, ListFrame)

local Right = mk("Frame", {
    Size = UDim2.new(0, 154, 0, 168), Position = UDim2.new(0, 230, 0, 0), BackgroundTransparency = 1,
}, PageDash)
label(Right, {
    Size = UDim2.new(1, 0, 0, 12), Text = "NAMA FILE", TextColor3 = C.sub,
    TextSize = 9, Font = Enum.Font.GothamBold,
})
local NameBox = mk("TextBox", {
    Size = UDim2.new(0, 98, 0, 26), Position = UDim2.new(0, 0, 0, 15),
    BackgroundColor3 = C.card, BorderSizePixel = 0, Text = CFG.DefaultName,
    PlaceholderText = "NamaMap", TextColor3 = C.text, PlaceholderColor3 = C.sub,
    Font = Enum.Font.Code, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
    ClearTextOnFocus = false,
}, Right)
corner(NameBox, 9); stroke(NameBox)
mk("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 4) }, NameBox)
local ExtBtn = mk("TextButton", {
    Size = UDim2.new(0, 52, 0, 26), Position = UDim2.new(1, -52, 0, 15),
    BackgroundColor3 = C.card2, BorderSizePixel = 0, Text = STATE.ext,
    TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 11,
}, Right)
corner(ExtBtn, 9); stroke(ExtBtn)

local ModeBtn = mk("TextButton", {
    Size = UDim2.new(1, 0, 0, 24), Position = UDim2.new(0, 0, 0, 46),
    BackgroundColor3 = C.card2, BorderSizePixel = 0, Text = "MODE: " .. MODE_LABEL.map,
    TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 9,
}, Right)
corner(ModeBtn, 8); stroke(ModeBtn)

local ExtractBtn = mk("TextButton", {
    Size = UDim2.new(1, 0, 0, 38), Position = UDim2.new(0, 0, 0, 76),
    BackgroundColor3 = C.accent, BorderSizePixel = 0, Text = "EXTRACT MAP",
    TextColor3 = C.bg, Font = Enum.Font.GothamBlack, TextSize = 12,
}, Right)
corner(ExtractBtn, 12)

local DumpBtn = mk("TextButton", {
    Size = UDim2.new(1, 0, 0, 22), Position = UDim2.new(0, 0, 0, 120),
    BackgroundColor3 = C.card2, BorderSizePixel = 0, Text = "DUMP SCRIPT (.lua)",
    TextColor3 = C.text, Font = Enum.Font.GothamBold, TextSize = 9,
}, Right)
corner(DumpBtn, 8); stroke(DumpBtn)

local StopBtn = mk("TextButton", {
    Size = UDim2.new(1, 0, 0, 22), Position = UDim2.new(0, 0, 0, 146),
    BackgroundColor3 = C.card, BorderSizePixel = 0, Text = "STOP",
    TextColor3 = C.sub, Font = Enum.Font.GothamBold, TextSize = 9,
}, Right)
corner(StopBtn, 8); stroke(StopBtn)

-- Page: Opsi (bisa di-scroll)
local PageOpsi = mk("ScrollingFrame", {
    Size = UDim2.new(1, 0, 0, 168), Position = UDim2.new(0, 0, 0, 38),
    BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false,
    ScrollBarThickness = 3, ScrollBarImageColor3 = C.card2,
    AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(0, 0, 0, 0),
}, Content)
pages.opsi = PageOpsi

local function makeToggleCard(col, row, title, desc, key, onChange)
    local card = mk("TextButton", {
        Size = UDim2.new(0, 187, 0, 50), Position = UDim2.new(0, col * 197, 0, row * 58),
        BackgroundColor3 = C.card, BorderSizePixel = 0, Text = "", AutoButtonColor = false,
    }, PageOpsi)
    corner(card, 12)
    local st = stroke(card)
    label(card, {
        Size = UDim2.new(1, -62, 0, 16), Position = UDim2.new(0, 12, 0, 8),
        Text = title, Font = Enum.Font.GothamBold, TextSize = 11,
    })
    label(card, {
        Size = UDim2.new(1, -62, 0, 22), Position = UDim2.new(0, 12, 0, 24),
        Text = desc, TextColor3 = C.sub, TextSize = 8, TextWrapped = true,
        TextYAlignment = Enum.TextYAlignment.Top,
    })
    local pill = mk("TextLabel", {
        Size = UDim2.new(0, 40, 0, 20), Position = UDim2.new(1, -50, 0.5, -10),
        BorderSizePixel = 0, Font = Enum.Font.GothamBold, TextSize = 9,
    }, card)
    corner(pill, 10)
    local function paint()
        local v = STATE[key]
        pill.Text = v and "ON" or "OFF"
        pill.BackgroundColor3 = v and C.accent or C.card2
        pill.TextColor3 = v and C.bg or C.sub
        st.Color = v and C.accent or C.stroke
    end
    paint()
    card.MouseButton1Click:Connect(function()
        STATE[key] = not STATE[key]
        paint()
        if onChange then onChange(STATE[key]) end
    end)
end
makeToggleCard(0, 0, "SCRIPT", "Ikutkan isi script ke file", "includeScripts")
makeToggleCard(1, 0, "SKIP KARAKTER", "Lewati karakter pemain", "skipChars")
makeToggleCard(0, 1, "ANCHOR", "Paksa semua part Anchored (MAP)", "forceAnchor")
makeToggleCard(1, 1, "SERVICE", "ReplicatedStorage, StarterGui, dll", "includeServices")
makeToggleCard(0, 2, "SCRIPT EXTRA", "Script nil & yang sedang jalan", "includeExtra")
makeToggleCard(1, 2, "HANYA ANCHORED", "Buang part yang tidak Anchored", "onlyAnchored")
makeToggleCard(0, 3, "ANIMASI", "Cahaya lewat & garis tepi bergerak", "anim", function()
    applyAnim()
end)
makeToggleCard(1, 3, "DECOMPILE OFF", "Tanpa decompile script (PLACE)", "fy_noscripts")
makeToggleCard(0, 4, "CACHE", "Pakai cache script (PLACE)", "fy_cache")
makeToggleCard(1, 4, "BYTECODE", "Simpan bytecode script (PLACE)", "fy_bytecode")
makeToggleCard(0, 5, "IGNORE DEFAULT", "Lewati properti default (PLACE)", "fy_defaults")
makeToggleCard(1, 5, "SAFE MODE", "Kick dulu sebelum save (PLACE)", "fy_safe")

-- Kartu URL library (opsional, mode PLACE)
do
    local card = mk("Frame", {
        Size = UDim2.new(0, 384, 0, 52), Position = UDim2.new(0, 0, 0, 6 * 58),
        BackgroundColor3 = C.card, BorderSizePixel = 0,
    }, PageOpsi)
    corner(card, 12); stroke(card)
    label(card, {
        Size = UDim2.new(1, -24, 0, 14), Position = UDim2.new(0, 12, 0, 6),
        Text = "URL LIBRARY (opsional, mode PLACE)", Font = Enum.Font.GothamBold, TextSize = 10,
    })
    local urlBox = mk("TextBox", {
        Size = UDim2.new(1, -24, 0, 24), Position = UDim2.new(0, 12, 0, 24),
        BackgroundColor3 = C.card2, BorderSizePixel = 0, Text = STATE.fyUrl,
        PlaceholderText = "kosong = pakai saveinstance bawaan executor", PlaceholderColor3 = C.sub,
        TextColor3 = C.text, Font = Enum.Font.Code, TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, card)
    corner(urlBox, 8)
    mk("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, urlBox)
    urlBox.FocusLost:Connect(function()
        local t = string.gsub(urlBox.Text or "", "%s+", "")
        STATE.fyUrl = t
        urlBox.Text = t
    end)
end

showTab("dash")

-- Status bar
local StatusBar = mk("Frame", {
    Size = UDim2.new(1, -20, 0, 38), Position = UDim2.new(0, 10, 1, -46),
    BackgroundColor3 = C.card, BorderSizePixel = 0, ClipsDescendants = true,
}, Main)
corner(StatusBar, 14); stroke(StatusBar)
local Dot = mk("Frame", {
    Size = UDim2.new(0, 12, 0, 12), Position = UDim2.new(0, 12, 0.5, -6),
    BackgroundColor3 = hasWrite and C.ok or C.bad, BorderSizePixel = 0,
}, StatusBar)
corner(Dot, 6)
local StatusLbl = label(StatusBar, {
    Size = UDim2.new(1, -72, 1, -4), Position = UDim2.new(0, 32, 0, 0),
    Text = hasWrite and "SIAP · Pilih mode & target lalu tekan tombol utama" or "ERROR · Executor tidak mendukung writefile()",
    Font = Enum.Font.GothamBold, TextSize = 9, TextWrapped = true,
    TextTruncate = Enum.TextTruncate.AtEnd,
})
local ProgBg = mk("Frame", {
    Size = UDim2.new(1, 0, 0, 3), Position = UDim2.new(0, 0, 1, -3),
    BackgroundColor3 = C.card2, BorderSizePixel = 0,
}, StatusBar)
local ProgFill = mk("Frame", {
    Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = C.accent, BorderSizePixel = 0,
}, ProgBg)

-- Handle resize (pojok kanan bawah)
local ResizeHandle = mk("TextButton", {
    Name = "ResizeHandle", Size = UDim2.new(0, 34, 0, 34), Position = UDim2.new(1, -34, 1, -34),
    BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 20,
}, Main)
for k = -1, 1 do
    mk("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.new(0, 14, 0, 2),
        Position = UDim2.new(0.5, 3 + k * 4, 0.5, 3 + k * 4), Rotation = -45,
        BackgroundColor3 = C.accent, BorderSizePixel = 0, ZIndex = 21,
    }, ResizeHandle)
end

do
    local dragging, dragInput, dragStart, startScale = false, nil, nil, 1
    ResizeHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startScale = MainScale.Scale
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end)
    ResizeHandle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and input == dragInput and dragStart then
            local d = input.Position - dragStart
            local delta = ((d.X / CFG.BaseW) + (d.Y / CFG.BaseH)) / 2
            setUserScale(startScale + delta)
        end
    end)
end

local function setStatus(msg, color, frac)
    StatusLbl.Text = msg
    local col = color or C.text
    Dot.BackgroundColor3 = (color == C.text or color == nil) and C.warn or col
    if color == C.ok or color == C.bad then Dot.BackgroundColor3 = color end
    if frac ~= nil then
        ProgFill.Size = UDim2.new(math.clamp(frac, 0, 1), 0, 1, 0)
    end
end

--// Mode & tombol utama
local function idleStartText()
    return (STATE.mode == "map") and "EXTRACT MAP" or "SAVE PLACE"
end

local function refreshMode()
    ModeBtn.Text = "MODE: " .. MODE_LABEL[STATE.mode]
    ExtBtn.Text = (STATE.mode == "map") and STATE.ext or ".rbxlx"
    if not STATE.running then ExtractBtn.Text = idleStartText() end
end

ModeBtn.MouseButton1Click:Connect(function()
    if STATE.running then return end
    local idx = table.find(MODE_ORDER, STATE.mode) or 1
    STATE.mode = MODE_ORDER[idx % #MODE_ORDER + 1]
    refreshMode()
end)

ExtBtn.MouseButton1Click:Connect(function()
    if STATE.mode ~= "map" then return end
    STATE.ext = (STATE.ext == ".rbxm") and ".rbxmx" or ".rbxm"
    ExtBtn.Text = STATE.ext
end)

--// Daftar target
local rowButtons = {}

local function paintListSelection()
    for inst, btn in pairs(rowButtons) do
        local active = (inst == "FULL" and STATE.fullWorkspace)
            or (inst ~= "FULL" and not STATE.fullWorkspace and STATE.selected[inst])
        btn.BackgroundColor3 = active and C.card2 or C.card
        btn.TextColor3 = active and C.text or C.sub
    end
end

local function applyFilter()
    local q = string.lower(SearchBox.Text or "")
    for inst, btn in pairs(rowButtons) do
        if inst == "FULL" then
            btn.Visible = true
        else
            btn.Visible = (q == "") or (string.find(string.lower(btn.Text), q, 1, true) ~= nil)
        end
    end
end
SearchBox:GetPropertyChangedSignal("Text"):Connect(applyFilter)

local function populateTargetList()
    for _, child in ipairs(ListFrame:GetChildren()) do
        if child:IsA("TextButton") then child:Destroy() end
    end
    rowButtons = {}

    local charSet = STATE.skipChars and getCharacterSet() or {}

    local fullBtn = mk("TextButton", {
        Size = UDim2.new(1, 0, 0, 26), BorderSizePixel = 0, LayoutOrder = 0,
        Text = "  [FULL WORKSPACE]", Font = Enum.Font.GothamBold, TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left, AutoButtonColor = false,
    }, ListFrame)
    corner(fullBtn, 8)
    rowButtons["FULL"] = fullBtn
    fullBtn.MouseButton1Click:Connect(function()
        STATE.fullWorkspace = true
        STATE.selected = {}
        paintListSelection()
    end)

    local idx = 1
    for _, obj in ipairs(workspace:GetChildren()) do
        if not SKIP_CLASSES[obj.ClassName] and not charSet[obj] then
            local b = mk("TextButton", {
                Size = UDim2.new(1, 0, 0, 26), BorderSizePixel = 0, LayoutOrder = idx,
                Text = "  [" .. obj.ClassName .. "] " .. obj.Name,
                Font = Enum.Font.Gotham, TextSize = 10,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd, AutoButtonColor = false,
            }, ListFrame)
            corner(b, 8)
            rowButtons[obj] = b
            b.MouseButton1Click:Connect(function()
                STATE.fullWorkspace = false
                if STATE.selected[obj] then STATE.selected[obj] = nil else STATE.selected[obj] = true end
                local any = false
                for _ in pairs(STATE.selected) do any = true break end
                if not any then STATE.fullWorkspace = true end
                paintListSelection()
            end)
            idx += 1
        end
    end

    for inst in pairs(STATE.selected) do
        if inst.Parent ~= workspace then STATE.selected[inst] = nil end
    end
    local any = false
    for _ in pairs(STATE.selected) do any = true break end
    if not any then STATE.fullWorkspace = true end

    paintListSelection()
    applyFilter()
end

--// Service virtual folder
local function getServiceSources()
    local list = {}
    local function add(lbl, getter)
        local ok, svc = pcall(getter)
        list[#list + 1] = { label = lbl, inst = (ok and typeof(svc) == "Instance") and svc or nil }
    end
    add("ReplicatedStorage", function() return game:GetService("ReplicatedStorage") end)
    add("ReplicatedFirst", function() return game:GetService("ReplicatedFirst") end)
    add("StarterGui", function() return game:GetService("StarterGui") end)
    add("StarterPack", function() return game:GetService("StarterPack") end)
    add("StarterPlayer", function() return game:GetService("StarterPlayer") end)
    add("ServerStorage", function() return game:GetService("ServerStorage") end)
    add("ServerScriptService", function() return game:GetService("ServerScriptService") end)
    return list
end

--// Kumpulkan script (game + nil + yang sedang jalan)
local CorePk
pcall(function() CorePk = game:GetService("CorePackages") end)

local function isBlocked(o, charSet)
    local ok, res = pcall(function()
        if o:IsDescendantOf(CoreGui) or o:IsDescendantOf(Screen) then return true end
        if CorePk and o:IsDescendantOf(CorePk) then return true end
        for c in pairs(charSet) do
            if o:IsDescendantOf(c) then return true end
        end
        return false
    end)
    return ok and res
end

local function collectScripts(includeGame)
    local seen, list = {}, {}
    local charSet = STATE.skipChars and getCharacterSet() or {}
    local function add(o)
        if typeof(o) ~= "Instance" or seen[o] then return end
        local ok, isS = pcall(function() return o:IsA("LuaSourceContainer") end)
        if not ok or not isS then return end
        seen[o] = true
        if isBlocked(o, charSet) then return end
        list[#list + 1] = o
    end
    if includeGame then
        for _, o in ipairs(game:GetDescendants()) do add(o) end
    end
    if type(getnilinstances) == "function" then
        pcall(function() for _, o in ipairs(getnilinstances()) do add(o) end end)
    end
    if type(getscripts) == "function" then
        pcall(function() for _, o in ipairs(getscripts()) do add(o) end end)
    end
    if type(getloadedmodules) == "function" then
        pcall(function() for _, o in ipairs(getloadedmodules()) do add(o) end end)
    end
    return list
end

local function setBusy(busy, which)
    STATE.running = busy
    STATE.job = busy and which or nil
    if not busy then STATE.cancel = false end
    local working = busy and (which == "map" or which == "place")
    ExtractBtn.Text = working and "WORKING..." or idleStartText()
    ExtractBtn.BackgroundColor3 = working and C.card2 or C.accent
    ExtractBtn.TextColor3 = working and C.sub or C.bg
    DumpBtn.Text = (busy and which == "dump") and "MENYIMPAN..." or "DUMP SCRIPT (.lua)"
end

local function ensureDir()
    local outDir = CFG.ExportDir
    local dirReady = true
    if hasMakeFolder then
        local exists = hasIsFolder and pcall(isfolder, outDir) and isfolder(outDir)
        if not exists then dirReady = pcall(makefolder, outDir) end
    end
    return dirReady and (outDir .. "/") or ""
end

--// DUMP SCRIPT -> file teks
local function runDump()
    if STATE.running then return end
    if not hasWrite then
        setStatus("ERROR · Executor tidak mendukung writefile()", C.bad, 0)
        return
    end
    setBusy(true, "dump")
    task.spawn(function()
        local ok, res = pcall(function()
            setStatus("Mengumpulkan script...", C.text, 0.1)
            local list = collectScripts(true)
            if #list == 0 then error("Tidak ada script ditemukan.") end
            local out, stat, gagal = {}, { Source = 0, RAW = 0, decompile = 0, gagal = 0 }, {}
            for i, o in ipairs(list) do
                if STATE.cancel then error("Dibatalkan pengguna.") end
                local okP, path = pcall(function() return o:GetFullName() end)
                path = okP and path or o.Name
                local src, how = getStudioLiteRawSource(o)
                stat[how] += 1
                out[#out + 1] = "\n-- ===== " .. path .. " [" .. o.ClassName .. "] (" .. how .. ") =====\n"
                if src ~= "" then
                    out[#out + 1] = src .. "\n"
                else
                    out[#out + 1] = "-- (source tidak bisa dibaca)\n"
                    gagal[#gagal + 1] = path
                end
                if i % 20 == 0 then
                    setStatus(string.format("Dump %d/%d script...", i, #list), C.text, 0.1 + 0.85 * (i / #list))
                    task.wait()
                end
            end
            local path = ensureDir() .. sanitizeFileName(NameBox.Text) .. "_Scripts.lua"
            local okW, errW = pcall(writefile, path, table.concat(out))
            if not okW then error("writefile gagal: " .. tostring(errW)) end
            for _, p in ipairs(gagal) do print("GAGAL BACA:", p) end
            return string.format("DUMP SELESAI · %s · %d script (gagal %d)", path, #list, stat.gagal)
        end)
        setBusy(false)
        if ok then setStatus(res, C.ok, 1) else setStatus("GAGAL · " .. tostring(res), C.bad, 0) end
    end)
end

--// EXTRACT MAP (.rbxm / .rbxmx) - engine HIROxALEX
local function runExtract()
    if STATE.running then return end
    if not hasWrite then
        setStatus("ERROR · Executor tidak mendukung writefile()", C.bad, 0)
        return
    end
    setBusy(true, "map")
    STATE.anchoredCount = 0

    task.spawn(function()
        local virtualFolders = {}
        local okAll, resMsg = pcall(function()
            local tStart = os.clock()
            local lastYield = tStart
            local lastUi = tStart

            local function maybeYield()
                if os.clock() - lastYield >= CFG.Budget then
                    task.wait()
                    lastYield = os.clock()
                end
            end

            local outPath = ensureDir() .. sanitizeFileName(NameBox.Text) .. STATE.ext

            local charSet = STATE.skipChars and getCharacterSet() or {}
            local roots = {}
            if STATE.fullWorkspace then
                for _, obj in ipairs(workspace:GetChildren()) do
                    if not SKIP_CLASSES[obj.ClassName] and not charSet[obj] then
                        roots[#roots + 1] = obj
                    end
                end
            else
                for obj in pairs(STATE.selected) do
                    if obj and obj.Parent == workspace and not SKIP_CLASSES[obj.ClassName] and not charSet[obj] then
                        roots[#roots + 1] = obj
                    end
                end
            end

            local virtualKids = {}
            local emptyServices = {}
            if STATE.includeServices then
                for _, src in ipairs(getServiceSources()) do
                    local kids = {}
                    if src.inst then
                        local okC, ch = pcall(function() return src.inst:GetChildren() end)
                        if okC and ch then
                            for _, k in ipairs(ch) do
                                if not SKIP_CLASSES[k.ClassName] and not charSet[k] then
                                    kids[#kids + 1] = k
                                end
                            end
                        end
                    end
                    local f = Instance.new("Folder")
                    f.Name = src.label
                    virtualFolders[#virtualFolders + 1] = f
                    virtualKids[f] = kids
                    roots[#roots + 1] = f
                    if #kids == 0 then emptyServices[#emptyServices + 1] = src.label end
                end
            end

            if STATE.includeExtra and STATE.includeScripts then
                setStatus("Mengumpulkan script extra...", C.text, 0.03)
                local extras = collectScripts(false)
                if #extras > 0 then
                    local f = Instance.new("Folder")
                    f.Name = "Script_Tambahan"
                    virtualFolders[#virtualFolders + 1] = f
                    virtualKids[f] = extras
                    roots[#roots + 1] = f
                end
            end

            if #roots == 0 then error("Tidak ada objek yang dipilih / ditemukan.") end

            -- PASS 1
            setStatus("Pass 1/2 · Memindai hierarchy...", C.text, 0.05)
            local refMap = {}
            local childrenMap = {}
            local refCounter = 0
            local scanStack = {}
            for i = #roots, 1, -1 do scanStack[#scanStack + 1] = roots[i] end

            while #scanStack > 0 do
                if STATE.cancel then error("Dibatalkan pengguna.") end
                local inst = scanStack[#scanStack]
                scanStack[#scanStack] = nil

                if not refMap[inst] and not SKIP_CLASSES[inst.ClassName] and not charSet[inst] then
                    local skip = false
                    if not STATE.includeScripts and inst:IsA("LuaSourceContainer") then
                        skip = true
                    elseif STATE.onlyAnchored and inst:IsA("BasePart") then
                        if safeGet(inst, "Anchored") == false then skip = true end
                    end

                    if not skip then
                        refCounter += 1
                        refMap[inst] = "RBX" .. tostring(refCounter)

                        local kids = virtualKids[inst] or inst:GetChildren()
                        if #kids > 0 then
                            local kept = {}
                            for _, k in ipairs(kids) do
                                if not SKIP_CLASSES[k.ClassName] and not charSet[k] and not refMap[k] then
                                    kept[#kept + 1] = k
                                end
                            end
                            if #kept > 0 then
                                childrenMap[inst] = kept
                                for i = #kept, 1, -1 do scanStack[#scanStack + 1] = kept[i] end
                            end
                        end
                    end
                end

                if os.clock() - lastUi >= 0.15 then
                    setStatus(string.format("Pass 1/2 · Scan %d objek...", refCounter), C.text, 0.15)
                    lastUi = os.clock()
                end
                maybeYield()
            end

            if refCounter == 0 then error("0 objek lolos filter (cek opsi SCRIPT).") end

            -- PASS 2
            local buf, bufLen, memChunks = {}, 0, {}
            local totalBytes, wroteFirst = 0, false

            local function flush(force)
                if bufLen == 0 or (not force and bufLen < CFG.FlushBytes) then return end
                local chunk = table.concat(buf)
                buf = {}
                bufLen = 0
                if hasAppend then
                    if not wroteFirst then
                        local okW, errW = pcall(writefile, outPath, chunk)
                        if not okW then error("writefile gagal: " .. tostring(errW)) end
                        wroteFirst = true
                    else
                        local okA, errA = pcall(appendfile, outPath, chunk)
                        if not okA then error("appendfile gagal: " .. tostring(errA)) end
                    end
                else
                    memChunks[#memChunks + 1] = chunk
                end
            end

            local function push(s)
                buf[#buf + 1] = s
                bufLen += #s
                totalBytes += #s
                if bufLen >= CFG.FlushBytes then flush(true) end
            end

            push('<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">\n')
            push("<External>null</External>\n<External>nil</External>\n")

            local serStack = {}
            for i = #roots, 1, -1 do
                if refMap[roots[i]] then
                    serStack[#serStack + 1] = { inst = roots[i], closing = false }
                end
            end

            local done = 0
            while #serStack > 0 do
                if STATE.cancel then error("Dibatalkan pengguna.") end
                local frame = serStack[#serStack]
                serStack[#serStack] = nil

                if frame.closing then
                    push("</Item>\n")
                else
                    local inst = frame.inst
                    local ref = refMap[inst]
                    if ref then
                        done += 1
                        push('<Item class="' .. xmlEscape(inst.ClassName) .. '" referent="' .. ref .. '">\n<Properties>\n')
                        serializeProperties(inst, push, refMap, STATE.includeScripts)
                        push("</Properties>\n")
                        serStack[#serStack + 1] = { inst = inst, closing = true }
                        local kept = childrenMap[inst]
                        if kept then
                            for i = #kept, 1, -1 do
                                if refMap[kept[i]] then
                                    serStack[#serStack + 1] = { inst = kept[i], closing = false }
                                end
                            end
                        end
                    end
                end

                if os.clock() - lastUi >= 0.15 then
                    local frac = 0.15 + 0.80 * (done / refCounter)
                    setStatus(string.format("Pass 2/2 · %d/%d objek (%s)", done, refCounter, fmtBytes(totalBytes)), C.text, frac)
                    lastUi = os.clock()
                end
                maybeYield()
            end

            push("</roblox>\n")
            flush(true)

            if not hasAppend then
                local okW, errW = pcall(writefile, outPath, table.concat(memChunks))
                if not okW then error("writefile gagal: " .. tostring(errW)) end
            end

            refMap, childrenMap, memChunks, buf = nil, nil, nil, nil

            local elapsed = os.clock() - tStart
            local msg = string.format("SELESAI (%.1fs) · %s · %d objek · %s", elapsed, outPath, done, fmtBytes(totalBytes))
            if STATE.forceAnchor then
                msg = msg .. string.format(" · %d part di-anchor", STATE.anchoredCount)
            end
            if #emptyServices > 0 then
                msg = msg .. " · Kosong: " .. table.concat(emptyServices, ", ")
            end
            return msg
        end)

        for _, f in ipairs(virtualFolders) do pcall(function() f:Destroy() end) end

        setBusy(false)
        if okAll then
            setStatus(resMsg, C.ok, 1)
        else
            setStatus("GAGAL · " .. tostring(resMsg), C.bad, 0)
        end
    end)
end

--// SAVE PLACE (.rbxlx)
--// Default: saveinstance bawaan executor (tanpa kode luar).
--// Kalau kolom URL di Opsi diisi: unduh library dari URL itu.
local function loadLibrary(url)
    local okGet, src = pcall(function() return game:HttpGet(url, true) end)
    if not okGet then
        return nil, "HttpGet gagal: " .. tostring(src)
    end
    if type(src) ~= "string" or #src < 500 then
        return nil, "balasan tidak valid (kemungkinan 404, link salah atau repo dihapus): " .. string.sub(tostring(src), 1, 40)
    end
    local fn, err = loadstring(src, "SaveLib")
    if not fn then
        return nil, "loadstring gagal: " .. tostring(err)
    end
    local okRun, lib = pcall(fn)
    if not okRun then
        return nil, "library error: " .. tostring(lib)
    end
    local mt = (type(lib) == "table") and getmetatable(lib) or nil
    if type(lib) ~= "function" and not (type(mt) == "table" and mt.__call) then
        return nil, "library tidak mengembalikan fungsi"
    end
    return lib
end

local function getNativeSaveInstance()
    if type(saveinstance) == "function" then return saveinstance end
    if type(syn) == "table" and type(syn.saveinstance) == "function" then return syn.saveinstance end
    return nil
end

local function runPlace(modeName)
    if STATE.running then return end
    if not hasWrite then
        setStatus("ERROR · Executor tidak mendukung writefile()", C.bad, 0)
        return
    end
    setBusy(true, "place")

    task.spawn(function()
        local pulse
        local ok, res = pcall(function()
            local url = STATE.fyUrl
            local useLib = (type(url) == "string" and url ~= "")
            local fn

            if useLib then
                setStatus("Mengunduh library: " .. url, C.text, 0.1)
                local lib, err = loadLibrary(url)
                if not lib then error(err, 0) end
                fn = lib
            else
                fn = getNativeSaveInstance()
                if not fn then
                    error("Executor-mu tidak punya fungsi saveinstance bawaan. Isi URL library di tab Opsi, atau pakai mode MAP.", 0)
                end
            end

            local name = ensureDir() .. sanitizeFileName(NameBox.Text)
            setStatus(
                "Menyimpan mode " .. string.upper(modeName) .. (useLib and " via library" or " via saveinstance bawaan") .. "... (tidak ada progres)",
                C.text, 0.15
            )
            pulse = TweenService:Create(
                ProgFill,
                TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
                { Size = UDim2.new(0.9, 0, 1, 0) }
            )
            pulse:Play()

            local opts = {
                mode = modeName,
                noscripts = STATE.fy_noscripts,
                Decompile = not STATE.fy_noscripts,
                scriptcache = STATE.fy_cache,
                SaveBytecode = STATE.fy_bytecode,
                IgnoreDefaultProperties = STATE.fy_defaults,
                SafeMode = STATE.fy_safe,
                ShowStatus = false,
                FilePath = name,
                FileName = name,
                AvoidFileOverwrite = true,
                AlternativeWritefile = true,
                ReadMe = true,
                AntiIdle = true,
                timeout = 15,
            }

            local okRun, errRun = pcall(fn, opts)
            if not okRun and not useLib then
                -- beberapa executor memakai bentuk saveinstance(game, opsi)
                local okRun2 = pcall(fn, game, opts)
                if not okRun2 then
                    error("saveinstance gagal: " .. tostring(errRun), 0)
                end
            elseif not okRun then
                error("library gagal: " .. tostring(errRun), 0)
            end

            if useLib then
                return "SELESAI · " .. name .. ".rbxlx (jika nama sudah ada, ditambah (1))"
            end
            return "SELESAI · perintah save selesai. Cek folder workspace executor (nama file bisa berbeda)."
        end)
        if pulse then pulse:Cancel() end

        setBusy(false)
        if ok then
            setStatus(res, C.ok, 1)
        else
            setStatus("GAGAL · " .. tostring(res), C.bad, 0)
        end
    end)
end

--// Tombol aksi
ExtractBtn.MouseButton1Click:Connect(function()
    if STATE.running then return end
    if STATE.mode == "map" then
        runExtract()
    else
        runPlace(STATE.mode)
    end
end)
DumpBtn.MouseButton1Click:Connect(runDump)
StopBtn.MouseButton1Click:Connect(function()
    if not STATE.running then return end
    if STATE.job == "place" then
        setStatus("Mode PLACE tidak bisa dihentikan, tunggu sampai selesai.", C.warn)
    else
        STATE.cancel = true
        setStatus("Menghentikan proses...", C.warn)
    end
end)

refreshMode()
task.defer(populateTargetList)
