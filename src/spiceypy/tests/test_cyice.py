"""
Unit tests for cyice top-level function dispatching and error handling.

The top-level cyice functions (no _s/_v suffix) inspect their key argument
and route to the scalar (_s) or vectorized (_v) implementation. These tests
verify that routing for the input types users are likely to pass: Python
scalars, numpy scalars, 0-d numpy arrays, and 1-d numpy arrays. They also
cover the ndim guards on the string-input _v functions.

Benchmark coverage for the same functions lives in
spiceypy/benchmarks/test_cyice.py.
"""

import ctypes

import numpy as np
import numpy.testing as npt
import pytest

import spiceypy as spice
from spiceypy import cyice
from spiceypy.utils.exceptions import (
    NotFoundError,
    SpiceARRAYTOOSMALL,
    SpiceBADARRAYSIZE,
    SpiceBADPRIORITYSPEC,
    SpiceBOUNDARYTOOBIG,
    SpiceEMPTYSTRING,
    SpiceIDCODENOTFOUND,
    SpiceINDEXOUTOFRANGE,
    SpiceINVALIDCOUNT,
    SpiceKERNELVARNOTFOUND,
    SpiceORBITDECAY,
    SpicePOINTNOTINSEGMENT,
    SpicePOINTNOTONSURFACE,
    SpiceSTRINGTOOSHORT,
    SpiceTYPEMISMATCH,
    SpiceVALUEOUTOFRANGE,
    SpiceWINDOWEXCESS,
)
from spiceypy.tests.gettestkernels import (
    download_kernels,
    CassiniKernels,
    CoreKernels,
    ExtraKernels,
)


def setup_module(module):
    download_kernels()


@pytest.fixture
def load_core_kernels():
    spice.furnsh(CoreKernels.testMetaKernel)


@pytest.fixture
def load_voyager_kernels():
    spice.furnsh(CoreKernels.testMetaKernel)
    spice.furnsh(ExtraKernels.voyagerSclk)


@pytest.fixture(autouse=True)
def clear_kernel_pool_and_reset():
    spice.reset()
    spice.kclear()
    yield
    spice.reset()
    spice.kclear()


# constructors producing every scalar-like numeric form a user might pass
# to a double-valued dispatch argument like et
numeric_scalar_ctors = [
    pytest.param(float, id="py_float"),
    pytest.param(np.float64, id="np_float64"),
    pytest.param(np.float32, id="np_float32"),
    pytest.param(np.array, id="ndarray_0d_f8"),
    pytest.param(lambda x: np.array(x, dtype=np.float32), id="ndarray_0d_f4"),
    pytest.param(lambda x: int(x), id="py_int"),
    pytest.param(lambda x: np.int64(x), id="np_int64"),
    pytest.param(lambda x: np.array(int(x), dtype=np.int64), id="ndarray_0d_i8"),
]


# constructors producing every scalar-like string form
string_scalar_ctors = [
    pytest.param(str, id="py_str"),
    pytest.param(np.str_, id="np_str"),
    pytest.param(np.array, id="ndarray_0d_U"),
    pytest.param(lambda s: np.array(s.encode("ascii")), id="ndarray_0d_S"),
    pytest.param(lambda s: np.array(s, dtype=object), id="ndarray_0d_object"),
]


@pytest.mark.parametrize("ctor", numeric_scalar_ctors)
def test_etcal_scalar_dispatch(ctor):
    et = ctor(0.0)
    result = cyice.etcal(et)
    assert isinstance(result, str)
    assert result == cyice.etcal_s(float(et))


def test_etcal_vectorized_dispatch():
    ets = np.zeros(3, dtype=np.double)
    result = cyice.etcal(ets)
    assert isinstance(result, np.ndarray)
    assert result.shape == (3,)


@pytest.mark.parametrize("ctor", numeric_scalar_ctors)
def test_spkssb_scalar_dispatch(ctor, load_core_kernels):
    et = ctor(cyice.str2et("July 4, 2003 11:00 AM PST"))
    state = cyice.spkssb(499, et, "J2000")
    assert isinstance(state, np.ndarray)
    assert state.shape == (6,)
    npt.assert_array_equal(state, cyice.spkssb_s(499, float(et), "J2000"))


def test_spkssb_vectorized_dispatch(load_core_kernels):
    ets = np.full(4, cyice.str2et("July 4, 2003 11:00 AM PST"))
    state = cyice.spkssb(499, ets, "J2000")
    assert isinstance(state, np.ndarray)
    assert state.shape == (4, 6)


# getelm dispatches on an integer argument (frstyr)

tle_lines = np.array(
    [
        "1 44420U 19036AC  19311.70264562  .00005403  00000-0  12176-2 0  9991",
        "2 44420  24.0060  72.9267 0016343 241.6999 118.1833 14.53580129 17852",
    ]
)


@pytest.mark.parametrize(
    "ctor",
    [
        pytest.param(int, id="py_int"),
        pytest.param(np.int64, id="np_int64"),
        pytest.param(np.int32, id="np_int32"),
        pytest.param(lambda x: np.array(x, dtype=np.int64), id="ndarray_0d_i8"),
    ],
)
def test_getelm_scalar_dispatch(ctor, load_core_kernels):
    epoch, elems = cyice.getelm(ctor(2019), tle_lines)
    expected_epoch, expected_elems = cyice.getelm_s(2019, tle_lines)
    assert epoch == expected_epoch
    npt.assert_array_equal(elems, expected_elems)


@pytest.mark.parametrize("function", [cyice.getelm_v, cyice.getelm])
@pytest.mark.parametrize(
    "frstyr",
    [
        pytest.param(np.full(3, 2019, dtype=np.int64), id="ndarray_i8"),
        pytest.param(np.full(3, 2019, dtype=np.int32), id="ndarray_i4"),
        pytest.param(np.full(6, 2019, dtype=np.int64)[::2], id="ndarray_i8_strided"),
    ],
)
def test_getelm_vector_int_dtypes(function, frstyr, load_core_kernels):
    lines = np.array([tle_lines] * 3)
    epochs, elems = function(frstyr, lines)
    expected_epoch, expected_elems = spice.getelm(2019, tle_lines)
    npt.assert_array_equal(epochs, np.full(3, expected_epoch))
    npt.assert_array_equal(elems, np.repeat(expected_elems[None, :], 3, axis=0))


# getelm_c has no row-count argument and always reads two lines, so anything
# other than a pair must be rejected before CSPICE reads past the buffer


@pytest.mark.parametrize(
    "lines",
    [
        pytest.param(tle_lines[:0], id="0_lines"),
        pytest.param(tle_lines[:1], id="1_line"),
        pytest.param(np.append(tle_lines, tle_lines[0]), id="3_lines"),
    ],
)
def test_getelm_s_requires_line_pair(lines):
    with pytest.raises(ValueError, match="exactly 2 TLE lines"):
        cyice.getelm_s(2019, lines)


def test_getelm_v_requires_line_pairs():
    with pytest.raises(ValueError, match="exactly 2 TLE lines"):
        cyice.getelm_v(np.full(2, 2019), np.array([[tle_lines[0]]] * 2))


def test_getelm_v_requires_matching_lengths():
    with pytest.raises(ValueError, match="lengths must match"):
        cyice.getelm_v(np.full(3, 2019), np.array([tle_lines] * 2))


@pytest.mark.parametrize("function", [cyice.xfmsta_v, cyice.xfmsta])
@pytest.mark.parametrize("writable", [False, True])
def test_xfmsta_batch_preserves_input_states(function, writable):
    states = np.array(
        [
            [7000.0, 1200.0, 2000.0, 1.0, 7.0, 0.3],
            [7100.0, 1300.0, 2100.0, 1.1, 7.1, 0.4],
        ]
    )
    original = states.copy()
    states.flags.writeable = writable
    expected = np.array(
        [
            spice.xfmsta(state, "RECTANGULAR", "LATITUDINAL", "EARTH")
            for state in original
        ]
    )
    actual = function(states, "RECTANGULAR", "LATITUDINAL", "EARTH")
    npt.assert_array_equal(actual, expected)
    npt.assert_array_equal(states, original)
    assert states.flags.writeable == writable


# string-dispatching functions: str2et, utc2et, scencd, scs2e


@pytest.mark.parametrize("ctor", string_scalar_ctors)
def test_str2et_scalar_dispatch(ctor, load_core_kernels):
    et = cyice.str2et(ctor("July 4, 2003 11:00 AM PST"))
    assert isinstance(et, float)
    assert et == cyice.str2et_s("July 4, 2003 11:00 AM PST")


def test_str2et_vectorized_dispatch(load_core_kernels):
    ets = cyice.str2et(np.repeat("July 4, 2003 11:00 AM PST", 3))
    assert isinstance(ets, np.ndarray)
    assert ets.shape == (3,)


@pytest.mark.parametrize("ctor", string_scalar_ctors)
def test_utc2et_scalar_dispatch(ctor, load_core_kernels):
    et = cyice.utc2et(ctor("July 4, 2003"))
    assert isinstance(et, float)
    assert et == cyice.utc2et_s("July 4, 2003")


def test_utc2et_vectorized_dispatch(load_core_kernels):
    ets = cyice.utc2et(np.repeat("July 4, 2003", 3))
    assert isinstance(ets, np.ndarray)
    assert ets.shape == (3,)


@pytest.mark.parametrize("ctor", string_scalar_ctors)
def test_scencd_scalar_dispatch(ctor, load_voyager_kernels):
    sclkdp = cyice.scencd(-32, ctor("2/20538:39:768"))
    assert isinstance(sclkdp, float)
    assert sclkdp == cyice.scencd_s(-32, "2/20538:39:768")


