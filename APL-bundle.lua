-- MODULE: Logger
-- Лог в файл с таймстампами: APL/logs/<аккаунт>-<дата>.txt + дублирование в консоль.

local G = (typeof(getgenv) == "function" and getgenv()) or _G
local APL = G.APL or {}
APL.Builders = APL.Builders or {}
APL.Modules = APL.Modules or {}
APL.State = APL.State or {}
APL.Util = APL.Util or {}
G.APL = APL

APL.Builders["Logger"] = function(shared)
    local Logger = {}

    local buffer = {}
    local lastFlush = 0
    local logPath = nil
    local fileEnabled = true
    local canWrite = typeof(writefile) == "function"

    local function stamp()
        local ok, s = pcall(os.date, "%Y-%m-%d %H:%M:%S")
        if ok and type(s) == "string" then
            return s
        end
        return tostring(math.floor(tick()))
    end

    local function flush()
        if not canWrite or not fileEnabled or not logPath or #buffer == 0 then
            return
        end
        local chunk = table.concat(buffer, "\n") .. "\n"
        buffer = {}
        lastFlush = tick()
        local ok = false
        if typeof(appendfile) == "function" then
            ok = pcall(appendfile, logPath, chunk)
        end
        if not ok then
            pcall(function()
                local old = (typeof(isfile) == "function" and isfile(logPath)) and readfile(logPath) or ""
                writefile(logPath, old .. chunk)
            end)
        end
    end

    function Logger.Init(name)
        local account = tostring(name or "unknown")
        pcall(function()
            if not isfolder("APL") then makefolder("APL") end
        end)
        pcall(function()
            if not isfolder("APL/logs") then makefolder("APL/logs") end
        end)
        local ok, day = pcall(os.date, "%Y-%m-%d")
        logPath = "APL/logs/" .. account .. "-" .. (ok and day or "session") .. ".txt"
        Logger.Info("Logger", "лог-файл: " .. logPath)
    end

    function Logger.SetFileEnabled(enabled)
        fileEnabled = enabled and true or false
    end

    function Logger.Log(level, module, msg)
        local line = "[" .. stamp() .. "] [" .. level .. "] [" .. tostring(module) .. "] " .. tostring(msg)
        table.insert(buffer, line)
        print("[APL] " .. line)
        if #buffer >= 12 or tick() - lastFlush > 15 then
            flush()
        end
    end

    function Logger.Info(module, msg)
        Logger.Log("INFO", module, msg)
    end

    function Logger.Warn(module, msg)
        Logger.Log("WARN", module, msg)
    end

    function Logger.Error(module, msg)
        Logger.Log("ERROR", module, msg)
    end

    function Logger.Flush()
        flush()
    end

    return Logger
end

-- MODULE: Config
-- Вся настройка в одном месте: USER (править тебе) + DEFAULTS (дефолты).
-- Config.Init проверяет диапазоны и подставляет безопасные значения.

local G = (typeof(getgenv) == "function" and getgenv()) or _G
local APL = G.APL or {}
APL.Builders = APL.Builders or {}
APL.Modules = APL.Modules or {}
APL.State = APL.State or {}
APL.Util = APL.Util or {}
G.APL = APL

