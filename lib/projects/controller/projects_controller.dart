import 'dart:async';

import 'package:control/control.dart';
import 'package:flutter_code_agent/projects/data/projects_repository.dart';
import 'package:flutter_code_agent/projects/models/project.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'projects_controller.freezed.dart';

@freezed
sealed class ProjectsState with _$ProjectsState {
  const factory ProjectsState.initial() = Projects$InitialState;

  const factory ProjectsState.inProgress() = Projects$InProgressState;

  const factory ProjectsState.error({Object? error}) = Projects$ErrorState;

  /// The [projects] the user opened, and the [copies] of them chats work in.
  const factory ProjectsState.completed(
    List<Project> projects, {
    @Default(<Project>[]) List<Project> copies,
  }) = Projects$CompletedState;
}

/// Keeps the sidebar's project list in sync with the database.
final class ProjectsController extends StateController<ProjectsState>
    with SequentialControllerHandler {
  ProjectsController({
    required this._repository,
    super.initialState = const ProjectsState.initial(),
  });

  final IProjectsRepository _repository;
  StreamSubscription<List<Project>>? _subscription;

  void watch() => handle(() async {
    setState(const ProjectsState.inProgress());
    await _subscription?.cancel();
    _subscription = _repository.watchProjects().listen(
      (all) => setState(
        ProjectsState.completed(
          <Project>[
            for (final project in all)
              if (!project.isCopy) project,
          ],
          copies: <Project>[
            for (final project in all)
              if (project.isCopy) project,
          ],
        ),
      ),
      onError: (Object error) => setState(ProjectsState.error(error: error)),
    );
  }, error: (error, stackTrace) async => setState(ProjectsState.error(error: error)));

  /// Project or copy [id]; `null` when it is not known (yet).
  Project? find(int id) => switch (state) {
    Projects$CompletedState(:final projects, :final copies) =>
      projects.followedBy(copies).where((project) => project.id == id).firstOrNull,
    _ => null,
  };

  /// The project that [id] is, or is a copy of.
  int projectOf(int id) => find(id)?.settingsId ?? id;

  /// Shows [path] in Finder. Throws when it cannot.
  Future<void> reveal(String path) => _repository.reveal(path);

  /// Opens the file at [path] in the default text editor. Throws `OpenPathRefusedException` for a
  /// relative or missing path, and another error when it cannot open it.
  Future<void> openPath(String path) => _repository.openPath(path);

  /// Whether the project at [path] is a monorepo.
  Future<bool> isMonorepo(String path) => _repository.isMonorepo(path);

  @override
  void dispose() {
    _subscription?.cancel().ignore();
    super.dispose();
  }
}
