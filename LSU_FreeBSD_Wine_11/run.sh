#!/bin/sh

if [ ! -f "$HOME/.i386-wine-pkg/usr/local/wine-proton-11/bin/wine" ]; then
    export PROTON_USE_WOW64=1
fi

# Workaround for old WoW64 mode: GCC 14's 32-bit libstdc++ assumes
# a 16-byte aligned stack. When lsteamclient.so loads it late, its locale
# constructor runs via libthr's pthread_once on a misaligned stack and faults,
# and Wine then deadlocks. Loading it at startup happens to avoid this.
# Remove once libstdc++ is rebuilt with -mstackrealign.
if [ "$PROTON_USE_WOW64" != "1" ]; then
    export LD_32_PRELOAD="/usr/local/lib32/gcc14/libstdc++.so.6${LD_32_PRELOAD:+:$LD_32_PRELOAD}"
fi

__dir__="$(dirname "$(realpath "$0")")"
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:+${WINEDLLOVERRIDES};}vrclient,vrclient_x64=" # Bypass assert failed popup window when using Proton 11 in LSU
export LD_32_LIBRARY_PATH="$HOME/.i386-wine-pkg/usr/local/lib" # Enable LSU to locate additional 32-bit libraries
exec lsu-linux-to-freebsd-env "$__dir__/run.rb" "$@"