@pytest.mark.parametrize("ctor", string_scalar_ctors)
def test_scs2e_scalar_dispatch(ctor, load_voyager_kernels):
    et = cyice.scs2e(-32, ctor("2/20538:39:768"))
    assert isinstance(et, float)
    assert et == cyice.scs2e_s(-32, "2/20538:39:768")


# ndim guards: the string _v functions must reject non-1-d input with a
# ValueError rather than reading past the dims array (previously a segfault)

string_v_calls = [
    pytest.param(lambda arr: cyice.str2et_v(arr), id="str2et_v"),
    pytest.param(lambda arr: cyice.utc2et_v(arr), id="utc2et_v"),
    pytest.param(lambda arr: cyice.scencd_v(-32, arr), id="scencd_v"),
    pytest.param(lambda arr: cyice.scs2e_v(-32, arr), id="scs2e_v"),
    pytest.param(lambda arr: cyice.bodn2c_v(arr), id="bodn2c_v"),
    pytest.param(lambda arr: cyice.cnmfrm_v(arr), id="cnmfrm_v"),
]


@pytest.mark.parametrize("call", string_v_calls)
def test_string_v_rejects_0d(call):
    with pytest.raises(ValueError, match="expected a 1-D array"):
        call(np.array("2/20538:39:768"))


@pytest.mark.parametrize("call", string_v_calls)
def test_string_v_rejects_2d(call):
    with pytest.raises(ValueError, match="expected a 1-D array"):
        call(np.array([["a", "b"], ["c", "d"]]))


def test_numeric_v_rejects_0d():
    # memoryview-typed _v functions reject 0-d arrays at the buffer protocol
    with pytest.raises((ValueError, TypeError)):
        cyice.etcal_v(np.array(0.0))


# read-only inputs: array params must be const memoryviews, otherwise Cython
# rejects read-only buffers (np.broadcast_to views, flags.writeable=False)

readonly_input_calls = [
    pytest.param(lambda ro: cyice.convrt_v(ro([1.0, 2.0]), "KM", "M"), id="convrt_v"),
    pytest.param(lambda ro: cyice.recgeo_s(ro([6378.0, 1.0, 2.0]), 6378.0, 0.003), id="recgeo_s"),
    pytest.param(lambda ro: cyice.recpgr_v("EARTH", ro([[6378.0, 1.0, 2.0]]), 6378.0, 0.003), id="recpgr_v"),
    pytest.param(lambda ro: cyice.azlrec_v(ro([1.0]), ro([0.5]), ro([0.25]), True, True), id="azlrec_v"),
    pytest.param(lambda ro: cyice.conics_s(ro([7000.0, 0.1, 0.5, 0.2, 0.3, 0.4, 0.0, 398600.0]), 100.0), id="conics_s"),
    pytest.param(lambda ro: cyice.conics_v(ro([[7000.0, 0.1, 0.5, 0.2, 0.3, 0.4, 0.0, 398600.0]]), ro([100.0])), id="conics_v"),
    pytest.param(lambda ro: cyice.reclat_s(ro([1.0, 2.0, 3.0])), id="reclat_s"),
    pytest.param(lambda ro: cyice.etcal_v(ro([0.0, 1.0])), id="etcal_v"),
    pytest.param(lambda ro: cyice.pxform_v("J2000", "IAU_EARTH", ro([0.0, 1.0])), id="pxform_v"),
    pytest.param(lambda ro: cyice.unitim_v(ro([0.0, 1.0]), "TDB", "TDT"), id="unitim_v"),
    pytest.param(lambda ro: cyice.et2utc_v(ro([0.0, 1.0]), "C", 3), id="et2utc_v"),
    pytest.param(lambda ro: cyice.spkezr_v("MOON", ro([0.0, 1.0]), "J2000", "NONE", "EARTH"), id="spkezr_v"),
    pytest.param(lambda ro: cyice.spkpos_v("MOON", ro([0.0, 1.0]), "J2000", "NONE", "EARTH"), id="spkpos_v"),
    pytest.param(lambda ro: cyice.spkcpo_s("SUN", 0.0, "J2000", "OBSERVER", "NONE", ro([6378.0, 0.0, 0.0]), "EARTH", "J2000"), id="spkcpo_s"),
]


@pytest.mark.parametrize("call", readonly_input_calls)
def test_accepts_readonly_inputs(call, load_core_kernels):
    def readonly(values):
        arr = np.array(values, dtype=np.double)
        arr.flags.writeable = False
        return arr

    expected = call(lambda values: np.array(values, dtype=np.double))
    actual = call(readonly)
    if not isinstance(actual, tuple):
        actual, expected = (actual,), (expected,)
    for a, e in zip(actual, expected):
        npt.assert_array_equal(a, e)


def test_aux_string_params_accept_np_str(load_core_kernels):
    et = cyice.str2et("July 4, 2003 11:00 AM PST")
    state, lt = cyice.spkezr(
        np.str_("MARS"), et, np.str_("J2000"), np.str_("NONE"), np.str_("EARTH")
    )
    expected_state, expected_lt = cyice.spkezr("MARS", et, "J2000", "NONE", "EARTH")
    npt.assert_array_equal(state, expected_state)
    assert lt == expected_lt


def test_timout_pictur_accepts_np_str_and_bytes(load_core_kernels):
    expected = cyice.timout(0.0, "YYYY Mon DD")
    assert cyice.timout(0.0, np.str_("YYYY Mon DD")) == expected
    assert cyice.timout(0.0, b"YYYY Mon DD") == expected


def test_furnsh_accepts_np_str():
    cyice.furnsh(np.str_(CoreKernels.testMetaKernel))
    assert spice.ktotal("ALL") > 0


def test_string_dispatch_rejects_0d_numeric():
    with pytest.raises(TypeError):
        cyice.str2et(np.array(5.0))


def test_numeric_dispatch_rejects_0d_string(load_core_kernels):
    # a 0-d string array is not a numeric scalar, so it routes to _v,
    # which rejects it via the buffer protocol
    with pytest.raises((ValueError, TypeError)):
        cyice.spkssb(499, np.array("not a time"), "J2000")


@pytest.fixture
def decaying_satellite(load_core_kernels):
    spice.furnsh(ExtraKernels.geophKer)
    # SL-14 debris from Vallado's SGP4 verification data.
    line1 = "1 29141U 85108AA  06170.26783845  .99999999  00000-0  13519-0 0   718"
    line2 = "2 29141  82.4288 273.4882 0015848 277.2124  83.9133 15.93343074  6828"
    tle = [line1, line2]
    names = ["J2", "J3", "J4", "KE", "QO", "SO", "ER", "AE"]
    geophs = np.array([spice.bodvcd(399, name, 1)[1] for name in names]).ravel()
    epoch, elems = spice.getelm(1957, tle)
    return epoch, geophs, elems


@pytest.mark.parametrize("function", [cyice.evsgp4_s, cyice.evsgp4])
def test_evsgp4_scalar_error_recovery(function, decaying_satellite):
    epoch, geophs, elems = decaying_satellite
    with pytest.raises(SpiceORBITDECAY):
        function(epoch + 440 * 60, geophs, elems)
    assert not spice.failed()
    npt.assert_array_equal(
        function(epoch, geophs, elems), spice.evsgp4(epoch, geophs, elems)
    )


@pytest.mark.parametrize("function", [cyice.evsgp4_v, cyice.evsgp4])
@pytest.mark.parametrize("error_index", [0, 1, 2])
def test_evsgp4_vector_error_recovery(function, error_index, decaying_satellite):
    epoch, geophs, elems = decaying_satellite
    ets = np.full(3, epoch)
    ets[error_index] += 440 * 60
    elements = np.repeat(elems[None, :], 3, axis=0)
    with pytest.raises(SpiceORBITDECAY):
        function(ets, geophs, elements)
    assert not spice.failed()
    ets[error_index] = epoch
    expected = np.repeat(spice.evsgp4(epoch, geophs, elems)[None, :], 3, axis=0)
    npt.assert_array_equal(function(ets, geophs, elements), expected)


rect = np.array([1000.0, 2000.0, 3000.0])
rects = np.array([rect, rect * 2.0, rect * 3.0])
lons = np.array([0.1, 0.2, 0.3])
lats = np.array([0.4, 0.5, 0.6])
alts = np.array([1.0, 2.0, 3.0])

