-- ============================================================
-- C07 · El menú
--
-- El menú anterior era una lista plana de veinticinco entradas que mezclaba
-- siete maneras de sincronizar, el identificador interno del lector, el
-- cursor del protocolo, tres interruptores de automatismo y exportaciones a
-- Dropbox que no son parte del servicio. Para usarlo había que saber cómo
-- estaba hecho el plugin por dentro.
--
-- Acá el menú tiene cinco entradas y una sola acción principal:
--
--   Cuenta            quién sos
--   Sincronizar ahora la acción
--   Biblioteca        los libros y dónde ibas
--   Estado y ayuda    qué pasó y a quién preguntarle
--   Avanzado          lo que casi nadie necesita, intacto
--
-- Todo lo que había sigue existiendo: nada de lo que protege datos se sacó,
-- se movió a Avanzado o se fusionó dentro de la acción única. El mapa
-- completo, ítem por ítem, está en docs/koreader-plugin-v2.md.
--
-- El árbol se arma acá y no en main.lua para poder revisarlo en las pruebas
-- sin levantar KOReader: entra el plugin, sale una tabla.
--
-- C31 · Ninguna pregunta del menú puede tirar abajo KOReader. Las etiquetas,
-- los habilitados y los tildes se calculan cuando KOReader dibuja el submenú;
-- un error de Lua ahí no se atrapa en ningún lado y, en Android, reinicia la
-- aplicación entera. Por eso cada función que el árbol le entrega a KOReader
-- corre protegida: si falla, devuelve un valor de respaldo (la etiqueta fija,
-- apagado, sin tilde) y le pasa el rastro al plugin para que lo muestre y lo
-- registre. El menú sigue abriéndose y la persona puede llegar a «Reportar un
-- problema».
--
-- Y el separador va como bandera del ítem anterior (`separator = true`), que
-- es lo que KOReader espera: un `{ separator = true }` suelto se dibuja como
-- una fila vacía que se puede tocar.
-- ============================================================

local MenuTree = {}

--- Los cinco grupos, en orden. Las pruebas leen esta lista.
MenuTree.SECTIONS = { "cuenta", "sincronizar", "biblioteca", "estado", "avanzado" }

--- Vocabulario que el recorrido normal no puede usar. Si una de estas palabras
-- aparece fuera de Avanzado es que volvimos a pedirle al lector que entienda
-- el protocolo para poder sincronizar.
MenuTree.INTERNAL_WORDS = {
    "push", "pull", " v2", "sync v", " api", "api ", "endpoint",
    "cursor", "outbox", "inbox", "dropbox",
}

local function identity(value) return value end

local function defaultTemplate(pattern, ...)
    local values = { ... }
    return (tostring(pattern):gsub("%%(%d)", function(index)
        return tostring(values[tonumber(index)])
    end))
end

local function describeError(err)
    if type(err) == "table" then
        local parts = {}
        for key, value in pairs(err) do
            table.insert(parts, tostring(key) .. "=" .. tostring(value))
        end
        table.sort(parts)
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    return tostring(err)
end

--- Envuelve una función del árbol para que un error no salga de ella.
-- @param plugin table quien recibe el reporte (si sabe recibirlo)
-- @param what string nombre estable del punto que falló, para el reporte
-- @param fn function la pregunta al plugin
-- @param fallback lo que se devuelve si la pregunta falla
function MenuTree.guard(plugin, what, fn, fallback)
    return function()
        local ok, value = xpcall(fn, function(err)
            return describeError(err) .. "\n" .. debug.traceback("", 2)
        end)
        if ok then return value end
        if type(plugin.reportMenuError) == "function" then
            pcall(plugin.reportMenuError, plugin, what, value)
        end
        return fallback
    end
end

