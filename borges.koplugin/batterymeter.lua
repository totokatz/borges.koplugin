-- Bateria por estado: que gasta el lector mientras se lee, con la luz, con el
-- Wi-Fi, al refrescar la tinta, al sincronizar y dormido.
--
-- La unidad es el TRAMO: un periodo contiguo en un mismo estado (leyendo,
-- despierto sin libro, dormido) con la misma luz y el mismo Wi-Fi. Cada tramo
-- guarda la bateria al empezar y al terminar (porcentaje y, si el kernel los
-- expone, carga en uAh y tension en mV), cuantas paginas, cuantos refrescos
-- con destello y sin destello, y cuanto tiempo estuvo sincronizando.
--
-- Por que tramos contiguos: con pasos de 1 % un tramo suelto mide mal, pero la
-- suma de las caidas de tramos contiguos es exactamente la caida total
-- (telescopica). Repartida por estado, el error de redondeo se compensa con
-- las horas. Si el kernel da la carga del contador de culombios (charge_now /
-- charge_counter), cada tramo trae su consumo exacto.
--
-- Costo: ningun temporizador. Se lee la bateria en los bordes del tramo
-- (abrir, cerrar, dormir, despertar, luz, Wi-Fi, enchufar), que ya son avisos
-- de KOReader. La corriente instantanea se lee a lo sumo una vez por
-- SAMPLE_EVERY_S, y solo cuando la persona pasa pagina (el procesador ya esta
-- despierto): nunca despierta al lector para medir. Contar refrescos es sumar
-- un entero dentro de la llamada que ya refresca.
--
-- Nunca sale texto del libro ni cual es el libro.
local BatteryMeter = {}
BatteryMeter.__index = BatteryMeter

BatteryMeter.SAMPLE_EVERY_S = 60
-- Agrupar los pasos seguidos del control de luz. En cambio, una conexión
-- de sincronización puede durar bastante menos de un minuto y cuenta entera.
BatteryMeter.MIN_SPLIT_S = 60
BatteryMeter.RECENT_LIMIT = 12
BatteryMeter.MAX_SEGMENTS = 200
BatteryMeter.SUMMARY_FILE = "borges_battery.lua"
-- Ventana del resumen local: pasadas estas horas, lo viejo pesa menos.
BatteryMeter.SUMMARY_READING_HOURS = 50
BatteryMeter.SUMMARY_SLEEP_HOURS = 200
BatteryMeter.MIN_READING_HOURS = 3
BatteryMeter.MIN_SLEEP_HOURS = 1

-- Lista blanca: lo unico que puede salir del lector en un tramo.
BatteryMeter.FIELDS = {
    "kind", "start_ms", "end_ms", "pct0", "pct1", "uah0", "uah1", "mv0", "mv1",
    "ma_avg", "ma_n", "wifi", "light", "pages", "full", "partial", "sync_ms", "syncs", "end_by",
}

local KINDS = { reading = true, idle = true, asleep = true }

-- Donde buscar la corriente, la tension y la carga. El primero que se lea
-- como numero gana. Los nombres son los de la ABI power_supply de Linux
-- (uA, uV, uAh); battery_current/battery_voltage son los del driver wario de
-- Kindle (mA, mV). La carpeta de la bateria sale tambien de la que usa
-- KOReader para el porcentaje (powerd.batt_capacity_file).
local CANDIDATE_DIRS = {
    "/sys/class/power_supply/bd71827_bat",
    "/sys/class/power_supply/battery",
    "/sys/class/power_supply/mc13892_bat",
    "/sys/devices/system/wario_battery/wario_battery0",
}
local CANDIDATE_FILES = {
    current = { "current_avg", "current_now", "battery_current" },
    voltage = { "voltage_now", "battery_voltage" },
    charge = { "charge_counter", "charge_now" },
}

local function try(fn)
    local ok, value = pcall(fn)
    if ok then return value end
    return nil
