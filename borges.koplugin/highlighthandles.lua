-- ============================================================
-- Tiradores de subrayado (apagado por defecto)
--
-- Cuando la opción está prendida, un subrayado que se está creando o
-- editando muestra un tirador en cada punta. Se arrastra y la punta salta de
-- palabra en palabra, también a otro renglón; las esquinas pasan la página
-- (abajo a la derecha avanza, arriba a la izquierda retrocede), igual que la
-- selección de KOReader. Los botones propios de KOReader (◁▒▒ ▷☓▒ ▒☓◁ ▒▒▷ y
-- «Extender») siguen como están. El menú del subrayado se ubica donde no tapa
-- el texto ni los tiradores.
--
-- Por qué así y no de otra manera:
--
-- * Nada de esto existe con la opción apagada: no hay funciones envueltas,
--   ni capa táctil, ni módulo de dibujo. Prendida y sin un subrayado abierto,
--   lo único que corre es una comparación por repintado de la página.
-- * Cero temporizadores. Todo responde a eventos del dedo, que KOReader ya
--   limita a 5 por segundo en tinta electrónica; además solo se recalcula si
--   el dedo cambió de palabra. Mientras se arrastra se refresca en «ui»
--   SOLO el pedazo que cambió (KOReader, al seleccionar, refresca la
--   pantalla entera). No «fast»/«a2»: son de un bit, y un subrayado gris se
--   veía blanco hasta soltar, como si el arrastre no subrayara nada.
-- * KOReader le manda cada gesto solo al widget de arriba. Con el menú
--   abierto, las zonas táctiles del lector no reciben nada; por eso los
--   tiradores escuchan con una capa invisible encima de todo, que toma SOLO
--   los toques que caen en un tirador y le pasa todo lo demás, sin cambios,
--   al widget de abajo.
-- * Al empezar a arrastrar el menú se cierra (se ve el texto entero) y al
--   soltar vuelve, recalculando su lugar.
-- * Se edita la MISMA tabla del subrayado: el identificador de sync
--   (`toto_sync_id`) sobrevive y Borges lo manda como cambio, no como borrado
--   más alta. Al soltar sale un único `AnnotationsModified {nuevo, antes}`,
--   igual que los botones de KOReader.
-- ============================================================

local HandleGeom = require("handlegeom")

local unpack = unpack or table.unpack -- luacheck: ignore

local HighlightHandles = {}
HighlightHandles.__index = HighlightHandles

HighlightHandles.VIEW_MODULE = "borges_highlight_handles"
local WRAPPED = { "showHighlightDialog", "onShowHighlightMenu", "_getDialogAnchor" }
-- Lo único que la capa reenvía: entrada de la persona. Show/CloseWidget y los
-- broadcast le llegan a cada widget por su cuenta; reenviarlos los duplicaría.
local INPUT_HANDLERS = { onGesture = true, onKeyPress = true, onKeyRepeat = true, onKeyRelease = true }
local RELEASES = { pan_release = true, hold_release = true, swipe = true, multiswipe = true, tap = true }

local function safeRequire(name)
    local ok, mod = pcall(require, name)
    if ok then return mod end
    return nil
end

local function defaultDeps()
    local Device = safeRequire("device")
    return {
        UIManager = require("ui/uimanager"),
        Event = require("ui/event"),
        Geom = require("ui/geometry"),
        Blitbuffer = require("ffi/blitbuffer"),
        Screen = Device and Device.screen,
        util = require("util"),
        logger = require("logger"),
        time = safeRequire("ui/time"),
        BD = safeRequire("ui/bidi"),
        Size = safeRequire("ui/size"),
        settings = rawget(_G, "G_reader_settings"),
    }
end

local function deepCopy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local out = {}
    seen[value] = out
    for k, v in pairs(value) do out[deepCopy(k, seen)] = deepCopy(v, seen) end
    return setmetatable(out, getmetatable(value))
end

--- ¿Este lector tiene todo lo que hace falta? Devuelve true o false + motivo.
function HighlightHandles.supported(ui)
    local rh = ui and ui.highlight
    local view = ui and ui.view
    local doc = ui and ui.document
    if not (rh and view and doc and ui.annotation) then return false, "not_reading" end
    for _, name in ipairs(WRAPPED) do
        if type(rh[name]) ~= "function" then return false, "missing_" .. name end
    end
    if type(view.registerViewModule) ~= "function" then return false, "missing_view_modules" end
    local needs
    if ui.rolling then
        needs = { "getWordFromPosition", "getScreenBoxesFromPositions", "compareXPointers",
            "getTextFromXPointers", "getScreenPositionFromXPointer", "getPageFromXPointer" }
    elseif ui.paging then
        needs = { "getWordFromPosition", "getTextFromPositions", "getPageBoxesFromPositions",
            "comparePositions" }
        if type(view.pageToScreenTransform) ~= "function" or type(view.screenToPageTransform) ~= "function" then
            return false, "missing_page_transform"
        end
        if type(rh.getExtendedHighlightPage) ~= "function" then return false, "missing_getExtendedHighlightPage" end
    else
        return false, "unknown_document"
    end
    for _, name in ipairs(needs) do
        if type(doc[name]) ~= "function" then return false, "missing_" .. name end
    end
    return true
