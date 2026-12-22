local md5 = require("ffi/sha2").md5

local AnnotationAdapter = {}

local UUID_RE = "^[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]"
    .. "[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]%-"
    .. "[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]%-"
    .. "[1-8][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]%-"
    .. "[89aAbB][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]%-"
    .. string.rep("[0-9a-fA-F]", 12) .. "$"

local function stringValue(value)
    return type(value) == "string" and value or nil
end

local format, sort, concat = string.format, table.sort, table.concat

local function byText(a, b) return tostring(a) < tostring(b) end

local function stableEncode(value)
    local kind = type(value)
    if kind == "string" then return format("%q", value) end
    if kind == "nil" then return "null" end
    if kind == "boolean" then return value and "true" or "false" end
    if kind == "number" then return format("%.17g", value) end
    if kind ~= "table" then return format("%q", tostring(value)) end

    local keys, count, strings = {}, 0, true
    for key in pairs(value) do
        if type(key) ~= "string" then strings = false end
        count = count + 1
        keys[count] = key
    end
    if count > 1 then sort(keys, not strings and byText or nil) end
    -- Las claves se cambian en su lugar por el par ya escrito: una tabla por
    -- nivel y una sola concatenacion.
    for i = 1, count do
        local key = keys[i]
        local child, name = value[key], strings and key or tostring(key)
        local child_kind = type(child)
        if child_kind == "string" then keys[i] = format("%q:%q", name, child)
        elseif child_kind == "number" then keys[i] = format("%q:%.17g", name, child)
        else keys[i] = format("%q:", name) .. stableEncode(child) end
    end
    return "{" .. concat(keys, ",") .. "}"
end

local function normalizedText(value)
    local text = stringValue(value) or ""
    if not text:find("\r", 1, true) then return text end
    return text:gsub("\r\n", "\n"):gsub("\r", "\n")
end

local function comparableText(value)
    return normalizedText(value):gsub("\194\160", " "):gsub("\194\173", "")
        :gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
end

local function positionFor(item)
    if item.pos0 == nil and item.pos1 == nil then return nil end
    return { pos0 = item.pos0, pos1 = item.pos1 }
end

local function annotationText(item, kind)
    local value = normalizedText(item.text or item.notes)
    if value ~= "" or kind ~= "bookmark" then return value end
    local page = tonumber(item.pageno or item.page)
    if page then return "Bookmark - page " .. tostring(page) end
    return "Bookmark"
end

local function locatorKey(item)
    local start = type(item.page) == "string" and item.page
        or type(item.pos0) == "string" and item.pos0
        or nil
    if start then
        return "rolling:" .. start .. ":" .. tostring(item.pos1 or "")
    end
    if type(item.pos0) == "table" or type(item.pos1) == "table" then
        return "paging:" .. stableEncode({
            page = item.page or item.pageno,
            pos0 = item.pos0,
            pos1 = item.pos1,
        })
    end
    return "legacy:" .. tostring(item.page or item.pageno or 0)
        .. ":" .. md5(normalizedText(item.text))
end

local function uuidFromSeed(seed)
    local hex = md5(seed):lower()
    return table.concat({
        hex:sub(1, 8),
        hex:sub(9, 12),
        "3" .. hex:sub(14, 16),
        "8" .. hex:sub(18, 20),
        hex:sub(21, 32),
    }, "-")
end

local function validUuid(value)
    return type(value) == "string" and value:match(UUID_RE) ~= nil
end

local function datetimeToEpoch(value)
    if type(value) ~= "string" then return nil end
    local year, month, day, hour, minute, second =
        value:match("(%d+)-(%d+)-(%d+)%s+(%d+):(%d+):(%d+)")
    if not year then return nil end
    local epoch = os.time({
        year = tonumber(year),
        month = tonumber(month),
        day = tonumber(day),
        hour = tonumber(hour),
        min = tonumber(minute),
        sec = tonumber(second),
    })
    return epoch and epoch * 1000 or nil
end

