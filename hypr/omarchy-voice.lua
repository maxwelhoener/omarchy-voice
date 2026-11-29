-- Omarchy Voice: unsichtbare Agenten-Session per Sprache (Daemon: omarchy-voice).
-- F10 halten = sprechen, loslassen = abschicken; Super + F10 = Vorlesen abbrechen.
o.bind_hold("F10", "Omarchy Voice (push-to-talk)", "omarchy-voice talk-start", "Omarchy Voice stop", "omarchy-voice talk-stop")
o.bind("SUPER + F10", "Omarchy Voice: Vorlesen abbrechen", "omarchy-voice hush")
o.bind("SUPER + SHIFT + F10", "Omarchy Voice: Dialogmodus ein/aus", "omarchy-voice dialog")