--- @param plugin table el plugin (o un doble de pruebas con la misma interfaz)
-- @param deps table {gettext, template}
function MenuTree.build(plugin, deps)
    deps = deps or {}
    local _ = deps.gettext or identity
    local T = deps.template or defaultTemplate

    -- Los cuatro tipos de pregunta, cada uno con su respaldo: una etiqueta
    -- fija, apagado, sin tilde, escondido. Un callback roto no devuelve nada.
    local function label(what, fallback, fn)
        return MenuTree.guard(plugin, what .. ".text", fn, fallback)
    end
    local function enabled(what, fn)
        return MenuTree.guard(plugin, what .. ".enabled", function() return fn() == true end, false)
    end
    local function checked(what, fn)
        return MenuTree.guard(plugin, what .. ".checked", function() return fn() == true end, false)
    end
    local function shown(what, fn)
        return MenuTree.guard(plugin, what .. ".show", function() return fn() == true end, false)
    end
    local function action(what, fn)
        return MenuTree.guard(plugin, what .. ".callback", fn, nil)
    end

    local function account()
        return {
            {
                text_func = label("cuenta.pair", _("Pair with a code"), function()
                    return plugin:getPairingLabel()
                end),
                keep_menu_open = true,
                enabled_func = enabled("cuenta.pair", function() return plugin:canPair() end),
                callback = action("cuenta.pair", function() plugin:startOrResumePairing() end),
            },
            {
                text_func = label("cuenta.connection", _("Sign in"), function()
                    return plugin:getConnectionLabel()
                end),
                keep_menu_open = true,
                callback = action("cuenta.connection", function() plugin:promptDeviceLogin() end),
            },
            {
                text = _("Sign out of this reader"),
                keep_menu_open = true,
                enabled_func = enabled("cuenta.signout", function() return plugin:hasCredential() end),
                callback = action("cuenta.signout", function() plugin:confirmSignOut() end),
            },
        }
    end

    local function library()
        return {
            {
                text = _("Download books from my library"),
                keep_menu_open = true,
                enabled_func = enabled("biblioteca.download", function() return plugin:hasAccountAccess() end),
                callback = action("biblioteca.download", function() plugin:showLibraryDownloadDialog() end),
            },
            {
                text_func = label("biblioteca.folder", _("Choose where to save books"), function()
                    return T(_("Save books to: %1"), plugin:getLibraryDownloadDir())
                end),
                keep_menu_open = true,
                callback = action("biblioteca.folder", function() plugin:configureLibraryDownloadDir() end),
                separator = true,
            },
            {
                -- Fusiona "Jump to latest server progress" y "Jump to other
                -- device progress": el lector no tiene por qué elegir entre
                -- dos formas de traer la misma posición.
                text = _("Continue where you left off on another device"),
                keep_menu_open = true,
                enabled_func = enabled("biblioteca.jump", function() return plugin:canJumpToRemotePosition() end),
                callback = action("biblioteca.jump", function() plugin:confirmRemotePositionJump() end),
            },
            {
                text_func = label("biblioteca.undo", _("Go back to where you were"), function()
                    return plugin:getUndoJumpLabel()
                end),
                keep_menu_open = true,
                enabled_func = enabled("biblioteca.undo", function() return plugin:canUndoPositionJump() end),
                callback = action("biblioteca.undo", function() plugin:undoPositionJump() end),
                separator = true,
            },
            {
                -- Solo con un libro abierto: el índice es el de ese libro.
                text = _("Time per chapter"),
                help_text = _("How long each chapter of this book took you, from KOReader's own reading statistics, next to the time KOReader estimated when you started it. Works without Wi-Fi."),
                keep_menu_open = true,
                show_func = shown("biblioteca.chapters", function() return plugin:hasOpenBook() end),
                callback = action("biblioteca.chapters", function() plugin:showChapterTimes() end),
            },
            {
                -- Borges Home, la pantalla de inicio, es un plugin aparte
                -- (borgeshome.koplugin). Igual que Funes: la entrada sólo
                -- aparece mientras no esté instalada (y, recién instalada,
                -- para pedir el reinicio).
                text_func = label("biblioteca.home", _("Install Borges Home"), function()
                    return plugin:getHomeEntryLabel()
                end),
                help_text = _("Borges Home is a home screen for your reader: the book you are reading, your reading diary and the battery, from what is already on the device. It never uses Wi-Fi for that. It is a separate plugin; Borges downloads it from your server, checks every file and asks you to restart KOReader. After that it updates itself."),
                keep_menu_open = true,
                show_func = shown("biblioteca.home", function() return plugin:hasHomeEntry() end),
                enabled_func = enabled("biblioteca.home", function() return plugin:hasAccountAccess() end),
                callback = action("biblioteca.home", function() plugin:installHome() end),
            },
            {
                -- Funes, el X-Ray sin spoilers, es un plugin aparte. Esta
                -- entrada sólo aparece mientras no esté instalado (y, recién
                -- instalado, para pedir el reinicio). Quien no la toca no
                -- tiene nada nuevo corriendo: la pregunta es un archivo leído
                -- al abrir el menú.
                text_func = label("biblioteca.funes", _("Install Funes (who is who, without spoilers)"), function()
                    return plugin:getFunesEntryLabel()
                end),
                help_text = _("Funes shows who is who in the book you are reading, only up to where you have read: characters, places, terms and what happened before. It is a separate plugin; Borges downloads it from your server, checks every file and asks you to restart KOReader. After that it updates itself."),
                keep_menu_open = true,
                show_func = shown("biblioteca.funes", function() return plugin:hasFunesEntry() end),
                enabled_func = enabled("biblioteca.funes", function() return plugin:hasAccountAccess() end),
                callback = action("biblioteca.funes", function() plugin:installFunes() end),
            },
        }
    end

    local function status()
        return {
            {
                text_func = label("estado.summary", _("Status: unavailable"), function()
                    return plugin:getSyncSummaryLabel()
                end),
                keep_menu_open = true,
                callback = action("estado.summary", function() plugin:showSyncStatusDetail() end),
            },
            {
                -- El único ajuste simple que queda. Gobierna los automatismos
                -- que antes eran tres interruptores separados.
                text = _("Sync automatically"),
                checked_func = checked("estado.autosync", function() return plugin:isAutoSyncEnabled() end),
                callback = action("estado.autosync", function() plugin:toggleAutoSync() end),
                separator = true,
            },
            {
                -- C13 · Reportar vive en «Estado y ayuda», al lado de lo que
                -- pasó, y no escondido en Avanzado: quien necesita avisar de un
                -- problema viene de mirar el estado, no de configurar nada.
                text = _("Report a problem"),
                keep_menu_open = true,
                callback = action("estado.report", function() plugin:showSupportHelp() end),
            },
            {
                text = _("Send technical failures automatically (no books or highlights)"),
                checked_func = checked("estado.diagnostics", function()
                    return plugin.diagnostics ~= nil and plugin.diagnostics:isEnabled()
                end),
                callback = action("estado.diagnostics", function() plugin:toggleDiagnostics() end),
            },
            {
                text = _("Help and details of this reader"),
                keep_menu_open = true,
                callback = action("estado.about", function() plugin:showAbout() end),
            },
        }
    end

    local function advanced()
        return {
            {
                text_func = label("avanzado.device", _("Name of this reader"), function()
                    return plugin:getDeviceIdLabel()
                end),
                keep_menu_open = true,
                callback = action("avanzado.device", function() plugin:configureDeviceId() end),
            },
            {
                text_func = label("avanzado.server", _("Server"), function()
                    return plugin:getServerLabel()
                end),
                keep_menu_open = true,
                callback = action("avanzado.server", function() plugin:configureWebUrl() end),
                separator = true,
            },
            {
                -- Solo donde se puede (Kobo). Apagado por defecto.
                text_func = label("avanzado.wifi", _("Turn Wi-Fi off after syncing (saves battery)"), function()
                    return plugin:getWifiOnlyToSyncLabel()
                end),
                help_text = _("Borges turns Wi-Fi on when you wake the reader to check your last reading. With this on, it connects in the background without any notice, turns Wi-Fi off again as soon as syncing is done so the reader can rest between pages, and turns it on for a moment when you put the reader to sleep to upload your reading. The network has to be one the reader itself remembers. Wi-Fi you turn on yourself is never touched."),
                show_func = shown("avanzado.wifi", function() return plugin:canCloseWifiAfterSync() end),
                checked_func = checked("avanzado.wifi", function() return plugin:isWifiOnlyToSyncEnabled() end),
                callback = action("avanzado.wifi", function() plugin:toggleWifiOnlyToSync() end),
                separator = true,
            },
            {
                -- Tiradores de subrayado · apagado por defecto.
                text = _("Adjust highlights by dragging their ends"),
                help_text = _("When on, a highlight you are making or editing shows a handle at its start and another at its end. Drag a handle to move that end word by word, also to another line. To keep going on the next page, drag it into the bottom right corner; the top left corner goes back. The highlight menu moves out of the way so it does not cover the text. KOReader's own adjust buttons stay as they are. Handles only react while you touch them: nothing runs in the background."),
                keep_menu_open = true,
                checked_func = checked("avanzado.handles", function() return plugin:isHighlightHandlesEnabled() end),
                callback = action("avanzado.handles", function() plugin:toggleHighlightHandles() end),
                separator = true,
            },
            {
                -- F1 · prendido por defecto.
                text = _("Measure reading in words"),
                help_text = _("Borges notes which part of the text each screen showed and for how long, to work out your real reading speed and time left. It saves counts and positions, never the text. Nothing is sent until the next sync."),
                keep_menu_open = true,
                checked_func = checked("avanzado.words", function() return plugin:isReadingSpansEnabled() end),
                callback = action("avanzado.words", function() plugin:toggleReadingSpans() end),
            },
            {
                -- F2 · las tres capturas, prendidas por defecto.
                text = _("Record how each page was reached"),
                help_text = _("Borges notes whether each screen came from turning the page, the table of contents, a search, a link or going back, to tell reading apart from jumping around. Never the text."),
                keep_menu_open = true,
                checked_func = checked("avanzado.cause", function() return plugin:isNavCauseEnabled() end),
                callback = action("avanzado.cause", function() plugin:toggleNavCause() end),
            },
            {
                text = _("Record reading pauses and how the reader went to sleep"),
                help_text = _("Borges notes when you last touched the screen before the reader went to sleep, and whether it was the button, the cover or inactivity, so a forgotten reader does not count as reading time."),
                keep_menu_open = true,
                checked_func = checked("avanzado.pauses", function() return plugin:isAttentionEnabled() end),
                callback = action("avanzado.pauses", function() plugin:toggleAttentionCapture() end),
            },
            {
                text = _("Record reading conditions (light, battery, font)"),
                help_text = _("When the book opens, closes, sleeps or wakes, Borges notes the battery level, charging, the light, night mode, the orientation, the font and whether Wi-Fi was on. Nothing is sent until the next sync."),
                keep_menu_open = true,
                checked_func = checked("avanzado.conditions", function() return plugin:isDeviceStateEnabled() end),
                callback = action("avanzado.conditions", function() plugin:toggleDeviceStateCapture() end),
            },
            {
                text = _("Show time left in the status bar"),
                help_text = _("Adds Borges' estimate, based on how fast you actually read this book, to the status bar. Turn on \"External content\" in the status bar settings to see it."),
                keep_menu_open = true,
                checked_func = checked("avanzado.footer", function() return plugin:isFooterTimeLeftEnabled() end),
                callback = action("avanzado.footer", function() plugin:toggleFooterTimeLeft() end),
            },
            {
                -- F6: prendido por defecto.
                text = _("Save the text where you stopped"),
                help_text = _("Borges keeps the first words of the screen where you stopped, so another reader or the web can open the same paragraph even with another font or another file of the same book. It is overwritten every time and deleted with your account."),
                checked_func = checked("avanzado.positiontext", function() return plugin:isPositionTextCaptureEnabled() end),
                callback = action("avanzado.positiontext", function() plugin:togglePositionTextCapture() end),
                separator = true,
            },
            {
                text = _("Resend all reading statistics"),
                keep_menu_open = true,
                enabled_func = enabled("avanzado.stats", function() return plugin:hasAccountAccess() end),
                callback = action("avanzado.stats", function() plugin:fullStatsDump() end),
            },
            {
                text_func = label("avanzado.queue", _("Save a copy of pending changes"), function()
                    return plugin:getQueueLabel()
                end),
                keep_menu_open = true,
                enabled_func = enabled("avanzado.queue", function() return plugin:hasQueuedWork() end),
                callback = action("avanzado.queue", function() plugin:exportPendingQueue(true) end),
            },
            {
                text = _("Discard pending changes without sending"),
                keep_menu_open = true,
                enabled_func = enabled("avanzado.discard", function() return plugin:hasQueuedWork() end),
                callback = action("avanzado.discard", function() plugin:confirmClearQueue() end),
                separator = true,
            },
            {
                text = _("Check for updates now"),
                keep_menu_open = true,
                enabled_func = enabled("avanzado.update", function() return plugin:hasAccountAccess() end),
                callback = action("avanzado.update", function() plugin:checkPluginUpdate(true) end),
            },
            {
                text_func = label("avanzado.rollback", _("Go back to the previous version"), function()
                    return plugin:getRollbackLabel()
                end),
                keep_menu_open = true,
                enabled_func = enabled("avanzado.rollback", function() return plugin:canRollbackPlugin() end),
                callback = action("avanzado.rollback", function() plugin:confirmPluginRollback() end),
            },
            {
                text = _("Tell me when a new version is out"),
                checked_func = checked("avanzado.autoupdate", function() return plugin:isAutoUpdateCheckEnabled() end),
                callback = action("avanzado.autoupdate", function() plugin:toggleAutoUpdateCheck() end),
            },
        }
    end

    local items = {
        {
            id = "cuenta",
            text = _("Account"),
            sub_item_table = account(),
        },
        {
            id = "sincronizar",
            -- La acción principal. Es directa: no abre un submenú y no compite
            -- con ninguna otra entrada que también sincronice.
            text_func = label("sincronizar", _("Sync now"), function()
                return plugin:getUnifiedSyncLabel()
            end),
            keep_menu_open = true,
            enabled_func = enabled("sincronizar", function() return not plugin:isSyncRunning() end),
            callback = action("sincronizar", function() plugin:runUnifiedSync() end),
        },
        {
            id = "biblioteca",
            text = _("Library"),
            sub_item_table = library(),
        },
        {
            id = "estado",
            text = _("Status and help"),
            sub_item_table = status(),
        },
        {
            id = "avanzado",
            text = _("Advanced"),
            sub_item_table = advanced(),
        },
        {
            -- C23 · Una versión nueva se ve en el menú de siempre, no escondida
            -- en Avanzado, y sigue ahí hasta que se instale: posponer el
            -- cartel no apaga el indicador. Mientras no haya nada que hacer,
            -- no ocupa lugar. Cuando ya se instaló pero falta reiniciar, la
            -- entrada lo dice: instalada no es lo mismo que cargada.
            id = "actualizacion",
            text_func = label("actualizacion", _("Check for updates now"), function()
                return plugin:getUpdateEntryLabel()
            end),
            keep_menu_open = true,
            show_func = shown("actualizacion", function() return plugin:hasUpdateEntry() end),
            enabled_func = enabled("actualizacion", function() return plugin:hasUpdateEntry() end),
            callback = action("actualizacion", function() plugin:installPendingUpdate() end),
        },
    }

    return {
        text = _("Borges"),
        sorting_hint = "tools",
        sub_item_table = items,
    }
end

--- Recorre las etiquetas visibles de una rama del árbol.
-- Lo usan las pruebas para revisar el vocabulario del recorrido normal.
function MenuTree.labels(items, collected)
    collected = collected or {}
    for _, item in ipairs(items or {}) do
        local text = item.text
        if text == nil and item.text_func then
            local ok, value = pcall(item.text_func)
            if ok then text = value end
        end
        if type(text) == "string" then table.insert(collected, text) end
        if item.sub_item_table then
            MenuTree.labels(item.sub_item_table, collected)
        end
    end
    return collected
end

--- Devuelve la entrada de primer nivel con ese id.
function MenuTree.section(tree, id)
    for _, item in ipairs(tree.sub_item_table or {}) do
        if item.id == id then return item end
    end
    return nil
end

return MenuTree