end

function HighlightHandles:new(o)
    o = o or {}
    o.deps = o.deps or defaultDeps()
    setmetatable(o, self)
    return o
end

-- ------------------------------------------------------------
-- Utilidades

function HighlightHandles:_log(where, err)
    local logger = self.deps.logger
    if logger and logger.warn then logger.warn("Borges handles:", where, tostring(err)) end
end

--- Corre `fn` protegido. Un error acá nunca puede trabar el lector: se
-- registra y los tiradores se apagan para este subrayado.
function HighlightHandles:_safe(where, fn)
    local ok, err = pcall(fn)
    if not ok then
        self:_log(where, err)
        self.drag = nil
        pcall(self.deactivate, self)
    end
    return ok
end

function HighlightHandles:_screen()
    local S = self.deps.Screen
    return S:getWidth(), S:getHeight()
end

function HighlightHandles:_metrics()
    if self.metrics then return self.metrics end
    local S = self.deps.Screen
    local function scale(v)
        if S and S.scaleBySize then return S:scaleBySize(v) end
        return v
    end
    self.metrics = {
        bar_w = math.max(2, scale(2)),
        knob_r = math.max(6, scale(10)),
        hit_half = math.max(24, scale(28)),
    }
    return self.metrics
end

function HighlightHandles:_geom(r)
    if not r then return nil end
    local Geom = self.deps.Geom
    if Geom and Geom.new then return Geom:new{ x = r.x, y = r.y, w = r.w, h = r.h } end
    return r
end

function HighlightHandles:_dirty(mode, r)
    if not r then return end
    local sw, sh = self:_screen()
    r = HandleGeom.clip(r, sw, sh)
    if not r then return end
    self.deps.UIManager:setDirty(self.ui, mode, self:_geom(r))
end

function HighlightHandles:_mirrored()
    local BD = self.deps.BD
    if BD and BD.mirroredUILayout then
        local ok, value = pcall(BD.mirroredUILayout)
        return ok and value or false
    end
    return false
end

function HighlightHandles:_interval()
    local settings = self.deps.settings
    local rate = settings and settings.readSetting and settings:readSetting("hold_pan_rate")
    if not rate then
        local S = self.deps.Screen
        rate = (S and S.low_pan_rate) and 5.0 or 30.0
    end
    local time = self.deps.time
    if time and time.s and rate > 0 then return time.s(1 / rate) end
    return 0
end

function HighlightHandles:_isShown(widget)
    local UIManager = self.deps.UIManager
    if not widget then return false end
    if UIManager.isWidgetShown then return UIManager:isWidgetShown(widget) end
    for _, w in ipairs(UIManager._window_stack or {}) do
        if w.widget == widget then return true end
    end
    return false
end

-- ------------------------------------------------------------
-- Instalar y desinstalar

function HighlightHandles:install()
    if self.installed then return true end
    local ok, reason = HighlightHandles.supported(self.ui)
    if not ok then return false, reason end
    local rh = self.ui.highlight
    local ctl = self
    self.rh = rh
    self.saved = {}
    for _, name in ipairs(WRAPPED) do self.saved[name] = rawget(rh, name) end

    local orig_show = rh.showHighlightDialog
    local orig_menu = rh.onShowHighlightMenu
    local orig_anchor = rh._getDialogAnchor
    self.wrappers = {}

    self.wrappers.showHighlightDialog = function(this, index, ...)
        if not ctl.installed then return orig_show(this, index, ...) end
        local before = ctl:_stackSnapshot()
        local results = { orig_show(this, index, ...) }
        ctl:_safe("show", function()
            local item = this.ui.annotation.annotations[index]
            local dialog = ctl:_newWidget(before, "edit_highlight_dialog")
            ctl:_activate(dialog, { kind = "saved", item = item }, function()
                local i = ctl:_indexOf(item)
                if i then this:showHighlightDialog(i) end
            end)
        end)
        return unpack(results)
    end

    self.wrappers.onShowHighlightMenu = function(this, index, ...)
        if not ctl.installed then return orig_menu(this, index, ...) end
        local results = { orig_menu(this, index, ...) }
        ctl:_safe("menu", function()
            local dialog = this.highlight_dialog
            if index then
                local item = this.ui.annotation.annotations[index]
                ctl:_activate(dialog, { kind = "saved", item = item }, function()
                    local i = ctl:_indexOf(item)
                    if i then
                        this.selected_text = deepCopy(item)
                        this:onShowHighlightMenu(i)
                    end
                end)
            else
                ctl:_activate(dialog, { kind = "selection" }, function()
                    this:onShowHighlightMenu()
                end)
            end
        end)
        return unpack(results)
    end

    self.wrappers._getDialogAnchor = function(this, dialog, index, ...)
        if ctl.installed then
            local ok_anchor, anchor, pop_down = pcall(ctl._anchorFor, ctl, dialog, index)
            if ok_anchor and anchor then return anchor, pop_down end
            if not ok_anchor then ctl:_log("anchor", anchor) end
        end
        return orig_anchor(this, dialog, index, ...)
    end

    for name, fn in pairs(self.wrappers) do rh[name] = fn end
    self.view_module = self:_newViewModule()
    self.ui.view:registerViewModule(HighlightHandles.VIEW_MODULE, self.view_module)
    self.installed = true
    return true
