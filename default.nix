# Colmena entry point: exposes the hive from the flake.
# When colmena runs from this directory (e.g. colmena apply -f .), it imports this.
(builtins.getFlake (toString ./.)).colmena
