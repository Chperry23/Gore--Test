extends Control
## Heads-up display. Layout and colours live in `scenes/ui/hud.tscn`; this reads
## the player and dungeon and pushes them into the nodes.

var player: Player
var weapon: Weapon
var dungeon: Dungeon
var _health_track := 0.0
var _heat_track := 0.0
var _boss_track := 0.0
var _boss: Enemy

## The HUD runs every frame but most values only change on a shot, a pickup or
## a room transition. Remember what is already on screen so a quiet frame does
## no string building, no theme lookups and no redraws.
var _shown_health := -1
var _shown_ammo := -1
var _shown_reserve := -1
var _shown_ammo_label := ""
var _shown_magazine_empty := -1
var _shown_heat_percent := -1
var _shown_heat_color := Color(0, 0, 0, 0)
var _shown_filament := -999999
var _shown_scrap := -999999
var _shown_floor_key := -1
var _shown_build := ""
## 0 clear, 1 reloading, 2 jammed. The text is only built when this changes.
var _shown_weapon_state := -1
var _shown_post_fx := -1
var _shown_boss_id := 0
var _shown_boss_color := Color(0, 0, 0, 0)

const ZONE_NAMES := ["STONE", "CRYPT", "FORGE"]

@onready var _post: ColorRect = $Post
@onready var _hurt: ColorRect = $Hurt
@onready var _crosshair: Control = $Crosshair
@onready var _minimap: Control = $Minimap
@onready var _floor: Label = $Floor
@onready var _filament: Label = $Filament
@onready var _scrap: Label = $Scrap
@onready var _build_name: Label = $BuildName
@onready var _health_fill: ColorRect = $Health/Fill
@onready var _health_value: Label = $Health/Value
@onready var _dash: ColorRect = $Health/Dash
@onready var _magazine: Label = $Ammo/Magazine
@onready var _reserve: Label = $Ammo/Reserve
@onready var _ammo_state: Label = $Ammo/State
@onready var _ammo_label: Label = $Ammo/Label
@onready var _heat: ColorRect = $Ammo/Heat
@onready var _heat_value: Label = $Ammo/HeatCaption
@onready var _prompt: Label = $Prompt
@onready var _notices: VBoxContainer = $Notices
@onready var _boss_panel: Panel = $BossPanel
@onready var _boss_name: Label = $BossPanel/BossName
@onready var _boss_fill: ColorRect = $BossPanel/BossHealth/Fill

## Most centre-screen notices kept alive at once, newest last.
@export var notice_limit := 2


func _ready() -> void:
	GameState.hit_confirmed.connect(_on_hit_confirmed)
	_post.visible = bool(GameState.settings.get("post_fx", true))
	# The track rectangles are the single owner of the bar lengths; the fills
	# scale against them so a layout change can never detach the two.
	_health_track = $Health/Background.size.x
	_heat_track = $Ammo/HeatBackground.size.x
	_boss_track = $BossPanel/BossHealth/Background.size.x


func bind(player_ref: Player, dungeon_ref: Dungeon) -> void:
	player = player_ref
	weapon = player.weapon if player != null else null
	dungeon = dungeon_ref
	_minimap.dungeon = dungeon_ref
	if player != null:
		player.prompt_changed.connect(_on_prompt)
		player.notice.connect(_on_notice)


func _on_hit_confirmed() -> void:
	_crosshair.call("flash_hit")


func _on_prompt(text: String) -> void:
	_prompt.text = text


func _on_notice(text: String) -> void:
	# A floor transition can emit two notices a second apart; without a cap they
	# stack down the middle of the screen and read as noise.
	while _notices.get_child_count() >= notice_limit:
		var oldest := _notices.get_child(0)
		_notices.remove_child(oldest)
		oldest.queue_free()
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.75))
	_notices.add_child(label)
	# A weak reference, not the label: the notice limit can free this label first,
	# and a lambda holding a freed capture errors when the timer fires.
	var ref: WeakRef = weakref(label)
	get_tree().create_timer(2.6).timeout.connect(func() -> void:
		var live := ref.get_ref() as Node
		if live != null and is_instance_valid(live):
			live.queue_free())


func _process(_delta: float) -> void:
	if player == null or not visible:
		return
	_update_vitals()
	_update_run_readout()
	_update_weapon_readout()
	_update_boss()


## Health, dash and hurt flash change continuously, so the bars are updated every
## frame; the text and colours under them are not.
func _update_vitals() -> void:
	var ratio := clampf(player.health / player.max_health, 0.0, 1.0)
	_health_fill.size.x = _health_track * ratio
	var health_color := Color(0.35, 0.85, 0.5).lerp(Color(0.95, 0.25, 0.2), 1.0 - ratio)
	if not _health_fill.color.is_equal_approx(health_color):
		_health_fill.color = health_color
	var health := int(player.health)
	if health != _shown_health:
		_shown_health = health
		_health_value.text = "%d" % health
	_dash.size.x = _health_track * player.dash_ready()
	var hurt := 0.22 * player.hurt_flash_amount()
	if not is_equal_approx(_hurt.color.a, hurt):
		_hurt.color.a = hurt
	_set_post_fx(bool(GameState.settings.get("post_fx", true)))


func _set_post_fx(enabled: bool) -> void:
	var flag := 1 if enabled else 0
	if flag == _shown_post_fx:
		return
	_shown_post_fx = flag
	_post.visible = enabled


