class_name PartCatalog
extends RefCounted
## One owner for a palette's order. The bench and the attachment rig both read
## their sections from here, so "grouped like the game" cannot drift into two
## comparators that quietly disagree.
##
## Sections come back in class order; each section's parts are sorted the way
## the bench has always listed them: smallest footprint first, then name.

static func sections(catalog: Array[PartDef]) -> Array[Dictionary]:
	var by_class := {}
	for part in catalog:
		if part == null:
			continue
		if not by_class.has(part.part_class):
			by_class[part.part_class] = []
		by_class[part.part_class].append(part)
	var classes := by_class.keys()
	classes.sort()
	var out: Array[Dictionary] = []
	for klass in classes:
		var parts: Array = by_class[klass]
		parts.sort_custom(func(a: PartDef, b: PartDef) -> bool:
			if a.footprint.x != b.footprint.x:
				return a.footprint.x < b.footprint.x
			if a.footprint.y != b.footprint.y:
				return a.footprint.y < b.footprint.y
			return a.display_name < b.display_name)
		out.append({
			"class": int(klass),
			"label": PartColors.class_label(int(klass)),
			"count": parts.size(),
			"parts": parts,
		})
	return out
