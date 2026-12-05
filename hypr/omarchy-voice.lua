-- Omarchy Voice: an invisible agent session you talk to (daemon: omarchy-voice).
-- Hold F10 = speak, release = send; Super + F10 = stop reading aloud.
o.bind_hold("F10", "Omarchy Voice (push-to-talk)", "omarchy-voice talk-start", "Omarchy Voice stop", "omarchy-voice talk-stop")
o.bind("SUPER + F10", "Omarchy Voice: stop speaking", "omarchy-voice hush")