# (cyice function, bad args, good args, expected error, ctypes equivalent)
error_cases = [
    pytest.param(
        cyice.georec_s,
        (0.1, 0.4, 1.0, -1.0, 0.5),
        (0.1, 0.4, 1.0, 6378.0, 0.003),
        SpiceVALUEOUTOFRANGE,
        spice.georec,
        id="georec_s",
    ),
    pytest.param(
        cyice.georec_v,
        (lons, lats, alts, -1.0, 0.5),
        (lons, lats, alts, 6378.0, 0.003),
        SpiceVALUEOUTOFRANGE,
        None,
        id="georec_v",
    ),
    pytest.param(
        cyice.recgeo_s,
        (rect, 6378.0, 2.0),
        (rect, 6378.0, 0.003),
        SpiceVALUEOUTOFRANGE,
        spice.recgeo,
        id="recgeo_s",
    ),
    pytest.param(
        cyice.recgeo_v,
        (rects, 6378.0, 2.0),
        (rects, 6378.0, 0.003),
        SpiceVALUEOUTOFRANGE,
        None,
        id="recgeo_v",
    ),
    pytest.param(
        cyice.pgrrec_s,
        ("NOTABODY", 0.1, 0.4, 1.0, 3396.0, 0.006),
        ("MARS", 0.1, 0.4, 1.0, 3396.0, 0.006),
        SpiceIDCODENOTFOUND,
        spice.pgrrec,
        id="pgrrec_s",
    ),
    pytest.param(
        cyice.pgrrec_v,
        ("NOTABODY", lons, lats, alts, 3396.0, 0.006),
        ("MARS", lons, lats, alts, 3396.0, 0.006),
        SpiceIDCODENOTFOUND,
        None,
        id="pgrrec_v",
    ),
    pytest.param(
        cyice.recpgr_s,
        ("NOTABODY", rect, 3396.0, 0.006),
        ("MARS", rect, 3396.0, 0.006),
        SpiceIDCODENOTFOUND,
        spice.recpgr,
        id="recpgr_s",
    ),
    pytest.param(
        cyice.recpgr_v,
        ("NOTABODY", rects, 3396.0, 0.006),
        ("MARS", rects, 3396.0, 0.006),
        SpiceIDCODENOTFOUND,
        None,
        id="recpgr_v",
    ),
    pytest.param(
        cyice.srfrec_s,
        (-99999, 0.1, 0.4),
        (399, 0.1, 0.4),
        SpiceKERNELVARNOTFOUND,
        spice.srfrec,
        id="srfrec_s",
    ),
    pytest.param(
        cyice.srfrec_v,
        (-99999, lons, lats),
        (399, lons, lats),
        SpiceKERNELVARNOTFOUND,
        None,
        id="srfrec_v",
    ),
]


@pytest.mark.parametrize(
    "function, bad_args, good_args, error, ctypes_function", error_cases
)
def test_error_recovery(
    function, bad_args, good_args, error, ctypes_function, load_core_kernels
):
    with pytest.raises(error):
        function(*bad_args)
    assert not spice.failed()
    result = function(*good_args)
    if ctypes_function is not None:
        npt.assert_allclose(result, ctypes_function(*good_args), rtol=1e-14)


def test_unload_error_recovery(load_core_kernels):
    with pytest.raises(SpiceEMPTYSTRING):
        cyice.unload("")
    assert not spice.failed()
    cyice.unload(CoreKernels.testMetaKernel)
    assert spice.ktotal("ALL") == 0


# fixed-size array inputs: CSPICE reads exactly 3/5/6/8/10 doubles through the
# pointer it is given, and boundscheck is disabled, so a wrong-length input
# must be rejected up front rather than read out of bounds

v3_short, v3_long, v6_short = np.ones(2), np.ones(4), np.ones(5)

wrong_dim_calls = [
    pytest.param(lambda: cyice.recgeo_s(v3_short, 6378.0, 0.003), id="recgeo_s-short"),
    pytest.param(lambda: cyice.recgeo_s(np.empty(0), 6378.0, 0.003), id="recgeo_s-empty"),
    pytest.param(lambda: cyice.reclat_s(v3_long), id="reclat_s-long"),
    pytest.param(lambda: cyice.recgeo_v(np.ones((2, 2)), 6378.0, 0.003), id="recgeo_v"),
    pytest.param(lambda: cyice.recsph_v(np.ones((2, 4))), id="recsph_v"),
    pytest.param(lambda: cyice.conics_s(np.ones(7), 0.0), id="conics_s"),
    pytest.param(lambda: cyice.conics_v(np.ones((1, 7)), np.zeros(1)), id="conics_v"),
    pytest.param(lambda: cyice.evsgp4_s(0.0, np.ones(7), np.ones(10)), id="evsgp4_s-geophs"),
    pytest.param(lambda: cyice.evsgp4_s(0.0, np.ones(8), np.ones(9)), id="evsgp4_s-elems"),
    pytest.param(lambda: cyice.spkcpo_s("SUN", 0.0, "J2000", "OBSERVER", "NONE", v3_short, "EARTH", "J2000"), id="spkcpo_s"),
    pytest.param(lambda: cyice.spkcvo_s("SUN", 0.0, "J2000", "OBSERVER", "NONE", v6_short, 0.0, "EARTH", "J2000"), id="spkcvo_s"),
    pytest.param(lambda: cyice.spkpvn_s(1, np.ones(4), 0.0), id="spkpvn_s"),
    pytest.param(lambda: cyice.sincpt_v("ELLIPSOID", "EARTH", np.zeros(1), "IAU_EARTH", "NONE", "SUN", "J2000", v3_short), id="sincpt_v"),
    pytest.param(lambda: cyice.ilumin_v("ELLIPSOID", "EARTH", np.zeros(1), "IAU_EARTH", "NONE", "SUN", np.ones((1, 2))), id="ilumin_v"),
]


@pytest.mark.parametrize("call", wrong_dim_calls)
def test_fixed_size_inputs_reject_wrong_dim(call):
    with pytest.raises(ValueError, match="elements along its last axis"):
        call()


@pytest.mark.parametrize("et", [-1e11, 3e11])
def test_etcal_v_not_truncated(et):
    # B.C. dates and 5 digit years overflowed the old 25 byte etcal_v buffer
    assert cyice.etcal_v(np.array([et]))[0] == cyice.etcal_s(et)


@pytest.mark.parametrize("function", [cyice.ckgp_v, cyice.ckgpav_v])
def test_ckg_v_found_flags(function, load_core_kernels, monkeypatch):
    # found flags are written by CSPICE as 4 byte SpiceBooleans; the buffer
    # must be sized for that and the result handed back as uint8
    for kernel in (
        CassiniKernels.cassSclk,
        CassiniKernels.cassCk,
        CassiniKernels.cassIk,
        CassiniKernels.cassFk,
        CassiniKernels.cassPck,
    ):
        spice.furnsh(kernel)
    monkeypatch.setattr(spice.config, "catch_false_founds", False)
    ckid = spice.ckobj(CassiniKernels.cassCk)[0]
    cover = spice.ckcov(CassiniKernels.cassCk, ckid, False, "INTERVAL", 0.0, "SCLK")
    found = function(ckid, np.array([cover[0], 0.0, cover[0]]), 256, "J2000")[-1]
    assert found.dtype == np.uint8
    npt.assert_array_equal(found, [1, 0, 1])



# array-like inputs: double array params go through _as_double_array, so
# lists of floats and strided or read-only float64 views are accepted, while
# any other dtype raises TypeError instead of being converted to double

array_like_ctors = [
    pytest.param(lambda a: np.repeat(np.asarray(a, dtype=np.double)[..., None], 2, axis=-1)[..., 0], id="strided"),
    pytest.param(lambda a: np.asarray(a, dtype=np.double).tolist(), id="float-list"),
]

non_float64_ctors = [
    pytest.param(lambda a: np.asarray(a, dtype=np.int64), id="int64"),
    pytest.param(lambda a: np.asarray(a, dtype=np.int64).tolist(), id="int-list"),
    pytest.param(lambda a: np.asarray(a, dtype=np.bool_), id="bool"),
    pytest.param(lambda a: np.asarray(a, dtype=np.float32), id="float32"),
]

array_like_calls = [
    pytest.param(lambda ctor: cyice.convrt_v(ctor([1, 2]), "KM", "M"), id="convrt_v"),
    pytest.param(lambda ctor: cyice.convrt(ctor([1, 2]), "KM", "M"), id="convrt"),
    pytest.param(lambda ctor: cyice.reclat_s(ctor([1, 2, 3])), id="reclat_s"),
    pytest.param(lambda ctor: cyice.reclat(ctor([1, 2, 3])), id="reclat-1d"),
    pytest.param(lambda ctor: cyice.reclat(ctor([[1, 2, 3], [4, 5, 6]])), id="reclat-2d"),
    pytest.param(lambda ctor: cyice.cyllat_v(ctor([1, 2]), ctor([0, 1]), ctor([3, 4])), id="cyllat_v"),
    pytest.param(lambda ctor: cyice.etcal(ctor([0, 3600])), id="etcal"),
    pytest.param(lambda ctor: cyice.spkpos_v("MOON", ctor([0, 3600]), "J2000", "NONE", "EARTH"), id="spkpos_v"),
    pytest.param(lambda ctor: cyice.pxfrm2("IAU_EARTH", "J2000", ctor([0, 3600]), ctor([60, 7200])), id="pxfrm2"),
]


@pytest.mark.parametrize("ctor", array_like_ctors)
@pytest.mark.parametrize("call", array_like_calls)
def test_accepts_array_like_inputs(call, ctor, load_core_kernels):
    expected = call(lambda a: np.asarray(a, dtype=np.double))
    actual = call(ctor)
    if not isinstance(actual, tuple):
        actual, expected = (actual,), (expected,)
    for a, e in zip(actual, expected):
        npt.assert_array_equal(a, e)


@pytest.mark.parametrize("ctor", non_float64_ctors)
@pytest.mark.parametrize("call", array_like_calls)
def test_rejects_non_float64_array_inputs(call, ctor, load_core_kernels):
    with pytest.raises(TypeError, match="expected a float64 array"):
        call(ctor)


def test_array_input_wrong_ndim():
    with pytest.raises(ValueError, match="expected a 1-D array, got 2-D"):
        cyice.reclat_s(np.ones((1, 3)))


# output-length guards: with a length below 2 (or an empty option) CSPICE
# returns without writing the output string, which was then read unterminated


@pytest.mark.parametrize(
    "call",
    [
        pytest.param(lambda: cyice.getmsg("SHORT", 1), id="getmsg"),
        pytest.param(lambda: cyice.qcktrc(1), id="qcktrc"),
    ],
)
def test_string_output_length_must_hold_a_character(call):
    with pytest.raises(ValueError, match="at least 2"):
        call()