end

local function num(value)
    value = tonumber(value)
    if value == nil or value ~= value or value == math.huge or value == -math.huge then return nil end
    return value
end

local function round(value, step)
    if value == nil then return nil end
    step = step or 1
    return math.floor(value / step + 0.5) * step
end

local function dirname(path)
    if type(path) ~= "string" then return nil end
    return path:match("^(.*)/[^/]+$")
end

local function basename(path)
    if type(path) ~= "string" then return nil end
    return path:match("([^/]+/[^/]+)$") or path
end

function BatteryMeter.new(deps)
    local self = setmetatable({
        deps = deps or {}, seg = nil, done = {}, charging = nil, wifi = nil,
        sources = nil, last_sample_s = nil, summary = nil,
    }, BatteryMeter)
    return self
end

function BatteryMeter:_now()
    local clock = self.deps.os or os
    return clock.time()
end

function BatteryMeter:_readNumber(path)
    local io_lib = self.deps.io or io
    local fd = try(function() return io_lib.open(path, "r") end)
    if not fd then return nil end
    local value = try(function() return fd:read("*n") end)
    try(function() fd:close() end)
    return num(value)
end

--- Que expone este kernel. Se averigua UNA vez por proceso.
function BatteryMeter:probe()
    if self.sources then return self.sources end
    local dirs, seen = {}, {}
    local function add(dir)
        if dir and not seen[dir] then seen[dir] = true; table.insert(dirs, dir) end
    end
    local powerd = self.deps.powerd
    add(dirname(powerd and powerd.batt_capacity_file))
    for _, dir in ipairs(CANDIDATE_DIRS) do add(dir) end
    local sources = {}
    for kind, names in pairs(CANDIDATE_FILES) do
        for _, dir in ipairs(dirs) do
            for _, name in ipairs(names) do
                local path = dir .. "/" .. name
                if not sources[kind] and self:_readNumber(path) ~= nil then sources[kind] = path end
            end
            if sources[kind] then break end
        end
    end
    self.sources = sources
    return sources
end

--- Los nombres de lo que se encontro (carpeta/archivo), para saber en el
-- servidor con que se midio cada lector. Sin rutas completas.
function BatteryMeter:sourceNames()
    local s = self:probe()
    return { current = basename(s.current), voltage = basename(s.voltage), charge = basename(s.charge) }
end

-- Unidades: la ABI dice uA/uV/uAh, pero hay drivers que dan mA/mV/mAh. Un
-- lector despierto consume mas de 3 mA, asi que un valor chico ya viene en mA.
function BatteryMeter.toMilliAmps(raw)
    raw = num(raw)
    if raw == nil then return nil end
    raw = math.abs(raw)
    if raw >= 3000 then raw = raw / 1000 end
    return round(raw, 0.1)
end

function BatteryMeter.toMilliVolts(raw)
    raw = num(raw)
    if raw == nil or raw <= 0 then return nil end
    if raw > 100000 then raw = raw / 1000 elseif raw < 10 then raw = raw * 1000 end
    return round(raw)
end

function BatteryMeter.toMicroAmpHours(raw)
    raw = num(raw)
    if raw == nil or raw < 0 then return nil end
    if raw < 20000 then raw = raw * 1000 end
    return round(raw)
end

function BatteryMeter:_capacity()
    local powerd = self.deps.powerd
    if not powerd then return nil end
    -- getCapacity guarda el valor un minuto: en el borde de un tramo hace
    -- falta el de AHORA.
    local value = powerd.getCapacityHW and try(function() return powerd:getCapacityHW() end)
    if value == nil then value = try(function() return powerd:getCapacity() end) end
    value = num(value)
    if value == nil or value < 0 or value > 100 then return nil end
    return round(value)
end

