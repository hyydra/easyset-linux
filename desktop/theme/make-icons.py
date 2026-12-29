#!/usr/bin/env python3
"""Generate the easylinux minimalist icon set: one stroke style (rounded caps, 24px grid).

usage: make-icons.py OUTPUT_DIR [--png] [--weather] [--ink #RRGGBB]

Icons go into OUTPUT_DIR/scalable/ (single scalable directory).
With --png, transparent PNGs are exported for every icon in black and white variants
under OUTPUT_DIR/png/{black,white}/<size>/.
--weather also writes an xfce4-weather icon theme (PNGs, transparent) to OUTPUT_DIR/weather.
--ink sets the stroke/fill color for generated SVGs (default #4b5563). Use #2e3436 for
dark icons (light mode) or #ffffff for white icons (dark mode).
"""
import glob
import os
import re
import sys

INK = "#4b5563"
PNG_SIZES = (16, 22, 24, 32, 48, 64, 128, 256)
VARIANTS = {"black": "#000000", "white": "#ffffff"}


def svg(body, ink=INK):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">\n'
            '<g fill="none" stroke="%s" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">%s</g>\n'
            '</svg>\n' % (ink, body))


FOLDER = '<path d="M3 7a2 2 0 0 1 2-2h4.2l2 2.2H19a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>'
DOC = '<path d="M7 3.5h6.5L18 8v11.5a1.5 1.5 0 0 1-1.5 1.5H7a1.5 1.5 0 0 1-1.5-1.5V5A1.5 1.5 0 0 1 7 3.5z"/><path d="M13.5 3.5V8H18"/>'
FOLDER_D = "M3 7a2 2 0 0 1 2-2h4.2l2 2.2H19a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"
# thin 45-degree hatch inside the folder body, clipped to the folder outline
FOLDER_HATCH = ('<defs><clipPath id="fh"><path d="%s"/></clipPath></defs>'
                '<g clip-path="url(#fh)" stroke-width=".55" stroke-opacity=".6" stroke-linecap="butt">%s</g>'
                % (FOLDER_D, "".join('<path d="M%.1f 20.5L%.1f 3.5"/>' % (x, x + 17) for x in [i * 2.4 - 14 for i in range(16)])))
FOLDER_FILLED = FOLDER + FOLDER_HATCH
GRID = ('<rect x="4.5" y="4.5" width="6" height="6" rx="1.5"/><rect x="13.5" y="4.5" width="6" height="6" rx="1.5"/>'
        '<rect x="4.5" y="13.5" width="6" height="6" rx="1.5"/><rect x="13.5" y="13.5" width="6" height="6" rx="1.5"/>')
SPEAKER = '<path d="M4 9.5h3.5l4.5-4v13l-4.5-4H4z"/>'
SHIELD = '<path d="M12 3.2l6.8 2.4v5.2c0 4.4-2.9 7.3-6.8 8.8-3.9-1.5-6.8-4.4-6.8-8.8V5.6z"/>'
REPORT = ('<rect x="5" y="4.5" width="14" height="16.5" rx="2"/>'
          '<rect x="9.5" y="3" width="5" height="3" rx="1"/>'
          '<path d="M8.5 10.5h7M8.5 13.5h7M8.5 16.5h4"/>')


def wifi(level, ink=INK):
    """Three arcs above a dot; 'level' arcs are solid, the rest faint."""
    parts = ['<circle cx="12" cy="18.6" r=".9" fill="%s"/>' % ink]
    for i, r in enumerate((4.6, 8.2, 11.8)):
        d = r * 0.7071
        op = "" if i < level else ' opacity=".28"'
        parts.append('<path d="M%.2f %.2f A%s %s 0 0 1 %.2f %.2f"%s/>' % (12 - d, 18.6 - d, r, r, 12 + d, 18.6 - d, op))
    return "".join(parts)


def volume(level):
    parts = [SPEAKER]
    if level == 0:
        parts.append('<path d="M15.5 9.5l5 5M20.5 9.5l-5 5"/>')
    else:
        parts.append('<path d="M15.2 9.2a4 4 0 0 1 0 5.6"/>')
        if level >= 2:
            parts.append('<path d="M18 6.4a8 8 0 0 1 0 11.2"/>')
    return "".join(parts)


def folder_with(inner):
    return FOLDER_FILLED + inner


def update_waiting():
    """An arrow coming down into a tray: a downloaded update waiting to be installed."""
    return ('<path d="M4.5 15.5v3A1.5 1.5 0 0 0 6 20h12a1.5 1.5 0 0 0 1.5-1.5v-3"/>'
            '<path d="M12 3.5v8.5M8.5 8.8l3.5 3.5 3.5-3.5"/>')


