import 'package:flutter/widgets.dart';
import 'package:receipt_reader/app.dart';
import 'package:receipt_reader/local_store.dart';

import 'showcase.dart';

void main() => runApp(
  ReceiptReaderApp(
    storageOpener: () async => RepositoryStore(await openShowcase()),
    dashboardClock: () => showcaseDate,
  ),
);