end

function HighlightHandles:uninstall()
    if not self.installed then return end
    pcall(self.deactivate, self)
    self.installed = false
    local rh = self.rh
    if rh then
        for _, name in ipairs(WRAPPED) do
            -- Si otro plugin envolvió encima, no le sacamos lo suyo: nuestra
            -- envoltura queda pasando derecho (installed = false).
            if rawget(rh, name) == self.wrappers[name] then rh[name] = self.saved[name] end
        end
    end
    local view = self.ui and self.ui.view
    if view and view.view_modules and view.view_modules[HighlightHandles.VIEW_MODULE] == self.view_module then
        view.view_modules[HighlightHandles.VIEW_MODULE] = nil
    end
    self.view_module = nil
end

-- ------------------------------------------------------------
-- Qué diálogo, qué subrayado

function HighlightHandles:_stackSnapshot()
    local set = {}
    for _, w in ipairs(self.deps.UIManager._window_stack or {}) do set[w.widget] = true end
    return set
end

function HighlightHandles:_newWidget(before, name)
    local stack = self.deps.UIManager._window_stack or {}
    local fallback
    for i = #stack, 1, -1 do
        local w = stack[i].widget
        if not before[w] and w ~= self.overlay then
            if w.name == name then return w end
            fallback = fallback or w
        end
    end
    return fallback
end

function HighlightHandles:_indexOf(item)
    for i, it in ipairs(self.ui.annotation.annotations or {}) do
        if it == item then return i end
    end
    return nil
end

--- El estado que se edita: la anotación guardada o la selección en curso.
function HighlightHandles:_stateOf(target)
    if not target then return nil end
    if target.kind == "saved" then return target.item end
    return self.rh and self.rh.selected_text
end

function HighlightHandles:_state()
    return self:_stateOf(self.target)
end

function HighlightHandles:_usable(target)
    local st = self:_stateOf(target)
    if type(st) ~= "table" or not st.pos0 or not st.pos1 then return false end
    if target.kind == "saved" then
        if not st.drawer or st.text_edited then return false end
    else
        local rh = self.rh
        if rh.select_mode or not rh.hold_pos then return false end
    end
    if self.ui.rolling then
        return type(st.pos0) == "string" and type(st.pos1) == "string"
    end
    return type(st.pos0) == "table" and type(st.pos1) == "table" and st.pos0.page ~= nil and st.pos1.page ~= nil
end

function HighlightHandles:_activate(dialog, target, reopen)
    -- Un diálogo que ya no está (onShowHighlightMenu volvió sin crear uno y
    -- quedó el anterior) no recibe tiradores.
    if not dialog or not self:_isShown(dialog) then return end
    if not self:_usable(target) then
        if self.active then self:deactivate() end
        return
    end
    local previous = self.paint_rect
    self.dialog, self.target, self.reopen = dialog, target, reopen
    self.active = true
    self:_hookClose(dialog)
    self:_computeHandles()
    self:_showOverlay()
    self:_dirty("ui", HandleGeom.union(previous, self.paint_rect))
end

function HighlightHandles:_hookClose(dialog)
    if dialog.__borges_handles_hook then return end
    local ctl = self
    local orig = dialog.handleEvent
    dialog.__borges_handles_hook = true
    -- UIManager:close() le manda CloseWidget directo al diálogo; escucharlo en
    -- handleEvent no depende de que ningún hijo se lo quede.
    dialog.handleEvent = function(d, event, ...)
        local result = orig(d, event, ...)
        if event and event.handler == "onCloseWidget" then
            pcall(ctl._onDialogClosed, ctl, d)
        end
        return result
    end
end

function HighlightHandles:_onDialogClosed(dialog)
    if dialog ~= self.dialog or self.hiding then return end
    self:deactivate()
end

function HighlightHandles:deactivate()
    local dirty = self.paint_rect
    if self.drag and self.drag.touched then dirty = HandleGeom.union(dirty, self.drag.touched) end
    local was_active = self.active
    self.active = false
    self.target, self.dialog, self.reopen, self.drag = nil, nil, nil, nil
    self.handles, self.paint_rect = nil, nil
    self:_hideOverlay()
    if was_active then self:_dirty("ui", dirty) end
end

-- ------------------------------------------------------------
-- Dónde están las puntas

function HighlightHandles:_xpVisible(xp)
    local doc, view = self.ui.document, self.ui.view
    -- En modo página, «se ve» es «está en esta página»: la primera línea de la
    -- siguiente cae arriba del borde inferior y pasaría por visible.
    if view and view.view_mode == "page" and doc.isXPointerInCurrentPage then
        local ok, inside = pcall(doc.isXPointerInCurrentPage, doc, xp)
        if ok then return inside and true or false end
    end
    local _, sh = self:_screen()
    local ok, y = pcall(doc.getScreenPositionFromXPointer, doc, xp)
    return ok and type(y) == "number" and y >= 0 and y < sh
end

