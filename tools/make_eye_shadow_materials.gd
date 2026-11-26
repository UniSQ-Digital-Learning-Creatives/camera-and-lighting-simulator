extends SceneTree

# Saves shadow-receiving copies of the MetaHuman importer's eye-layer shaders
# and their materials into materials/ava/. main.gd (_shadow_eye_layers)
# preloads and assigns them, so they ship as files the export's shader baker
# bakes (a Shader built at run time is never baked, and the web build then
# translates it in the browser). The prefab isn't re-saved here: packing it
# from a script rewrites most of the file.
#
# The importer gives the wet layer over the eyes (eye shell, lacrimal fluid) and
# the eyelash and eyebrow cards shaders with shadows_disabled, so a light behind
# her shines through her head onto them: glowing specks along her eyelids.
#
# Re-run after re-importing head.dna (fork editor binary):
#   <godot> --headless --path . --script "$PWD/tools/make_eye_shadow_materials.gd"

const PREFAB := "res://prefabs/ava.tscn"
const OUT_DIR := "res://materials/ava"
const LAYERS := {
	"eyeshell_lod0": "eye_wet_shadowed",
	"eyeEdge_lod0": "eye_wet_shadowed",
	"eyelashes_strands": "eye_lashes_shadowed",
	"eyebrows_strands": "eye_lashes_shadowed",
}

func _initialize():
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var packed: PackedScene = load(PREFAB)
	var root := packed.instantiate()
	var shaders := {}
	for mesh_name in LAYERS:
		var mesh: MeshInstance3D = root.find_child(mesh_name, true, false)
		if mesh == null:
			push_error("No %s in %s" % [mesh_name, PREFAB])
			quit(1)
			return
		var original := mesh.get_active_material(0) as ShaderMaterial
		var shader_name: String = LAYERS[mesh_name]
		if not shaders.has(shader_name):
			var code := original.shader.code
			if not code.contains(", shadows_disabled"):
				push_error("%s's shader no longer has shadows_disabled; check the importer" % mesh_name)
				quit(1)
				return
			var shader := Shader.new()
			shader.code = code.replace(", shadows_disabled", "")
			var shader_path := "%s/%s.gdshader" % [OUT_DIR, shader_name]
			ResourceSaver.save(shader, shader_path)
			shaders[shader_name] = load(shader_path)
		var material := original.duplicate() as ShaderMaterial
		material.shader = shaders[shader_name]
		var material_path := "%s/%s.tres" % [OUT_DIR, mesh_name]
		material.resource_name = mesh_name + " (shadowed)"
		ResourceSaver.save(material, material_path)
		print("saved ", material_path)
	root.free()
	quit()
