fn main() {
    println!("cargo:rerun-if-changed=src/metal/rays.m");
    let os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    if os == "macos" {
        println!("cargo:rerun-if-changed=src/links/apple_links.m");
        cc::Build::new()
            .file("src/links/apple_links.m")
            .flag("-fobjc-arc")
            .flag("-fblocks")
            .compile("racer_apple_links");
        println!("cargo:rustc-link-lib=framework=Network");
        println!("cargo:rustc-link-lib=framework=CoreBluetooth");
    }
    if matches!(os.as_str(), "ios" | "macos") {
        cc::Build::new()
            .file("src/metal/rays.m")
            .flag("-fobjc-arc")
            .flag("-fblocks")
            .compile("racer_rays");
        println!("cargo:rustc-link-lib=framework=Metal");
        println!("cargo:rustc-link-lib=framework=Foundation");
    }
}
