import 'dart:convert';

Map<String, Object> coverFixture({bool defaultOnly = false}) => {
  'image': base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='),
  'defaultOnly': defaultOnly, 'drawName': true, 'drawAuthor': true,
};