-- Sólo en los bordes que ya miden la batería. En monza KOReader incluye
-- el costo de preparar incluso un intento fallido en total_standby_time.
-- BOOTTIME avanza durante el sueño del kernel y MONOTONIC se detiene.
-- Comparar la diferencia en dos bordes también cubre la suspensión completa.
function BatteryMeter:_sleepCounters()
    local device, time = self.deps.Device, self.deps.time
    if not device or device.model ~= "Kobo_monza" then return end
    local counters = {}
    if time and time.boottime and time.boottime_or_monotonic == time.boottime then
        counters.sleep = num(try(function()
            return time.to_ms(time.boottime() - time.monotonic()) / 1000
        end))
    end
    local io_lib = self.deps.io or io
    local fd = try(function() return io_lib.open("/sys/kernel/debug/suspend_stats", "r") end)
    if fd then
        try(function()
            counters.ok = num((fd:read("*l") or ""):match("^success:%s*(%d+)"))
            counters.fail = num((fd:read("*l") or ""):match("^fail:%s*(%d+)"))
        end)
        try(function() fd:close() end)
    end
    return counters
end

function BatteryMeter:_snapshot()
    local s = self:probe()
    return {
        at_s = self:_now(),
        pct = self:_capacity(),
        uah = s.charge and BatteryMeter.toMicroAmpHours(self:_readNumber(s.charge)) or nil,
        mv = s.voltage and BatteryMeter.toMilliVolts(self:_readNumber(s.voltage)) or nil,
        pm = self:_sleepCounters(),
    }
end

function BatteryMeter:_isCharging()
    local powerd = self.deps.powerd
    if not powerd then return false end
    return try(function() return powerd:isCharging() end) == true
end

function BatteryMeter:_light()
    local powerd = self.deps.powerd
    if not powerd then return nil end
    local on = try(function() return powerd:isFrontlightOn() end)
    if on == false then return 0 end
    if on ~= true then return nil end
    local level = num(try(function() return powerd:frontlightIntensity() end))
    local max = num(powerd.fl_max)
    if level == nil or max == nil or max <= 0 then return nil end
    local pct = round(level / max * 100)
    if pct < 1 then pct = 1 end
    if pct > 100 then pct = 100 end
    return pct
end

function BatteryMeter:_readWifi()
    local NetworkMgr = self.deps.NetworkMgr
    if not NetworkMgr then return nil end
    local value = try(function() return NetworkMgr:isConnected() end)
    if value == nil then return nil end
    return value == true
end

function BatteryMeter:_open(kind, snap)
    snap = snap or self:_snapshot()
    self.seg = {
        kind = kind, start_s = snap.at_s, pct0 = snap.pct, uah0 = snap.uah, mv0 = snap.mv,
        standby0 = self.deps.Device and self.deps.Device.total_standby_time,
        pm0 = snap.pm,
        pages = 0, full = 0, partial = 0, sync_ms = 0, syncs = 0, ma_sum = 0, ma_n = 0,
    }
    -- Dormido no hay luz ni red que atribuir (y `x and false or nil` da nil).
    if kind ~= "asleep" then
        self.seg.wifi = self.wifi
        self.seg.light = self:_light()
    end
    return self.seg
end

function BatteryMeter:_close(end_by, snap)
    local seg = self.seg
    if not seg then return nil end
    self.seg = nil
    snap = snap or self:_snapshot()
    if snap.at_s <= seg.start_s then return nil end
    local out = {
        kind = seg.kind,
        start_ms = seg.start_s * 1000,
        end_ms = snap.at_s * 1000,
        pct0 = seg.pct0, pct1 = snap.pct,
        uah0 = seg.uah0, uah1 = snap.uah,
        mv0 = seg.mv0, mv1 = snap.mv,
        ma_avg = seg.ma_n > 0 and round(seg.ma_sum / seg.ma_n, 0.1) or nil,
        ma_n = seg.ma_n > 0 and seg.ma_n or nil,
        wifi = seg.wifi, light = seg.light,
        pages = seg.pages, full = seg.full, partial = seg.partial,
        sync_ms = round(seg.sync_ms), syncs = seg.syncs,
        end_by = end_by,
    }
    table.insert(self.done, out)
    while #self.done > BatteryMeter.MAX_SEGMENTS do table.remove(self.done, 1) end
    self:_summarize(out, seg.standby0, seg.pm0, snap.pm)
    return out
