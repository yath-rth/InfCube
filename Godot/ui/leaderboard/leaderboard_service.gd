class_name LeaderboardService
extends RefCounted
## Stand-in for Unity Gaming Services (UnityServices, AuthenticationService, LeaderboardsService).
## This default behaves like the Unity client while it is signed out or offline: sign-in never completes, so the
## page text keeps its default, and posting a score fails with an exception that the game only logs.
## A real backend can override the three methods; `entries` are {player_name, rank, score} dictionaries.


## Resolves true once the player is signed in. The default never gets there.
func is_ready() -> bool:
	return false


## Returns {ok: bool, error: String}.
func add_player_score(_leaderboard_id: String, _score: int) -> Dictionary:
	return {ok = false, error = "Singleton is not initialized. Please call UnityServices.InitializeAsync() to initialize."}


## Returns {ok: bool, error: String, results: Array, total: int, limit: int}.
func get_scores(_leaderboard_id: String, _offset: int, _limit: int) -> Dictionary:
	return {ok = false, error = "Singleton is not initialized. Please call UnityServices.InitializeAsync() to initialize."}
