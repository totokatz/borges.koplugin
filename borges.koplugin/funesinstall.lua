-- ============================================================
-- Instalar un plugin hermano desde Borges: Funes o Borges Home
--
-- Funes (el X-Ray sin spoilers, `funes.koplugin`) y Borges Home (la pantalla
-- de inicio, `borgeshome.koplugin`) son plugins aparte que el servidor
-- reparte igual que a Borges: manifiesto con el sha256 de cada archivo en
-- /api/plugin/<nombre>/manifest y cada archivo en /file. Borges sólo sabe
-- instalarlos la PRIMERA vez; después cada uno se actualiza solo.
--
-- `opts.target` elige cuál ("funes" si no se dice, como antes de que
-- existiera Borges Home). Lo único que cambia entre los dos es el nombre: la
-- carpeta, la temporal y las rutas del servidor (ver TARGETS).
--
-- La instalación es atómica: todo baja a una carpeta temporal al lado de los
-- plugins (`.funes-install-tmp`, con punto: KOReader sólo carga carpetas que
-- terminan en `.koplugin`), cada archivo se verifica contra su tamaño y su
-- sha256, cada `.lua` se compila, la versión del paquete tiene que ser la del
-- manifiesto, y recién entonces se renombra a `funes.koplugin`. Si algo
-- falla, la carpeta temporal se borra y no queda nada a medias.
--
-- Este módulo no prende el Wi-Fi, no muestra nada y no toca nada de Borges:
-- recibe el HTTP y el disco de quien lo llama (inyectables en las pruebas).
-- ============================================================

local FunesInstall = {}
FunesInstall.__index = FunesInstall

-- Lo que cambia de un plugin a otro. `plugin` es el nombre interno que dice
-- el manifiesto del servidor (server/routes/plugin.js, mapa PLUGINS).
local function target(name)
    return {
        plugin = name,
        dir_name = name .. ".koplugin",
        tmp_name = "." .. name .. "-install-tmp",
        manifest_path = "/api/plugin/" .. name .. "/manifest",
        file_prefix = "^/api/plugin/" .. name .. "/file%?path=",
    }
end
FunesInstall.TARGETS = {
    funes = target("funes"),
    borgeshome = target("borgeshome"),
}
local DEFAULT_TARGET = "funes"

local function targetOf(name)
    return FunesInstall.TARGETS[name or DEFAULT_TARGET]
end

-- Los de Funes, como antes (quien los leía sigue leyendo lo mismo).
FunesInstall.DIR_NAME = FunesInstall.TARGETS.funes.dir_name
FunesInstall.TMP_NAME = FunesInstall.TARGETS.funes.tmp_name
FunesInstall.MANIFEST_PATH = FunesInstall.TARGETS.funes.manifest_path
FunesInstall.FILE_PREFIX = FunesInstall.TARGETS.funes.file_prefix

local MAX_FILES = 200
local MAX_FILE_BYTES = 2 * 1024 * 1024
local MAX_RELEASE_BYTES = 12 * 1024 * 1024
local REQUIRED = { ["_meta.lua"] = true, ["main.lua"] = true, ["plugin_version.lua"] = true }

local function shellQuote(value)
    return "'" .. tostring(value or ""):gsub("'", "'\\''") .. "'"
end

local function run(command)
    local result = os.execute(command)
    return result == true or result == 0
end

