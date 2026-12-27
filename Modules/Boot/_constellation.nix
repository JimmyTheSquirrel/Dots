# Sisyphus's boot constellation: seven stars and the hairlines between them.
# (A helper, imported by path: import-tree skips paths containing "/_".)
#
# Its GRUB menu (_grub-constellation.nix) and its boot splash (plymouth.nix)
# both draw it.
#
# Offsets from the middle of the figure, in pixels at the size the splash has it;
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