local function bookPayload(book)
    if type(book) ~= "table" or type(book.title) ~= "string"
        or book.title == "" then
        return nil
    end
    -- F5 · Los identificadores del libro (ISBN, UUID), tal cual los da
    -- KOReader. Viajan con el libro y no entran en la huella (`book` esta en
    -- FINGERPRINT_EXCLUDED).
    local identifiers = stringValue(book.identifiers)
    if identifiers then
        identifiers = identifiers:gsub("^%s+", ""):gsub("%s+$", ""):sub(1, 512)
        if identifiers == "" then identifiers = nil end
    end
    return {
        title = book.title,
        author = stringValue(book.author),
        file = stringValue(book.file),
        total_pages = tonumber(book.total_pages),
        identifiers = identifiers,
    }
end

local function revisionValue(value)
    local text = tostring(value or "0")
    if not text:match("^%d+$") then return "0" end
    return text
end

-- La huella dice si una anotacion cambio. `page` y `total_pages` no entran:
-- son el numero de pagina de ESTE aparato con ESTA tipografia, y cambian solos
-- al cambiar el tamano de letra o al recibir la anotacion desde otro lector.
-- Con ellos adentro, cambiar la fuente re-emitia el libro entero y dos lectores
-- con paginaciones distintas se devolvian la misma anotacion sin terminar nunca
-- (en un lector real, 424 de 686 eventos no eran subrayados nuevos). Los dos
-- campos siguen viajando en el payload; lo que dice DONDE esta el subrayado es
-- el XPointer, que si entra.
local RENDER_FIELDS = { book = true, base_revision = true, page = true, total_pages = true }
-- La formula anterior, solo para reconocer lo ya sincronizado con ella.
local LEGACY_FIELDS = { book = true, base_revision = true }

-- F5 · Huella v3: tampoco entra `time`. Es la fecha del subrayado pasada a
-- epoch con `os.time`, que la interpreta en el huso del aparato: cambiar de
-- huso (o el horario de verano) cambiaba `time` y re-emitia el libro entero.
-- En su lugar entra `datetime`, el texto que guarda KOReader, igual en
-- cualquier huso. El payload que viaja no cambia: `time` sigue.
-- Publica: lo que otros planes agreguen al payload y dependa del aparato o del
-- render va aca, o cada lector re-emite el libro.
AnnotationAdapter.FINGERPRINT_EXCLUDED = {
    book = true, base_revision = true, page = true, total_pages = true, time = true,
}

local function fingerprintOf(payload, excluded, extra)
    local fingerprint_payload = {}
    for key, value in pairs(payload) do
        if not excluded[key] then fingerprint_payload[key] = value end
    end
    for key, value in pairs(extra or {}) do fingerprint_payload[key] = value end
    return md5(stableEncode(fingerprint_payload))
end

-- La huella de cada anotacion del ultimo libro comparado, con lo que entro en
-- ella. El md5 de KOReader esta escrito en Lua: rehacer el de todos los
-- subrayados del libro era el 82-92 % de lo que calculaba el plugin al dormir y
-- al cerrar, casi siempre para concluir que nada habia cambiado. Se reusa solo
-- si TODOS los campos de la huella son iguales a los de la vez anterior; ante
-- cualquier diferencia (o un campo que no se sepa comparar) se calcula.
local remembered, remembered_book = {}, nil

-- En un PDF la posicion es una tabla que KOReader puede modificar en su lugar:
-- se compara por contenido, nunca por referencia.
local function positionKey(value)
    if type(value) == "table" then return "\0" .. stableEncode(value) end
    return value
end

local function rememberedFingerprint(payload, datetime)
    local excluded = AnnotationAdapter.FINGERPRINT_EXCLUDED
    local position = payload.position
    local pos0 = position and positionKey(position.pos0)
    local pos1 = position and positionKey(position.pos1)
    local seen = remembered[payload.sync_id]
    if seen and seen.datetime == datetime and seen.pos0 == pos0 and seen.pos1 == pos1 then
        local fields, count = seen.fields, 0
        for key, value in pairs(payload) do
            if key ~= "position" and not excluded[key] then
                if fields[key] ~= value or type(value) == "table" then count = -1; break end
                count = count + 1
            end
        end
        if count == seen.count then return seen.fingerprint end
    end
    local fields, count = {}, 0
    for key, value in pairs(payload) do
        if key ~= "position" and not excluded[key] then
            fields[key] = value
            count = count + 1
        end
    end
    local fingerprint = fingerprintOf(payload, excluded, { datetime = datetime })
    remembered[payload.sync_id] = {
        fields = fields, count = count, pos0 = pos0, pos1 = pos1,
        datetime = datetime, fingerprint = fingerprint,
    }
    return fingerprint
