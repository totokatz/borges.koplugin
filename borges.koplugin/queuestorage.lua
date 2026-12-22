-- Data-only persistence boundary for LuaSettings (Lua 5.1 / LuaJIT).
-- Never give dump a rapidjson userdata, and never execute a settings file.
local json = require("rapidjson")
local Storage = {}
local FORMAT = "borges-queue-null-paths-1"
local MAX_FILE_BYTES = 32 * 1024 * 1024
local nullable = { documentId = true, document_id = true, ["local"] = true,
    revision = true, monotonic_ms = true, total_pages = true }

-- El texto que queda en el disco: el sobre { containers, data, format, nulls },
-- escrito como lo escribe el `dump` ordenado de KOReader, byte por byte pero sin
-- sangria (scripts/test-queue-persistence.py lo compara con el `dump` de verdad).
-- Un null viaja como `false` mas su ruta en `nulls`; un contenedor con tipo JSON
-- explicito, como tabla mas su ruta en `containers`. Esas dos listas salen en el
-- orden de los datos (antes, en el que tocara en la tabla: al leer da lo mismo).
-- Una sola pasada: con `dump` habia que copiar antes todo el estado, y su
-- `orderedPairs` busca cada clave recorriendo el indice entero, asi que una
-- lista de N eventos costaba N^2. Era casi todo lo que calculaba un guardado.
--
-- Lo que no se escribe porque no dice nada, y era dos tercios de un inbox real de
-- 4,3 MB: la sangria, y el tipo de un contenedor cuando se deduce de lo que
-- tiene adentro. Las versiones anteriores del plugin leen igual este archivo.
local format, sort, concat, huge = string.format, table.sort, table.concat, math.huge

-- El mismo orden de `orderedPairs` de KOReader. Con claves de un solo tipo es
-- el `<` de siempre, que `sort` ya resuelve sin llamar a Lua.
local function mixedOrder(a, b)
    if type(a) == type(b) then return a < b end
    return tostring(a) < tostring(b)
end

