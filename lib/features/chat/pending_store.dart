import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Sessions waiting on the user (approval / question), keyed by live session id.
/// The home screen uses it for the "Catch up" card.
class PendingRequests extends StateNotifier<Map<String, String>> {
  PendingRequests() : super(const {});

  void setFor(String liveId, String label) {
    state = {...state, liveId: label};
  }

  void clear(String liveId) {
    if (!state.containsKey(liveId)) {
      return;
    }
    final next = Map<String, String>.of(state)..remove(liveId);
    state = next;
  }
}

final pendingRequestsProvider =
    StateNotifierProvider<PendingRequests, Map<String, String>>(
  (ref) => PendingRequests(),
);