end

function AnnotationAdapter.ensureIdentity(book_hash, item)
    assert(type(book_hash) == "string" and book_hash ~= "", "book_hash is required")
    assert(type(item) == "table", "annotation item is required")
    local kind = item.drawer == nil and "bookmark" or "highlight"
    local sync_id = validUuid(item.toto_sync_id)
        and item.toto_sync_id:lower()
        or uuidFromSeed(book_hash:lower() .. "|" .. kind .. "|" .. locatorKey(item))
    item.toto_sync_id = sync_id
    item.toto_revision = revisionValue(item.toto_revision)
    return sync_id, kind
end

-- En la comparación normal alcanza la huella actual. La conversión de
-- fecha local, las huellas viejas y los metadatos sólo hacen falta para
-- migrar una huella anterior o construir un evento que va a salir.
local function current(book_hash, item, book)
    local sync_id, kind = AnnotationAdapter.ensureIdentity(book_hash, item)
    if remembered_book ~= book_hash then remembered, remembered_book = {}, book_hash end
    local payload = {
        sync_id = sync_id,
        kind = kind,
        text = annotationText(item, kind),
        note = stringValue(item.note),
        chapter = stringValue(item.chapter),
        page = tonumber(item.pageno or item.page) or 0,
        total_pages = tonumber(book and book.total_pages),
        color = stringValue(item.color),
        drawer = kind == "bookmark" and "bookmark"
            or stringValue(item.drawer) or "lighten",
        xpointer = type(item.page) == "string" and item.page or nil,
        position = positionFor(item),
        base_revision = item.toto_revision,
    }
    return {
        sync_id = sync_id,
        kind = kind,
        payload = payload,
        fingerprint = rememberedFingerprint(payload, stringValue(item.datetime)),
    }
end

function AnnotationAdapter:normalize(book_hash, item, book)
    local normalized = current(book_hash, item, book)
    normalized.payload.time = datetimeToEpoch(item.datetime)
    normalized.payload.book = bookPayload(book)
    normalized.fingerprint_v2 = fingerprintOf(normalized.payload, RENDER_FIELDS)
    return normalized
end

--- Dos anotaciones del mismo libro con el mismo rango derivan el mismo id.
-- Pasa de verdad: sidecars viejos traen el mismo pasaje subrayado dos veces.
-- La segunda, si dice otra cosa, necesita identidad propia; si no, la huella
-- guardada es siempre la de la ultima y la primera se vuelve a mandar en cada
-- comparacion, para siempre. La semilla sale de lo que no cambia al editarla.
local function twinSyncId(book_hash, kind, item)
    return uuidFromSeed(book_hash:lower() .. "|" .. kind .. "|" .. locatorKey(item)
        .. "|twin|" .. md5(normalizedText(item.text or item.notes))
        .. "|" .. tostring(item.datetime or ""))
end

--- El id que la formula derivada le da a una anotacion (hash del libro, tipo
-- y ubicacion). Es el que tienen las anotaciones ya sincronizadas por
-- versiones anteriores; lo usa `BookKey.migrate` para reconocerlas.
function AnnotationAdapter.deriveSyncId(book_hash, item)
    assert(type(book_hash) == "string" and book_hash ~= "", "book_hash is required")
    local kind = item.drawer == nil and "bookmark" or "highlight"
    return uuidFromSeed(book_hash:lower() .. "|" .. kind .. "|" .. locatorKey(item))
end

