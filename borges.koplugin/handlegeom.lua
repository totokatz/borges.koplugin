-- ============================================================
-- Tiradores de subrayado · la geometría
--
-- Todo lo que se puede decidir con rectángulos y puntos, sin KOReader:
-- dónde va cada tirador, qué zona del dedo lo agarra, cuál gana si las dos
-- se pisan, dónde entra el menú sin tapar el texto y cuándo una esquina pasa
-- la página. highlighthandles.lua le pasa números y recibe números; así esto
-- se prueba en spec/ sin levantar un lector.
--
-- Un rectángulo es { x, y, w, h } en píxeles de pantalla. Un punto, { x, y }.
-- ============================================================

local HandleGeom = {}

local floor = math.floor

function HandleGeom.rect(x, y, w, h)
    return { x = x, y = y, w = w, h = h }
end

function HandleGeom.contains(r, p)
    return r ~= nil and p ~= nil
        and p.x >= r.x and p.x < r.x + r.w
        and p.y >= r.y and p.y < r.y + r.h
end

function HandleGeom.intersects(a, b)
    return a ~= nil and b ~= nil
        and a.x < b.x + b.w and b.x < a.x + a.w
        and a.y < b.y + b.h and b.y < a.y + a.h
end

--- Unión de dos rectángulos; cualquiera puede faltar.
function HandleGeom.union(a, b)
    if not a then return b and HandleGeom.rect(b.x, b.y, b.w, b.h) or nil end
    if not b then return HandleGeom.rect(a.x, a.y, a.w, a.h) end
    local x0 = math.min(a.x, b.x)
    local y0 = math.min(a.y, b.y)
    local x1 = math.max(a.x + a.w, b.x + b.w)
    local y1 = math.max(a.y + a.h, b.y + b.h)
    return HandleGeom.rect(x0, y0, x1 - x0, y1 - y0)
end

function HandleGeom.unionAll(list)
    local acc
    for _, r in ipairs(list or {}) do
        if r then acc = HandleGeom.union(acc, r) end
    end
    return acc
end

function HandleGeom.expand(r, n)
    if not r then return nil end
    return HandleGeom.rect(r.x - n, r.y - n, r.w + 2 * n, r.h + 2 * n)
end

--- Recorta a la pantalla. Devuelve nil si no queda nada visible.
function HandleGeom.clip(r, screen_w, screen_h)
    if not r then return nil end
    local x0 = math.max(0, r.x)
    local y0 = math.max(0, r.y)
    local x1 = math.min(screen_w, r.x + r.w)
    local y1 = math.min(screen_h, r.y + r.h)
    if x1 <= x0 or y1 <= y0 then return nil end
    return HandleGeom.rect(x0, y0, x1 - x0, y1 - y0)
end

--- Cajas de renglón utilizables: sin alto cero (crengine las devuelve para
-- saltos invisibles) y ordenadas como vienen, que es el orden de lectura.
function HandleGeom.usableBoxes(boxes)
    local out = {}
    for _, b in ipairs(boxes or {}) do
        if b and b.w and b.h and b.h > 0 and b.w >= 0 then table.insert(out, b) end
    end
    return out
end

--- Medidas por defecto para 300 ppp; highlighthandles.lua las escala con la
-- pantalla real.
HandleGeom.DEFAULT_METRICS = {
    bar_w = 3,     -- la barra vertical que marca la punta
    knob_r = 18,   -- el círculo que se agarra (~3 mm de diámetro)
    hit_half = 53, -- media zona táctil (~9 mm de lado)
}

