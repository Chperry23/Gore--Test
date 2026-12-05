class_name GoreMath
extends RefCounted

## Lowest world-space Y of a set of convex-hull points under a transform.
static func lowest_convex_points(points: PackedVector3Array, transform: Transform3D) -> float:
	var lowest := transform.origin.y
	for point in points:
		lowest = minf(lowest, (transform * point).y)
	return lowest


## Lowest world-space Y of a sphere given its centre and radius.
static func lowest_sphere(center: Vector3, radius: float) -> float:
	return center.y - radius


## Lowest world-space Y of a box given its centre and full size.
static func lowest_box(center: Vector3, size: Vector3) -> float:
	return center.y - size.y * 0.5


## Canonical key for an undirected edge between two vertex indices.
static func edge_key(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))


## Canonical quantized key for a world-space vertex position (millimetres).
static func position_key(point: Vector3) -> Vector3i:
	return Vector3i(
		roundi(point.x * 1000.0), roundi(point.y * 1000.0), roundi(point.z * 1000.0)
	)