def _glyphs(ink):
    d = {
    "terminal": ('<rect x="3" y="4.5" width="18" height="15" rx="2.5"/><path d="M7.5 10l3 2.5-3 2.5M12.5 15h4"/>',
                 "utilities-terminal org.xfce.terminal xfce4-terminal org.gnome.Ptyxis org.gnome.Terminal gnome-terminal xterm utilities-terminal-symbolic kitty"),
    "files": (FOLDER_FILLED, "system-file-manager org.xfce.thunar Thunar thunar folder inode-directory folder-open folder-visiting folder-new folder-drag-accept org.gnome.Nautilus"),
    "home": ('<path d="M4 11.2l8-6.7 8 6.7M6.2 9.8v9.7h11.6V9.8M10 19.5v-5h4v5"/>', "user-home folder-home"),
    "trash": ('<path d="M5 7h14M9.5 7V5h5v2M7 7l.8 12.5h8.4L17 7M10.5 11v5M13.5 11v5"/>', "user-trash edittrash"),
    "trash-full": ('<path d="M5 7h14M9.5 7V5h5v2M7 7l.8 12.5h8.4L17 7M10.5 11v5M13.5 11v5M8.5 4l2-1.6M15.5 4l-2-1.6"/>', "user-trash-full"),
    "drive": ('<rect x="3.5" y="7.5" width="17" height="9.5" rx="2.5"/><path d="M3.5 13h17"/><circle cx="17" cy="15.1" r=".7" fill="%s"/>' % ink,
              "drive-harddisk drive-harddisk-system drive-harddisk-solidstate computer"),
    "usb": ('<rect x="3.5" y="8.5" width="17" height="7" rx="2"/><path d="M7 12h4"/><circle cx="17" cy="12" r=".7" fill="%s"/>' % ink,
            "drive-removable-media drive-removable-media-usb drive-multidisk drive-optical media-removable media-flash"),
    "browser": ('<circle cx="12" cy="12" r="8.5"/><ellipse cx="12" cy="12" rx="3.8" ry="8.5"/><path d="M3.5 12h17"/>',
                "web-browser internet-web-browser internet xfce4-web-browser applications-internet"),
    "mail": ('<rect x="3" y="5.5" width="18" height="13" rx="2"/><path d="M3.5 7.2l8.5 6.3 8.5-6.3"/>',
             "internet-mail mail-client xfce4-mail-reader mail-message-new emblem-mail"),
    "editor": (DOC + '<path d="M9 12.5h6M9 15.5h6"/>',
               "accessories-text-editor org.xfce.mousepad text-x-generic text-x-script x-office-document applications-office accessories-document-viewer"),
    "calculator": ('<rect x="5.5" y="3" width="13" height="18" rx="2"/><path d="M8.5 6.5h7v3h-7z"/><circle cx="9" cy="13.5" r=".6" fill="%s"/><circle cx="12" cy="13.5" r=".6" fill="%s"/><circle cx="15" cy="13.5" r=".6" fill="%s"/><circle cx="9" cy="17" r=".6" fill="%s"/><circle cx="12" cy="17" r=".6" fill="%s"/><circle cx="15" cy="17" r=".6" fill="%s"/>' % ((ink,) * 6),
                   "accessories-calculator"),
    "monitor": ('<rect x="3" y="4.5" width="18" height="15" rx="2.5"/><path d="M5.5 13h3l2-4.5 3 8 2-3.5h3"/>',
                "utilities-system-monitor org.xfce.taskmanager xfce4-taskmanager"),
    "settings": ('<path d="M4 7h9M17 7h3M4 12h3M11 12h9M4 17h11M19 17h1"/><circle cx="15" cy="7" r="2"/><circle cx="9" cy="12" r="2"/><circle cx="17" cy="17" r="2"/>',
                 "preferences-system preferences-desktop preferences-other xfce4-settings-manager applications-system preferences-desktop-theme preferences-desktop-display preferences-desktop-keyboard preferences-desktop-font preferences-system-network preferences-desktop-peripherals"),
    "search": ('<circle cx="10.5" cy="10.5" r="6"/><path d="M15 15l5 5"/>', "system-search edit-find xfce4-appfinder org.xfce.appfinder"),
    "screenshot": ('<path d="M4 8V5.5A1.5 1.5 0 0 1 5.5 4H8M16 4h2.5A1.5 1.5 0 0 1 20 5.5V8M20 16v2.5a1.5 1.5 0 0 1-1.5 1.5H16M8 20H5.5A1.5 1.5 0 0 1 4 18.5V16"/><circle cx="12" cy="12" r="2.6"/>',
                   "accessories-screenshot-tool org.xfce.screenshooter xfce4-screenshooter applets-screenshooter"),
    "code": ('<path d="M8 8l-4 4 4 4M16 8l4 4-4 4M13.5 6.5l-3 11"/>', "applications-development"),
    "image": ('<rect x="3.5" y="5" width="17" height="14" rx="2"/><circle cx="8.5" cy="10" r="1.6"/><path d="M4 17.5l5.5-4.8 3.5 3 3-2.5 4 3.8"/>',
              "applications-graphics image-x-generic multimedia-photo-viewer multimedia-photo-manager"),
    "play": ('<circle cx="12" cy="12" r="8.5"/><path d="M10 8.6L15.8 12 10 15.4z"/>',
             "applications-multimedia multimedia-audio-player multimedia-video-player media-playback-start video-x-generic audio-x-generic"),
    "chip": ('<rect x="7" y="7" width="10" height="10" rx="2"/><path d="M10 3.5v3.5M14 3.5v3.5M10 17v3.5M14 17v3.5M3.5 10H7M3.5 14H7M17 10h3.5M17 14h3.5"/>',
             "applications-utilities system utilities-archive mintupdate-type-kernel"),
    "toolbox": ('<rect x="3.5" y="8" width="17" height="11" rx="2"/><path d="M9 8V6a1.5 1.5 0 0 1 1.5-1.5h3A1.5 1.5 0 0 1 15 6v2M3.5 13h17"/>',
                "applications-accessories applications-other"),
    "grid": (GRID, "applications-all xfce4-whiskermenu org.xfce.panel.applicationsmenu easylinux-start mintupdate-type-flatpak"),
    "bluetooth": ('<path d="M7 7.5l10 9-5 4.5V3l5 4.5-10 9"/>', "bluetooth blueman blueman-tray bluetooth-active bluetooth-disabled blueman-active"),
    "wired": ('<rect x="5" y="4.5" width="14" height="9" rx="2"/><path d="M9 8h.01M12 8h.01M15 8h.01M12 13.5v3.5M6 17h12M8 17v3M16 17v3"/>', "network-wired nm-device-wired network-idle network-wired-symbolic"),
    "bell": ('<path d="M6.5 16.5v-5a5.5 5.5 0 0 1 11 0v5l1.5 1.5H5zM10 20.5a2 2 0 0 0 4 0"/>', "notification-new notification-message-email preferences-system-notifications"),
    "update": ('<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5v8M8.5 12.5l3.5 3.5 3.5-3.5"/>',
               "livepatch system-software-install"),
    "notify-update": (update_waiting(), "easylinux-update"),
    "shield-update": (SHIELD + '<path d="M12 8.2v5M9.8 11l2.2 2.2 2.2-2.2"/>',
                      "mintupdate mintupdate-updates-available mintupdate-installing"),
    "shield-up": (SHIELD + '<path d="M12 13.2v-5M9.8 10.4l2.2-2.2 2.2 2.2"/>', "mintupdate-release-upgrade"),
    "shield-check": (SHIELD + '<path d="M9.2 11.4l2.1 2.1 3.7-4"/>', "mintupdate-up-to-date mintupdate-type-security"),
    "shield-clock": (SHIELD + '<path d="M12 8.7v3.1l2.2 1.3"/>', "mintupdate-checking"),
    "shield-warning": (SHIELD + '<path d="M12 8.4v3.4M12 14.6h.01"/>', "mintupdate-error"),
    "report": (REPORT, "mintreport"),
    "note": ('<path d="M5 4.5h14v10l-5 5H5z"/><path d="M14 19.5v-5h5M8.5 9h7M8.5 12.5h4"/>', "xfce4-notes-plugin org.xfce.notes xfce4-notes accessories-notes org.xfce.notes.tray org.xfce.notes.menu org.xfce.notes.menu-active org.xfce.notes.logo org.xfce.panel.notes"),
    "clock": ('<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>', "preferences-system-time appointment-soon org.xfce.panel.clock x-office-calendar"),
    "lock": ('<rect x="5" y="10.5" width="14" height="9.5" rx="2"/><path d="M8 10.5V8a4 4 0 0 1 8 0v2.5"/>', "system-lock-screen changes-prevent"),
    "logout": ('<path d="M10 4.5H6A1.5 1.5 0 0 0 4.5 6v12A1.5 1.5 0 0 0 6 19.5h4M14.5 8l4 4-4 4M18.5 12H9.5"/>', "system-log-out"),
    "power": ('<path d="M12 4v8M7 7.2a7.5 7.5 0 1 0 10 0"/>', "system-shutdown system-suspend"),
    "desktop": ('<rect x="3" y="4.5" width="18" height="12" rx="2"/><path d="M9 20h6M12 16.5V20"/>', "user-desktop video-display org.xfce.panel.showdesktop show-desktop"),
    "download": (folder_with('<path d="M12 10.5v5M9.8 13.6l2.2 2.2 2.2-2.2"/>'), "folder-download mintupdate-type-backport"),
    "documents": (folder_with('<path d="M8.5 12.5h7M8.5 15h5"/>'), "folder-documents"),
    "pictures": (folder_with('<circle cx="9.5" cy="12.5" r="1"/><path d="M7 16.2l3-2.5 2 1.6 2.5-2 2.5 2.4"/>'), "folder-pictures"),
    "music": (folder_with('<path d="M10.5 16.2V11l5-1v5.2"/><circle cx="9.3" cy="16.2" r="1.2"/><circle cx="14.3" cy="15.2" r="1.2"/>'), "folder-music"),
    "videos": (folder_with('<path d="M10 11.2L14.6 13.5 10 15.8z"/>'), "folder-videos"),
    "camera": ('<path d="M4 8.5h3l1.5-2h7l1.5 2h3v10H4z"/><circle cx="12" cy="13" r="3"/>', "camera-photo camera-video"),
    "printer": ('<path d="M7 9V4.5h10V9M7 17H5a1.5 1.5 0 0 1-1.5-1.5v-5A1.5 1.5 0 0 1 5 9h14a1.5 1.5 0 0 1 1.5 1.5v5A1.5 1.5 0 0 1 19 17h-2M7 14h10v6H7z"/>', "printer document-print"),
    "keyboard": ('<rect x="3" y="6.5" width="18" height="11" rx="2"/><path d="M6.5 10h.01M9.5 10h.01M12.5 10h.01M15.5 10h.01M18 10h.01M7 14h10"/>', "input-keyboard preferences-desktop-keyboard-shortcuts"),
    "mouse": ('<rect x="7" y="3.5" width="10" height="17" rx="5"/><path d="M12 3.5v6"/>', "input-mouse"),
    "info": ('<circle cx="12" cy="12" r="8.5"/><path d="M12 11v5.5M12 7.8h.01"/>', "dialog-information help-about"),
    "warning": ('<path d="M12 4.5l8.5 15h-17z"/><path d="M12 10v4.5M12 17h.01"/>', "dialog-warning mintupdate-type-unstable"),
    "error": ('<circle cx="12" cy="12" r="8.5"/><path d="M9 9l6 6M15 9l-6 6"/>', "dialog-error"),
    "question": ('<circle cx="12" cy="12" r="8.5"/><path d="M9.7 9.6a2.4 2.4 0 1 1 3.4 2.2c-.7.4-1.1.8-1.1 1.6M12 16.6h.01"/>', "dialog-question help-browser help-contents mintupdate-type-3rd-party"),
    "check": ('<circle cx="12" cy="12" r="8.5"/><path d="M8.2 12.3l2.6 2.6 5-5.4"/>', "dialog-ok emblem-default"),
    "user": ('<circle cx="12" cy="8.5" r="3.6"/><path d="M5 20c.8-3.6 3.6-5.5 7-5.5s6.2 1.9 7 5.5"/>', "system-users user-available avatar-default"),
    "chat": ('<path d="M4 6.5A2 2 0 0 1 6 4.5h12a2 2 0 0 1 2 2V15a2 2 0 0 1-2 2h-6l-4.5 3.5V17H6a2 2 0 0 1-2-2z"/>', "internet-chat internet-group-chat"),
    "archive": ('<rect x="3.5" y="5" width="17" height="4" rx="1"/><path d="M5 9v9.5A1.5 1.5 0 0 0 6.5 20h11a1.5 1.5 0 0 0 1.5-1.5V9M10 13h4"/>', "package-x-generic application-x-archive application-x-compressed-tar mintupdate-type-package"),
    "pdf": (DOC + '<path d="M8.5 15.5c1.5 0 3-1.5 3.5-3.5.4 2 2 3.5 3.5 3.5"/>', "application-pdf"),
    "font": ('<path d="M6 19l6-14 6 14M8.3 14h7.4"/>', "font-x-generic preferences-desktop-font"),
    "exe": ('<rect x="3.5" y="5" width="17" height="14" rx="2"/><path d="M3.5 9h17M6.5 7h.01M9 7h.01"/>', "application-x-executable unknown"),
    }
    d.update(_extra(ink, d))
    return d



