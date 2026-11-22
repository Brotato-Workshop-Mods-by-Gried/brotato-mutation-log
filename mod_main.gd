extends Node

# Mutation Log for Brotato (Primal Dread / v1.2.x)
# Records every mutation (malus removed, effect copied onto the Tumor,
# better-tier replacement) and shows them in a new "Mutations" tab of the
# stats panel (shop, level-up screen, pause menu, end of run).

const LOG_NAME := "MutationLog"

var mod_dir_path := ""


func _init() -> void:
	mod_dir_path = get_script().resource_path.get_base_dir()
	var ext_dir := mod_dir_path.plus_file("extensions")

	ModLoaderMod.install_script_extension(ext_dir.plus_file("singletons/run_data.gd"))
	ModLoaderMod.install_script_extension(ext_dir.plus_file("ui/menus/shop/stats_container.gd"))

	ModLoaderLog.info("Installed script extensions", LOG_NAME)
