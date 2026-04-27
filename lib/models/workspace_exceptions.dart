/// Thrown when a workspace name is empty or whitespace-only.
class WorkspaceNameInvalidException implements Exception {
  /// The offending name as supplied by the caller.
  final String name;

  /// Creates an exception for an invalid workspace name.
  const WorkspaceNameInvalidException(this.name);

  @override
  String toString() => 'WorkspaceNameInvalidException: name "$name" is invalid (empty or whitespace-only).';
}

/// Thrown when a workspace name collides with an existing workspace
/// (case-insensitive comparison).
class WorkspaceNameDuplicateException implements Exception {
  /// The duplicate name as supplied by the caller.
  final String name;

  /// Creates an exception for a duplicate workspace name.
  const WorkspaceNameDuplicateException(this.name);

  @override
  String toString() => 'WorkspaceNameDuplicateException: a workspace named "$name" already exists (duplicate).';
}
