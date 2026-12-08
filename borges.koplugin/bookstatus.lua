--[[--
El estado del libro que la persona marca en KOReader («Estado del libro»:
leyendo / terminado / en pausa, y el dialogo de fin de libro) viaja a Borges.

KOReader lo guarda en el sidecar: `summary.status` = "reading" | "complete" |
"abandoned" y `summary.modified` = "YYYY-MM-DD" (lo escribe
filemanagerutil.saveSummary; ReaderStatus:markBook cambia el status sin tocar
la fecha). No avisa con ningun evento cuando cambia, asi que se compara contra
lo ultimo que se mando (`borges_status_sent`, en el mismo sidecar) en las
escrituras que el plugin ya hace: al guardar y al cerrar el libro.

Sale como `book_status.changed` (evento de captura: el servidor lo guarda en
book_reading_status, sql/060, y nunca vuelve a ningun lector). Un servidor
viejo que no lo conoce lo descarta (Queue.OPTIONAL_EVENT_TYPES).

Este modulo NO escribe summary.status: solo lo lee.
]]

local BookStatus = {}

BookStatus.SENT_KEY = "borges_status_sent"
BookStatus.STATUSES = { reading = true, complete = true, abandoned = true }

local function validDate(text)
    if type(text) ~= "string" then return nil end
    local y, m, d = text:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if not y or m < 1 or m > 12 or d < 1 or d > 31 then return nil end
    return { year = y, month = m, day = d }
end

--- Lo que dice el sidecar, o nil si no hay un estado que KOReader reconozca.
function BookStatus.read(doc_settings)
    if not doc_settings or type(doc_settings.readSetting) ~= "function" then return nil end
    local ok, summary = pcall(doc_settings.readSetting, doc_settings, "summary")
    if not ok or type(summary) ~= "table" then return nil end
    local status = summary.status
    if type(status) ~= "string" or not BookStatus.STATUSES[status] then return nil end
    local modified = validDate(summary.modified) and summary.modified or nil
    return { status = status, modified = modified }
end

function BookStatus.marker(state)
    return state.status .. "|" .. (state.modified or "")
end

--- Cuando cambio, en UTC. KOReader solo guarda la fecha: si es de hoy (o no
-- hay) vale el momento en que se detecto; si es de otro dia, ese dia al
-- mediodia local. Nunca en el futuro.
-- @return iso, precision
function BookStatus.changedAt(state, now)
    now = now or os.time()
    local date = validDate(state.modified)
    if date and state.modified ~= os.date("%Y-%m-%d", now) then
        local at = os.time({ year = date.year, month = date.month, day = date.day, hour = 12 })
        if at and at < now then
            return os.date("!%Y-%m-%dT%H:%M:%SZ", at), "approximate"
        end
    end
    return os.date("!%Y-%m-%dT%H:%M:%SZ", now), "approximate"
end

--- El evento a encolar si el estado cambio desde el ultimo envio; nil si no.
function BookStatus.pending(doc_settings, book_hash, now)
    if not book_hash then return nil end
    local state = BookStatus.read(doc_settings)
    if not state then return nil end
    local marker = BookStatus.marker(state)
    if doc_settings:readSetting(BookStatus.SENT_KEY) == marker then return nil end
    local occurred_at, precision = BookStatus.changedAt(state, now)
    local hash = tostring(book_hash):lower()
    return {
        event_type = "book_status.changed",
        aggregate_type = "book_status",
        aggregate_id = "book_status:" .. hash .. ":" .. marker,
        occurred_at = occurred_at,
        time_precision = precision,
        payload = { v = 1, status = state.status, modified = state.modified },
    }, marker
end

--- Encola el cambio (con `defer`: lo guarda el proximo flush de quien llama)
-- y anota la marca en el sidecar. @return true si encolo algo
function BookStatus.enqueue(plugin, now)
    if not plugin or not plugin.sync_v2 or not plugin.book_hash then return false end
    local doc_settings = plugin.ui and plugin.ui.doc_settings
    if not doc_settings then return false end
    local event, marker = BookStatus.pending(doc_settings, plugin.book_hash, now)
    if not event then return false end
    event.book_identifier = plugin:_bookIdentifier(tostring(plugin.book_hash):lower())
    local result = plugin.sync_v2:enqueue(event, { defer = true })
    if not result then return false end
    doc_settings:saveSetting(BookStatus.SENT_KEY, marker)
    return true
end

return BookStatus
