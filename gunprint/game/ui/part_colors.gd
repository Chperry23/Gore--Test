class_name PartColors
extends RefCounted
## Class colours (I-05 default: silhouette first, colour as a trim/readability
## aid). One table so the bench, the viewmodel and any future UI agree.

const TABLE := {
	PartDef.PartClass.RECEIVER: Color(0.62, 0.63, 0.66),
	PartDef.PartClass.HANDGUARD: Color(0.55, 0.45, 0.62),
	PartDef.PartClass.BARREL: Color(0.38, 0.52, 0.66),
	PartDef.PartClass.FIRE_CONTROL: Color(0.78, 0.5, 0.3),
	PartDef.PartClass.ACTION: Color(0.4, 0.6, 0.55),
	PartDef.PartClass.FEED: Color(0.42, 0.62, 0.42),
	PartDef.PartClass.MUZZLE: Color(0.35, 0.6, 0.68),
	PartDef.PartClass.STOCK: Color(0.6, 0.48, 0.36),
	PartDef.PartClass.GRIP: Color(0.66, 0.56, 0.42),
	PartDef.PartClass.OPTIC: Color(0.8, 0.72, 0.32),
	PartDef.PartClass.LIGHT: Color(0.45, 0.8, 0.85),
}


static func of(part_class: int) -> Color:
	return TABLE.get(part_class, Color(0.6, 0.6, 0.6))


static func class_label(part_class: int) -> String:
	var names := PartDef.PartClass.keys()
	if part_class >= 0 and part_class < names.size():
		return String(names[part_class]).capitalize()
	return "?"


## The compact spec tag on a palette row. One formatter for the bench and the
## attachment rig, so a part reads the same line in both.
static func palette_tag(part: PartDef) -> String:
	if part == null:
		return ""
	var bits := PackedStringArray(["%dx%d" % [part.footprint.x, part.footprint.y]])
	if part.part_class == PartDef.PartClass.BARREL \
			or part.part_class == PartDef.PartClass.FEED:
		var family := part.family()
		if family != &"":
			bits.append(String(family))
	if part.ammo_cost > 1:
		bits.append("%d/shot" % part.ammo_cost)
	var side := BuildValidator.mount_side(part)
	if not side.is_empty():
		# The catalog is 300 px wide; spelling out "right" clips the 12ga row.
		bits.append({"right": "R", "left": "L", "below": "B", "above": "A",
			"beside": "ALL"}.get(side, side))
	return " · ".join(bits)
