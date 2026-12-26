-- Steam's desktop pop-ups as ordinary desktop notifications: the half that runs
-- outside Steam's UI. index.js reads a pop-up and calls notify() here.
-- Installed by Modules/Gaming/steam.nix; see Claude/steam.md -> Notifications.
--
-- After Nykorin/millennium-steam-toast-notify (LICENSE beside this file).
local logger     = require("logger")
local millennium = require("millennium")
local utils      = require("utils")

-- A store path, filled in by steam.nix. Millennium runs this inside Steam's
-- container, which has no notify-send of its own but does see /nix.
local NOTIFY_SEND = "@notifySend@"
-- Steam's library paths would be picked up before notify-send's own.
local CLEAN_ENV = "LD_LIBRARY_PATH= LD_PRELOAD= "

-- In the home folder, because noctalia opens the picture from outside the container.
local ICON_DIR = (utils.getenv("HOME") or "/tmp") .. "/.cache/steam-notifications"

local function quote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

-- Avatars and game art, one file per address, so a friend's is saved once.
local function save_icon(url, b64, ext)
    if type(b64) ~= "string" or b64 == "" then return nil end
    ext = (type(ext) == "string" and ext:match("^%w+$")) or "png"
    local hash = 5381
    for i = 1, #url do hash = (hash * 33 + url:byte(i)) % 4294967296 end
    local path = string.format("%s/%08x.%s", ICON_DIR, hash, ext)
    utils.exec("mkdir -p " .. quote(ICON_DIR))
    local f = io.open(path, "wb")
    if not f then return nil end
    f:write((utils.base64_decode(b64)))
    f:close()
    return path
end

-- Returns whether it was sent: on false, Steam shows its own pop-up after all.
function notify(summary, body, icon_url, icon_b64, icon_ext, icon_name)
    local icon = save_icon(icon_url or "", icon_b64, icon_ext)
        or (type(icon_name) == "string" and icon_name:match("^[%w%-]+$"))
        or "steam"
    local out, status = utils.exec(CLEAN_ENV .. NOTIFY_SEND
        .. " --app-name=Steam --hint=string:desktop-entry:steam --icon=" .. quote(icon)
        .. " -- " .. quote(summary) .. " " .. quote(body or "") .. " 2>&1")
    if status ~= 0 then
        logger:error("notify-send failed (" .. tostring(status) .. "): " .. tostring(out))
        return false
    end
    return true
end

-- Steam's loop that puts its pop-ups on screen ends in
--   for(let e of s)e.m_popup.SteamClient.Window.ShowWindow(),X.PlayNotificationSound(e.m_notification)
-- Each one is offered to index.js first. If a Steam update rewrites that line the
-- pattern stops matching, and Steam goes back to showing its own.
local LOOP = [[for\(let (\w+) of (\w+)\)(\w+)\.m_popup\.SteamClient\.Window\.ShowWindow\(\),(\w+)\.PlayNotificationSound\((\w+)\.m_notification\)]]

return {
    on_load = function()
        logger:info("steam-notifications: loaded")
        millennium.ready()
    end,
    patches = {
        {
            file = [[chunk~[0-9a-f]+\.js]],
            find = LOOP,
            transforms = {
                {
                    match = LOOP,
                    replace = [[for(let \1 of \2)(window.PLUGIN_LIST?.["steam-notifications"]?.onSteamToast?.(\3))||(\3.m_popup.SteamClient.Window.ShowWindow(),\4.PlayNotificationSound(\5.m_notification))]],
                },
            },
        },
    },
}