end

--- Cierra el tramo abierto y abre otro con UNA sola lectura de la bateria.
function BatteryMeter:_switch(end_by, kind)
    local snap = self:_snapshot()
    self:_close(end_by, snap)
    return self:_open(kind, snap)
end

local BOUNDARY = { open = true, close = true, sleep = true, wake = true }

--- Un aviso. `ctx.reading`: hay un libro abierto. `ctx.wifi`: el estado nuevo
-- de la red (solo en el aviso "wifi"). Nunca lanza: lo llama un pcall.
function BatteryMeter:note(trigger, ctx)
    ctx = ctx or {}
    local awake_kind = ctx.reading and "reading" or "idle"
    if trigger == "charging" then
        self.charging = true
        self:_close("charging")
        return
    end
    if trigger == "not_charging" then
        self.charging = false
        self:_switch("not_charging", awake_kind)
        return
    end
    if trigger == "wifi" then
        if ctx.wifi ~= nil then self.wifi = ctx.wifi == true end
    elseif BOUNDARY[trigger] and trigger ~= "sleep" then
        -- Al dormir la red puede estar cortandose: vale lo ultimo sabido.
        local wifi = self:_readWifi()
        if wifi ~= nil then self.wifi = wifi end
    end
    if BOUNDARY[trigger] then self.charging = self:_isCharging() end
    if self.charging then
        self:_close("charging")
        return
    end
    local seg = self.seg
    if trigger == "sleep" then
        if seg and seg.kind == "asleep" then return end
        self:_switch("sleep", "asleep")
        self:flushSummary()
        return
    end
    if trigger == "wake" then
        if seg and seg.kind ~= "asleep" then
            -- Todas las instancias del plugin avisan: la que tiene libro manda.
            if awake_kind == "reading" and seg.kind == "idle"
                and self:_now() - seg.start_s < 5 then seg.kind = "reading" end
            return
        end
        self:_switch("wake", awake_kind)
        return
    end
    if trigger == "open" or trigger == "close" then
        local kind = trigger == "open" and "reading" or "idle"
        if seg and seg.kind == kind then return end
        self:_switch(trigger, kind)
        if trigger == "close" then self:flushSummary() end
        return
    end
    if trigger == "frontlight" or trigger == "wifi" then
        if not seg then
            self:_open(awake_kind)
            return
        end
        if seg.kind == "asleep" then return end
        local light = trigger == "frontlight" and self:_light() or seg.light
        local wifi = self.wifi
        if light == seg.light and wifi == seg.wifi then return end
        local age = self:_now() - seg.start_s
        if age <= 0 or (trigger == "frontlight" and age < BatteryMeter.MIN_SPLIT_S) then
            seg.light, seg.wifi = light, wifi
            return
        end
        self:_switch(trigger, seg.kind)
        return
    end
    -- Cualquier otro aviso (guardar, re-render...) solo abre un tramo si no hay.
    if not seg then self:_open(awake_kind) end
end

--- CAMINO CALIENTE (pasar pagina): un entero y, a lo sumo una vez por minuto,
-- una lectura de sysfs. Sin disco, sin red, sin temporizadores.
function BatteryMeter:page()
    local seg = self.seg
    if not seg or seg.kind == "asleep" then return end
    seg.pages = seg.pages + 1
    local path = self.sources and self.sources.current
    if not path then return end
    local now = self:_now()
    if self.last_sample_s and now - self.last_sample_s < BatteryMeter.SAMPLE_EVERY_S then return end
    self.last_sample_s = now
    local ma = BatteryMeter.toMilliAmps(self:_readNumber(path))
    if ma and ma > 0 then
        seg.ma_sum = seg.ma_sum + ma
        seg.ma_n = seg.ma_n + 1
    end
