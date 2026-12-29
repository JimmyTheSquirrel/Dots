-- Steam's desktop pop-ups as ordinary desktop notifications: the half that runs
-- outside Steam's UI. index.js reads a pop-up and calls notify() here.
-- Installed by Modules/Gaming/steam.nix; see Claude/steam.md -> Notifications.
--
-- After Nykorin/millennium-steam-toast-notify (LICENSE beside this file).
local logger     = require("logger")
local millennium = require("millennium")
local utils      = require("utils")

-- Store paths, filled in by steam.nix. Millennium runs this inside Steam's
-- container, which has no notify-send of its own but does see /nix.
local NOTIFY_SEND = "@notifySend@"
-- On every one of them, rather than the friend's picture, so that they are
-- recognisably Steam's (rock).
local STEAM_LOGO = "@steamLogo@"
-- Steam's library paths would be picked up before notify-send's own.
local CLEAN_ENV = "LD_LIBRARY_PATH= LD_PRELOAD= "

local function quote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

-- Returns whether it was sent: on false, Steam shows its own pop-up after all.
function notify(title, body)
    local out, status = utils.exec(CLEAN_ENV .. NOTIFY_SEND
        .. " --app-name=Steam --hint=string:desktop-entry:steam --icon=" .. quote(STEAM_LOGO)
        .. " -- " .. quote(title) .. " " .. quote(body) .. " 2>&1")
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
            file = [[(chunk~[0-9a-f]+|library)\.js]],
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
