fn main() {
    println!("cargo:rerun-if-changed=src/metal/rays.m");
    if matches!(
        std::env::var("CARGO_CFG_TARGET_OS").as_deref(),
        Ok("ios" | "macos")
    ) {
        cc::Build::new()
            .file("src/metal/rays.m")
            .flag("-fobjc-arc")
            .flag("-fblocks")
            .compile("racer_rays");
        println!("cargo:rustc-link-lib=framework=Metal");
        println!("cargo:rustc-link-lib=framework=Foundation");
    }
}
