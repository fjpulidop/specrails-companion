import 'cloud_door.dart';

/// Native apps have no page to sign in from: the cloud is only in the web app for now.
CloudHost? cloudHost() => null;

/// Nor an address that brings an answer.
String takeCloudAnswer() => '';
