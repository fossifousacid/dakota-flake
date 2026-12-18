{
  lib,
  stdenv,
  fetchurl,
  symlinkJoin,
  cmake,
  gfortran,
  perl,
  makeWrapper,
  blas,
  lapack,
  boost188,
  gsl,
  hdf5-cpp,
  nlopt,
  mpi,
  jdk,
  python3,
}:

let
  version = "7.0.0";

  # Boost >= 1.90 no longer pulls in boost/core/demangle.hpp transitively,
  # which MUQ's WorkPiece.cpp relies on; use the newest release that does.
  boost = boost188;

  src = fetchurl {
    url = "https://github.com/snl-dakota/dakota/releases/download/v${version}/dakota-${version}-public-src-cli.tar.gz";
    hash = "sha256-v14nHFejS8EgviF1EFnPKbC4or6R2wAjaZqK14J9z6E=";
  };

  # Python used for Dakota's scripts, the linked (direct) Python interface,
  # the dakota.environment / dakota.study wrappers, and Python surrogates.
  python = python3.withPackages (ps: [
    ps.numpy
    ps.scipy
    ps.h5py
    ps.pydantic
    ps.pyyaml
  ]);

  # MUQ's own find modules expect headers and libraries under one prefix and
  # otherwise download and build private copies of HDF5 and Boost.
  muqHdf5 = symlinkJoin {
    name = "muq-hdf5";
    paths = [
      (lib.getDev hdf5-cpp)
      (lib.getLib hdf5-cpp)
    ];
  };
  muqBoost = symlinkJoin {
    name = "muq-boost";
    paths = [
      (lib.getDev boost)
      (lib.getLib boost)
    ];
  };

  # NOWPAC, built on its own from the copy in Dakota's source tree. Built
  # in-tree, it downloads NLopt 2.4.2 at build time; standalone it uses the
  # nixpkgs NLopt, and Dakota consumes it via HAVE_EXTERNAL_NOWPAC.
  nowpac = stdenv.mkDerivation {
    pname = "dakota-nowpac";
    inherit version src;
    sourceRoot = "dakota-${version}-public-src-cli/packages/external/snowpac";

    nativeBuildInputs = [ cmake ];
    buildInputs = [
      boost
      nlopt
    ];

    preConfigure = ''
      # Build against the same Eigen that Dakota bundles and compiles with.
      appendToVar cmakeFlags "-DNOWPAC_EIGEN_INCLUDE_PATH=$(realpath ../eigen3/include/eigen3)"
    '';

    cmakeFlags = [
      (lib.cmakeFeature "CMAKE_POLICY_VERSION_MINIMUM" "3.5")
      # libnowpac.a is linked into Dakota's shared libraries.
      (lib.cmakeBool "CMAKE_POSITION_INDEPENDENT_CODE" true)
      (lib.cmakeFeature "NOWPAC_ENABLE_SHARED" "ON")
      (lib.cmakeFeature "NOWPAC_INSTALL_PREFIX" (placeholder "out"))
      (lib.cmakeFeature "NOWPAC_NLOPT_INCLUDE_PATH" "${lib.getDev nlopt}/include")
      (lib.cmakeFeature "NOWPAC_NLOPT_LIBRARY_PATH" "${lib.getLib nlopt}/lib")
    ];
  };