# ---- weather, session, window-button, panel-plugin and other XFCE icons -------------------------
CLOUD = '<path d="M7.5 18.5a4 4 0 0 1-.5-7.97A5.5 5.5 0 0 1 17.6 9.8a4.35 4.35 0 0 1-.6 8.7z"/>'
SUN_CORE = '<circle cx="12" cy="12" r="3.8"/>'
SUN_RAYS = ('<path d="M12 3.5v2M12 18.5v2M3.5 12h2M18.5 12h2M6 6l1.4 1.4M16.6 16.6L18 18M18 6l-1.4 1.4M7.4 16.6L6 18"/>')
MOON = '<path d="M19.5 14.6A8 8 0 0 1 9.4 4.5a8 8 0 1 0 10.1 10.1z"/>'


def weather(precip=None, thunder=False, sky=None, night=False):
    """precip: None|'light'|'rain'|'sleet'|'snow'|'fog'; sky: None|'sun'|'part'|'light'|'cloud'."""
    parts = []
    if sky is None and precip is None and not thunder:
        return MOON if night else SUN_CORE + SUN_RAYS
    small = sky == "sun"
    if small:
        # sun/moon peeking out behind the cloud, with a clear gap around the cloud
        parts.append('<mask id="cg"><rect width="24" height="24" fill="#fff"/><g transform="translate(3.8 2.8) scale(.78)" '
                     'fill="#000" stroke="#000" stroke-width="3.6" stroke-linejoin="round">%s</g></mask><g mask="url(#cg)">' % CLOUD)
        if night:
            parts.append('<path d="M10.5 9.2A4.2 4.2 0 0 1 5.3 4a4.2 4.2 0 1 0 5.2 5.2z" transform="translate(.4 .4)"/>')
        else:
            parts.append('<circle cx="7.2" cy="7.2" r="2.3"/><path d="M7.2 2.2v1M2.2 7.2h1M3.7 3.7l.7.7M10.7 3.7l-.7.7"/>')
        parts.append('</g>')
    parts.append('<g transform="translate(3.8 2.8) scale(.78)">%s</g>' % CLOUD)
    if precip == "fog":
        parts.append('<path d="M5 19.5h14M8 22h8"/>')
    elif precip == "snow":
        parts.append('<path d="M9 19.5h.01M12.5 21h.01M16 19.5h.01M10.7 22h.01M14.2 22.5h.01"/>')
    elif precip in ("light", "rain", "sleet") or thunder:
        if thunder:
            parts.append('<path d="M12.6 15.2l-2.4 3.2h3l-1.6 3.1"/>')
        if precip == "light":
            parts.append('<path d="M8.4 19.2l-.8 2"/>' + ('' if thunder else '<path d="M12.4 19.2l-.8 2"/>'))
        elif precip in ("rain", "sleet"):
            parts.append('<path d="M8 18.8l-1 2.6"/><path d="M16.6 18.8l-1 2.6"/>' + ('' if thunder else '<path d="M12.3 18.8l-1 2.6"/>'))
    return "".join(parts)


