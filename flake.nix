{
  description = "haskoin-client built with Nix, for its tests and documentation";

  # The binary cache of the project (README of haskoin-core, "Development").
  # Nix reads it only from the flake itself.
  nixConfig = {
    extra-substituters = [ "https://packages.haskoin.com/nix" ];
    extra-trusted-public-keys = [ "packages.haskoin.com-1:CAHD+6SfMfX9ecXXerqQDPUqBn/xLzjcTqecq9eI/eg=" ];
  };

  inputs = {
    # the nixpkgs of haskoin-store's flake, so that both share their builds
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    # lib.haskellFlake, which makes the outputs
    tools.url = "github:jprupp/tools";
    # TEMPORARY: haskoin-core 5.0.0 is not released, so it comes from its
    # master, at the commit
    # that stack.yaml names. When it is released, take it from its tag
    # (github:jprupp/haskoin-core/v5.0.0) and update stack.yaml likewise.
    haskoin-core = {
      url = "github:jprupp/haskoin-core/404637d62a2041142754d22357c0299e4216b4b8";
      flake = false;
    };
    # TEMPORARY: bytewise, from its master until it is on Hackage.
    bytewise = {
      url = "github:jprupp/bytewise/cd07ecdc6c05714a00aa9627bf8fa719561c0c48";
      flake = false;
    };
    # TEMPORARY: the owner's libraries at their master commits (see stack.yaml).
    murmur3 = {
      url = "github:jprupp/murmur3/3efcd8219160793aa229c207e7e624809df1a8da";
      flake = false;
    };
    secp256k1-haskell = {
      url = "github:jprupp/secp256k1-haskell/1a9ccad67f91fb8dd04171ad297a79c71558ad36";
      flake = false;
    };
    warpy = {
      url = "github:jprupp/warpy/f689ee577f699272eba37474fb4be48b81acc625";
      flake = false;
    };
    # the test suite only
    testbed = {
      url = "github:jprupp/testbed/90997e00be94abf22e39493ec875cdff1e096160";
      flake = false;
    };
    # for the test suite only
    warpy-server = {
      url = "github:jprupp/warpy-server/bda9be2db2890c16a605c9efb9e99169a3050b5c";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, tools, murmur3, bytewise, haskoin-core, secp256k1-haskell, warpy, warpy-server, testbed }:
    tools.lib.haskellFlake {
      inherit nixpkgs;
      name = "haskoin-client";
      root = ./.;
      library = [ ./src ];
      # and the files of the tests, which they read at run time, from the
      # folder they run in
      tests = [ ./test ];
      perSystem = pkgs:
        let
          inherit (pkgs) lib;
          # The validator of the OpenAPI file of the store, which the tests run
          # once on each file (testbed's Testbed.Tool): the script and the
          # schemas that it reads, at the paths it expects of one another,
          # run by a Python with the three packages it imports. Everything of
          # it but this wrapper is in the binary cache of nixpkgs.
          openapiSource = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./scripts/validate-openapi.py
              ./test/data/oas-3.1-dialect-base.json
              ./test/data/oas-3.1-meta-base.json
              ./test/data/oas-3.1-schema-base.json
              ./test/data/oas-3.1-schema.json
            ];
          };
          openapi-validator =
            let python = pkgs.python3.withPackages (ps: [ ps.jsonschema ps.referencing ]);
            in pkgs.runCommand "openapi-validator" { } ''
              mkdir -p "$out/bin" "$out/share/openapi"
              cp -r ${openapiSource}/scripts ${openapiSource}/test "$out/share/openapi"
              cat > "$out/bin/openapi-validator" <<EOF
              #!${pkgs.runtimeShell}
              exec ${python}/bin/python3 -I "$out/share/openapi/scripts/validate-openapi.py" "\$@"
              EOF
              chmod +x "$out/bin/openapi-validator"
            '';
        in {
          # Our own libraries, which nixpkgs lacks; no Hackage overrides.
          overlay = final: prev: {
            # tests off: haskoin-core runs its own in its CI
            haskoin-core = pkgs.haskell.lib.dontCheck (final.callCabal2nix "haskoin-core" haskoin-core { });
            # nixpkgs has 1.5.0; needs >= 3.2.0. cabal2nix takes the C library
            # libsecp256k1 for the old Haskell binding of that name: name it.
            secp256k1-haskell =
              final.callCabal2nix "secp256k1-haskell" secp256k1-haskell { secp256k1 = pkgs.secp256k1; };
            warpy = final.callCabal2nix "warpy" warpy { };
            # the test suite only
            warpy-server = final.callCabal2nix "warpy-server" warpy-server { };
            murmur3 = final.callCabal2nix "murmur3" murmur3 { };
            bytewise = final.callCabal2nix "bytewise" bytewise { };
            testbed = final.callCabal2nix "testbed" testbed { };
          };
          cabalTools = hs: [ hs.hspec-discover ];
          # The program that the tests run (testbed's Testbed.Tool;
          # test/Haskoin/Store/ApiSpec.hs), by its full path in the store.
          # With none set, the tests run the same program in Podman, fetched
          # from this flake.
          testEnv.HASKOIN_TEST_OPENAPI_VALIDATOR = "${openapi-validator}/bin/openapi-validator";
          packages = { inherit openapi-validator; };
        };
    };
}
