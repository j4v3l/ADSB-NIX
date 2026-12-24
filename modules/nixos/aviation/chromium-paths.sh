#!/bin/sh
# The screenshot image bundles a matching Chromium and driver, but omits
# Selenium Manager. Resolve its local binaries without any network downloads.
set -eu
test -x /usr/bin/chromedriver && test -x /usr/bin/chromium || exit 1
printf '%s\n' '{"logs":[],"result":{"driver_path":"/usr/bin/chromedriver","browser_path":"/usr/bin/chromium"}}'