in
stdenv.mkDerivation (finalAttrs: {
  pname = "dakota";
  inherit version src;

  nativeBuildInputs = [
    cmake
    gfortran
    perl
    makeWrapper
    python
    jdk
  ];

  buildInputs = [
    blas
    lapack
    boost
    gsl
    hdf5-cpp
    nlopt
    mpi
    python
    jdk
  ];

  propagatedBuildInputs = [ mpi ];

  postPatch = ''
    patchShebangs .
  '';

  cmakeFlags = [
    # Several bundled TPLs still declare cmake_minimum_required < 3.5.
    (lib.cmakeFeature "CMAKE_POLICY_VERSION_MINIMUM" "3.5")
    # GCC >= 15 defaults to C23, where K&R-style declarations such as
    # `int **imatrix();` (DDACE, LHS, ...) mean "no arguments".
    (lib.cmakeFeature "CMAKE_C_FLAGS" "-std=gnu17")
    (lib.cmakeBool "BUILD_SHARED_LIBS" true)
    (lib.cmakeBool "DAKOTA_ENABLE_TESTS" false)
    (lib.cmakeBool "DAKOTA_INSTALL_DYNAMIC_DEPS" false)
    (lib.cmakeFeature "BLAS_LIBS" "${lib.getLib blas}/lib/libblas${stdenv.hostPlatform.extensions.sharedLibrary}")
    (lib.cmakeFeature "LAPACK_LIBS" "${lib.getLib lapack}/lib/liblapack${stdenv.hostPlatform.extensions.sharedLibrary}")

    # Parallelism
    (lib.cmakeBool "DAKOTA_HAVE_MPI" true)

    # Optional system libraries
    (lib.cmakeBool "DAKOTA_HAVE_GSL" true)
    (lib.cmakeBool "DAKOTA_HAVE_HDF5" true)
    # Deprecated Motif plotting; does not compile unpatched with GCC >= 14.
    (lib.cmakeBool "HAVE_X_GRAPHICS" false)

    # Optional bundled TPLs that are off by default
    # C3 is not enabled: the 7.0.0 release tarball's copy cannot be
    # configured/linked into Dakota without source changes.
    (lib.cmakeBool "HAVE_QUESO" true)
    (lib.cmakeBool "HAVE_MUQ" true)
    (lib.cmakeFeature "MUQ_HDF5_DIR" "${muqHdf5}")
    (lib.cmakeFeature "MUQ_BOOST_DIR" "${muqBoost}")
    (lib.cmakeBool "HAVE_NOWPAC" true)
    (lib.cmakeBool "HAVE_EXTERNAL_NOWPAC" true)
    (lib.cmakeFeature "NOWPAC_BINARY_DIR" "${nowpac}")
    (lib.cmakeFeature "DAKOTA_NOWPAC_ROOT_DIR" "${nowpac}/nowpac")
    (lib.cmakeFeature "DAKOTA_NOWPAC_NLOPT_ROOT" "${lib.getDev nlopt}")

    # Python
    (lib.cmakeFeature "Python3_EXECUTABLE" "${python.interpreter}")
    (lib.cmakeBool "DAKOTA_PYTHON" true)
    (lib.cmakeBool "DAKOTA_PYTHON_DIRECT_INTERFACE" true)
    (lib.cmakeBool "DAKOTA_PYTHON_DIRECT_INTERFACE_NUMPY" true)
    (lib.cmakeBool "DAKOTA_PYTHON_WRAPPER" true)
    (lib.cmakeBool "DAKOTA_PYTHON_STUDY" true)
    (lib.cmakeBool "DAKOTA_PYTHON_SURROGATES" true)
    (lib.cmakeBool "HAVE_EXT_PYTHON_METHOD" true)

    # Java
    (lib.cmakeBool "DAKOTA_JAVA_SURROGATES" true)
  ];

  # Dakota installs its Python packages here rather than in site-packages.
  postFixup = ''
    for prog in $out/bin/*; do
      if [ -f "$prog" ] && [ -x "$prog" ] && isELF "$prog"; then
        wrapProgram "$prog" \
          --prefix PATH : "$out/bin:${python}/bin" \
          --prefix PYTHONPATH : "$out/share/dakota/Python:${python}/${python.sitePackages}"
      fi
    done
  '';

  passthru = {
    inherit python nowpac;
  };

  meta = {
    description = "Design Analysis Kit for Optimization and Terascale Applications";
    longDescription = ''
      Dakota provides a flexible and extensible interface between simulation
      codes and iterative analysis methods: optimization, uncertainty
      quantification, parameter estimation, design of experiments, and
      sensitivity analysis.
    '';
    homepage = "https://dakota.sandia.gov";
    changelog = "https://snl-dakota.github.io/docs/${finalAttrs.version}/users/misc/releasenotes/70.html";
    # Dakota itself is LGPL-2.1; enabling GSL (needed for QUESO) makes the
    # combined binary GPL.
    license = with lib.licenses; [
      lgpl21Only
      gpl3Plus
    ];
    platforms = lib.platforms.linux;
    mainProgram = "dakota";
  };
})