function Storage.encode(value)
    local null = json.null
    local head, path, active = {}, {}, {}
    local nulls, containers = {}, {}
    local track = true

    local function snapshot(depth)
        local saved = {}
        for i = 1, depth do saved[i] = path[i] end
        return saved
    end

    -- `depth`: la profundidad de la tabla dentro del valor original, que es lo que
    -- limitan y describen las rutas. `size`: cuantos pedazos hay ya en `out`;
    -- devuelve cuantos quedan.
    local function writeTable(out, size, item, depth)
        assert(not active[item], "Cyclic queue state")
        active[item] = true
        local length = #item
        local keys, count, positions, strings, numbers = {}, 0, 0, true, true
        for key in pairs(item) do
            if type(key) == "string" then
                numbers = false
            else
                assert(type(key) == "number" and key == key and key < huge and key > -huge, "Unsupported queue key")
                strings = false
                if key >= 1 and key <= length and key % 1 == 0 then positions = positions + 1 end
            end
            count = count + 1
            keys[count] = key
        end
        -- Una lista 1..N ya esta en orden: no hace falta ordenarla.
        local list = positions == count and count == length
        if track then
            local mt = getmetatable(item)
            local kind = mt and mt.__jsontype
            if kind then
                assert(kind == "array" or kind == "object", "Invalid JSON container")
                -- rapidjson toma por lista a una tabla 1..N y por objeto a una
                -- con claves de texto: el tipo se anota si no es ese caso.
                if count == 0 or not (kind == "array" and list or kind == "object" and strings) then
                    containers[#containers + 1] = { path = snapshot(depth), kind = kind }
                end
            end
        end
        if count == 0 then
            active[item] = nil
            out[size + 1] = "{},"
            return size + 1
        end
        assert(depth + 1 < 127, "Queue state nesting limit exceeded")
        if not list and count > 1 then
            if strings or numbers then sort(keys) else sort(keys, mixedOrder) end
        end
        size = size + 1
        out[size] = "{"
        for i = 1, count do
            local key = list and i or keys[i]
            local child = item[key]
            local label = head[key]
            if not label then
                label = "\n[" .. (type(key) == "string" and format("%q", key) or tostring(key)) .. "] = "
                head[key] = label
            end
            size = size + 2
            out[size - 1] = label
            local kind = type(child)
            if kind == "string" then
                out[size] = format("%q,", child)
            elseif kind == "number" then
                if child ~= child or child == huge or child == -huge then
                    error("Unsupported queue value: number", 0)
                end
                out[size] = child .. ","
            elseif track and null ~= nil and child == null then
                path[depth + 1] = key
                nulls[#nulls + 1] = snapshot(depth + 1)
                out[size] = "false,"
            elseif kind == "table" then
                path[depth + 1] = key
                size = writeTable(out, size - 1, child, depth + 1)
            elseif kind == "boolean" then
                out[size] = child and "true," or "false,"
            else
                error("Unsupported queue value: " .. kind, 0)
            end
        end
        active[item] = nil
        out[size + 1] = "\n},"
        return size + 1
    end

    -- Las rutas de los null y de los contenedores recien se conocen despues de
    -- escribir los datos.
    local function write(item)
        local out = {}
        writeTable(out, 0, item, 0)
        return concat(out)
    end
    assert(type(value) == "table", "Queue state must be a table")
    local data = write(value)
    track = false
    return 'return {\n["containers"] = ' .. write(containers) .. '\n["data"] = ' .. data
        .. '\n["format"] = ' .. format("%q", FORMAT) .. ',\n["nulls"] = ' .. write(nulls) .. "\n}\n"
end

function Storage.unpack(stored)
    if stored.format ~= FORMAT then
        assert(stored.format == nil, "Unknown queue storage format")
        return stored
    end
    assert(type(stored.data) == "table" and type(stored.nulls) == "table"
        and type(stored.containers) == "table", "Invalid queue storage envelope")
    local function locate(path)
        assert(type(path) == "table", "Invalid queue path")
        local parent = stored.data
        for i = 1, #path - 1 do
            parent = parent[path[i]]
            assert(type(parent) == "table", "Invalid queue path")
        end
        return parent, path[#path]
    end
    for _, path in ipairs(stored.nulls) do
        local parent, key = locate(path)
        assert(key ~= nil and parent[key] == false and json.null ~= nil, "Invalid null path")
        parent[key] = json.null
    end
    for _, container in ipairs(stored.containers) do
        local parent, key = locate(container.path)
        local value = key ~= nil and parent[key] or parent
        assert(type(value) == "table" and (container.kind == "array" or container.kind == "object"),
            "Invalid container path")
        setmetatable(value, { __jsontype = container.kind })
    end
    return stored.data
end

-- Only the literal grammar emitted by KOReader dump. No load/loadstring/dofile,
-- expressions, calls, identifiers, bytecode or global environment are accepted.
local escapes = { a = "\a", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t",
    v = "\v", ["\\"] = "\\", ['"'] = '"', ["'"] = "'", ["\n"] = "\n" }
local special = { ['"'] = '["\\\r\n]', ["'"] = "['\\\r\n]" }
local literals = { [("t"):byte()] = "true", [("f"):byte()] = "false", [("n"):byte()] = "nil" }
local QUOTE, OPEN, CLOSE, COMMA, DASH = ('"{},-'):byte(1, -1)

function Storage.parse(source)
    assert(type(source) == "string" and #source <= MAX_FILE_BYTES, "Queue file too large")
    local find, sub, byte = string.find, string.sub, string.byte
    local pos, repairs = 1, 0
    local function skip()
        local char = byte(source, pos)
        if char and char > 32 and char ~= DASH then return end
        while true do
            local _, last = source:find("^%s+", pos)
            if last then pos = last + 1 end
            if source:sub(pos, pos + 1) ~= "--" then return end
            assert(source:sub(pos + 2, pos + 2) ~= "[", "Block comments are not queue data")
            pos = (source:find("\n", pos, true) or #source) + 1
        end
    end
    local function take(token)
        skip()
        if source:sub(pos, pos + #token - 1) ~= token then
            error("Invalid queue literal at byte " .. pos)
        end
        pos = pos + #token
    end
    local function quoted()
        local quote, parts = source:sub(pos, pos)
        pos = pos + 1
        while pos <= #source do
            -- El caso común (sin escapes) sólo necesita un corte de la cadena.
            local stop = source:find(special[quote], pos)
            assert(stop, "Unterminated queue string")
            local run = source:sub(pos, stop - 1)
            local char = source:sub(stop, stop)
            pos = stop + 1
            if char == quote then
                if not parts then return run end
                parts[#parts + 1] = run
                return table.concat(parts)
            end
            assert(char == "\\", "Unescaped newline")
            parts = parts or {}
            parts[#parts + 1] = run
            char = source:sub(pos, pos)
            pos = pos + 1
            if char:match("%d") then
                local digits = char .. (source:match("^%d?%d?", pos) or "")
                pos = pos + #digits - 1
                assert(tonumber(digits) <= 255, "Invalid byte escape")
                char = string.char(tonumber(digits))
            elseif char == "\r" then
                if source:sub(pos, pos) == "\n" then pos = pos + 1 end
                char = "\n"
            else
                assert(escapes[char], "Invalid string escape")
                char = escapes[char]
            end
            parts[#parts + 1] = char
        end
        error("Unterminated queue string")
    end
    local value
    -- Los elementos de una tabla. Lo que escribe `dump` (`["clave"] = "texto",`)
    -- se reconoce de una vez; cualquier otra forma valida (comentarios, escapes,
    -- comillas simples, claves con signo) sigue por el camino general, que es el
    -- que decide que se acepta. Un inbox real pesa mas de 1 MB.
    local function elements(depth)
        local result, nils = {}, nil
        skip()
        while byte(source, pos) ~= CLOSE do
            assert(depth < 127, "Queue nesting limit exceeded")
            local _, last, key, item = find(source, '^%["([^"\\\r\n]*)"%] = "([^"\\\r\n]*)",%s*', pos)
            if last then
                assert(result[key] == nil and not (nils and nils[key]), "Duplicate queue key")
                result[key] = item
                pos = last + 1
            else
                _, last, key = find(source, '^%["([^"\\\r\n]*)"%] = ', pos)
                if not last then
                    _, last, key = find(source, "^%[(%d+)%] = ", pos)
                    key = last and tonumber(key)
                end
                if last then
                    pos = last + 1
                else
                    take("[")
                    key = value(depth + 1)
                    assert(type(key) == "string" or type(key) == "number", "Invalid queue key")
                    take("]")
                    take("=")
                end
                assert(result[key] == nil and not (nils and nils[key]), "Duplicate queue key")
                skip()
                if byte(source, pos) == COMMA then
                    assert(nullable[key] and json.null ~= nil, "Unknown empty queue assignment")
                    item = json.null
                    repairs = repairs + 1
                else
                    item = value(depth + 1)
                end
                if item == nil then
                    nils = nils or {}
                    nils[key] = true
                else
                    result[key] = item
                end
                if byte(source, pos) == COMMA then pos = pos + 1 else take(",") end
                _, last = find(source, "^%s+", pos)
                if last then pos = last + 1 end
            end
            if byte(source, pos) == DASH then skip() end
        end
        pos = pos + 1
        return result
    end
    value = function(depth)
        assert(depth < 128, "Queue nesting limit exceeded")
        skip()
        local char = byte(source, pos)
        if char == OPEN then
            pos = pos + 1
            return elements(depth)
        end
        if char == QUOTE or char == 39 then return quoted() end
        local word = literals[char]
        if word and sub(source, pos, pos + #word - 1) == word then
            pos = pos + #word
            if word == "true" then return true end
            if word == "false" then return false end
            return nil
        end
        local number = source:match("^[+-]?%d+%.?%d*[eE][+-]?%d+", pos)
            or source:match("^[+-]?%d+%.?%d*", pos)
        if not number then error("Unsupported queue literal at byte " .. pos) end
        pos = pos + #number
        local parsed = tonumber(number)
        assert(parsed and math.abs(parsed) < math.huge, "Invalid queue number")
        return parsed
    end
    take("return")
    local result = value(0)
    skip()
    assert(pos > #source and type(result) == "table", "Trailing or invalid queue data")
    return result, repairs
end

local function read(path)
    local lfs = require("libs/libkoreader-lfs")
    local mode = lfs.attributes(path, "mode")
    if mode == nil then return nil end
    assert(mode == "file", "Queue path is not a file: " .. path)
    local file = assert(io.open(path, "rb"))
    -- LuaJIT reserva de antemano todo lo que se le pide leer: pedir el tope
    -- eran 32 MB por cada comprobacion de un archivo de unos KB, y el
    -- recolector de basura los cobra trabajando de mas en un lector con 512 MB.
    -- Un byte de mas distingue un archivo vacio y uno que crecio mientras tanto.
    local size = file:seek("end")
    if size and size <= MAX_FILE_BYTES and file:seek("set") then
        local content = file:read(size + 1)
        file:close()
        assert(content and #content <= MAX_FILE_BYTES, "Queue file too large")
        return content
    end
    file:close()
    error("Queue file too large")
end

local function write(path, content, temporary)
    assert(require("util").writeToFile(content, path, true, false, not temporary), "Cannot write queue file: " .. path)
    assert(read(path) == content, "Queue write verification failed: " .. path)
end

local function preserve(path, content)
    if not content then return end
    local backup, index = path .. ".pre-null-repair", 0
    while true do
        local existing = read(backup)
        if not existing then break end
        if existing == content then return end
        index = index + 1
        backup = path .. ".pre-null-repair." .. index
    end
    write(backup, content)
end

--- Copia exacta de un archivo de la cola, una sola vez: si la copia ya existe
-- no se pisa. Es la red de seguridad antes de cambiar la forma del estado.
function Storage.snapshot(path, suffix)
    local content = read(path)
    if not content or read(path .. suffix) ~= nil then return false end
    write(path .. suffix, content)
    return true
end

function Storage.open(path)
    local LuaSettings = require("luasettings")
    local primary = read(path)
    local raw = primary or read(path .. ".old")
    local data, repairs, format = {}, 0, nil
    if raw then
        local parsed
        parsed, repairs = Storage.parse(raw) -- fail closed; never silently reset existing data.
        format = parsed.format
        data = Storage.unpack(parsed)
        local empty_legacy = path:match("/highlightsdetoto_queue%.lua$") and next(data) == nil
        assert(type(data.state) == "table" or type(data.pending) == "table" or empty_legacy,
            "Missing queue state")
    end
    if raw and (repairs > 0 or format ~= FORMAT or not primary) then
        -- Preserve BOTH generations before LuaSettings can rotate either one.
        local previous = primary and read(path .. ".old") or nil
        if not primary then previous = raw end
        preserve(path, primary)
        preserve(path .. ".old", previous)
        if previous then
            local ok, old = pcall(function() return Storage.unpack(Storage.parse(previous)) end)
            if ok then
                write(path .. ".old.recovered", Storage.encode(old))
            end
        end
        require("logger").warn("Borges: preserved queue originals; recovered null assignments:", repairs)
    end
    local store = LuaSettings:wrap(data)
    store.file = path
    -- The primary was parsed and validated above. Every later primary is the
    -- exact content we encoded, read back and published ourselves. Reparsing
    -- either generation on *every* save stalls the UI on slower readers.
    local backup_primary = primary
    local primary_is_packed = primary ~= nil and format == FORMAT and repairs == 0
    if primary and not primary_is_packed then
        -- Unchanged saves may now skip rotation forever. Give a migrated
        -- primary a readable predecessor too; its raw original was preserved.
        backup_primary = Storage.encode(data)
    end
    -- LuaSettings' stock flush ignores write errors and truncates the destination.
    -- Keep its settings API, but publish a verified, fsynced temporary atomically.
    store.flush = function(self)
        local content = Storage.encode(self.data)
        -- encode validates types/cycles/limits while it writes the literals.
        -- Keep the safe parser at the untrusted disk boundary, not in this hot
        -- path. Round-trip tests exercise the actual KOReader dump and LuaJIT.
        assert(#content <= MAX_FILE_BYTES, "Queue file too large")
        if content == primary then return self end
        write(path .. ".tmp", content, true)
        local moved_primary = false
        if backup_primary then
            if primary_is_packed then
                -- Like LuaSettings:backup, rotate the existing durable file
                -- instead of rewriting/fsyncing its entire contents again.
                assert(os.rename(path, path .. ".old"))
                moved_primary = true
            else
                -- The migration's raw originals stay immutable; rotate a
                -- readable version of the recovered primary instead.
                write(path .. ".old.tmp", backup_primary, true)
                assert(os.rename(path .. ".old.tmp", path .. ".old"))
            end
            require("ffi/util").fsyncDirectory(path)
        end
        local published, err = os.rename(path .. ".tmp", path)
        if not published and moved_primary then
            -- A failed publish restores the current path when possible. If
            -- interrupted here, open() recovers the exact same state from .old.
            os.rename(path .. ".old", path)
            require("ffi/util").fsyncDirectory(path)
        end
        assert(published, err)
        require("ffi/util").fsyncDirectory(path)
        primary = content
        backup_primary = content
        primary_is_packed = true
        return self
    end
    return store
end

return Storage