--- Primer y último punto (nativos) de un subrayado de PDF, en orden de lectura.
function HighlightHandles:_pagingOrdered(st)
    local p0, p1 = st.pos0, st.pos1
    if p0.page ~= p1.page then
        if p0.page > p1.page then return p1, p0 end
        return p0, p1
    end
    local order = self:_compareNative(p0, p1)
    if order == -1 then return p1, p0 end
    return p0, p1
end

--- Las cajas de una página de un subrayado de PDF, en coordenadas de página.
function HighlightHandles:_pageBoxes(st, page, first, last)
    local a, b = first, last
    if st.ext and st.ext[page] then
        a, b = st.ext[page].pos0, st.ext[page].pos1
    end
    if not (a and b) then return {} end
    local ok, boxes = pcall(self.ui.document.getPageBoxesFromPositions, self.ui.document, page, a, b)
    if ok and type(boxes) == "table" then return boxes end
    return {}
end

function HighlightHandles:_toScreen(page, box)
    local ok, r = pcall(self.ui.view.pageToScreenTransform, self.ui.view, page, box)
    if ok and r and r.w and r.h then return HandleGeom.rect(r.x, r.y, r.w, r.h) end
    return nil
end

function HighlightHandles:_visiblePages()
    local view = self.ui.view
    if view.getCurrentPageList then
        local ok, pages = pcall(view.getCurrentPageList, view)
        if ok and type(pages) == "table" and #pages > 0 then return pages end
    end
    local paging = self.ui.paging
    return { paging and paging.current_page }
end

--- Cajas de pantalla del rango entero que se ve.
function HighlightHandles:_screenBoxes(st)
    local sw, sh = self:_screen()
    local out = {}
    if not st or not st.pos0 or not st.pos1 then return out end
    if self.ui.rolling then
        local ok, boxes = pcall(self.ui.document.getScreenBoxesFromPositions, self.ui.document, st.pos0, st.pos1, true)
        for _, b in ipairs(HandleGeom.usableBoxes(ok and boxes or {})) do
            local r = HandleGeom.clip(b, sw, sh)
            if r then table.insert(out, r) end
        end
        return out
    end
    local first, last = self:_pagingOrdered(st)
    for _, page in ipairs(self:_visiblePages()) do
        if page and page >= first.page and page <= last.page then
            for _, b in ipairs(HandleGeom.usableBoxes(self:_pageBoxes(st, page, first, last))) do
                local r = self:_toScreen(page, b)
                r = r and HandleGeom.clip(r, sw, sh)
                if r then table.insert(out, r) end
            end
        end
    end
    return out
end