def _weather_names():
    """xfce4-weather icon-theme names (sun, partlycloud, lightrainthundersun-night, ...) -> body."""
    out = {}
    out["nodata"] = '<circle cx="12" cy="12" r="8.5"/><path d="M9.7 9.6a2.4 2.4 0 1 1 3.4 2.2c-.7.4-1.1.8-1.1 1.6M12 16.6h.01"/>'
    for night in (False, True):
        sfx = "-night" if night else ""
        out["sun" + sfx] = weather(night=night)
        out["partlycloud" + sfx] = weather(sky="sun", night=night)
        out["lightcloud" + sfx] = weather(sky="light", night=night)
        out["cloud" + sfx] = weather(sky="cloud", night=night)
        out["fog" + sfx] = weather(precip="fog", sky="cloud", night=night)
        for p, label in (("light", "lightrain"), ("rain", "rain"), ("sleet", "sleet"), ("snow", "snow")):
            for thunder in (False, True):
                for sun in (False, True):
                    n = label + ("thunder" if thunder else "") + ("sun" if sun else "")
                    out[n + sfx] = weather(precip=p, thunder=thunder, sky="sun" if sun else "cloud", night=night)
    return out


def update_needed(ink):
    """Two update arrows with a solid dot: the system has updates or needs a restart."""
    arrows = '<path d="M4.5 12a7.5 7.5 0 0 1 13-5.1M19.5 12a7.5 7.5 0 0 1-13 5.1M17.8 2.8v4.4h-4.4M6.2 21.2v-4.4h4.4"/>'
    return ('<mask id="badge"><rect width="24" height="24" fill="#fff"/><circle cx="19" cy="19" r="4.6" fill="#000"/></mask>'
            '<g mask="url(#badge)">%s</g>'
            '<circle cx="19" cy="19" r="3.4" fill="%s" stroke="none"/>' % (arrows, ink))


