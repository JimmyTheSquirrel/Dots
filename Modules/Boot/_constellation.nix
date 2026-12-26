# The constellation: seven stars and the hairlines between them.
# (A helper, imported by path: import-tree skips paths containing "/_".)
#
# One definition for every place that draws it: the boot splash (plymouth.nix),
# Sisyphus's GRUB menu (_grub-constellation.nix) and the rebuild panel
# (../Desktop/rebuild-panel.nix). Move a star here and it moves in all three.
#
# Offsets from the middle of the figure, in the splash's real pixels (the "Boot
# looks" page drew it at half size on a 1280 x 540 frame; these are its numbers
# doubled).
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
  # Which two stars each line joins, in the order the splash draws them.
  links = [ [ 0 1 ] [ 1 2 ] [ 2 3 ] [ 3 4 ] [ 4 5 ] [ 5 6 ] [ 2 5 ] ];
  starColour = "#f1f6fa";
  lineColour = "#cfe6f3";
}
