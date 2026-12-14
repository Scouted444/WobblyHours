extends Control
## Wobbly Hours Launcher. Installed by WobblyHoursSetup.exe (or unzipped), it lives next to the game:
##
##   Wobbly Hours/
##     WobblyLauncher.exe        <- this
##     launcher.json             <- {"url": "<link to latest.json>"} (optional: built-in default)
##     launcher_settings.json    <- auto-update / close-on-play choices
##     game/WobblyHours.exe      <- the game (+ .pck, version.txt)
##     Uninstall.exe             <- when installed with Setup
##
## On start it reads latest.json, shows what's new (the GitHub release notes), and keeps the game up to
## date: downloads the new build (speed + time left), checks it (size + SHA-256), unpacks it next to the
## old one and only then swaps them, so an interrupted update never leaves a broken game. It also
## updates itself when a newer launcher is published. One big button does the right thing:
## INSTALL / UPDATE / PLAY.

const LAUNCHER_VERSION := "2.0"   # bump when the launcher itself changes (it then updates itself)
const DEFAULT_URL := "https://github.com/scouted444/wobblyhours/releases/latest/download/latest.json"
const DEFAULT_REPO := "Scouted444/WobblyHours"
const GAME_DIR := "game"
const GAME_EXE := "WobblyHours.exe"
const SELF_EXE := "WobblyLauncher.exe"

const BG := Color(0.11, 0.08, 0.21)
const PANEL := Color(0.17, 0.12, 0.3)
const YEL := Color(1.0, 0.85, 0.3)
const PINK := Color(1.0, 0.45, 0.63)
const INK := Color(0.12, 0.08, 0.2)
const GOOD := Color(0.45, 0.9, 0.55)
const BLUE := Color(0.4, 0.78, 1.0)

var _root := ""
var _installed := ""          # game/version.txt ("" = not installed, "?" = unknown)
var _latest := {}
var _settings := {"auto_update": true, "close_on_play": true}
var _job := ""                # "" | "manifest" | "game" | "launcher" | "notes"
var _zip_path := ""
var _dl_t0 := 0
var _dl_samples: Array = []
var _smoke := false

var _http: HTTPRequest
var _http_notes: HTTPRequest
var _main: Button
var _status: Label
var _detail: Label
var _bar: ProgressBar
var _ver_installed: Label
var _ver_latest: Label
var _notes: RichTextLabel
var _settings_box: PanelContainer
var _url_edit: LineEdit
var _wobble_t := 0.0
var _title: Label

func _ready() -> void:
	_root = (OS.get_executable_path().get_base_dir() if OS.has_feature("template") else ProjectSettings.globalize_path("res://")).trim_suffix("/")
	_smoke = "--smoke" in OS.get_cmdline_user_args()
	_load_settings()
	_cleanup_leftovers()
	_build_ui()
	_http = HTTPRequest.new()
	_http.timeout = 30.0
	_http.use_threads = true
	add_child(_http)
	_http_notes = HTTPRequest.new()
	_http_notes.timeout = 15.0
	add_child(_http_notes)
	_refresh_installed()
	_check()
	_fetch_notes()
	if _smoke:
		get_tree().create_timer(20.0).timeout.connect(func():
			print("LAUNCHER SMOKE: installed='%s' latest='%s' status='%s' notes=%d chars" % [_installed, str(_latest.get("version", "")), _status.text, _notes.get_parsed_text().length()])
			print("LAUNCHER SMOKE DONE")
			get_tree().quit())