def _extra(ink, base):
    d = {}
    # standard freedesktop weather names (used by GNOME-style and generic weather widgets)
    d["w-clear"] = (weather(), "weather-clear")
    d["w-clear-night"] = (weather(night=True), "weather-clear-night")
    d["w-few"] = (weather(sky="sun"), "weather-few-clouds")
    d["w-few-night"] = (weather(sky="sun", night=True), "weather-few-clouds-night")
    d["w-overcast"] = (weather(sky="cloud"), "weather-overcast")
    d["w-fog"] = (weather(precip="fog", sky="cloud"), "weather-fog")
    d["w-showers"] = (weather(precip="rain", sky="cloud"), "weather-showers weather-showers-scattered weather-freezing-rain")
    d["w-snow"] = (weather(precip="snow", sky="cloud"), "weather-snow")
    d["w-storm"] = (weather(precip="rain", thunder=True, sky="cloud"), "weather-storm")
    d["w-alert"] = ('<path d="M12 4.5l8.5 15h-17z"/><path d="M12 10v4.5M12 17h.01"/>', "weather-severe-alert")
    d["w-none"] = (_weather_names()["nodata"], "weather-none-available")
    d["org.xfce.panel.weather"] = (weather(sky="sun"), "org.xfce.panel.weather xfce4-weather-plugin")

    sun = SUN_CORE + SUN_RAYS
    d["brightness"] = (sun, "display-brightness keyboard-brightness xfce4-brightness")
    d["mic-high"] = ('<rect x="9" y="3.5" width="6" height="11" rx="3"/><path d="M5.8 11.5a6.2 6.2 0 0 0 12.4 0M12 17.7V20.5M9 20.5h6"/>',
                     "microphone-sensitivity-high microphone-sensitivity-medium microphone-sensitivity-low microphone-sensitivity-high-symbolic microphone-sensitivity-medium-symbolic microphone-sensitivity-low-symbolic audio-input-microphone")
    d["mic-muted"] = ('<rect x="9" y="3.5" width="6" height="11" rx="3"/><path d="M5.8 11.5a6.2 6.2 0 0 0 12.4 0M12 17.7V20.5M9 20.5h6M4.5 4.5l15 15"/>', "microphone-sensitivity-muted microphone-sensitivity-muted-symbolic microphone-disabled")
    d["plug"] = ('<path d="M9 3.5v4M15 3.5v4M6.5 7.5h11v3.5a5.5 5.5 0 0 1-11 0zM12 16.5V20.5"/>', "ac-adapter xfce4-battery-plugin uninterruptible-power-supply")
    d["bell-off"] = ('<path d="M6.5 16.5v-5a5.5 5.5 0 0 1 11 0v5l1.5 1.5H5zM10 20.5a2 2 0 0 0 4 0M4.5 4.5l15 15"/>', "notification-disabled notification-disabled-symbolic")
    d["bell-note"] = ('<path d="M6.5 16.5v-5a5.5 5.5 0 0 1 11 0v5l1.5 1.5H5zM10 20.5a2 2 0 0 0 4 0"/>', "org.xfce.notification notification notification-symbolic org.xfce.notification.unread-emblem-symbolic")
    d["mail"] = ('<rect x="3.5" y="5.5" width="17" height="13" rx="2"/><path d="M4 7l8 6 8-6"/>', "mail-unread mail-read mail-message-new stock_mailto xfce-mail xfce-nomail org.xfce.mailreader thunderbird geary evolution kmail claws-mail sylpheed icedove mutt")
    d["mail-new"] = ('<rect x="3.5" y="5.5" width="17" height="13" rx="2"/><path d="M4 7l8 6 8-6"/><circle cx="19" cy="5.5" r="1.6" fill="%s"/>' % ink, "xfce-newmail")
    d["mail-send"] = ('<path d="M20.5 3.5L10.5 13.5M20.5 3.5l-6.5 17-3.5-7-7-3.5z"/>', "mail-send")
    d["globe"] = ('<circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c2.6 2.5 3.8 5.3 3.8 8.5s-1.2 6-3.8 8.5c-2.6-2.5-3.8-5.3-3.8-8.5s1.2-6 3.8-8.5z"/>',
                  "web-browser internet-web-browser org.xfce.webbrowser firefox chromium google-chrome brave opera midori epiphany galeon konqueror qupzilla surf links w3m jumanji vimprobable2 mozilla icecat iceweasel encompass networking_www_section")
    d["terminal2"] = (base["terminal"][0], "org.xfce.terminalemulator terminal-tango Alacritty aterm Eterm nxterm rxvt terminator xfce4-terminal-settings org.xfce.terminal-settings")
    d["files2"] = (FOLDER, "org.xfce.filemanager pcmanfm qtfm xfe")
    d["folder-copy"] = (FOLDER_FILLED + '<path d="M10 11.5h6M13 8.5v6" />', "stock_folder-copy folder-copy")
    d["folder-move"] = (FOLDER_FILLED + '<path d="M9 13h6M13 10.8l2.2 2.2-2.2 2.2"/>', "stock_folder-move folder-move")
    d["folder-remote"] = (FOLDER_FILLED + '<path d="M9 14.2h6M13.2 12.3l1.9 1.9-1.9 1.9"/>', "folder-remote folder-network")
    d["folder-share"] = (FOLDER_FILLED + '<circle cx="9.6" cy="13.5" r="1"/><circle cx="14.4" cy="11.9" r="1"/><circle cx="14.4" cy="15.2" r="1"/><path d="M10.5 13.1l3-1M10.5 13.9l3 1"/>', "folder-publicshare")
    d["folder-templates"] = (FOLDER_FILLED + '<rect x="9" y="11" width="6" height="5.2" rx=".8" stroke-dasharray="1.6 1.6"/>', "folder-templates")
    d["folder-search"] = (FOLDER_FILLED + '<circle cx="11.4" cy="13" r="2"/><path d="M12.9 14.5l2 2"/>', "folder-saved-search")
    d["folder-recent"] = (FOLDER_FILLED + '<circle cx="12" cy="13.6" r="2.7"/><path d="M12 12.2v1.5l1.1.7"/>', "folder-recent")
    d["server"] = ('<rect x="4" y="4.5" width="16" height="6" rx="1.5"/><rect x="4" y="13.5" width="16" height="6" rx="1.5"/><path d="M7.5 7.5h.01M7.5 16.5h.01"/>', "network-server")
    d["update-needed"] = (update_needed(ink), "software-update-available software-update-urgent system-software-update update-notifier")
    d["phone"] = ('<rect x="7" y="3" width="10" height="18" rx="2.5"/><path d="M11 18h2"/>', "phone pda")
    d["tablet"] = ('<rect x="4" y="4.5" width="16" height="15" rx="2.5"/><path d="M11 16.8h2"/>', "tablet")
    d["player"] = ('<circle cx="12" cy="12" r="8.5"/><path d="M10 8.8l5.2 3.2-5.2 3.2z"/>', "multimedia-player")
    d["mouse2"] = (base["mouse"][0] if "mouse" in base else '<rect x="7" y="3.5" width="10" height="17" rx="5"/><path d="M12 3.5v6"/>', "mouse org.xfce.settings.mouse")
    d["kbd2"] = ('<rect x="3" y="6.5" width="18" height="11" rx="2"/><path d="M6.5 10h.01M9.5 10h.01M12.5 10h.01M15.5 10h.01M18 10h.01M7 14h10"/>', "keyboard org.xfce.settings.keyboard org.xfce.panel.xkb")
    d["crosshair"] = ('<circle cx="12" cy="12" r="6"/><path d="M12 3v5M12 16v5M3 12h5M16 12h5"/>', "xc_crosshair-symbolic xc_crosshair")
    d["thermo"] = ('<path d="M10 14.2V5.5a2 2 0 0 1 4 0v8.7a4 4 0 1 1-4 0zM12 9v8"/>', "xfce-sensors xfce4-sensors-plugin sensors-applet temperature-symbolic")
    d["clip"] = ('<rect x="5.5" y="5.5" width="13" height="15" rx="2"/><path d="M9.5 5.5v-1a1 1 0 0 1 1-1h3a1 1 0 0 1 1 1v1M8.5 11h7M8.5 14.5h5"/>', "xfce4-clipman-plugin clipman-symbolic edit-paste-symbolic")
    d["timer"] = ('<circle cx="12" cy="13" r="7.5"/><path d="M12 8.8V13l2.8 1.6M9.5 3.5h5M12 3.5v2"/>', "xfce4-timer-plugin appointment")
    d["cpu"] = ('<rect x="7" y="7" width="10" height="10" rx="2"/><path d="M10 3.5v3.5M14 3.5v3.5M10 17v3.5M14 17v3.5M3.5 10H7M3.5 14H7M17 10h3.5M17 14h3.5"/><path d="M10 14l1.4-2 1.2 1.2L14 11"/>',
                "org.xfce.panel.cpugraph org.xfce.panel.systemload xfce4-cpufreq-plugin xfce4-cpugraph-plugin xfce4-systemload-plugin")
    d["net"] = ('<path d="M7 20.5V6M7 6l-3 3M7 6l3 3M17 3.5V18M17 18l-3-3M17 18l3-3"/>', "org.xfce.panel.netload xfce4-netload-plugin")
    d["disk"] = ('<rect x="3.5" y="7.5" width="17" height="9.5" rx="2.5"/><path d="M3.5 13h17"/><circle cx="17" cy="15.1" r=".7" fill="%s"/>' % ink, "xfce4-fsguard-plugin xfce4-fsguard-plugin-warning xfce4-fsguard-plugin-urgent")
    d["pager"] = ('<rect x="3.5" y="5.5" width="7.5" height="5.5" rx="1"/><rect x="13" y="5.5" width="7.5" height="5.5" rx="1"/><rect x="3.5" y="13" width="7.5" height="5.5" rx="1"/><rect x="13" y="13" width="7.5" height="5.5" rx="1"/>', "org.xfce.panel.pager org.xfce.workspaces preferences-desktop-workspaces")
    d["tasks"] = ('<rect x="3.5" y="4.5" width="17" height="4" rx="1.2"/><rect x="3.5" y="10" width="17" height="4" rx="1.2"/><rect x="3.5" y="15.5" width="17" height="4" rx="1.2"/>', "org.xfce.panel.tasklist org.xfce.panel.windowmenu")
    d["launcher"] = ('<rect x="4" y="4" width="16" height="16" rx="3.5"/><path d="M9 12h6M12 9v6"/>', "org.xfce.panel.launcher org.xfce.panel.directorymenu org.xfce.panel.actions org.xfce.panel org.xfce.panel.separator")
    d["tray"] = ('<rect x="3.5" y="14.5" width="17" height="5.5" rx="1.5"/><path d="M7 17.2h.01M10.5 17.2h.01M14 17.2h.01"/><path d="M12 3.5v8M9 8.5l3 3 3-3"/>', "org.xfce.panel.systray")
    d["menu"] = ('<path d="M4.5 7h15M4.5 12h15M4.5 17h15"/>', "org.xfce.panel.whiskermenu xfce-wm-menu")
    d["genmon"] = ('<path d="M7.5 8.5L3.5 12l4 3.5M16.5 8.5l4 3.5-4 3.5M13.5 6.5l-3 11"/>', "org.xfce.genmon xfce4-genmon-plugin")
    d["settings"] = ('<circle cx="12" cy="12" r="3"/><path d="M12 3.5v2.3M12 18.2v2.3M3.5 12h2.3M18.2 12h2.3M6 6l1.6 1.6M16.4 16.4L18 18M18 6l-1.6 1.6M7.6 16.4L6 18"/>',
                     "org.xfce.settings.manager org.xfce.settings.editor org.xfce.settings.default-applications org.xfce.settings.accessibility xfce-settings preferences-system")
    d["appearance"] = ('<circle cx="12" cy="12" r="8.5"/><path d="M12 3.5a8.5 8.5 0 0 0 0 17z" fill="%s"/>' % ink, "org.xfce.settings.appearance org.xfce.settings.color")
    d["display"] = ('<rect x="3" y="4.5" width="18" height="12" rx="2"/><path d="M9 20h6M12 16.5V20"/>', "org.xfce.settings.display xfce-display-profile xfwm4-default")
    d["display-mirror"] = ('<rect x="3" y="5.5" width="11" height="8" rx="1.5"/><rect x="10" y="10.5" width="11" height="8" rx="1.5"/>', "xfce-display-mirror")
    for side, (a, b) in {"left": ('<rect x="3" y="6.5" width="8" height="11" rx="1.5"/><rect x="13" y="6.5" width="8" height="11" rx="1.5"/><path d="M9 3.5L6 6.5"/>', None),
                         "right": ('<rect x="3" y="6.5" width="8" height="11" rx="1.5"/><rect x="13" y="6.5" width="8" height="11" rx="1.5"/>', None)}.items():
        pass
    d["display-ext-h"] = ('<rect x="2.5" y="7" width="8.5" height="10" rx="1.5"/><rect x="13" y="7" width="8.5" height="10" rx="1.5"/>', "xfce-display-left xfce-display-right xfce-display-extend-left xfce-display-extend-right")
    d["display-ext-v"] = ('<rect x="6.5" y="2.5" width="11" height="8" rx="1.5"/><rect x="6.5" y="13.5" width="11" height="8" rx="1.5"/>', "xfce-display-extend-up xfce-display-extend-down")
    d["session"] = ('<path d="M12 4v8M7 7.2a7.5 7.5 0 1 0 10 0"/>', "org.xfce.session xfsm-shutdown")
    d["reboot"] = ('<path d="M19.5 12a7.5 7.5 0 1 1-2.2-5.3M19.5 4.5v4h-4"/>', "xfsm-reboot system-reboot")
    d["sleep"] = (MOON, "xfsm-suspend xfsm-hibernate org.xfce.powermanager")
    d["lock2"] = (base["lock"][0], "xfsm-lock")
    d["logout2"] = (base["logout"][0], "xfsm-logout")
    d["switch"] = ('<circle cx="9" cy="8.5" r="3"/><path d="M3.5 19c.6-3 2.8-4.6 5.5-4.6M14.5 12.5h6M18 10l2.5 2.5L18 15M20.5 17.5h-6M17 15l-2.5 2.5L17 20"/>', "xfsm-switch-user")
    d["wm-close"] = ('<path d="M6.5 6.5l11 11M17.5 6.5l-11 11"/>', "xfce-wm-close window-close")
    d["wm-max"] = ('<rect x="5.5" y="5.5" width="13" height="13" rx="1.5"/>', "xfce-wm-maximize window-maximize")
    d["wm-unmax"] = ('<rect x="5.5" y="8.5" width="10" height="10" rx="1.5"/><path d="M8.5 8.5v-3h10v10h-3"/>', "xfce-wm-unmaximize window-restore")
    d["wm-min"] = ('<path d="M6 17.5h12"/>', "xfce-wm-minimize window-minimize")
    d["wm-shade"] = ('<path d="M6 7h12M9 12l3 3 3-3"/>', "xfce-wm-shade")
    d["wm-unshade"] = ('<path d="M6 17h12M9 12l3-3 3 3"/>', "xfce-wm-unshade")
    d["wm-stick"] = ('<path d="M12 4l4 4-1.5 1.5v3.5l2 2H7.5l2-2V9.5L8 8zM12 15v5"/>', "xfce-wm-stick xfce-wm-unstick")
    d["xfwm"] = ('<rect x="3.5" y="4.5" width="17" height="15" rx="2"/><path d="M3.5 9h17"/>', "org.xfce.xfwm4 org.xfce.xfwm4-tweaks xfwm4")
    d["desktop2"] = (base["desktop"][0], "org.xfce.xfdesktop")
    d["about"] = (base["info"][0], "org.xfce.about")
    d["dictionary"] = ('<path d="M6 4.5h11.5a1.5 1.5 0 0 1 1.5 1.5v13H7.5A1.5 1.5 0 0 1 6 17.5zM6 17.5A1.5 1.5 0 0 1 7.5 16H19M9.5 9h6"/>', "org.xfce.Dictionary xfce4-dict")
    d["picture"] = ('<rect x="3.5" y="5" width="17" height="14" rx="2"/><circle cx="9" cy="10" r="1.5"/><path d="M4 17l5-4.5 3.5 3 3-2.5 4.5 4"/>', "org.xfce.ristretto org.xfce.tumbler org.xfce.volman")
    d["burn"] = ('<circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="2.3"/><path d="M12 3.5v0"/>', "stock_xfburn stock_xfburn-audio-cd stock_xfburn-audio-copy stock_xfburn-blank-cdrw stock_xfburn-burn-cd stock_xfburn-data-copy stock_xfburn-format-dvdrw stock_xfburn-import-session stock_xfburn-new-data-composition xfburn")
    d["tap"] = (base["archive"][0] if "archive" in d else '<rect x="3.5" y="5" width="17" height="4" rx="1"/><path d="M5 9v9.5A1.5 1.5 0 0 0 6.5 20h11a1.5 1.5 0 0 0 1.5-1.5V9M10 13h4"/>', "tap-create tap-extract tap-extract-to")
    d["debian"] = ('<circle cx="12" cy="12" r="8.5"/><path d="M14.5 8.5a3.5 3.5 0 1 0-1.2 5.8"/>', "debian xfce4-logo")
    return d


