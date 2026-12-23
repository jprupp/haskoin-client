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
    # branch own-serial (jprupp/haskoin-core#529, on bytewise), at the commit
    # that stack.yaml names. When it is released, take it from its tag
    # (github:jprupp/haskoin-core/v5.0.0) and update stack.yaml likewise.
    haskoin-core = {
      url = "git+file:///home/jprupp/.cache/haskoin-work/core-json?rev=12d397779d31c3469f0079d8ad8cb7da82a268f5";
      flake = false;
    };
    # TEMPORARY: bytewise, from its branch first-release until it is on Hackage.
    bytewise = {
      url = "git+file:///home/jprupp/.cache/haskoin-work/bytewise-json?rev=b2393f54cc2d92a7cf853f73cbd759fa99cab858";
      flake = false;
    };
    # TEMPORARY: the owner's libraries at their master commits (see stack.yaml).
    murmur3 = {
      url = "github:jprupp/murmur3/da9625037629036d5673f15426356dda23fb75a1";
      flake = false;
    };
    secp256k1-haskell = {
      url = "github:jprupp/secp256k1-haskell/d6d745585d3fd6656b06782eefde4122a318f812";
      flake = false;
    };
    warpy = {
      url = "git+file:///home/jprupp/.cache/haskoin-work/warpy-json?rev=1275aca7deab76010a8c836c942841052775df29";
      flake = false;
    };
    # the test suite only
    testbed = {
      url = "github:jprupp/testbed/365615f756d9a3f7bfa3cc22fd786b8ec8286429";
      flake = false;
    };
    # for the test suite only
    warpy-server = {
      url = "git+file:///home/jprupp/.cache/haskoin-work/warpy-server-json?rev=15a6ca8ebe5e4fcf886fd524502f2d9dd88da09c";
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
            let python = pkgs.python3.withPackages (ps: [ ps.jsonschema ps.referencing ps.pyyaml ]);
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
            # TEMPORARY: tests off, as three of its own fail at the local commit 1275aca
            warpy = pkgs.haskell.lib.dontCheck (final.callCabal2nix "warpy" warpy { });
            # the test suite only
            warpy-server = pkgs.haskell.lib.dontCheck (final.callCabal2nix "warpy-server" warpy-server { });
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
