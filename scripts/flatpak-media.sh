#!/usr/bin/env bash
# The SDK used at build time and the installed Freedesktop runtime can differ.
# Load the parsers inside the runtime and check their own versions.
set -euo pipefail
manifest=packaging/flatpak/io.github.chriexpe.Papo.yml
branch=$(awk -F"'" '/^runtime-version:/ {print $2}' "$manifest")
test -n "$branch"
probe=$(mktemp -d "$HOME/papo-media.XXXXXXXX")
trap 'rm -f "$probe/check.c" "$probe/check"; rmdir "$probe"' EXIT
cat > "$probe/check.c" <<'EOF'
#include <gst/gst.h>
int main(void) {
    gst_init(NULL, NULL);
    const char *parsers[] = {"qtdemux", "h264parse"};
    for (unsigned int i = 0; i < G_N_ELEMENTS(parsers); i++) {
        GstElementFactory *factory = gst_element_factory_find(parsers[i]);
        if (!factory) {
            g_printerr("Missing %s\n", parsers[i]);
            return 1;
        }
        GstPluginFeature *feature = GST_PLUGIN_FEATURE(factory);
        GstPlugin *plugin = gst_plugin_feature_get_plugin(feature);
        if (!plugin) return 1;
        g_print("%s %s\n", parsers[i], gst_plugin_get_version(plugin));
        if (!gst_plugin_feature_check_version(feature, 1, 28, 10)) return 1;
        gst_object_unref(plugin);
        gst_object_unref(factory);
    }
    return 0;
}
EOF
flatpak run --user --filesystem="$probe" --command=sh "org.freedesktop.Sdk//$branch" \
    -ec 'cc "$1/check.c" -o "$1/check" $(pkg-config --cflags --libs gstreamer-1.0)' sh "$probe"
flatpak run --user --filesystem="$probe:ro" --command="$probe/check" "org.freedesktop.Platform//$branch"