--- Un tirador. `side` es "start" o "end"; `box` es el renglón donde está esa
-- punta. El de inicio lleva el círculo arriba de la barra y el de fin abajo,
-- como en el Kindle; si no entra en la pantalla, se da vuelta.
function HandleGeom.layout(side, box, metrics, screen_w, screen_h)
    if not box then return nil end
    local m = metrics or HandleGeom.DEFAULT_METRICS
    local bar_w = math.max(1, m.bar_w)
    local r = math.max(2, m.knob_r)
    local x = side == "start" and box.x or (box.x + box.w)
    local bar = HandleGeom.rect(floor(x - bar_w / 2), box.y, bar_w, box.h)
    local knob_above = side == "start"
    if knob_above and box.y - 2 * r < 0 then knob_above = false end
    if not knob_above and screen_h and box.y + box.h + 2 * r > screen_h then knob_above = true end
    local cy = knob_above and (box.y - r) or (box.y + box.h + r)
    local knob = { cx = floor(x), cy = floor(cy), r = r }
    local knob_rect = HandleGeom.rect(knob.cx - r, knob.cy - r, 2 * r, 2 * r)
    local hit_half = math.max(r, m.hit_half)
    local hit = HandleGeom.union(
        HandleGeom.rect(knob.cx - hit_half, knob.cy - hit_half, 2 * hit_half, 2 * hit_half),
        HandleGeom.expand(bar, floor(hit_half / 3))
    )
    -- Un píxel de margen alrededor de lo pintado: el anillo blanco del círculo.
    local paint = HandleGeom.expand(HandleGeom.union(bar, knob_rect), 2)
    if screen_w and screen_h then
        paint = HandleGeom.clip(paint, screen_w, screen_h) or paint
        hit = HandleGeom.clip(hit, screen_w, screen_h) or hit
    end
    return {
        side = side,
        -- El punto del renglón que esta punta representa: centro vertical del
        -- renglón, un píxel hacia adentro de la palabra.
        anchor = { x = side == "start" and (box.x + 1) or (box.x + box.w - 1), y = box.y + floor(box.h / 2) },
        bar = bar,
        knob = knob,
        knob_above = knob_above,
        paint = paint,
        hit = hit,
    }
end