end

function BatteryMeter:refreshed(flashing)
    local seg = self.seg
    if not seg or seg.kind == "asleep" then return end
    if flashing then seg.full = seg.full + 1 else seg.partial = seg.partial + 1 end
end

function BatteryMeter:busy(ms)
    local seg = self.seg
    if not seg or seg.kind == "asleep" then return end
    ms = num(ms)
    if not ms or ms < 0 then return end
    seg.sync_ms = seg.sync_ms + ms
    seg.syncs = seg.syncs + 1
end

function BatteryMeter:count()
    return #self.done
end

--- El tramo como viaja: solo la lista blanca.
function BatteryMeter.wire(segment)
    local out = {}
    for _, key in ipairs(BatteryMeter.FIELDS) do
        if segment[key] ~= nil then out[key] = segment[key] end
    end
    return out
end

function BatteryMeter:drain()
    local out = self.done
    self.done = {}
    return out
end

-- ---- Refrescos y sincronizacion: ganchos de proceso --------------------------

local unpack_ = table.unpack or unpack
local function packed(ok, ...) return ok, select("#", ...), { ... } end

local FLASHING = { refreshFullImp = true, refreshFlashPartialImp = true, refreshFlashUIImp = true }
local REFRESH_IMPS = {
    "refreshFullImp", "refreshFlashPartialImp", "refreshFlashUIImp", "refreshPartialImp",
    "refreshNoMergePartialImp", "refreshUIImp", "refreshNoMergeUIImp", "refreshFastImp", "refreshA2Imp",
}

--- Cuenta los refrescos de la pantalla. UIManager guarda los metodos publicos
-- al cargar (uimanager.lua refresh_methods), pero esos llaman a los *Imp por
-- `self:`, asi que se envuelven los *Imp de la instancia. La base encadena unos
-- en otros (UI -> Partial -> Full): solo cuenta la llamada de afuera.
function BatteryMeter.installRefreshCounter(screen, meter)
    if type(screen) ~= "table" then return false end
    screen._borges_battery_sink = meter
    if screen._borges_battery_refresh then return true end
    screen._borges_battery_refresh = true
    local depth = 0
    for _, name in ipairs(REFRESH_IMPS) do
        local original = screen[name]
        if type(original) == "function" then
            local flashing = FLASHING[name] == true
            screen[name] = function(...)
                depth = depth + 1
                if depth == 1 then
                    local sink = screen._borges_battery_sink
                    if sink then pcall(sink.refreshed, sink, flashing) end
                end
                local ok, n, results = packed(pcall(original, ...))
                depth = depth - 1
                if not ok then error(results[1], 0) end
                return unpack_(results, 1, n)
            end
        end
    end
    return true
end

--- El tiempo de cada sincronizacion (la de afuera: syncAll llama a sync).
function BatteryMeter.installSyncTimer(SyncClass, meter, now_ms)
    if type(SyncClass) ~= "table" or type(now_ms) ~= "function" then return false end
    SyncClass._borges_battery_sink = meter
    if SyncClass._borges_battery_timer then return true end
    SyncClass._borges_battery_timer = true
    local depth = 0
    for _, name in ipairs({ "sync", "syncAll" }) do
        local original = SyncClass[name]
        if type(original) == "function" then
            SyncClass[name] = function(...)
                depth = depth + 1
                local started = depth == 1 and try(now_ms) or nil
                local ok, n, results = packed(pcall(original, ...))
                depth = depth - 1
                if started then
                    local sink = SyncClass._borges_battery_sink
                    local ended = try(now_ms)
                    if sink and ended then pcall(sink.busy, sink, ended - started) end
                end
                if not ok then error(results[1], 0) end
                return unpack_(results, 1, n)
            end
        end
    end
    return true
