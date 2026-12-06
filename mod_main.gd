extends Node

# Mutation Log for Brotato (Primal Dread / v1.2.x)
# Records every mutation (malus removed, effect copied onto the Tumor,
# better-tier replacement) and shows them in a new "Mutations" tab of the
# stats panel (shop, level-up screen, pause menu, end of run).
#
# Two ways to show the tab:
# - Tab Manager (GriEd-TabManager, optional dependency) installed: the tab is
#   registered there, so it shares the tab row, L1/R1 cycling, scroll arrows
#   and co-op pages with other mods' tabs.
# - Standalone: this mod's own stats_container.gd extension adds the tab.
# Only one of the two is active, never both (they'd fight over L1/R1).

const LOG_NAME := "MutationLog"
const MML_MOD_ID := "GriEd-MutationLog"
const MML_TAB_MANAGER_ID := "GriEd-TabManager"
const MML_TAB_MANAGER_PATH := "/root/ModLoader/GriEd-TabManager"

const MML_TAB_LABEL := "Mutation Log"   # hover label
const MML_TAB_TITLE := "MUTATIONS"      # co-op page title
const MML_TAB_ORDER := 10
const MML_TAB_ICON := "res://items/consumables/mutation_fruit/mutation_fruit.png"  # the mutagen flask
# The flask only fills x 20-63 / y 9-76 of its 80x80 image: crop the empty border.
const MML_TAB_ICON_REGION := Rect2(18, 7, 47, 71)
# Same green dot the game shows on freshly mutated items (e.g. the Tumor) in the inventory.
const MML_DOT_ICON := "res://items/global/recently_mutated_icon.png"
const MML_LOG_VIEW := "res://mods-unpacked/GriEd-MutationLog/mml_log_view.gd"
const MML_MAX_PLAYERS := 4

var mod_dir_path := ""
var _mml_ext_dir := ""
var _mml_standalone_installed := false
var _mml_tab_manager = null
var _mml_view = null   # mml_log_view.gd instance (Tab Manager mode)
var _mml_run_data_connected := false


func _init() -> void:
	mod_dir_path = get_script().resource_path.get_base_dir()
	_mml_ext_dir = mod_dir_path.plus_file("extensions")

	ModLoaderMod.install_script_extension(_mml_ext_dir.plus_file("singletons/run_data.gd"))

	# Tab Manager is an optional dependency, so if it's going to load, ModLoader
	# has already set it up by now (dependencies are initialized first).
	if _mml_tab_manager_will_load():
		ModLoaderLog.info("Tab Manager found: the Mutations tab is registered there", LOG_NAME)
	else:
		_mml_install_standalone_tab()

	ModLoaderLog.info("Installed script extensions", LOG_NAME)


func _ready() -> void:
	# get_node only works from _ready (ModLoader adds mod_main to the tree after _init).
	if _mml_standalone_installed:
		return
	_mml_tab_manager = get_node_or_null(MML_TAB_MANAGER_PATH)
	if _mml_tab_manager == null or not _mml_tab_manager.has_method("register_tab"):
		# Shouldn't happen (it was found in _init); keep the tab working anyway.
		ModLoaderLog.warning("Tab Manager not reachable, using the built-in Mutations tab", LOG_NAME)
		_mml_tab_manager = null
		_mml_install_standalone_tab()
		return
	_mml_register_tab()
	# RunData (an autoload added after ModLoader) may not be in the tree yet.
	call_deferred("_mml_connect_run_data")


func _mml_tab_manager_will_load() -> bool:
	var all_mods: Dictionary = ModLoaderStore.mod_data
	if not all_mods.has(MML_TAB_MANAGER_ID):
		return false
	var mod = all_mods[MML_TAB_MANAGER_ID]
	return mod.is_loadable and mod.is_active


func _mml_install_standalone_tab() -> void:
	if _mml_standalone_installed:
		return
	_mml_standalone_installed = true
	ModLoaderMod.install_script_extension(_mml_ext_dir.plus_file("ui/menus/shop/stats_container.gd"))


# --- Tab Manager mode ---------------------------------------------------------

func _mml_register_tab() -> void:
	var _ok = _mml_tab_manager.register_tab({
		id = MML_MOD_ID,
		label = MML_TAB_LABEL,
		title = MML_TAB_TITLE,
		icon = MML_TAB_ICON,
		icon_region = MML_TAB_ICON_REGION,
		scope = _mml_tab_manager.SCOPE_PLAYER,
		order = MML_TAB_ORDER,
		build = funcref(self, "_mml_build"),
		refresh = funcref(self, "_mml_build"),   # fill() empties the list first
		is_available = funcref(self, "_mml_is_available"),
		dot = { texture = MML_DOT_ICON },
		on_seen = funcref(self, "_mml_on_seen"),
	})


func _mml_is_available() -> bool:
	# Called when a stats panel is created. Also a safe moment to make sure the
	# RunData signals are connected and the dots match the (maybe resumed) run.
	_mml_connect_run_data()
	# Evolution on for the run being shown (game 1.2.0.5+ has a switch for it).
	return RunData.has_method("mml_is_evolution_active") and RunData.mml_is_evolution_active()


func _mml_build(container: VBoxContainer, player_index: int) -> void:
	if _mml_view == null:
		_mml_view = load(MML_LOG_VIEW).new()
	_mml_view.fill(container, player_index)


# The list is on screen: everything logged so far counts as seen.
func _mml_on_seen(player_index: int) -> void:
	RunData.mml_mark_seen(player_index)
	_mml_tab_manager.set_dot(MML_MOD_ID, player_index, false)


func _mml_connect_run_data() -> void:
	if _mml_tab_manager == null or _mml_run_data_connected:
		return
	if not RunData.has_signal("mml_mutation_logged"):
		return
	_mml_run_data_connected = true
	var _e1 = RunData.connect("mml_mutation_logged", self, "_mml_on_mutation_logged")
	var _e2 = RunData.connect("mml_seen_changed", self, "_mml_update_dot")
	for player_index in MML_MAX_PLAYERS:
		_mml_update_dot(player_index)


func _mml_on_mutation_logged(player_index: int) -> void:
	_mml_tab_manager.request_refresh(MML_MOD_ID, player_index)
	_mml_update_dot(player_index)


func _mml_update_dot(player_index: int) -> void:
	if _mml_tab_manager == null:
		return
	var unseen: bool = RunData.mml_get_unseen_count(player_index) > 0
	_mml_tab_manager.set_dot(MML_MOD_ID, player_index, unseen)