# ============================================================================ UI
func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = BG
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in 3:   # diagonal stripes
		var st := ColorRect.new()
		st.color = Color(PINK.r, PINK.g, PINK.b, 0.07 + i * 0.03)
		st.position = Vector2(-300, 380 + i * 70)
		st.size = Vector2(1700, 34 - i * 8)
		st.rotation = -0.22
		add_child(st)

	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 28)
	add_child(m)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	m.add_child(cols)

	# ---- left: logo + what's new
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.45
	left.add_theme_constant_override("separation", 12)
	cols.add_child(left)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	left.add_child(head)
	var ic := TextureRect.new()
	var tex := load("res://icon.png") as Texture2D
	if tex != null:
		ic.texture = tex
	ic.custom_minimum_size = Vector2(72, 72)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(ic)
	_title = Label.new()
	_title.text = "WOBBLY HOURS"
	_title.add_theme_font_size_override("font_size", 48)
	_title.add_theme_color_override("font_color", YEL)
	_title.add_theme_color_override("font_outline_color", Color(0.45, 0.1, 0.35))
	_title.add_theme_constant_override("outline_size", 14)
	_title.pivot_offset = Vector2(200, 30)
	head.add_child(_title)

	var news := _panel()
	news.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(news)
	var nbox := VBoxContainer.new()
	nbox.add_theme_constant_override("separation", 6)
	news.add_child(nbox)
	nbox.add_child(_label("WHAT'S NEW", 16, YEL))
	_notes = RichTextLabel.new()
	_notes.bbcode_enabled = true
	_notes.fit_content = false
	_notes.scroll_active = true
	_notes.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_notes.add_theme_font_size_override("normal_font_size", 14)
	_notes.add_theme_font_size_override("bold_font_size", 16)
	_notes.add_theme_color_override("default_color", Color(1, 1, 1, 0.85))
	_notes.text = "[i]Loading the latest news...[/i]"
	_notes.meta_clicked.connect(func(meta: Variant): OS.shell_open(str(meta)))
	nbox.add_child(_notes)

	# ---- right: status card + the one big button
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 12)
	cols.add_child(right)
	var card := _panel()
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(card)
	var cbox := VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 8)
	card.add_child(cbox)
	var vrow := GridContainer.new()
	vrow.columns = 2
	vrow.add_theme_constant_override("h_separation", 12)
	cbox.add_child(vrow)
	vrow.add_child(_label("Installed", 14, Color(1, 1, 1, 0.6)))
	_ver_installed = _label("-", 14, Color.WHITE)
	vrow.add_child(_ver_installed)
	vrow.add_child(_label("Latest", 14, Color(1, 1, 1, 0.6)))
	_ver_latest = _label("checking...", 14, Color.WHITE)
	vrow.add_child(_ver_latest)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cbox.add_child(gap)
	_status = _label("", 18, GOOD)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cbox.add_child(_status)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(0, 16)
	_bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = BLUE
	fill.set_corner_radius_all(8)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0, 0, 0, 0.35)
	track.set_corner_radius_all(8)
	_bar.add_theme_stylebox_override("fill", fill)
	_bar.add_theme_stylebox_override("background", track)
	_bar.visible = false
	cbox.add_child(_bar)
	_detail = _label("", 13, Color(1, 1, 1, 0.6))
	_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cbox.add_child(_detail)
	_main = _big_button("PLAY", GOOD)
	_main.pressed.connect(_on_main)
	cbox.add_child(_main)

	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 6)
	right.add_child(tools)
	for e in [["Settings", _toggle_settings], ["Game folder", _open_folder], ["Repair", _repair]]:
		var b := _small_button(str(e[0]))
		b.pressed.connect(e[1])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tools.add_child(b)

	# ---- settings (drops over the status card)
	_settings_box = _panel()
	_settings_box.visible = false
	right.add_child(_settings_box)
	right.move_child(_settings_box, 0)
	var sbox := VBoxContainer.new()
	sbox.add_theme_constant_override("separation", 6)
	_settings_box.add_child(sbox)
	sbox.add_child(_label("SETTINGS", 16, YEL))
	var auto := CheckBox.new()
	auto.text = "Update the game automatically"
	auto.button_pressed = bool(_settings["auto_update"])
	auto.toggled.connect(func(on: bool):
		_settings["auto_update"] = on
		_save_settings())
	sbox.add_child(auto)
	var close := CheckBox.new()
	close.text = "Close the launcher when the game starts"
	close.button_pressed = bool(_settings["close_on_play"])
	close.toggled.connect(func(on: bool):
		_settings["close_on_play"] = on
		_save_settings())
	sbox.add_child(close)
	var zip := _small_button("Install from a zip...")
	zip.pressed.connect(_pick_zip)
	sbox.add_child(zip)
	sbox.add_child(_label("Update link (leave empty for the official one):", 12, Color(1, 1, 1, 0.6)))
	_url_edit = LineEdit.new()
	_url_edit.placeholder_text = DEFAULT_URL
	_url_edit.text = _custom_url()
	_url_edit.text_submitted.connect(func(t: String):
		_save_url(t.strip_edges())
		_check())
	sbox.add_child(_url_edit)
	if FileAccess.file_exists(_root + "/Uninstall.exe"):
		var un := _small_button("Uninstall Wobbly Hours...")
		un.add_theme_color_override("font_color", Color(1, 0.65, 0.6))
		un.pressed.connect(func():
			OS.create_process(_root + "/Uninstall.exe", [])
			get_tree().quit())
		sbox.add_child(un)
	sbox.add_child(_label("Launcher %s" % LAUNCHER_VERSION, 11, Color(1, 1, 1, 0.4)))