function HighlightHandles:_edgeBoxes(st)
    local sw, sh = self:_screen()
    if self.ui.rolling then
        local ok, raw = pcall(self.ui.document.getScreenBoxesFromPositions, self.ui.document, st.pos0, st.pos1, true)
        local boxes = HandleGeom.usableBoxes(ok and raw or {})
        if #boxes == 0 then return nil, nil end
        local s = self:_xpVisible(st.pos0) and boxes[1] or nil
        local e = self:_xpVisible(st.pos1) and boxes[#boxes] or nil
        if s and not HandleGeom.clip(s, sw, sh) then s = nil end
        if e and not HandleGeom.clip(e, sw, sh) then e = nil end
        return s, e
    end
    local first, last = self:_pagingOrdered(st)
    -- pageToScreenTransform no mira la página en modo de una página: una punta
    -- que está en otra página se dibujaría en un lugar falso.
    local visible = {}
    for _, page in ipairs(self:_visiblePages()) do if page then visible[page] = true end end
    local s, e
    if visible[first.page] then
        local sb = HandleGeom.usableBoxes(self:_pageBoxes(st, first.page, first, last))
        if #sb > 0 then s = self:_toScreen(first.page, sb[1]) end
    end
    if visible[last.page] then
        local eb = HandleGeom.usableBoxes(self:_pageBoxes(st, last.page, first, last))
        if #eb > 0 then e = self:_toScreen(last.page, eb[#eb]) end
    end
    if s and not HandleGeom.clip(s, sw, sh) then s = nil end
    if e and not HandleGeom.clip(e, sw, sh) then e = nil end
    return s, e
end

function HighlightHandles:_computeHandles()
    local st = self:_state()
    local sw, sh = self:_screen()
    local handles = {}
    if st then
        local s, e = self:_edgeBoxes(st)
        local m = self:_metrics()
        if s then handles.start = HandleGeom.layout("start", s, m, sw, sh) end
        if e then handles["end"] = HandleGeom.layout("end", e, m, sw, sh) end
    end
    if self.drag and handles[self.drag.side] then handles[self.drag.side].pressed = true end
    self.handles = handles
    self.paint_rect = HandleGeom.union(handles.start and handles.start.paint, handles["end"] and handles["end"].paint)
end

-- ------------------------------------------------------------
-- El menú no tapa el texto

function HighlightHandles:_anchorFor(dialog, index)
    local st
    if index then
        st = self.ui.annotation.annotations[index]
    elseif self.rh then
        st = self.rh.selected_text
    end
    if not st then return nil end
    local boxes = self:_screenBoxes(st)
    if #boxes == 0 then return nil end
    local keep_out, critical = {}, {}
    for _, b in ipairs(boxes) do table.insert(keep_out, b) end
    table.insert(critical, boxes[1])
    table.insert(critical, boxes[#boxes])
    if self.active and self.handles and self:_state() == st then
        for _, h in pairs(self.handles) do
            table.insert(keep_out, h.hit)
            table.insert(critical, h.hit)
        end
    end
    local size
    if dialog and dialog.getContentSize then
        local ok, s = pcall(dialog.getContentSize, dialog)
        if ok then size = s end
    end
    size = size or (dialog and dialog.dimen)
    if not size or not size.h then return nil end
    local sw, sh = self:_screen()
    local Size = self.deps.Size
    local pad = (Size and Size.padding and Size.padding.small) or 2
    local anchor, pop_down = HandleGeom.dialogPlacement{
        screen_w = sw, screen_h = sh,
        dialog_w = size.w or sw, dialog_h = size.h,
        keep_out = keep_out, critical = critical, padding = pad,
    }
    return anchor, pop_down
end

-- ------------------------------------------------------------
-- La capa táctil

function HighlightHandles:_showOverlay()
    local UIManager = self.deps.UIManager
    if not self.overlay then
        local ctl = self
        local sw, sh = self:_screen()
        self.overlay = {
            name = "borges_highlight_handles",
            invisible = true,
            modal = true,
            dimen = self:_geom(HandleGeom.rect(0, 0, sw, sh)),
            paintTo = function() end,
            getSize = function(this) return this.dimen end,
            handleEvent = function(this, event)
                if not (event and INPUT_HANDLERS[event.handler]) then return false end
                local was_dragging = ctl.drag ~= nil
                local ok, consumed = pcall(ctl._handleInput, ctl, event)
                if not ok then
                    ctl:_log("input", consumed)
                    -- En medio de un arrastre, el resto del gesto sigue siendo
                    -- nuestro: soltarlo debajo pasaría la página o borraría
                    -- la selección.
                    local d = ctl.drag
                    ctl.drag = nil
                    if d and d.changed then pcall(ctl._commit, ctl, d) end
                    if was_dragging then
                        ctl.swallow_until_release = true
                        pcall(ctl._dirty, ctl, "ui", d and d.touched)
                        return true
                    end
                    consumed = false
                end
                if consumed then return true end
                -- Si el diálogo ya no está (lo cerró algo que no avisó), la
                -- capa se retira sola después de entregar este evento.
                local stale = not ctl.drag and not (ctl.dialog and ctl:_isShown(ctl.dialog))
                local forwarded = ctl:_forward(this, event)
                if stale then pcall(ctl.deactivate, ctl) end
                return forwarded
            end,
        }
    end
    -- Volver a ponerla arriba de todo (el diálogo se acaba de abrir).
    if self:_isShown(self.overlay) then UIManager:close(self.overlay) end
    UIManager:show(self.overlay)
end

function HighlightHandles:_hideOverlay()
    if self.overlay and self:_isShown(self.overlay) then
        self.deps.UIManager:close(self.overlay)
    end
end

--- Le pasa el evento a lo que hay debajo de la capa, con la misma regla que
-- UIManager:sendEvent (el primero que no es aviso, sus widgets activos y los
-- que piden escuchar siempre). Siempre devuelve true: el reparto ya se hizo y
-- UIManager no tiene que repetirlo.
function HighlightHandles:_forward(overlay, event)
    local stack = self.deps.UIManager._window_stack or {}
    local idx
    for i = #stack, 1, -1 do
        if stack[i].widget == overlay then idx = i break end
    end
    if not idx then return false end
    local checked = { [overlay] = true }
    for i = #stack, idx + 1, -1 do checked[stack[i].widget] = true end
    for i = idx - 1, 1, -1 do
        local w = stack[i] and stack[i].widget
        if w and not checked[w] then
            checked[w] = true
            if w.toast then
                w:handleEvent(event)
            else
                if w:handleEvent(event) then return true end
                for _, aw in ipairs(w.active_widgets or {}) do
                    if aw:handleEvent(event) then return true end
                end
                break
            end
        end
    end
    local i = idx - 1
    while i > 0 do
        local entry = stack[i]
        local w = entry and entry.widget
        if w and not checked[w] then
            checked[w] = true
            for _, aw in ipairs(w.active_widgets or {}) do
                if aw:handleEvent(event) then return true end
            end
            if w.is_always_active and w:handleEvent(event) then return true end
        end
        i = i - 1
    end
    return true
end

--- true si el evento era de un tirador.
function HighlightHandles:_handleInput(event)
    if self.swallow_until_release then
        -- Después de un error a mitad de arrastre: se come el resto de ese
        -- gesto y se suelta con el próximo toque.
        local ges = event.handler == "onGesture" and event.args and event.args[1]
        local kind = type(ges) == "table" and ges.ges or nil
        if kind == "touch" then
            self.swallow_until_release = nil
        else
            if RELEASES[kind] then self.swallow_until_release = nil end
            return true
        end
    end
    if not self.active then return false end
    if event.handler ~= "onGesture" then
        -- Una tecla en medio del arrastre no pasa la página debajo del dedo.
        return self.drag ~= nil
    end
    local ges = event.args and event.args[1]
    if type(ges) ~= "table" or not ges.pos then return self.drag ~= nil end
    local kind = ges.ges
    if not self.drag then
        if kind == "touch" then
            if self:_touchesDialog(ges.pos) then return false end
            local h = HandleGeom.pick(ges.pos, self.handles)
            if h then
                self:_grab(h, ges)
                return true
            end
        end
        return false
    end
    if kind == "pan" or kind == "hold_pan" then
        self:_move(ges.pos, ges.time, false)
    elseif kind == "hold" or kind == "touch" then
        -- Mantener quieto el dedo sobre el tirador no empieza otra selección.
        return true
    elseif RELEASES[kind] then
        -- swipe trae en `pos` el punto donde EMPEZÓ; donde terminó va en end_pos.
        -- Un tap es el dedo que no se movió: no hay punto nuevo.
        local final = kind ~= "tap" and (ges.end_pos or ges.pos) or nil
        self:_finish(final)
    else
        -- Dos dedos u otro gesto raro: se suelta donde estaba.
        self:_finish(nil)
    end
    return true
end

function HighlightHandles:_touchesDialog(pos)
    local d = self.dialog
    if not d or not self:_isShown(d) then return false end
    local r = (d.movable and d.movable.dimen) or d.dimen
    return r ~= nil and r.w ~= nil and HandleGeom.contains(r, pos)
end

-- ------------------------------------------------------------
-- Arrastrar

function HighlightHandles:_grab(h, ges)
    local sw, sh = self:_screen()
    local st = self:_state()
    local drag = {
        side = h.side,
        offset = { x = h.anchor.x - ges.pos.x, y = h.anchor.y - ges.pos.y },
        moved = false,
        changed = false,
        before = deepCopy(st),
        touched = self.paint_rect,
        limiter = HandleGeom.newRateLimiter(self:_interval()),
        guard = HandleGeom.newCornerGuard(ges.pos, sw, sh, 1 / 8, self:_mirrored()),
        last_pos = ges.pos,
    }
    if self.ui.paging then
        local first, last = self:_pagingOrdered(st)
        drag.fixed = h.side == "start" and last or first
    end
    self.drag = drag
    -- Respuesta al apoyar el dedo: el círculo agarrado se ve distinto.
    self:_computeHandles()
    self:_dirty("ui", h.paint)
end

function HighlightHandles:_hideDialog()
    local d = self.dialog
    if d and self:_isShown(d) then
        -- ButtonDialog cierra con «flashui» (destello). Este diálogo no se
        -- vuelve a usar (al soltar se abre uno nuevo), así que su cierre
        -- refresca en «ui» sin destello.
        local area = (d.movable and d.movable.dimen) or d.dimen
        if area and area.w then
            local r = HandleGeom.rect(area.x, area.y, area.w, area.h)
            d.onCloseWidget = function()
                self:_dirty("ui", r)
            end
            if self.drag then self.drag.touched = HandleGeom.union(self.drag.touched, r) end
        end
        self.hiding = true
        local ok, err = pcall(self.deps.UIManager.close, self.deps.UIManager, d)
        self.hiding = false
        if not ok then self:_log("hide", err) end
    end
end

function HighlightHandles:_move(pos, now, final)
    local d = self.drag
    if not d then return end
    d.last_pos = pos
    if not final and not d.limiter:allow(now) then
        d.pending = pos
        return
    end
    d.pending = nil
    local sw, sh = self:_screen()
    local turned = false
    local dir = d.guard:update(pos)
    if dir then turned = self:_turnPage(dir) end
    local target = HandleGeom.targetPoint(pos, d.offset, sw, sh)
    local changed = self:_moveBoundary(d.side, target)
    if not changed and not turned then return end
    -- El menú se va recién cuando algo cambia: mantener el dedo quieto sobre
    -- el tirador y soltarlo no lo hace parpadear.
    if not d.moved then
        d.moved = true
        self:_hideDialog()
    end
    local old_paint = self.paint_rect
    self:_computeHandles()
    local dirty = HandleGeom.unionAll({ old_paint, self.paint_rect, changed })
    d.touched = HandleGeom.union(d.touched, dirty)
    -- Si se pasó la página, KOReader ya refresca la pantalla entera.
    -- «ui» y no «fast»: el subrayado gris tiene que verse mientras crece.
    if not turned then self:_dirty("ui", dirty) end
end

function HighlightHandles:_turnPage(dir)
    local ok, err = pcall(self.ui.handleEvent, self.ui, self.deps.Event:new("GotoViewRel", dir))
    if not ok then
        self:_log("turn", err)
        return false
    end
    -- Las cajas de la página anterior ya no sirven: lo pintado cambió entero.
    local sw, sh = self:_screen()
    if self.drag then self.drag.touched = HandleGeom.rect(0, 0, sw, sh) end
    return true
end

--- Mueve una punta al punto `target`. Devuelve el rectángulo que cambió, o nil.
function HighlightHandles:_moveBoundary(side, target)
    if self.ui.rolling then return self:_moveRolling(side, target) end
    return self:_movePaging(side, target)
end

function HighlightHandles:_moveRolling(side, target)
    local doc = self.ui.document
    local word = doc:getWordFromPosition(target, true)
    if not (word and word.pos0 and word.pos1) then return nil end
    local st = self:_state()
    local old0, old1 = st.pos0, st.pos1
    local new0, new1 = old0, old1
    if side == "start" then new0 = word.pos0 else new1 = word.pos1 end
    if new0 == old0 and new1 == old1 then return nil end
    -- Las puntas no se cruzan: el subrayado conserva al menos una palabra.
    local order = doc:compareXPointers(new0, new1)
    if not order or order <= 0 then return nil end
    local a, b
    if side == "start" then a, b = old0, new0 else a, b = old1, new1 end
    if doc:compareXPointers(a, b) == -1 then a, b = b, a end
    local sw, sh = self:_screen()
    local changed = HandleGeom.unionAll(HandleGeom.usableBoxes(doc:getScreenBoxesFromPositions(a, b, true)))
    changed = changed and HandleGeom.clip(HandleGeom.expand(changed, 2), sw, sh)

    if self.target.kind == "saved" then
        local prev = { drawer = st.drawer, pos0 = old0, pos1 = old1, page = old0 }
        st.pos0, st.pos1, st.page = new0, new1, new0
        self:_resetBoxes({ prev, st })
    else
        st.pos0, st.pos1 = new0, new1
        -- true: crengine dibuja la selección nueva.
        st.text = doc:getTextFromXPointers(new0, new1, true)
        st.sboxes = doc:getScreenBoxesFromPositions(new0, new1, true)
        self.rh.is_word_selection = false
    end
    self.drag.changed = true
    return changed
end

function HighlightHandles:_resetBoxes(items)
    local view = self.ui.view
    if view.resetHighlightBoxesCache then
        local ok = pcall(view.resetHighlightBoxesCache, view, items)
        if ok then return end
    end
    if view.highlight then view.highlight.page_boxes = {} end
end

--- Corre `fn` con el documento en posiciones nativas (sin reflujo), como
-- hace ReaderHighlight:extendSelection.
function HighlightHandles:_native(fn)
    local doc = self.ui.document
    local conf = doc.configurable
    local wrap = conf and conf.text_wrap
    if conf then conf.text_wrap = 0 end
    local ok, a, b = pcall(fn)
    if conf then conf.text_wrap = wrap end
    if not ok then error(a, 0) end
    return a, b
end

function HighlightHandles:_compareNative(a, b)
    local doc = self.ui.document
    return self:_native(function() return doc:comparePositions(a, b) end)
end

--- Punto nativo (centro de la palabra bajo el dedo) o nil si ahí no hay texto.
function HighlightHandles:_nativePoint(page_pos)
    local doc = self.ui.document
    local word = doc:getWordFromPosition(page_pos)
    local box = word and word.pbox
    if not (box and box.x and box.w and word.word and word.word ~= "") then return nil end
    return {
        x = box.x + box.w / 2,
        y = box.y + box.h / 2,
        page = page_pos.page,
        zoom = page_pos.zoom,
        rotation = page_pos.rotation,
    }
end

--- Rango de PDF entre dos puntos nativos ordenados: una página o varias.
function HighlightHandles:_buildPaging(a, b)
    local doc, rh = self.ui.document, self.rh
    return self:_native(function()
        if a.page == b.page then
            local tb = doc:getTextFromPositions(a, b)
            if not (tb and tb.pboxes) then return nil end
            return { pos0 = a, pos1 = b, text = tb.text, pboxes = tb.pboxes }
        end
        local text, ext = "", {}
        for page = a.page, b.page do
            local it = rh:getExtendedHighlightPage(a, b, page)
            text = text .. (it.text or "")
            ext[page] = { pos0 = it.pos0, pos1 = it.pos1, pboxes = it.pboxes }
        end
        return { pos0 = a, pos1 = b, text = text, ext = ext }
    end)
end

function HighlightHandles:_movePaging(side, target)
    local d = self.drag
    local view = self.ui.view
    local pp = view:screenToPageTransform(target)
    if not (pp and pp.page) then return nil end
    local native = self:_nativePoint(pp)
    if not native then return nil end
    local key = native.page .. ":" .. native.x .. ":" .. native.y
    if key == d.last_key then return nil end
    d.last_key = key
    local fixed = d.fixed
    local a, b
    if side == "start" then a, b = native, fixed else a, b = fixed, native end
    local order = self:_compareNative(a, b)
    if not order or order < 0 then return nil end
    local built = self:_buildPaging(a, b)
    if not built then return nil end
    local st = self:_state()
    local old_rect = HandleGeom.unionAll(self:_screenBoxes(st))
    if self.target.kind == "saved" then
        local prev = { drawer = st.drawer, pos0 = st.pos0, pos1 = st.pos1, page = st.page }
        st.pos0, st.pos1, st.text = built.pos0, built.pos1, built.text
        st.pboxes, st.ext, st.page = built.pboxes, built.ext, built.pos0.page
        self:_resetBoxes({ prev, st })
    else
        st.pos0, st.pos1, st.text = built.pos0, built.pos1, built.text
        st.pboxes, st.ext = built.pboxes, built.ext
        st.sboxes = built.pboxes
        self:_drawTempPaging(st)
        self.rh.is_word_selection = false
    end
    d.changed = true
    local new_rect = HandleGeom.unionAll(self:_screenBoxes(st))
    return HandleGeom.union(old_rect, new_rect)
end

--- La selección de un PDF se dibuja como «temporal», página por página.
function HighlightHandles:_drawTempPaging(st)
    local view = self.ui.view
    if not view.highlight then return end
    view.highlight.temp = {}
    local first, last = self:_pagingOrdered(st)
    for _, page in ipairs(self:_visiblePages()) do
        if page and page >= first.page and page <= last.page then
            view.highlight.temp[page] = self:_pageBoxes(st, page, first, last)
        end
    end
end

function HighlightHandles:_finish(final_pos)
    local d = self.drag
    if not d then return end
    local last = final_pos or d.pending
    if last then self:_move(last, nil, true) end
    self.drag = nil
    if d.changed then self:_commit(d) end
    self:_computeHandles()
    local dirty = HandleGeom.union(d.touched, self.paint_rect)
    self:_dirty("ui", dirty)
    if d.moved and self.reopen and self.active then
        local reopen = self.reopen
        reopen()
    end
end

--- Al soltar: completar los campos que KOReader guarda y avisar una vez.
function HighlightHandles:_commit(d)
    if not (self.target and self.target.kind == "saved") then return end
    local ui, doc, rh = self.ui, self.ui.document, self.rh
    local util = self.deps.util
    local item = self.target.item
    local clean = (util and util.cleanupSelectedText) or function(s) return s end
    -- Cada campo por separado: si uno falla, los demás igual se completan y
    -- el aviso sale siempre (si no, el sync no se entera del cambio).
    local function try(where, fn)
        local ok, err = pcall(fn)
        if not ok then self:_log("commit " .. where, err) end
    end
    if ui.rolling then
        item.page = item.pos0
        try("text", function() item.text = clean(doc:getTextFromXPointers(item.pos0, item.pos1)) end)
        try("pageno", function() item.pageno = doc:getPageFromXPointer(item.pos0) end)
        try("chapter", function()
            if rh.getHighlightChapter then
                item.chapter = rh:getHighlightChapter(item.pos0)
            elseif ui.toc then
                item.chapter = ui.toc:getTocTitleByPage(item.pos0)
            end
        end)
        if doc.getEPubCFIRangeFromXPointers then
            try("epubcfi", function() item.epubcfi = doc:getEPubCFIRangeFromXPointers(item.pos0, item.pos1) end)
        end
    else
        item.page = item.pos0.page
        item.pageno = item.page
        try("text", function() item.text = clean(item.text or "") end)
        try("chapter", function()
            if rh.getHighlightChapter then
                item.chapter = rh:getHighlightChapter(item.page)
            elseif ui.toc then
                item.chapter = ui.toc:getTocTitleByPage(item.page)
            end
        end)
    end
    if ui.annotation.getPageRef then
        try("pageref", function() item.pageref = ui.annotation:getPageRef(item.page, item.pageno) end)
    end
    if rh.writePdfAnnotation then
        try("pdf", function()
            rh:writePdfAnnotation("delete", d.before)
            rh:writePdfAnnotation("save", item)
        end)
    end
    try("event", function()
        ui:handleEvent(self.deps.Event:new("AnnotationsModified", { item, d.before }))
    end)
    -- Si el principio pasó a otro subrayado, la lista tiene que seguir en
    -- orden: ReaderView deja de dibujar al primer subrayado fuera de página.
    -- Ordenar cambia los índices, así que la caché de cajas se tira entera.
    if ui.annotation.updateAnnotations then
        try("sort", function()
            ui.annotation:updateAnnotations(nil, true)
            self:_resetBoxes(nil)
        end)
    end
end

-- ------------------------------------------------------------
-- Dibujo

function HighlightHandles:_newViewModule()
    local ctl = self
    return {
        paintTo = function(_, bb, x, y)
            if not ctl.active or not ctl.handles then return end
            for _, h in pairs(ctl.handles) do
                local ok, err = pcall(ctl._paintHandle, ctl, bb, x or 0, y or 0, h)
                if not ok then ctl:_log("paint", err) end
            end
        end,
    }
end

function HighlightHandles:_paintHandle(bb, x, y, h)
    local BB = self.deps.Blitbuffer
    local black, white = BB.COLOR_BLACK, BB.COLOR_WHITE
    local bar, k = h.bar, h.knob
    bb:paintRect(x + bar.x, y + bar.y, bar.w, bar.h, black)
    local cx, cy, r = x + k.cx, y + k.cy, k.r
    -- Anillo blanco: el círculo se distingue sobre un subrayado oscuro.
    local ok = pcall(bb.paintCircle, bb, cx, cy, r + 2, white)
    if ok then
        bb:paintCircle(cx, cy, r, black)
        if h.pressed then bb:paintCircle(cx, cy, math.max(2, math.floor(r * 0.45)), white) end
    else
        bb:paintRect(cx - r, cy - r, 2 * r, 2 * r, black)
        if h.pressed then
            local q = math.max(2, math.floor(r * 0.45))
            bb:paintRect(cx - q, cy - q, 2 * q, 2 * q, white)
        end
    end
end

return HighlightHandles
