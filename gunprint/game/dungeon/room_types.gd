@tool
class_name RoomTypes
extends RefCounted
## Direction and role values shared by Room and its construction collaborators.
##
## Keeping them in their own script lets RoomShell, RoomDressing and RoomContent
## compile without referencing Room, the coordinator that owns them. Room
## aliases both enums as `Room.Dir` and `Room.Kind` for the rest of the game.

enum Dir { NORTH, EAST, SOUTH, WEST }
## BENCH and SHOP remain for focused standalone fixtures and old plans. The
## floor builder never emits them: the START hub owns both stations.
enum Kind { START, COMBAT, BENCH, SHOP, TREASURE, SECRET, BOSS }
