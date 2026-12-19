{
  pkgs,
  buildBom,
  buildtimeDependencies,
  passthruVendoredSbom,
}:

let
  rustPassthru = pkg: passthruVendoredSbom.rust pkg { inherit pkgs; };
  npmPassthru = pkg: passthruVendoredSbom.npm pkg { inherit pkgs; };
  pnpmPassthru = pkg: passthruVendoredSbom.pnpm pkg { inherit pkgs; };
  goPassthru = pkg: passthruVendoredSbom.go pkg { inherit pkgs; };
  composerPassthru = pkg: passthruVendoredSbom.composer pkg { inherit pkgs; };

  # A license that is not in `lib.licenses`, like that of a company's own product.
  handRolledLicense = pkgs.runCommand "hand-rolled-license-1.0" {
    meta.license = {
      shortName = "acme-proprietary";
      fullName = "ACME proprietary";
      spdxId = "LicenseRef-acme-proprietary";
      free = true;
    };
  } "touch $out";

  fetchgitSource = pkgs.fetchgit {
    url = "https://example.org/hello.git";
    rev = "0123456789abcdef0123456789abcdef01234567";
    hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
  };

  # fetchFromGitHub downloads an archive, but still names its repository and rev.
  githubArchiveSource = pkgs.fetchFromGitHub {
    owner = "example";
    repo = "hello";
    tag = "v1.0";
    hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
  };

  # The attributes of the fetchers' derivations that bombon reads, without
  # making them inputs: building the Bom must neither fetch the source nor need
  # network access.
  gitSrc = {
    inherit (fetchgitSource)
      url
      gitRepoUrl
      rev
      outputHash
      ;
  };
  githubSrc = { inherit (githubArchiveSource) url gitRepoUrl rev; };

  # A fetcher with a rev that is not git, like fetchhg.
  hgSrc = {
    url = "https://example.org/hello";
    rev = "42";
  };

  sourceOf =
    name: src:
    pkgs.runCommand name {
      __structuredAttrs = true;
      inherit src;
    } "touch $out";

  fromGit = sourceOf "from-git-1.0" gitSrc;
  fromGithub = sourceOf "from-github-1.0" githubSrc;
  fromHg = sourceOf "from-hg-1.0" hgSrc;

  fromGitAndTarball = pkgs.runCommand "from-git-and-tarball-1.0" {
    __structuredAttrs = true;
    srcs = [
      gitSrc
      { urls = [ "https://example.org/hello.tar.gz" ]; }
    ];
  } "touch $out";

  buildtimeOptions = {
    includeBuildtimeDependencies = true;
  };

  fetchedPatch = pkgs.runCommand "fetched.patch" {
    urls = [ "https://example.org/fetched.patch" ];
  } "printf -- '--- a\\n+++ b\\n' > $out";

  localPatch = pkgs.writeText "local.patch" "--- c\n+++ d\n";

  patched = pkgs.runCommand "patched-1.0" {
    patches = [
      fetchedPatch
      localPatch
    ];
  } "touch $out";

  # This list cannot grow indefinitely because building a Bom requires all
  # builtime dependencies to be downloaded or built. A lot of time is spent
  # evaluating, downloading, and building.
  testDerivations = with pkgs; [
    {
      name = "hello";
      drv = hello;
      options = { };
    }
    {
      name = "hello-buildtime";
      drv = hello;
      options = buildtimeOptions;
    }
    # A pattern with characters that are special to the shell and a leading dash
    {
      name = "hello-excludes";
      drv = hello;
      options = {
        excludes = [ "-(libunistring|libidn2)-[0-9.]*$" ];
      };
    }

    {
      name = "python3";
      drv = python3;
      options = { };
    }
    # Sacrificed to make space for the LLVM test
    # {
    #   name = "python3-buildtime";
    #   drv = python3;
    #   options = buildtimeOptions;
    # }

    # Takes too much storage for GitHub Actions
    # weird string license in buildtimeDependencies
    # {
    #   name = "poetry";
    #   drv = poetry;
    #   options = { };
    # }
    # Takes too much storage for GitHub Actions
    # {
    #   name = "poetry-buildtime";
    #   drv = poetry;
    #   options = buildtimeOptions;
    # }

    {
      name = "git";
      drv = git;
      options = { };
    }
    {
      name = "git-buildtime";
      drv = git;
      options = buildtimeOptions;
    }

    {
      name = "git-extra-paths";
      drv = git;
      options = {
        extraPaths = [ hello ];
      };
    }
    # Takes too much storage for GitHub Actions
    # {
    #   name = "git-extra-paths-buildtime";
    #   drv = git;
    #   options = buildtimeOptions // {
    #     extraPaths = [ poetry ];
    #   };
    # }

    {
      name = "cloud-hypervisor";
      drv = rustPassthru cloud-hypervisor;
      options = { };
    }
    {
      name = "cloud-hypervisor-buildtime";
      drv = rustPassthru cloud-hypervisor;
      options = buildtimeOptions;
    }

    {
      name = "pyright";
      drv = npmPassthru pyright;
      options = { };
    }
    {
      name = "pyright-buildtime";
      drv = npmPassthru pyright;
      options = buildtimeOptions;
    }

    {
      name = "taze";
      drv = pnpmPassthru taze;
      options = { };
    }
    {
      name = "taze-buildtime";
      drv = pnpmPassthru taze;
      options = buildtimeOptions;
    }

    # A store that is not writable, like a store used from the Nix store
    {
      name = "taze-read-only-store";
      drv = pnpmPassthru (
        taze.overrideAttrs {
          preConfigure = ''
            makeStoreReadOnly() {
              chmod -R a-w "$(pnpm config get store-dir)"
            }
            postConfigureHooks+=(makeStoreReadOnly)
          '';
        }
      );
      options = { };
    }

    {
      name = "lessc";
      drv = pnpmPassthru lessc;
      options = { };
    }

    {
      name = "age";
      drv = goPassthru age;
      options = { };
    }
    {
      name = "age-buildtime";
      drv = goPassthru age;
      options = buildtimeOptions;
    }

    {
      name = "psysh";
      drv = composerPassthru psysh;
      options = { };
    }

    # A fetchgit source with a url and a rev
    {
      name = "from-git";
      drv = fromGit;
      options = { };
    }

    # Multiple src urls
    {
      name = "kexec-tools";
      drv = kexec-tools;
      options = { };
    }

    # compound license
    {
      name = "llvm";
      drv = llvm;
      options = { };
    }
  ];

  cycloneDxVersion = "1.7";

  cycloneDxSpec = pkgs.fetchFromGitHub {
    owner = "CycloneDX";
    repo = "specification";
    # Potentially download a newer version than the one being checked because
    # it includes updated SPDX identifiers. They are stored in a file that just
    # lives alongside the CycloneDX schema file.
    rev = cycloneDxVersion;
    sha256 = "sha256-30u5dqNj3xgVO2MONdHJIoqwdgFSbyOwBQQc0AnoDWM=";
  };

  buildBomAndValidate =
    drv: options:
    pkgs.runCommand "${drv.name}-bom-validation" { nativeBuildInputs = [ pkgs.check-jsonschema ]; } ''
      sbom="${buildBom drv options}"
      check-jsonschema \
        --schemafile "${cycloneDxSpec}/schema/bom-${cycloneDxVersion}.schema.json" \
        --base-uri "${cycloneDxSpec}/schema/bom-${cycloneDxVersion}.schema.json" \
        "$sbom"
      ln -s $sbom $out
    '';

  # Two roots that reach the same dependencies and differ only in themselves,
  # like the toplevels of two machines of one platform.
  walkRoot =
    name:
    pkgs.runCommand name {
      buildInputs = [
        pkgs.hello
        pkgs.zlib
      ];
    } "touch $out";
  walkA = walkRoot "walk-a";
  walkB = walkRoot "walk-b";

  # nixpkgs derives `meta.identifiers` from the parts, and adds `v1` and the parts themselves.
  metaFixture = pkgs.runCommand "meta-fixture-1.0" {
    pname = "meta-fixture";
    version = "1.0";
    meta = {
      description = "A package with a list of licenses and identifiers";
      license = [
        pkgs.lib.licenses.mit
        pkgs.lib.licenses.asl20
      ];
      identifiers = {
        cpeParts = pkgs.lib.meta.cpeFullVersionWithVendor "acme" "1.0";
        purlParts = {
          type = "generic";
          spec = "meta-fixture@1.0";
        };
      };
      longDescription = "Not read by the transformer";
      platforms = pkgs.lib.platforms.all;
    };
  } "touch $out";
  metaRoot = pkgs.runCommand "meta-root" {
    buildInputs = [
      pkgs.hello
      metaFixture
    ];
  } "touch $out";
  shardsOf = drv: (buildtimeDependencies drv { }).shards;

  # A version ending in a build id: from its store path alone it cannot be told
  # from a version followed by an output's name.
  hidden = pkgs.runCommand "hidden-1.0-abc" {
    __structuredAttrs = true;
    pname = "hidden";
    version = "1.0-abc";
    src.urls = [ "https://example.org/hidden-1.0-abc.tar.gz" ];
    patches = [ (pkgs.writeText "hidden.patch" "--- a\n+++ b\n") ];
  } "touch $out";

  # Reaches `hidden` only through the context of a string, which the walk does
  # not follow.
  hiding = pkgs.runCommand "hiding-1.0" { } "echo ${hidden} > $out";

  unreferenced = pkgs.runCommand "unreferenced-1.0" { } "touch $out";

  # Reaches `guessed` only through the context of a string, which the walk does
  # not follow, so bombon knows it by its store path alone.
  guessed = pkgs.runCommand "guessed-1.0" { } "touch $out";
  guessing = pkgs.runCommand "guessing-1.0" { buildInputs = [ pkgs.hello ]; } ''
    echo ${guessed} ${pkgs.hello} > $out
  '';

  # Keeps patches for its consumers in `patches`, like gnulib.
  patchHolder = pkgs.runCommand "patch-holder-1.0" {
    __structuredAttrs = true;
    pname = "patch-holder";
    version = "1.0";
    patches.for-consumers = pkgs.writeText "for-consumers.patch" "--- a\n+++ b\n";
  } "touch $out";
  holding = pkgs.runCommand "holding-1.0" { } "echo ${patchHolder} > $out";

  genAttrsFromDrvs =
    drvs: f: builtins.listToAttrs (map (d: pkgs.lib.nameValuePair d.name (f d.drv d.options)) drvs);
