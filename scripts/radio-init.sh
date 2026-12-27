#!/bin/sh /etc/rc.common
# SPDX-License-Identifier: GPL-2.0-only
# Run after overlay mounting and before normal network init. Modules are
# deliberately outside /lib/modules so hotplug cannot autoload mt7915e.
START=18

start() {
    [ -d /sys/module/mt7915e ] && return 0
    /usr/sbin/skd847n-calibration --prepare || return 1
    local dir=/usr/lib/skd847n/modules name
    [ -r "$dir/load-order" ] || return 1
    while IFS= read -r name; do
        case "$name" in ''|*[!a-zA-Z0-9_]*) return 1;; esac
        [ -d "/sys/module/$name" ] || insmod "$dir/$name.ko" || return 1
    done < "$dir/load-order"
    [ -d /sys/module/mt7915e ] || return 1
    # Keep stock default interfaces disabled; user configures country/password.
    [ -x /sbin/wifi ] && /sbin/wifi config
    return 0
}