@pytest.mark.parametrize("option", ["", "NOTAREALOPTION"])
def test_getmsg_unwritten_output_is_empty(option):
    # getmsg_c signals an error and leaves msg untouched for these options;
    # the reset is left to the autouse clear_kernel_pool_and_reset fixture
    assert cyice.getmsg(option, 100) == ""


# body name/ID mapping and kernel pool fetches


@pytest.mark.parametrize("ctor", string_scalar_ctors)
def test_bodn2c_scalar_dispatch(ctor, load_core_kernels):
    code = cyice.bodn2c(ctor("EARTH"))
    assert isinstance(code, int)
    assert code == 399


@pytest.mark.parametrize(
    "ctor",
    [
        pytest.param(int, id="py_int"),
        pytest.param(np.int32, id="np_int32"),
        pytest.param(np.int64, id="np_int64"),
        pytest.param(lambda x: np.array(x, dtype=np.int64), id="ndarray_0d_i8"),
    ],
)
def test_bodc2n_scalar_dispatch(ctor, load_core_kernels):
    name = cyice.bodc2n(ctor(399))
    assert isinstance(name, str)
    assert name == "EARTH"


@pytest.mark.parametrize(
    "ctor",
    [
        pytest.param(lambda a: np.asarray(a, dtype=np.int32), id="int32"),
        pytest.param(lambda a: np.asarray(a, dtype=np.int64), id="int64"),
        pytest.param(list, id="int-list"),
        pytest.param(lambda a: np.repeat(np.asarray(a)[:, None], 2, axis=1)[:, 0], id="strided"),
    ],
)
def test_bodc2n_v_accepts_int_array_likes(ctor, load_core_kernels):
    npt.assert_array_equal(cyice.bodc2n_v(ctor([399, 499])), ["EARTH", "MARS"])


not_found_calls = [
    pytest.param(lambda: cyice.bodn2c_s("NOTABODY"), id="bodn2c_s"),
    pytest.param(lambda: cyice.bodn2c(np.array(["EARTH", "NOTABODY"])), id="bodn2c_v"),
    pytest.param(lambda: cyice.bodc2n_s(-999999), id="bodc2n_s"),
    pytest.param(lambda: cyice.bodc2n(np.array([399, -999999])), id="bodc2n_v"),
    pytest.param(lambda: cyice.gcpool("NOT_IN_POOL", 0, 1), id="gcpool"),
    pytest.param(lambda: cyice.gdpool("NOT_IN_POOL", 0, 1), id="gdpool"),
    pytest.param(lambda: cyice.gipool("NOT_IN_POOL", 0, 1), id="gipool"),
]


@pytest.mark.parametrize("call", not_found_calls)
def test_not_found_raises(call, load_core_kernels):
    with pytest.raises(NotFoundError):
        call()
    assert not spice.failed()


def test_bod_and_pool_found_flags(load_core_kernels, monkeypatch):
    # found flags are written by CSPICE as 4 byte SpiceBooleans; the _v
    # functions must size their buffers for that and hand them back as uint8
    monkeypatch.setattr(spice.config, "catch_false_founds", False)
    codes, found = cyice.bodn2c_v(np.array(["EARTH", "NOTABODY", "MARS"]))
    assert found.dtype == np.uint8
    npt.assert_array_equal(found, [1, 0, 1])
    assert (codes[0], codes[2]) == (399, 499)
    names, found = cyice.bodc2n_v(np.array([399, -999999, 499]))
    assert found.dtype == np.uint8
    npt.assert_array_equal(found, [1, 0, 1])
    npt.assert_array_equal(names, ["EARTH", "", "MARS"])
    assert cyice.bodn2c_s("NOTABODY")[1] is False
    assert cyice.bodc2n_s(-999999) == ("", False)
    values, found = cyice.gdpool("NOT_IN_POOL", 0, 5)
    assert found is False
    assert values.shape == (0,)
    cvals, found = cyice.gcpool("NOT_IN_POOL", 0, 5)
    assert found is False
    assert cvals.shape == (0,)


# size arguments CSPICE rejects: the output buffers still get at least one
# element, so CSPICE signals its own error instead of being handed a pointer
# to an empty or negative-sized allocation

size_error_calls = [
    pytest.param(lambda: cyice.gdpool("PD_TEST", 0, 0), SpiceBADARRAYSIZE, id="gdpool-room"),
    pytest.param(lambda: cyice.gipool("PI_TEST", 0, -1), SpiceBADARRAYSIZE, id="gipool-room"),
    pytest.param(lambda: cyice.gcpool("PC_TEST", 0, 0), SpiceBADARRAYSIZE, id="gcpool-room"),
    pytest.param(lambda: cyice.gcpool("PC_TEST", 0, 5, 1), SpiceSTRINGTOOSHORT, id="gcpool-lenout"),
    pytest.param(lambda: cyice.bodc2n_s(399, 1), SpiceSTRINGTOOSHORT, id="bodc2n_s-lenout"),
    pytest.param(lambda: cyice.bodc2n_v(np.array([399]), 0), SpiceSTRINGTOOSHORT, id="bodc2n_v-lenout"),
    pytest.param(lambda: cyice.bodvrd("EARTH", "RADII", 2), SpiceARRAYTOOSMALL, id="bodvrd-maxn"),
    pytest.param(lambda: cyice.bodvrd("EARTH", "RADII", 0), SpiceARRAYTOOSMALL, id="bodvrd-maxn0"),
]


@pytest.mark.parametrize("call, error", size_error_calls)
def test_size_arguments_signal_spice_errors(call, error, load_core_kernels):
    spice.pdpool("PD_TEST", [1.0, 2.0])
    spice.pipool("PI_TEST", [1, 2])
    spice.pcpool("PC_TEST", ["a", "b"])
    with pytest.raises(error):
        call()
    assert not spice.failed()


def test_bodvrd_values_trimmed_to_dim(load_core_kernels):
    # unlike the ctypes version, which returns all maxn slots, only the dim
    # values CSPICE wrote are returned
    dim, values = cyice.bodvrd("EARTH", "RADII", 10)
    assert dim == 3
    npt.assert_array_equal(values, spice.bodvrd("EARTH", "RADII", 3)[1])


def test_pool_start_past_end_returns_empty():
    spice.pdpool("PD_TEST", [1.0, 2.0])
    spice.pcpool("PC_TEST", ["a", "b"])
    assert cyice.gdpool("PD_TEST", 5, 5).shape == (0,)
    assert cyice.gcpool("PC_TEST", 5, 5).shape == (0,)


def test_output_strings_truncated_to_lenout(load_core_kernels):
    assert cyice.bodc2n_s(0, 4) == "SOL"
    npt.assert_array_equal(cyice.bodc2n_v(np.array([399, 0]), 3), ["EA", "SO"])
    spice.pcpool("PC_TEST", ["abcdef"])
    npt.assert_array_equal(cyice.gcpool("PC_TEST", 0, 1, 4), ["abc"])


def test_gcpool_returns_string_array():
    # like the other cyice string outputs, a NumPy unicode array rather than
    # the list the ctypes version returns
    spice.pcpool("PC_TEST", ["a", "bb", "ccc  "])
    cvals = cyice.gcpool("PC_TEST", 0, 5)
    assert isinstance(cvals, np.ndarray)
    assert cvals.dtype.kind == "U"
    npt.assert_array_equal(cvals, spice.gcpool("PC_TEST", 0, 5))


# string _v conversions: inputs are copied into a C char buffer and outputs
# filled from one, without per-element Python objects; every array form a
# user might pass must give the same result as looping the _s function

string_input_funcs = [
    pytest.param(cyice.str2et_v, cyice.str2et_s, ["2004 DEC 01 15:04:11", "Jan 1, 2000 12:00"], id="str2et_v"),
    pytest.param(cyice.utc2et_v, cyice.utc2et_s, ["2004 DEC 01 15:04:11", "Jan 1, 2000 12:00"], id="utc2et_v"),
    pytest.param(lambda a: cyice.scencd_v(-32, a), lambda s: cyice.scencd_s(-32, s), ["2/20538:39:768", "2/20538:41:768"], id="scencd_v"),
    pytest.param(lambda a: cyice.scs2e_v(-32, a), lambda s: cyice.scs2e_s(-32, s), ["2/20538:39:768", "2/20538:41:768"], id="scs2e_v"),
    pytest.param(cyice.bodn2c_v, cyice.bodn2c_s, ["SOLAR SYSTEM BARYCENTER", "MARS"], id="bodn2c_v"),
]

string_array_ctors = [
    pytest.param(lambda v: np.array(v), id="U"),
    pytest.param(lambda v: np.array(v, dtype=f">U{max(map(len, v))}"), id="U-byteswapped"),
    pytest.param(lambda v: np.array([s.encode("ascii") for s in v]), id="S"),
    pytest.param(lambda v: np.array(v, dtype=object), id="object-str"),
    pytest.param(lambda v: np.array([v[0], v[1].encode("ascii")], dtype=object), id="object-mixed"),
    pytest.param(lambda v: np.array(v[::-1])[::-1], id="U-reversed"),
    pytest.param(lambda v: np.repeat(np.array(v)[:, None], 2, axis=1)[:, 0], id="U-strided"),
    pytest.param(lambda v: np.array([s + "   " for s in v]), id="U-trailing-spaces"),
]


@pytest.mark.parametrize("ctor", string_array_ctors)
@pytest.mark.parametrize("vfunc, sfunc, values", string_input_funcs)
def test_string_input_v_array_forms(vfunc, sfunc, values, ctor, load_voyager_kernels):
    result = vfunc(ctor(values))
    npt.assert_array_equal(result, [sfunc(v) for v in values])


