# The boot menu's constellation: seven stars and the hairlines between them.
# (A helper, imported by path: import-tree skips paths containing "/_".)
#
# Only Sisyphus's GRUB menu (_grub-constellation.nix) draws it. The boot splash
# did too until 2026-12-26, when it took the machine's own figure from the
# rebuild panel, a stag (plymouth.nix).
#
# Offsets from the middle of the figure, in pixels at the size the splash had it;
# the menu makes it larger.
{
  stars = [
    { x = -184; y = -16;  r = 4.4; }
    { x = -112; y = -112; r = 6.0; }
    { x = -32;  y = -68;  r = 4.8; }
    { x = 24;   y = -156; r = 6.8; }
    { x = 108;  y = -124; r = 4.4; }
    { x = 144;  y = -36;  r = 5.6; }
    { x = 204;  y = -68;  r = 4.0; }
  ];
  # Which two stars each line joins.
  links = [ [ 0 1 ] [ 1 2 ] [ 2 3 ] [ 3 4 ] [ 4 5 ] [ 5 6 ] [ 2 5 ] ];
  starColour = "#f1f6fa";
  lineColour = "#cfe6f3";
}