end

-- ---- Resumen local (lo lee la pantalla de inicio, sin red) -------------------

local function emptyAcc()
    return {
        read = { d = 0, h = 0 }, wifi_on = { d = 0, h = 0 }, wifi_off = { d = 0, h = 0 },
        light_on = { d = 0, h = 0 }, light_off = { d = 0, h = 0 }, sleep = { d = 0, h = 0 },
        read_ma = { mah = 0, h = 0 },
    }
end

function BatteryMeter:_summaryPath()
    local dir = self.deps.settings_dir
    if type(dir) ~= "string" then return nil end
    return dir .. "/" .. BatteryMeter.SUMMARY_FILE
end

function BatteryMeter:_loadSummary()
    if self.summary then return self.summary end
    local summary = { acc = emptyAcc(), recent = {} }
    local path, LuaSettings = self:_summaryPath(), self.deps.LuaSettings
    if path and LuaSettings then
        local store = try(function() return LuaSettings:open(path) end)
        local stored = try(function() return store:readSetting("acc") end)
        local recent = try(function() return store:readSetting("recent") end)
        if type(recent) == "table" then
            for i = math.max(1, #recent - BatteryMeter.RECENT_LIMIT + 1), #recent do
                if type(recent[i]) == "table" then table.insert(summary.recent, recent[i]) end
            end
        end
        if type(stored) == "table" then
            for key, bucket in pairs(summary.acc) do
                if type(stored[key]) == "table" then
                    for field in pairs(bucket) do bucket[field] = num(stored[key][field]) or 0 end
                end
            end
        end
    end
    self.summary = summary
    return summary
end

local function scale(bucket, cap)
    if bucket.h > cap then
        local f = cap / bucket.h
        for key, value in pairs(bucket) do bucket[key] = value * f end
    end
end

local function delta(start, finish, field)
    local a, b = start and start[field], finish and finish[field]
    if a and b and b >= a then return b - a end
end

function BatteryMeter:_summarize(seg, standby0, pm0, pm1)
    if seg.pct0 == nil or seg.pct1 == nil then return end
    local d = seg.pct0 - seg.pct1
    if d < 0 then return end
    local h = (seg.end_ms - seg.start_ms) / 3600000
    if h <= 0 then return end
    -- Últimos tramos para diagnosticar cortes y luces encendidas aunque la
    -- cola ya se haya enviado. Sólo local, sin títulos, sin sondeos ni otro
    -- archivo. KOReader ya lleva el tiempo de reposo entre páginas en memoria.
    local summary = self:_loadSummary()
    local acc = summary.acc
    local standby1 = self.deps.Device and self.deps.Device.total_standby_time
    local time = self.deps.time
    local standby_s
    if time and time.to_ms and num(standby0) and num(standby1) and standby1 >= standby0 then
        standby_s = round(time.to_ms(standby1 - standby0) / 1000)
    end
    local seconds = round(h * 3600)
    local suspended_s
    if pm0 and pm1 and pm0.sleep and pm1.sleep then
        local elapsed = round(pm1.sleep - pm0.sleep)
        -- El reloj de pared se lee con resolución de un segundo y puede
        -- cambiar al sincronizar la hora. No atribuir intervalos imposibles.
        if elapsed >= 0 and elapsed <= seconds + 1 then suspended_s = math.min(elapsed, seconds) end
    end
    table.insert(summary.recent, {
        kind = seg.kind, ended_at = seg.end_ms / 1000, seconds = seconds,
        pct0 = seg.pct0, pct1 = seg.pct1, uah0 = seg.uah0, uah1 = seg.uah1,
        wifi = seg.wifi, light = seg.light, pages = seg.pages, standby_s = standby_s,
        suspended_s = suspended_s, pm_ok = delta(pm0, pm1, "ok"), pm_fail = delta(pm0, pm1, "fail"),
        refreshes = seg.full + seg.partial, sync_ms = seg.sync_ms,
    })
    if #summary.recent > BatteryMeter.RECENT_LIMIT then table.remove(summary.recent, 1) end
    local function add(bucket, cap) bucket.d = bucket.d + d; bucket.h = bucket.h + h; scale(bucket, cap) end
    if seg.kind == "asleep" then
        add(acc.sleep, BatteryMeter.SUMMARY_SLEEP_HOURS)
        return
    end
    if seg.kind ~= "reading" then return end
    local cap = BatteryMeter.SUMMARY_READING_HOURS
    add(acc.read, cap)
    if seg.wifi == true then add(acc.wifi_on, cap) elseif seg.wifi == false then add(acc.wifi_off, cap) end
    if seg.light == 0 then add(acc.light_off, cap) elseif seg.light then add(acc.light_on, cap) end
    local mah
    if seg.uah0 and seg.uah1 and seg.uah0 >= seg.uah1 then
        mah = (seg.uah0 - seg.uah1) / 1000
    elseif seg.ma_avg then
        mah = seg.ma_avg * h
    end
    if mah then
        acc.read_ma.mah = acc.read_ma.mah + mah
        acc.read_ma.h = acc.read_ma.h + h
        scale(acc.read_ma, cap)
    end
end

local function rate(bucket, min_hours)
    if not bucket or bucket.h < min_hours then return nil end
    return round(bucket.d / bucket.h, 0.1)
end

--- Lo que la pantalla de inicio lee de borges_battery.lua (nil = sin medir).
function BatteryMeter:localSummary()
    local acc = self:_loadSummary().acc
    local R, S = BatteryMeter.MIN_READING_HOURS, BatteryMeter.MIN_SLEEP_HOURS
    local reading = rate(acc.read, R)
    local on, off = rate(acc.wifi_on, R), rate(acc.wifi_off, R)
    local lit, dark = rate(acc.light_on, R), rate(acc.light_off, R)
    local sleep = rate(acc.sleep, S)
    local pct = self:_capacity()
    return {
        v = 1,
        updated_at = self:_now(),
        reading_pct_per_h = reading,
        reading_wifi_off_pct_per_h = off,
        reading_wifi_on_pct_per_h = on,
        measured_reading_hours = round(acc.read.h, 0.1),
        reading_ma = acc.read_ma.h >= 0.25 and round(acc.read_ma.mah / acc.read_ma.h, 0.1) or nil,
        hours_left = (reading and reading > 0 and pct) and round(pct / reading, 0.1) or nil,
        states = {
            sleep = sleep,
            sleep_per_night = sleep and round(sleep * 8, 0.1) or nil,
            frontlight = (lit and dark) and round(lit - dark, 0.1) or nil,
            wifi = (on and off) and round(on - off, 0.1) or nil,
            refresh = nil,
            background = nil,
        },
    }
end

--- Escribe el resumen. Solo al dormir y al cerrar el libro (ya son momentos
-- en que el plugin escribe): nunca al pasar pagina.
function BatteryMeter:flushSummary()
    local path, LuaSettings = self:_summaryPath(), self.deps.LuaSettings
    if not path or not LuaSettings or not self.summary then return false end
    local out = self:localSummary()
    return try(function()
        local store = LuaSettings:open(path)
        for key, value in pairs(out) do store:saveSetting(key, value) end
        if out.reading_ma == nil then store:delSetting("reading_ma") end
        if out.hours_left == nil then store:delSetting("hours_left") end
        for _, key in ipairs({ "reading_pct_per_h", "reading_wifi_off_pct_per_h", "reading_wifi_on_pct_per_h" }) do
            if out[key] == nil then store:delSetting(key) end
        end
        store:saveSetting("acc", self.summary.acc)
        store:saveSetting("recent", self.summary.recent)
        store:flush()
        return true
    end) == true
end

BatteryMeter.KINDS = KINDS

return BatteryMeter