local function readFile(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local content = f:read("*a")
    f:close()
    return content
end

local function exists(path)
    local f = io.open(path, "rb")
    if not f then return false end
    f:close()
    return true
end

local function size(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local n = f:seek("end")
    f:close()
    return n
end

local function dirname(path)
    return path:match("(.+)/[^/]+$") or "."
end

local function isSafeRelativePath(path)
    if type(path) ~= "string" or path == "" then return false end
    if path:match("^/") or path:find("\\", 1, true) or path:find("%z") then return false end
    for part in path:gmatch("[^/]+") do
        if part == ".." or part == "." then return false end
    end
    return not path:find("//", 1, true)
end

local function isStableVersion(version)
    return type(version) == "string" and version:match("^%d[%d%.]*$") ~= nil
        and not version:match("%.%.") and not version:match("%.$")
end

local function defaultFilesystem()
    return {
        exists = exists,
        size = size,
        read = readFile,
        mkdir = function(path) return run("mkdir -p " .. shellQuote(path)) end,
        remove_tree = function(path) return run("rm -rf " .. shellQuote(path)) end,
        rename = function(from, to)
            local ok = os.rename(from, to)
            if ok then return true end
            return run("mv " .. shellQuote(from) .. " " .. shellQuote(to))
        end,
    }
end

--- opts = { target?, plugins_dir, web_api, base_url, auth, filesystem?, sha256_file?, syntax_check? }
function FunesInstall.new(opts)
    opts = opts or {}
    local self = setmetatable({}, FunesInstall)
    self.target = targetOf(opts.target)
    if not self.target then error("FunesInstall: unknown target " .. tostring(opts.target)) end
    self.plugins_dir = opts.plugins_dir
    self.web_api = opts.web_api
    self.base_url = opts.base_url
    self.auth = opts.auth
    self.filesystem = opts.filesystem or defaultFilesystem()
    self.sha256_file = opts.sha256_file or function(path)
        local content = readFile(path)
        if content == nil then return nil end
        return require("ffi/sha2").sha256(content):lower()
    end
    self.syntax_check = opts.syntax_check or function(path)
        local chunk, err = loadfile(path)
        if not chunk then return false, err end
        return true
    end
    return self
end

function FunesInstall:targetDir()
    return self.plugins_dir and (self.plugins_dir .. "/" .. self.target.dir_name) or nil
end

--- ¿Está el plugin en disco? (con su _meta.lua; una carpeta vacía no cuenta)
function FunesInstall:isInstalled()
    local dir = self:targetDir()
    return dir ~= nil and self.filesystem.exists(dir .. "/_meta.lua")
end

--- Versión del plugin instalado, o nil.
function FunesInstall:installedVersion()
    local dir = self:targetDir()
    if not dir then return nil end
    local content = self.filesystem.read(dir .. "/plugin_version.lua")
    return content and content:match("return%s+[\"']([^\"']+)[\"']") or nil
end

function FunesInstall:manifestUrl()
    return tostring(self.base_url or "") .. self.target.manifest_path .. "?integrity=1"
end

--- Valida el manifiesto de `target_name` ("funes" si no se dice).
--- Devuelve true o false, código.
function FunesInstall.validate(manifest, target_name)
    local spec = targetOf(target_name)
    if not spec then return false, "invalid_manifest" end
    if type(manifest) ~= "table" or manifest.plugin ~= spec.plugin then return false, "invalid_manifest" end
    if manifest.install_mode ~= "overlay" then return false, "invalid_manifest" end
    if manifest.channel ~= nil and manifest.channel ~= "stable" then return false, "not_stable" end
    if manifest.prerelease == true or not isStableVersion(manifest.version) then return false, "not_stable" end
    if type(manifest.files) ~= "table" or #manifest.files == 0 or #manifest.files > MAX_FILES then
        return false, "invalid_manifest"
    end
    local seen, total = {}, 0
    for _, file in ipairs(manifest.files) do
        if type(file) ~= "table" or not isSafeRelativePath(file.path) or seen[file.path] then
            return false, "unsafe_path"
        end
        seen[file.path] = true
        if type(file.download_url) ~= "string" or not file.download_url:match(spec.file_prefix) then
            return false, "unsafe_url"
        end
        if type(file.size) ~= "number" or file.size < 0 or file.size ~= math.floor(file.size)
            or file.size > MAX_FILE_BYTES then
            return false, "invalid_size"
        end
        if type(file.sha256) ~= "string" or #file.sha256 ~= 64 or not file.sha256:match("^[0-9a-fA-F]+$") then
            return false, "invalid_checksum"
        end
        total = total + file.size
        if total > MAX_RELEASE_BYTES then return false, "too_large" end
    end
    for path in pairs(REQUIRED) do
        if not seen[path] then return false, "incomplete" end
    end
    return true
end

function FunesInstall:fetchManifest()
    local manifest, err = self.web_api:getJSON(self:manifestUrl(), self.auth, true)
    if not manifest then return nil, err end
    local valid, code = FunesInstall.validate(manifest, self.target.plugin)
    if not valid then return nil, code end
    return manifest
end

--- Baja, verifica e instala. Devuelve true, versión o false, código.
function FunesInstall:install(manifest)
    local fs = self.filesystem
    if not self.plugins_dir then return false, "no_plugins_dir" end
    if self:isInstalled() then return false, "already_installed" end
    if not manifest then
        local err
        manifest, err = self:fetchManifest()
        if not manifest then return false, err or "request_failed" end
    else
        local valid, code = FunesInstall.validate(manifest, self.target.plugin)
        if not valid then return false, code end
    end

    local tmp = self.plugins_dir .. "/" .. self.target.tmp_name
    local target = self:targetDir()
    fs.remove_tree(tmp)
    if not fs.mkdir(tmp) then return false, "no_temp_dir" end
    local function fail(code)
        fs.remove_tree(tmp)
        return false, code
    end

    for _, file in ipairs(manifest.files) do
        local dest = tmp .. "/" .. file.path
        if not fs.mkdir(dirname(dest)) then return fail("no_temp_dir") end
        local ok, err = self.web_api:downloadFile(self.base_url .. file.download_url, self.auth, dest)
        if not ok then return fail(err or "download_failed") end
        if fs.size(dest) ~= file.size then return fail("size_mismatch") end
        local actual = self.sha256_file(dest)
        if type(actual) ~= "string" or actual:lower() ~= file.sha256:lower() then
            return fail("checksum_mismatch")
        end
        if file.path:match("%.lua$") then
            local compiled = self.syntax_check(dest)
            if not compiled then return fail("invalid_lua") end
        end
    end
    local staged = fs.read(tmp .. "/plugin_version.lua")
    local version = staged and staged:match("return%s+[\"']([^\"']+)[\"']") or nil
    if version ~= manifest.version then return fail("version_mismatch") end

    -- Último chequeo y el único paso que hace visible al plugin: renombrar.
    if fs.exists(target .. "/_meta.lua") then return fail("already_installed") end
    fs.remove_tree(target) -- una carpeta vacía o rota de un intento anterior
    if not fs.rename(tmp, target) then return fail("rename_failed") end
    return true, version
end

FunesInstall.isSafeRelativePath = isSafeRelativePath

return FunesInstall
