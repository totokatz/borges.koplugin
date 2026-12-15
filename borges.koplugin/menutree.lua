-- Menú de Borges. Las secciones siguen lo que la persona quiere hacer.
-- Cada etiqueta, acción y consulta de estado se protege por separado. Un
-- error al dibujar una fila no debe cerrar KOReader ni bloquear la ayuda.
-- Los separadores van en la fila anterior. Una fila vacía se puede tocar.

local MenuTree = {}

-- El aviso de actualización solo ocupa una fila cuando requiere una acción.
MenuTree.SECTIONS = {
    "sincronizar", "lectura", "biblioteca", "sincronizacion",
    "privacidad", "plugins", "cuenta", "ayuda",
}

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

    -- TouchMenu consulta sub_item_table_func tanto al navegar como al buscar.
    -- No interpreta show_func por sí solo. Conservar la tabla estática para
    -- otros menús y filtrar solo las ramas con filas condicionales al abrirlas.
    local function section(id, text, items, help)
        local parent = { id = id, text = text, sub_item_table = items, help_text = help }
        for _, child in ipairs(items) do
            if child.show_func then
                parent.sub_item_table_func = function()
                    local visible = {}
                    for _, item in ipairs(items) do
                        if not item.show_func or item.show_func() then
                            visible[#visible + 1] = item
                        end
                    end
                    return visible
                end
                break
            end
        end
        return parent
    end

    local root = section(nil, _("Borges"), {
        {
            id = "sincronizar",
            -- La acción principal. Es directa: no abre un submenú y no compite
            -- con ninguna otra entrada que también sincronice.
            text_func = label("sincronizar", _("Sync now"), function()
                return plugin:getUnifiedSyncLabel()
            end),
            keep_menu_open = true,
            separator = true,
            enabled_func = enabled("sincronizar", function() return not plugin:isSyncRunning() end),
            callback = action("sincronizar", function() plugin:runUnifiedSync() end),
        },
        {
            id = "actualizacion",
            text_func = label("actualizacion", _("Check for updates now"), function()
                return plugin:getUpdateEntryLabel()
            end),
            keep_menu_open = true,
            separator = true,
            show_func = shown("actualizacion", function() return plugin:hasUpdateEntry() end),
            enabled_func = enabled("actualizacion", function() return plugin:hasUpdateEntry() end),
            callback = action("actualizacion", function() plugin:installPendingUpdate() end),
        },

        section("lectura", _("Reading and highlights"), {
            {
                id = "jump",
                text = _("Resume from another device"),
                keep_menu_open = true,
                enabled_func = enabled("lectura.jump", function() return plugin:canJumpToRemotePosition() end),
                show_func = shown("lectura.jump", function() return plugin:hasOpenBook() end),
                help_text = _("Sign in and open a book to check where you stopped on another device. You can go back after jumping."),
                callback = action("lectura.jump", function() plugin:confirmRemotePositionJump() end),
            },
            {
                id = "undo",
                text_func = label("lectura.undo", _("Go back to where you were"), function()
                    return plugin:getUndoJumpLabel()
                end),
                keep_menu_open = true,
                enabled_func = enabled("lectura.undo", function() return plugin:canUndoPositionJump() end),
                show_func = shown("lectura.undo", function() return plugin:hasOpenBook() and plugin:canUndoPositionJump() end),
                callback = action("lectura.undo", function() plugin:undoPositionJump() end),
            },
            {
                id = "remaining",
                text = _("How much time is left?"),
                keep_menu_open = true,
                show_func = shown("lectura.remaining", function() return plugin:hasOpenBook() end),
                enabled_func = enabled("lectura.remaining", function() return plugin:hasOpenBook() end),
                callback = action("lectura.remaining", function() plugin:showReadingTimeLeft() end),
            },
            {
                id = "chapters",
                text = _("Time per chapter"),
                help_text = _("How long each chapter of this book took you, from KOReader's own reading statistics, next to the time KOReader estimated when you started it. Works without Wi-Fi."),
                keep_menu_open = true,
                show_func = shown("lectura.chapters", function() return plugin:hasOpenBook() end),
                enabled_func = enabled("lectura.chapters", function() return plugin:hasOpenBook() end),
                callback = action("lectura.chapters", function() plugin:showChapterTimes() end),
                separator = true,
            },
            {
                id = "footer",
                text = _("Time left in the status bar"),
                help_text = _("Adds Borges' estimate, based on how fast you actually read this book, to the status bar. Turn on \"External content\" in the status bar settings to see it."),
                keep_menu_open = true,
                checked_func = checked("lectura.footer", function() return plugin:isFooterTimeLeftEnabled() end),
                callback = action("lectura.footer", function() plugin:toggleFooterTimeLeft() end),
            },
            {
                id = "handles",
                text = _("Adjust highlights by dragging their ends"),
                help_text = _("When on, a highlight you are making or editing shows a handle at its start and another at its end. Drag a handle to move that end word by word, also to another line. To keep going on the next page, drag it into the bottom right corner; the top left corner goes back. The highlight menu moves out of the way so it does not cover the text. KOReader's own adjust buttons stay as they are. Handles only react while you touch them: nothing runs in the background."),
                keep_menu_open = true,
                checked_func = checked("lectura.handles", function() return plugin:isHighlightHandlesEnabled() end),
                callback = action("lectura.handles", function() plugin:toggleHighlightHandles() end),
            },
        }, _("Open a book to see reading times and pick up where you left off on another reader.")),

        section("biblioteca", _("Library"), {
            {
                id = "download",
                text = _("Download books"),
                keep_menu_open = true,
                enabled_func = enabled("biblioteca.download", function() return plugin:hasAccountAccess() end),
                help_text = _("Sign in under Account and reader. Choose a book to save a copy on this reader."),
                callback = action("biblioteca.download", function() plugin:showLibraryDownloadDialog() end),
            },
            {
                id = "folder",
                text = _("Download folder"),
                help_text_func = label("biblioteca.folder", _("Choose where to save books"), function()
                    return T(_("Save books to: %1"), plugin:getLibraryDownloadDir())
                end),
                keep_menu_open = true,
                callback = action("biblioteca.folder", function() plugin:configureLibraryDownloadDir() end),
            },
        }, _("Download books and choose where to save them.")),

        section("sincronizacion", _("Sync and Wi-Fi"), {
            {
                id = "summary",
                text_func = label("sincronizacion.summary", _("Status: unavailable"), function()
                    return plugin:getSyncSummaryLabel()
                end),
                keep_menu_open = true,
                callback = action("sincronizacion.summary", function() plugin:showSyncStatusDetail() end),
            },
            {
                id = "autosync",
                text = _("Sync automatically"),
                keep_menu_open = true,
                checked_func = checked("sincronizacion.autosync", function() return plugin:isAutoSyncEnabled() end),
                help_text = _("Automatically sync reading progress and highlights. You can still use Sync now at any time."),
                callback = action("sincronizacion.autosync", function() plugin:toggleAutoSync() end),
            },
            {
                id = "wifi",
                text_func = label("sincronizacion.wifi", _("Turn Wi-Fi off after syncing (saves battery)"), function()
                    return plugin:getWifiOnlyToSyncLabel()
                end),
                help_text = _("Borges turns Wi-Fi on when you wake the reader to check your last reading. With this on, it connects in the background without any notice, turns Wi-Fi off again as soon as syncing is done so the reader can rest between pages, and turns it on for a moment when you put the reader to sleep to upload your reading. The network has to be one the reader itself remembers. Wi-Fi you turn on yourself is never touched."),
                show_func = shown("sincronizacion.wifi", function() return plugin:canCloseWifiAfterSync() end),
                keep_menu_open = true,
                checked_func = checked("sincronizacion.wifi", function() return plugin:isWifiOnlyToSyncEnabled() end),
                enabled_func = enabled("sincronizacion.wifi", function() return plugin:canCloseWifiAfterSync() end),
                callback = action("sincronizacion.wifi", function() plugin:toggleWifiOnlyToSync() end),
            },
            section("pendientes", _("Unsent changes"), {
                {
                    id = "queue",
                    text_func = label("pendientes.queue", _("Save a copy of pending changes"), function()
                        return plugin:getQueueLabel()
                    end),
                    keep_menu_open = true,
                    enabled_func = enabled("pendientes.queue", function() return plugin:hasQueuedWork() end),
                    callback = action("pendientes.queue", function() plugin:exportPendingQueue(true) end),
                },
                {
                    id = "discard",
                    text = _("Discard pending changes without sending"),
                    keep_menu_open = true,
                    enabled_func = enabled("pendientes.discard", function() return plugin:hasQueuedWork() end),
                    callback = action("pendientes.discard", function() plugin:confirmClearQueue() end),
                },
            }, _("Save a copy of your changes before discarding them. Both options are available when there are changes to send.")),
            {
                id = "stats",
                text = _("Resend all statistics"),
                keep_menu_open = true,
                enabled_func = enabled("sincronizacion.stats", function() return plugin:hasAccountAccess() end),
                help_text = _("Use this if reading statistics are missing from your account. Sending everything can take several minutes."),
                callback = action("sincronizacion.stats", function() plugin:fullStatsDump() end),
            },
        }, _("See the last sync, manage automatic sync and back up unsent changes.")),

        section("privacidad", _("Statistics and privacy"), {
            {
                id = "words",
                text = _("Measure reading in words"),
                help_text = _("Borges notes which part of the text each screen showed and for how long, to work out your real reading speed and time left. It saves counts and positions, never the text. Nothing is sent until the next sync."),
                keep_menu_open = true,
                checked_func = checked("privacidad.words", function() return plugin:isReadingSpansEnabled() end),
                callback = action("privacidad.words", function() plugin:toggleReadingSpans() end),
            },
            {
                id = "cause",
                text = _("Record how each page was reached"),
                help_text = _("Borges notes whether each screen came from turning the page, the table of contents, a search, a link or going back, to tell reading apart from jumping around. Never the text."),
                keep_menu_open = true,
                checked_func = checked("privacidad.cause", function() return plugin:isNavCauseEnabled() end),
                callback = action("privacidad.cause", function() plugin:toggleNavCause() end),
            },
            {
                id = "pauses",
                text = _("Record pauses and sleep"),
                help_text = _("Borges notes when you last touched the screen before the reader went to sleep, and whether it was the button, the cover or inactivity, so a forgotten reader does not count as reading time."),
                keep_menu_open = true,
                checked_func = checked("privacidad.pauses", function() return plugin:isAttentionEnabled() end),
                callback = action("privacidad.pauses", function() plugin:toggleAttentionCapture() end),
            },
            {
                id = "conditions",
                text = _("Record reading conditions"),
                help_text = _("When the book opens, closes, sleeps or wakes, Borges notes the battery level, charging, the light, night mode, the orientation, the font and whether Wi-Fi was on. Nothing is sent until the next sync."),
                keep_menu_open = true,
                checked_func = checked("privacidad.conditions", function() return plugin:isDeviceStateEnabled() end),
                callback = action("privacidad.conditions", function() plugin:toggleDeviceStateCapture() end),
                separator = true,
            },
            {
                id = "positiontext",
                text = _("Save the text where you stopped"),
                help_text = _("Borges keeps the first words of the screen where you stopped, so another reader or the web can open the same paragraph even with another font or another file of the same book. It is overwritten every time and deleted with your account."),
                keep_menu_open = true,
                checked_func = checked("privacidad.positiontext", function() return plugin:isPositionTextCaptureEnabled() end),
                callback = action("privacidad.positiontext", function() plugin:togglePositionTextCapture() end),
                separator = true,
            },
            {
                id = "diagnostics",
                text = _("Send error reports automatically"),
                keep_menu_open = true,
                checked_func = checked("privacidad.diagnostics", function()
                    return plugin.diagnostics ~= nil and plugin.diagnostics:isEnabled()
                end),
                help_text = _("Send technical failures automatically (no books or highlights)"),
                callback = action("privacidad.diagnostics", function() plugin:toggleDiagnostics() end),
            },
        }, _("Choose what Borges records about your reading and whether to send error reports.")),

        section("plugins", _("Plugins and updates"), {
            {
                id = "home",
                text_func = label("plugins.home", _("Borges Home"), function()
                    return plugin:getHomeEntryLabel()
                end),
                help_text = _("Borges Home is a home screen for your reader: the book you are reading, your reading diary and the battery, from what is already on the device. It never uses Wi-Fi for that. It is a separate plugin; Borges downloads it from your server, checks every file and asks you to restart KOReader. After that it updates itself."),
                keep_menu_open = true,
                callback = action("plugins.home", function() plugin:installHome() end),
            },
            {
                id = "funes",
                text_func = label("plugins.funes", _("Funes"), function()
                    return plugin:getFunesEntryLabel()
                end),
                help_text = _("Funes shows who is who in the book you are reading, only up to where you have read: characters, places, terms and what happened before. It is a separate plugin; Borges downloads it from your server, checks every file and asks you to restart KOReader. After that it updates itself."),
                keep_menu_open = true,
                callback = action("plugins.funes", function() plugin:installFunes() end),
                separator = true,
            },
            {
                id = "update",
                text = _("Check for Borges updates"),
                keep_menu_open = true,
                enabled_func = enabled("plugins.update", function() return plugin:hasAccountAccess() end),
                help_text = _("Sign in to check for a new version of Borges. Home and Funes check for updates separately."),
                callback = action("plugins.update", function() plugin:checkPluginUpdate(true) end),
            },
            {
                id = "autoupdate",
                text = _("Tell me when a new version is out"),
                keep_menu_open = true,
                checked_func = checked("plugins.autoupdate", function() return plugin:isAutoUpdateCheckEnabled() end),
                callback = action("plugins.autoupdate", function() plugin:toggleAutoUpdateCheck() end),
            },
            {
                id = "rollback",
                text_func = label("plugins.rollback", _("Go back to the previous version"), function()
                    return plugin:getRollbackLabel()
                end),
                keep_menu_open = true,
                enabled_func = enabled("plugins.rollback", function() return plugin:canRollbackPlugin() end),
                help_text = _("Available after you update Borges from this reader and a previous version was saved."),
                callback = action("plugins.rollback", function() plugin:confirmPluginRollback() end),
            },
        }, _("Install Borges Home or Funes, check for a new version of Borges or go back to the previous one.")),

        section("cuenta", _("Account and reader"), {
            {
                id = "pair",
                text_func = label("cuenta.pair", _("Pair with a code"), function()
                    return plugin:getPairingLabel()
                end),
                keep_menu_open = true,
                enabled_func = enabled("cuenta.pair", function() return plugin:canPair() end),
                help_text = _("Use a code to link this reader from your phone. If the reader is already linked, you can check the account below."),
                callback = action("cuenta.pair", function() plugin:startOrResumePairing() end),
            },
            {
                id = "connection",
                text_func = label("cuenta.connection", _("Sign in"), function()
                    return plugin:getConnectionLabel()
                end),
                keep_menu_open = true,
                callback = action("cuenta.connection", function() plugin:promptDeviceLogin() end),
                separator = true,
            },
            {
                id = "device",
                text = _("Name of this reader"),
                help_text_func = label("cuenta.device", _("Name of this reader"), function()
                    return plugin:getDeviceIdLabel()
                end),
                keep_menu_open = true,
                callback = action("cuenta.device", function() plugin:configureDeviceId() end),
            },
            {
                id = "server",
                text = _("Server"),
                help_text_func = label("cuenta.server", _("Server"), function()
                    return plugin:getServerLabel()
                end),
                keep_menu_open = true,
                callback = action("cuenta.server", function() plugin:configureWebUrl() end),
                separator = true,
            },
            {
                id = "signout",
                text = _("Sign out of this reader"),
                keep_menu_open = true,
                enabled_func = enabled("cuenta.signout", function() return plugin:hasCredential() end),
                callback = action("cuenta.signout", function() plugin:confirmSignOut() end),
            },
        }, _("Link this reader, sign in, or change its name or server.")),

        section("ayuda", _("Help"), {
            {
                id = "guide",
                text = _("Quick guide"),
                keep_menu_open = true,
                callback = action("ayuda.guide", function() plugin:showQuickGuide() end),
            },
            {
                id = "report",
                text = _("Report a problem"),
                keep_menu_open = true,
                callback = action("ayuda.report", function() plugin:showSupportHelp() end),
            },
            {
                id = "about",
                text = _("About Borges and this reader"),
                keep_menu_open = true,
                callback = action("ayuda.about", function() plugin:showAbout() end),
            },
        }),
    })
    root.sorting_hint = "tools"
    return root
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
