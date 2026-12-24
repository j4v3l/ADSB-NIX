# Home Manager profile for the "adsb" user.
#
# Imports the shared home module and pins the username + home directory.
{...}: {
  imports = [
    ../modules/home
  ];

  home.username = "adsb";
  home.homeDirectory = "/home/adsb";
}
