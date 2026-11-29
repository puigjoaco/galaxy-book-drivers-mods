#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Never guess an account or deliver a desktop action to an SSH/login session.
graphical_session() {
    local session active remote type seat
    user='' uid=''
    while read -r session _; do
        [[ -n $session ]] || continue
        active=$(loginctl show-session "$session" -p Active --value)
        remote=$(loginctl show-session "$session" -p Remote --value)
        type=$(loginctl show-session "$session" -p Type --value)
        seat=$(loginctl show-session "$session" -p Seat --value)
        [[ $active == yes && $remote == no && $seat == seat0 && ( $type == wayland || $type == x11 ) ]] || continue
        # Multiple matching sessions are ambiguous; do nothing in that case.
        [[ -z $user ]] || return 1
        user=$(loginctl show-session "$session" -p Name --value)
        uid=$(loginctl show-session "$session" -p User --value)
    done < <(loginctl list-sessions --no-legend --no-pager)
    [[ -n $user && -n $uid && -S /run/user/$uid/bus ]]
}
