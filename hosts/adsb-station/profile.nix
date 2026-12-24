# Normalize without rewriting the signed station profile or changing its revision.
{lib}: let
  catalog = builtins.fromJSON (builtins.readFile ../../web/station-dashboard/src/lib/catalog.json);
  profile = builtins.fromJSON (builtins.readFile ./station.json);
  added = lib.filterAttrs (_: field: field ? default) catalog.fields;
  legacy = lib.filterAttrs (_: spec: spec.legacy or false) catalog.direct;
  oldKeys = (removeAttrs catalog.fields (builtins.attrNames added)) // {defaults = {};};
  settings =
    if profile.version == 1
    then
      assert lib.assertMsg (builtins.attrNames oldKeys == builtins.attrNames profile.settings) "Invalid legacy station profile.";
        lib.mapAttrs (_: field: field.default) added
        // removeAttrs profile.settings ["defaults"]
        // lib.mapAttrs (_: _: profile.settings.defaults) legacy
    else
      assert lib.assertMsg (profile.version == 2) "Unsupported station profile version.";
      assert lib.assertMsg (builtins.attrNames catalog.fields == builtins.attrNames profile.settings) "Invalid v2 station profile.";
        profile.settings;
in {
  inherit settings catalog;
  rtl1090 = !settings.network1090 && !lib.any (key: settings.${key} && (catalog.apps.${key}.source1090 or false)) (builtins.attrNames catalog.apps);
}