GLYPHS = _glyphs(INK)


def battery(percent, charging, symbolic=False, missing=False, ink=None):
    if ink is None:
        ink = "#2e3436" if symbolic else INK
    bolt = "12.8,4.6 7.2,12.6 11,12.6 10.2,19.4 16.2,10.8 12.2,10.8"
    parts = ['<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">']
    if charging and not missing:
        # the bolt is solid and cuts a clear gap out of the battery behind it
        parts.append('<mask id="gap"><rect width="24" height="24" fill="#fff"/>'
                     '<polygon points="%s" fill="#000" stroke="#000" stroke-width="2.6" stroke-linejoin="round"/></mask>' % bolt)
        parts.append('<g mask="url(#gap)">')
    parts += ['<rect x="1.5" y="6.5" width="18" height="11" rx="2.5" fill="none" stroke="%s" stroke-width="1.5"/>' % ink,
              '<rect x="20.5" y="10" width="2" height="4" rx="1" fill="%s"/>' % ink]
    if missing:
        parts.append('<path d="M7 9.5l7 5M14 9.5l-7 5" stroke="%s" stroke-width="1.4" stroke-linecap="round"/>' % ink)
    elif percent > 0:
        parts.append('<rect x="3.5" y="8.5" width="%.2f" height="7" rx="1" fill="%s"/>' % (max(1.2, 14.0 * percent / 100.0), ink))
    if charging and not missing:
        parts.append('</g>')
        parts.append('<polygon points="%s" fill="%s" stroke="%s" stroke-width=".6" stroke-linejoin="round"/>' % (bolt, ink, ink))
    parts.append('</svg>')
    return "\n".join(parts) + "\n"