--- `options.new_id()`: el id de una anotacion NUEVA (sin `toto_sync_id`). Sin
-- el, el comportamiento de antes: el id derivado. Con el, el derivado solo se
-- usa si ya esta en `previous` (una anotacion ya sincronizada que todavia no
-- tenia el id escrito en el sidecar); si no, uno aleatorio. El derivado se
-- repite entre dos libros del mismo hash con un subrayado en el mismo lugar, y
-- el servidor no puede distinguirlos. Un `toto_sync_id` valido no cambia nunca.
function AnnotationAdapter:diff(book_hash, annotations, previous, book, options)
    annotations = type(annotations) == "table" and annotations or {}
    previous = type(previous) == "table" and previous or {}
    options = type(options) == "table" and options or {}
    local events, next_state = {}, {}
    local assigned = 0
    -- Ids que el servidor dijo que ya usa otro subrayado (de otro libro): el
    -- subrayado recibe uno nuevo y el viejo se retira SIN emitir un borrado,
    -- que caeria sobre el subrayado del otro libro.
    local retired = {}
    local reidentify = type(options.reidentify) == "table" and options.reidentify or {}
    if options.new_id and next(reidentify) then
        for _, item in ipairs(annotations) do
            if type(item) == "table" and validUuid(item.toto_sync_id)
                and reidentify[item.toto_sync_id:lower()] then
                local fresh = options.new_id()
                if validUuid(fresh) then
                    retired[item.toto_sync_id:lower()] = true
                    item.toto_sync_id = fresh:lower()
                    item.toto_revision = nil
                    assigned = assigned + 1
                end
            end
        end
    end
    if options.new_id then
        for _, item in ipairs(annotations) do
            if type(item) == "table" and not validUuid(item.toto_sync_id) then
                local derived = AnnotationAdapter.deriveSyncId(book_hash, item)
                if previous[derived] == nil then
                    local fresh = options.new_id()
                    if validUuid(fresh) then
                        item.toto_sync_id = fresh:lower()
                        -- Escrito en el sidecar con la proxima escritura.
                        assigned = assigned + 1
                    end
                end
            end
        end
    end

    -- Lo que la pasada ya vio, por id: sirve para reconocer el mismo pasaje
    -- anotado dos veces en el sidecar.
    local seen = {}
    local function identify(item)
        local normalized = current(book_hash, item, book)
        local twin_fingerprint = seen[normalized.sync_id]
        if twin_fingerprint == nil then return normalized end
        -- Copia exacta de una ya vista: una sola identidad, un solo evento.
        if twin_fingerprint == normalized.fingerprint then return nil end
        item.toto_sync_id = twinSyncId(book_hash, normalized.kind, item)
        normalized = current(book_hash, item, book)
        if seen[normalized.sync_id] ~= nil then return nil end
        return normalized
    end

    for _, item in ipairs(annotations) do
        local prior_id = item.toto_sync_id
        local normalized = identify(item)
        if prior_id ~= item.toto_sync_id then assigned = assigned + 1 end
        if normalized then
            seen[normalized.sync_id] = normalized.fingerprint
            local old = previous[normalized.sync_id]
            local old_fingerprint = type(old) == "table" and old.fingerprint or old
            local old_revision = type(old) == "table"
                and revisionValue(old.revision) or normalized.payload.base_revision
            normalized.payload.base_revision = old_revision
            item.toto_revision = old_revision
            next_state[normalized.sync_id] = {
                fingerprint = normalized.fingerprint,
                kind = normalized.kind,
                revision = old_revision,
                present = true,
            }
            -- El rastro de un rechazo sigue con la entrada mientras el
            -- subrayado no cambie: asi el tope de reenvios se cuenta entre
            -- comparaciones. Si la persona lo edito, es contenido nuevo.
            if type(old) == "table" and (old.reemit or old.rejected)
                and (old.fingerprint == nil or old.fingerprint == normalized.fingerprint) then
                local entry = next_state[normalized.sync_id]
                entry.reemit, entry.rejected = old.reemit, old.rejected
                entry.rejected_event, entry.rejected_action = old.rejected_event, old.rejected_action
            end
            -- Lo sincronizado con la formula anterior (que incluia la pagina)
            -- se reconoce y pasa a la nueva sin mandar nada.
            local changed = old_fingerprint ~= normalized.fingerprint
            if changed then
                normalized.payload.time = datetimeToEpoch(item.datetime)
                if old_fingerprint ~= nil then
                    changed = old_fingerprint ~= fingerprintOf(normalized.payload, RENDER_FIELDS)
                        and old_fingerprint ~= fingerprintOf(normalized.payload, LEGACY_FIELDS)
                end
            end
            if changed then
                normalized.payload.book = bookPayload(book)
                local event_type
                if normalized.kind == "bookmark" then
                    event_type = "bookmark.upserted"
                elseif old_fingerprint == nil then
                    event_type = "annotation.created"
                else
                    event_type = "annotation.updated"
                end
                table.insert(events, {
                    event_type = event_type,
                    aggregate_type = "annotation",
                    aggregate_id = normalized.sync_id,
                    payload = normalized.payload,
                })
            end
        end
    end

    for sync_id, old in pairs(previous) do
        if retired[sync_id] and next_state[sync_id] == nil then
            next_state[sync_id] = {
                kind = type(old) == "table" and old.kind or "highlight",
                revision = type(old) == "table" and revisionValue(old.revision) or "0",
                present = false,
            }
        elseif next_state[sync_id] == nil and validUuid(sync_id)
            and (type(old) ~= "table" or old.present ~= false) then
            local old_kind = type(old) == "table" and old.kind or "highlight"
            local old_revision = type(old) == "table"
                and revisionValue(old.revision) or "0"
            table.insert(events, {
                event_type = old_kind == "bookmark"
                    and "bookmark.deleted" or "annotation.deleted",
                aggregate_type = "annotation",
                aggregate_id = sync_id,
                payload = {
                    sync_id = sync_id,
                    base_revision = old_revision,
                    book = bookPayload(book),
                },
            })
            next_state[sync_id] = {
                kind = old_kind,
                revision = old_revision,
                present = false,
            }
        end
    end

    table.sort(events, function(a, b)
        if a.aggregate_id == b.aggregate_id then
            return a.event_type < b.event_type
        end
        return a.aggregate_id < b.aggregate_id
    end)
    return events, next_state, assigned
