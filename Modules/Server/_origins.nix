# ══════════════════════════════════════════════════════════════════════════
# Dashboard origins — the only web pages allowed to drive Asgard's little
# control backends cross-origin:
#
#   ha-bridge        :9556  (Modules/Server/home-assistant.nix)  — light toggles
#   eclipse-control  :9554  (Modules/Server/eclipse.nix)         — TV-box actions
#   network-panel    :9555  (Modules/Server/network.nix)         — speed-test trigger
#   shopping-list    :9558  (Modules/Server/shopping.nix)        — the shared list
#   (minecraft-panel :9559 gets none: MarsBar has no Minecraft card, and
#    the Asgard app reaches it same-origin)
#   requests-list    :9561  (Modules/Server/requests.nix)        — her requests list
#
# Plain data, imported by path (the "/_" keeps import-tree off it). A function
# of Asgard's tailnet facts so the IP and MagicDNS name are read from the one
# definition in Modules/Server/default.nix (options.asgard) instead of being
# typed out again here — every caller passes `config.asgard` straight in:
#
#   origins = import ./_origins.nix config.asgard;
#
# Why this list exists at all: those backends take body-less, unauthenticated
# POSTs, and they used to answer `Access-Control-Allow-Origin: *`. A CORS
# wildcard plus a "simple" request (no custom headers) means ANY web page open in
# a browser on the tailnet could fire /toggle/… or /act/reboot with a plain
# fetch(). Each backend now refuses a POST that lacks `X-Dash: 1` — a custom
# header, so a cross-origin caller must pass a CORS preflight first — and the
# preflight only succeeds for an origin listed here. Same-origin callers need
# no entry: they never preflight — the Asgard app on :8888 (its asgard-app.py
# passes every call through on loopback, Origin dropped), MarsBar via `tailscale
# serve`, the eclipse panel's own page. That is why the :8888 entries left with
# the admin Glance (2026-12-09), which called each backend's port directly.
#
# The MarsBar ones only matter if a MarsBar page is ever made to call a backend
# directly instead of through its /…-api mounts.
#
# ha-bridge reads this from its JSON config; eclipse-control.py,
# network-panel.py, shopping-list.py, minecraft-panel.py and requests-list.py get it as
# DASH_ORIGINS (comma-separated) from their units.
# Their built-in default is a copy of this list for running them by hand —
# the units always pass the real one in.
{ tailnetFqdn, ... }:
let
  # "asgard.tailb54b82.ts.net" → "tailb54b82.ts.net". MarsBar is its own node
  # (`marsbar`) on the same tailnet, so its FQDN shares the suffix.
  tailnet = builtins.elemAt (builtins.match "[^.]+\\.(.+)" tailnetFqdn) 0;
in
[
  # MarsBar's serve port (Modules/Server/marsbar.nix).
  "http://marsbar:1111"
  "http://marsbar.${tailnet}:1111"
]
