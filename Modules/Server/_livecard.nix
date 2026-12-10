# ══════════════════════════════════════════════════════════════════════════
# liveCard — a Glance widget whose content is drawn in the browser from a
# stream (dash.js + net.js / eclipse.js / shopping.js / requests.js), for
# MarsBar (marsbar.nix). It was shared with the admin Glance until the app in
# asgard-app.nix replaced that, which writes the same ids in its own page.
#
# Plain function, not a module — the leading underscore keeps import-tree off
# it. Use: liveCard = import ./_livecard.nix lib;
#
# Glance's `html` widget emits its source raw — no card, no title — so each
# one carries Glance's own widget markup and inherits that dashboard's card
# styling. The skeleton holds the card's height until the first event
# (≈instant: every stream sends its state on connect), so nothing jumps.
#   id     the element the script paints (#ags-host, #nw, #ec-main, …)
#   acc    the card's light: mint or teal (→ acc-mint / acc-teal)
#   rune   the card's name from the Elder Futhark (→ rune-*): on the admin
#          Glance (retired 2026-12-10) it picked the card's icon and tag;
#          MarsBar's cards have her crown blossom instead
#   badge  id of a live/reconnecting badge in the header, for the script
#   link   { href; text; } — a header link out to the service's own UI
#   haStream  true → the card carries `data-ha-watch`, which is lights.js's
#          opt-in for the ha-bridge stream. Needed by a card that draws Home
#          Assistant state but owns no light tile of its own: lights.js only
#          opens its EventSource on a page where something asks for it, so
#          without this the card's HA values never arrive. It sits on the
#          OUTER widget div, which no script repaints.
# ══════════════════════════════════════════════════════════════════════════
lib:
{ id, title, acc ? null, rune ? null, badge ? null, link ? null, haStream ? false }: {
  type = "html";
  source = ''
    <div class="widget widget-type-asgard-stats${lib.optionalString (acc != null) " acc-${acc}"}${lib.optionalString (rune != null) " rune-${rune}"}"${lib.optionalString haStream " data-ha-watch"}>
      <div class="widget-header"><h2 class="uppercase">${title}</h2>${
        lib.optionalString (badge != null) ''<span class="ags-live" id="${badge}">connecting</span>''}${
        lib.optionalString (link != null) ''<a class="ags-open" href="${link.href}" target="_blank" rel="noopener">${link.text} ↗</a>''}</div>
      <div class="widget-content"><div id="${id}"><div class="ags-skel"></div></div></div>
    </div>
  '';
}
