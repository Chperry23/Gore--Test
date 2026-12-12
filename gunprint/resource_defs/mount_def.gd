@tool
class_name MountDef
extends Resource
## A socket on a part. Grid cells decide legality; mounts decide how two parts
## that are already bonded sit together in three dimensions.
##
## Positions are metres in the part's canonical space (+X forward, +Y up,
## +Z right) with the origin at the centre of the part's footprint. The normal
## points out of the part through the socket.

enum Kind {
	BARREL,
	RAIL,
	UNDERBARREL,
	MAGWELL,
	STOCK,
	GRIP,
	MUZZLE,
}

const KIND_NAMES := {
	Kind.BARREL: &"barrel",
	Kind.RAIL: &"rail",
	Kind.UNDERBARREL: &"underbarrel",
	Kind.MAGWELL: &"magwell",
	Kind.STOCK: &"stock",
	Kind.GRIP: &"grip",
	Kind.MUZZLE: &"muzzle",
}

## Opposing sockets must have (nearly) opposite normals.
const OPPOSITE_DOT := -0.85

@export var id: StringName = &""
@export var kind: Kind = Kind.RAIL
@export var position := Vector3.ZERO
@export var normal := Vector3.FORWARD
## Contact width in metres. A wider socket can still accept a narrower plug;
## the pair is aligned on its centre lines. When more than one socket is in
## reach, the closest width is preferred as a tie-breaker. The correction clamp
## is still 30 mm.
@export var width := 0.03
## Kinds this socket accepts. Empty means "the same kind only".
@export var accepts: Array[StringName] = []


func kind_name() -> StringName:
	return KIND_NAMES.get(kind, &"rail")


func accepts_kind(other: Kind) -> bool:
	if accepts.is_empty():
		return other == kind
	return accepts.has(KIND_NAMES.get(other, &""))


## True when the two sockets point into each other and either side names the
## other's kind. The caller still owns the bond rule; this only checks geometry.
func faces(other: MountDef) -> bool:
	if other == null:
		return false
	return normal.normalized().dot(other.normal.normalized()) <= OPPOSITE_DOT \
		and (accepts_kind(other.kind) or other.accepts_kind(kind))
