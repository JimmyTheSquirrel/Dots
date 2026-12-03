--!nonstrict
-- Where the programs are. Modules/Desktop/rebuild-panel.nix writes a copy of
-- this with absolute store paths when it packages the plugin, so the panel never
-- depends on noctalia's PATH. This one, straight from the repo, finds them on PATH.
return {
  tui = "system-rebuild-tui",
  tail = "tail",
}