@pytest.mark.parametrize("vfunc, sfunc, values", string_input_funcs)
def test_string_input_v_empty(vfunc, sfunc, values, load_voyager_kernels):
    assert vfunc(np.array([], dtype=str)).shape == (0,)


@pytest.mark.parametrize(
    "arr",
    [
        pytest.param(np.array(["2004 DEC 01", "2004 D\u00c9C 01"]), id="U"),
        pytest.param(np.array(["2004 DEC 01", "2004 D\u00c9C 01"], dtype=object), id="object"),
    ],
)
def test_string_input_v_rejects_non_ascii(arr, load_core_kernels):
    with pytest.raises(UnicodeEncodeError):
        cyice.str2et_v(arr)
    assert not spice.failed()


@pytest.mark.parametrize(
    "arr",
    [
        pytest.param(np.array([1.0, 2.0]), id="float"),
        pytest.param(np.array(["2004 DEC 01", 5], dtype=object), id="object-int"),
    ],
)
def test_string_input_v_rejects_non_strings(arr, load_core_kernels):
    with pytest.raises(TypeError):
        cyice.str2et_v(arr)


def test_getelm_accepts_object_lines(load_core_kernels):
    tle = [
        "1 18123U 87 53  A 87324.61041692 -.00000023  00000-0 -75103-5 0 00675",
        "2 18123  98.8296 152.0074 0014950 168.7820 191.3688 14.12912554 21686",
    ]
    expected = cyice.getelm_s(1950, np.array(tle))
    actual = cyice.getelm_s(1950, np.array(tle, dtype=object))
    assert actual[0] == expected[0]
    npt.assert_array_equal(actual[1], expected[1])


def test_getelm_rejects_overlong_lines(load_core_kernels):
    with pytest.raises(ValueError, match="too long"):
        cyice.getelm_s(1950, np.array(["1" * 80, "2" * 80]))


# (vectorized call, scalar call, inputs, output dtype width) for each string
# output _v function; the output dtype width is part of the API and unchanged
string_output_funcs = [
    pytest.param(cyice.etcal_v, cyice.etcal_s, [0.0, -1e11], 64, id="etcal_v"),
    pytest.param(lambda e: cyice.et2utc_v(e, "C", 3), lambda e: cyice.et2utc_s(e, "C", 3), [0.0, 1e8], 64, id="et2utc_v"),
    pytest.param(lambda e: cyice.timout_v(e, "YYYY Mon DD HR:MN:SC.### ::RND"), lambda e: cyice.timout_s(e, "YYYY Mon DD HR:MN:SC.### ::RND"), [0.0, 1e8], 64, id="timout_v"),
    pytest.param(lambda e: cyice.sce2s_v(-32, e), lambda e: cyice.sce2s_s(-32, e), [-6.5e8, -6.4e8], 256, id="sce2s_v"),
    pytest.param(lambda c: cyice.scdecd_v(-32, c), lambda c: cyice.scdecd_s(-32, c), [985327950.0, 985327960.0], 256, id="scdecd_v"),
    pytest.param(cyice.bodc2n_v, cyice.bodc2n_s, [0, 399], 256, id="bodc2n_v"),
]


@pytest.mark.parametrize("vfunc, sfunc, values, width", string_output_funcs)
def test_string_output_v_matches_scalar(vfunc, sfunc, values, width, load_voyager_kernels):
    result = vfunc(np.array(values))
    assert result.dtype == np.dtype(("U", width))
    npt.assert_array_equal(result, [sfunc(v) for v in values])


def test_et2lst_v_string_outputs_match_scalar(load_core_kernels):
    ets = np.array([cyice.str2et("2004 may 17 16:30:00"), cyice.str2et("2004 may 17 04:30:00")])
    lon = 281.49521300000004 * spice.rpd()
    *_, times, ampms = cyice.et2lst_v(ets, 399, lon, "planetocentric")
    assert times.dtype == ampms.dtype == np.dtype(("U", 64))
    for et, time, ampm in zip(ets, times, ampms):
        assert (time, ampm) == cyice.et2lst_s(et, 399, lon, "planetocentric")[3:]


# frames and instrument parameters


@pytest.mark.parametrize("ctor", numeric_scalar_ctors)
def test_pxfrm2_scalar_dispatch(ctor, load_core_kernels):
    rot = cyice.pxfrm2("IAU_EARTH", "J2000", ctor(0.0), ctor(3600.0))
    assert rot.shape == (3, 3)
    npt.assert_array_equal(rot, cyice.pxfrm2_s("IAU_EARTH", "J2000", 0.0, 3600.0))


def test_pxfrm2_v_requires_matching_lengths(load_core_kernels):
    with pytest.raises(ValueError, match="lengths must match"):
        cyice.pxfrm2_v("IAU_EARTH", "J2000", np.zeros(3), np.zeros(2))


def test_pxfrm2_v_accepts_readonly_inputs(load_core_kernels):
    ets = np.array([0.0, 3600.0])
    ro = ets.copy()
    ro.flags.writeable = False
    npt.assert_array_equal(
        cyice.pxfrm2_v("IAU_EARTH", "J2000", ro, ro + 60.0),
        cyice.pxfrm2_v("IAU_EARTH", "J2000", ets, ets + 60.0),
    )


@pytest.mark.parametrize("ctor", string_scalar_ctors)
def test_cnmfrm_scalar_dispatch(ctor, load_core_kernels):
    assert cyice.cnmfrm(ctor("IO")) == (10023, "IAU_IO")


@pytest.mark.parametrize(
    "ctor",
    [
        pytest.param(int, id="py_int"),
        pytest.param(np.int64, id="np_int64"),
        pytest.param(lambda x: np.array(x, dtype=np.int64), id="ndarray_0d_i8"),
    ],
)
def test_cidfrm_scalar_dispatch(ctor, load_core_kernels):
    assert cyice.cidfrm(ctor(501)) == (10023, "IAU_IO")


@pytest.mark.parametrize(
    "call",
    [
        pytest.param(lambda: cyice.cidfrm_s(-999999), id="cidfrm_s"),
        pytest.param(lambda: cyice.cidfrm(np.array([501, -999999])), id="cidfrm_v"),
        pytest.param(lambda: cyice.cnmfrm_s("NOTABODY"), id="cnmfrm_s"),
        pytest.param(lambda: cyice.cnmfrm(np.array(["IO", "NOTABODY"])), id="cnmfrm_v"),
    ],
)
def test_frame_lookup_not_found_raises(call, load_core_kernels):
    with pytest.raises(NotFoundError):
        call()
    assert not spice.failed()


def test_frame_lookup_found_flags(load_core_kernels, monkeypatch):
    monkeypatch.setattr(spice.config, "catch_false_founds", False)
    frcodes, frnames, found = cyice.cidfrm_v(np.array([501, -999999, 399]))
    assert found.dtype == np.uint8
    npt.assert_array_equal(found, [1, 0, 1])
    npt.assert_array_equal(frcodes, [10023, 0, 10013])
    npt.assert_array_equal(frnames, ["IAU_IO", "", "IAU_EARTH"])
    frcodes, frnames, found = cyice.cnmfrm_v(np.array(["IO", "NOTABODY", "EARTH"]))
    npt.assert_array_equal(found, [1, 0, 1])
    npt.assert_array_equal(frcodes, [10023, 0, 10013])
    # cnmfrm_c leaves its IAU_<name> guess in frname when the lookup fails,
    # so a not-found name is whatever CSPICE (and the ctypes wrapper) gives
    npt.assert_array_equal(frnames, ["IAU_IO", spice.cnmfrm("NOTABODY")[1], "IAU_EARTH"])
    assert cyice.cidfrm_s(-999999) == spice.cidfrm(-999999) == (0, "", False)
    assert cyice.cnmfrm_s("NOTABODY") == spice.cnmfrm("NOTABODY")


def test_bodfnd_empty_item_raises(load_core_kernels):
    with pytest.raises(SpiceEMPTYSTRING):
        cyice.bodfnd(599, "")
    assert not spice.failed()


# instrument kernels for getfov/getfvn: -999004 lists its boundary corners,
# -999005 uses the ANGLES specification, where getfov computes four vectors
# itself and must check room before writing them
FOV_IK = """\\begindata
INS-999004_FOV_SHAPE            = 'POLYGON'
INS-999004_FOV_FRAME            = 'SC999_INST004'
INS-999004_BORESIGHT            = (  0.0,  1.0,  0.0 )
INS-999004_FOV_BOUNDARY_CORNERS = (  0.0,  0.8,  0.5,
                                     0.4,  0.8, -0.2,
                                    -0.4,  0.8, -0.2 )
INS-999005_FOV_SHAPE            = 'RECTANGLE'
INS-999005_FOV_FRAME            = 'SC999_INST005'
INS-999005_BORESIGHT            = (  0.0,  0.0,  1.0 )
INS-999005_FOV_CLASS_SPEC       = 'ANGLES'
INS-999005_FOV_REF_VECTOR       = (  1.0,  0.0,  0.0 )
INS-999005_FOV_REF_ANGLE        = (  1.0 )
INS-999005_FOV_CROSS_ANGLE      = (  2.0 )
INS-999005_FOV_ANGLE_UNITS      = 'DEGREES'
NAIF_BODY_CODE                 += ( -999004, -999005 )
NAIF_BODY_NAME                 += ( 'SC999_INST004', 'SC999_INST005' )
\\begintext
"""


@pytest.fixture
def load_fov_ik(tmp_path):
    kernel = tmp_path / "fov_test.ti"
    kernel.write_text(FOV_IK)
    spice.furnsh(str(kernel))
    yield
    spice.unload(str(kernel))