func _process(delta: float) -> void:
	_wobble_t += delta
	if _title != null:
		_title.rotation = sin(_wobble_t * 1.6) * 0.025
	if _job == "game" or _job == "launcher":
		_show_progress()

func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(PANEL.r, PANEL.g, PANEL.b, 0.92)
	sb.set_corner_radius_all(14)
	sb.set_border_width_all(2)
	sb.border_color = Color(1, 1, 1, 0.08)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	p.add_theme_stylebox_override("panel", sb)
	return p

func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l

func _big_button(text: String, col: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 72)
	b.add_theme_font_size_override("font_size", 32)
	_paint(b, col)
	return b

func _paint(b: Button, col: Color) -> void:
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = col.lightened(0.18) if st == "hover" else (col.darkened(0.25) if st == "pressed" else (col.darkened(0.55) if st == "disabled" else col))
		sb.set_corner_radius_all(16)
		sb.set_border_width_all(3)
		sb.border_color = INK
		b.add_theme_stylebox_override(st, sb)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, INK)
	b.add_theme_color_override("font_disabled_color", Color(INK.r, INK.g, INK.b, 0.6))

func _small_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 34)
	b.add_theme_font_size_override("font_size", 14)
	return b

func _toggle_settings() -> void:
	_settings_box.visible = not _settings_box.visible

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept") and not _main.disabled:
		_on_main()

# ============================================================== state + button
## The one button: INSTALL when there's no game, UPDATE when there's a newer one, otherwise PLAY.
func _set_button() -> void:
	var busy := _job == "game" or _job == "launcher"
	_main.disabled = busy
	var newer := _latest.has("version") and (_installed == "?" or (_installed != "" and _compare(str(_latest["version"]), _installed) > 0))
	if busy:
		_main.text = "UPDATING..." if _installed != "" else "INSTALLING..."
		_paint(_main, BLUE)
	elif _installed == "":
		_main.text = "INSTALL"
		_paint(_main, BLUE)
		_main.disabled = not _latest.has("windows")
	elif newer:
		_main.text = "UPDATE"
		_paint(_main, BLUE)
	else:
		_main.text = "PLAY"
		_paint(_main, GOOD)

func _on_main() -> void:
	match _main.text:
		"INSTALL", "UPDATE":
			_download_game()
		"PLAY":
			_launch()

# ================================================================== versions
func _game_dir() -> String:
	return _root + "/" + GAME_DIR

func _refresh_installed() -> void:
	_installed = ""
	if FileAccess.file_exists(_game_dir() + "/" + GAME_EXE):
		_installed = "?"
		if FileAccess.file_exists(_game_dir() + "/version.txt"):
			_installed = FileAccess.get_file_as_string(_game_dir() + "/version.txt").strip_edges().split(" ")[0]
	_ver_installed.text = _installed if _installed != "" and _installed != "?" else ("unknown" if _installed == "?" else "not installed")
	_set_button()

static func _compare(a: String, b: String) -> int:
	var pa := a.strip_edges().split(" ")[0].split(".")
	var pb := b.strip_edges().split(" ")[0].split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return 1 if x > y else -1
	return 0

# =============================================================== settings files
func _load_settings() -> void:
	var p := _root + "/launcher_settings.json"
	if FileAccess.file_exists(p):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if d is Dictionary:
			for k in d:
				_settings[k] = d[k]

