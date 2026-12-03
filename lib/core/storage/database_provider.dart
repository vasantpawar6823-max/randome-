import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:savebox/core/storage/savebox_database.dart';

/// Provides the on-device [SaveboxDatabase] when initialized at app startup,
/// or `null` when offline persistence is not mounted (e.g. isolated unit tests).
final localDatabaseProvider = Provider<SaveboxDatabase?>((Ref ref) => null);
