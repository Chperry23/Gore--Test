class_name GorePaths
extends RefCounted

## Central place for the resource paths this system depends on.
## Keeping them here means a folder rename only touches one file.

const SHADER_MEAT_CROSS_SECTION := preload(
	"res://systems/procedural_gore/shaders/meat_cross_section.gdshader"
)
const SHADER_INNER_TISSUE := preload(
	"res://systems/procedural_gore/shaders/inner_tissue.gdshader"
)
const SHADER_GIB_HARD_SURFACE := preload(
	"res://systems/procedural_gore/shaders/gib_hard_surface.gdshader"
)
const SHADER_GIB_BLOOD_GRIME := preload(
	"res://systems/procedural_gore/shaders/gib_blood_grime.gdshader"
)
const SHADER_BLOOD_SPLATTER := preload(
	"res://systems/procedural_gore/shaders/blood_splatter.gdshader"
)
const SHADER_GARMENT_INSIDE := preload(
	"res://systems/procedural_gore/shaders/garment_inside.gdshader"
)

