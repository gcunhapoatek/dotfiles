#!/usr/bin/env bash
# Workspaces that get a sketchybar pill. Sourced by sketchybarrc and plugins.
# Must mirror `persistent-workspaces` in aerospace/.config/aerospace/aerospace.toml.
# Static (not queried from AeroSpace) so pills exist even when sketchybar
# starts before AeroSpace at login.

export WORKSPACES="1 2 3 4 5 6 7 8 9 10 A B D F G M O P Q R S T V W X Y Z"

# Per-monitor items (space.*.$mon, front_app.$mon) are pre-created for this
# many displays. An item whose display= isn't connected is simply not drawn,
# so hot-plugging needs no reload. 2 matches aerospace.toml's 'secondary'
# assignments, which only resolve on a two-monitor setup.
export MAX_MONITORS=2