local function distance2(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return dx * dx + dy * dy
end

--- Qué tirador agarra el dedo. Si las dos zonas se pisan, gana el círculo más
-- cercano. Devuelve nil si el toque no es de ninguno.
function HandleGeom.pick(point, handles)
    local best, best_d
    for _, h in pairs(handles or {}) do
        if h and HandleGeom.contains(h.hit, point) then
            local d = distance2(point, { x = h.knob.cx, y = h.knob.cy })
            if not best_d or d < best_d then best, best_d = h, d end
        end
    end
    return best
end

--- El punto del texto al que apunta el dedo: respeta dónde se agarró el
-- tirador (el dedo está sobre el círculo, el texto está en el renglón).
function HandleGeom.targetPoint(finger, offset, screen_w, screen_h)
    local x = finger.x + (offset and offset.x or 0)
    local y = finger.y + (offset and offset.y or 0)
    if screen_w then x = math.max(0, math.min(screen_w - 1, x)) end
    if screen_h then y = math.max(0, math.min(screen_h - 1, y)) end
    return { x = x, y = y }
end

--- Esquina que pasa la página, igual que la selección de KOReader: abajo a la
-- derecha avanza, arriba a la izquierda retrocede. `frac` = 1/8 de pantalla.
function HandleGeom.cornerZone(point, screen_w, screen_h, frac, mirrored)
    frac = frac or (1 / 8)
    local right = point.x >= screen_w * (1 - frac)
    local left = point.x <= screen_w * frac
    if mirrored then right, left = left, right end
    if right and point.y >= screen_h * (1 - frac) then return 1 end
    if left and point.y <= screen_h * frac then return -1 end
    return nil
end

--- Guardia de esquina: una esquina pasa UNA página al entrar, y vuelve a
-- servir recién cuando el dedo sale. Si el arrastre empieza adentro de una
-- esquina (el tirador del final suele estar abajo a la derecha), no pasa nada
-- hasta salir y volver a entrar.
function HandleGeom.newCornerGuard(start_point, screen_w, screen_h, frac, mirrored)
    local guard = { armed = false, screen_w = screen_w, screen_h = screen_h, frac = frac, mirrored = mirrored }
    function guard:update(point)
        local zone = HandleGeom.cornerZone(point, self.screen_w, self.screen_h, self.frac, self.mirrored)
        if zone == nil then
            self.armed = true
            return nil
        end
        if self.armed then
            self.armed = false
            return zone
        end
        return nil
    end
    if start_point then guard:update(start_point) end
    return guard
end

-- Intervalos verticales ocupados, fusionados y ordenados.
local function verticalIntervals(rects, screen_h)
    local list = {}
    for _, r in ipairs(rects or {}) do
        if r and r.h > 0 then
            local y0 = math.max(0, r.y)
            local y1 = math.min(screen_h, r.y + r.h)
            if y1 > y0 then table.insert(list, { y0, y1 }) end
        end
    end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    local merged = {}
    for _, iv in ipairs(list) do
        local last = merged[#merged]
        if last and iv[1] <= last[2] then
            last[2] = math.max(last[2], iv[2])
        else
            table.insert(merged, { iv[1], iv[2] })
        end
    end
    return merged
end

local function gaps(intervals, screen_h)
    local out, cursor = {}, 0
    for _, iv in ipairs(intervals) do
        if iv[1] > cursor then table.insert(out, { cursor, iv[1] }) end
        cursor = math.max(cursor, iv[2])
    end
    if cursor < screen_h then table.insert(out, { cursor, screen_h }) end
    return out
end

--- Dónde va el menú del subrayado. Devuelve el ancla que espera
-- MovableContainer ({ x, y, w = 0, h = 0 }) y `pop_down`, más el nombre de la
-- regla que decidió (para las pruebas).
--
--   1. Debajo de todo lo que no se puede tapar (renglones + tiradores).
--   2. Arriba.
--   3. Si no entra ni arriba ni abajo (subrayado de casi toda la pantalla):
--      en el hueco más grande que deja libre lo IMPRESCINDIBLE (los tiradores
--      y los renglones de las puntas). Tapa el medio del subrayado, nunca las
--      puntas que se están ajustando.
--   4. Si ni eso: contra el borde con más espacio libre.
--
-- `keep_out` son todos los rectángulos a no tapar; `critical`, el subconjunto
-- de la regla 3.
function HandleGeom.dialogPlacement(args)
    local screen_w, screen_h = args.screen_w, args.screen_h
    local dialog_w, dialog_h = args.dialog_w or 0, args.dialog_h or 0
    local pad = args.padding or 0
    local x = floor((screen_w - dialog_w) / 2)
    local need = dialog_h + 2 * pad
    local band = HandleGeom.unionAll(args.keep_out)
    if not band then return nil end
    local top = math.max(0, band.y)
    local bottom = math.min(screen_h, band.y + band.h)
    if bottom + need <= screen_h then
        return { x = x, y = bottom + pad, w = 0, h = 0 }, true, "below"
    end
    if top - need >= 0 then
        return { x = x, y = top - pad, w = 0, h = 0 }, false, "above"
    end
    local critical = verticalIntervals(args.critical or args.keep_out, screen_h)
    local best
    for _, g in ipairs(gaps(critical, screen_h)) do
        local size = g[2] - g[1]
        if size >= need and (not best or size > best[2] - best[1]) then best = g end
    end
    if best then
        local y = best[1] + floor((best[2] - best[1] - dialog_h) / 2)
        return { x = x, y = y, w = 0, h = 0 }, true, "gap"
    end
    if (screen_h - bottom) >= top then
        return { x = x, y = screen_h - pad, w = 0, h = 0 }, false, "bottom-edge"
    end
    return { x = x, y = pad, w = 0, h = 0 }, true, "top-edge"
end

--- Rectángulo que ocupa el menú una vez anclado, con la misma regla de
-- MovableContainer:ensureAnchor (para comprobar que no tapa nada).
function HandleGeom.dialogRect(anchor, pop_down, dialog_w, dialog_h, screen_w, screen_h)
    local left = math.max(0, math.min(screen_w - dialog_w, anchor.x))
    local above = anchor.y - dialog_h
    local below = screen_h - (anchor.y + anchor.h + dialog_h)
    local top
    if above >= 0 and not pop_down then
        top = anchor.y - dialog_h
    elseif below >= 0 then
        top = anchor.y + anchor.h
    elseif above >= 0 then
        top = anchor.y - dialog_h
    elseif above >= below then
        top = 0
    else
        top = screen_h - dialog_h
    end
    if top < 0 then top = 0 end
    return HandleGeom.rect(left, top, dialog_w, dialog_h)
end

--- Limitador por tiempo (segundos, en números del reloj que se le pase).
-- Devuelve true si este evento se procesa. El último punto pendiente lo
-- recupera quien llame al soltar el dedo.
function HandleGeom.newRateLimiter(interval)
    local lim = { interval = interval or 0, last = nil }
    function lim:allow(now)
        if not now or self.interval <= 0 then return true end
        if self.last and (now - self.last) < self.interval then return false end
        self.last = now
        return true
    end
    return lim
end

return HandleGeom
