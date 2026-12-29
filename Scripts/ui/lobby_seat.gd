class_name LobbySeat
extends RefCounted

# What a lobby roster row shows of one seat, and what the local player may do
# with it. LobbyManager builds them.

enum Kind { OPEN, BOT, HUMAN }
enum Ready { NONE, WAITING, READY }
# The host's button on the row.
enum Action { NONE, ADD_BOT, REMOVE_BOT, KICK }

var kind: Kind = Kind.OPEN
var player_name: String = ""
var number: int = 0
# 0 left, 1 right, -1 unknown.
var hand: int = -1
var title_id: String = ""
var peer_id: int = -1
var ready: Ready = Ready.NONE
var is_local: bool = false
# Pressing the row moves the local player here.
var can_take: bool = false
var action: Action = Action.NONE