@pytest.mark.parametrize("instid, n", [(-999004, 3), (-999005, 4)])
def test_getfov_matches_ctypes(instid, n, load_fov_ik):
    for room in (n, n + 10):
        shape, frame, bsight, count, bounds = cyice.getfov(instid, room)
        e_shape, e_frame, e_bsight, e_count, e_bounds = spice.getfov(instid, room)
        assert (shape, frame, count) == (e_shape, e_frame, e_count) == (shape, frame, n)
        npt.assert_array_equal(bsight, e_bsight)
        assert bounds.shape == (n, 3)
        npt.assert_array_equal(bounds, e_bounds)
    name = f"SC999_INST00{-instid - 999000}"
    npt.assert_array_equal(cyice.getfvn(name, n)[4], cyice.getfov(instid, n)[4])


# room and string lengths CSPICE rejects: outputs still get at least one
# element, and CSPICE signals before writing more than room vectors

fov_size_error_calls = [
    pytest.param(lambda: cyice.getfov(-999004, 2), SpiceBOUNDARYTOOBIG, id="corners-room-short"),
    pytest.param(lambda: cyice.getfov(-999005, 3), SpiceBOUNDARYTOOBIG, id="angles-room-short"),
    pytest.param(lambda: cyice.getfov(-999005, 0), SpiceBOUNDARYTOOBIG, id="angles-room-0"),
    pytest.param(lambda: cyice.getfov(-999004, -1), SpiceBOUNDARYTOOBIG, id="corners-room-negative"),
    pytest.param(lambda: cyice.getfov(-999004, 4, 1), SpiceSTRINGTOOSHORT, id="shapelen"),
    pytest.param(lambda: cyice.getfvn("SC999_INST004", 4, 32, 0), SpiceSTRINGTOOSHORT, id="getfvn-framelen"),
    pytest.param(lambda: cyice.cidfrm_s(501, 1), SpiceSTRINGTOOSHORT, id="cidfrm_s-lenout"),
    pytest.param(lambda: cyice.cidfrm_v(np.array([501]), 0), SpiceSTRINGTOOSHORT, id="cidfrm_v-lenout"),
    pytest.param(lambda: cyice.cnmfrm_s("IO", 1), SpiceSTRINGTOOSHORT, id="cnmfrm_s-lenout"),
    pytest.param(lambda: cyice.cnmfrm_v(np.array(["IO"]), -3), SpiceSTRINGTOOSHORT, id="cnmfrm_v-lenout"),
]


@pytest.mark.parametrize("call, error", fov_size_error_calls)
def test_fov_and_frame_size_errors(call, error, load_core_kernels, load_fov_ik):
    with pytest.raises(error):
        call()
    assert not spice.failed()


def test_frame_names_truncated_to_lenout(load_core_kernels, monkeypatch):
    assert cyice.cidfrm_s(501, 4) == spice.cidfrm(501, 4) == (10023, "IAU")
    frcodes, frnames = cyice.cidfrm_v(np.array([501, 399]), 5)
    npt.assert_array_equal(frnames, ["IAU_", "IAU_"])
    # cnmfrm_c looks up its IAU_<name> guess in the frname buffer itself, so
    # a short lenout truncates the guess and the lookup fails, as in ctypes
    monkeypatch.setattr(spice.config, "catch_false_founds", False)
    expected = spice.cnmfrm("IO", 5)
    assert expected[2] is False
    assert cyice.cnmfrm_s("IO", 5) == expected
    frcodes, frnames, found = cyice.cnmfrm_v(np.array(["IO"]), 5)
    assert (frcodes[0], frnames[0], bool(found[0])) == expected


# surfaces: names and codes, and DSK-based points, normals and intercepts

SURFACE_NAMES_KERNEL = """\\begindata
NAIF_SURFACE_NAME += ( 'MGS MOLA  64 pixel/deg',
                       'MGS MOLA 128 pixel/deg',
                       'PHOBOS GASKELL Q512'     )
NAIF_SURFACE_CODE += (   1,   2,    1 )
NAIF_SURFACE_BODY += ( 499, 499,  401 )
\\begintext
"""


@pytest.fixture
def load_surface_names(tmp_path):
    spice.furnsh(CoreKernels.testMetaKernel)
    kernel = tmp_path / "surface_names.tm"
    kernel.write_text(SURFACE_NAMES_KERNEL)
    spice.furnsh(str(kernel))
    yield
    spice.unload(str(kernel))


@pytest.fixture
def load_phobos_dsk():
    spice.furnsh(CoreKernels.testMetaKernel)
    spice.furnsh(ExtraKernels.phobosDsk)


surface_name_calls = [
    pytest.param(lambda m: m.srfc2s(99, 499), id="srfc2s"),
    pytest.param(lambda m: m.srfcss(99, "MARS"), id="srfcss"),
    pytest.param(lambda m: m.srfs2c("NOT A SURFACE", "MARS"), id="srfs2c"),
    pytest.param(lambda m: m.srfscc("NOT A SURFACE", 499), id="srfscc"),
]


@pytest.mark.parametrize("call", surface_name_calls)
def test_surface_lookup_not_found(call, load_surface_names, monkeypatch):
    with pytest.raises(NotFoundError):
        call(cyice)
    assert not spice.failed()
    # with the check off, the result and flag match ctypes
    monkeypatch.setattr(spice.config, "catch_false_founds", False)
    res = call(cyice)
    assert res == call(spice)
    assert res[1] is False


def test_surface_code_to_string_unknown_code(load_surface_names, monkeypatch):
    # srfc2s/srfcss return the code as a string when no name is known
    monkeypatch.setattr(spice.config, "catch_false_founds", False)
    assert cyice.srfc2s(99, 499) == ("99", False)
    assert cyice.srfcss(99, "MARS") == ("99", False)


@pytest.mark.parametrize(
    "call",
    [
        pytest.param(lambda m: m.srfc2s(1, 499, 5), id="srfc2s"),
        pytest.param(lambda m: m.srfcss(1, "MARS", 5), id="srfcss"),
    ],
)
def test_surface_names_truncated_to_srflen(call, load_surface_names):
    res = call(cyice)
    assert res == call(spice)
    assert len(res) <= 4


@pytest.mark.parametrize(
    "call",
    [
        pytest.param(lambda: cyice.srfc2s(1, 499, 1), id="srfc2s-1"),
        pytest.param(lambda: cyice.srfc2s(1, 499, 0), id="srfc2s-0"),
        pytest.param(lambda: cyice.srfcss(1, "MARS", -3), id="srfcss-negative"),
    ],
)
def test_surface_srflen_too_short(call, load_surface_names):
    with pytest.raises(SpiceSTRINGTOOSHORT):
        call()
    assert not spice.failed()


def _rays(n=8):
    lons = np.linspace(0.0, 6.0, n)
    vtx = np.array([spice.latrec(1.0e4, lon, 0.1) for lon in lons])
    return vtx, -vtx