end

local function payloadLocator(payload)
    if type(payload.xpointer) == "string" then
        return "rolling:" .. payload.xpointer .. ":"
            .. tostring(payload.position and payload.position.pos1 or "")
    end
    if type(payload.position) == "table" then
        return "paging:" .. stableEncode({
            page = payload.page,
            pos0 = payload.position.pos0,
            pos1 = payload.position.pos1,
        })
    end
    return "legacy:" .. tostring(payload.page or 0)
        .. ":" .. md5(normalizedText(payload.text))
end

local function findExisting(annotations, sync_id, payload)
    for index, item in ipairs(annotations) do
        if item.toto_sync_id == sync_id then return index, item end
    end
    local fallback = payload and payloadLocator(payload) or nil
    if fallback then
        for index, item in ipairs(annotations) do
            if locatorKey(item) == fallback
                and normalizedText(item.text or item.notes) ==
                    normalizedText(payload.text) then
                return index, item, true
            end
        end
    end
end

local function buildItem(payload, mode, validate_xpointer, revision)
    -- Un señalador no lleva `drawer`: con uno, KOReader lo dibuja como subrayado,
    -- le busca los extremos que no tiene y se cierra. (`x and nil or y` da `y`.)
    local drawer
    if payload.kind ~= "bookmark" then drawer = stringValue(payload.drawer) or "lighten" end
    local item = {
        toto_sync_id = payload.sync_id,
        toto_revision = revisionValue(revision),
        datetime = os.date("%Y-%m-%d %H:%M:%S",
            payload.time and math.floor(payload.time / 1000) or os.time()),
        drawer = drawer,
        color = stringValue(payload.color),
        text = normalizedText(payload.text),
        chapter = stringValue(payload.chapter),
        pageno = tonumber(payload.page) or 0,
        note = stringValue(payload.note),
    }
    if mode == "rolling" then
        local pos1 = payload.position and payload.position.pos1 or nil
        if payload.kind == "bookmark" then
            if type(payload.xpointer) ~= "string"
                or not validate_xpointer(payload.xpointer) then
                return nil, "invalid_rolling_locator"
            end
            item.page = payload.xpointer
            item.pos0 = nil
            item.pos1 = nil
            return item
        end
        if type(payload.xpointer) ~= "string" or type(pos1) ~= "string"
            or not validate_xpointer(payload.xpointer)
            or not validate_xpointer(pos1) then
            return nil, "invalid_rolling_locator"
        end
        item.page = payload.xpointer
        item.pos0 = payload.xpointer
        item.pos1 = pos1
        return item
    end
    if mode ~= "paging" then return nil, "unknown_document_mode" end
    if payload.kind == "bookmark" and tonumber(payload.page) then
        item.page = tonumber(payload.page)
        item.pos0 = nil
        item.pos1 = nil
        return item
    end
    local position = payload.position
    if type(position) ~= "table"
        or type(position.pos0) ~= "table"
        or type(position.pos1) ~= "table"
        or position.pos0.x == nil
        or position.pos0.y == nil
        or position.pos1.x == nil
        or position.pos1.y == nil then
        return nil, "invalid_paging_locator"
    end
    item.page = tonumber(payload.page)
        or tonumber(position.pos0.page)
        or 0
    item.pos0 = position.pos0
    item.pos1 = position.pos1
    return item