def png_renderer_available():
    """True when GdkPixbuf can actually render SVG, not just import gi.

    CI images often ship python3-gi without the librsvg gdk-pixbuf loader, so a
    successful import is not enough: try a tiny render. Without this the icon
    tarball was never produced in GitHub Actions and the whole test job failed.
    """
    try:
        import gi
        gi.require_version('GdkPixbuf', '2.0')
        from gi.repository import GdkPixbuf
        loader = GdkPixbuf.PixbufLoader.new_with_type('svg')
        loader.write(b'<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"></svg>')
        loader.close()
        return loader.get_pixbuf() is not None
    except Exception:
        return False


def render_png(svg_text, out_path, size):
    try:
        import gi
        gi.require_version('GdkPixbuf', '2.0')
        from gi.repository import GdkPixbuf
    except Exception as e:
        raise SystemExit("PNG export needs python3-gi (GdkPixbuf): %s" % e)
    loader = GdkPixbuf.PixbufLoader.new_with_type('svg')
    loader.set_size(size, size)
    loader.write(svg_text.encode('utf-8'))
    loader.close()
    pb = loader.get_pixbuf()
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    pb.savev(out_path, 'png', [], [])


SHAPES = re.compile(r'<(/?)(svg|g|mask|clipPath|defs|path|rect|circle|ellipse|polygon|polyline|line)\b([^<>]*?)(/?)>')


# The outlines that the masks above cut out, widened by the gap. GTK 4.22 paints everything inside a
# <mask> in the icon color too, which leaves the icon half faded; a clip path has no color to change.
CUTOUTS = {
    "gap": "M14.09 4.73A1.3 1.3 0 0 0 11.73 3.85L6.13 11.85A1.3 1.3 0 0 0 7.2 13.9L9.54 13.9L8.91 19.25"
           "A1.3 1.3 0 0 0 11.27 20.14L17.27 11.54A1.3 1.3 0 0 0 16.2 9.5L13.63 9.5z",
    "badge": "M13.6 19a5.4 5.4 0 1 0 10.8 0a5.4 5.4 0 1 0-10.8 0z",
    "cg": "M9.65 18.63A4.52 4.52 0 0 1 8.14 9.84A5.69 5.69 0 0 1 18.52 9.2A4.8 4.8 0 0 1 17.06 18.63z",
}


def masks_to_clips(text):
    """Replace the known knock-out masks by clip paths of the same shape."""
    for name, outline in CUTOUTS.items():
        text = re.sub(r'<mask id="%s">.*?</mask>' % name,
                      '<clipPath id="%s"><path clip-rule="evenodd" d="M0 0h24v24H0z%s"/></clipPath>' % (name, outline),
                      text, flags=re.S)
        text = text.replace('mask="url(#%s)"' % name, 'clip-path="url(#%s)"' % name)
    return text


def keep_fill(text):
    """Make a symbolic icon survive GTK's recoloring.

    For *-symbolic icons GTK forces a fill and "stroke: none" (!important) onto the shapes, which
    turns outline icons into solid blobs. An inline !important style wins over that, so state each
    shape's intended fill and stroke (its own, or inherited from its group) on the shape itself.
    GTK 4.22 draws symbolic icons itself and ignores that style: it fills every shape and drops the
    strokes, unless the shape has the classes transparent-fill and foreground-stroke.
    """
    stack = [("#000000", "none")]

    def one(m):
        closing, tag, attrs, selfclosing = m.groups()
        if closing:
            if tag in ("svg", "g", "mask", "clipPath", "defs") and len(stack) > 1:
                stack.pop()
            return m.group(0)
        fill, stroke = stack[-1]
        own_fill = re.search(r'\sfill="([^"]*)"', attrs)
        own_stroke = re.search(r'\sstroke="([^"]*)"', attrs)
        fill = own_fill.group(1) if own_fill else fill
        stroke = own_stroke.group(1) if own_stroke else stroke
        if tag in ("svg", "g", "mask", "clipPath", "defs"):
            if not selfclosing:
                stack.append((fill, stroke))
            return m.group(0)
        if "style=" in attrs:
            return m.group(0)
        classes = "transparent-fill" if fill == "none" else "foreground-fill"
        if stroke != "none":
            classes += " foreground-stroke"
        return '<%s%s class="%s" style="fill:%s !important;stroke:%s !important"%s>' % (
            tag, attrs, classes, fill, stroke, selfclosing)

    return SHAPES.sub(one, masks_to_clips(text))


def protect_symbolic(out):
    """Apply keep_fill to every *-symbolic.svg below OUTPUT_DIR (also ones written by others)."""
    for root, _, files in os.walk(out):
        for name in files:
            if name.endswith("-symbolic.svg"):
                path = os.path.join(root, name)
                with open(path) as f:
                    text = f.read()
                with open(path, "w") as f:
                    f.write(keep_fill(text))


def write_weather_theme(out, ink):
    """An icon theme for the xfce4-weather panel plugin: transparent PNGs in 22/48/128 + theme.info."""
    base = os.path.join(out, "weather")
    for size in (22, 48, 128):
        for name, body in _weather_names().items():
            render_png(svg(body, ink), os.path.join(base, str(size), name + ".png"), size)
    with open(os.path.join(base, "theme.info"), "w") as f:
        f.write("Name=easylinux\nAuthor=easyset linux\nDescription=Line weather icons with a transparent background\nLicense=GPL-3\n")


# system notices and the screenshot tool keep our glyph even if a menu entry names them
KEEP_OURS = {"software-update-available", "software-update-urgent", "system-software-update", "update-notifier",
             "org.xfce.screenshooter"}


SYSTEM_ENTRIES = {"Settings", "DesktopSettings", "X-XFCE-SettingsDialog", "X-Xfce-Toplevel", "TrayIcon", "TerminalEmulator"}


