extends RefCounted
class_name WorldDebugState

var update_index := 0
var shared_edge_requests := 0
var shared_edge_matches := 0
var shared_edge_failures := 0
var rebuild_adjacency_usec := 0
var rebuild_edge_build_usec := 0
var rebuild_road_usec := 0
var rebuild_river_usec := 0
var rebuild_feature_assign_usec := 0
var adjacency_unique_links := 0
var adjacency_max_neighbors := 0
var adjacency_avg_neighbors := 0.0
var connection_graph_edges := 0
var connection_graph_vertices := 0
var road_path_requests := 0
var road_paths_built := 0
var road_edge_count := 0
var river_source_checks := 0
var river_source_candidates := 0
var river_sources_selected := 0
var river_longest_path := 0
var river_edge_count := 0
var river_stop_no_step := 0
var river_stop_loop := 0
var river_stop_merged := 0
var missing_edge_examples: Array[String] = []


func reset() -> void:
	shared_edge_requests = 0
	shared_edge_matches = 0
	shared_edge_failures = 0
	rebuild_adjacency_usec = 0
	rebuild_edge_build_usec = 0
	rebuild_road_usec = 0
	rebuild_river_usec = 0
	rebuild_feature_assign_usec = 0
	adjacency_unique_links = 0
	adjacency_max_neighbors = 0
	adjacency_avg_neighbors = 0.0
	connection_graph_edges = 0
	connection_graph_vertices = 0
	road_path_requests = 0
	road_paths_built = 0
	road_edge_count = 0
	river_source_checks = 0
	river_source_candidates = 0
	river_sources_selected = 0
	river_longest_path = 0
	river_edge_count = 0
	river_stop_no_step = 0
	river_stop_loop = 0
	river_stop_merged = 0
	missing_edge_examples.clear()
