fn main() {
    println!("cargo::rerun-if-changed=build.rs");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("android") {
        return;
    }
    let abi = match std::env::var("CARGO_CFG_TARGET_ARCH").unwrap().as_str() {
        "aarch64" => "arm64-v8a",
        "arm" => "armeabi-v7a",
        "x86_64" => "x86_64",
        other => panic!("No Android archive codec for {other}"),
    };
    let dir = format!(
        "{}/../build/app/archiveCodecs/jni/{abi}",
        env!("CARGO_MANIFEST_DIR")
    );
    println!("cargo::rerun-if-changed={dir}/libarchive-jni.so");
    println!("cargo::rustc-link-search=native={dir}");
}
