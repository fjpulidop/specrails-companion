import 'package:flutter/widgets.dart';

/// Only the page can hold another page closed in a frame: an installed app has nothing to show it with.
bool get showsSketches => false;

Widget sketchFrame(String html, {required String title, bool still = false}) => const SizedBox.shrink();
