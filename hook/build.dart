import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

Future<void> main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final environment = <String, String>{};
    if (code.targetOS == OS.android) {
      environment['FUNREAD_ARCHIVE_JNI_DIR'] = input.packageRoot
          .resolve('build/app/archiveCodecs/jni')
          .toFilePath();
      // native_toolchain_rust sets bindgen's sysroot but NDK 30 also requires a versioned target.
      final target = switch (code.targetArchitecture) {
        Architecture.arm => 'armv7-linux-androideabi',
        Architecture.arm64 => 'aarch64-linux-android',
        Architecture.x64 => 'x86_64-linux-android',
        _ => throw UnsupportedError('Unsupported Android ABI ${code.targetArchitecture}'),
      };
      final clang = target.replaceFirst('armv7-', 'armv7a-');
      final include = target.replaceFirst('armv7-', 'arm-');
      final root = code.cCompiler!.compiler.resolve('../sysroot').toFilePath().replaceAll(r'\', '/');
      environment['BINDGEN_EXTRA_CLANG_ARGS_${target.replaceAll('-', '_')}'] =
          '--target=$clang${code.android.targetNdkApi} --sysroot="$root" -I"$root/usr/include/$include"';
    }
    await RustBuilder(
      assetName: 'api.dart',
      cratePath: '../funread-app-engine',
      extraCargoBuildArgs: const ['--locked'],
      extraCargoEnvironmentVariables: environment,
    ).run(input: input, output: output);
  });
}
