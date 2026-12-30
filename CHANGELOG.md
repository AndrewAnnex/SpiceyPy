# Change Log   
All notable changes to SpiceyPy will be documented here

The format is based on [Keep a Changelog](http://keepachangelog.com/)
and this project tries to adhere to [Semantic Versioning](http://semver.org/).

## [Unreleased]

### Added
 - Benchmark table on the cyice docs page comparing the ctypes and cyice functions, using results from the new spiceypy-benchmarks repo

## [8.5.0] - 2026-12-29

### Added
 - cyice wrappers for bodc2n and bodn2c (scalar and vectorized), and bodvrd, gcpool, gdpool and gipool. bodvrd returns only the `dim` values CSPICE wrote, and gcpool returns a NumPy string array like the other cyice string outputs rather than a list
 - cyice wrappers for cidfrm, cnmfrm and pxfrm2 (scalar and vectorized), and bodfnd, getfov and getfvn
 - cyice wrappers for srfc2s, srfcss, srfs2c, srfscc, latsrf, srfnrm and dskxv. dskxv returns its found flags as a uint8 array like the other cyice found outputs
 - cyice wrappers for dskz02, dskp02, dskv02 and dskxsi. They take and return the same ctypes SpiceDLADescr and SpiceDSKDescr descriptors as the ctypes functions, so descriptors pass freely between the two. dskv02 returns only the `n` vertices CSPICE wrote, rather than all `room` rows as the ctypes version does
 - cyice wrappers for spkobj, spkcov, ckobj, ckcov, pckfrm, pckcov, dskobj and dsksrf. Like the ctypes functions, they take and return ctypes SpiceCells, which CSPICE updates in place, so cells pass freely between the two
 - cyice wrappers for the geometry finder searches gfdist, gfilum, gfoclt, gfpa, gfposc, gfrfov, gfrr, gfsep, gfsntc, gfsubc and gftfov. Like the ctypes functions, they take the confinement window and an optional result window as ctypes SpiceCells and return the result window, which CSPICE empties and refills
 - Cassini position examples in the docs gallery, one using the ctypes functions and one using cyice (#594)
 - CI uploads Pyodide test coverage to codecov (#613)

### Changed
 - pckfrm, dskobj and dsksrf take an optional output cell and return it, like spkobj and spkcov. pckfrm's `ids` cell is now optional (a new 1000-element int cell by default) and pckfrm returns it rather than None; dskobj and dsksrf add to a passed cell rather than always creating a new 10000-element one
 - bodvrd and bodvcd return only the `dim` values found, like gdpool and the cyice bodvrd, rather than all `maxn` slots padded with zeros
 - cyice string `_v` functions (str2et_v, utc2et_v, scencd_v, scs2e_v, bodn2c_v inputs; etcal_v, et2utc_v, et2lst_v, timout_v, sce2s_v, scdecd_v, bodc2n_v, gcpool outputs) convert between NumPy string arrays and C buffers directly instead of through np.char.encode, per-element Python objects and np.char.rstrip/astype; they were slower than looping the `_s` functions and are now faster (up to ~4x for bodn2c_v and bodc2n_v, ~11x for gcpool). The string-input loops also release the GIL. Results and output dtypes are unchanged
 - CI and release workflows download cspice from a pinned commit of the mirror rather than its main branch (#615)
 - CI and release workflows cache the test kernels, and test kernel downloads are retried when throttled (#610)
 - Various CI action pin updates (#593) (#595) (#598) (#609)

### Fixed
 - cspice_flavor was read as a 4-byte int, but CSPICE defines it as a 1-byte uint8_t, so the 3 bytes after it were read too; it is now read as one byte
 - cyice getelm_s and getelm_v passed CSPICE a buffer sized from the input, but getelm_c always reads two lines; fewer than two lines were read out of bounds. Exactly one pair of lines is now required, and getelm_v checks that frstyr and lines have matching lengths, fixes #596 (#597)
 - cyice str2et_v, utc2et_v and scs2e_v took a char pointer from a temporary np.bytes_ element that was freed before the CSPICE call read it (use-after-free with byte-string arrays) (#597)
 - cyice getmsg and qcktrc read an uninitialized, possibly unterminated buffer when CSPICE left it unwritten (a length of 1, or an empty or invalid getmsg option); lengths below 2 now raise ValueError and the buffer is zero-filled (#597)
 - dasadc built its rows epos + 1 wide rather than datlen wide, so with multiple rows and any other datlen the wrong characters were written, and a larger datlen could read past the end of the buffer (#615)
 - lparse left no room for the null terminator, so an item as long as the input lost its last character and a one-character input raised SpiceSTRINGTOOSHORT (#615)
 - reading an element of a character SpiceCell is now limited to the cell's string length, rather than relying on the element being null terminated (#615)
 - Docstring errors in chbigr, chbint and chbval (#599)

## [8.4.0] - 2026-11-11

### Added
 - cyice is now built and shipped in the Pyodide/WebAssembly wheel
 - Start of a docs example gallery with live PyScript editor examples: Mars 2020 "three forks", Santa Monica eclipse, and a scratchpad (#581)
 - JupyterLab scratchpad docs page: a JupyterLite site built with jupyterlite-sphinx, with a SpiceyPy scratchpad notebook and the gallery scratchpad's kernels

### Changed
 - cyice double array inputs now accept any float64 array-like (lists, strided or read-only views), coerced once via the NumPy C API; wrong ndim raises ValueError (#588)
 - cyice double array inputs given a non-float64 dtype (ints, bools, float32, complex, strings) now raise TypeError rather than the ValueError buffer dtype mismatch previously raised by Cython (#588)
 - Removed redundant np.ascontiguousarray calls in cyice `_v` functions, cutting ~0.7us overhead per small call (#588)
 - cyice array parameters annotated with NDArray aliases so Sphinx signatures show array shapes (#588)
 - Updated astral-sh/setup-uv action to v10.3.0 (#579)
 - Pyodide wheel tests now run the full test suite in random order instead of only test_wrapper

### Fixed
 - Editable installs now find the bundled cspice library via importlib.resources; on Windows the library directory is also added for cyice, fixes #512 (#584)
 - cyice evsgp4 now raises CSPICE propagation errors instead of returning garbage (#582)
 - cyice georec, pgrrec, recgeo, recpgr, srfrec (scalar and vectorized) and unload did not check the SPICE error state, returning uninitialized values and leaving the error pending for a later unrelated call (#583)
 - cyice scalar coordinate conversions returning 3-tuples (cyllat_s, cylsph_s, latcyl_s, latsph_s, recazl_s, reccyl_s, recgeo_s, reclat_s, recpgr_s, recrad_s, recsph_s, sphcyl_s, sphlat_s, and their top-level dispatchers) truncated results to single precision because `tuple[float, ...]` compiled to a C float ctuple (#583)
 - cyice getelm_v (and getelm with array input) rejected int64 arrays, NumPy's default integer type, with a buffer dtype mismatch; frstyr now accepts int32 or int64 arrays (#583)
 - cyice import failed on supported NumPy versions that do not expose `numpy.typing` on initial import (#585)
 - cyice array inputs rejected read-only arrays (flags.writeable=False, np.broadcast_to views) with "buffer source array is read-only" (#586) (#587)
 - cyice fixed-size array inputs (3-vectors, states, SPK descriptors, conic and SGP4 elements) are now length-checked; short or empty arrays were read out of bounds and silently returned garbage (#588)
 - cyice ckgp_v and ckgpav_v wrote 4-byte found flags into a uint8 buffer, overrunning it (#588)
 - cyice etcal_v truncated B.C. and 5-digit-year output that etcal_s returns in full (#588)
 - cyice oscelt_v length-mismatch error message (#588)
 - Test meta-kernel generation now splits kernel paths longer than SPICE's 80-character string limit using `+` continuation, so tests run from deeply nested directories (#580)
 - Test fixtures now call reset before kclear, since kclear is a no-op while a SPICE error is pending (#582)
 - cyice passed `int` storage to CSPICE `SpiceInt *` outputs (et2lst, limbpt, occult, spkpvn, termpt), which is wrong on 32-bit targets where SpiceInt is `long`
 - cyice extension module is named from scikit-build-core's SKBUILD_SOABI, so cross-compiled builds get an ABI-tagged name (e.g. `cyice.cpython-314-wasm32-emscripten.so`) instead of a bare `cyice.so`
 - test_metakernel_long_paths left 30 kernels loaded, and test_spiceerrors used test kernels without downloading them, so some random test orders failed

## [8.3.0] - 2026-10-11

### Added
 - Python 3.15 support: cp315 wheel builds, CI test matrix, and PyPI classifier (#575)
 - PEP 561 `py.typed` marker and `Typing :: Typed` classifier so type checkers use spiceypy's annotations (#552)
 - mypy type checking CI job and `typecheck` dependency group (#555)
 - Top-level cyice functions now accept NumPy scalars and 0-d arrays (numeric and string) and dispatch them to the scalar `_s` implementations (#569) (#571)

### Changed
 - Refined type hints throughout spiceypy, callbacks, and support types for smoother mypy usage (#555)
 - Zero-argument ctypes functions now declare empty argtypes rather than None (#555)
 - Updated to cibuildwheel v4.3.1 for the final CPython 3.15.0 release
 - Pyodide/wasm builds now use cibuildwheel's default Pyodide 314.0.x and pyodide-build versions instead of pinning 314.0.0 and pyodide-build 0.35.1; removed the ignored `build-frontend` and redundant `skip` Pyodide options
 - Docs updated to PyScript 2026.7.3 (Pyodide 314.0.3)
 - Various CI action pin updates (#565) (#566) (#567) (#568) (#570) (#572) (#573) (#574) (#577)

### Fixed
 - String-input cyice `_v` functions (str2et_v, utc2et_v, scencd_v, scs2e_v) segfaulted on 0-d or multi-dimensional arrays; they now raise ValueError (#571)
 - cyice functions rejected `np.str_` and `bytes` for string arguments with a TypeError due to Cython 3 exact-type checks (#571)
 - Missing commas in cyice `__all__` that merged "azlcpo_v"/"azlrec" and "reset"/"rpd" (#555)
 - ekgc return type annotation had the tuple element order wrong (#555)
 - Various typos in docstrings and docs (#555)

## [8.2.0] - 2026-07-24

### Added
 - Restored Python 3.10 wheel builds and corrected PyPI classifier (#561)

 ### Changed
 - Faster wheel builds using more cores and building cspice once per cibuildwheel job (#563)
 - CI caches cspice from mirror (#549) and more robust uv setup (#548)
 - Various CI action pin updates (#546) (#551) (#553) (#556)
 - Docs updated to pyodide 314.0.0 kernel via pyscript bump (#547)
 - minor doc typo fixes
 - cspice_flavor now read via c_int.in_dll rather than a function-pointer cast  (#564)
 
### Fixed
 - spkaps's accobs parameter corrected to be 3-vector, not 6-vector but backwards compatible via truncation (#564)
 - dskb02's vertex bounds corrected return shape correcting row/col swap (#564)
 - ctypes argtypes misspellings on dafrs, gfilum, polyds, vnormg, and vnorm that silently disabled argument marshalling (#562)
 - fixes for erroneous double-byref calls (#562)
 - Missing comma in __all__ that merged "exceptions" and "stypes" breaking those imports (#558) (#560)
 - Flaky gfevnt, gffove, and rdtext tests (#550)
 - Test temporary directory management quirks (#554)

## [8.1.2] - 2026-06-14

### Added
 - Python 3.14 Pyodide/WebAssembly (wasm32) wheels

### Changed
 - Updated pyodide to 314.0.0 and pyodide-build to 0.35.1 for Python 3.14 / Emscripten wasm builds

### Fixed
 - Pass `--repo` to `gh` in the publish workflow so the upload-wheels-to-release step works without a checkout

## [8.1.1] - 2026-06-14

### Added
 - Length guard checks to 16 functions to validate buffer/string sizes (#542)

### Changed
 - Removed prange usage in cyice (#538)
 - Bumped pyodide to 0.29.4 and pyodide-build to 0.34.2 
 - Updated to cibuildwheel v4.1.0 (#543/#544)
 - Various CI improvements and dependency/action pin updates (#536) (#537) (#540) (#541) (#544)
 - Excluded cyice Cython sources (.pyx/.pxd) and benchmarks from pyodide/wasm wheels since cyice is not built for that platform currently

### Fixed
 - Context managers now reset error handling state on exit to avoid stale state (#533)

## [8.1.0] - 2026-04-04

### Added
 - Pyodide/WebAssembly build support for SpiceyPy (excluding cyice) (#527)
 - `__all__` exports for spiceypy and cyice modules
 - Interactive Pyodide/PyScript-based code examples in Sphinx documentation (#529)
 - Custom Sphinx extension for PyScript editor integration
 - Standalone Python scripts for all doc lesson examples (binary_pck, event_finding, insitu_sensing, other_stuff, remote_sensing)

### Changed
 - Updated documentation lessons to be interactive via wasm/pyodide (#529)
 - Updated Cassini example to use Pyodide (#527)
 - Modernized some code examples in docs to use f-strings and other modern Python conventions
 - Updated CMakeLists.txt for Emscripten/wasm cross-compilation support

### Fixed
 - Missing spice error check for oscltx (#532)
 - Fixed cell allocation sizes for union and sdiff (#532)
 - Fixed various parameter type annotations from int to float (#532)
 - Fixed errors in errprt and ekuced (#531)
 - Various bug fixes and typo corrections (#531)

## [8.0.2] - 2026-02-16

### Removed
 - ci pr builds for 3.10 and 3.11 as excessive (wheels will continue to be published for these versions)

### Added 
 - slightly better test for mequg

### Fixed
 - fixed api consistency in cyice to be consistent with spiceypy
 - fixed parameter doc strings in spiceypy and cyice
 - fixed typo in mequg function

## [8.0.1] - 2026-01-07

### Added 
 - Adds tests specific to logging
### Fixed
 - fixes spiceypy logging initialization
 - fixed how spicebools were defined in cyice


## [8.0.0] - 2025-10-27

### Fixed
 - Missing import for no_found_check in spiceypy.py
 - Swapped order of spice error check and found flag check decorators to avoid spurious NotFound exceptions.

## [7.0.0] - 2025-09-22
SpiceyPy with Cyice, Cython accelerated Spice

### Added
- Cython extension submodule Cyice for accelerated SpiceyPy
- Cyice includes wrappers for over 90 CSPICE functions, vectorized for majority of functions, shares kernel pool with spiceypy so new functions are drop-in replacements
- Cyice functions tested and benchmarked against spiceypy ctypes wrapper functions
- new Cyice docs
- new required reading docs pages (#489)
- python 3.13 builds (#488) and native aarch64 runners (#490)

### Fixed
- Various issues and typos in docs (#503) (#492) (#350) (#481) (#477)
- Various CI improvements (#484) (#479)

### Changed
- Switched build system to scikit_build_core/cmake to simplify builds
- Pckcov returns “cover” arg (#504)
- URLs to naif are now versioned (#493)

### Removed
- Get_spice.py, setup.cfg, setup.py, and related old build system 


## [6.0.3] - 2025-07-17
Backport fix for spice cell functions

### Added
- Add assertions that passed-in SpiceCell is correct type for `bltfrm()`, `ckcov()`, `ckobj()`, `kplfrm()`, `spkobj()`

### Fixed
- Corrected bug where bool was used instead of is Null for specifying return SpiceCell in `bltfrm()`, `ckcov()`, `ckobj()`, `kplfrm()`, `spkobj()`
- fixed sdist publishing issue in ci publish workflow


## [6.0.2] - 2025-07-12
Backport fix to avoid numpy version change before v7.0.0 release
### Changed
- changed numpy version pin to be 'numpy>=1.23.5'


## [6.0.1] - 2025-06-24
Backport release of various small fixes and typo corrections
### Added
- python 3.13 builds
- missing exceptions from cspice #494
- new required readings docs #489

### Removed
- cirrus ci was removed
- gitter chat info

### Changed
- Added units to many parameter descriptions in function docstrings to address #350
- updated various aspects of ci builds
- copyright date ranges updated to 2025
- moved naif doc urls to versioned 

### Fixed
- various readthedocs and docs issues
- cylsph was fixed as it was calling the wrong cspice function #496
- various typos


## [6.0.0] - 2023-08-31
Fixed several major typos and fortran array ordering issues in tkfram, zzdynrot as well as failing tests on arm64 macos. 
### Added
- SpiceNOTENOUGHDATA2 exception #466
- Context manager for SPICE kernels #458
- CITATION.cff file
- DeprecationWarning for zzdynrot

### Changed
- tkfram_c now used in tkfram wrapper function
- updated setup.cfg
- type hints for sincpt to be more correct

### Deprecated
- python 3.6
- python 3.7

### Removed
- codecov as a dependency in dev

### Fixed
- fixed zzdynrot and tkfram return matrix element ordering
- typo in exceptions.rst #459
- fixed test test_sphlat
- fixed sphlat to use correct libspice function call
- fixed tests for dskx02, dskxsi, gfsntc for arm64 macos floating point issues #470
- fixed typo in test_oscelt and test_oscltx


## [5.1.2] - 2022-10-14
fix for exception error message toolkit version
### Fixed
- exceptions now use dynamic lookup of toolkit version for error messages


## [5.1.1] - 2022-07-30
fixes macOS arm64 cross compile
### Fixed
- updated get_spice.py to allow for arch override for macos arm64


## [5.1.0] - 2022-07-09
adds wrappers for the majority of new function in n67
### Added
- azlcpo
- azlrec
- chbigr
- chbint
- chbval
- ckfrot
- ckfxfm
- ckgr02
- ckgr03
- ckmeta
- cknr02
- cknr03
- dafhsf
- dasadc
- dasadd
- dasadi
- dashfs
- daslla
- dasllc
- dasonw
- dasops
- dasrdd
- dasrdi
- dasudd
- dasudi
- daswbr
- dazldr
- dlabns
- dlaens
- dlaopn
- dnearp
- drdazl
- ednmpt
- edpnt
- evsgp4
- getfvn
- hrmesp
- invstm
- lgresp
- lgrint
- qderiv
- recazl
- stlabx
- tagnpt
- tkfram
- tparch
- trgsep
- twovxf
- vprojg

### Fixed
- fixed docstring for frinfo
- fixed freebsd support in getspice


## [5.0.1] - 2022-03-23
minor update to make ld_library_path update safer
### Fixed
- override of ld_library_path is now temporary

### Changed
- updated copyrights for 2022

## [5.0.0] - 2022-02-17
### Changed
- switched to N67 CSPICE, no new wrapper functions yet
- removed deprecated named args mentioned in 4.0.1 release notes

### Removed
- deprecation warnings for params of mtxmg, mtxvg, mxm, mxmg, mxmt, mxmtg, mxvg, vtmvg, xposeg, unormg, vaddg, vdistg, vdotg, vequg, vhatg, vminug, vnromg, vrelg, vsclg, vsepg, vsubg, vzerog
- ncol/nrow params for: mtxmg, mtxvg, mxm, mxmg, mxmt, mxmtg, mxvg, vtmvg, xposeg
- ndim param for: unormg, vaddg, vdistg, vdotg, vequg, vhatg, vminug, vnromg, vrelg, vsclg, vsepg, vsubg, vzerog

## [4.0.3] - 2021-11-14
### Added
- changelog now rendered in docs
- runtime override of cspice via env var or ld_library_path
- pyproject.toml and setup.cfg
- CSPICE N66 patches from NAIF/conda-forge feedstock
- builds for aarch64 and macos arm64

### Changed
- switched to src layout
- switched "cspice.dll/.so" to "libcspice.dll/so"
- updated get_spice.py to build cspice from source
- moved most metadata to setup.cfg
- updated ci workflows to build wheels for major platforms using cibuildwheels
- updated install commands in docs to use pip instead of setup.py

## [4.0.2] - 2021-08-13
### Fixed
- getfat variables size #420
- safer cleanups in tests 

## [4.0.1] - 2021-05-31
### Added
- docs info about ARM support, currently limited to conda-forge spiceypy
- docs citation info/basic intro
- hash checksums for test kernels
- offline install ci tests 
- warn_deprecated_args function to aid future deprecations

### Deprecated
- added deprecation warnings for ncol/nrow params for: mtxmg, mtxvg, mxm, mxmg, mxmt, mxmtg, mxvg, vtmvg, xposeg pending next major release.
- added deprecation warnings for ndim param for: unormg, vaddg, vdistg, vdotg, vequg, vhatg, vminug, vnromg, vrelg, vsclg, vsepg, vsubg, vzerog pending next major release.    

### Changed
- copyright year
- a number of typehints to accept np.ndarray
- changed test_wrapper to use a pytest autouse fixture to call reset/kclear automatically for most tests

### Fixed
- missing docs for xf2eul
- numpy bool_ deprecation warnings
- numpy float warning
- type hint for appndd

## [4.0.0] - 2020-12-07
### Added
- bodeul

### Changed
- main branch is now the default branch
- switched to use 'fromisoformat' in datetime2et

### Fixed
- fixed nintvls spelling inconsistency 

## [3.1.1] - 2020-05-25
### Fixed
- missing get_spice.py in manifest

## [3.1.0] - 2020-05-25
### Added
- added irfnam, irfnum, irfrot, irftrn
- added kpsolv, kepleq
- better exceptions, many hundred spice toolkit defined exceptions
- copy button to docs codeblocks
- added CSPICE_SRC_DRI envvar override to specify cspice src directory during install
- added CSPICE_SHARED_LIB envvar override to specify cspice.so/.dll/.dylib during install

### Changed
- switch to codecov for code coverage
- various support type changes
- renamed getspice.py to get_spice.py

### Fixed
- fixed missing doc strings for callbacks

### Removed
- coveralls
- test cmd class in setup.py
- direct references to deprecated numpy matrix class

## [3.0.2] - 2020-02-19
### Added
- et2datetime function
- funding.yml

### Changed
- changed http to https in docs/docstrings

### Fixed
- many small issues with the docs
- author name in joss paper
- fixing SyntaxWarning in python 3.8
- year in docs
- issue with urllib usage in gettestkernels

## [3.0.1] - 2020-01-10
### Changed
- removed old logic from getspice for old openssl versions

### Removed
- import of six in getspice

## [3.0.0] - 2020-01-09
### Added
- Python 3.8 support

### Changed
- using black for code linting
- now using type hints 
- vectorized functions now return numpy arrays instead of lists of arrays

### Deprecated
- python 3.5 
- python 2.7

## [2.3.2] - 2019-12-19
### Added
- wrapper for ev2lin
- numpy string support

### Fixed
- some equality checks

### Changed
- updated MANIFEST.in to include test code
- vectorization of et2utc 
- vectorization of scencd
- vectroization of sc2e

## [2.3.1] - 2019-10-18
### Changed
- updated MANIFEST.in to include test code 

## [2.3.0] - 2019-09-25
### Added
- wrapper for tkfram
- wrapper for ckfrot
- wrapper for zzdynrot

### Fixed
- issue with dafgda absolute value problem, see issue #302

## [2.2.1] - 2019-08-19
### Changed
- set numpy version to 1.16.4 for python 2
- other dependency changes to setup.py and requirements.txt

### Fixed
- typo in a unit test fixed

## [2.2.0] - 2019-02-24
### Added
- gfevnt wrapper
- easier spice cell inits
- python datetime to et converter
- issue template
- code of conduct
- NAIF python lessons to docs

### Changed
- functions that modify a results spicecell now optionally create a return spicecell
- convrt now "vectorized"
- prioritized citation info in readme

### Removed
- removed anaconda build steps from appveyor, conda-fordge replaces it 

### Fixed
- newlines in changelog

## [2.1.2] - 2018-08-17
### Added
- python 3.7 builds on travis / appveyor

### Changed
- numpy to ctypes and back conversions improved

### Removed
- a few bool related internal things in support_types
- conda builds on appveyor removed in favor of conda-forge distribution of spiceypy

### Fixed
- issues relating to c_bool usage. everything is now c_int

## [2.1.1] - 2018-04-24
### Added
- wrapper functions for gffove and gfocce and associated callbacks
- proxymanager for spice download by B. Seignovert

### Changed
- simplifications in libspicehelper

### Fixed
- issue with cassini example in doc
- termpt docstring by Marcel Stefko
- various things in ci build configs
- missing dll/so file issue with pip installs

## [2.1.0] - 2017-11-09
### Added
- Completed wrapping of all new N66 DSK functions
- 3.6 classifier
- context manager for turning on/off found flag catches
- contributor guide
- freebsd support
- added tests for dozens of functions, wrapped almost all remaining functions

### Fixed
- added six and numpy to setup_requires setup.py kwargs
- bugs in some tests

### Changed
- changed naming of vectorToList to cVectorToPython
- Updated getspice module to use urllib3 for OpenSSL library versions older
  than OpenSSL 1.0.1g.
- getspice module provides now a class that handles the downloading and
  unpacking of N066 CSPICE distribution.
- Updated setup to pack the CSPICE installation code into a class that
  extends the setuptools.command.install command.
- made vectorized functions more consistent
- changed tests to point to smaller kernel set hosted on github

## [2.0.0] - 2017-06-09
### Added
- Implemented most of the new functions from N66 SPICE
- IntMatrixType support type
- SpiceDLADescr struct

### Changed
- now backing N66 CSPICE
- now builds 2.7, 3.4, 3.5, 3.6

### Deprecated
- 32 bit builds

### Fixed
- toPythonString now strips whitespace

## [1.1.1] - 2017-04-23
### Added
- added python3.6 builds

### Fixed
- fixed formatting on changelog
- fixed issues with rtd builds

### Changed
- version updated
- converted all downloads to use https

## [1.1.0] - 2016-10-19   
### Added    
- wrapper functions and tests for fovray, fovtrg, pxfrm2, occult #158
- wrapper functions and tests for spklef, spkopa, spkpds, spksub, spkuds, spkuef #155
- tests for srxpt and sincpt #154
- a bunch of other tests for CK related functions
- example added to docs
- automated artifact deployments (mostly) to pypi and conda cloud

### Fixed   
- improved use of six api to have better spicecells

### Changed   
- Start versioning based on the current English version at 0.3.0 to help
- refactored tests to be cleaner with kernel files
- fixed spice toolkit version to N65 pending new toolkit release.

## [1.0.0] - 2016-03-27  
### Added  
- DOI citation information

### Changed  
- updated versions for pytest, coverage, coveralls
- README updates

## [0.7.0] - 2016-03-26  
### Added  
- python wheel builds in appveyor #117
- wrapper for gfilum function

### Changed  
- converted README to rst format

### Fixed  
- inconsistencies in doc strings #143
- issue #136

## [0.6.8] - 2016-03-07
Got to a semi complete api here, lots of commits
before things so this version can be considered a bit of a baseline

### Added
- many things

### Changed
- the game

### Deprecated
- nothing important

### Removed
- what had to go

### Fixed
- it
