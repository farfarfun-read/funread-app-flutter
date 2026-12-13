import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

Future<void> main(List<String> args) async {
  await build(args, (input, output) async {
    await RustBuilder(assetName: 'core.dart').run(input: input, output: output);
  });
}