in
genAttrsFromDrvs testDerivations buildBomAndValidate
// {
  # The src of a fetchgit source has a url and a rev instead of urls.
  fetchgit-revision = pkgs.runCommand "fetchgit-revision" { nativeBuildInputs = [ pkgs.jq ]; } ''
    sbom="${buildBom fromGit { }}"
    jq -e '[.metadata.component.externalReferences[] | select(.type == "vcs")]
      | map(.url) == ["git+https://example.org/hello.git@0123456789abcdef0123456789abcdef01234567"]' "$sbom"
    jq -e '[.metadata.component.externalReferences[] | select(.type == "vcs") | .hashes | length > 0] | all' "$sbom"
    touch $out
  '';

  # A GitHub archive names its repository and the tag it was fetched at.
  github-archive-revision =
    pkgs.runCommand "github-archive-revision" { nativeBuildInputs = [ pkgs.jq ]; }
      ''
        sbom="${buildBom fromGithub { }}"
        jq -e '[.metadata.component.externalReferences[] | select(.type == "vcs") | .url]
          == ["git+https://github.com/example/hello.git@refs/tags/v1.0"]' "$sbom"
        touch $out
      '';

  # A rev alone does not make a source a git repository.
  non-git-revision = pkgs.runCommand "non-git-revision" { nativeBuildInputs = [ pkgs.jq ]; } ''
    sbom="${buildBom fromHg { }}"
    jq -e '.metadata.component | has("externalReferences") | not' "$sbom"
    touch $out
  '';

  # A fetchgit source next to a fetchurl source in srcs.
  srcs-fetchgit-revision =
    pkgs.runCommand "srcs-fetchgit-revision" { nativeBuildInputs = [ pkgs.jq ]; }
      ''
        sbom="${buildBom fromGitAndTarball { }}"
        jq -e '[.metadata.component.externalReferences[] | select(.type == "vcs") | .url]
          | length == 2 and (map(startswith("git+https://example.org/hello.git@0123456789abcdef0123456789abcdef01234567")) | any) and (map(startswith("https://")) | any)' "$sbom"
        touch $out
      '';

  # The src of hello is fetched from a mirror:// URL.
  mirror-url = pkgs.runCommand "mirror-url" { nativeBuildInputs = [ pkgs.jq ]; } ''
    sbom="${buildBom pkgs.hello { }}"
    jq -e '[.metadata.component.externalReferences[] | select(.type == "vcs") | .url] | length > 0 and all(startswith("https://"))' "$sbom"
    touch $out
  '';

  # tzdata has `srcs` instead of a `src`.
  srcs-urls = pkgs.runCommand "srcs-urls" { nativeBuildInputs = [ pkgs.jq ]; } ''
    sbom="${buildBom pkgs.tzdata { }}"
    jq -e '[.metadata.component.externalReferences[] | select(.type == "vcs") | .url] | length == ${toString (builtins.length pkgs.tzdata.srcs)} and all(startswith("https://"))' "$sbom"
    touch $out
  '';

  # A fetched patch names where it came from, a local one does not.
  patch-url = pkgs.runCommand "patch-url" { nativeBuildInputs = [ pkgs.jq ]; } ''
    sbom="${buildBom patched { }}"
    jq -e '[.metadata.component.pedigree.patches[].diff | .url]
      == ["https://example.org/fetched.patch", null]' "$sbom"
    touch $out
  '';

  # A described derivation names the store paths of its outputs, and only those
  # in the closure become components.
  describe = pkgs.runCommand "describe" { nativeBuildInputs = [ pkgs.jq ]; } ''
    plain="${buildBom hiding { }}"
    described="${
      buildBom hiding {
        describe = [
          hidden
          unreferenced
        ];
        includeBuildtimeDependencies = true;
      }
    }"
    broken="${buildBom hiding { describe = [ (hidden // { outputs = throw "fixture"; }) ]; }}"
    jq -e '[.components[] | select(.name | startswith("hidden"))] | length == 0' "$plain"
    jq -e '[.components[] | select(.name == "hidden")]
      | length == 1
        and .[0].version == "1.0-abc"
        and (.[0].externalReferences | map(.url)) == ["https://example.org/hidden-1.0-abc.tar.gz"]
        and (.[0].pedigree.patches | length) == 1' "$described"
    jq -e '[.components[] | select(.name | startswith("unreferenced"))] | length == 0' "$described"
    jq -e '[.components[] | select(.name | startswith("hidden"))] | length == 0' "$broken"
    touch $out
  '';

  # Without the fallback, a store path no derivation describes is left out
  # instead of named from the store path.
  no-store-path-fallback =
    pkgs.runCommand "no-store-path-fallback" { nativeBuildInputs = [ pkgs.jq ]; }
      ''
        plain="${buildBom guessing { }}"
        strict="${buildBom guessing { storePathFallback = false; }}"
        jq -e '[.components[] | select(.name == "guessed")] | length == 1' "$plain"
        jq -e '[.components[] | select(.name == "guessed")] | length == 0' "$strict"
        jq -e '[.components[] | select(.name == "hello")] | length == 1' "$strict"
        touch $out
      '';

  # A described store path is kept without the fallback.
  described-without-fallback =
    pkgs.runCommand "described-without-fallback" { nativeBuildInputs = [ pkgs.jq ]; }
      ''
        sbom="${
          buildBom hiding {
            describe = [ hidden ];
            storePathFallback = false;
          }
        }"
        jq -e '[.components[] | select(.name == "hidden" and .version == "1.0-abc")] | length == 1' "$sbom"
        touch $out
      '';

  # A `patches` that is not a list of patches is none.
  patches-attrset = pkgs.runCommand "patches-attrset" { nativeBuildInputs = [ pkgs.jq ]; } ''
    sbom="${buildBom holding { describe = [ patchHolder ]; }}"
    jq -e '[.components[] | select(.name == "patch-holder")]
      | length == 1 and (.[0] | has("pedigree") | not)' "$sbom"
    touch $out
  '';

  # The outputs of one derivation share a purl, and are kept apart without
  # deduplication.
  no-deduplicate = pkgs.runCommand "no-deduplicate" { nativeBuildInputs = [ pkgs.jq ]; } ''
    plain="${buildBom pkgs.curl { }}"
    all="${buildBom pkgs.curl { deduplicate = false; }}"
    jq -e '[.components[] | select(.name == "curl")] | length == 1' "$plain"
    jq -e '[.components[] | select(.name == "curl") | ."bom-ref"]
      | length > 1 and length == (unique | length)' "$all"
    touch $out
  '';

  hand-rolled-license =
    pkgs.runCommand "hand-rolled-license-check" { nativeBuildInputs = [ pkgs.jq ]; }
      ''
        sbom="${buildBom handRolledLicense { }}"
        jq -e '[.metadata.component.licenses[].expression] | unique == ["LicenseRef-acme-proprietary"]' "$sbom"
        touch $out
      '';

  # The component records where Nixpkgs defines the package.
  meta-position = pkgs.runCommand "meta-position" { nativeBuildInputs = [ pkgs.jq ]; } ''
    sbom="${buildBom pkgs.hello { }}"
    jq -e '[.metadata.component.properties[] | select(.name == "nix:meta:position") | .value]
      | length == 1 and (.[0] | test("/hello/package[.]nix:[0-9]+$"))' "$sbom"
    touch $out
  '';

  # The walk is split into shards named after the first character of the store
  # hash of their entries, by nothing else, so that roots share them. Two roots
  # differ in the shard of each of their own entries.
  buildtime-shards =
    let
      shardsA = shardsOf walkA;
      shardsB = shardsOf walkB;
      onlyInA = pkgs.lib.subtractLists shardsB shardsA;
      onlyInB = pkgs.lib.subtractLists shardsA shardsB;
    in
    pkgs.runCommand "buildtime-shards" { nativeBuildInputs = [ pkgs.jq ]; } ''
      ${
        if
          pkgs.lib.length shardsA > 2
          && pkgs.lib.length onlyInA >= 1
          && pkgs.lib.length onlyInA <= 2
          && pkgs.lib.length onlyInB >= 1
          && pkgs.lib.length onlyInB <= 2
        then
          ""
        else
          ''
            echo "the walks of two roots differ in ${toString (pkgs.lib.length onlyInA)} and ${toString (pkgs.lib.length onlyInB)} shards, expected 1 or 2 (their own entries) of ${toString (pkgs.lib.length shardsA)}" >&2
            exit 1
          ''
      }

      for shard in ${toString shardsA}; do
        name=$(basename "$shard")
        if ! [[ "$name" =~ ^[0-9a-z]{32}-bombon-buildtime-dependencies-[0-9a-df-np-sv-z]\.json$ ]]; then
          echo "unexpected shard name: $name" >&2
          exit 1
        fi
        key=''${name%.json}
        key=''${key: -1}
        jq -e --arg key "$key" '
          length > 0
          and all(.[]; (.path | ltrimstr("${builtins.storeDir}/") | .[0:1]) == $key)
          and ([.[].path] == ([.[].path] | sort))
        ' "$shard"
      done

      jq -e --slurp '
        add | (map(.path) | length) == (map(.path) | unique | length)
      ' ${toString shardsA}

      touch $out
    '';

  # Descriptions are kept in shards of their own, so they leave the walk's as
  # they are.
  described-shards =
    let
      plain = shardsOf walkA;
      described = (buildtimeDependencies walkA { describe = [ hidden ]; }).shards;
      added = pkgs.lib.subtractLists plain described;
    in
    pkgs.runCommand "described-shards" { nativeBuildInputs = [ pkgs.jq ]; } ''
      ${
        if pkgs.lib.all (shard: pkgs.lib.elem shard described) plain && pkgs.lib.length added == 1 then
          ""
        else
          ''
            echo "describing one derivation added ${toString (pkgs.lib.length added)} shards to the walk's" >&2
            exit 1
          ''
      }
      name=$(basename ${toString added})
      [[ "$name" =~ ^[0-9a-z]{32}-bombon-described-[0-9a-df-np-sv-z]{2}\.json$ ]] \
        || { echo "unexpected shard name: $name" >&2; exit 1; }
      jq -e 'length == 1 and .[0].described and .[0].pname == "hidden"' ${toString added}
      touch $out
    '';

  # Only the `meta` fields that the transformer reads are in the walk.
  buildtime-meta =
    let
      expectedLicenses = map (license: {
        inherit (license) fullName spdxId;
      }) metaFixture.meta.license;
    in
    pkgs.runCommand "buildtime-meta" { nativeBuildInputs = [ pkgs.jq ]; } ''
      jq -e --slurp --argjson licenses '${builtins.toJSON expectedLicenses}' '
        add as $entries
        | ($entries | map(.meta // {} | keys[]) | unique
            | all(. as $k | ["description", "homepage", "identifiers", "license", "position"] | index($k)))
        and ($entries | map(select(.pname == "hello") | .meta) | .[0]
            | (.description | type) == "string" and (.homepage | type) == "string"
              and .license == "GPL-3.0-or-later" and (.position | type) == "string")
        and ($entries | map(select(.name == "meta-fixture-1.0")) | length == 1)
        and ($entries | map(select(.name == "meta-fixture-1.0") | .meta) | .[0]
            | (keys == ["description", "identifiers", "license", "position"])
              and .license == $licenses
              and (.license | length) == 2
              and .identifiers == {
                cpe: "cpe:2.3:a:acme:meta-fixture:1.0:*:*:*:*:*:*:*",
                purl: "pkg:generic/meta-fixture@1.0",
                possibleCPEs: [{cpe: "cpe:2.3:a:acme:meta-fixture:1.0:*:*:*:*:*:*:*"}]
              })
      ' ${toString (shardsOf metaRoot)}
      touch $out
    '';
}