func _update_run_readout() -> void:
	if GameState.filament != _shown_filament:
		_shown_filament = GameState.filament
		_filament.text = "FILAMENT %d" % _shown_filament
	if GameState.coins != _shown_scrap:
		_shown_scrap = GameState.coins
		_scrap.text = "SCRAP %d" % _shown_scrap
	var build_name := GameState.build.display_name if GameState.build != null else ""
	if build_name != _shown_build:
		_shown_build = build_name
		_build_name.text = build_name
	# The key is cheaper than formatting the floor sentence every frame. Integer
	# collisions are not a concern at six floors and a small ascension ladder.
	var floor_key := GameState.floor_index * 1000000 \
		+ GameState.ascension_level * 1000 + GameState.zone_index()
	if floor_key != _shown_floor_key:
		_shown_floor_key = floor_key
		_floor.text = _floor_text()


func _floor_text() -> String:
	var ascension := ""
	if GameState.ascension_level > 0:
		ascension = "   ASC %d" % GameState.ascension_level
	var zone: String = ZONE_NAMES[clampi(GameState.zone_index(), 0, ZONE_NAMES.size() - 1)]
	return "FLOOR %d / %d   %s%s" % [
		GameState.floor_index + 1, GameState.run_tuning.floors_per_run, zone, ascension]


func _update_weapon_readout() -> void:
	if weapon == null:
		return
	if weapon.magazine != _shown_ammo:
		_shown_ammo = weapon.magazine
		_magazine.text = "%d" % _shown_ammo
		var empty := 1 if _shown_ammo <= 0 else 0
		if empty != _shown_magazine_empty:
			_shown_magazine_empty = empty
			_magazine.add_theme_color_override("font_color",
				Color(0.95, 0.3, 0.25) if empty == 1 else Color(1, 1, 1))
	if weapon.reserve != _shown_reserve:
		_shown_reserve = weapon.reserve
		_reserve.text = "/ %d" % _shown_reserve
	var ammo := GameState.ammo_def(weapon.loaded_ammo)
	var label := "AMMO"
	if ammo != null:
		# Type, family and the whole volley's cost. The cost is not 1 for a
		# shotgun (3) or a twin-ballistic build (2), and the HUD is the only place
		# the player sees the trigger bill while fighting.
		label = "%s  %s  %d/SHOT" % [ammo.display_name.to_upper(),
			String(ammo.family_name()).to_upper(), maxi(1, weapon.volley_cost())]
	if weapon.has_launcher():
		label += "   RPG %d" % weapon.launcher_count()
	if label != _shown_ammo_label:
		_shown_ammo_label = label
		_ammo_label.text = label

	var heat := clampf(weapon.heat, 0.0, 1.0)
	_heat.size.x = _heat_track * heat
	var heat_color := Color(0.4, 0.75, 1.0).lerp(Color(1.0, 0.35, 0.15), heat)
	if not _shown_heat_color.is_equal_approx(heat_color):
		_shown_heat_color = heat_color
		_heat.color = heat_color
	var percent := int(heat * 100.0)
	if percent != _shown_heat_percent:
		_shown_heat_percent = percent
		_heat_value.text = "HEAT %d%%" % percent
		_heat_value.add_theme_color_override("font_color", heat_color)

	var state := 0
	if weapon.jamming > 0.0:
		state = 2
	elif weapon.reloading > 0.0:
		state = 1
	if state != _shown_weapon_state:
		_shown_weapon_state = state
		_ammo_state.text = "JAMMED" if state == 2 else ("RELOADING" if state == 1 else "")
	# Speed bloom: a slide widens the reticle too, so movement is legible in the
	# aim point itself and not only in the camera. Capped, because a dash-jump
	# must not hide the target.
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	var bloom := clampf((speed - 5.0) / 9.0, 0.0, 1.0) * 6.0
	_crosshair.spread = 6.0 + float(weapon.stats.get("spread", 2.0)) * 2.2 + heat * 8.0 + bloom


## The bar has to appear on the frame a boss spawns and disappear on the frame
## it dies. The group scan only runs while there is no live boss, so a normal
## fight does no lookup at all; do not add a cooldown here, because it makes the
## bar lag the fight.
func _update_boss() -> void:
	if _boss != null and (not is_instance_valid(_boss) or not _boss.is_alive()):
		_boss = null
	if _boss == null:
		var found := get_tree().get_first_node_in_group(&"boss") as Enemy
		# A dead boss stays in the group for its death animation. If it comes
		# first, look past it rather than hiding the new fight's bar.
		if found != null and not found.is_alive():
			found = null
			for node in get_tree().get_nodes_in_group(&"boss"):
				var candidate := node as Enemy
				if candidate != null and candidate.is_alive():
					found = candidate
					break
		_boss = found
	if _boss == null:
		_shown_boss_id = 0
		if _boss_panel.visible:
			_boss_panel.visible = false
		return
	if not _boss_panel.visible:
		_boss_panel.visible = true

	# The name is fixed for the life of a boss; only a new boss needs a string.
	var boss_id := _boss.get_instance_id()
	if boss_id != _shown_boss_id:
		_shown_boss_id = boss_id
		_boss_name.text = _boss.display_name().to_upper()
	var ratio := clampf(_boss.health / maxf(1.0, _boss.max_health), 0.0, 1.0)
	_boss_fill.size.x = _boss_track * ratio
	var boss_color := Color(0.95, 0.32, 0.22).lerp(Color(1.0, 0.12, 0.08), 1.0 - ratio)
	if not _shown_boss_color.is_equal_approx(boss_color):
		_shown_boss_color = boss_color
		_boss_fill.color = boss_color
