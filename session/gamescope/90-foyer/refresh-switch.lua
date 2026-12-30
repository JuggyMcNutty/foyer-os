-- foyer-os: let gamescope switch an external display (the TV) between the
-- refresh rates its EDID lists for the current resolution, so video can play
-- at its own frame rate (24p films at 24 Hz instead of 3:2 judder at 60 Hz).
--
-- gamescope only does this for internal panels by default. The convar has to
-- be set before the connector is probed, which is why it lives in a startup
-- script and not in a gamescopectl call. Switching only happens on request
-- (gamescopectl debug_set_fps_limit N, sent by foyer's mpv script
-- /usr/lib/foyer/mpv/refresh-switch.lua); otherwise gamescope keeps the
-- highest rate.
--
-- Always set, also with REFRESH_SWITCH=no in session.conf: foyer-app then
-- does not load the mpv script, so nothing asks for a switch, and turning the
-- setting on again (Settings -> Display) needs no new session.
gamescope.convars.drm_allow_dynamic_modes_for_external_display.value = true
info("[foyer] refresh-rate switching available for external displays")