func _save_settings() -> void:
	var f := FileAccess.open(_root + "/launcher_settings.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_settings, "\t"))

func _custom_url() -> String:
	var path := _root + "/launcher.json"
	if FileAccess.file_exists(path):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if d is Dictionary:
			var u := str(d.get("url", "")).strip_edges()
			if u != DEFAULT_URL:
				return u
	return ""

func _url() -> String:
	var u := _custom_url()
	return u if u != "" else DEFAULT_URL

func _save_url(u: String) -> void:
	var f := FileAccess.open(_root + "/launcher.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"url": u if u != "" else DEFAULT_URL}, "\t"))

## owner/repo for the release notes (from a github.com update link, else the official one).
func _repo() -> String:
	var u := _url()
	var i := u.find("github.com/")
	if i >= 0:
		var parts := u.substr(i + 11).split("/")
		if parts.size() >= 2:
			return parts[0] + "/" + parts[1]
	return DEFAULT_REPO

func _open_folder() -> void:
	DirAccess.make_dir_recursive_absolute(_game_dir())
	OS.shell_open(_game_dir())

## Leftovers from an interrupted update or a launcher self-update.
func _cleanup_leftovers() -> void:
	if not DirAccess.dir_exists_absolute(_game_dir()) and DirAccess.dir_exists_absolute(_root + "/game_old"):
		DirAccess.rename_absolute(_root + "/game_old", _game_dir())   # an update died mid-swap: put it back
	for d in ["game_new", "game_old"]:
		if DirAccess.dir_exists_absolute(_root + "/" + d) and DirAccess.dir_exists_absolute(_game_dir()):
			_wipe(_root + "/" + d)
	for f in ["WobblyLauncher.new.exe", "self_update.bat"]:
		if FileAccess.file_exists(_root + "/" + f):
			DirAccess.remove_absolute(_root + "/" + f)

# ===================================================================== checking
func _check() -> void:
	if _job != "":
		return
	_job = "manifest"
	_status.text = "Checking for updates..."
	_status.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	_http.download_file = ""
	_connect(_http, _on_manifest)
	var u := _url()
	if _http.request(u + ("&" if "?" in u else "?") + "t=%d" % int(Time.get_unix_time_from_system())) != OK:
		_job = ""
		_offline("That update link doesn't work.")

func _connect(h: HTTPRequest, cb: Callable) -> void:
	for c in h.request_completed.get_connections():
		h.request_completed.disconnect(c["callable"])
	h.request_completed.connect(cb, CONNECT_ONE_SHOT)

func _offline(why: String) -> void:
	_ver_latest.text = "offline"
	_status.text = why + (" You can still play." if _installed != "" else "")
	_status.add_theme_color_override("font_color", Color(1.0, 0.8, 0.5))
	_set_button()

func _on_manifest(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	_job = ""
	if result != HTTPRequest.RESULT_SUCCESS or code >= 400:
		_offline("Couldn't check for updates (no internet?).")
		return
	var d: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (d is Dictionary) or not (d as Dictionary).has("version") or str((d as Dictionary).get("windows", "")) == "":
		_offline("The update link didn't give a proper latest.json.")
		return
	_latest = d
	var v := str(_latest["version"])
	_ver_latest.text = v
	# a newer launcher comes first (it then restarts and carries on)
	if str(_latest.get("launcher", "")) != "" and _compare(str(_latest.get("launcher_version", "0")), LAUNCHER_VERSION) > 0 and OS.has_feature("template") and not _smoke:
		_download_launcher()
		return
	_set_button()
	_status.add_theme_color_override("font_color", GOOD)
	if _installed == "":
		_status.text = "Ready to install version %s." % v
	elif _main.text == "UPDATE":
		_status.text = "Version %s is out!" % v
		if bool(_settings["auto_update"]) and not _smoke:
			_download_game()
	else:
		_status.text = "You're up to date. Have fun!"

# ==================================================================== news
## The last few releases from GitHub, as "what's new".
func _fetch_notes() -> void:
	_connect(_http_notes, _on_notes)
	if _http_notes.request("https://api.github.com/repos/%s/releases?per_page=8" % _repo(), ["Accept: application/vnd.github+json", "User-Agent: WobblyLauncher"]) != OK:
		_notes.text = "[i]Couldn't load the news.[/i]"

func _on_notes(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	var list: Variant = null
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		list = JSON.parse_string(body.get_string_from_utf8())
	if not (list is Array) or (list as Array).is_empty():
		var n := str(_latest.get("notes", ""))
		_notes.text = ("[b]Latest[/b]\n" + _esc(n)) if n != "" else "[i]No news right now.[/i]"
		return
	var out := ""
	for rel in list:
		if not (rel is Dictionary):
			continue
		var r: Dictionary = rel
		var rel_name := str(r.get("name", r.get("tag_name", "")))
		var date := str(r.get("published_at", "")).left(10)
		out += "[b][color=#ffd94d]%s[/color][/b]  [color=#ffffff88]%s[/color]\n" % [_esc(rel_name), date]
		var lines := str(r.get("body", "")).split("\n")
		var shown := 0
		for i in lines.size():
			var l := lines[i].strip_edges()
			if i == 0 or l == "" or l.begins_with("Co-Authored-By") or l.begins_with("Claude-Session") or l.begins_with("🤖") or l.begins_with("http"):
				continue   # (the first line repeats the title)
			if shown >= 8:
				out += "  ...\n"
				break
			if l.begins_with("- "):
				l = "• " + l.substr(2)
			out += "  " + _esc(l) + "\n"
			shown += 1
		var url := str(r.get("html_url", ""))
		if url != "":
			out += "  [url=%s][color=#66c7ff]full notes[/color][/url]\n" % url
		out += "\n"
	_notes.text = out

static func _esc(t: String) -> String:
	return t.replace("[", "[lb]")

# ================================================================= downloading
func _download_game() -> void:
	var u := str(_latest.get("windows", ""))
	if u == "" or _job != "":
		return
	_zip_path = OS.get_user_data_dir() + "/game_download.zip"
	_start_download(u, _zip_path, "game", _on_game_downloaded)

func _download_launcher() -> void:
	_status.text = "Updating the launcher..."
	_start_download(str(_latest["launcher"]), _root + "/WobblyLauncher.new.exe", "launcher", _on_launcher_downloaded)

func _start_download(url: String, to: String, job: String, cb: Callable) -> void:
	_job = job
	_http.download_file = to
	_connect(_http, cb)
	_bar.visible = true
	_bar.value = 0.0
	_dl_t0 = Time.get_ticks_msec()
	_dl_samples = []
	_set_button()
	if _http.request(url) != OK:
		_job = ""
		_bar.visible = false
		_status.text = "Couldn't start the download."
		_set_button()

func _show_progress() -> void:
	var total := _http.get_body_size()
	var got := _http.get_downloaded_bytes()
	var now := Time.get_ticks_msec()
	_dl_samples.append([now, got])
	while _dl_samples.size() > 2 and now - int(_dl_samples[0][0]) > 3000:
		_dl_samples.pop_front()
	var speed := 0.0
	if _dl_samples.size() >= 2:
		var dt := (now - int(_dl_samples[0][0])) / 1000.0
		if dt > 0.2:
			speed = (got - int(_dl_samples[0][1])) / dt
	var what := "launcher" if _job == "launcher" else ("update" if _installed != "" else "game")
	_status.text = "Downloading the %s..." % what
	if total > 0:
		_bar.value = 100.0 * got / total
		var eta := ""
		if speed > 1.0:
			var secs := int((total - got) / speed)
			eta = "  -  %d:%02d left" % [secs / 60, secs % 60]
		_detail.text = "%.1f / %.1f MB  -  %.1f MB/s%s" % [got / 1048576.0, total / 1048576.0, speed / 1048576.0, eta]
	else:
		_detail.text = "%.1f MB  -  %.1f MB/s" % [got / 1048576.0, speed / 1048576.0]

func _on_game_downloaded(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
	_job = ""
	_http.download_file = ""
	_detail.text = ""
	if result != HTTPRequest.RESULT_SUCCESS or code >= 400:
		_fail("Download failed (error %d / %d). Press the button to try again." % [result, code])
		return
	_bar.value = 100.0
	# is it the file we were promised?
	var want_sha := str(_latest.get("sha256", ""))
	if want_sha != "":
		_status.text = "Checking the download..."
		await get_tree().process_frame
		if _sha256(_zip_path) != want_sha.to_lower():
			DirAccess.remove_absolute(_zip_path)
			_fail("The download was damaged. Press the button to try again.")
			return
	await _install(_zip_path)
	DirAccess.remove_absolute(_zip_path)

func _fail(msg: String) -> void:
	_bar.visible = false
	_status.text = msg
	_status.add_theme_color_override("font_color", Color(1.0, 0.6, 0.55))
	_refresh_installed()

static func _sha256(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	while f.get_position() < f.get_length():
		ctx.update(f.get_buffer(1 << 20))
	return ctx.finish().hex_encode()

## The launcher swaps itself: a little script waits for us to close, moves the new exe over the old one,
## and starts it again.
func _on_launcher_downloaded(result: int, code: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
	_job = ""
	_http.download_file = ""
	_bar.visible = false
	_detail.text = ""
	var fresh := _root + "/WobblyLauncher.new.exe"
	if result != HTTPRequest.RESULT_SUCCESS or code >= 400 or not FileAccess.file_exists(fresh):
		DirAccess.remove_absolute(fresh)
		_latest.erase("launcher")   # carry on with this launcher
		_on_manifest(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify(_latest).to_utf8_buffer())
		return
	var me := OS.get_executable_path().replace("/", "\\")
	var bat := (_root + "/self_update.bat")
	var f := FileAccess.open(bat, FileAccess.WRITE)
	if f == null:
		return
	f.store_string("@echo off\r\ntimeout /t 1 /nobreak >nul\r\n")
	f.store_string(":retry\r\nmove /y \"%s\" \"%s\" >nul 2>&1 || (timeout /t 1 /nobreak >nul & goto retry)\r\n" % [fresh.replace("/", "\\"), me])
	f.store_string("start \"\" \"%s\"\r\ndel \"%%~f0\"\r\n" % me)
	f.close()
	_status.text = "Restarting the new launcher..."
	OS.create_process("cmd.exe", ["/c", bat.replace("/", "\\")])
	get_tree().create_timer(0.3).timeout.connect(func(): get_tree().quit())

func _pick_zip() -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = PackedStringArray(["*.zip ; Wobbly Hours build"])
	fd.use_native_dialog = true
	fd.title = "Pick the Wobbly Hours zip (WobblyHours_windows.zip)"
	add_child(fd)
	fd.file_selected.connect(func(path: String):
		fd.queue_free()
		_install(path))
	fd.canceled.connect(fd.queue_free)
	fd.popup_centered(Vector2i(800, 500))

## Download the current version again over the top (fixes a broken install).
func _repair() -> void:
	if not _latest.has("windows"):
		_status.text = "Can't repair while offline."
		return
	_installed = "?"
	_download_game()

# ================================================================== installing
## Unpacks the build into game_new/, then swaps it with game/ (the old one is kept until the swap
## worked), so a crash or a full disk half-way never leaves you without a working game.
func _install(zip_path: String) -> void:
	_status.text = "Installing..."
	_job = "game"
	_set_button()
	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		_job = ""
		_fail("Couldn't open that zip.")
		return
	var files := zr.get_files()
	var prefix := ""
	var found := false
	for p in files:
		if p.get_file() == GAME_EXE or p.ends_with(".pck"):
			prefix = p.get_base_dir()
			found = true
			break
	if not found:
		zr.close()
		_job = ""
		_fail("That zip isn't a Wobbly Hours game build (no %s inside)." % GAME_EXE)
		return
	if prefix != "":
		prefix += "/"
	var stage := _root + "/game_new"
	_wipe(stage)
	DirAccess.make_dir_recursive_absolute(stage)
	var n := 0
	var todo := files.size()
	for p in files:
		if not p.begins_with(prefix) or p.ends_with("/"):
			continue
		var out_path := stage + "/" + p.substr(prefix.length())
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var out := FileAccess.open(out_path, FileAccess.WRITE)
		if out == null:
			zr.close()
			_job = ""
			_fail("Couldn't write the new files (disk full?). Your old game is untouched.")
			return
		out.store_buffer(zr.read_file(p))
		out.close()
		n += 1
		if n % 5 == 0:
			_bar.value = 100.0 * n / todo
			await get_tree().process_frame
	zr.close()
	if _latest.has("version") and not FileAccess.file_exists(stage + "/version.txt"):
		var vf := FileAccess.open(stage + "/version.txt", FileAccess.WRITE)
		if vf != null:
			vf.store_string(str(_latest["version"]))
	# swap: game -> game_old, game_new -> game
	var old := _root + "/game_old"
	_wipe(old)
	if DirAccess.dir_exists_absolute(_game_dir()) and DirAccess.rename_absolute(_game_dir(), old) != OK:
		_job = ""
		_fail("Couldn't replace the game: is it still running? Close it and try again.")
		return
	if DirAccess.rename_absolute(stage, _game_dir()) != OK:
		DirAccess.rename_absolute(old, _game_dir())   # put the old one back
		_job = ""
		_fail("Couldn't move the new version into place. Your old game is untouched.")
		return
	_wipe(old)
	_job = ""
	_bar.visible = false
	_refresh_installed()
	_status.text = "Installed version %s. Ready to play!" % _installed
	_status.add_theme_color_override("font_color", GOOD)

func _wipe(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	d.include_hidden = true
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_wipe(dir + "/" + sub)
	DirAccess.remove_absolute(dir)

# ==================================================================== playing
func _launch() -> void:
	var exe := _game_dir() + "/" + GAME_EXE
	if not FileAccess.file_exists(exe):
		_status.text = "The game isn't installed yet."
		return
	var pid := OS.create_process(exe, [])
	if pid <= 0:
		_status.text = "Couldn't start the game."
		return
	if bool(_settings["close_on_play"]):
		get_tree().quit()
	else:
		_status.text = "Have fun!"
