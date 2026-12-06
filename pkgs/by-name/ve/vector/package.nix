{
  stdenv,
  lib,
  fetchFromGitHub,
  installShellFiles,
  rustPlatform,
  pkg-config,
  openssl,
  protobuf,
  rdkafka,
  oniguruma,
  zstd,
  rust-jemalloc-sys,
  rust-jemalloc-sys-unprefixed,
  libiconv,
  coreutils,
  tzdata,
  cmake,
  cyrus_sasl,
  perl,
  git,
  nixosTests,
  nix-update-script,
  darwin,
  versionCheckHook,
  zlib,

  withDefaultFeatures ? true,
  withKafka ? withDefaultFeatures,
  withJemalloc ? withDefaultFeatures,
  features ? [ ],
}:

assert lib.assertMsg (
  withDefaultFeatures -> (withKafka && withJemalloc)
) "vector: withKafka and withJemalloc cannot be disabled when withDefaultFeatures is true";

let
  inherit (stdenv.hostPlatform) isLinux isDarwin;
in
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "vector";
  version = "0.63.0";

  src = fetchFromGitHub {
    owner = "vectordotdev";
    repo = "vector";
    tag = "v${finalAttrs.version}";
    hash = "sha256-ZlfIWwRgPgHR8+55AVEF2k+BvO2DylUoWuFHMS+0q8c=";
  };

  cargoPatches = [
    # Make the postgres and doris sinks (sqlx) use the system CA store
    # https://github.com/NixOS/nixpkgs/issues/576544
    ./sqlx-native-roots-and-bump-webpki.patch
  ];

  patches = [
    # mongodb uses webpki-roots when no tlsCAFile is given.
    # Use SSL_CERT_FILE, which vector sets at startup through openssl-probe.
    ./mongodb-metrics-system-ca.patch
    # Upstream sets musl rustflags as a string for its cross images (-Lnative=/lib/native-libs),
    # which cargo cannot merge with the rustflags array from the Nix cargo config.
    ./cargo-config-drop-musl-native-libs.patch
  ];

  cargoHash = "sha256-sEnps6rqW5as6oxdTyId4mgYiJyerYRbuqQeOpJYN1I=";

  # cargo-auditable passes Vector's aws-config feature to vdev, which has no such feature.
  auditable = false;

  nativeBuildInputs = [
    pkg-config
    cmake
    perl
    git
    rustPlatform.bindgenHook
    installShellFiles
  ]
  # Provides the mig command used by the build scripts
  ++ lib.optional isDarwin darwin.bootstrap_cmds;

  buildInputs = [
    oniguruma
    openssl
    protobuf
    zstd
  ]
  ++ lib.optionals withKafka [
    cyrus_sasl
    rdkafka
  ]
  ++ lib.optional (withJemalloc && isLinux) rust-jemalloc-sys-unprefixed
  ++ lib.optional (withJemalloc && isDarwin) rust-jemalloc-sys
  ++ lib.optionals isDarwin [
    libiconv
    coreutils
    zlib
  ];

  buildNoDefaultFeatures = !withDefaultFeatures;
  buildFeatures = lib.unique (
    features ++ lib.optional (!withDefaultFeatures && withJemalloc) "tikv-jemallocator"
  );

  env = {
    # Fix build with gcc 15
    # https://github.com/vectordotdev/vector/issues/22888
    NIX_CFLAGS_COMPILE = "-std=gnu17";

    # Without this, we get SIGSEGV failure
    RUST_MIN_STACK = 33554432;

    # needed for internal protobuf c wrapper library
    PROTOC = "${protobuf}/bin/protoc";
    RUSTONIG_SYSTEM_LIBONIG = true;

    # upstream forces openssl/vendored
    OPENSSL_NO_VENDOR = true;

    TZDIR = "${tzdata}/share/zoneinfo";

    CARGO_PROFILE_RELEASE_LTO = "fat";
    CARGO_PROFILE_RELEASE_CODEGEN_UNITS = "1";
  }
  // lib.optionalAttrs withKafka {
    # needed to dynamically link rdkafka
    CARGO_FEATURE_DYNAMIC_LINKING = 1;
  };

  # upstream does not keep up to date with rust. let's not fail on every warning
  postPatch = ''
    sed -i 's/#!\[deny(warnings)]/#!\[warn(warnings)]/' lib/*/src/lib.rs src/lib.rs src/main.rs vdev/src/main.rs
  '';

  # tests have proven too flaky and required too many exclusions
  doCheck = false;

  postInstall = lib.optionalString (stdenv.buildPlatform.canExecute stdenv.hostPlatform) ''
    for shell in bash fish zsh; do
      installShellCompletion --cmd vector --$shell <($out/bin/vector completion $shell)
    done
  '';

  nativeInstallCheckInputs = [
    versionCheckHook
  ];
  doInstallCheck = true;

  passthru = {
    tests = nixosTests.vector;
    updateScript = nix-update-script { };
  };

  meta = {
    description = "High-performance observability data pipeline";
    homepage = "https://github.com/vectordotdev/vector";
    changelog = "https://github.com/vectordotdev/vector/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mpl20;
    maintainers = with lib.maintainers; [
      adamcstephens
      thoughtpolice
      happysalada
    ];
    platforms = with lib.platforms; all;
    mainProgram = "vector";
  };
})
