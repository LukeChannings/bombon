{
  lib,
  runCommand,
  jq,
  fetchurl,
}:

let

  # A `mirror://` URL is no URL a reader of the SBOM can download, so take its
  # first mirror instead.
  resolveUrl = url: lib.head ((fetchurl.resolveUrl or lib.singleton) url);

  # The VCS references of a source: its `urls` for a `fetchurl`-style source,
  # or the repository and revision for one fetched from git, which has no
  # `urls`. `fetchgit` and the archives `fetchFromGitHub` and its siblings
  # download name their repository in `gitRepoUrl`. Other fetchers that have a
  # `rev`, like `fetchhg`, are no git repository.
  #
  # The latter is written `git+<repository>@<rev>` so that the revision is part
  # of the reference.
  srcUrls =
    src:
    if src ? urls then
      map resolveUrl src.urls
    else if src ? gitRepoUrl && src ? rev && src.gitRepoUrl != null && src.rev != null then
      [ "git+${lib.removePrefix "git+" src.gitRepoUrl}@${src.rev}" ]
    else
      [ ];

  # Find the outputs of a derivation.
  #
  # Returns a list of all derivations that correspond to an output of the input
  # derivation.
  drvOutputs =
    drv: if builtins.hasAttr "outputs" drv then map (output: drv.${output}) drv.outputs else [ drv ];

  # Find the dependencies of a derivation via it's `drvAttrs`.
  #
  # Returns a list of all dependencies.
  drvDeps =
    drv:
    lib.mapAttrsToList (
      _k: v:
      if lib.isDerivation v then
        (drvOutputs v)
      else if lib.isList v then
        lib.concatMap drvOutputs (lib.filter lib.isDerivation v)
      else
        [ ]
    ) drv.drvAttrs;

  wrap = drv: {
    key = drv.outPath;
    inherit drv;
  };

  # Walk through the whole DAG of dependencies of `drvs`, using the `outPath` as
  # an index for the elements, so that an element reached from several of them is
  # listed once.
  #
  # Returns a list of all of `drvs`' buildtime dependencies, sorted by store path
  # so that the order of the walk, which depends on the roots, does not leak
  # into the output.
  # Elements in the list have two fields:
  #
  #  - key: the store path of the input.
  #  - drv: the actual derivation object.
  #
  # All outputs are included because they have different outPaths
  buildtimeDerivations =
    drvs:
    lib.sort (a: b: a.key < b.key) (
      builtins.genericClosure {
        startSet = map wrap (lib.concatMap drvOutputs drvs);
        operator = item: map wrap (lib.concatLists (drvDeps item.drv));
      }
    );

  # The patches a derivation applies. Some derivations, like gnulib, are no
  # patched package themselves and keep an attribute set of patches for their
  # consumers in `patches`, which is no patch.
  patchesOf =
    drv:
    lib.filter (p: lib.isDerivation p || lib.isString p || lib.isPath p) (
      lib.flatten (drv.patches or [ ])
    );

  # Like lib.getAttrs but omit attrs that do not exist.
  optionalGetAttrs =
    names: attrs: lib.genAttrs (builtins.filter (x: lib.hasAttr x attrs) names) (name: attrs.${name});

  # Retrieve only the required fields from a derivation.
  #
  # Also renames outPath so that builtins.toJSON actually emits JSON and not
  # only the nix store path.
  fields =
    drv:
    let
      # A derivation whose `meta.license` is a hand-rolled attrset or a plain string
      # does not carry `licenseType`, so `lib.licenses.toSPDX` throws
      # `attribute 'licenseType' missing` and aborts the entire SBOM. Guard the call.
      toSPDX =
        license:
        if license ? licenseType then
          lib.licenses.toSPDX license
        else if lib.isString license then
          license
        else if license ? spdxId then
          license.spdxId
        else
          "LicenseRef-unknown";

      # Only what the transformer reads: the rest of `meta` (platforms,
      # maintainers, long descriptions, ...) is most of the walk's bytes.
      keepAttrs = names: x: if lib.isAttrs x then optionalGetAttrs names x else x;

      meta =
        optionalGetAttrs [
          "homepage"
          "description"
          "position"
        ] drv.meta
        // lib.optionalAttrs (drv.meta ? license) {
          license =
            if lib.isList drv.meta.license then
              map (keepAttrs [
                "fullName"
                "spdxId"
              ]) drv.meta.license
            else
              toSPDX drv.meta.license;
        }
        // lib.optionalAttrs (drv.meta ? identifiers) {
          identifiers =
            let
              identifiers = keepAttrs [
                "cpe"
                "purl"
                "possibleCPEs"
              ] drv.meta.identifiers;
            in
            if lib.isAttrs identifiers && lib.isList (identifiers.possibleCPEs or null) then
              identifiers // { possibleCPEs = map (keepAttrs [ "cpe" ]) identifiers.possibleCPEs; }
            else
              identifiers;
        };
    in
    (optionalGetAttrs [
      "name"
      "pname"
      "version"
      "outputName"
      "outputHash"
    ] drv)
    // {
      path = drv.outPath;
      patches = patchesOf drv;
      # Where the patches that were fetched (e.g. with `fetchpatch`) come from, by store path.
      patchUrls = lib.listToAttrs (
        lib.concatMap (
          patch:
          lib.optional (lib.isDerivation patch && (patch.urls or [ ]) != [ ]) {
            name = builtins.unsafeDiscardStringContext patch.outPath;
            value = resolveUrl (lib.head patch.urls);
          }
        ) (patchesOf drv)
      );
      # The store paths of this derivation's direct build-time dependencies, so the transformer can emit build-time `dependsOn` edges.
      buildReferences = lib.unique (map (o: o.outPath) (lib.concatLists (drvDeps drv)));
    }
    // lib.optionalAttrs (drv ? src && srcUrls drv.src != [ ]) {
      src = {
        urls = srcUrls drv.src;
      }
      // lib.optionalAttrs (drv.src ? outputHash) {
        hash = drv.src.outputHash;
      };
    }
    # Several sources share no hash.
    // lib.optionalAttrs (!(drv ? src) && lib.isList (drv.srcs or null)) {
      src.urls = lib.concatMap srcUrls drv.srcs;
    }
    // lib.optionalAttrs (drv ? bombonVendoredSbom) {
      vendoredSbom = drv.bombonVendoredSbom.outPath;
    }
    // lib.optionalAttrs (drv ? meta) {
      inherit meta;
    };

