import 'package:flutter/widgets.dart';

bool useWideLayout(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= 1000 &&
    MediaQuery.textScalerOf(context).scale(16) <= 20;
