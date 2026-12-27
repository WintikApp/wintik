# dmgbuild settings: how the installer window looks. Used by package.sh.
app = defines["app"]
name = defines["name"]
format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
background = "Resources/dmg/background.png"  # dmgbuild adds background@2x.png by itself
window_rect = ((300, 300), (640, 448))  # height includes the title bar
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
arrange_by = None
icon_size = 128
text_size = 14
icon_locations = {f"{name}.app": (170, 215), "Applications": (470, 215)}