in

drv:
{
  extraPaths ? [ ],
  describe ? [ ],
}:

let

  entries = map (item: {
    inherit (item) key;
    fields = fields item.drv;
  }) (buildtimeDerivations ([ drv ] ++ extraPaths));

  # A described derivation is not walked and has no build-time edges of its
  # own: it only names the store paths of its outputs. One that does not
  # evaluate is left out, since a description is never a reason for the SBOM
  # not to evaluate. It is forced as the JSON it becomes, which names a patch
  # by its store path, rather than deeply, which would walk into the patch's
  # derivation.
  described = lib.concatMap (
    described:
    let
      attempt = builtins.tryEval (
        let
          outputs = map (output: {
            key = output.outPath;
            fields = removeAttrs (fields output) [ "buildReferences" ] // {
              described = true;
            };
          }) (drvOutputs described);
        in
        builtins.seq (builtins.toJSON outputs) outputs
      );
    in
    if attempt.success then attempt.value else [ ]
  ) describe;

  # The first `width` characters of the store hash: a store path's hash has no
  # structure, so the entries spread evenly over at most 32^width shards.
  shardKey =
    width: key:
    builtins.substring (builtins.stringLength builtins.storeDir + 1) width (
      builtins.unsafeDiscardStringContext key
    );

  # The shards are named and written without any mention of the root, so that
  # roots which reach the same entries (and a root at two commits) share them.
  # Only the shard that holds an entry that differs is new.
  #
  # The transformer reads only the patches and vendored SBOMs. The other store
  # paths are just names to it, and with their context building the SBOM
  # would realise the whole build closure.
  #
  # Descriptions differ more between roots than the walk does, since each
  # root describes what it holds, so they are kept apart from it and split
  # finer.
  shardsOf =
    prefix: width: items:
    lib.mapAttrsToList (
      shard: items:
      builtins.toFile "${prefix}-${shard}.json" (
        builtins.unsafeDiscardStringContext (builtins.toJSON (map (item: item.fields) items))
      )
    ) (builtins.groupBy (item: shardKey width item.key) items);

  shards =
    shardsOf "bombon-buildtime-dependencies" 1 entries ++ shardsOf "bombon-described" 2 described;

  readPaths = lib.concatMap (
    item: item.fields.patches ++ lib.optional (item.fields ? vendoredSbom) item.fields.vendoredSbom
  ) (entries ++ described);

in

# Join the shards and format the json so that the transformer can better report
# where errors occur. The transformer collects the entries by their path, so
# their order does not matter to it.
runCommand "${drv.name}-buildtime-dependencies.json"
  {
    # There are too many paths for an environment variable.
    __structuredAttrs = true;
    inherit readPaths;
    passthru = { inherit shards; };
  }
  ''
    ${jq}/bin/jq --slurp 'add // []' ${lib.escapeShellArgs shards} > "$out"
  ''