end

function AnnotationAdapter:applyRemote(event, annotations, options)
    annotations = type(annotations) == "table" and annotations or {}
    options = options or {}
    local payload = event and event.payload or {}
    local sync_id = payload.sync_id or (event and event.aggregate_id)
    if not validUuid(sync_id) then return nil, "invalid_sync_id" end
    sync_id = sync_id:lower()
    local index, existing, by_locator = findExisting(annotations, sync_id, payload)
    local deleting = event.event_type == "annotation.deleted"
        or event.event_type == "bookmark.deleted"
    local metadata = event.directive_metadata or {}
    local revision = revisionValue(
        metadata.annotation_revision or payload.revision
            or payload.base_revision
    )

    if deleting then
        -- Un borrado solo alcanza a la anotacion con ESE id, nunca a un pasaje
        -- igual que este lector tiene con identidad propia.
        if by_locator and validUuid(existing.toto_sync_id)
            and existing.toto_sync_id:lower() ~= sync_id then
            index = nil
        end
        if index then
            if options.remove then
                options.remove(index, existing)
            else
                table.remove(annotations, index)
            end
        end
        return {
            action = index and "deleted" or "noop",
            sync_id = sync_id,
            kind = event.event_type == "bookmark.deleted"
                and "bookmark" or "highlight",
            revision = revision,
            present = false,
        }
    end

    -- El mismo pasaje, con el mismo texto, ya esta en este libro con OTRA
    -- identidad (otro lector deriva sus ids de otra forma). Antes se le pisaba
    -- el id, se le borraba la nota y el lector terminaba mandando el borrado
    -- del propio. No se toca: el id ajeno queda anotado como visto y listo.
    if by_locator and validUuid(existing.toto_sync_id)
        and existing.toto_sync_id:lower() ~= sync_id then
        return {
            action = "noop",
            sync_id = sync_id,
            kind = payload.kind == "bookmark" and "bookmark" or "highlight",
            revision = revision,
            present = false,
            twin_of = existing.toto_sync_id:lower(),
        }
    end
    -- Un subrayado local que todavia no tenia identidad y es este mismo pasaje
    -- la adopta. Su nota es lo unico que la persona escribio ahi: se conserva.
    local local_note = by_locator and stringValue(existing.note) or nil
    if local_note == "" then local_note = nil end

    payload.sync_id = sync_id
    local incoming, err = buildItem(
        payload,
        options.mode,
        options.validate_xpointer or function() return false end,
        revision
    )
    if not incoming then return nil, err end
    -- A syntactically valid locator may still point to a different passage
    -- (DOM/layout differences). New web marks must match the native text.
    if options.read_text and payload.kind ~= "bookmark" and options.mode == "rolling" then
        local ok, selected = pcall(options.read_text, incoming.pos0, incoming.pos1)
        if not ok or type(selected) ~= "string"
            or comparableText(selected) ~= comparableText(payload.text) then
            return nil, "remote_text_mismatch"
        end
    end
    if existing then
        for key, value in pairs(incoming) do existing[key] = value end
        -- Exact remote state must also clear optional fields.
        existing.note = incoming.note
        existing.color = incoming.color
        existing.chapter = incoming.chapter
        existing.drawer = incoming.drawer
    elseif options.add then
        options.add(incoming)
    else
        table.insert(annotations, incoming)
    end

    local normalized = current(
        options.book_hash or "",
        existing or incoming,
        options.book
    )
    -- La huella anotada es la de lo que mando el otro lector. Con la nota
    -- local repuesta despues, la proxima comparacion ve la diferencia y la
    -- sube: se guarda mas, no menos.
    if local_note and existing.note ~= local_note then
        existing.note = local_note
    end
    return {
        action = existing and "updated" or "created",
        sync_id = sync_id,
        fingerprint = normalized.fingerprint,
        kind = normalized.kind,
        revision = revision,
        present = true,
        item = existing or incoming,
    }
end

AnnotationAdapter.stableEncode = stableEncode
AnnotationAdapter.locatorKey = locatorKey
AnnotationAdapter.uuidFromSeed = uuidFromSeed

return AnnotationAdapter
