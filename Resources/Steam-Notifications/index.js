// Steam's desktop pop-ups as ordinary desktop notifications: the half inside
// Steam's UI. Steam draws each pop-up in a hidden window and then shows it;
// main.lua patches that step to ask onSteamToast() first. This reads the text out
// of the hidden window and hands it over, and the window stays hidden.
//
// Hand-written in the shape Millennium's own compiler emits, like the Quick CSS
// watcher in Modules/Gaming/steam.nix, so there is nothing to compile.
//
// After Nykorin/millennium-steam-toast-notify (LICENSE beside this file).
const MILLENNIUM_IS_CLIENT_MODULE = true;
const pluginName = "steam-notifications";
(window.PLUGIN_LIST ||= {})[pluginName] ||= {};
window.MILLENNIUM_SIDEBAR_NAVIGATION_PANELS ||= {};

let PluginEntryPointMain = function () {
  // On the desktop only. Pop-ups inside a game's overlay carry the game's id instead.
  const DESKTOP = /^notificationtoasts_\d+_desktop$/;

  const steamsOwn = (toast) => toast.m_popup.SteamClient?.Window?.ShowWindow();

  // Each part of a pop-up is its own block: the first is the title, the rest one line.
  const lines = (doc) =>
    (doc.body?.innerText || doc.body?.textContent || "").split("\n").map((l) => l.trim()).filter(Boolean);

  async function forward(toast) {
    const doc = toast.m_popup.document;
    let text = lines(doc);
    for (let i = 0; i < 20 && text.length === 0; i++) {
      await new Promise((r) => setTimeout(r, 50));
      text = lines(doc);
    }
    if (text.length === 0) return steamsOwn(toast);
    const [title, ...rest] = text;
    const sent = await window.MILLENNIUM_API.ffi(pluginName, "notify")(title, rest.join(" "));
    if (sent !== true) steamsOwn(toast);
  }

  return {
    // true: taken. false: not ours, and Steam shows it.
    onSteamToast(toast) {
      try {
        if (!DESKTOP.test(toast?.m_popup?.document?.title ?? "")) return false;
        forward(toast).catch((e) => {
          console.error(`[${pluginName}]`, e);
          steamsOwn(toast);
        });
        return true;
      } catch (e) {
        console.error(`[${pluginName}]`, e);
        return false;
      }
    },
    default: async () => {},
  };
};

(async () => {
  const PluginModule = PluginEntryPointMain();
  Object.assign(window.PLUGIN_LIST[pluginName], {
    ...PluginModule,
    __millennium_internal_plugin_name_do_not_use_or_change__: pluginName,
  });
  await PluginModule.default();
  if (MILLENNIUM_IS_CLIENT_MODULE) {
    MILLENNIUM_BACKEND_IPC.postMessage(1, { pluginName: pluginName });
  }
})();