def original_icons(share_dirs=None):
    """{icon name: file} of the logos installed apps ship themselves (those shown in the menus)."""
    if share_dirs is None:
        env = os.environ.get("ES_SHARE_DIRS")
        share_dirs = env.split(":") if env else [os.path.expanduser("~/.local/share"), "/usr/local/share", "/usr/share",
                                                 "/var/lib/flatpak/exports/share"]
    names, system = set(), set()
    for share in share_dirs:
        for path in glob.glob(os.path.join(share, "applications", "*.desktop")):
            try:
                with open(path, encoding="utf-8", errors="replace") as f:
                    entry = f.read().split("[Desktop Entry]", 1)[-1].split("\n[", 1)[0]
            except OSError:
                continue
            keys = dict(line.split("=", 1) for line in entry.splitlines() if "=" in line)
            name = keys.get("Icon", "").strip()
            if name and "/" not in name and not name.endswith("-symbolic") \
                    and keys.get("NoDisplay", "").strip() != "true" and name not in KEEP_OURS:
                # settings panels, terminals, tray helpers and "preferred application" shortcuts are not apps
                (system if SYSTEM_ENTRIES & set(keys.get("Categories", "").split(";")) else names).add(name)
    names -= system

    def size(path):
        part = path.split(os.sep)[-3].split("x")[0]
        return 100000 if part == "scalable" else int(part) if part.isdigit() else 0

    found = {}
    for name in sorted(names):
        for share in share_dirs:
            hits = [h for h in glob.glob(os.path.join(share, "icons", "hicolor", "*", "apps", glob.escape(name) + ".*"))
                    if h.endswith((".svg", ".png"))]
            hits = sorted(hits, key=size, reverse=True) or \
                [h for h in (os.path.join(share, "pixmaps", name + e) for e in (".svg", ".png", ".xpm")) if os.path.exists(h)]
            if hits:
                found[name] = hits[0]
                break
    return found


def link_originals(d, originals):
    """Point the theme at the apps' own logos (also wins over the inherited elementary icons)."""
    for name, path in originals.items():
        for old in (name + ".svg", name + ".png", name + ".xpm"):
            if os.path.lexists(os.path.join(d, old)):
                os.remove(os.path.join(d, old))
        os.symlink(path, os.path.join(d, name + os.path.splitext(path)[1]))


def main(out, make_png=False, ink=INK, weather_theme=False, originals=False):
    if make_png and not png_renderer_available():
        print("warning: SVG->PNG renderer unavailable (need python3-gi, "
              "gir1.2-gdkpixbuf-2.0 and librsvg2-common); building SVG-only icons",
              file=sys.stderr)
        make_png = False
    d = os.path.join(out, "scalable")
    os.makedirs(d, exist_ok=True)
    written = set()
    png_items = []  # (name, body, is_battery_tuple_or_None)

    def put(name, text, body_for_png=None):
        with open(os.path.join(d, name + ".svg"), "w") as f:
            f.write(text)
        written.add(name)
        if make_png and body_for_png is not None:
            png_items.append((name, body_for_png))

    # body_for_png is the inner body (no outer svg) so we can recolor for variants
    glyphs = _glyphs(ink)
    for body, names in glyphs.values():
        for n in names.split():
            # png recolor source uses INK-based body
            src_body = body.replace('fill="%s"' % ink, 'fill="%s"' % INK) if ink != INK else body
            put(n, svg(body, ink), src_body)
            put(n + "-symbolic", svg(body, ink), src_body)
    put("system-reboot-symbolic", svg(update_needed(ink), ink), update_needed(ink))
    # status icons with levels
    for lvl, name in enumerate(("none", "weak", "ok", "good", "excellent")):
        for suffix in ("", "-symbolic"):
            body = wifi(min(lvl, 3), INK)  # placeholder ink, recolored for png
            nm = "network-wireless-signal-%s%s" % (name, suffix)
            put(nm, svg(wifi(min(lvl, 3), ink), ink), ("wifi", min(lvl, 3)))
    put("network-wireless", svg(wifi(3, ink), ink), ("wifi", 3))
    put("network-wireless-symbolic", svg(wifi(3, ink), ink), ("wifi", 3))
    put("network-wireless-disconnected", svg(wifi(0, ink), ink), ("wifi", 0))
    put("network-wireless-offline-symbolic", svg(wifi(0, ink), ink), ("wifi", 0))
    for name, lvl in (("muted", 0), ("low", 1), ("medium", 2), ("high", 3)):
        body = volume(min(lvl, 3))
        for suffix in ("", "-symbolic"):
            put("audio-volume-%s%s" % (name, suffix), svg(body, ink), body)
    # batteries
    def put_battery(name, percent, charging, symbolic=False, missing=False):
        put(name, battery(percent, charging, symbolic=False, missing=missing, ink=ink))
        if make_png:
            for variant, v_ink in VARIANTS.items():
                for size in PNG_SIZES:
                    render_png(battery(percent, charging, symbolic=False, missing=missing, ink=v_ink),
                               os.path.join(out, "png", variant, str(size), name + ".png"), size)
    for n, p in {"empty": 0, "caution": 15, "low": 35, "good": 70, "full": 100}.items():
        put_battery("battery-%s" % n, p, False); put_battery("battery-%s-charging" % n, p, True)
    for n, p in {"critical": 10, "low": 30, "ok": 70, "full": 100}.items():
        put_battery("xfce4-battery-%s" % n, p, False); put_battery("xfce4-battery-%s-charging" % n, p, True)
    put_battery("battery-full-charged", 100, True); put_battery("battery-missing", 0, False, missing=True)
    for lvl in range(0, 101, 10):
        put_battery("battery-level-%d-symbolic" % lvl, lvl, False, True)
        put_battery("battery-level-%d-charging-symbolic" % lvl, lvl, True, True)
    put_battery("battery-level-100-charged-symbolic", 100, True, True)
    put_battery("battery-missing-symbolic", 0, False, True, missing=True)

    # export PNG variants (transparent) for all collected glyph icons
    if make_png:
        for name, body in png_items:
            for variant, v_ink in VARIANTS.items():
                if isinstance(body, tuple) and body[0] == "wifi":
                    text = svg(wifi(body[1], v_ink), v_ink)
                else:
                    # recolor fixed fills in body (drive/usb/calculator dots use INK constant in source)
                    b = body.replace('fill="%s"' % INK, 'fill="%s"' % v_ink)
                    text = svg(b, v_ink)
                for size in PNG_SIZES:
                    render_png(text, os.path.join(out, "png", variant, str(size), name + ".png"), size)

    protect_symbolic(out)
    if originals:
        link_originals(d, original_icons())
    if weather_theme:
        write_weather_theme(out, ink)

    print(len(written))


if __name__ == "__main__":
    args = sys.argv[1:]
    make_png = "--png" in args
    args = [a for a in args if a != "--png"]
    weather_theme = "--weather" in args
    args = [a for a in args if a != "--weather"]
    originals = "--originals" in args
    args = [a for a in args if a != "--originals"]
    ink = INK
    if "--ink" in args:
        i = args.index("--ink")
        ink = args[i + 1]
        args = args[:i] + args[i + 2:]
    main(args[0], make_png=make_png, ink=ink, weather_theme=weather_theme, originals=originals)