@pytest.mark.parametrize(
    "form",
    [
        pytest.param(lambda a: a, id="ndarray"),
        pytest.param(lambda a: a.tolist(), id="list"),
        pytest.param(lambda a: np.asfortranarray(a), id="fortran"),
        pytest.param(lambda a: np.repeat(a, 2, axis=0)[::2], id="strided"),
        # broadcast_to with the same shape gives a read-only view
        pytest.param(lambda a: np.broadcast_to(a, a.shape), id="readonly"),
    ],
)
def test_dsk_point_functions_accept_array_forms(form, load_phobos_dsk):
    lon, lat = np.meshgrid(np.linspace(-3.0, 3.0, 4), np.linspace(-1.2, 1.2, 3))
    lonlat = np.column_stack([lon.ravel(), lat.ravel()])
    pts = cyice.latsrf("DSK/UNPRIORITIZED", "PHOBOS", 0.0, "IAU_PHOBOS", form(lonlat))
    npt.assert_array_equal(pts, spice.latsrf("DSK/UNPRIORITIZED", "PHOBOS", 0.0, "IAU_PHOBOS", lonlat))
    nrm = cyice.srfnrm("DSK/UNPRIORITIZED", "PHOBOS", 0.0, "IAU_PHOBOS", form(pts))
    npt.assert_array_equal(nrm, spice.srfnrm("DSK/UNPRIORITIZED", "PHOBOS", 0.0, "IAU_PHOBOS", pts))
    vtx, dirs = _rays()
    xpt, found = cyice.dskxv(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", form(vtx), form(dirs))
    e_xpt, e_found = spice.dskxv(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", vtx, dirs)
    npt.assert_array_equal(xpt, e_xpt)
    npt.assert_array_equal(found, e_found)


bad_shape_calls = [
    pytest.param(lambda: cyice.latsrf("ELLIPSOID", "PHOBOS", 0.0, "IAU_PHOBOS", np.zeros((2, 3))), ValueError, id="latsrf-dim"),
    pytest.param(lambda: cyice.latsrf("ELLIPSOID", "PHOBOS", 0.0, "IAU_PHOBOS", np.zeros(2)), ValueError, id="latsrf-1d"),
    pytest.param(lambda: cyice.latsrf("ELLIPSOID", "PHOBOS", 0.0, "IAU_PHOBOS", np.zeros((2, 2), dtype=np.int64)), TypeError, id="latsrf-int"),
    pytest.param(lambda: cyice.srfnrm("ELLIPSOID", "PHOBOS", 0.0, "IAU_PHOBOS", np.zeros((2, 2))), ValueError, id="srfnrm-dim"),
    pytest.param(lambda: cyice.srfnrm("ELLIPSOID", "PHOBOS", 0.0, "IAU_PHOBOS", np.zeros(3)), ValueError, id="srfnrm-1d"),
    pytest.param(lambda: cyice.dskxv(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", np.ones((2, 3)), np.ones((3, 3))), ValueError, id="dskxv-lengths"),
    pytest.param(lambda: cyice.dskxv(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", np.ones((2, 3)), np.ones((2, 2))), ValueError, id="dskxv-dir-dim"),
    pytest.param(lambda: cyice.dskxv(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", np.ones((2, 4)), np.ones((2, 3))), ValueError, id="dskxv-vtx-dim"),
    pytest.param(lambda: cyice.dskxv(False, "PHOBOS", [1.5], 0.0, "IAU_PHOBOS", np.ones((1, 3)), np.ones((1, 3))), TypeError, id="dskxv-float-srflst"),
    pytest.param(lambda: cyice.dskxv(False, "PHOBOS", [[1]], 0.0, "IAU_PHOBOS", np.ones((1, 3)), np.ones((1, 3))), ValueError, id="dskxv-2d-srflst"),
]


@pytest.mark.parametrize("call, error", bad_shape_calls)
def test_dsk_point_functions_reject_bad_shapes(call, error, load_phobos_dsk):
    # checked before any pointer reaches CSPICE, which reads a fixed number
    # of doubles per point or ray
    with pytest.raises(error):
        call()
    assert not spice.failed()


def test_latsrf_srfnrm_empty_inputs(load_phobos_dsk):
    pts = cyice.latsrf("DSK/UNPRIORITIZED", "PHOBOS", 0.0, "IAU_PHOBOS", np.zeros((0, 2)))
    assert pts.shape == (0, 3)
    nrm = cyice.srfnrm("DSK/UNPRIORITIZED", "PHOBOS", 0.0, "IAU_PHOBOS", np.zeros((0, 3)))
    assert nrm.shape == (0, 3)
    assert not spice.failed()


def test_dskxv_no_rays_signals_invalid_count(load_phobos_dsk):
    with pytest.raises(SpiceINVALIDCOUNT):
        cyice.dskxv(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", np.zeros((0, 3)), np.zeros((0, 3)))
    assert not spice.failed()


def test_srfnrm_point_off_surface(load_phobos_dsk):
    off = np.array([[100.0, 0.0, 0.0]])
    with pytest.raises(SpicePOINTNOTONSURFACE):
        cyice.srfnrm("ELLIPSOID", "PHOBOS", 0.0, "IAU_PHOBOS", off)
    assert not spice.failed()
    # with DSK data, a point outside every segment is a different error
    with pytest.raises(SpicePOINTNOTINSEGMENT):
        cyice.srfnrm("DSK/UNPRIORITIZED", "PHOBOS", 0.0, "IAU_PHOBOS", off)
    assert not spice.failed()


@pytest.mark.parametrize(
    "make_srflst",
    [
        pytest.param(lambda s: [], id="empty-list"),
        pytest.param(lambda s: np.array([], dtype=np.int64), id="empty-int64"),
        pytest.param(lambda s: [s], id="list"),
        pytest.param(lambda s: np.array([s], dtype=np.int64), id="int64"),
    ],
)
def test_dskxv_surface_lists(make_srflst, load_phobos_dsk):
    handle = spice.kdata(0, "DSK")[3]
    srflst = make_srflst(spice.dskgd(handle, spice.dlabfs(handle)).surfce)
    vtx, dirs = _rays()
    xpt, found = cyice.dskxv(False, "PHOBOS", srflst, 0.0, "IAU_PHOBOS", vtx, dirs)
    e_xpt, e_found = spice.dskxv(False, "PHOBOS", list(srflst), 0.0, "IAU_PHOBOS", vtx, dirs)
    npt.assert_array_equal(xpt, e_xpt)
    npt.assert_array_equal(found, e_found)
    assert found.dtype == np.uint8 and np.all(found)


def test_dskxv_misses(load_phobos_dsk):
    # rays pointing away from the body miss; their intercepts are zeros
    vtx, dirs = _rays(4)
    dirs[1] = -dirs[1]
    dirs[3] = -dirs[3]
    xpt, found = cyice.dskxv(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", vtx, dirs)
    npt.assert_array_equal(found, [1, 0, 1, 0])
    npt.assert_array_equal(found, spice.dskxv(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", vtx, dirs)[1])
    npt.assert_array_equal(xpt[[1, 3]], np.zeros((2, 3)))


# DSK type 2 segment data and dskxsi, which pass DLA/DSK descriptors


@pytest.fixture
def phobos_dla(load_phobos_dsk):
    # handle and DLA descriptor of the Phobos DSK segment
    handle = spice.kdata(0, "DSK")[3]
    return handle, spice.dlabfs(handle)


class _LongerDLADescr(spice.stypes.SpiceDLADescr):
    _fields_ = [("extra", ctypes.c_int)]


dla_input_calls = [
    pytest.param(lambda h, d: cyice.dskz02(h, d), id="dskz02"),
    pytest.param(lambda h, d: cyice.dskp02(h, d, 1, 1), id="dskp02"),
    pytest.param(lambda h, d: cyice.dskv02(h, d, 1, 1), id="dskv02"),
]


@pytest.mark.parametrize("call", dla_input_calls)
@pytest.mark.parametrize(
    "bad, error",
    [
        pytest.param(lambda d: bytes(d), TypeError, id="bytes"),
        pytest.param(lambda d: d.bwdptr, TypeError, id="int"),
        pytest.param(lambda d: spice.stypes.SpiceDSKDescr(), TypeError, id="dskdescr"),
        pytest.param(lambda d: _LongerDLADescr(), TypeError, id="subclass-fields"),
    ],
)
def test_dla_descriptor_inputs_checked(call, bad, error, phobos_dla):
    # only a ctypes SpiceDLADescr, whose size cyice checks on import, is handed
    # to CSPICE; a subclass that adds fields is refused
    handle, dladsc = phobos_dla
    with pytest.raises(error):
        call(handle, bad(dladsc))
    assert not spice.failed()


@pytest.mark.parametrize(
    "call, error",
    [
        pytest.param(lambda h, d: cyice.dskp02(h, d, 1, 0), SpiceVALUEOUTOFRANGE, id="dskp02-room-0"),
        pytest.param(lambda h, d: cyice.dskv02(h, d, 1, -1), SpiceVALUEOUTOFRANGE, id="dskv02-room-negative"),
        pytest.param(lambda h, d: cyice.dskp02(h, d, 0, 1), SpiceINDEXOUTOFRANGE, id="dskp02-start-0"),
        pytest.param(lambda h, d: cyice.dskv02(h, d, 423, 1), SpiceINDEXOUTOFRANGE, id="dskv02-start-past-end"),
    ],
)
def test_dsk02_room_and_start_signal_spice_errors(call, error, phobos_dla):
    handle, dladsc = phobos_dla
    with pytest.raises(error):
        call(handle, dladsc)
    assert not spice.failed()


def test_dsk02_outputs_trimmed_to_count(phobos_dla):
    # unlike the ctypes dskv02, which returns all room rows, both functions
    # return only the n rows CSPICE wrote
    handle, dladsc = phobos_dla
    nv, nplates = cyice.dskz02(handle, dladsc)
    vrtces = cyice.dskv02(handle, dladsc, nv - 1, 10)
    assert vrtces.shape == (2, 3)
    npt.assert_array_equal(vrtces, spice.dskv02(handle, dladsc, nv - 1, 10)[:2])
    plates = cyice.dskp02(handle, dladsc, nplates, 10)
    assert plates.shape == (1, 3)
    npt.assert_array_equal(plates, spice.dskp02(handle, dladsc, nplates, 10))


@pytest.mark.parametrize(
    "srflst",
    [
        pytest.param([], id="empty"),
        pytest.param(np.array([], dtype=np.int64), id="empty-int64"),
        pytest.param("surface", id="surface-id"),
    ],
)
def test_dskxsi_matches_ctypes(srflst, phobos_dla):
    handle, dladsc = phobos_dla
    if isinstance(srflst, str):
        srflst = [spice.dskgd(handle, dladsc).surfce]
    vertex = spice.latrec(1.0e10, 0.3, 0.2)
    raydir = spice.vminus(vertex)
    res = cyice.dskxsi(False, "PHOBOS", srflst, 0.0, "IAU_PHOBOS", vertex, raydir)
    expected = spice.dskxsi(False, "PHOBOS", list(srflst), 0.0, "IAU_PHOBOS", vertex, raydir)
    npt.assert_array_equal(res[0], expected[0])
    assert res[1] == expected[1] == handle
    # descriptors come back as the ctypes types, with identical contents
    assert type(res[2]) is spice.stypes.SpiceDLADescr
    assert type(res[3]) is spice.stypes.SpiceDSKDescr
    assert bytes(res[2]) == bytes(expected[2]) == bytes(dladsc)
    assert bytes(res[3]) == bytes(expected[3]) == bytes(spice.dskgd(handle, dladsc))
    npt.assert_array_equal(res[4], expected[4])
    npt.assert_array_equal(res[5], expected[5])
    # and they feed straight back into both the cyice and ctypes functions
    assert cyice.dskz02(res[1], res[2]) == spice.dskz02(res[1], res[2])


def test_dskxsi_miss(load_phobos_dsk, monkeypatch):
    vertex = spice.latrec(1.0e10, 0.0, 0.0)
    with pytest.raises(NotFoundError):
        cyice.dskxsi(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", vertex, vertex)
    assert not spice.failed()
    monkeypatch.setattr(spice.config, "catch_false_founds", False)
    res = cyice.dskxsi(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", vertex, vertex)
    assert res[-1] is False
    assert res[-1] == spice.dskxsi(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", vertex, vertex)[-1]


@pytest.mark.parametrize(
    "call, error",
    [
        pytest.param(lambda v: cyice.dskxsi(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", v[:2], -v), ValueError, id="vertex-short"),
        pytest.param(lambda v: cyice.dskxsi(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", v, np.append(-v, 0.0)), ValueError, id="raydir-long"),
        pytest.param(lambda v: cyice.dskxsi(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", v.reshape(1, 3), -v), ValueError, id="vertex-2d"),
        pytest.param(lambda v: cyice.dskxsi(False, "PHOBOS", [[1]], 0.0, "IAU_PHOBOS", v, -v), ValueError, id="srflst-2d"),
        pytest.param(lambda v: cyice.dskxsi(True, "PHOBOS", [], 0.0, "IAU_PHOBOS", v, -v), SpiceBADPRIORITYSPEC, id="pri"),
    ],
)
def test_dskxsi_bad_inputs(call, error, load_phobos_dsk):
    with pytest.raises(error):
        call(np.array(spice.latrec(1.0e10, 0.0, 0.0)))
    assert not spice.failed()


# descriptors built by hand from the Phobos segment's known values. Every
# field is set or read by name on the ctypes side and at its CSPICE header
# offset on the C side, so these only pass if the two layouts agree field
# for field on the platform under test

PHOBOS_DLA_FIELDS = dict(
    _bwdptr=-1, _fwdptr=-1, _ibase=11, _isize=8977, _dbase=0, _dsize=1300, _cbase=0, _csize=0
)


def test_hand_built_dla_descriptor_input(phobos_dla):
    handle, dladsc = phobos_dla
    built = spice.stypes.SpiceDLADescr(**PHOBOS_DLA_FIELDS)
    assert cyice.dskz02(handle, built) == (422, 840)
    npt.assert_array_equal(cyice.dskp02(handle, built, 1, 840), spice.dskp02(handle, dladsc, 1, 840))
    npt.assert_array_equal(cyice.dskv02(handle, built, 1, 422), spice.dskv02(handle, dladsc, 1, 422))


def test_hand_built_descriptors_match_dskxsi_output(load_phobos_dsk):
    vertex = spice.latrec(1.0e10, 0.0, 0.0)
    _, _, dladsc, dskdsc, _, _ = cyice.dskxsi(False, "PHOBOS", [], 0.0, "IAU_PHOBOS", vertex, spice.vminus(vertex))
    assert bytes(dladsc) == bytes(spice.stypes.SpiceDLADescr(**PHOBOS_DLA_FIELDS))
    # the radius bounds and time span are written with repr precision, so they
    # round-trip exactly; corpar is left at its default, all zeros, as it is
    # for this segment
    built = spice.stypes.SpiceDSKDescr(
        _surfce=401,
        _center=401,
        _dclass=1,
        _dtype=2,
        _frmcde=10021,
        _corsys=1,
        _co1min=-np.pi,
        _co1max=np.pi,
        _co2min=-np.pi / 2,
        _co2max=np.pi / 2,
        _co3min=8.181895873588292,
        _co3max=13.89340000000111,
        _start=-1577879958.8160586,
        _stop=1577880069.1839132,
    )
    assert bytes(dskdsc) == bytes(built)


coverage_calls = [
    pytest.param(cyice.spkcov, (CoreKernels.spk, 1), id="spkcov"),
    pytest.param(cyice.pckcov, (ExtraKernels.earthHighPerPck, 3000), id="pckcov"),
    pytest.param(
        cyice.ckcov,
        (CassiniKernels.cassCk, -82000, False, "INTERVAL", 0.0, "SCLK"),
        id="ckcov",
    ),
]


@pytest.mark.parametrize("func, args", coverage_calls)
def test_coverage_window_unioned_in_place(func, args):
    # as in the ctypes API, a cover cell passed in is updated in place, keeping
    # what it held, and returned; a ctypes window function reads it afterwards
    spice.furnsh(CassiniKernels.cassSclk)
    cover = spice.cell_double(20)
    spice.wninsd(0.0, 1.0, cover)
    assert func(*args, cover) is cover
    expected = spice.wnunid(getattr(spice, func.__name__)(*args), spice.cell_double(20))
    spice.wninsd(0.0, 1.0, expected)
    assert list(cover) == list(expected)
    assert spice.wncard(cover) == spice.wncard(expected)


@pytest.mark.parametrize(
    "func, args",
    [
        pytest.param(cyice.spkobj, (CoreKernels.spk,), id="spkobj"),
        pytest.param(cyice.ckobj, (CassiniKernels.cassCk,), id="ckobj"),
        pytest.param(cyice.pckfrm, (ExtraKernels.earthHighPerPck,), id="pckfrm"),
        pytest.param(cyice.dskobj, (ExtraKernels.phobosDsk,), id="dskobj"),
        pytest.param(cyice.dsksrf, (ExtraKernels.phobosDsk, 401), id="dsksrf"),
    ],
)
def test_id_set_added_to_in_place(func, args):
    # ID codes are added to a passed int cell, kept a sorted set, and returned
    ids = spice.cell_int(100)
    spice.insrti(-1, ids)
    assert func(*args, ids) is ids
    expected = getattr(spice, func.__name__)(*args)
    assert list(ids) == sorted({-1, *expected})


class _LongerSpiceCell(spice.stypes.SpiceCell):
    _fields_ = [("extra", ctypes.c_int)]


@pytest.mark.parametrize(
    "make_cover, error",
    [
        pytest.param(lambda: [], TypeError, id="list"),
        pytest.param(lambda: spice.stypes.SpiceDLADescr(), TypeError, id="dladescr"),
        pytest.param(lambda: _LongerSpiceCell(), TypeError, id="subclass-fields"),
        pytest.param(lambda: spice.cell_int(10), SpiceTYPEMISMATCH, id="int-cell"),
    ],
)
def test_cell_inputs_checked(make_cover, error):
    # anything but a ctypes SpiceCell is refused before CSPICE is called; for a
    # cell of the wrong type, CSPICE signals its own error. A too small cell is
    # left out: spkcov_c signals SPICE(WINDOWEXCESS) with the SPK still open
    with pytest.raises(error):
        cyice.spkcov(CoreKernels.spk, 1, make_cover())
    spice.reset()


def test_cell_subclass_input():
    # the support_types Cell_Double subclass adds no fields, so it is accepted
    cover = cyice.spkcov(CoreKernels.spk, 1, spice.stypes.Cell_Double(10))
    assert list(cover) == list(spice.spkcov(CoreKernels.spk, 1))


# the gfdist search of the ctypes test_gfdist: 2007 JAN 01 to APR 01 TDB
gfdist_args = ("moon", "none", "earth", ">", 400000.0, 0.0, 86400.0, 1000)
gfdist_span = (220881600.0, 228657600.0)


def test_gf_result_emptied_and_refilled(load_core_kernels):
    # unlike the coverage functions, a GF search empties a result window passed
    # in before filling it, and returns it
    cnfine = spice.cell_double(2)
    spice.wninsd(*gfdist_span, cnfine)
    result = spice.cell_double(20)
    spice.wninsd(0.0, 1.0, result)
    assert cyice.gfdist(*gfdist_args, cnfine, result) is result
    assert list(result) == list(spice.gfdist(*gfdist_args, cnfine))
    assert list(cnfine) == list(gfdist_span)


@pytest.mark.parametrize(
    "make_cnfine, make_result, error",
    [
        pytest.param(lambda: [], None, TypeError, id="cnfine-list"),
        pytest.param(lambda: spice.cell_int(2), None, SpiceTYPEMISMATCH, id="cnfine-int-cell"),
        pytest.param(None, lambda: spice.cell_int(20), SpiceTYPEMISMATCH, id="result-int-cell"),
        pytest.param(None, lambda: spice.cell_double(2), SpiceWINDOWEXCESS, id="result-too-small"),
    ],
)
def test_gf_windows_checked(load_core_kernels, make_cnfine, make_result, error):
    # the confinement window must be a double cell, and a result window one
    # with room for every interval found; None stands for a valid window
    if make_cnfine is None:
        cnfine = spice.cell_double(2)
        spice.wninsd(*gfdist_span, cnfine)
    else:
        cnfine = make_cnfine()
    result = None if make_result is None else make_result()
    with pytest.raises(error):
        cyice.gfdist(*gfdist_args, cnfine, result)


@pytest.mark.parametrize(
    "func, args",
    [
        pytest.param(
            cyice.gfilum,
            ("Ellipsoid", "INCIDENCE", "Mars", "Sun", "iau_mars", "CN+S", "PHOBOS", [1.0, 0.0], "<", 1.0, 0.0, 60.0, 100),
            id="gfilum",
        ),
        pytest.param(cyice.gfrfov, ("CASSINI_ISS_WAC", [1.0, 0.0], "J2000", "NONE", "Cassini", 10.0), id="gfrfov"),
        pytest.param(
            cyice.gfsntc,
            ("EARTH", "IAU_EARTH", "Ellipsoid", "NONE", "SUN", "J2000", [1.0, 0.0], "LATITUDINAL", "LATITUDE", "=", 0.0, 0.0, 60.0, 100),
            id="gfsntc",
        ),
    ],
)
def test_gf_vector_input_checked(func, args):
    # a 3-vector input of the wrong length is refused before CSPICE reads it
    cnfine = spice.cell_double(2)
    spice.wninsd(*gfdist_span, cnfine)
    with pytest.raises(ValueError, match="3 elements"):
        func(*args, cnfine)