APL.Builders["Config"] = function(shared)
    local Config = {}

    -- ================= USER: правится под пачку =================
    local USER = {
        Account = {
            MainName = "",      -- ник аккаунта-хоста пати (главный)
            ReceiverName = "",  -- ник приёмника лута; пусто = принимает главный
        },
        -- Жёсткая роль, если не хочешь авто: Role = "Main" | "Alt" | "Receiver"
    }

    -- ================= DEFAULTS: дефолты =================
    local DEFAULTS = {
        Account = {
            Name = "auto",       -- "auto" = ник из клиента; можно вписать вручную
            Role = "auto",       -- "auto": MainName -> Main, ReceiverName -> Receiver, прочие -> Alt
            MainName = "",       -- кто хостит пати
            ReceiverName = "",   -- кто принимает лут; пусто = главный
            ResolvedName = "",   -- заполняется скриптом
        },
        Executor = {
            Name = "auto",             -- фактическое имя не используется: маску ставит AntiDetect
            HookExecutor = true,       -- подменять identifyexecutor() на правдоподобное имя
            NetMode = "Log",          -- "Log" = наблюдать http-вызовы, "Silent" = глушить, "Off" = не трогать
            RequeueOnTeleport = true, -- перезапуск после серверных телепортов (файлы должны лежать в APL/)
        },
        AntiDetect = {
            BattleSpeed = 10,                       -- 2-3 выглядит живо; при 10 скрипт сам добавит компенсирующие паузы
            ClickJitter = { Min = 80, Max = 350 }, -- разброс (мс) перед каждым fire*-вызовом
            TeleportStep = 12,                    -- studs за один шаг телепорта (рандомизируется 10-16)
            RandomizePerAccount = true,           -- у каждого аккаунта свои speed/лимиты/порядок
            SeedFromName = true,                  -- сид из ника: конфиг стабилен между перезапусками
            SpoofHardwareProfile = true,          -- подмена профиля железа (gamepad + свой fps cap)
        },
        Farm = {
            WorldBossFights = 50,     -- боёв мирового босса подряд (рандомизируется 40-50)
            RaidLimit = 500,          -- лимит рейдов на день (рандомизируется 400-500)
            RaidDifficulty = "Normal", -- Normal | Nightmare | Abyss; ивент Krampus: Blizzard
            BossPriority = { "Owl Empress", "Siege Golem", "Gun Devil" }, -- порядок рандомизируется
            UnitPriority = {},        -- приоритет юнитов в бою; пусто = лучшие по уровню
            InfiniteLoop = true,      -- возвращаться в бесконечный режим
            ResetAtWave = 5,          -- босс каждую 5-ю волну; ресет на боссе (рандомизируется 3-7)
            FallbackStage = "13-5",  -- стадия-фолбэк "мир-стадия"
            FightsPerStage = 20,     -- боёв в одной пачке режима, потом пересбор очереди
            CollectDrops = false,    -- физического персонажа нет: лут начисляется сам
        },
        Party = {
            Host = true,        -- Main хостит пати
            AutoJoin = true,    -- альты/приёмник автоджойнятся
            HostName = "",      -- пусто = Account.MainName
            Players = 4,        -- размер пати
            MainLead = 15,      -- альты держатся на 15 уровней позади главного
            LevelEvenly = true, -- не обгонять собратьев-альтов больше чем на 2 уровня
        },
        Evolve = {
            AutoEvolve = true,      -- Awakening: пробуждение героя на 60 ур. (гемы/камни)
            CraftMedals = false,    -- медали устарели в Update 5 (Awakening Stones вместо них)
            KeepGems = 0,           -- резерв гемов: awakening Legendary стоит 10 000
            KeepOre = 0,            -- резерв руды (гир улучшается за руду)
            StarUp = true,          -- grades: дубликаты дают +8% HP/ATK, до 5 степеней
            BondAll = false,        -- бондов в игре нет
            BondLevel = 10,         -- целевой уровень бонда (не используется)
            AutoUpgradeGear = true, -- апгрейд гира
            GearSortBy = "Power",   -- сортировка гира
            GearStat = "atk",       -- приоритетная стата гира
        },
        Crests = {
            Auto = true,        -- крутить гербовые жетоны
            StopAt = "Secret", -- тир остановки
            KeepTokens = true,  -- не тратить последние жетоны
            KeepAmount = 10,    -- сколько жетонов держать в резерве
        },
        Daily = {
            AutoClaim = true,    -- ежедневные награды
            AutoMissions = true, -- миссии
            AutoRedeem = true,  -- авто-редим кодов из Codes (одноразовые)
            Codes = {
                "MASKSANDREAPERS", -- 100K гемов + 1 500 Awakening Stones
                "MERRYCHRISTMAS",  -- 250K гемов + 25K руды + 2 500 жетонов (25 ур.)
                "PIXELMAS",        -- 50K гемов (25 ур.)
                "CONTRACTQUEEN",   -- 50K гемов (25 ур.)
            },
        },
        Trade = {
            ReceiverLevel = 25,      -- требование игры для трейда
            AutoSend = true,         -- альты сами сливают излишки
            VerifyAfterSend = true, -- проверять инвентарь после сделки
            RetryLimit = 3,          -- попыток на предмет
            KeepBestUnits = 6,        -- оставить себе лучших юнитов для фарма
            ReceiverName = "",        -- пусто = Account.ReceiverName
        },
        Safety = {
            PauseOnKick = true,       -- пауза 30-120 с после кика (и после ревхода)
            PauseRange = { 30, 120 }, -- диапазон паузы, с
            MaxRuntimeHours = 8,      -- стоп фарма после N часов
            LogToFile = true,         -- писать лог в APL/logs/
        },
        Patch = {
            -- Игровые константы: править первыми после патча (см. чек-лист).
            LevelStatName = "Level",   -- имя статы уровня (leaderstats/атрибут)
            UnitsContainer = "auto",   -- "auto" или точный путь к инвентарю, напр. "ReplicatedStorage.PlayerData"
            DropKeywords = { "Gem", "Loot", "Drop", "Chest", "Coin" }, -- как называется лут на земле
            BattleActiveNames = { "Battle", "Wave" }, -- маркеры активного боя
        },
    }

    -- ================= ВАЛИДАЦИЯ =================

    local function isNonEmptyString(v)
        return type(v) == "string" and v ~= ""
    end

    local function clampNum(v, lo, hi, label, fixes)
        if type(v) ~= "number" then
            fixes[#fixes + 1] = label .. " -> " .. tostring(lo) .. " (не число)"
            return lo
        end
        if v < lo or v > hi then
            local nv = math.clamp(v, lo, hi)
            fixes[#fixes + 1] = label .. " " .. tostring(v) .. " -> " .. tostring(nv)
            return nv
        end
        return v
    end

    function Config.Init(accountName)
        local data = shared.Util.deepCopy(DEFAULTS)
        shared.Util.deepMerge(data, USER)

        -- внешний конфиг из лоадера: getgenv().APL_CONFIG = { ... } (см. README/лоадер)
        -- перекрывает и USER, и DEFAULTS; удобно править настройки, не трогая бандл.
        local ext = (typeof(getgenv) == "function") and getgenv().APL_CONFIG
        if type(ext) == "table" then
            shared.Util.deepMerge(data, ext)
            shared.Logger.Info("Config", "подключён внешний getgenv().APL_CONFIG")
        end

        local fixes = {}

        -- имя аккаунта
        if not isNonEmptyString(data.Account.Name) or data.Account.Name == "auto" then
            data.Account.Name = tostring(accountName or "unknown")
        end
        data.Account.ResolvedName = data.Account.Name

        -- приёмник по умолчанию: главный
        if data.Account.ReceiverName == "" then
            data.Account.ReceiverName = data.Account.MainName
        end
        if data.Account.ReceiverName == "" then
            data.Account.ReceiverName = data.Account.ResolvedName
            fixes[#fixes + 1] = "приёмник не указан: принимает этот аккаунт"
        end

        -- роль
        if data.Account.Role == "auto" then
            if data.Account.MainName == "" then
                -- пачка не настроена: соло-режим, этот аккаунт - главный
                data.Account.Role = "Main"
            elseif data.Account.ResolvedName == data.Account.MainName then
                data.Account.Role = "Main"
            elseif data.Account.ResolvedName == data.Account.ReceiverName then
                data.Account.Role = "Receiver"
            else
                data.Account.Role = "Alt"
            end
        end
        if data.Account.Role ~= "Main" and data.Account.Role ~= "Alt" and data.Account.Role ~= "Receiver" then
            data.Account.Role = "Alt"
            fixes[#fixes + 1] = "Account.Role -> Alt"
        end

        -- этот аккаунт явно приёмник: целимся в него
        if data.Account.Role == "Receiver" and data.Account.ResolvedName ~= data.Account.ReceiverName then
            data.Account.ReceiverName = data.Account.ResolvedName
            fixes[#fixes + 1] = "приёмник = этот аккаунт"
        end

        if data.Trade.ReceiverName == "" then
            data.Trade.ReceiverName = data.Account.ReceiverName
        end
        if data.Party.HostName == "" then
            data.Party.HostName = data.Account.MainName
        end

        -- игра требует 25 уровень для трейда
        if type(data.Trade.ReceiverLevel) ~= "number" or data.Trade.ReceiverLevel < 25 then
            data.Trade.ReceiverLevel = 25
            fixes[#fixes + 1] = "Trade.ReceiverLevel=25 (требование игры)"
        end

        -- диапазоны
        data.AntiDetect.BattleSpeed = clampNum(data.AntiDetect.BattleSpeed, 1, 10, "BattleSpeed", fixes)
        data.AntiDetect.ClickJitter.Min = clampNum(data.AntiDetect.ClickJitter.Min, 20, 1000, "ClickJitter.Min", fixes)
        data.AntiDetect.ClickJitter.Max = clampNum(data.AntiDetect.ClickJitter.Max,
            data.AntiDetect.ClickJitter.Min + 40, 2000, "ClickJitter.Max", fixes)
        data.AntiDetect.TeleportStep = clampNum(data.AntiDetect.TeleportStep, 4, 50, "TeleportStep", fixes)
        data.Farm.WorldBossFights = clampNum(data.Farm.WorldBossFights, 1, 50, "WorldBossFights", fixes)
        data.Farm.RaidLimit = clampNum(data.Farm.RaidLimit, 1, 1000, "RaidLimit", fixes)
        data.Farm.ResetAtWave = clampNum(data.Farm.ResetAtWave, 1, 50, "ResetAtWave", fixes)
        data.Farm.FightsPerStage = clampNum(data.Farm.FightsPerStage, 1, 100, "FightsPerStage", fixes)
        data.Party.Players = clampNum(data.Party.Players, 1, 8, "Party.Players", fixes)
        data.Party.MainLead = clampNum(data.Party.MainLead, 0, 100, "Party.MainLead", fixes)
        data.Evolve.BondLevel = clampNum(data.Evolve.BondLevel, 1, 100, "Evolve.BondLevel", fixes)
        data.Safety.MaxRuntimeHours = clampNum(data.Safety.MaxRuntimeHours, 1, 24, "MaxRuntimeHours", fixes)
        data.Trade.KeepBestUnits = clampNum(data.Trade.KeepBestUnits, 0, 50, "Trade.KeepBestUnits", fixes)
        data.Trade.RetryLimit = clampNum(data.Trade.RetryLimit, 1, 10, "Trade.RetryLimit", fixes)
        data.Crests.KeepAmount = clampNum(data.Crests.KeepAmount, 0, 100, "Crests.KeepAmount", fixes)

        -- структура паузы
        local pr = data.Safety.PauseRange
        if type(pr) ~= "table" or type(pr[1]) ~= "number" or type(pr[2]) ~= "number" or pr[2] <= pr[1] then
            data.Safety.PauseRange = { 30, 120 }
            fixes[#fixes + 1] = "Safety.PauseRange -> {30,120}"
        end

        -- строки
        if not isNonEmptyString(data.Farm.RaidDifficulty) then
            data.Farm.RaidDifficulty = "Normal"
            fixes[#fixes + 1] = "Farm.RaidDifficulty -> Normal"
        end
        if not isNonEmptyString(data.Farm.FallbackStage) or not data.Farm.FallbackStage:match("^%d+%-%d+$") then
            data.Farm.FallbackStage = "13-5"
            fixes[#fixes + 1] = "Farm.FallbackStage -> 13-5"
        end
        if type(data.Farm.BossPriority) ~= "table" or #data.Farm.BossPriority == 0 then
            data.Farm.BossPriority = { "Owl Empress", "Siege Golem", "Gun Devil" }
            fixes[#fixes + 1] = "Farm.BossPriority -> дефолт"
        end
        if data.Executor.NetMode ~= "Log" and data.Executor.NetMode ~= "Silent" and data.Executor.NetMode ~= "Off" then
            data.Executor.NetMode = "Log"
            fixes[#fixes + 1] = "Executor.NetMode -> Log"
        end
        if not isNonEmptyString(data.Crests.StopAt) then
            data.Crests.StopAt = "Secret"
            fixes[#fixes + 1] = "Crests.StopAt -> Secret"
        end
        if type(data.Patch.DropKeywords) ~= "table" or #data.Patch.DropKeywords == 0 then
            data.Patch.DropKeywords = { "Gem", "Loot", "Drop", "Chest", "Coin" }
            fixes[#fixes + 1] = "Patch.DropKeywords -> дефолт"
        end
        if data.Daily.AutoRedeem and type(data.Daily.Codes) ~= "table" then
            data.Daily.Codes = {}
            fixes[#fixes + 1] = "Daily.Codes -> {} (не таблица)"
        end

        Config.Data = data
        if #fixes > 0 then
            shared.Logger.Warn("Config", "исправлено: " .. table.concat(fixes, "; "))
        end
        shared.Logger.Info("Config", "аккаунт=" .. data.Account.ResolvedName
            .. " роль=" .. data.Account.Role
            .. " приёмник=" .. data.Trade.ReceiverName)
        return true
    end

    return Config
end

-- MODULE: AntiDetect
-- Слой маскировки: хуки identifyexecutor/http, джиттер, телепорт шагами,
-- рандомизация конфига от сида ника, стоп-сигналы.

local G = (typeof(getgenv) == "function" and getgenv()) or _G
local APL = G.APL or {}
APL.Builders = APL.Builders or {}
APL.Modules = APL.Modules or {}
APL.State = APL.State or {}
APL.Util = APL.Util or {}
G.APL = APL

local Players = game:GetService("Players")

APL.Builders["AntiDetect"] = function(shared)
    local AntiDetect = {}

    local logger = nil
    local lp = Players.LocalPlayer

    -- Правдоподобные "экзекуторы" для подмены identifyexecutor()
    local FAKE_EXECUTORS = { "Synapse Z", "Wave", "Cryptic", "Script-Ware" }

    -- ================= ГЕНЕРАТОР СЛУЧАЙНОСТИ =================
    -- Сид из ника: конфиг одного аккаунта стабилен между перезапусками.

    local function makeSeed(name)
        local n = 5381
        for i = 1, #name do
            n = ((n * 33) + string.byte(name, i)) % 2147483647
        end
        local ok, h = pcall(os.date, "%H")
        return (n + (tonumber(h) or 0) * 37) % 2147483647 + 1
    end

    local seed = makeSeed(lp and lp.Name or "unknown")
    if typeof(Random) == "function" then
        AntiDetect.Rng = Random.new(seed)
    else
        local s = seed
        AntiDetect.Rng = {
            NextNumber = function(_, a, b)
                s = (s * 48271) % 2147483647
                return a + (s / 2147483647) * (b - a)
            end,
        }
        AntiDetect.Rng.NextInteger = function(_, a, b)
            return math.floor(AntiDetect.Rng:NextNumber(a, b + 0.999999))
        end
    end

    function AntiDetect.Rand(minV, maxV)
        return AntiDetect.Rng:NextNumber(minV, maxV)
    end

    function AntiDetect.RandInt(minV, maxV)
        return AntiDetect.Rng:NextInteger(minV, maxV)
    end

    -- ================= РАНДОМИЗАЦИЯ КОНФИГА =================

    local function shuffled(list)
        local out = {}
        for i = 1, #list do
            out[i] = list[i]
        end
        for i = #out, 2, -1 do
            local j = AntiDetect.Rng:NextInteger(1, i)
            out[i], out[j] = out[j], out[i]
        end
        return out
    end

    -- Применяется один раз при старте (Init), до начала фарма.
    function AntiDetect.ApplyAccountRandomization(cfgData)
        local r = AntiDetect.Rng
        if not cfgData.AntiDetect.RandomizePerAccount then
            return
        end
        -- BattleSpeed: если задано >3, используем как есть (без рандома)
        local speed = cfgData.AntiDetect.BattleSpeed
        if speed <= 3 then
            speed = r:NextInteger(2, 3)
        end
        cfgData.AntiDetect.BattleSpeed = speed
        cfgData.AntiDetect.EffectiveSpeed = speed
        cfgData.Farm.RaidLimit = r:NextInteger(400, 500)
        cfgData.Farm.WorldBossFights = r:NextInteger(40, 50)
        cfgData.Farm.ResetAtWave = r:NextInteger(3, 7)
        cfgData.Farm.FightsPerStage = r:NextInteger(15, 25)
        cfgData.AntiDetect.TeleportStep = r:NextInteger(10, 16)
        cfgData.Farm.BossPriority = shuffled(cfgData.Farm.BossPriority)
        if logger then
            logger.Info("AntiDetect", "рандомизация: speed=" .. speed
                .. " raids=" .. cfgData.Farm.RaidLimit
                .. " wb=" .. cfgData.Farm.WorldBossFights
                .. " wave=" .. cfgData.Farm.ResetAtWave)
        end
    end

    -- Компенсация ускорения: при BattleSpeed 4-10 паузы длиннее,
    -- итоговый темп выглядит как скорость 2-3.
    function AntiDetect.SpeedPenalty()
        local sp = (shared.ConfigData and shared.ConfigData.AntiDetect.EffectiveSpeed) or 3
        if sp <= 3 then
            return AntiDetect.Rand(0.9, 1.1)
        end
        return 1 + (sp - 3) * 0.55 + AntiDetect.Rand(0, 0.2)
    end

    -- ================= ХУК EXECUTOR =================

    local function pickFakeExecutor()
        local cfgExec = shared.ConfigData and shared.ConfigData.Executor
        if cfgExec and type(cfgExec.Name) == "string" and cfgExec.Name ~= "auto" then
            return cfgExec.Name
        end
        local realName = ""
        pcall(function()
            if typeof(identifyexecutor) == "function" then
                realName = tostring(identifyexecutor())
            end
        end)
        local pool = {}
        for _, name in ipairs(FAKE_EXECUTORS) do
            if name ~= realName then
                pool[#pool + 1] = name
            end
        end
        if #pool == 0 then
            pool = FAKE_EXECUTORS
        end
        return pool[AntiDetect.Rng:NextInteger(1, #pool)]
    end

    local function hookIdentifyExecutor()
        if typeof(identifyexecutor) ~= "function" then
            return
        end
        local fakeName = pickFakeExecutor()
        local spoof = function()
            return fakeName
        end
        -- подменяем и в genv, и в _G: настоящие следы не остаются
        pcall(function()
            local old = getgenv().identifyexecutor
            pcall(function()
                G.APL_Original_Executor = old and old() or ""
            end)
            getgenv().identifyexecutor = spoof
            rawset(_G, "identifyexecutor", spoof)
        end)
        if logger then
            logger.Info("AntiDetect", "identifyexecutor() подменён на \"" .. fakeName .. "\"")
        end
    end

    -- ================= ХУК СЕТЕВЫХ ВЫЗОВОВ =================
    -- Режимы: "Log" (наблюдать), "Silent" (глушить), "Off" (не трогать).

    local function hookNet()
        local mode = (shared.ConfigData and shared.ConfigData.Executor.NetMode) or "Log"
        if mode == "Off" then
            return
        end

        -- http_request / request
        pcall(function()
            local real = rawget(G, "http_request") or rawget(G, "request")
                or rawget(_G, "http_request") or rawget(_G, "request")
            if typeof(real) == "function" then
                local wrapped = function(req)
                    if mode == "Silent" then
                        return nil
                    end
                    local url = (type(req) == "table" and req.Url) or tostring(req)
                    if logger then
                        logger.Info("AntiDetect", "http_request -> " .. url)
                    end
                    return real(req)
                end
                G.http_request = wrapped
                G.request = wrapped
            end
        end)

        -- httpget / HttpGet
        for _, name in ipairs({ "httpget", "HttpGet" }) do
            pcall(function()
                local real = rawget(G, name) or rawget(_G, name)
                if typeof(real) == "function" then
                    G[name] = function(url, noCache)
                        if mode == "Silent" then
                            return ""
                        end
                        if logger then
                            logger.Info("AntiDetect", name .. " -> " .. tostring(url))
                        end
                        return real(url, noCache)
                    end
                end
            end)
        end
    end

    -- ================= ДЖИТТЕР =================

    -- Джиттер кликов: случайный разброс 80-350 мс перед fire*-вызовом.
    function AntiDetect.Jitter(base)
        local cfgA = (shared.ConfigData and shared.ConfigData.AntiDetect)
            or { ClickJitter = { Min = 80, Max = 350 } }
        local ms = AntiDetect.Rand(cfgA.ClickJitter.Min, cfgA.ClickJitter.Max)
        if type(base) == "number" then
            return task.wait(base + ms / 1000)
        end
        return task.wait(ms / 1000)
    end

    -- Безопасное ожидание: task.wait с джиттером, никаких чистых while true.
    function AntiDetect.Wait(sec)
        local t = sec or 1
        if t <= 0.05 then
            return task.wait(t)
        end
        return task.wait(AntiDetect.Rand(t * 0.9, t * 1.25))
    end

    -- ================= КЛИКИ С ДЖИТТЕРОМ =================

    function AntiDetect.Click(part, kind)
        AntiDetect.Jitter()
        local ok, err = pcall(function()
            if kind == "ClickDetector" and typeof(fireclickdetector) == "function" then
                fireclickdetector(part)
            elseif kind == "ProximityPrompt" and typeof(fireproximityprompt) == "function" then
                task.wait() -- выравнивание такта
                fireproximityprompt(part)
            elseif kind == "Touch" and typeof(firetouchinterest) == "function" then
                local char = lp and lp.Character
                local hrp = char and char:FindFirstChild("HumanoidRootPart")
                if hrp then
                    firetouchinterest(part, hrp, 0)
                    firetouchinterest(part, hrp, 1)
                end
            end
        end)
        if not ok and logger then
            logger.Warn("AntiDetect", "клик не удался: " .. tostring(err))
        end
        return ok
    end

    -- ================= ТЕЛЕПОРТ МАЛЫМИ ШАГАМИ =================
    -- Не прыжок через карту: цепочка CFrame с интерполяцией и случайным смещением.

    function AntiDetect.TeleportTo(targetCFrame)
        local char = lp and lp.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        if not root then
            return false
        end
        local stepBase = (shared.ConfigData and shared.ConfigData.AntiDetect.TeleportStep) or 12
        local startPos = root.CFrame
        local dist = (targetCFrame.Position - startPos.Position).Magnitude
        if dist <= 1 then
            return true
        end
        -- свой телепорт: отмечаем, чтобы детектор не счёл его стоп-сигналом
        shared.State.LastSelfTeleport = tick()
        local steps = math.clamp(math.ceil(dist / math.max(stepBase, 4)), 1, 40)
        for i = 1, steps do
            local alpha = i / steps
            -- случайное смещение вбок: траектории двух аккаунтов не совпадают
            local dx = AntiDetect.Rand(-2, 2)
            local dz = AntiDetect.Rand(-2, 2)
            local pos = startPos.Position:Lerp(targetCFrame.Position, alpha)
                + Vector3.new(dx, 0, dz)
            root.CFrame = CFrame.new(pos) * targetCFrame.Rotation
            task.wait(AntiDetect.Rand(0.04, 0.09))
        end
        root.CFrame = targetCFrame
        return true
    end

    -- ================= СТОП-СИГНАЛЫ =================

    function AntiDetect.ReportSuspicious(reason)
        shared.State.SuspiciousCount = (shared.State.SuspiciousCount or 0) + 1
        local cfgS = (shared.ConfigData and shared.ConfigData.Safety)
            or { PauseRange = { 30, 120 } }
        local pause = AntiDetect.Rand(cfgS.PauseRange[1], cfgS.PauseRange[2])
        shared.State.PauseUntil = tick() + pause
        if logger then
            logger.Warn("AntiDetect", "стоп-сигнал: " .. tostring(reason)
                .. " | пауза " .. string.format("%.0f", pause) .. " c (#"
                .. shared.State.SuspiciousCount .. ")")
        end
    end

    function AntiDetect.IsPaused()
        return tick() < (shared.State.PauseUntil or 0)
    end

    -- Детектор: сервер дёрнул персонажа без нашего телепорта -> пауза 30-120 c.
    function AntiDetect.CheckTeleportBack()
        local char = lp and lp.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        if not root then
            return
        end
        local last = shared.State.LastRootPos
        shared.State.LastRootPos = root.Position
        if not last then
            return
        end
        local delta = (root.Position - last).Magnitude
        local recentSelf = tick() - (shared.State.LastSelfTeleport or 0) < 10
        if delta > 150 and not recentSelf then
            AntiDetect.ReportSuspicious("телепорт на старую позицию (сдвиг "
                .. string.format("%.0f", delta) .. " studs)")
        end
    end

    -- ================= ПРОФИЛЬ ЖЕЛЕЗА =================
    -- 10 окон на одной машине не должны выглядеть одинаково.

    function AntiDetect.SpoofHardwareProfile()
        if not (shared.ConfigData and shared.ConfigData.AntiDetect.SpoofHardwareProfile) then
            return
        end
        -- свой FPS cap на окно
        local fpsPool = { 60, 75, 90, 120 }
        local fpsCap = fpsPool[AntiDetect.Rng:NextInteger(1, #fpsPool)]
        pcall(function()
            if typeof(setfpscap) == "function" then
                setfpscap(fpsCap)
            end
        end)
        -- своя графика на окно
        pcall(function()
            local q = AntiDetect.Rng:NextInteger(1, 21)
            settings().Rendering.QualityLevel = q
        end)
        if logger then
            logger.Info("AntiDetect", "профиль железа: fps cap " .. fpsCap)
        end
    end

    -- ================= ОБЁРТКИ =================

    -- Все RemoteEvent/RemoteFunction вызовы идут через pcall.
    function AntiDetect.SafeFire(remote, ...)
        local args = { ... }
        local ok, err = pcall(function()
            if typeof(remote) ~= "Instance" then
                return
            end
            if remote:IsA("RemoteEvent") then
                remote:FireServer(table.unpack(args))
            elseif remote:IsA("RemoteFunction") then
                remote:InvokeServer(table.unpack(args))
            end
        end)
        if not ok and logger then
            logger.Warn("AntiDetect", "remote не дал себя вызвать: " .. tostring(err))
        end
        return ok
    end

    -- ================= ИНИЦИАЛИЗАЦИЯ =================

    function AntiDetect.Init()
        logger = shared.Logger

        if shared.ConfigData then
            AntiDetect.ApplyAccountRandomization(shared.ConfigData)
            if shared.ConfigData.Executor.HookExecutor then
                hookIdentifyExecutor()
                hookNet()
            end
        end

        AntiDetect.SpoofHardwareProfile()

        task.spawn(function()
            while true do
                pcall(AntiDetect.CheckTeleportBack)
                task.wait(2)
            end
        end)
    end

    return AntiDetect
end

-- MODULE: UI
-- Минимальный оверлей: статус, счётчики (бои / рейды / гемы), кнопка паузы.

local G = (typeof(getgenv) == "function" and getgenv()) or _G
local APL = G.APL or {}
APL.Builders = APL.Builders or {}
APL.Modules = APL.Modules or {}
APL.State = APL.State or {}
APL.Util = APL.Util or {}
G.APL = APL

local Players = game:GetService("Players")

APL.Builders["UI"] = function(shared)
    local UI = {}
    local lp = Players.LocalPlayer
    local logger = nil
    local anti = nil
    local coreGuiOk = false

    pcall(function()
        coreGuiOk = (game:GetService("CoreGui") ~= nil) and not game:GetService("GuiService"):IsTenFootInterface()
    end)
    local parent = coreGuiOk and game:GetService("CoreGui") or (lp and lp:FindFirstChild("PlayerGui"))
    if not parent then
        parent = lp and lp.PlayerGui
    end

    local screen, panel, statusLabel, countersLabel, pauseBtn, closeBtn

    local function ensure()
        if typeof(ProtectGui) == "function" then
            pcall(ProtectGui, screen)
        end
        if typeof(sethuihidden) == "function" then
            pcall(sethuihidden, screen, true)
        end
    end

    local function build()
        screen = Instance.new("ScreenGui")
        screen.Name = "APL_Overlay"
        screen.ResetOnSpawn = false

        panel = Instance.new("Frame")
        panel.Name = "Panel"
        panel.Size = UDim2.new(0, 260, 0, 132)
        panel.Position = UDim2.new(0, 12, 0, 12)
        panel.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
        panel.BackgroundTransparency = 0.12
        panel.BorderSizePixel = 0
        panel.Active = true
        panel.Draggable = true
        panel.Parent = screen

        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 8)
        corner.Parent = panel

        statusLabel = Instance.new("TextLabel")
        statusLabel.Name = "Status"
        statusLabel.Size = UDim2.new(1, -16, 0, 22)
        statusLabel.Position = UDim2.new(0, 8, 0, 8)
        statusLabel.BackgroundTransparency = 1
        statusLabel.TextColor3 = Color3.fromRGB(120, 220, 120)
        statusLabel.TextXAlignment = Enum.TextXAlignment.Left
        statusLabel.Font = Enum.Font.Code
        statusLabel.TextSize = 14
        statusLabel.Text = "APL: init"
        statusLabel.Parent = panel

        countersLabel = Instance.new("TextLabel")
        countersLabel.Name = "Counters"
        countersLabel.Size = UDim2.new(1, -16, 0, 40)
        countersLabel.Position = UDim2.new(0, 8, 0, 32)
        countersLabel.BackgroundTransparency = 1
        countersLabel.TextColor3 = Color3.fromRGB(230, 230, 230)
        countersLabel.TextXAlignment = Enum.TextXAlignment.Left
        countersLabel.TextYAlignment = Enum.TextYAlignment.Top
        countersLabel.TextWrapped = true
        countersLabel.Font = Enum.Font.Code
        countersLabel.TextSize = 12
        countersLabel.Text = "-"
        countersLabel.Parent = panel

        pauseBtn = Instance.new("TextButton")
        pauseBtn.Name = "Pause"
        pauseBtn.Size = UDim2.new(0, 118, 0, 30)
        pauseBtn.Position = UDim2.new(0, 8, 1, -38)
        pauseBtn.BackgroundColor3 = Color3.fromRGB(40, 46, 60)
        pauseBtn.BorderSizePixel = 0
        pauseBtn.Font = Enum.Font.Code
        pauseBtn.TextSize = 13
        pauseBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        pauseBtn.Text = "Пауза"
        pauseBtn.Parent = panel

        local c1 = Instance.new("UICorner")
        c1.CornerRadius = UDim.new(0, 6)
        c1.Parent = pauseBtn

        closeBtn = Instance.new("TextButton")
        closeBtn.Name = "Close"
        closeBtn.Size = UDim2.new(0, 30, 0, 30)
        closeBtn.Position = UDim2.new(1, -38, 1, -38)
        closeBtn.BackgroundColor3 = Color3.fromRGB(60, 34, 34)
        closeBtn.BorderSizePixel = 0
        closeBtn.Font = Enum.Font.Code
        closeBtn.TextSize = 13
        closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        closeBtn.Text = "X"
        closeBtn.Parent = panel

        local c2 = Instance.new("UICorner")
        c2.CornerRadius = UDim.new(0, 6)
        c2.Parent = closeBtn

        panel.Parent = screen
        screen.Parent = parent
        ensure()
    end

    function UI.Init()
        logger = shared.Logger
        anti = shared.Modules and shared.Modules.AntiDetect
        pcall(build)
        if not screen then
            if logger then
                logger.Warn("UI", "оверлей не создан — продолжаем без него")
            end
            return
        end
        UI.SetStatus("готов")
        pauseBtn.MouseButton1Click:Connect(function()
            shared.Paused = not shared.Paused
            pauseBtn.Text = shared.Paused and "Продолжить" or "Пауза"
            if logger then
                logger.Info("UI", shared.Paused and "пауза (кнопка)" or "продолжение (кнопка)")
            end
        end)
        closeBtn.MouseButton1Click:Connect(function()
            shared.State.Stopped = true
            UI.SetStatus("стоп (кнопка)")
            if logger then
                logger.Info("UI", "остановка по кнопке")
                logger.Flush()
            end
            screen:Destroy()
        end)
        task.spawn(UI.Loop)
    end

    function UI.SetStatus(text)
        if not statusLabel then
            return
        end
        statusLabel.Text = "APL: " .. tostring(text)
    end

    function UI.AddCounter(name, value)
        UI.Counters = UI.Counters or {}
        UI.Counters[name] = value
    end

    function UI.IncCounter(name)
        UI.Counters = UI.Counters or {}
        UI.Counters[name] = (UI.Counters[name] or 0) + 1
    end

    function UI.GetCounter(name)
        return (UI.Counters or {})[name] or 0
    end

    function UI.Loop()
        while true do
            pcall(function()
                local pausedMark = shared.Paused and " [ПАУЗА]" or ""
                local runtime = math.floor((tick() - (shared.State.StartTick or tick())) / 60)
                local parts = {
                    "время: " .. tostring(math.floor(runtime / 60)) .. "ч" .. tostring(runtime % 60) .. "м",
                }
                local c = UI.Counters or {}
                if c.WorldBoss and c.WorldBoss > 0 then
                    parts[#parts + 1] = "мировой босс: " .. c.WorldBoss
                end
                if c.Raids and c.Raids > 0 then
                    parts[#parts + 1] = "рейды: " .. c.Raids
                end
                if c.Infinite and c.Infinite > 0 then
                    parts[#parts + 1] = "бесконечный: " .. c.Infinite
                end
                if c.Stage and c.Stage > 0 then
                    parts[#parts + 1] = "стадия: " .. c.Stage
                end
                parts[#parts + 1] = "пересылок: " .. (c.Sent or 0)
                countersLabel.Text = table.concat(parts, "\n") .. pausedMark
            end)
            task.wait(2)
        end
    end

    return UI
end

-- MODULE: Party
-- Хостинг пати, автоджойн, распределение опыта, контроль отставания.

local G = (typeof(getgenv) == "function" and getgenv()) or _G
local APL = G.APL or {}
APL.Builders = APL.Builders or {}
APL.Modules = APL.Modules or {}
APL.State = APL.State or {}
APL.Util = APL.Util or {}
G.APL = APL

local Players = game:GetService("Players")

APL.Builders["Party"] = function(shared)
    local Party = {}
    local logger = nil
    local anti = nil
    local remotes = {}

    local function findRemote(patterns)
        return shared.Util.findRemote(patterns)
    end

    function Party.Init()
        logger = shared.Logger
        anti = shared.Modules and shared.Modules.AntiDetect
        remotes = {
            create = findRemote({ "PartyCreate", "PartyHost", "CreateParty" }),
            join = findRemote({ "PartyJoin", "JoinParty", "PartyInvite" }),
            leave = findRemote({ "PartyLeave", "LeaveParty" }),
            boost = findRemote({ "PartyBoost", "Boost" }),
            equip = findRemote({ "Equip", "Team", "Loadout" }),
            unequip = findRemote({ "Unequip", "UnequipTeam" }),
        }
        if remotes.create then
            logger.Info("Party", "пати-remote найден: " .. remotes.create:GetFullName())
        else
            logger.Warn("Party", "пати-remote не найден — пати через UI-кнопки")
        end
    end

    function Party.CanHost()
        local cfg = shared.ConfigData
        return cfg and cfg.Account and cfg.Account.Role == "Main" and cfg.Party.Host
    end

    function Party.Host()
        if not remotes.create then
            return false
        end
        if anti then
            anti.Jitter(nil)
        else
            task.wait(0.15)
        end
        local ok = anti and anti.SafeFire(remotes.create) or false
        if not ok then
            ok = pcall(function()
                remotes.create:FireServer()
            end)
        end
        if logger then
            logger.Info("Party", "хост пати: " .. tostring(ok))
        end
        return ok
    end

    function Party.Join(player)
        if not remotes.join then
            return false
        end
        if anti then
            anti.Jitter(nil)
        end
        local ok = anti and anti.SafeFire(remotes.join, player) or false
        if not ok then
            ok = pcall(function()
                remotes.join:FireServer(player)
            end)
        end
        if logger then
            logger.Info("Party", "джойн пати: " .. tostring(player) .. " -> " .. tostring(ok))
        end
        return ok
    end

    -- Мейн хостит, остальные дджойнятся по имени.
    function Party.EnsureMembership()
        local cfg = shared.ConfigData
        if not cfg then
            return
        end
        local lp = Players.LocalPlayer
        if not lp then
            return
        end
        if Party.CanHost() then
            Party.Host()
            return
        end
        local hostName = cfg.Party.HostName or cfg.Account.MainName
        if hostName == "" or hostName == lp.Name then
            return
        end
        local deadline = tick() + 30
        while tick() < deadline do
            local host = Players:FindFirstChild(hostName)
            if host then
                for attempt = 1, 3 do
                    if Party.Join(host) then
                        break
                    end
                    task.wait(1)
                end
                return
            end
            task.wait(2)
        end
        if logger then
            logger.Warn("Party", "хост не найден за 30 с: " .. hostName)
        end
    end

    -- Уровень игрока через leaderstats или атрибут.
    local function getLevel(plr)
        local result = 1
        pcall(function()
            local ls = plr:FindFirstChild("leaderstats")
            if ls then
                local lv = ls:FindFirstChild("Level")
                    or ls:FindFirstChild(shared.ConfigData.Patch.LevelStatName)
                if lv and lv:IsA("IntValue") then
                    result = lv.Value
                    return
                end
            end
            local viaAttr = plr:GetAttribute(shared.ConfigData.Patch.LevelStatName)
                or plr:GetAttribute("Level")
            if type(viaAttr) == "number" then
                result = viaAttr
            end
        end)
        return result
    end

    Party.GetLevel = getLevel

    -- Альты держатся на MainLead позади мейна: альт не качается, пока не отстал.
    function Party.CheckMainLead()
        local cfg = shared.ConfigData
        if not cfg or not cfg.Party.LevelEvenly then
            return true
        end
        local lp = Players.LocalPlayer
        if not lp then
            return true
        end
        local roleName = cfg.Account.Role
        if roleName == "Main" then
            return true
        end
        local hostName = cfg.Party.HostName or cfg.Account.MainName
        local host = hostName and Players:FindFirstChild(hostName)
        if not host then
            return true
        end
        local hostLevel = getLevel(host)
        local myLevel = getLevel(lp)
        if myLevel >= hostLevel - (cfg.Party.MainLead or 15) then
            return false
        end
        return true
    end

    -- Уравнивание: не обгонять собратьев-альтов больше чем на 2 уровня.
    function Party.CheckLevelEvenly()
        local cfg = shared.ConfigData
        if not cfg or not cfg.Party.LevelEvenly then
            return true
        end
        local lp = Players.LocalPlayer
        if not lp then
            return true
        end
        -- мейн не уравнивается: он и должен быть впереди
        if cfg.Account.Role == "Main" then
            return true
        end
        local myLevel = getLevel(lp)
        local alts = 0
        local sum = 0
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= lp and plr.Name ~= (cfg.Party.HostName or "") then
                local lv = getLevel(plr)
                if lv > 0 then
                    alts = alts + 1
                    sum = sum + lv
                end
            end
        end
        if alts == 0 then
            return true
        end
        local avg = sum / alts
        if myLevel > avg + 2 then
            return false
        end
        return true
    end

    -- Цикл: Main держит пати (раз в 90 с), альты джойнятся раз в 60 с,
    -- а не долбят remote каждые 5 секунд.
    function Party.Loop()
        local cfg = shared.ConfigData
        if not cfg then
            return
        end
        local lastHost = 0
        local lastJoin = 0
        while not (shared.State and shared.State.Stopped) do
            pcall(function()
                if Party.CanHost() then
                    if tick() - lastHost > 90 then
                        lastHost = tick()
                        Party.Host()
                    end
                elseif cfg.Party.AutoJoin and tick() - lastJoin > 60 then
                    lastJoin = tick()
                    Party.EnsureMembership()
                end
            end)
            if anti then
                anti.Wait(5)
            else
                task.wait(5)
            end
        end
    end

    return Party
end

-- MODULE: Evolve
-- Awakening (пробуждение героя на 60 ур.), grades (дубликаты), апгрейд гира.
-- Бонды и медали в игре отсутствуют (Update 5): соответствующие remote ищутся и молча пропускаются.

local G = (typeof(getgenv) == "function" and getgenv()) or _G
local APL = G.APL or {}
APL.Builders = APL.Builders or {}
APL.Modules = APL.Modules or {}
APL.State = APL.State or {}
APL.Util = APL.Util or {}
G.APL = APL

APL.Builders["Evolve"] = function(shared)
    local Evolve = {}
    local logger = nil
    local anti = nil
    local remotes = {}

    local function findRemote(patterns)
        return shared.Util.findRemote(patterns)
    end

    -- Пул юнитов игрока: ReplicatedStorage / PlayerData / профиль.
    function Evolve.GetUnits()
        local container
        pcall(function()
            local path = shared.ConfigData.Patch.UnitsContainer
            local obj = game
            if path == "auto" or not path or path == "" then
                local rs = game:GetService("ReplicatedStorage")
                local candidates = { "Units", "PlayerData", "Profiles", "Inventory", "Heroes" }
                for _, name in ipairs(candidates) do
                    local inst = rs:FindFirstChild(name)
                    if inst then
                        container = inst
                        break
                    end
                end
            else
                for _, seg in ipairs(string.split(path, ".")) do
                    obj = obj:FindFirstChild(seg)
                    if not obj then
                        break
                    end
                end
                container = obj ~= game and obj or nil
            end
        end)
        if not container then
            return {}
        end

        local units = {}
        pcall(function()
            if container:IsA("Folder") then
                for _, child in ipairs(container:GetChildren()) do
                    if child:IsA("Folder") or child:IsA("Configuration") or child:IsA("ModuleScript") then
                        table.insert(units, child)
                    end
                end
            else
                for key, value in pairs(container) do
                    if type(value) == "table" then
                        table.insert(units, { Name = key, Data = value })
                    end
                end
            end
        end)
        return units
    end

    -- Уровень юнита: атрибут или свойство.
    local function unitLevel(unit)
        local v = 1
        pcall(function()
            if typeof(unit) == "Instance" then
                local lv = unit:GetAttribute("Level")
                    or unit:FindFirstChild("Level")
                if type(lv) == "number" then
                    v = lv
                elseif typeof(lv) == "Instance" then
                    v = lv.Value
                end
            elseif type(unit) == "table" then
                v = unit.Level or unit.Data and unit.Data.Level or 1
            end
        end)
        return v
    end

    local function unitName(unit)
        local n = "?"
        pcall(function()
            if typeof(unit) == "Instance" then
                n = unit.Name
            elseif type(unit) == "table" then
                n = unit.Name or "unit"
            end
        end)
        return n
    end

    function Evolve.Init()
        logger = shared.Logger
        anti = shared.Modules and shared.Modules.AntiDetect
        remotes = {
            evolve = findRemote({ "Awaken", "Awakening", "Evolve" }),
            starUp = findRemote({ "Grade", "StarUp", "GradeUp" }),
            bond = findRemote({ "Bond" }),
            craft = findRemote({ "Craft", "Medal" }),
            gearUpgrade = findRemote({ "GearUpgrade", "UpgradeGear", "Reforge" }),
        }
        for key, remote in pairs(remotes) do
            if remote then
                logger.Info("Evolve", "remote " .. key .. " -> " .. remote:GetFullName())
            end
        end
    end

    -- Авто-пробуждение: юниты на 60+ ур. получают Awakening, если хватает ресурсов.
    function Evolve.Process()
        local cfg = shared.ConfigData
        local count = 0
        if cfg.Evolve.AutoEvolve and remotes.evolve then
            for _, unit in ipairs(Evolve.GetUnits()) do
                if count >= 12 then
                    break
                end
                if anti then
                    anti.Jitter(nil)
                end
                local ok = anti and anti.SafeFire(remotes.evolve, unitName(unit)) or false
                if ok then
                    count = count + 1
                end
            end
        end
        if count > 0 and logger then
            logger.Info("Evolve", "пробуждение: попыток " .. count)
        end
        return count
    end

    -- Медалей в Update 5 нет; remote ищется на случай возврата механики.
    function Evolve.CraftMedals()
        local cfg = shared.ConfigData
        if not (cfg.Evolve.CraftMedals and remotes.craft) then
            return 0
        end
        if anti then
            anti.Jitter(nil)
        end
        local ok = anti and anti.SafeFire(remotes.craft, "Medal") or false
        if ok and logger then
            logger.Info("Evolve", "медали: крафт запущен")
        end
        return ok and 1 or 0
    end

    -- Grades: дубликаты -> +8% HP/ATK за степень, до 5.
    function Evolve.StarUp()
        local cfg = shared.ConfigData
        if not (cfg.Evolve.StarUp and remotes.starUp) then
            return 0
        end
        local count = 0
        for _, unit in ipairs(Evolve.GetUnits()) do
            if count >= 6 then
                break
            end
            if anti then
                anti.Jitter(nil)
            end
            if anti and anti.SafeFire(remotes.starUp, unitName(unit)) then
                count = count + 1
            end
        end
        if count > 0 and logger then
            logger.Info("Evolve", "grades: попыток " .. count)
        end
        return count
    end

    -- Бондов в игре нет; оставлено на случай возврата механики.
    function Evolve.BondAll()
        local cfg = shared.ConfigData
        if not (cfg.Evolve.BondAll and remotes.bond) then
            return 0
        end
        local count = 0
        for _, unit in ipairs(Evolve.GetUnits()) do
            if count >= 8 then
                break
            end
            if anti then
                anti.Jitter(nil)
            end
            if anti and anti.SafeFire(remotes.bond, unitName(unit), cfg.Evolve.BondLevel) then
                count = count + 1
            end
        end
        if count > 0 and logger.Info then
            logger.Info("Evolve", "бонды: попыток " .. count)
        end
        return count
    end

    -- Апгрейд гира: сортировка по Power, приоритет atk.
    function Evolve.UpgradeGear()
        local cfg = shared.ConfigData
        if not (cfg.Evolve.AutoUpgradeGear and remotes.gearUpgrade) then
            return 0
        end
        if anti then
            anti.Jitter(nil)
        end
        local ok = anti and anti.SafeFire(remotes.gearUpgrade, cfg.Evolve.GearSortBy, cfg.Evolve.GearStat) or false
        if ok and logger then
            logger.Info("Evolve", "гир: апгрейд запущен (" .. cfg.Evolve.GearSortBy .. "/" .. cfg.Evolve.GearStat .. ")")
        end
        return ok and 1 or 0
    end

    -- Общий цикл апгрейда; вызывается из фарма между боями.
    function Evolve.Run()
        local results = 0
        results = results + Evolve.Process()
        results = results + Evolve.StarUp()
        results = results + Evolve.BondAll()
        results = results + Evolve.CraftMedals()
        results = results + Evolve.UpgradeGear()
        return results
    end

    return Evolve
end

-- MODULE: Crests
-- Гербовые жетоны: авто-крутки до тира Secret с резервом жетонов.

local G = (typeof(getgenv) == "function" and getgenv()) or _G
local APL = G.APL or {}
APL.Builders = APL.Builders or {}
APL.Modules = APL.Modules or {}
APL.State = APL.State or {}
APL.Util = APL.Util or {}
G.APL = APL

APL.Builders["Crests"] = function(shared)
    local Crests = {}
    local logger = nil
    local anti = nil
    local rollRemote = nil
    local TIER_ORDER = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Secret" }

    local function tierIndex(name)
        for i, tier in ipairs(TIER_ORDER) do
            if string.lower(tier) == string.lower(name or "") then
                return i
            end
        end
        return nil
    end

    local function findRemote(patterns)
        return shared.Util.findRemote(patterns)
    end

    function Crests.Init()
        logger = shared.Logger
        anti = shared.Modules and shared.Modules.AntiDetect
        rollRemote = findRemote({ "Crest", "Token" })
        if rollRemote then
            logger.Info("Crests", "remote найден: " .. rollRemote:GetFullName())
        else
            logger.Warn("Crests", "remote не найден — крутки недоступны")
        end
    end

    -- Резерв жетонов: KeepTokens = не опускаться ниже KeepAmount.
    local function tokenBalance()
        local bal = math.huge
        pcall(function()
            local lp = game:GetService("Players").LocalPlayer
            local ls = lp:FindFirstChild("leaderstats")
            local stat = ls and (ls:FindFirstChild("CrestTokens")
                or ls:FindFirstChild("Tokens")
                or ls:FindFirstChild(shared.ConfigData.Patch.LevelStatName))
            if stat and stat:IsA("IntValue") then
                bal = stat.Value
            end
        end)
        return bal
    end

    -- Скан окна сумки/жетонов: есть ли уже Secret-герб.
    local function hasTargetTier()
        local cfg = shared.ConfigData
        local target = tierIndex(cfg and cfg.Crests.StopAt or "Secret")
        local found = false
        pcall(function()
            local rs = game:GetService("ReplicatedStorage")
            local container = rs:FindFirstChild("Crests")
            local lp = game:GetService("Players").LocalPlayer
            local profile = lp and (lp:FindFirstChild("Crests")
                or lp:WaitForChild("Data", 5))
            local bag = container or profile
            if bag then
                for _, item in ipairs(bag:GetDescendants()) do
                    local tier = item:GetAttribute("Tier")
                        or item:FindFirstChild("Tier")
                    local tierName = type(tier) == "string" and tier
                        or (typeof(tier) == "Instance" and tier.Value)
                    if tierName and (tierIndex(tierName) or 0) >= target then
                        found = true
                        break
                    end
                end
            end
        end)
        return found
    end

    -- Основной цикл круток.
    function Crests.Run()
        local cfg = shared.ConfigData
        if not (cfg and cfg.Crests.Auto and rollRemote) then
            return 0
        end
        if hasTargetTier() then
            if logger then
                logger.Info("Crests", "тир " .. cfg.Crests.StopAt .. " уже есть — крутки на паузе")
            end
            return 0
        end
        local rolls = 0
        for i = 1, 20 do
            if cfg.Crests.KeepTokens then
                local bal = tokenBalance()
                if bal ~= math.huge and bal <= (cfg.Crests.KeepAmount or 10) then
                    if logger then
                        logger.Info("Crests", "жетонов мало (" .. tostring(bal) .. ") — стоп круток")
                    end
                    break
                end
            end
            if anti then
                anti.Jitter(nil)
            end
            local ok = anti and anti.SafeFire(rollRemote) or false
            if ok then
                rolls = rolls + 1
            end
            if hasTargetTier() then
                if logger then
                    logger.Info("Crests", "тир " .. cfg.Crests.StopAt .. " получен")
                end
                break
            end
            if anti then
                anti.Wait(1)
            else
                task.wait(1)
            end
        end
        return rolls
    end

    return Crests
end

-- MODULE: Daily
-- Ежедневки: клеймы и миссии раз в N минут, а не в лоб.

local G = (typeof(getgenv) == "function" and getgenv()) or _G
local APL = G.APL or {}
APL.Builders = APL.Builders or {}
APL.Modules = APL.Modules or {}
APL.State = APL.State or {}
APL.Util = APL.Util or {}
G.APL = APL

APL.Builders["Daily"] = function(shared)
    local Daily = {}
    local logger = nil
    local anti = nil
    local remotes = {}

    local CLAIM_COOLDOWN = 3600 -- повторная попытка клейма раз в час, не чаще

    local function findRemote(patterns)
        return shared.Util.findRemote(patterns)
    end

    function Daily.Init()
        logger = shared.Logger
        anti = shared.Modules and shared.Modules.AntiDetect
        remotes = {
            claim = findRemote({ "DailyClaim", "ClaimDaily", "Claim" }),
            missions = findRemote({ "Mission", "Quest", "QuestClaim" }),
            redeem = findRemote({ "Redeem", "RedeemCode", "Code" }),
        }
        for k, v in pairs(remotes) do
            if v then
                logger.Info("Daily", "remote " .. k .. " -> " .. v:GetFullName())
            end
        end
        if not remotes.claim then
            logger.Warn("Daily", "claim-remote не найден")
        end
    end

    function Daily.Claim()
        local cfg = shared.ConfigData
        if not (cfg and cfg.Daily.AutoClaim and remotes.claim) then
            return false
        end
        if anti then
            anti.Jitter(nil)
        end
        local ok = anti and anti.SafeFire(remotes.claim) or false
        if ok and logger then
            logger.Info("Daily", "клейм ежедневки: отправлен")
        end
        return ok
    end

    function Daily.Missions()
        local cfg = shared.ConfigData
        if not (cfg and cfg.Daily.AutoMissions and remotes.missions) then
            return 0
        end
        local count = 0
        for i = 1, 3 do
            if anti then
                anti.Jitter(nil)
            end
            if anti and anti.SafeFire(remotes.missions, "Claim") then
                count = count + 1
            end
        end
        if count > 0 and logger then
            logger.Info("Daily", "миссии: попыток клейма " .. count)
        end
        return count
    end

    -- Редим кодов: одноразовые, после перезапуска не повторяем (State.Redeemed).
    -- Коды требуют 25 уровень (факт игры): до 25 не трогаем - иначе сервер отклонит.
    function Daily.RedeemCodes()
        local cfg = shared.ConfigData
        if not (cfg and cfg.Daily.AutoRedeem and remotes.redeem) then
            return 0
        end
        local lp = game:GetService("Players").LocalPlayer
        local level = 0
        pcall(function()
            local ls = lp:FindFirstChild("leaderstats")
            local lv = ls and (ls:FindFirstChild("Level")
                or ls:FindFirstChild(cfg.Patch.LevelStatName))
            if type(lv) == "number" then
                level = lv
            elseif typeof(lv) == "Instance" and lv:IsA("NumberValue") then
                level = lv.Value
            else
                level = tonumber(lp:GetAttribute("Level")
                    or lp:GetAttribute(cfg.Patch.LevelStatName)) or 0
            end
        end)
        if level < 25 then
            return 0 -- рано: подрастём - коды подхватятся в следующем цикле
        end
        shared.State.Redeemed = shared.State.Redeemed or {}
        local count = 0
        for _, code in ipairs(cfg.Daily.Codes or {}) do
            if type(code) == "string" and code ~= "" and not shared.State.Redeemed[code] then
                if anti then
                    anti.Jitter(nil)
                end
                local ok = anti and anti.SafeFire(remotes.redeem, code) or false
                -- remote молчит: код не засчитываем (последует retry в след. цикле)
                if ok then
                    shared.State.Redeemed[code] = os.date("%Y-%m-%d")
                    count = count + 1
                end
            end
        end
        if count > 0 and logger then
            logger.Info("Daily", "коды: за-редимлено " .. count)
        end
        return count
    end

    -- Проверка "по расписанию": раз в час, не в каждом цикле фарма.
    function Daily.Run()
        local now = os.time()
        local last = shared.State.DayCounters and shared.State.DayCounters.LastDailyCheck or 0
        if now - last < CLAIM_COOLDOWN then
            return 0
        end
        shared.State.DayCounters.LastDailyCheck = now
        local results = 0
        pcall(Daily.Claim)
        results = results + Daily.Missions()
        results = results + Daily.RedeemCodes()
        return results
    end

    return Daily
end

-- MODULE: Farm
-- Приоритетный цикл фарма: мировой босс -> рейды -> бесконечный -> стадия 13-5.
-- Сам выбирает самое доходное действие; если цель не найдена за 30 с - переключается.

local G = (typeof(getgenv) == "function" and getgenv()) or _G
local APL = G.APL or {}
APL.Builders = APL.Builders or {}
APL.Modules = APL.Modules or {}
APL.State = APL.State or {}
APL.Util = APL.Util or {}
G.APL = APL

local Players = game:GetService("Players")

APL.Builders["Farm"] = function(shared)
    local Farm = {}
    local logger = nil
    local anti = nil
    local ui = nil
    local party = nil
    local evolve = nil
    local crests = nil
    local daily = nil
    local trade = nil
    local remotes = {}

    local TARGET_TIMEOUT = 30 -- секунд на поиск цели, потом следующий пункт очереди

    -- кулдауны "недоступных" режимов: не дёргать remote 30 с после неудачи
    local cooldowns = {}

    local function findRemote(patterns)
        return shared.Util.findRemote(patterns)
    end

    function Farm.Init()
        logger = shared.Logger
        anti = shared.Modules and shared.Modules.AntiDetect
        ui = shared.Modules and shared.Modules.UI
        party = shared.Modules and shared.Modules.Party
        evolve = shared.Modules and shared.Modules.Evolve
        crests = shared.Modules and shared.Modules.Crests
        daily = shared.Modules and shared.Modules.Daily
        trade = shared.Modules and shared.Modules.Trade
        remotes = {
            worldBoss = findRemote({ "WorldBoss", "WorldBossFight", "BossFight" }),
            raid = findRemote({ "RaidStart", "Raid", "StartRaid" }),
            infinite = findRemote({ "Infinite", "Endless", "WaveStart" }),
            stage = findRemote({ "Stage", "Story", "FarmStage" }),
            speed = findRemote({ "BattleSpeed", "Speed" }),
            resetWave = findRemote({ "ResetWave", "WaveReset", "Reset" }),
        }
        for k, v in pairs(remotes) do
            logger.Info("Farm", "remote " .. k .. " -> " .. v:GetFullName())
        end
        if not next(remotes) then
            logger.Warn("Farm", "боевые remote не найдены — после патча проверить Patch-константы")
        end

        -- лог всех remote для отладки: ищем реальные имена в игре
        pcall(function()
            local rs = game:GetService("ReplicatedStorage")
            local count = 0
            for _, inst in ipairs(rs:GetDescendants()) do
                if inst.ClassName == "RemoteEvent" or inst.ClassName == "RemoteFunction" then
                    logger.Info("Farm", "REMOTE: " .. inst:GetFullName() .. " [" .. inst.ClassName .. "]")
                    count = count + 1
                end
            end
            logger.Info("Farm", "всего remote в ReplicatedStorage: " .. count)
        end)

        -- зонд скорости: перебираем варианты, пока не найдём рабочий формат
        pcall(function()
            local speedRemote = remotes.speed
            if not speedRemote then
                logger.Warn("Farm", "remote для скорости НЕ НАЙДЕН")
                return
            end
            local variants = {
                { args = { 10 }, label = "просто 10" },
                { args = { "BattleSpeed", 10 }, label = "ключ+значение" },
                { args = { { BattleSpeed = 10 } }, label = "таблица BattleSpeed=10" },
                { args = { "Speed", 10 }, label = "ключ+значение (Speed)" },
                { args = { "BattleSpeed" }, label = "только ключ" },
            }
            for i, v in ipairs(variants) do
                local ok, result = pcall(function()
                    return speedRemote:InvokeServer(table.unpack(v.args))
                end)
                logger.Info("Farm", "зонд скорости #" .. i .. " (" .. v.label .. "): "
                    .. tostring(ok) .. " | ответ: " .. tostring(result))
            end
            -- чтение текущего значения: без аргументов
            local ok2, current = pcall(function()
                return speedRemote:InvokeServer()
            end)
            logger.Info("Farm", "текущая скорость (чтение): " .. tostring(ok2) .. " | " .. tostring(current))
        end)
        -- Setting-событие: игра может ставить скорость через настройки
        pcall(function()
            local setting = findRemote({ "Setting" })
            if setting then
                logger.Info("Farm", "тест Setting: отправка {BattleSpeed=10}")
                local ok = anti.SafeFire(setting, { BattleSpeed = 10 })
                logger.Info("Farm", "тест Setting: результат " .. tostring(ok))
            end
        end)
        -- поиск кнопок скорости в PlayerGui: игра может ставить скорость кликом
        pcall(function()
            local lp = game:GetService("Players").LocalPlayer
            local found = 0
            for _, inst in ipairs(lp.PlayerGui:GetDescendants()) do
                local name = inst.Name:lower()
                if name:find("speed") or name:find("x2") or name:find("x3") then
                    logger.Info("Farm", "UI скорость: " .. inst:GetFullName()
                        .. " [" .. inst.ClassName .. "]")
                    found = found + 1
                    if found >= 10 then
                        break
                    end
                end
            end
        end)
    end

    -- ================= ОБЩЕЕ: ПАУЗА, ОЖИДАНИЕ БОЯ =================

    local function paused()
        if shared.Paused then
            return true
        end
        if anti and anti.IsPaused() then
            return true
        end
        return false
    end

    -- Применить BattleSpeed один раз перед боем.
    local function applyBattleSpeed()
        if not (remotes.speed and anti) then
            return
        end
        local speed = shared.ConfigData.AntiDetect.BattleSpeed
        anti.SafeFire(remotes.speed, speed)

        -- клик по UI-кнопке скорости: игра применяет скорость через HUD.Speed
        pcall(function()
            local lp = Players.LocalPlayer
            local hud = lp.PlayerGui:FindFirstChild("RollBrawl")
                and lp.PlayerGui.RollBrawl:FindFirstChild("HUD")
            if hud then
                local speedBtn = hud:FindFirstChild("Speed")
                if speedBtn and speedBtn:IsA("ImageButton") then
                    speedBtn.MouseButton1Click:Fire()
                end
            end
        end)
    end

    -- Есть ли маркер активного боя (окно боя / волна).
    local function battleActive()
        local found = false
        pcall(function()
            local rs = game:GetService("ReplicatedStorage")
            for _, marker in ipairs(shared.ConfigData.Patch.BattleActiveNames) do
                if workspace:FindFirstChild(marker)
                    or rs:FindFirstChild(marker)
                    or (Players.LocalPlayer.PlayerGui:FindFirstChild(marker)) then
                    found = true
                    break
                end
            end
        end)
        return found
    end

    -- Ждём конца боя; таймаут - чтобы не виснуть.
    local function WaitForEndOfBattle(maxWait)
        applyBattleSpeed()
        local deadline = tick() + (maxWait or 120)
        while tick() < deadline do
            if not battleActive() then
                break
            end
            if anti then
                anti.Wait(1)
            else
                task.wait(1)
            end
        end
        -- компенсация ускорения: при speed 4-10 даём серверу "человеческую" паузу
        if anti then
            local penalty = anti.SpeedPenalty()
            anti.Wait(penalty)
        else
            task.wait(1)
        end
    end

    -- ================= 1. МИРОВОЙ БОСС (Abyssal Devil) =================
    -- World Boss — кнопка в меню: физической модели босса в workspace нет.
    -- Remote-проверка доступности (если есть) + попытки боя; недоступен - кулдаун 10 мин.

    local function bossAvailable()
        local probe = findRemote({ "BossStatus", "WorldBossStatus", "CanFightBoss", "BossActive" })
        if not probe then
            return true -- статус-remote нет: просто пробуем, промах = кулдаун
        end
        local ok = anti and anti.SafeFire(probe)
        return ok ~= nil and ok ~= false
    end

    function Farm.WorldBoss()
        local cfg = shared.ConfigData
        if not remotes.worldBoss then
            return false
        end
        if not bossAvailable() then
            cooldowns.WorldBoss = tick() + 600
            logger.Info("Farm", "мировой босс недоступен (статус) - кулдаун 10 мин")
            return false
        end
        local counters = shared.State.DayCounters
        local fights = cfg.Farm.WorldBossFights
        local done = 0
        local noFight = 0
        for i = 1, fights do
            if paused() or shared.State.Stopped then
                break
            end
            anti.Jitter()
            if not anti.SafeFire(remotes.worldBoss) then
                logger.Warn("Farm", "мировой босс: remote молчит - выходим из цикла")
                cooldowns.WorldBoss = tick() + 600
                break
            end
            -- даём серверу 3 с на старт боя; если маркер не появился - босса нет
            anti.Wait(3)
            if not battleActive() then
                noFight = noFight + 1
                if noFight >= 2 then
                    logger.Info("Farm", "мировой босс не срабатывает - кулдаун 10 мин (босс мёртв?)")
                    cooldowns.WorldBoss = tick() + 600
                    break
                end
            else
                WaitForEndOfBattle(120)
                done = done + 1
                counters.WorldBoss = (counters.WorldBoss or 0) + 1
                if ui then
                    ui.IncCounter("WorldBoss")
                end
            end
        end
        if done > 0 then
            logger.Info("Farm", "мировой босс: " .. done .. " боёв")
        end
        return done > 0
    end

    -- ================= 2. РЕЙДЫ =================

    function Farm.Raids()
        local cfg = shared.ConfigData
        if not remotes.raid then
            return false
        end
        if cooldowns.Raids and tick() < cooldowns.Raids then
            return false
        end
        local counters = shared.State.DayCounters
        local done = counters.Raids or 0
        if done >= cfg.Farm.RaidLimit then
            return false
        end
        -- приоритет боссов: Owl Empress -> Siege Golem -> Gun Devil (Update 5)
        local startedAny = false
        for _, bossName in ipairs(cfg.Farm.BossPriority) do
            if paused() or shared.State.Stopped then
                break
            end
            if done >= cfg.Farm.RaidLimit then
                break
            end
            -- 30-секундный поиск цели на каждый босс
            local started = false
            local deadline = tick() + TARGET_TIMEOUT
            while tick() < deadline and not started do
                anti.Jitter()
                started = anti.SafeFire(remotes.raid, bossName, cfg.Farm.RaidDifficulty)
                if not started then
                    anti.Wait(2)
                end
            end
            if not started then
                logger.Info("Farm", "рейд " .. bossName .. " не найден за 30 с - следующий")
            else
                WaitForEndOfBattle(180)
                done = done + 1
                counters.Raids = done
                startedAny = true
                if ui then
                    ui.IncCounter("Raids")
                end
                anti.Wait(2)
            end
        end
        -- ни один рейд не стартовал: у аккаунта, скорее всего, нет доступа - кулдаун 10 мин
        if not startedAny then
            cooldowns.Raids = tick() + 600
            logger.Info("Farm", "рейды не стартовали - кулдаун 10 мин")
        end
        return startedAny
    end

    -- ================= 3. БЕСКОНЕЧНЫЙ РЕЖИМ =================

    function Farm.Infinite()
        local cfg = shared.ConfigData
        if not (cfg.Farm.InfiniteLoop and remotes.infinite) then
            return false
        end
        if cooldowns.Infinite and tick() < cooldowns.Infinite then
            return false
        end
        local counters = shared.State.DayCounters
        local rounds = 0
        while not (paused() or shared.State.Stopped) do
            if (counters.Infinite or 0) >= cfg.Farm.FightsPerStage then
                break
            end
            anti.Jitter()
            if not anti.SafeFire(remotes.infinite) then
                logger.Warn("Farm", "бесконечный: remote молчит - выходим")
                cooldowns.Infinite = tick() + 600
                break
            end
            rounds = rounds + 1
            counters.Infinite = (counters.Infinite or 0) + 1
            if ui then
                ui.IncCounter("Infinite")
            end
            -- ресет по волне: дошли до ResetAtWave - сбрасываем
            pcall(function()
                local waveValue = nil
                for _, scope in ipairs({ workspace, game:GetService("ReplicatedStorage") }) do
                    local w = scope:FindFirstChild("Wave")
                    if w then
                        if w:IsA("NumberValue") or w:IsA("IntValue") then
                            waveValue = w.Value
                        elseif w:IsA("BasePart") or w:IsA("TextLabel") then
                            waveValue = w:GetAttribute("Value") or w.Text
                        end
                        break
                    end
                end
                waveValue = tonumber(waveValue)
                if waveValue and waveValue >= cfg.Farm.ResetAtWave and remotes.resetWave then
                    anti.Jitter()
                    anti.SafeFire(remotes.resetWave)
                    logger.Info("Farm", "бесконечный: ресет на волне " .. waveValue)
                end
            end)
            WaitForEndOfBattle(120)
        end
        if rounds > 0 then
            logger.Info("Farm", "бесконечный: " .. rounds .. " раундов")
        end
        return rounds > 0
    end

    -- ================= 4. СТАДИЯ 13-5 (ФОЛБЭК) =================

    function Farm.Stage(stage)
        local cfg = shared.ConfigData
        if not remotes.stage then
            return false
        end
        -- если ранее поймали "стадия недоступна" - работаем на 1-1 (есть у всех)
        if shared.State.StageFallback then
            stage = shared.State.StageFallback
        end
        local target = stage or cfg.Farm.FallbackStage
        local counters = shared.State.DayCounters
        local rounds = 0
        for i = 1, cfg.Farm.FightsPerStage do
            if paused() or shared.State.Stopped then
                break
            end
            anti.Jitter()
            if not anti.SafeFire(remotes.stage, target) then
                logger.Warn("Farm", "стадия " .. target .. ": remote молчит, пауза")
                -- стадия недоступна (не пройдена история?) -> фолбэк на 1-1
                if target ~= "1-1" then
                    logger.Info("Farm", "стадия " .. target .. " недоступна - фолбэк 1-1")
                    shared.State.StageFallback = "1-1"
                end
                anti.Wait(10)
                break
            end
            rounds = rounds + 1
            counters.Stage = (counters.Stage or 0) + 1
            if ui then
                ui.IncCounter("Stage")
            end
            WaitForEndOfBattle(120)
        end
        if rounds > 0 then
            logger.Info("Farm", "стадия " .. target .. ": " .. rounds .. " боёв")
        end
        return rounds > 0
    end

    -- ================= СБОР ЛУТА С ЗЕМЛИ =================

    function Farm.CollectDrops()
        local cfg = shared.ConfigData
        if not cfg.Farm.CollectDrops then
            return 0
        end
        local lp = Players.LocalPlayer
        if not (lp and lp.Character) then
            return 0
        end
        local picked = 0
        pcall(function()
            for _, obj in ipairs(workspace:GetDescendants()) do
                if picked >= 15 then
                    break
                end
                if obj:IsA("BasePart") then
                    local nameMatch = false
                    for _, kw in ipairs(cfg.Patch.DropKeywords) do
                        if obj.Name:find(kw, 1, true) then
                            nameMatch = true
                            break
                        end
                    end
                    if nameMatch and obj.Transparency < 1 then
                        if anti then
                            anti.Click(obj, "Touch")
                        end
                        picked = picked + 1
                    end
                end
            end
        end)
        if picked > 0 then
            logger.Info("Farm", "лут собран: " .. picked .. " объектов")
        end
        return picked
    end

    -- ================= ДИСПЕТЧЕР ПРИОРИТЕТОВ =================

    local function pickActivity()
        local cfg = shared.ConfigData
        local counters = shared.State.DayCounters
        local now = tick()
        -- 1. мировой босс
        if remotes.worldBoss and (counters.WorldBoss or 0) < cfg.Farm.WorldBossFights
            and (not cooldowns.WorldBoss or now >= cooldowns.WorldBoss) then
            return "WorldBoss"
        end
        -- 2. рейды (лимит на день)
        if remotes.raid and (counters.Raids or 0) < cfg.Farm.RaidLimit
            and (not cooldowns.Raids or now >= cooldowns.Raids) then
            return "Raids"
        end
        -- 3. бесконечный режим (дневная пачка исчерпана -> фолбэк)
        if remotes.infinite and cfg.Farm.InfiniteLoop
            and (counters.Infinite or 0) < cfg.Farm.FightsPerStage
            and (not cooldowns.Infinite or now >= cooldowns.Infinite) then
            return "Infinite"
        end
        -- 4. фолбэк: стадия
        if remotes.stage then
            return "Stage"
        end
        return nil
    end

    -- ================= ГЛАВНЫЙ ЦИКЛ ФАРМА =================

    -- Гейт отставания: альт не фармит, если обгоняет мейна/собратьев.
    local function levelGatesOpen()
        if not party then
            return true
        end
        if type(party.CheckMainLead) == "function" and not party.CheckMainLead() then
            return false
        end
        if type(party.CheckLevelEvenly) == "function" and not party.CheckLevelEvenly() then
            return false
        end
        return true
    end

    function Farm.Run()
        local cfg = shared.ConfigData
        if not cfg then
            return
        end
        logger.Info("Farm", "диспетчер старт | speed=" .. tostring(cfg.AntiDetect.BattleSpeed)
            .. " | боссы=" .. table.concat(cfg.Farm.BossPriority, " > ")
            .. " | рейд-лимит=" .. tostring(cfg.Farm.RaidLimit))

        -- пати живёт своей линией
        if party and type(party.Loop) == "function" then
            task.spawn(function()
                pcall(party.Loop)
            end)
        end
        -- слив лута живёт своей линией
        if trade and type(trade.Loop) == "function" then
            task.spawn(function()
                pcall(trade.Loop)
            end)
        end

        -- расписание рутин: не гонять их каждый проход диспетчера
        local nextEvolve = 0
        local nextCrests = 0
        local nextDaily = 0

        while not shared.State.Stopped do
            if paused() then
                shared.SetStatus("пауза")
                if anti then
                    anti.Wait(2)
                else
                    task.wait(2)
                end
            else
                local ok, activity = pcall(pickActivity)
                if ok and activity and not levelGatesOpen() then
                    -- альт обгоняет мейна/собратьев: ждём, не фарим
                    shared.SetStatus("ждём пати")
                    if anti then
                        anti.Wait(10)
                    else
                        task.wait(10)
                    end
                elseif ok and activity then
                    shared.SetStatus(activity)
                    local fn = Farm[activity]
                    if type(fn) == "function" then
                        pcall(fn)
                    end
                    pcall(Farm.CollectDrops)
                    local now = tick()
                    if evolve and now >= nextEvolve then
                        pcall(evolve.Run)
                        nextEvolve = now + (anti and anti.Rand(120, 240) or 180)
                    end
                    if crests and now >= nextCrests then
                        pcall(crests.Run)
                        nextCrests = now + (anti and anti.Rand(60, 120) or 90)
                    end
                    if daily and now >= nextDaily then
                        pcall(daily.Run)
                        nextDaily = now + (anti and anti.Rand(300, 600) or 450)
                    end
                else
                    shared.SetStatus("ожидание")
                    if anti then
                        anti.Wait(30)
                    else
                        task.wait(30)
                    end
                end
                -- смена дня: счётчики обнуляются
                pcall(function()
                    local now = os.date("%Y-%m-%d")
                    if shared.State.CurrentDay ~= now then
                        shared.State.CurrentDay = now
                        shared.State.DayCounters = {}
                        logger.Info("Farm", "новый день - счётчики обнулены")
                    end
                end)
            end
            if anti then
                anti.Wait(1)
            else
                task.wait(1)
            end
        end
        logger.Info("Farm", "диспетчер остановлен")
        logger.Flush()
    end

    return Farm
end

-- MODULE: Trade
-- Слив лута на приёмник через Exchange: контроль 25 уровня, верификация после сделки.

local G = (typeof(getgenv) == "function" and getgenv()) or _G
local APL = G.APL or {}
APL.Builders = APL.Builders or {}
APL.Modules = APL.Modules or {}
APL.State = APL.State or {}
APL.Util = APL.Util or {}
G.APL = APL

local Players = game:GetService("Players")

APL.Builders["Trade"] = function(shared)
    local Trade = {}
    local logger = nil
    local anti = nil
    local remotes = {}

    local function findRemote(patterns)
        return shared.Util.findRemote(patterns)
    end

    function Trade.Init()
        logger = shared.Logger
        anti = shared.Modules and shared.Modules.AntiDetect
        remotes = {
            send = findRemote({ "TradeSend", "SendTrade", "Exchange", "Trade" }),
            accept = findRemote({ "TradeAccept", "AcceptTrade", "Accept" }),
            inventory = findRemote({ "GetInventory", "Inventory", "RequestInventory" }),
        }
        if remotes.send then
            logger.Info("Trade", "remote найден: " .. remotes.send:GetFullName())
        else
            logger.Warn("Trade", "trade-remote не найден — слив отложен до патч-правки")
        end
    end

    -- Уровень игрока (для требования 25 уровня).
    local function getLevel(plr)
        local result = 1
        pcall(function()
            local ls = plr:FindFirstChild("leaderstats")
            if ls then
                local lv = ls:FindFirstChild("Level")
                    or ls:FindFirstChild(shared.ConfigData.Patch.LevelStatName)
                if lv and lv:IsA("IntValue") then
                    result = lv.Value
                    return
                end
            end
            local viaAttr = plr:GetAttribute("Level")
                or plr:GetAttribute(shared.ConfigData.Patch.LevelStatName)
            if type(viaAttr) == "number" then
                result = viaAttr
            end
        end)
        return result
    end
    Trade.GetLevel = getLevel

    -- Инвентарь: имена юнитов/предметов, доступных для отправки.
    function Trade.GetInventory()
        local items = {}
        pcall(function()
            local rs = game:GetService("ReplicatedStorage")
            local lp = Players.LocalPlayer
            local container = rs:FindFirstChild("PlayerData")
                or rs:FindFirstChild("Profiles")
                or rs:FindFirstChild("Units")
                or lp:FindFirstChild("Data")
                or lp:FindFirstChild("Inventory")
            if container then
                for _, inst in ipairs(container:GetDescendants()) do
                    if inst:IsA("Folder") or inst:IsA("ModuleScript") then
                        table.insert(items, inst.Name)
                    end
                end
            end
        end)
        return items
    end

    -- Верификация: предмет реально ушёл из инвентаря после сделки.
    local function verifyItemGone(itemName)
        local cfg = shared.ConfigData
        if not (cfg and cfg.Trade.VerifyAfterSend) then
            return true
        end
        for _ = 1, 5 do
            if anti then
                anti.Wait(2)
            else
                task.wait(2)
            end
            local found = false
            for _, name in ipairs(Trade.GetInventory()) do
                if name == itemName then
                    found = true
                    break
                end
            end
            if not found then
                return true
            end
        end
        return false
    end

    -- Отправка одного предмета с лимитом попыток.
    function Trade.SendItem(itemName, receiverName)
        if not remotes.send then
            return false
        end
        local retryLimit = shared.ConfigData.Trade.RetryLimit or 3
        for _ = 1, retryLimit do
            if shared.State.Stopped then
                return false
            end
            anti.Jitter()
            local ok = anti.SafeFire(remotes.send, itemName, receiverName)
            if ok and verifyItemGone(itemName) then
                logger.Info("Trade", "отправлено: " .. itemName .. " -> " .. receiverName)
                return true
            end
            if anti then
                anti.Wait(5)
            else
                task.wait(5)
            end
        end
        logger.Warn("Trade", "не ушло: " .. itemName .. " -> " .. receiverName)
        return false
    end

    -- Приёмник готов? В игре трейд открывается с 25 уровня.
    function Trade.CheckReceiverReady(receiverName)
        local cfg = shared.ConfigData
        local receiver = receiverName or cfg.Trade.ReceiverName
        local plr = Players:FindFirstChild(receiver)
        if not plr then
            return false, "приёмник не в сервере"
        end
        local level = getLevel(plr)
        if level < (cfg.Trade.ReceiverLevel or 25) then
            return false, "приёмник " .. tostring(level) .. " уровня (< " .. cfg.Trade.ReceiverLevel .. ")"
        end
        return true, "готов"
    end

    -- Слив излишков: всё сверх KeepBestUnits лучших юнитов уходит приёмнику.
    function Trade.Overflow()
        local cfg = shared.ConfigData
        if not (cfg and cfg.Trade.AutoSend) then
            return 0
        end
        local lp = Players.LocalPlayer
        if not lp then
            return 0
        end
        -- приёмник сам себе не сливает; главный принимает, если он приёмник
        if cfg.Account.Role == "Receiver" or lp.Name == cfg.Trade.ReceiverName then
            return 0
        end
        local ready, why = Trade.CheckReceiverReady(cfg.Trade.ReceiverName)
        if not ready then
            logger.Info("Trade", "слив отложен: " .. why)
            return 0
        end
        local inv = Trade.GetInventory()
        local keep = cfg.Trade.KeepBestUnits or 6
        if #inv <= keep then
            return 0
        end
        -- отправляем с конца списка: последние = худшие/дубликаты
        local sent = 0
        for i = #inv, keep + 1, -1 do
            if shared.State.Stopped or shared.Paused then
                break
            end
            if Trade.SendItem(inv[i], cfg.Trade.ReceiverName) then
                sent = sent + 1
                local ui = shared.Modules and shared.Modules.UI
                if ui then
                    ui.IncCounter("Sent")
                end
            end
        end
        if sent > 0 then
            logger.Info("Trade", "слито предметов: " .. sent)
        end
        return sent
    end

    -- Приёмник подтверждает входящие сделки, когда открыто окно обмена.
    function Trade.AcceptIncoming()
        local cfg = shared.ConfigData
        local lp = Players.LocalPlayer
        if not (cfg and lp) then
            return false
        end
        if cfg.Account.Role ~= "Receiver" and lp.Name ~= cfg.Trade.ReceiverName then
            return false
        end
        local windowOpen = false
        pcall(function()
            local pg = lp:FindFirstChild("PlayerGui")
            if pg then
                for _, gui in ipairs(pg:GetDescendants()) do
                    if gui:IsA("Frame") and gui.Visible
                        and (gui.Name:find("Trade", 1, true)
                            or gui.Name:find("Exchange", 1, true)) then
                        windowOpen = true
                        break
                    end
                end
            end
        end)
        if not windowOpen then
            return false
        end
        if not remotes.accept then
            logger.Warn("Trade", "окно обмена открыто, но accept-remote не найден")
            return false
        end
        anti.Jitter()
        local ok = anti.SafeFire(remotes.accept)
        if ok then
            logger.Info("Trade", "входящая сделка принята")
        end
        return ok
    end

    -- Цикл: приёмник подтверждает входящие каждые 10 с,
    -- остальные пробуют слив излишек раз в 5 минут.
    function Trade.Loop()
        while not (shared.State and shared.State.Stopped) do
            pcall(Trade.AcceptIncoming)
            pcall(Trade.Overflow)
            local isReceiver = shared.ConfigData
                and shared.ConfigData.Account.Role == "Receiver"
            local gap = isReceiver and 10 or 300
            if anti then
                anti.Wait(gap)
            else
                task.wait(gap)
            end
        end
    end

    return Trade
end

-- MODULE: Main
-- Точка входа: bootstrap, загрузка модулей, инициализация, надзиратель.
-- Запуск: выполнить только этот файл (остальные модули подгрузятся из APL/),
-- либо сначала выполнить каждый модуль отдельно, затем этот.

local G = (typeof(getgenv) == "function" and getgenv()) or _G

-- защита от повторного запуска; новый сервер = новый запуск
local jobId = tostring(game.JobId)
if G.APL_JOBID == jobId and G.APL then
    return
end
G.APL_JOBID = jobId

-- плановый телепорт (перезапуск через queue_on_teleport) - это не кик
local teleported = (G.APL_TELEPORTED == true)
G.APL_TELEPORTED = nil

local APL = {
    Builders = (G.APL and G.APL.Builders) or {},
    Modules = {},
    State = {},
    Util = (G.APL and G.APL.Util) or {},
}
G.APL = APL

local Players = game:GetService("Players")
local lp = Players.LocalPlayer or Players:GetPlayers()[1]

-- ================= UTIL (общие функции, доступны всем модулям) =================

function APL.Util.findRemote(patterns)
    -- поиск RemoteEvent/RemoteFunction в ReplicatedStorage по ключевым словам.
    -- Сначала точное совпадение имени (иначе "Story" ловит "Exchange/History",
    -- а "Quest" ловит "LiveRequest" из аналитики), потом поиск подстрокой.
    local rs = game:GetService("ReplicatedStorage")
    local function scan(exact)
        for _, pat in ipairs(patterns) do
            local ok, found = pcall(function()
                for _, inst in ipairs(rs:GetDescendants()) do
                    if (inst.ClassName == "RemoteEvent" or inst.ClassName == "RemoteFunction")
                        and ((exact and inst.Name == pat)
                            or (not exact and inst.Name:lower():find(pat:lower(), 1, true))) then
                        return inst
                    end
                end
                return nil
            end)
            if ok and found then
                return found
            end
        end
        return nil
    end
    return scan(true) or scan(false)
end

function APL.Util.deepCopy(t)
    if type(t) ~= "table" then
        return t
    end
    local out = {}
    for k, v in pairs(t) do
        out[k] = APL.Util.deepCopy(v)
    end
    return out
end

function APL.Util.deepMerge(base, override)
    for k, v in pairs(override) do
        if type(v) == "table" and type(base[k]) == "table" then
            APL.Util.deepMerge(base[k], v)
        else
            base[k] = v
        end
    end
    return base
end

function APL.Util.jsonEncode(t)
    local ok, s = pcall(function()
        return game:GetService("HttpService"):JSONEncode(t)
    end)
    return ok and s or "{}"
end

function APL.Util.jsonDecode(s)
    local ok, t = pcall(function()
        return game:GetService("HttpService"):JSONDecode(s)
    end)
    if ok and type(t) == "table" then
        return t
    end
    return nil
end

-- ================= СОСТОЯНИЕ (счётчики переживают рестарты) =================

local STATE_PATH = "APL/state/" .. lp.Name .. ".json"

pcall(function()
    if not isfolder("APL") then makefolder("APL") end
end)
pcall(function()
    if not isfolder("APL/state") then makefolder("APL/state") end
end)

function APL.SaveState()
    pcall(function()
        writefile(STATE_PATH, APL.Util.jsonEncode({
            Day = os.date("%Y-%m-%d"),
            JobId = tostring(game.JobId),
            LastBeat = (APL.State.Stopped and 0) or os.time(),
            DayCounters = APL.State.DayCounters or {},
        }))
    end)
end

pcall(function()
    if isfile and isfile(STATE_PATH) then
        local data = APL.Util.jsonDecode(readfile(STATE_PATH))
        if type(data) == "table" then
            APL.State.DayCounters = data.DayCounters or {}
            if data.Day ~= os.date("%Y-%m-%d") then
                APL.State.DayCounters = {} -- новый день: счётчики обнуляются
            end
            -- сердцебиение было минуту-две назад и не было чистой остановки
            if (data.LastBeat or 0) > 0 and os.time() - data.LastBeat < 150 then
                -- тот же сервер или свежий вход (не плановый телепорт) -> кик
                if data.JobId == jobId or not teleported then
                    APL.State.LastKick = data.LastBeat
                end
            end
        end
    end
end)

APL.State.DayCounters = APL.State.DayCounters or {}
APL.State.StartTick = tick()
APL.State.SuspiciousCount = 0
APL.Paused = false
APL.Status = "init"

function APL.SetStatus(text)
    APL.Status = tostring(text)
    local uiMod = APL.Modules and APL.Modules.UI
    if uiMod and type(uiMod.SetStatus) == "function" then
        pcall(uiMod.SetStatus, text)
    end
end

-- ================= ЗАГРУЗКА МОДУЛЕЙ =================

local ORDER = {
    "Logger", "Config", "AntiDetect", "UI", "Party",
    "Evolve", "Crests", "Daily", "Farm", "Trade",
}

local function loadFromDisk(name)
    if typeof(readfile) ~= "function" then
        return false
    end
    local path = "APL/" .. name .. ".lua"
    local ok, src = pcall(readfile, path)
    if not ok or type(src) ~= "string" then
        return false
    end
    local fn = loadstring(src, "@" .. path)
    if type(fn) ~= "function" then
        warn("[APL] синтаксическая ошибка в " .. path)
        return false
    end
    fn()
    return true
end

for _, name in ipairs(ORDER) do
    if type(APL.Builders[name]) ~= "function" then
        loadFromDisk(name)
    end
end

for _, name in ipairs(ORDER) do
    local builder = APL.Builders[name]
    if type(builder) == "function" then
        local ok, mod = pcall(builder, APL)
        if ok and type(mod) == "table" then
            APL.Modules[name] = mod
        else
            warn("[APL] модуль не собрался: " .. name)
        end
    else
        warn("[APL] модуль не найден: APL/" .. name .. ".lua")
    end
end

APL.Logger = APL.Modules.Logger
APL.ConfigModule = APL.Modules.Config
APL.Anti = APL.Modules.AntiDetect
APL.UI = APL.Modules.UI
APL.Party = APL.Modules.Party
APL.Evolve = APL.Modules.Evolve
APL.Crests = APL.Modules.Crests
APL.Daily = APL.Modules.Daily
APL.Farm = APL.Modules.Farm
APL.Trade = APL.Modules.Trade

if not APL.Logger or not APL.ConfigModule then
    warn("[APL] нет Logger/Config — стоп")
    return
end

APL.Logger.Init(lp.Name)
G.APL_BOOTED = true -- лоадер по этому флагу не делает рестарт-телепорт

if not APL.ConfigModule.Init(lp.Name) then
    APL.Logger.Error("Main", "конфиг не собрался — стоп")
    return
end
APL.ConfigData = APL.ConfigModule.Data
APL.Cfg = APL.ConfigData
APL.Logger.SetFileEnabled(APL.ConfigData.Safety.LogToFile)

if APL.Anti then
    APL.Anti.Init()
    -- недавний кик: пауза 30-120 с перед стартом фарма
    if APL.ConfigData.Safety.PauseOnKick and (APL.State.LastKick or 0) > 0 then
        local since = os.time() - APL.State.LastKick
        if since >= 0 and since < 900 then
            local lo = APL.ConfigData.Safety.PauseRange[1]
            local hi = APL.ConfigData.Safety.PauseRange[2]
            local pause = APL.Anti.Rng:NextNumber(lo, hi)
            APL.State.PauseUntil = tick() + pause
            APL.Logger.Info("Main", "после кика пауза " .. string.format("%.0f", pause) .. " с")
        end
    end
else
    warn("[APL] AntiDetect не собрался")
end

for _, name in ipairs({ "UI", "Party", "Evolve", "Crests", "Daily", "Trade", "Farm" }) do
    local mod = APL.Modules[name]
    if mod and type(mod.Init) == "function" then
        pcall(mod.Init)
    end
end

-- перезапуск после серверных телепортов (пати/трейд-серверы)
pcall(function()
    if APL.ConfigData.Executor.RequeueOnTeleport and typeof(queue_on_teleport) == "function" then
        queue_on_teleport('local g = (typeof(getgenv) == "function" and getgenv()) or _G; g.APL_TELEPORTED = true; loadstring(readfile("APL/Main.lua"))()')
    end
end)

APL.Logger.Info("Main", "старт: " .. APL.ConfigData.Account.ResolvedName
    .. " | роль=" .. APL.ConfigData.Account.Role
    .. " | приёмник=" .. APL.ConfigData.Trade.ReceiverName)

if APL.Farm and type(APL.Farm.Run) == "function" then
    task.spawn(APL.Farm.Run)
end

-- ================= НАДЗОРАТЕЛЬ: лимит времени, автосейв =================

local runtimeLimit = APL.ConfigData.Safety.MaxRuntimeHours * 3600

while true do
    if APL.Anti then
        APL.Anti.Wait(1)
    else
        task.wait(1)
    end
    if tick() - APL.State.StartTick > runtimeLimit then
        APL.State.Stopped = true
        APL.SetStatus("стоп: лимит времени")
        APL.Logger.Info("Main", "лимит " .. APL.ConfigData.Safety.MaxRuntimeHours
            .. " ч — фарм остановлен")
        APL.SaveState()
        APL.Logger.Flush()
        break
    end
    if tick() - (APL.State.LastSave or 0) > 60 then
        APL.State.LastSave = tick()
        APL.SaveState()
    end
end

