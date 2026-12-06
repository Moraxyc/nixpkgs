{
  lib,
  stdenv,
  jemalloc,
  writeText,

  unprefixed ? false,
  static ? false,
}:

let
  # On some platforms the unprefixed feature will be ignored. musl has been supported since
  # tikv-jemalloc-sys 0.6.0 (tikv/jemallocator#70):
  # https://github.com/tikv/jemallocator/blob/925d69692478/jemalloc-sys/src/env.rs
  unprefixed' = unprefixed && !stdenv.hostPlatform.isDarwin && !stdenv.hostPlatform.isAndroid;

  mkJemallocHook =
    library:
    writeText "setup-hook.sh" ''
      export JEMALLOC_OVERRIDE="@out@/lib/${library}"
    '';

in
jemalloc.overrideAttrs (
  oldAttrs:
  {
    configureFlags =
      oldAttrs.configureFlags
      ++ [
        "--with-private-namespace=_rjem_"
      ]
      ++ lib.optionals (!unprefixed') [
        "--with-jemalloc-prefix=_rjem_"
      ];

    setupHook = mkJemallocHook "libjemalloc${stdenv.hostPlatform.extensions.library}";
  }
  // lib.optionalAttrs static {
    dontDisableStatic = true;
    setupHook = mkJemallocHook "libjemalloc_pic.a";
  }
)
