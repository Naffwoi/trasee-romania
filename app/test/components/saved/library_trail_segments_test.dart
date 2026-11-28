import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/saved/library_trail_list.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';

void main() {
  final downloaded = Trail.empty().copyWith(
    id: 'srv-1',
    syncState: TrailSyncState.synced,
    author: 'other',
  );
  final recorded = Trail.empty().copyWith(
    id: 'local-abc',
    syncState: TrailSyncState.draft,
  );
  final library = [downloaded, recorded];

  test('guest: a downloaded synced trail is under Descărcate, not Ale mele', () {
    final mine = selectLibrarySegmentTrails(
      library,
      segment: LibrarySegment.mine,
      actorId: null,
    );
    final dl = selectLibrarySegmentTrails(
      library,
      segment: LibrarySegment.downloaded,
      actorId: null,
    );
    expect(mine, [recorded]);
    expect(dl, [downloaded]);
  });

  test('signed in: other author is downloaded, own and local are mine', () {
    final mine = selectLibrarySegmentTrails(
      library,
      segment: LibrarySegment.mine,
      actorId: 'me',
    );
    expect(mine, [recorded]);
  });
}
