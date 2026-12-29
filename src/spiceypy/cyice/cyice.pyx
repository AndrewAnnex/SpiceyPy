# cython: language_level = 3
# cython: embedsignature = True
# cython: c_string_type = unicode
# cython: c_string_encoding = ascii
# cython: cdivision = True
# cython: profile = False
# cython: linetrace = False
# cython: warn.unused = True
# cython: warn.maybe_uninitialized = True
# cython: warn.multiple_declarators = True
# cython: show_performance_hints = True
# cython: always_allow_keywords = False

"""
The MIT License (MIT)

Copyright (c) [2015-2025] [Andrew Annex]

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""

from libc.stdlib cimport calloc, free
from libc.string cimport strlen, memcpy
from libc.stdint cimport uintptr_t
from cython      cimport boundscheck, wraparound
from cpython.float      cimport PyFloat_Check
from cpython.long       cimport PyLong_Check
from cpython.unicode    cimport PyUnicode_DecodeUTF8, PyUnicode_Check, PyUnicode_AsASCIIString
from cpython.bool       cimport PyBool_Check, PyBool_FromLong
from cpython.tuple      cimport PyTuple_GET_SIZE

import ctypes
import functools
from typing import Annotated, Literal

import numpy as np
import numpy.typing
cimport numpy as np
np.import_array()

DEF _default_len_out = 256

DEF TIMELEN = 64
DEF TLELEN = 70

DEF SHORTLEN = 32
DEF EXPLAINLEN = 128
DEF LONGLEN = 2048
DEF TRACELEN = 256

ctypedef fused double_arr_t:
    np.double_t[:]
    np.double_t[::1]

ctypedef fused int_arr_t:
    np.int32_t[:]
    np.int32_t[::1]
    np.int64_t[:]
    np.int64_t[::1]

ctypedef fused char_arr_t:
    np.uint8_t[:]
    np.uint8_t[::1]

ctypedef fused bool_arr_t:
    np.uint8_t[:]
    np.uint8_t[::1]


# typing stuff
StringArray = np.typing.NDArray[np.str_]
BoolArray   = np.typing.NDArray[np.uint8]
IntArray    = np.typing.NDArray[np.int32]
DoubleArray = np.typing.NDArray[np.double]
String_N    = Annotated[StringArray, Literal["N"]]
Found_N     = Annotated[BoolArray, Literal["N"]]
Int_N       = Annotated[IntArray, Literal["N"]]
Double_N    = Annotated[DoubleArray, Literal["N"]]
Double_5    = Annotated[DoubleArray, Literal[5]]
Double_8    = Annotated[DoubleArray, Literal[8]]
Double_10   = Annotated[DoubleArray, Literal[10]]
Double_N_8  = Annotated[DoubleArray, Literal["N", 8]]
Double_N_10 = Annotated[DoubleArray, Literal["N", 10]]
Double_N_2  = Annotated[DoubleArray, Literal["N", 2]]
Int_N_3     = Annotated[IntArray, Literal["N", 3]]
Vector      = Annotated[DoubleArray, Literal[3]]
Vector_N    = Annotated[DoubleArray, Literal["N", 3]]
Cylindrical_N    = Annotated[DoubleArray, Literal["N", 3]]
Geodetic_N       = Annotated[DoubleArray, Literal["N", 3]]
Latitudinal_N    = Annotated[DoubleArray, Literal["N", 3]]
Planetographic_N = Annotated[DoubleArray, Literal["N", 3]]
Rectangular_N    = Annotated[DoubleArray, Literal["N", 3]]
Spherical_N      = Annotated[DoubleArray, Literal["N", 3]]
State       = Annotated[DoubleArray, Literal[6]]
State_N     = Annotated[DoubleArray, Literal["N", 6]]
Matrix      = Annotated[DoubleArray, Literal[3, 3]]
Matrix_3    = Annotated[DoubleArray, Literal[3, 3]]
Matrix_6    = Annotated[DoubleArray, Literal[6, 6]]
Matrix_N    = Annotated[DoubleArray, Literal["N", 3, 3]]
Matrix_N_3  = Annotated[DoubleArray, Literal["N", 3, 3]]
Matrix_N_6  = Annotated[DoubleArray, Literal["N", 6, 6]]

from . cimport cyice
from spiceypy import config
from spiceypy.utils import support_types as stypes
from spiceypy.utils.exceptions import dynamically_instantiate_spiceyerror, NotFoundError, SpiceyError


# support functions

cdef inline bint is_scalar(object o) noexcept:
    if PyFloat_Check(o) or PyLong_Check(o):
        return True
    elif isinstance(o, np.number):
        return True
    elif np.PyArray_IsZeroDim(o):
        return np.PyArray_ISNUMBER(<np.ndarray>o)
    return False

cdef inline object scalar_string(object o):
    # returns the input unwrapped to a str (or bytes) if it is a
    # string scalar or a 0-d array, else None to signal vectorized dispatch
    if PyUnicode_Check(o):
        return o
    if np.PyArray_IsZeroDim(o):
        return o.item()
    return None

cpdef void check_for_spice_error():
    """
    Internal decorator function to check spice error system for failed calls

    :param f: function
    :raise SpiceyError:
    """
    cdef char[SHORTLEN]   shortmsg
    cdef char[EXPLAINLEN] explain
    cdef char[LONGLEN]    longmsg
    cdef char[TRACELEN]   traceback
    cdef object py_shortmsg
    cdef object py_explain
    cdef object py_longmsg
    cdef object py_traceback
    if failed_c():
        with nogil:
            getmsg_c("SHORT", SHORTLEN, shortmsg)
            getmsg_c("EXPLAIN", EXPLAINLEN, explain)
            getmsg_c("LONG", LONGLEN, longmsg)
            qcktrc_c(TRACELEN, traceback)
            reset_c()
            shortmsg[SHORTLEN - 1] = b'\0'
            explain[EXPLAINLEN - 1] = b'\0'
            longmsg[LONGLEN - 1] = b'\0'
            traceback[TRACELEN - 1] = b'\0'
        py_shortmsg  = PyUnicode_DecodeUTF8(shortmsg, strlen(shortmsg), 'replace')
        py_explain   = PyUnicode_DecodeUTF8(explain, strlen(explain), 'replace')
        py_longmsg   = PyUnicode_DecodeUTF8(longmsg, strlen(longmsg), 'replace')
        py_traceback = PyUnicode_DecodeUTF8(traceback, strlen(traceback), 'replace')
        raise dynamically_instantiate_spiceyerror(
          py_shortmsg,
          py_explain,
          py_longmsg,
          py_traceback
        )


@boundscheck(False)
@wraparound(False)
cdef inline bint _all(np.uint8_t[::1] arr) nogil:
    cdef Py_ssize_t i
    for i in range(arr.shape[0]):
        if arr[i] == 0:
            return False
    return True


cdef inline int _check_same_len(Py_ssize_t a, Py_ssize_t b, str an, str bn) except -1:
    # Validate that two paired input arrays have matching lengths before the
    # nogil loops in the _v wrappers, which run with boundscheck disabled.
    # Returns 0 on success; raises (propagated via the except -1 sentinel) otherwise.
    if a != b:
        raise ValueError(f"{an} has length {a} but {bn} has length {b}; lengths must match")
    return 0


cdef inline object _as_double_array(object x, int ndim):
    # Coerce an array input to an aligned, C-contiguous float64 ndarray of the
    # given ndim. The common case (already such an ndarray) is returned as-is
    # without calling into Python. Other float64 inputs (lists of floats,
    # strided or read-only views) are made contiguous once through the NumPy
    # C API. Any other dtype (integers, bools, float32, ...) raises TypeError
    # rather than being silently converted to double.
    if (np.PyArray_CheckExact(x)
            and np.PyArray_TYPE(<np.ndarray>x) == np.NPY_DOUBLE
            and np.PyArray_NDIM(<np.ndarray>x) == ndim
            and np.PyArray_IS_C_CONTIGUOUS(<np.ndarray>x)
            and np.PyArray_ISALIGNED(<np.ndarray>x)):
        return x
    cdef np.ndarray arr = np.PyArray_FROM_O(x)
    if np.PyArray_NDIM(arr) != ndim:
        raise ValueError(f"expected a {ndim}-D array, got {np.PyArray_NDIM(arr)}-D")
    if np.PyArray_TYPE(arr) != np.NPY_DOUBLE:
        raise TypeError(f"expected a float64 array, got dtype {arr.dtype}")
    return np.PyArray_FROMANY(arr, np.NPY_DOUBLE, ndim, ndim, np.NPY_ARRAY_C_CONTIGUOUS | np.NPY_ARRAY_ALIGNED)


cdef inline Py_ssize_t _ndim(object x) except -1:
    # ndim of an array-like for the dispatchers, without a Python call for ndarrays
    if np.PyArray_Check(x):
        return np.PyArray_NDIM(<np.ndarray>x)
    return np.ndim(x)


cdef inline int _check_dim(Py_ssize_t got, Py_ssize_t expected, str name) except -1:
    # Validate the fixed trailing dimension of an array input before a pointer
    # into it is handed to CSPICE, which reads exactly `expected` doubles per
    # vector; with boundscheck disabled a short array would be read out of bounds.
    if got != expected:
        raise ValueError(f"{name} must have {expected} elements along its last axis, got {got}")
    return 0


@boundscheck(False)
@wraparound(False)
cdef np.ndarray _c_string_rows(np.ndarray arr, Py_ssize_t row_len=0):
    # Copy a 1-D array of strings into a zero-filled (n, row_len) char buffer,
    # one null-terminated C string per row, so the CSPICE loops in the string
    # _v functions read straight from memory the buffer owns, with the GIL
    # released. This replaces np.char.encode plus a Python object per element,
    # which cost more than the CSPICE calls for fast routines, and made it easy
    # to hand CSPICE a char* into an already freed temporary.
    #
    # U arrays are converted from their UCS4 code points directly; a non-ASCII
    # character raises the same UnicodeEncodeError as encoding to ASCII would.
    # S arrays are copied as is. Object arrays of str/bytes are encoded per item.
    # row_len 0 sizes rows to fit the longest string; otherwise every string
    # must fit in row_len - 1 characters, else ValueError.
    if np.PyArray_NDIM(arr) != 1:
        raise ValueError(f"expected a 1-D array of strings, got {np.PyArray_NDIM(arr)}-D")
    cdef int typenum = np.PyArray_TYPE(arr)
    cdef Py_ssize_t i, j, width, n = arr.shape[0]
    cdef const char* src
    cdef const Py_UCS4* usrc
    cdef Py_UCS4 cp
    cdef unsigned char[:, ::1] dst
    cdef np.ndarray out
    cdef list items
    cdef object item
    cdef bytes bitem
    if typenum == np.NPY_OBJECT:
        items = []
        for item in arr:
            if isinstance(item, str):
                item = (<str> item).encode('ascii')
            elif not isinstance(item, bytes):
                raise TypeError(f"expected str or bytes, got {type(item).__name__}")
            items.append(item)
        width = max([len(<bytes> item) for item in items], default=0)
        if row_len == 0:
            row_len = width + 1
        out = np.zeros((n, row_len), dtype=np.uint8, order='C')
        dst = out
        for i in range(n):
            bitem = items[i]
            width = len(bitem)
            if width >= row_len:
                raise ValueError(f"String at index {i} is too long for max_len={row_len}")
            memcpy(&dst[i, 0], <const char*> bitem, width)
        return out
    elif typenum == np.NPY_UNICODE or typenum == np.NPY_STRING:
        # the UCS4 reads below need native byte order and aligned elements
        if not (np.PyArray_ISNOTSWAPPED(arr) and np.PyArray_ISALIGNED(arr)):
            arr = np.ascontiguousarray(arr, dtype=arr.dtype.newbyteorder('='))
        width = np.PyArray_ITEMSIZE(arr) // 4 if typenum == np.NPY_UNICODE else np.PyArray_ITEMSIZE(arr)
    else:
        raise TypeError(f"expected an array of str or bytes, got dtype {arr.dtype}")
    if row_len == 0:
        row_len = width + 1
    out = np.zeros((n, row_len), dtype=np.uint8, order='C')
    dst = out
    # arr may be any strided S or U array; memoryviews cannot type U arrays
    cdef Py_ssize_t stride = np.PyArray_STRIDE(arr, 0)
    cdef const char* data = <const char*> np.PyArray_DATA(arr)
    for i in range(n):
        src = data + i*stride
        if typenum == np.NPY_STRING:
            for j in range(width):
                if src[j] == 0:
                    break
                if j >= row_len - 1:
                    raise ValueError(f"String at index {i} is too long for max_len={row_len}")
                dst[i, j] = <unsigned char> src[j]
        else:
            usrc = <const Py_UCS4*> src
            for j in range(width):
                cp = usrc[j]
                if cp == 0:
                    break
                if cp > 127:
                    # raises the UnicodeEncodeError for the offending string
                    str(arr[i]).encode('ascii')
                if j >= row_len - 1:
                    raise ValueError(f"String at index {i} is too long for max_len={row_len}")
                dst[i, j] = <unsigned char> cp
    return out


cdef inline bint _is_space(unsigned char c) noexcept nogil:
    # the characters bytes.rstrip() strips
    return c == 32 or (9 <= c <= 13)


@boundscheck(False)
@wraparound(False)
cdef np.ndarray _c_string_rows_to_unicode(np.ndarray buf):
    # Convert the zero-filled (n, width) uint8 C-contiguous buffer a string _v
    # function had CSPICE write into to a U{width} array in one pass: each row
    # up to its null terminator, with trailing whitespace stripped as
    # np.char.rstrip did. A non-ASCII byte raises the same UnicodeDecodeError
    # the S to U cast did. Replaces view(S) -> np.char.rstrip -> astype(U),
    # which built two intermediate arrays.
    cdef Py_ssize_t i, j, ln, n = buf.shape[0], width = buf.shape[1]
    cdef const unsigned char[:, ::1] rows = buf
    cdef np.ndarray out = np.zeros(n, dtype=np.dtype(('U', width)))
    # memoryviews cannot type U arrays
    cdef Py_UCS4* dst = <Py_UCS4*> np.PyArray_DATA(out)
    for i in range(n):
        ln = 0
        while ln < width and rows[i, ln] != 0:
            ln += 1
        while ln > 0 and _is_space(rows[i, ln - 1]):
            ln -= 1
        for j in range(ln):
            if rows[i, j] > 127:
                (<bytes> (&rows[i, 0])[:ln]).decode('ascii')
            dst[i*width + j] = rows[i, j]
    return out


cdef np.ndarray _as_surface_list(object srflst):
    # Coerce a DSK surface ID list to a 1-D int32 array, which is what CSPICE
    # reads as SpiceInt on every platform. An empty list means all surfaces;
    # np.asarray([]) is float64, which the same_kind cast would reject.
    # NumPy always gives an array, even an empty one, a valid data pointer.
    cdef np.ndarray arr = np.asarray(srflst)
    if arr.size == 0:
        return np.zeros(0, dtype=np.int32)
    if arr.ndim != 1:
        raise ValueError(f"srflst must be a 1-D list of surface IDs, got {arr.ndim}-D")
    return arr.astype(np.int32, order='C', casting='same_kind', copy=False)


# ctypes lays out Structure fields with the platform C rules, the same as the
# CSPICE headers, so the ctypes structs in support_types can be handed to
# CSPICE in place; their sizes are checked against CSPICE's structs once, here
if (ctypes.sizeof(stypes.SpiceDLADescr) != sizeof(SpiceDLADescr)
        or ctypes.sizeof(stypes.SpiceDSKDescr) != sizeof(SpiceDSKDescr)
        or ctypes.sizeof(stypes.SpiceCell) != sizeof(SpiceCell)):
    raise ImportError("support_types struct sizes do not match CSPICE's SpiceDLADescr/SpiceDSKDescr/SpiceCell")


cdef void* _struct_ptr(object obj, object cls) except NULL:
    # Pointer to the struct inside a ctypes Structure (such as a SpiceDLADescr
    # from spiceypy.dlabfs, or a SpiceCell from spiceypy.cell_int), so CSPICE
    # reads or writes it in place. The exact class has the size checked above;
    # a subclass (such as Cell_Int) is accepted only if it adds no fields. The
    # pointer is valid while the caller holds obj.
    if type(obj) is not cls and not (isinstance(obj, cls) and ctypes.sizeof(obj) == ctypes.sizeof(cls)):
        raise TypeError(f"expected a {cls.__name__}, got {type(obj).__name__}")
    return <void*> <uintptr_t> ctypes.addressof(obj)


cdef inline char[:, ::1] make_char_array(np.ndarray input_array, int max_len):
    return _c_string_rows(input_array, max_len)


cdef inline char[:, ::1] make_tle_array(np.ndarray lines):
    # getelm_c has no row-count argument: it always reads exactly two lines of
    # TLELEN chars. make_char_array sizes its buffer from the input, so a pair
    # must be enforced here or CSPICE would read past the end of the buffer.
    cdef char[:, ::1] c_lines = make_char_array(lines, TLELEN)
    if c_lines.shape[0] != 2:
        raise ValueError(f"getelm requires exactly 2 TLE lines, got {c_lines.shape[0]}")
    return c_lines


@wraparound(False)
@boundscheck(False)
def cyice_found_exception_thrower(f):
    """
    Decorator for wrapping functions that use status codes
    """

    @functools.wraps(f)
    def wrapper(*args, **kwargs):
        cdef tuple py_res = f(*args, **kwargs)
        cdef object found
        cdef np.uint8_t c_found
        cdef np.uint8_t[::1] found_arr
        cdef Py_ssize_t n, last
        cdef bint all_true = True
        # first check if the config to see if shortcut can be run. TODO move config to cyice?
        if not config.catch_false_founds:
            return py_res
        else:
            n = PyTuple_GET_SIZE(py_res)
            last = n - 1
            # get the last value which is the
            found = py_res[last]
            # if we have a scalar boolean
            if PyBool_Check(<object>found):
                # cast to bint
                # and perform the bool test
                c_found = found
                if c_found == 0:
                    # if true raise the exception
                    raise NotFoundError(
                        "Spice returns not found for function: {}".format(f.__name__),
                        found=found,
                    )
            else:
                # else assume we have a numpy array, so cast it to np.uint8_t
                found_arr = found
                # compute if all true using cython optimized version
                all_true = _all(found_arr)
                # and perform the bool test
                if all_true < 1:
                    # if true raise exception
                    raise NotFoundError(
                        f"Spice returns not found in a series of calls for function: {f.__name__}",
                        found=found,
                    )
            # at this point we know all found flags were true, so get the length of the tuple
            # slice off the "found" flag
            if last == 1:
                # return single value unwrapped
                return py_res[0]
            else:
                # return the remaining elements
                return py_res[0:last]
    return wrapper


# A

@boundscheck(False)
@wraparound(False)
cpdef tuple[np.ndarray, float] azlcpo_s(
    const char * method,
    const char * target,
    double et,
    const char * abcorr,
    SpiceBoolean azccw,
    SpiceBoolean elplsz,
    obspos: Vector,
    const char * obsctr,
    const char * obsref
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.azlcpo`

    Return the azimuth/elevation coordinates of a specified target
    relative to an "observer," where the observer has constant
    position in a specified reference frame. The observer's position
    is provided by the calling program rather than by loaded SPK
    files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/azlcpo_c.html

    :param method: Method to obtain the surface normal vector.
    :param target: Name of target ephemeris object.
    :param et: Observation epoch in ephemeris seconds past J2000 TDB.
    :param abcorr: Aberration correction.
    :param azccw: Flag indicating how azimuth is measured.
    :param elplsz: Flag indicating how elevation is measured.
    :param obspos: Observer position relative to center of motion.
    :param obsctr: Center of motion of observer.
    :param obsref: Body fixed body centered frame of observer's center.
    :return: State of target with respect to observer, in azimuth/elevation coordinates. and One way light time between target and observer.
    """
    cdef const double[::1] c_obspos = _as_double_array(obspos, 1)
    _check_dim(c_obspos.shape[0], 3, "obspos")
    # allocate outputs
    cdef double c_lt = 0.0
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    azlcpo_c(
        method,
        target,
        et,
        abcorr,
        <SpiceBoolean> azccw, 
        <SpiceBoolean> elplsz, 
        &c_obspos[0],
        obsctr,
        obsref,
        &c_state[0],
        &c_lt
    )
    check_for_spice_error()
    return p_state, c_lt


@boundscheck(False)
@wraparound(False)
cpdef tuple[np.ndarray, np.ndarray] azlcpo_v(
    const char* method,
    const char* target,
    ets: Double_N,
    const char* abcorr,
    SpiceBoolean azccw,
    SpiceBoolean elplsz,
    obspos: Vector_N,
    const char* obsctr,
    const char* obsref
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.azlcpo`

    Return the azimuth/elevation coordinates of a specified target
    relative to an "observer," where the observer has constant
    position in a specified reference frame. The observer's position
    is provided by the calling program rather than by loaded SPK
    files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/azlcpo_c.html

    :param method: Method to obtain the surface normal vector.
    :param target: Name of target ephemeris object.
    :param ets: Observation epochs in ephemeris seconds past J2000 TDB.
    :param abcorr: Aberration correction.
    :param azccw: Flag indicating how azimuth is measured.
    :param elplsz: Flag indicating how elevation is measured.
    :param obspos: Observer positions relative to center of motion.
    :param obsctr: Center of motion of observer.
    :param obsref: Body fixed body centered frame of observer's center.
    :return: States of target with respect to observer, in azimuth/elevation coordinates. and One way light times between target and observer.
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef const np.double_t[:,::1] c_obspos = _as_double_array(obspos, 2)
    _check_dim(c_obspos.shape[1], 3, "obspos")
    cdef Py_ssize_t i, j, n, m = 0
    n = c_ets.shape[0]
    m = c_obspos.shape[0]
    cdef double c_et_r = 0.0
    cdef SpiceBoolean c_azccw  = <SpiceBoolean> azccw
    cdef SpiceBoolean c_elplsz = <SpiceBoolean> elplsz
    # allocate outputs
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_lts = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_lts = p_lts
    cdef np.ndarray[np.double_t, ndim=3, mode='c'] p_states = np.empty((n,m,6), dtype=np.double, order='C')
    cdef np.double_t[:,:,::1] c_states = p_states
    # make the call
    with nogil:
        for i in range(n):
            c_et_r = c_ets[i]
            for j in range(m):
                azlcpo_c(
                    method,
                    target,
                    c_et_r,
                    abcorr,
                    c_azccw, 
                    c_elplsz, 
                    &c_obspos[j,0],
                    obsctr,
                    obsref,
                    &c_states[i,j,0],
                    &c_lts[i,j]
                )
    check_for_spice_error()
    return p_states, p_lts


def azlcpo(
    method: str | np.str_,
    target: str | np.str_,
    et: float | double[::1],
    abcorr: str | np.str_,
    azccw: bool,
    elplsz: bool,
    obspos: double[::1] | double[:,::1],
    obsctr: str | np.str_,
    obsref: str | np.str_,
    ) -> tuple[np.ndarray, float] | tuple[np.ndarray, np.ndarray]:
    """
    Return the azimuth/elevation coordinates of a specified target
    relative to an "observer," where the observer has constant
    position in a specified reference frame. The observer's position
    is provided by the calling program rather than by loaded SPK
    files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/azlcpo_c.html

    :param method: Method to obtain the surface normal vector.
    :param target: Name of target ephemeris object.
    :param ets: Observation epochs in ephemeris seconds past J2000 TDB.
    :param abcorr: Aberration correction.
    :param azccw: Flag indicating how azimuth is measured.
    :param elplsz: Flag indicating how elevation is measured.
    :param obspos: Observer positions relative to center of motion.
    :param obsctr: Center of motion of observer.
    :param obsref: Body fixed body centered frame of observer's center.
    :return: States of target with respect to observer, in azimuth/elevation coordinates. and One way light times between target and observer.
    """
    if is_scalar(et):
        return azlcpo_s(method, target, et, abcorr, azccw, elplsz, obspos, obsctr, obsref)
    else:
        return azlcpo_v(method, target, et, abcorr, azccw, elplsz, obspos, obsctr, obsref)


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=1, mode='c'] azlrec_s(
    double inrange, 
    double az, 
    double el,
    SpiceBoolean azccw,
    SpiceBoolean elplsz
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.azlrec`

    Convert from range, azimuth and elevation of a point to
    rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/azlrec_c.html

    :param inrange: Distance of the point from the origin.
    :param az: Azimuth in radians.
    :param el: Elevation in radians.
    :param azccw: Flag indicating how azimuth is measured.
    :param elplsz: Flag indicating how elevation is measured.
    :return: Rectangular coordinates of a point.
    """
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_rec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_rec = p_rec
    azlrec_c(
        inrange, 
        az, 
        el, 
        <SpiceBoolean> azccw, 
        <SpiceBoolean> elplsz, 
        &c_rec[0],
    )
    return p_rec


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] azlrec_v(
    inrange: Double_N, 
    az: Double_N, 
    el: Double_N,
    SpiceBoolean azccw,
    SpiceBoolean elplsz
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.azlrec`

    Convert from range, azimuth and elevation of a point to
    rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/azlrec_c.html

    :param range: Distance of the point from the origin.
    :param az: Azimuth in radians.
    :param el: Elevation in radians.
    :param azccw: Flag indicating how azimuth is measured.
    :param elplsz: Flag indicating how elevation is measured.
    :return: Rectangular coordinates of a point.
    """
    cdef SpiceBoolean c_azccw  = <SpiceBoolean> azccw 
    cdef SpiceBoolean c_elplsz = <SpiceBoolean> elplsz
    cdef const np.double_t[::1] c_inrange = _as_double_array(inrange, 1)
    cdef Py_ssize_t i, n = c_inrange.shape[0]
    cdef const np.double_t[::1] c_az = _as_double_array(az, 1)
    cdef const np.double_t[::1] c_el = _as_double_array(el, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_rec = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_rec = p_rec
    # TODO fix strides lookups below
    _check_same_len(n, c_az.shape[0], "inrange", "az")
    _check_same_len(n, c_el.shape[0], "inrange", "el")
    with nogil:
        for i in range(n):
            azlrec_c(
                c_inrange[i], 
                c_az[i],
                c_el[i],
                c_azccw,
                c_elplsz, 
                &c_rec[i, 0]
            )
    return p_rec


def azlrec(
    inrange: float | double[:,::1],
    az: float | double[:,::1], 
    el: float | double[:,::1],  
    azccw: bool | SpiceBoolean, 
    elplsz: bool | SpiceBoolean
    ) -> Vector | Rectangular_N:
    """
    Convert from range, azimuth and elevation of a point to
    rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/azlrec_c.html

    :param inrange: Distance of the point from the origin.
    :param az: Azimuth in radians.
    :param el: Elevation in radians.
    :param azccw: Flag indicating how azimuth is measured.
    :param elplsz: Flag indicating how elevation is measured.
    :return: Rectangular coordinates of a point.
    """
    if is_scalar(inrange):
        return azlrec_s(inrange, az, el, azccw, elplsz)
    else:
        return azlrec_v(inrange, az, el, azccw, elplsz)


# B

def b1900() -> float:
    """
    Return the Julian Date corresponding to Besselian Date 1900.0.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/b1900_c.html

    :return: The Julian Date corresponding to Besselian Date 1900.0.
    """
    return b1900_c()


def b1950() -> float:
    """
    Return the Julian Date corresponding to Besselian Date 1950.0.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/b1950_c.html

    :return: The Julian Date corresponding to Besselian Date 1950.0.
    """
    return b1950_c()


@cyice_found_exception_thrower
def bodc2n_s(
    int code,
    int lenout = _default_len_out
    ) -> tuple[str, bool] | str:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.bodc2n`

    Translate the SPICE integer code of a body into a common name
    for that body.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/bodc2n_c.html

    :param code: Integer ID code to be translated into a name.
    :param lenout: Maximum length of output name.
    :return:
            A common name for the body identified by code,
            Found flag (possibly)
    """
    cdef SpiceInt c_code = code
    cdef SpiceInt c_lenout = lenout
    cdef SpiceBoolean c_found = SPICEFALSE
    # zero-filled and at least one byte, so the buffer is a valid, terminated
    # string even when bodc2n_c signals SPICE(STRINGTOOSHORT) for a lenout
    # below 2 and leaves it unwritten
    cdef char* c_name = <char*> calloc(max(c_lenout, 1), sizeof(char))
    if c_name == NULL:
        raise MemoryError("Unable to allocate memory for name string in bodc2n.")
    try:
        bodc2n_c(
            c_code,
            c_lenout,
            c_name,
            &c_found
        )
        check_for_spice_error()
        p_name = PyUnicode_DecodeUTF8(c_name, strlen(c_name), "replace")
        return p_name, PyBool_FromLong(c_found)
    finally:
        free(c_name)


@boundscheck(False)
@wraparound(False)
@cyice_found_exception_thrower
def bodc2n_v(
    codes: Int_N,
    int lenout = _default_len_out
    ) -> tuple[String_N, Found_N] | String_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.bodc2n`

    Translate the SPICE integer codes of bodies into common names
    for those bodies.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/bodc2n_c.html

    :param codes: Integer ID codes to be translated into names.
    :param lenout: Maximum length of output names.
    :return:
            Common names for the bodies identified by codes,
            Found flags (possibly)
    """
    cdef const SpiceInt[::1] c_codes = np.asarray(codes).astype(np.int32, order='C', casting='same_kind', copy=False)
    cdef Py_ssize_t i, n = c_codes.shape[0]
    cdef SpiceInt c_lenout = lenout
    # each row holds at least one byte so every row pointer stays in bounds,
    # even when bodc2n_c signals SPICE(STRINGTOOSHORT) for a lenout below 2
    cdef Py_ssize_t width = max(c_lenout, 1)
    # initialize output arrays
    cdef np.ndarray[np.uint8_t, ndim=2, mode='c'] p_names = np.zeros((n, width), dtype=np.uint8, order='C')
    cdef np.uint8_t[:, ::1] c_names = p_names
    # CSPICE writes a full SpiceBoolean per found flag, so the buffer must be int32
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_found = np.empty(n, dtype=np.int32, order='C')
    cdef np.int32_t[::1] c_found = p_found
    with nogil:
        for i in range(n):
            bodc2n_c(
                c_codes[i],
                c_lenout,
                <char*> &c_names[i, 0],
                <SpiceBoolean *> &c_found[i]
            )
    check_for_spice_error()
    # return values
    py_names = _c_string_rows_to_unicode(p_names)
    return py_names, p_found.astype(np.uint8)


def bodc2n(
    code: int | Int_N,
    lenout: int = _default_len_out
    ) -> tuple[str, bool] | str | tuple[String_N, Found_N] | String_N:
    """
    Translate the SPICE integer code of a body into a common name
    for that body.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/bodc2n_c.html

    :param code: Integer ID code(s) to be translated into a name.
    :param lenout: Maximum length of output name.
    :return:
            A common name for the body identified by code,
            Found flag(s) (possibly)
    """
    if is_scalar(code):
        return bodc2n_s(code, lenout)
    else:
        return bodc2n_v(code, lenout)


def bodfnd(
    int body,
    const char* item
    ) -> bool:
    """
    Determine whether values exist for some item for any body
    in the kernel pool.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/bodfnd_c.html

    :param body: ID code of body.
    :param item: Item to find ("RADII", "NUT_AMP_RA", etc.).
    :return: True if the item is in the kernel pool, and is False if it is not.
    """
    cdef SpiceInt c_body = body
    cdef SpiceBoolean c_found = bodfnd_c(
        c_body,
        item
    )
    check_for_spice_error()
    return PyBool_FromLong(c_found)


@cyice_found_exception_thrower
def bodn2c_s(
    const char* name
    ) -> tuple[int, bool] | int:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.bodn2c`

    Translate the name of a body or object to the corresponding SPICE
    integer ID code.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/bodn2c_c.html

    :param name: Body name to be translated into a SPICE ID code.
    :return:
            SPICE integer ID code for the named body,
            Found flag (possibly)
    """
    cdef SpiceInt c_code = 0
    cdef SpiceBoolean c_found = SPICEFALSE
    bodn2c_c(
        name,
        &c_code,
        &c_found
    )
    check_for_spice_error()
    return c_code, PyBool_FromLong(c_found)


@boundscheck(False)
@wraparound(False)
@cyice_found_exception_thrower
def bodn2c_v(
    np.ndarray names
    ) -> tuple[Int_N, Found_N] | Int_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.bodn2c`

    Translate the names of bodies or objects to the corresponding SPICE
    integer ID codes.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/bodn2c_c.html

    :param names: Body names to be translated into SPICE ID codes.
    :return:
            SPICE integer ID codes for the named bodies,
            Found flags (possibly)
    """
    if names.ndim != 1:
        raise ValueError(f'in bodn2c_v, names had ndim {names.ndim}, expected a 1-D array of strings')
    # initialize c variables
    cdef Py_ssize_t i, n = names.shape[0]
    # initialize output arrays
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_codes = np.empty(n, dtype=np.int32, order='C')
    cdef SpiceInt[::1] c_codes = p_codes
    # CSPICE writes a full SpiceBoolean per found flag, so the buffer must be int32
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_found = np.empty(n, dtype=np.int32, order='C')
    cdef np.int32_t[::1] c_found = p_found
    # one null-terminated row per string, owned by the buffer
    cdef const unsigned char[:, ::1] c_rows = _c_string_rows(names)
    with nogil:
        for i in range(n):
            bodn2c_c(
                <const char*> &c_rows[i, 0],
                &c_codes[i],
                <SpiceBoolean *> &c_found[i]
            )
    check_for_spice_error()
    return p_codes, p_found.astype(np.uint8)


def bodn2c(
    name: str | String_N
    ) -> tuple[int, bool] | int | tuple[Int_N, Found_N] | Int_N:
    """
    Translate the name of a body or object to the corresponding SPICE
    integer ID code.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/bodn2c_c.html

    :param name: Body name(s) to be translated into a SPICE ID code.
    :return:
            SPICE integer ID code for the named body,
            Found flag(s) (possibly)
    """
    s = scalar_string(name)
    if s is not None:
        return bodn2c_s(s)
    else:
        return bodn2c_v(name)


def bodvrd(
    const char* bodynm,
    const char* item,
    int maxn
    ) -> tuple[int, Double_N]:
    """
    Fetch from the kernel pool the double precision values
    of an item associated with a body.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/bodvrd_c.html

    :param bodynm: Body name.
    :param item:
                Item for which values are desired,
                ("RADII", "NUT_PREC_ANGLES", etc.)
    :param maxn: Maximum number of values that may be returned.
    :return: tuple of (dim, values), values holds the dim values returned
    """
    cdef SpiceInt c_maxn = maxn
    cdef SpiceInt c_dim = 0
    # at least one element, so the pointer handed to CSPICE is always valid;
    # bodvrd_c signals SPICE(ARRAYTOOSMALL) itself when maxn cannot hold the item
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_values = np.empty(max(c_maxn, 1), dtype=np.double, order='C')
    cdef np.double_t[::1] c_values = p_values
    bodvrd_c(
        bodynm,
        item,
        c_maxn,
        &c_dim,
        &c_values[0]
    )
    check_for_spice_error()
    return c_dim, p_values[:c_dim]


# C


@cyice_found_exception_thrower
def cidfrm_s(
    int cent,
    int lenout = _default_len_out
    ) -> tuple[int, str, bool] | tuple[int, str]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.cidfrm`

    Retrieve frame ID code and name to associate with a frame center.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cidfrm_c.html

    :param cent: An object to associate a frame with.
    :param lenout: Available space in output string frname.
    :return:
            Frame ID code,
            Name to associate with a frame center,
            Found flag (possibly)
    """
    cdef SpiceInt c_cent = cent
    cdef SpiceInt c_lenout = lenout
    cdef SpiceInt c_frcode = 0
    cdef SpiceBoolean c_found = SPICEFALSE
    # zero-filled and at least one byte, so the buffer is a valid, terminated
    # string even when cidfrm_c signals SPICE(STRINGTOOSHORT) for a lenout
    # below 2 and leaves it unwritten
    cdef char* c_frname = <char*> calloc(max(c_lenout, 1), sizeof(char))
    if c_frname == NULL:
        raise MemoryError("Unable to allocate memory for frame name string in cidfrm.")
    try:
        cidfrm_c(
            c_cent,
            c_lenout,
            &c_frcode,
            c_frname,
            &c_found
        )
        check_for_spice_error()
        p_frname = PyUnicode_DecodeUTF8(c_frname, strlen(c_frname), "replace")
        return c_frcode, p_frname, PyBool_FromLong(c_found)
    finally:
        free(c_frname)


@boundscheck(False)
@wraparound(False)
@cyice_found_exception_thrower
def cidfrm_v(
    cents: Int_N,
    int lenout = _default_len_out
    ) -> tuple[Int_N, String_N, Found_N] | tuple[Int_N, String_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.cidfrm`

    Retrieve frame ID codes and names to associate with frame centers.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cidfrm_c.html

    :param cents: Objects to associate frames with.
    :param lenout: Available space in each output frame name.
    :return:
            Frame ID codes,
            Names to associate with the frame centers,
            Found flags (possibly)
    """
    cdef const SpiceInt[::1] c_cents = np.asarray(cents).astype(np.int32, order='C', casting='same_kind', copy=False)
    cdef Py_ssize_t i, n = c_cents.shape[0]
    cdef SpiceInt c_lenout = lenout
    # each row holds at least one byte so every row pointer stays in bounds,
    # even when cidfrm_c signals SPICE(STRINGTOOSHORT) for a lenout below 2
    cdef Py_ssize_t width = max(c_lenout, 1)
    # initialize output arrays
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_frcodes = np.zeros(n, dtype=np.int32, order='C')
    cdef SpiceInt[::1] c_frcodes = p_frcodes
    cdef np.ndarray[np.uint8_t, ndim=2, mode='c'] p_frnames = np.zeros((n, width), dtype=np.uint8, order='C')
    cdef unsigned char[:, ::1] c_frnames = p_frnames
    # CSPICE writes a full SpiceBoolean per found flag, so the buffer must be int32
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_found = np.empty(n, dtype=np.int32, order='C')
    cdef np.int32_t[::1] c_found = p_found
    with nogil:
        for i in range(n):
            cidfrm_c(
                c_cents[i],
                c_lenout,
                &c_frcodes[i],
                <char*> &c_frnames[i, 0],
                <SpiceBoolean *> &c_found[i]
            )
    check_for_spice_error()
    return p_frcodes, _c_string_rows_to_unicode(p_frnames), p_found.astype(np.uint8)


def cidfrm(
    cent: int | Int_N,
    lenout: int = _default_len_out
    ) -> tuple[int, str, bool] | tuple[int, str] | tuple[Int_N, String_N, Found_N] | tuple[Int_N, String_N]:
    """
    Retrieve frame ID code and name to associate with a frame center.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cidfrm_c.html

    :param cent: An object (or objects) to associate a frame with.
    :param lenout: Available space in output string frname.
    :return:
            Frame ID code(s),
            Name(s) to associate with a frame center,
            Found flag(s) (possibly)
    """
    if is_scalar(cent):
        return cidfrm_s(cent, lenout)
    else:
        return cidfrm_v(cent, lenout)


def ckcov(
    const char* ck,
    int idcode,
    bint needav,
    const char* level,
    double tol,
    const char* timsys,
    cover: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Find the coverage window for a specified object in a specified CK file.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/ckcov_c.html

    :param ck: Name of CK file.
    :param idcode: ID code of object.
    :param needav: Flag indicating whether angular velocity is needed.
    :param level: Coverage level: (SEGMENT OR INTERVAL)
    :param tol: Tolerance in ticks.
    :param timsys: Time system used to represent coverage.
    :param cover: Window giving coverage for idcode; a new double cell of
        20000 elements if not given, else unioned with the new coverage.
    :return: coverage window for idcode
    """
    if cover is None:
        cover = stypes.SPICEDOUBLE_CELL(20000)
    cdef SpiceCell* c_cover = <SpiceCell*> _struct_ptr(cover, stypes.SpiceCell)
    cdef SpiceInt c_idcode = idcode
    cdef SpiceBoolean c_needav = SPICETRUE if needav else SPICEFALSE
    with nogil:
        ckcov_c(
            ck,
            c_idcode,
            c_needav,
            level,
            tol,
            timsys,
            c_cover
        )
    check_for_spice_error()
    return cover


@boundscheck(False)
@wraparound(False)
@cyice_found_exception_thrower
def ckgp_s(
    int inst,
    double sclkdp,
    double tol,
    const char* ref
    ) -> tuple[Matrix_3, float, bool] | tuple[Matrix_3, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.ckgp_s`
    
    Get pointing (attitude) for a specified spacecraft clock time.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/ckgp_c.html

    :param inst: NAIF ID of instrument, spacecraft, or structure.
    :param sclkdp: Encoded spacecraft clock time.
    :param tol: Time tolerance.
    :param ref: Reference frame.
    :return:
            C-matrix pointing data,
            Output encoded spacecraft clock time
            Found flag (possibly)
    """
    # initialize c variables
    cdef double c_clkout = 0.0
    cdef SpiceBoolean c_found = SPICEFALSE
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_cmat = np.empty((3, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_cmat = p_cmat
    # perform the call
    ckgp_c(
        inst,
        sclkdp,
        tol,
        ref,
        <SpiceDouble (*)[3]> &c_cmat[0, 0],
        &c_clkout,
        <SpiceBoolean *> &c_found
    )
    check_for_spice_error()

    return p_cmat, c_clkout, PyBool_FromLong(c_found)


@boundscheck(False)
@wraparound(False)
@cyice_found_exception_thrower
def ckgp_v(
    int inst,
    sclkdps: Double_N,
    double tol,
    const char* c_ref
    )-> tuple[Matrix_N, Double_N, Found_N] | tuple[Matrix_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.ckgp`

    Get pointing (attitude) for specified spacecraft clock times.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/ckgp_c.html

    :param inst: NAIF ID of instrument, spacecraft, or structure.
    :param sclkdps: Encoded spacecraft clock times.
    :param tol: Time tolerance.
    :param ref: Reference frame.
    :return:
            C-matrix pointing data,
            Output encoded spacecraft clock time
            Found flags (possibly)
    """
    # initialize c variables
    cdef const np.double_t[::1] c_sclkdps = _as_double_array(sclkdps, 1)
    cdef Py_ssize_t i, n = c_sclkdps.shape[0]
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=3, mode='c'] p_cmat   = np.empty((n, 3, 3), dtype=np.double, order='C')
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_clkout = np.empty(n, dtype=np.double, order='C')
    # CSPICE writes a full SpiceBoolean per found flag, so the buffer must be int32
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_found   = np.empty(n, dtype=np.int32, order='C')
    cdef np.double_t[:, :, ::1] c_cmat = p_cmat
    cdef np.double_t[::1] c_clkout   = p_clkout
    cdef np.int32_t[::1] c_found     = p_found
    # perform the call
    with nogil:
        for i in range(n):
            ckgp_c(
                inst,
                c_sclkdps[i],
                tol,
                c_ref,
                <SpiceDouble (*)[3]> &c_cmat[i, 0, 0],
                &c_clkout[i],
                <SpiceBoolean *> &c_found[i]
            )
    check_for_spice_error()

    return p_cmat, p_clkout, p_found.astype(np.uint8)


def ckgp(
    inst: int,
    sclkdp: float | float[::1],
    tol: float,
    ref: str | np.str_
    )-> tuple[Matrix_3, float, bool] | tuple[Matrix_3, float] | tuple[Matrix_N, Vector, Found_N] | tuple[Matrix_N, Vector_N]:
    """
    Get pointing (attitude) for specified spacecraft clock times.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/ckgp_c.html

    :param inst: NAIF ID of instrument, spacecraft, or structure.
    :param sclkdps: Encoded spacecraft clock times.
    :param tol: Time tolerance.
    :param ref: Reference frame.
    :return:
            C-matrix pointing data,
            Output encoded spacecraft clock time
            Found flag(s) (possibly)
    """
    if is_scalar(sclkdp):
        return ckgp_s(inst, sclkdp, tol, ref)
    else:
        return ckgp_v(inst, sclkdp, tol, ref)


@boundscheck(False)
@wraparound(False)
@cyice_found_exception_thrower
def ckgpav_s(
    int    inst,
    double sclkdp,
    double tol,
    const char* c_ref
    ) -> tuple[Matrix_3, Vector, float, bool] | tuple[Matrix_3, Vector, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.ckgpav`

    Get pointing (attitude) and angular velocity
    for a specified spacecraft clock time.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/ckgpav_c.html

    :param inst: NAIF ID of instrument, spacecraft, or structure.
    :param sclkdp: Encoded spacecraft clock time.
    :param tol: Time tolerance.
    :param ref: Reference frame.
    :return:
            C-matrix pointing data,
            Angular velocity vector,
            Output encoded spacecraft clock time.
    """
    # initialize c variables
    cdef int c_inst = inst
    cdef double c_sclkdp = sclkdp
    cdef double c_tol = tol
    cdef double c_clkout = 0.0
    cdef SpiceBoolean c_found = SPICEFALSE
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_cmat = np.empty((3, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_cmat = p_cmat
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_av   = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1]   c_av   = p_av
    # perform the call
    ckgpav_c(
        c_inst,
        c_sclkdp,
        c_tol,
        c_ref,
        <SpiceDouble (*)[3]> &c_cmat[0, 0],
        &c_av[0],
        &c_clkout,
        <SpiceBoolean *> &c_found
    )
    check_for_spice_error()

    return p_cmat, p_av, c_clkout, PyBool_FromLong(c_found)


@boundscheck(False)
@wraparound(False)
@cyice_found_exception_thrower
def ckgpav_v(
    int    inst,
    sclkdps: Double_N,
    double tol,
    const char* c_ref
    ) -> tuple[Matrix_N, Vector_N, Double_N, Found_N] | tuple[Matrix_N, Vector_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.ckgpav`

    Get pointing (attitude) and angular velocity
    for specified spacecraft clock times.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/ckgpav_c.html

    :param inst: NAIF ID of instrument, spacecraft, or structure.
    :param sclkdp: Encoded spacecraft clock times.
    :param tol: Time tolerance.
    :param ref: Reference frame.
    :return:
            C-matrix pointing data,
            Angular velocity vector,
            Output encoded spacecraft clock time.
    """
    # initialize c variables
    cdef int c_inst = inst
    cdef double c_tol = tol
    cdef const np.double_t[::1] c_sclkdps = _as_double_array(sclkdps, 1)
    cdef Py_ssize_t i, n = c_sclkdps.shape[0]
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=3, mode='c'] p_cmat = np.empty((n, 3, 3), dtype=np.double, order='C')
    cdef np.double_t[:, :, ::1] c_cmat = p_cmat
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_av   = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1]   c_av = p_av
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_clkout = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_clkout = p_clkout
    # CSPICE writes a full SpiceBoolean per found flag, so the buffer must be int32
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_found = np.empty(n, dtype=np.int32, order='C')
    cdef np.int32_t[::1] c_found = p_found
    # perform the call
    with nogil:
        for i in range(n):
            ckgpav_c(
                c_inst,
                c_sclkdps[i],
                c_tol,
                c_ref,
                <SpiceDouble (*)[3]> &c_cmat[i, 0, 0],
                &c_av[i, 0],
                &c_clkout[i],
                <SpiceBoolean *> &c_found[i]
            )
    check_for_spice_error()

    return p_cmat, p_av, p_clkout, p_found.astype(np.uint8)


def ckgpav(
    inst: int,
    sclkdp: float | float[::1],
    tol: float,
    ref: str | np.str_
    ) -> tuple[Matrix_3, Vector, float, bool] | tuple[Matrix_3, Vector, float] | tuple[Matrix_N, Vector_N, Double_N, Found_N] | tuple[Matrix_N, Vector_N, Double_N]:
    """
    Get pointing (attitude) and angular velocity
    for a specified spacecraft clock time.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/ckgpav_c.html

    :param inst: NAIF ID of instrument, spacecraft, or structure.
    :param sclkdp: Encoded spacecraft clock time.
    :param tol: Time tolerance.
    :param ref: Reference frame.
    :return:
            C-matrix pointing data,
            Angular velocity vector,
            Output encoded spacecraft clock time.
    """
    if is_scalar(sclkdp):
        return ckgpav_s(inst, sclkdp, tol, ref)
    else:
        return ckgpav_v(inst, sclkdp, tol, ref)


def ckobj(
    const char* ck,
    out_cell: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Find the set of ID codes of all objects in a specified CK file.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/ckobj_c.html

    :param ck: Name of CK file.
    :param out_cell: Set of ID codes of objects in the file; a new int cell
        of 1000 elements if not given, else the codes are added to it.
    :return: Set of ID codes of objects in the file.
    """
    if out_cell is None:
        out_cell = stypes.SPICEINT_CELL(1000)
    cdef SpiceCell* c_ids = <SpiceCell*> _struct_ptr(out_cell, stypes.SpiceCell)
    with nogil:
        ckobj_c(ck, c_ids)
    check_for_spice_error()
    return out_cell


def clight() -> float:
    """
    Return the speed of light in a vacuum (IAU official value, in km/sec).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/clight_c.html

    :return: The function returns the speed of light in vacuum (km/sec).
    """
    return clight_c()


@cyice_found_exception_thrower
def cnmfrm_s(
    const char* cname,
    int lenout = _default_len_out
    ) -> tuple[int, str, bool] | tuple[int, str]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.cnmfrm`

    Retrieve frame ID code and name to associate with an object.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cnmfrm_c.html

    :param cname: Name of the object to find a frame for.
    :param lenout: Maximum length available for frame name.
    :return:
            The ID code of the frame associated with cname,
            The name of the frame with ID frcode,
            Found flag (possibly)
    """
    cdef SpiceInt c_lenout = lenout
    cdef SpiceInt c_frcode = 0
    cdef SpiceBoolean c_found = SPICEFALSE
    # zero-filled and at least one byte, so the buffer is a valid, terminated
    # string even when cnmfrm_c signals SPICE(STRINGTOOSHORT) for a lenout
    # below 2 and leaves it unwritten
    cdef char* c_frname = <char*> calloc(max(c_lenout, 1), sizeof(char))
    if c_frname == NULL:
        raise MemoryError("Unable to allocate memory for frame name string in cnmfrm.")
    try:
        cnmfrm_c(
            cname,
            c_lenout,
            &c_frcode,
            c_frname,
            &c_found
        )
        check_for_spice_error()
        p_frname = PyUnicode_DecodeUTF8(c_frname, strlen(c_frname), "replace")
        return c_frcode, p_frname, PyBool_FromLong(c_found)
    finally:
        free(c_frname)


@boundscheck(False)
@wraparound(False)
@cyice_found_exception_thrower
def cnmfrm_v(
    np.ndarray cnames,
    int lenout = _default_len_out
    ) -> tuple[Int_N, String_N, Found_N] | tuple[Int_N, String_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.cnmfrm`

    Retrieve frame ID codes and names to associate with objects.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cnmfrm_c.html

    :param cnames: Names of the objects to find frames for.
    :param lenout: Maximum length available for each frame name.
    :return:
            The ID codes of the frames associated with cnames,
            The names of those frames,
            Found flags (possibly)
    """
    if cnames.ndim != 1:
        raise ValueError(f'in cnmfrm_v, cnames had ndim {cnames.ndim}, expected a 1-D array of strings')
    cdef Py_ssize_t i, n = cnames.shape[0]
    cdef SpiceInt c_lenout = lenout
    # each row holds at least one byte so every row pointer stays in bounds,
    # even when cnmfrm_c signals SPICE(STRINGTOOSHORT) for a lenout below 2
    cdef Py_ssize_t width = max(c_lenout, 1)
    # one null-terminated row per input string, owned by the buffer
    cdef const unsigned char[:, ::1] c_rows = _c_string_rows(cnames)
    # initialize output arrays
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_frcodes = np.zeros(n, dtype=np.int32, order='C')
    cdef SpiceInt[::1] c_frcodes = p_frcodes
    cdef np.ndarray[np.uint8_t, ndim=2, mode='c'] p_frnames = np.zeros((n, width), dtype=np.uint8, order='C')
    cdef unsigned char[:, ::1] c_frnames = p_frnames
    # CSPICE writes a full SpiceBoolean per found flag, so the buffer must be int32
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_found = np.empty(n, dtype=np.int32, order='C')
    cdef np.int32_t[::1] c_found = p_found
    with nogil:
        for i in range(n):
            cnmfrm_c(
                <const char*> &c_rows[i, 0],
                c_lenout,
                &c_frcodes[i],
                <char*> &c_frnames[i, 0],
                <SpiceBoolean *> &c_found[i]
            )
    check_for_spice_error()
    return p_frcodes, _c_string_rows_to_unicode(p_frnames), p_found.astype(np.uint8)


def cnmfrm(
    cname: str | String_N,
    lenout: int = _default_len_out
    ) -> tuple[int, str, bool] | tuple[int, str] | tuple[Int_N, String_N, Found_N] | tuple[Int_N, String_N]:
    """
    Retrieve frame ID code and name to associate with an object.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cnmfrm_c.html

    :param cname: Name(s) of the object(s) to find a frame for.
    :param lenout: Maximum length available for frame name.
    :return:
            The ID code(s) of the frame associated with cname,
            The name(s) of the frame with ID frcode,
            Found flag(s) (possibly)
    """
    s = scalar_string(cname)
    if s is not None:
        return cnmfrm_s(s, lenout)
    else:
        return cnmfrm_v(cname, lenout)


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=1, mode='c'] conics_s(
    elts: Double_8,
    double et,
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.conics`

    Determine the state (position, velocity) of an orbiting body
    from a set of elliptic, hyperbolic, or parabolic orbital
    elements.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/conics_c.html

    :param elts: Conic elements, units are km, rad, rad/sec, km**3/sec**2.
    :param et: Input time in ephemeris seconds J2000.
    :return: State of orbiting body at et (x, y, z, dx/dt, dy/dt, dz/dt).
    """
    cdef const np.double_t[::1] c_elts = _as_double_array(elts, 1)
    _check_dim(c_elts.shape[0], 8, "elts")
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    conics_c(
        &c_elts[0],
        et,
        &c_state[0],
    )
    check_for_spice_error()
    return p_state


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] conics_v(
    elts: Double_N_8,
    ets: Double_N,
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.conics`

    Determine the state (position, velocity) of an orbiting body
    from a set of elliptic, hyperbolic, or parabolic orbital
    elements.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/conics_c.html

    :param elts: Conic elements, units are km, rad, rad/sec, km**3/sec**2. 1 per et
    :param ets: Input times in ephemeris seconds J2000.
    :return: State of orbiting body at et (x, y, z, dx/dt, dy/dt, dz/dt).
    """
    cdef const np.double_t[:,::1] c_elts = _as_double_array(elts, 2)
    _check_dim(c_elts.shape[1], 8, "elts")
    cdef Py_ssize_t i, n = c_elts.shape[0]
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_states = np.empty((n,6), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_states = p_states
    # main loop
    _check_same_len(n, c_ets.shape[0], "elts", "ets")
    with nogil:
        for i in range(n):
            conics_c(
                &c_elts[i,0],
                c_ets[i],
                &c_states[i,0],
            )
    check_for_spice_error()
    return p_states


def conics(
    elts: double[::1] | double[:,::1],
    et: float | double[::1],
    )-> State | State_N:
    """
    Determine the state (position, velocity) of an orbiting body
    from a set of elliptic, hyperbolic, or parabolic orbital
    elements.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/conics_c.html

    :param elts: Conic elements, units are km, rad, rad/sec, km**3/sec**2.
    :param et: Input time in ephemeris seconds J2000.
    :return: State of orbiting body at et (x, y, z, dx/dt, dy/dt, dz/dt).
    """
    if is_scalar(et):
        return conics_s(elts, et)
    else:
        return conics_v(elts, et)


def convrt_s(
    double x,
    const char* inunit,
    const char* outunit
    )-> float:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.convrt`

    Take a measurement X, the units associated with
    X, and units to which X should be converted; return Y
    the value of the measurement in the output units.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/convrt_c.html

    :param x: Number representing a measurement in some units.
    :param inunit: The units in which x is measured.
    :param outunit: Desired units for the measurement.
    :return: The measurment in the desired units.
    """
    cdef double c_x = x
    cdef double c_out = 0.0
    cdef const char* c_inunit = inunit
    cdef const char* c_outunit = outunit
    convrt_c(
        c_x,
        c_inunit,
        c_outunit,
        &c_out
    )
    check_for_spice_error()
    return c_out


@boundscheck(False)
@wraparound(False)
def convrt_v(
    x: Double_N,
    const char* inunit,
    const char* outunit
    ) -> Double_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.convrt`

    Take measurements X, the units associated with each
    X, and units to which each X should be converted; return Y
    the values of the measurements in the output units.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/convrt_c.html

    :param x: Numbers representing a measurement in some units.
    :param inunit: The units in which x is measured.
    :param outunit: Desired units for the measurement.
    :return: The measurment in the desired units.
    """
    cdef const np.double_t[::1] c_x = _as_double_array(x, 1)
    cdef Py_ssize_t i, n = c_x.shape[0]
    cdef const char* c_inunit = inunit
    cdef const char* c_outunit = outunit
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_outs = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_outs = p_outs
    # main loop
    with nogil:
        for i in range(n):
            convrt_c(
                c_x[i],
                c_inunit,
                c_outunit,
                &c_outs[i]
            )
    check_for_spice_error()
    return p_outs


def convrt(
    x: float | float[::1],
    inunit:  str | np.str_,
    outunit: str | np.str_
    )-> float | Double_N:
    """
    Take a measurement X, the units associated with
    X, and units to which X should be converted; return Y
    the value of the measurement in the output units.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/convrt_c.html

    :param x: Number representing a measurement in some units.
    :param inunit: The units in which x is measured.
    :param outunit: Desired units for the measurement.
    :return: The measurment in the desired units.
    """
    if is_scalar(x):
        return convrt_s(x, inunit, outunit)
    else:
        return convrt_v(x, inunit, outunit)


cpdef tuple[double, double, double] cyllat_s(
    r: float, 
    clon: float, 
    z: float
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.cyllat`

    Convert from cylindrical to latitudinal coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cyllat_c.html

    :param r: Distance of point from z axis.
    :param clon: Cylindrical angle of point from XZ plane (radians).
    :param z: Height of point above XY plane.
    :return: Distance, Longitude (radians), and Latitude of point (radians).
    """
    cdef double radius = 0.0
    cdef double lon    = 0.0
    cdef double lat    = 0.0
    cyllat_c(
        r, 
        clon,
        z,
        &radius, 
        &lon, 
        &lat, 
    )
    return radius, lon, lat


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] cyllat_v(
    r: Double_N, 
    clon: Double_N, 
    z: Double_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.cyllat`

    Convert from cylindrical to latitudinal coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cyllat_c.html

    :param r: Distance of point from z axis.
    :param clon: Cylindrical angle of point from XZ plane (radians).
    :param z: Height of point above XY plane.
    :return: Distance, Longitude (radians), and Latitude of point (radians).
    """
    cdef const np.double_t[::1] c_r = _as_double_array(r, 1)
    cdef Py_ssize_t i, n = c_r.shape[0]
    cdef const np.double_t[::1] c_clon = _as_double_array(clon, 1)
    cdef const np.double_t[::1] c_z = _as_double_array(z, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_lat = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_lat = p_lat
    # TODO fix strides lookups below
    _check_same_len(n, c_clon.shape[0], "r", "clon")
    _check_same_len(n, c_z.shape[0], "r", "z")
    with nogil:
        for i in range(n):
            cyllat_c(
                c_r[i], 
                c_clon[i], 
                c_z[i], 
                <SpiceDouble *> &c_lat[i,0], 
                <SpiceDouble *> &c_lat[i,1],
                <SpiceDouble *> &c_lat[i,2]
            )
    return p_lat


def cyllat(
    r: float | double[::1], 
    clon: float | double[::1], 
    z: float | double[::1]
    ) -> tuple[float, float, float] | Vector_N:
    """
    Convert from cylindrical to latitudinal coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cyllat_c.html

    :param r: Distance of point from z axis.
    :param clon: Cylindrical angle of point from XZ plane (radians).
    :param z: Height of point above XY plane.
    :return: Distance, Longitude (radians), and Latitude of point (radians).
    """
    if is_scalar(r):
        return cyllat_s(r, clon, z)
    else:
        return cyllat_v(r, clon, z)


cpdef np.ndarray[np.double_t, ndim=1, mode='c'] cylrec_s(
    r: float, 
    lon: float, 
    z: float
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.cylrec`

    Convert from cylindrical to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cylrec_c.html

    :param r: Distance of a point from z axis.
    :param lon: Angle (radians) of a point from xZ plane.
    :param z: Height of a point above xY plane.
    :return: Rectangular coordinates of the point.
    """
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_rec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_rec = p_rec
    cylrec_c(
        r, 
        lon, 
        z, 
        &c_rec[0],
    )
    return p_rec


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] cylrec_v(
    r: Double_N, 
    lon: Double_N, 
    z: Double_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.cylrec`

    Convert from cylindrical to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cylrec_c.html

    :param r: Distance of a point from z axis.
    :param lon: Angle (radians) of a point from xZ plane.
    :param z: Height of a point above xY plane.
    :return: Rectangular coordinates of the point.
    """
    cdef const np.double_t[::1] c_r = _as_double_array(r, 1)
    cdef Py_ssize_t i, n = c_r.shape[0]
    cdef const np.double_t[::1] c_lon = _as_double_array(lon, 1)
    cdef const np.double_t[::1] c_z   = _as_double_array(z, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_rec = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_rec = p_rec
    # TODO fix strides lookups below
    _check_same_len(n, c_lon.shape[0], "r", "lon")
    _check_same_len(n, c_z.shape[0], "r", "z")
    with nogil:
        for i in range(n):
            cylrec_c(
                c_r[i], 
                c_lon[i], 
                c_z[i], 
                &c_rec[i, 0]
            )
    return p_rec


def cylrec(
    r: float | double[::1], 
    lon: float | double[::1], 
    z: float | double[::1]
    ) -> Vector | Vector_N:
    """
    Convert from cylindrical to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cylrec_c.html

    :param r: Distance of a point from z axis.
    :param lon: Angle (radians) of a point from xZ plane.
    :param z: Height of a point above xY plane.
    :return: Rectangular coordinates of the point.
    """
    if is_scalar(r):
        return cylrec_s(r, lon, z)
    else:
        return cylrec_v(r, lon, z)


cpdef tuple[double, double, double] cylsph_s(
    r: float, 
    clon: float, 
    z: float
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.cylsph`

    Convert from cylindrical to spherical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cylsph_c.html

    :param r: Rectangular coordinates of the point.
    :param lonc: Angle (radians) of point from XZ plane.
    :param z: Height of point above XY plane.
    :return:
            Distance of point from origin,
            Polar angle (co-latitude in radians) of point,
            Azimuthal angle (longitude) of point (radians).
    """
    cdef double radius = 0.0
    cdef double colat  = 0.0
    cdef double slon   = 0.0
    cylsph_c(
        r, 
        clon,
        z,
        &radius, 
        &colat, 
        &slon, 
    )
    return radius, colat, slon


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] cylsph_v(
    r: Double_N, 
    clon: Double_N, 
    z: Double_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.cylsph`

    Convert from cylindrical to spherical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cylsph_c.html

    :param r: Rectangular coordinates of the point.
    :param lonc: Angle (radians) of point from XZ plane.
    :param z: Height of point above XY plane.
    :return:
            Distance of point from origin,
            Polar angle (co-latitude in radians) of point,
            Azimuthal angle (longitude) of point (radians).
    """
    cdef const np.double_t[::1] c_r = _as_double_array(r, 1)
    cdef Py_ssize_t i, n = c_r.shape[0]
    cdef const np.double_t[::1] c_clon = _as_double_array(clon, 1)
    cdef const np.double_t[::1] c_z = _as_double_array(z, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_sph = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_sph = p_sph
    # TODO fix strides lookups below
    _check_same_len(n, c_clon.shape[0], "r", "clon")
    _check_same_len(n, c_z.shape[0], "r", "z")
    with nogil:
        for i in range(n):
            cylsph_c(
                c_r[i], 
                c_clon[i], 
                c_z[i], 
                <SpiceDouble *> &c_sph[i,0], 
                <SpiceDouble *> &c_sph[i,1],
                <SpiceDouble *> &c_sph[i,2]
            )
    return p_sph


def cylsph(
    r: float | double[::1], 
    clon: float | double[::1], 
    z: float | double[::1]
    ) -> tuple[float, float, float] | Cylindrical_N:
    """
    Convert from cylindrical to spherical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/cylsph_c.html

    :param r: Rectangular coordinates of the point.
    :param lonc: Angle (radians) of point from XZ plane.
    :param z: Height of point above XY plane.
    :return:
            Distance of point from origin,
            Polar angle (co-latitude in radians) of point,
            Azimuthal angle (longitude) of point (radians).
    """
    if is_scalar(r):
        return cylsph_s(r, clon, z)
    else:
        return cylsph_v(r, clon, z)


# D


def deltet_s(
    double epoch,
    const char* eptype
    )-> float:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.deltet`

    Return the value of Delta ET (ET-UTC) for an input epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/deltet_c.html

    :param epoch: Input epoch (seconds past J2000).
    :param eptype: Type of input epoch ("UTC" or "ET").
    :return: Delta ET (ET-UTC) at input epoch.
    """
    cdef double c_epoch = epoch
    cdef double c_delta = 0.0
    cdef const char* c_eptype = eptype
    deltet_c(
        c_epoch,
        c_eptype,
        &c_delta
    )
    check_for_spice_error()
    return c_delta


# new rule: always use type name style if accepting arrays as input
@boundscheck(False)
@wraparound(False)
def deltet_v(
    epochs: Double_N,
    const char* eptype
    ) -> Double_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.deltet`

    Return the values of Delta ET (ET-UTC) for all input epochs.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/deltet_c.html

    :param epochs: Input epoch (seconds past J2000).
    :param eptype: Type of input epoch ("UTC" or "ET").
    :return: Delta ET (ET-UTC) at input epoch.
    """
    cdef const np.double_t[::1] c_epochs = _as_double_array(epochs, 1)
    cdef Py_ssize_t i, n = c_epochs.shape[0]
    cdef const char* c_eptype = eptype
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_deltas = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_deltas = p_deltas
    # perform the loop
    with nogil:
        for i in range(n):
            deltet_c(
                c_epochs[i],
                c_eptype,
                &c_deltas[i]
            )
    check_for_spice_error()

    return p_deltas


def deltet(
    epoch: float | float[::1],
    eptype: str | np.str_
    )-> float | Double_N:
    """
    Return the value of Delta ET (ET-UTC) for an input epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/deltet_c.html

    :param epoch: Input epoch (seconds past J2000).
    :param eptype: Type of input epoch ("UTC" or "ET").
    :return: Delta ET (ET-UTC) at input epoch.
    """
    if is_scalar(epoch):
        return deltet_s(epoch, eptype)
    else:
        return deltet_v(epoch, eptype)


def dpr() -> float:
    """
    Return the number of degrees per radian.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/dpr_c.html

    :return: The number of degrees per radian.
    """
    return dpr_c()


def dskobj(
    const char* dsk,
    bodids: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Find the set of body ID codes of all objects for which
    topographic data are provided in a specified DSK file.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/dskobj_c.html

    :param dsk: Name of DSK file.
    :param bodids: Set of ID codes of objects in the file; a new int cell of
        10000 elements if not given, else the codes are added to it.
    :return: Set of ID codes of objects in the file.
    """
    if bodids is None:
        bodids = stypes.SPICEINT_CELL(10000)
    cdef SpiceCell* c_bodids = <SpiceCell*> _struct_ptr(bodids, stypes.SpiceCell)
    with nogil:
        dskobj_c(dsk, c_bodids)
    check_for_spice_error()
    return bodids


@boundscheck(False)
@wraparound(False)
def dskp02(
    int handle,
    dladsc: stypes.SpiceDLADescr,
    int start,
    int room
    ) -> Int_N_3:
    """
    Fetch triangular plates from a type 2 DSK segment.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/dskp02_c.html

    :param handle: DSK file handle.
    :param dladsc: DLA descriptor.
    :param start: Start index.
    :param room: Amount of room in output array.
    :return: Array containing plates.
    """
    cdef const SpiceDLADescr* c_dladsc = <SpiceDLADescr*> _struct_ptr(dladsc, stypes.SpiceDLADescr)
    cdef SpiceInt c_handle = handle
    cdef SpiceInt c_start = start
    cdef SpiceInt c_room = room
    cdef SpiceInt c_n = 0
    # at least one row, so the pointer is valid when dskp02_c signals
    # SPICE(VALUEOUTOFRANGE) for a room below 1; it writes at most room plates
    cdef np.ndarray[np.int32_t, ndim=2, mode='c'] p_plates = np.zeros((max(c_room, 1), 3), dtype=np.int32, order='C')
    cdef SpiceInt[:, ::1] c_plates = p_plates
    with nogil:
        dskp02_c(
            c_handle,
            c_dladsc,
            c_start,
            c_room,
            &c_n,
            <SpiceInt (*)[3]> &c_plates[0, 0]
        )
    check_for_spice_error()
    return p_plates[:c_n]


def dsksrf(
    const char* dsk,
    int bodyid,
    srfids: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Find the set of surface ID codes for all surfaces associated with
    a given body in a specified DSK file.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/dsksrf_c.html

    :param dsk: Name of DSK file.
    :param bodyid: Integer body ID code.
    :param srfids: Set of ID codes of surfaces in the file; a new int cell of
        10000 elements if not given, else the codes are added to it.
    :return: Set of ID codes of surfaces in the file.
    """
    if srfids is None:
        srfids = stypes.SPICEINT_CELL(10000)
    cdef SpiceCell* c_srfids = <SpiceCell*> _struct_ptr(srfids, stypes.SpiceCell)
    cdef SpiceInt c_bodyid = bodyid
    with nogil:
        dsksrf_c(dsk, c_bodyid, c_srfids)
    check_for_spice_error()
    return srfids


@boundscheck(False)
@wraparound(False)
def dskv02(
    int handle,
    dladsc: stypes.SpiceDLADescr,
    int start,
    int room
    ) -> Vector_N:
    """
    Fetch vertices from a type 2 DSK segment.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/dskv02_c.html

    :param handle: DSK file handle.
    :param dladsc: DLA descriptor.
    :param start: Start index.
    :param room: Amount of room in output array.
    :return: Array containing vertices.
    """
    cdef const SpiceDLADescr* c_dladsc = <SpiceDLADescr*> _struct_ptr(dladsc, stypes.SpiceDLADescr)
    cdef SpiceInt c_handle = handle
    cdef SpiceInt c_start = start
    cdef SpiceInt c_room = room
    cdef SpiceInt c_n = 0
    # at least one row, so the pointer is valid when dskv02_c signals
    # SPICE(VALUEOUTOFRANGE) for a room below 1; it writes at most room vertices
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_vrtces = np.zeros((max(c_room, 1), 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_vrtces = p_vrtces
    with nogil:
        dskv02_c(
            c_handle,
            c_dladsc,
            c_start,
            c_room,
            &c_n,
            <SpiceDouble (*)[3]> &c_vrtces[0, 0]
        )
    check_for_spice_error()
    return p_vrtces[:c_n]


@boundscheck(False)
@wraparound(False)
@cyice_found_exception_thrower
def dskxsi(
    pri: bool,
    const char* target,
    srflst: Int_N,
    double et,
    const char* fixref,
    vertex: Vector,
    raydir: Vector
    ) -> tuple[Vector, int, stypes.SpiceDLADescr, stypes.SpiceDSKDescr, Double_N, Int_N, bool] | tuple[Vector, int, stypes.SpiceDLADescr, stypes.SpiceDSKDescr, Double_N, Int_N]:
    """
    Compute a ray-surface intercept using data provided by
    multiple loaded DSK segments. Return information about
    the source of the data defining the surface on which the
    intercept was found: DSK handle, DLA and DSK descriptors,
    and DSK data type-dependent parameters.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/dskxsi_c.html

    :param pri: Data prioritization flag.
    :param target: Target body name.
    :param srflst: Surface ID list.
    :param et: Epoch, expressed as seconds past J2000 TDB.
    :param fixref: Name of target body-fixed reference frame.
    :param vertex: Vertex of ray.
    :param raydir: Direction vector of ray.
    :return:
            Intercept point,
            Handle of segment contributing surface data,
            DLA descriptor of that segment,
            DSK descriptor of that segment,
            Double precision component of source info,
            Integer component of source info,
            Found flag (possibly)
    """
    cdef SpiceBoolean c_pri = SPICETRUE if pri else SPICEFALSE
    cdef np.ndarray p_srflst = _as_surface_list(srflst)
    cdef SpiceInt c_nsurf = p_srflst.shape[0]
    # srflst is often empty (all surfaces), which a memoryview cannot take an
    # element address of; NumPy's data pointer is valid even then
    cdef const SpiceInt* c_srflst = <const SpiceInt*> np.PyArray_DATA(p_srflst)
    cdef const np.double_t[::1] c_vertex = _as_double_array(vertex, 1)
    cdef const np.double_t[::1] c_raydir = _as_double_array(raydir, 1)
    _check_dim(c_vertex.shape[0], 3, "vertex")
    _check_dim(c_raydir.shape[0], 3, "raydir")
    # outputs; the dc and ic sizes come from SpiceDSK.h
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_xpt = np.zeros(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_xpt = p_xpt
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_dc = np.zeros(SPICE_DSKXSI_DCSIZE, dtype=np.double, order='C')
    cdef np.double_t[::1] c_dc = p_dc
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_ic = np.zeros(SPICE_DSKXSI_ICSIZE, dtype=np.int32, order='C')
    cdef SpiceInt[::1] c_ic = p_ic
    cdef SpiceInt c_handle = 0
    # CSPICE writes the descriptors straight into these ctypes objects
    p_dladsc = stypes.SpiceDLADescr()
    p_dskdsc = stypes.SpiceDSKDescr()
    cdef SpiceDLADescr* c_dladsc = <SpiceDLADescr*> _struct_ptr(p_dladsc, stypes.SpiceDLADescr)
    cdef SpiceDSKDescr* c_dskdsc = <SpiceDSKDescr*> _struct_ptr(p_dskdsc, stypes.SpiceDSKDescr)
    cdef SpiceBoolean c_found = SPICEFALSE
    with nogil:
        dskxsi_c(
            c_pri,
            target,
            c_nsurf,
            c_srflst,
            et,
            fixref,
            &c_vertex[0],
            &c_raydir[0],
            SPICE_DSKXSI_DCSIZE,
            SPICE_DSKXSI_ICSIZE,
            &c_xpt[0],
            &c_handle,
            c_dladsc,
            c_dskdsc,
            &c_dc[0],
            &c_ic[0],
            &c_found
        )
    check_for_spice_error()
    return (
        p_xpt,
        c_handle,
        p_dladsc,
        p_dskdsc,
        p_dc,
        p_ic,
        PyBool_FromLong(c_found),
    )


@boundscheck(False)
@wraparound(False)
def dskxv(
    pri: bool,
    const char* target,
    srflst: Int_N,
    double et,
    const char* fixref,
    vtxarr: Vector_N,
    dirarr: Vector_N
    ) -> tuple[Vector_N, Found_N]:
    """
    Compute ray-surface intercepts for a set of rays, using data
    provided by multiple loaded DSK segments.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/dskxv_c.html

    :param pri: Data prioritization flag.
    :param target: Target body name.
    :param srflst: Surface ID list.
    :param et: Epoch, expressed as seconds past J2000 TDB.
    :param fixref: Name of target body-fixed reference frame.
    :param vtxarr: Array of vertices of rays.
    :param dirarr: Array of direction vectors of rays.
    :return: Intercept point array and Found flag array.
    """
    cdef SpiceBoolean c_pri = SPICETRUE if pri else SPICEFALSE
    cdef np.ndarray p_srflst = _as_surface_list(srflst)
    cdef SpiceInt c_nsurf = p_srflst.shape[0]
    # srflst is often empty (all surfaces), which a memoryview cannot take an
    # element address of; NumPy's data pointer is valid even then
    cdef const SpiceInt* c_srflst = <const SpiceInt*> np.PyArray_DATA(p_srflst)
    cdef np.ndarray p_vtxarr = _as_double_array(vtxarr, 2)
    cdef np.ndarray p_dirarr = _as_double_array(dirarr, 2)
    _check_dim(p_vtxarr.shape[1], 3, "vtxarr")
    _check_dim(p_dirarr.shape[1], 3, "dirarr")
    cdef Py_ssize_t n = p_vtxarr.shape[0]
    _check_same_len(n, p_dirarr.shape[0], "vtxarr", "dirarr")
    cdef SpiceInt c_nrays = n
    # no rays is passed on for dskxv_c to signal SPICE(INVALIDCOUNT); a
    # memoryview cannot take an element address of an empty array
    cdef const void* c_vtxarr = np.PyArray_DATA(p_vtxarr)
    cdef const void* c_dirarr = np.PyArray_DATA(p_dirarr)
    # outputs hold at least one row, so the pointers are valid even when
    # dskxv_c signals SPICE(INVALIDCOUNT) for no rays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_xptarr = np.zeros((max(n, 1), 3), dtype=np.double, order='C')
    # CSPICE writes a full SpiceBoolean per found flag, so the buffer must be int32
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_fndarr = np.zeros(max(n, 1), dtype=np.int32, order='C')
    cdef np.double_t[:, ::1] c_xptarr = p_xptarr
    cdef np.int32_t[::1] c_fndarr = p_fndarr
    with nogil:
        dskxv_c(
            c_pri,
            target,
            c_nsurf,
            c_srflst,
            et,
            fixref,
            c_nrays,
            c_vtxarr,
            c_dirarr,
            <SpiceDouble (*)[3]> &c_xptarr[0, 0],
            <SpiceBoolean*> &c_fndarr[0]
        )
    check_for_spice_error()
    return p_xptarr[:n], p_fndarr[:n].astype(np.uint8)


def dskz02(
    int handle,
    dladsc: stypes.SpiceDLADescr
    ) -> tuple[int, int]:
    """
    Return plate model size parameters---plate count and
    vertex count---for a type 2 DSK segment.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/dskz02_c.html

    :param handle: DSK file handle.
    :param dladsc: DLA descriptor.
    :return: Number of vertices, Number of plates.
    """
    cdef const SpiceDLADescr* c_dladsc = <SpiceDLADescr*> _struct_ptr(dladsc, stypes.SpiceDLADescr)
    cdef SpiceInt c_handle = handle
    cdef SpiceInt c_nv = 0
    cdef SpiceInt c_np = 0
    dskz02_c(
        c_handle,
        c_dladsc,
        &c_nv,
        &c_np
    )
    check_for_spice_error()
    return c_nv, c_np


# E


def et2lst_s(
    double et,
    int body,
    double lon,
    const char* typein
    ) -> tuple[int, int, int, str, str]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.et2lst`

    Given an ephemeris epoch, compute the local solar time for
    an object on the surface of a body at a specified longitude.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/et2lst_c.html

    :param et: Epoch in seconds past J2000 epoch.
    :param body: ID-code of the body of interest.
    :param lon: Longitude of surface point (RADIANS).
    :param typein: Type of longitude "PLANETOCENTRIC", etc.
    :param timlen: Available room in output time string.
    :param ampmlen: Available room in output ampm string.
    :return:
            Local hour on a "24 hour" clock,
            Minutes past the hour,
            Seconds past the minute,
            String giving local time on 24 hour clock,
            String giving time on A.M. / P.M. scale.
    """
    cdef double c_et = et
    cdef int c_body = body
    cdef double c_lon = lon
    cdef SpiceInt c_hr = 0
    cdef SpiceInt c_mn = 0
    cdef SpiceInt c_sc = 0
    cdef char[TIMELEN] time
    cdef char[TIMELEN] ampm
    cdef const char* c_typein = typein
    et2lst_c(
        c_et,
        c_body,
        c_lon,
        c_typein,
        TIMELEN,
        TIMELEN,
        &c_hr,
        &c_mn,
        &c_sc,
        time,
        ampm
    )
    check_for_spice_error()
    p_time = PyUnicode_DecodeUTF8(time, strlen(time), "strict")
    p_ampm = PyUnicode_DecodeUTF8(ampm, strlen(ampm), "strict")
    return c_hr, c_mn, c_sc, p_time, p_ampm


@boundscheck(False)
@wraparound(False)
def et2lst_v(
    ets: Double_N,
    int body,
    double lon,
    const char* typein
    ) -> tuple[Int_N, Int_N, Int_N, String_N, String_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.et2lst`

    Given ephemeris epochs, compute the local solar time for
    an object on the surface of a body at a specified longitude.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/et2lst_c.html

    :param ets: Epochs in seconds past J2000 epoch.
    :param body: ID-code of the body of interest.
    :param lon: Longitude of surface point (RADIANS).
    :param typein: Type of longitude "PLANETOCENTRIC", etc.
    :param timlen: Available room in output time string.
    :param ampmlen: Available room in output ampm string.
    :return:
            Local hour on a "24 hour" clock,
            Minutes past the hour,
            Seconds past the minute,
            String giving local time on 24 hour clock,
            String giving time on A.M. / P.M. scale.
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef const char* c_typein = typein
    cdef int c_body = body
    cdef double c_lon = lon
    # initialize output arrays
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_hrs = np.empty(n, dtype=np.int32, order='C')
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_mns = np.empty(n, dtype=np.int32, order='C')
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_scs = np.empty(n, dtype=np.int32, order='C')
    cdef np.ndarray[np.uint8_t, ndim=2, mode='c'] p_times = np.zeros((n, TIMELEN), dtype=np.uint8, order='C')
    cdef np.ndarray[np.uint8_t, ndim=2, mode='c'] p_ampms = np.zeros((n, TIMELEN), dtype=np.uint8, order='C')
    cdef SpiceInt[::1] c_hrs = p_hrs
    cdef SpiceInt[::1] c_mns = p_mns
    cdef SpiceInt[::1] c_scs = p_scs
    cdef np.uint8_t[:, ::1] c_times = p_times
    cdef np.uint8_t[:, ::1] c_ampms = p_ampms
    cdef char* _c_times = <char*> &c_times[0, 0]
    cdef char* _c_ampms = <char*> &c_ampms[0, 0]
    # main loop
    with nogil:
        for i in range(n):
            et2lst_c(
                c_ets[i],
                c_body,
                c_lon,
                c_typein,
                TIMELEN,
                TIMELEN,
                &c_hrs[i],
                &c_mns[i],
                &c_scs[i],
                _c_times + i*TIMELEN,
                _c_ampms + i*TIMELEN
            )
    check_for_spice_error()
    # return values
    py_times = _c_string_rows_to_unicode(p_times)
    py_ampms = _c_string_rows_to_unicode(p_ampms)
    return p_hrs, p_mns, p_scs, py_times, py_ampms


def et2lst(
    et: float | float[::1],
    body: int,
    lon: float,
    typein: str | np.str_
    ) -> tuple[int, int, int, str, str] | tuple[Int_N, Int_N, Int_N, String_N, String_N]:
    """
    Given an ephemeris epoch, compute the local solar time for
    an object on the surface of a body at a specified longitude.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/et2lst_c.html

    :param et: Epoch in seconds past J2000 epoch.
    :param body: ID-code of the body of interest.
    :param lon: Longitude of surface point (RADIANS).
    :param typein: Type of longitude "PLANETOCENTRIC", etc.
    :param timlen: Available room in output time string.
    :param ampmlen: Available room in output ampm string.
    :return:
            Local hour on a "24 hour" clock,
            Minutes past the hour,
            Seconds past the minute,
            String giving local time on 24 hour clock,
            String giving time on A.M. / P.M. scale.
    """
    if is_scalar(et):
        return et2lst_s(et, body, lon, typein)
    else:
        return et2lst_v(et, body, lon, typein)


def et2utc_s(
    double et,
    const char* format_str,
    int prec
    ) -> str:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.et2utc`

    Convert an input time from ephemeris seconds past J2000
    to Calendar, Day-of-Year, or Julian Date format, UTC.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/et2utc_c.html

    :param et: Input epoch, given in ephemeris seconds past J2000.
    :param format_str: Format of output epoch.
    :param prec: Digits of precision in fractional seconds or days.
    :param lenout: The length of the output string plus 1.
    :return: Output time string in UTC
    """
    cdef double c_et = et
    cdef int c_prec = prec
    cdef char[TIMELEN] c_buffer
    cdef const char* c_format_str = format_str
    et2utc_c(
        c_et,
        c_format_str,
        c_prec,
        TIMELEN,
        &c_buffer[0]
    )
    check_for_spice_error()
    return PyUnicode_DecodeUTF8(c_buffer, strlen(c_buffer), "strict")


@boundscheck(False)
@wraparound(False)
def et2utc_v(
    ets: Double_N,
    const char* format_str,
    int prec
    ) -> String_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.et2utc`

    Convert an input time from ephemeris seconds past J2000
    to Calendar, Day-of-Year, or Julian Date format, UTC.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/et2utc_c.html

    :param ets: Input epochs, given in ephemeris seconds past J2000.
    :param format_str: Format of output epoch.
    :param prec: Digits of precision in fractional seconds or days.
    :param lenout: The length of the output string plus 1.
    :return: Output time string in UTC
    """
    cdef int c_prec = prec
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert the strings to pointers once
    cdef const char* c_format_str = format_str
    # initialize output arrays
    cdef np.ndarray[np.uint8_t, ndim=2, mode='c'] p_utcstr = np.zeros((n, TIMELEN), dtype=np.uint8, order='C')
    cdef np.uint8_t[:, ::1] c_utcstr = p_utcstr
    # main loop
    with nogil:
        for i in range(n):
            et2utc_c(
                c_ets[i],
                c_format_str,
                c_prec,
                TIMELEN,
                <char*> &c_utcstr[i, 0],
            )
    check_for_spice_error()
    # return values
    py_utcstr = _c_string_rows_to_unicode(p_utcstr)
    return py_utcstr


def et2utc(
    et: float | float[::1],
    format_str: str | np.str_,
    prec: int
    ) -> str | String_N:
    """
    Convert an input time from ephemeris seconds past J2000
    to Calendar, Day-of-Year, or Julian Date format, UTC.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/et2utc_c.html

    :param et: Input epoch, given in ephemeris seconds past J2000.
    :param format_str: Format of output epoch.
    :param prec: Digits of precision in fractional seconds or days.
    :param lenout: The length of the output string plus 1.
    :return: Output time string in UTC
    """
    if is_scalar(et):
        return et2utc_s(et, format_str, prec)
    else:
        return et2utc_v(et, format_str, prec)


def etcal_s(
    double et
    ) -> str:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.etcal`

    Convert from an ephemeris epoch measured in seconds past
    the epoch of J2000 to a calendar string format using a
    formal calendar free of leapseconds.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/etcal_c.html

    :param et: Ephemeris time measured in seconds past J2000 TDB.
    :return: A standard calendar representation of et.
    """
    cdef double c_et = et
    cdef char[TIMELEN] c_buffer
    etcal_c(
        c_et,
        TIMELEN,
        &c_buffer[0]
    )
    check_for_spice_error()
    # Convert the C char* to a Python string
    p_cal = PyUnicode_DecodeUTF8(c_buffer, strlen(c_buffer), "strict")
    return p_cal


@boundscheck(False)
@wraparound(False)
def etcal_v(
    ets: Double_N
    ) -> String_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.etcal`

    Convert from an ephemeris epoch measured in seconds past
    the epoch of J2000 to a calendar string format using a
    formal calendar free of leapseconds.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/etcal_c.html

    :param ets: Ephemeris times measured in seconds past J2000 TDB.
    :return: A standard calendar representation of et.
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # Allocate a 2D buffer of shape (n, TIMELEN) with dtype np.uint8; etcal_c
    # silently truncates output that does not fit (e.g. B.C. or 5 digit years)
    cdef np.ndarray[np.uint8_t, ndim=2, mode='c'] p_results = np.zeros((n, TIMELEN), dtype=np.uint8, order='C')
    cdef np.uint8_t[:, ::1] c_results = p_results
    with nogil:
        for i in range(n):
            etcal_c(
                c_ets[i],
                TIMELEN,
                <char*> &c_results[i, 0]
            )
    check_for_spice_error()
    # return values
    py_results = _c_string_rows_to_unicode(p_results)
    return py_results


def etcal(
    et: float | float[::1]
    ) -> str | String_N:
    """
    Convert from an ephemeris epoch measured in seconds past
    the epoch of J2000 to a calendar string format using a
    formal calendar free of leapseconds.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/etcal_c.html

    :param et: Ephemeris time measured in seconds past J2000 TDB.
    :return: A standard calendar representation of et.
    """
    if is_scalar(et):
        return etcal_s(et)
    else:
        return etcal_v(et)


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=1, mode='c'] evsgp4_s(
    double et,
    geophs: Double_8,
    elems: Double_10
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.evsgp4`

    Evaluate NORAD two-line element data for earth orbiting
    spacecraft. This evaluator uses algorithms as described
    in Vallado 2006

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/evsgp4_c.html

    :param et: Epoch in seconds past ephemeris epoch J2000.
    :param geophs: Geophysical constants
    :param elems: Two-line element data
    :return: Evaluated state
    """
    cdef const np.double_t[::1] c_geophs = _as_double_array(geophs, 1)
    _check_dim(c_geophs.shape[0], 8, "geophs")
    cdef const np.double_t[::1] c_elems  = _as_double_array(elems, 1)
    _check_dim(c_elems.shape[0], 10, "elems")
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    # call 
    evsgp4_c(
        et,
        &c_geophs[0],
        &c_elems[0],
        &c_state[0]
    )
    check_for_spice_error()
    # return state
    return p_state


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] evsgp4_v(
    ets: Double_N,
    geophs: Double_8,
    elems: Double_N_10
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.evsgp4`

    Evaluate NORAD two-line element data for earth orbiting
    spacecraft. This evaluator uses algorithms as described
    in Vallado 2006

    TODO does it make sense to assume 1 et per 1 geophs and 1 elems?

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/evsgp4_c.html

    :param ets: Epochs in seconds past ephemeris epoch J2000.
    :param geophs: Geophysical constants
    :param elems: Two-line element data
    :return: Evaluated state
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef const np.double_t[::1] c_geophs = _as_double_array(geophs, 1)
    _check_dim(c_geophs.shape[0], 8, "geophs")
    cdef const double* c_geophs_ptr = &c_geophs[0]
    cdef const np.double_t[:,::1] c_elems  = _as_double_array(elems, 2)
    _check_dim(c_elems.shape[1], 10, "elems")
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_states = np.empty((n,6), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_states = p_states
    # call 
    _check_same_len(n, c_elems.shape[0], "ets", "elems")
    with nogil:
        for i in range(n):
            evsgp4_c(
                c_ets[i],
                c_geophs_ptr,
                &c_elems[i, 0],
                &c_states[i, 0]
            )
    check_for_spice_error()
    # return states
    return p_states


def evsgp4(
    et: float | double[::1],
    geophs: double[::1],
    elems: double[::1] | double[:,::1],
    ):
    """
    Evaluate NORAD two-line element data for earth orbiting
    spacecraft. This evaluator uses algorithms as described
    in Vallado 2006

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/evsgp4_c.html

    :param et: Epoch in seconds past ephemeris epoch J2000.
    :param geophs: Geophysical constants
    :param elems: Two-line element data
    :return: Evaluated state
    """
    if is_scalar(et):
        return evsgp4_s(et, geophs, elems)
    else:
        return evsgp4_v(et, geophs, elems)

# F


cpdef SpiceBoolean failed() noexcept:
    """
    True if an error condition has been signalled via sigerr_c.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/failed_c.html

    :return: a boolean
    """
    return failed_c()


@boundscheck(False)
@wraparound(False)
def fovray_s(
    const char* inst,
    raydir: Vector,
    const char* rframe,
    const char* abcorr,
    const char* observer,
    double et
) -> bool:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.fovray`

    Determine if a specified ray is within the field-of-view (FOV) of a
    specified instrument at a given time.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/fovray_c.html

    :param inst: Name or ID code string of the instrument.
    :param raydir: Ray's direction vector.
    :param rframe: Reference frame of ray's direction vector.
    :param abcorr: Aberration correction flag.
    :param observer: Name or ID code string of the observer.
    :param et: Time of the observation (seconds past J2000).
    :return: Visibility flag
    """
    cdef const double[::1] c_raydir = _as_double_array(raydir, 1)
    _check_dim(c_raydir.shape[0], 3, "raydir")
    # initialize c variables
    cdef double c_et = et
    cdef SpiceBoolean c_visibl = SPICEFALSE
    # convert the strings to pointers once
    cdef const char* c_inst     = inst
    cdef const char* c_rframe   = rframe
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_observer = observer
    # perform the call
    fovray_c(
        c_inst,
        &c_raydir[0],
        c_rframe,
        c_abcorr,
        c_observer,
        &c_et,
        <SpiceBoolean *> &c_visibl
    )
    check_for_spice_error()
    # return
    return PyBool_FromLong(c_visibl)


@boundscheck(False)
@wraparound(False)
def fovray_v(
    const char* inst,
    raydir: Vector,
    const char* rframe,
    const char* abcorr,
    const char* observer,
    ets: Double_N
) -> BoolArray:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.fovray`

    Determine if a specified ray is within the field-of-view (FOV) of a
    specified instrument at a given time.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/fovray_c.html

    :param inst: Name or ID code string of the instrument.
    :param raydir: Ray's direction vector.
    :param rframe: Reference frame of ray's direction vector.
    :param abcorr: Aberration correction flag.
    :param observer: Name or ID code string of the observer.
    :param ets: Times of the observation (seconds past J2000).
    :return: Visibility flags
    """
    cdef const double[::1] c_raydir = _as_double_array(raydir, 1)
    _check_dim(c_raydir.shape[0], 3, "raydir")
    # initialize c variables
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert the strings to pointers once
    cdef const char* c_inst     = inst
    cdef const char* c_rframe   = rframe
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_observer = observer
    # initialize output arrays
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_visibl = np.empty(n, dtype=np.int32, order='C')
    cdef np.int32_t[::1] c_visibl = p_visibl
    # perform the call
    with nogil:
        for i in range(n):
            fovray_c(
                c_inst,
                &c_raydir[0],
                c_rframe,
                c_abcorr,
                c_observer,
                <SpiceDouble *> &c_ets[i],  # I got a warning converting const double * to SpiceDouble related to discard qualifiers without the cast here
                <SpiceBoolean *> &c_visibl[i]
            )
    check_for_spice_error()
    # return
    return p_visibl.astype(np.bool_)


def fovray(
    inst: str | np.str_,
    raydir: float[::1],
    rframe: str | np.str_,
    abcorr: str | np.str_,
    observer: str | np.str_,
    et: float | float[::1]
) -> bool | BoolArray:
    """
    Determine if a specified ray is within the field-of-view (FOV) of a
    specified instrument at a given time.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/fovray_c.html

    :param inst: Name or ID code string of the instrument.
    :param raydir: Ray's direction vector.
    :param rframe: Reference frame of ray's direction vector.
    :param abcorr: Aberration correction flag.
    :param observer: Name or ID code string of the observer.
    :param et: Time of the observation (seconds past J2000).
    :return: Visibility flag
    """
    if is_scalar(et):
        return fovray_s(inst, raydir, rframe, abcorr, observer, et)
    else:
        return fovray_v(inst, raydir, rframe, abcorr, observer, et)


def fovtrg_s(
    const char* inst,
    const char* target,
    const char* tshape,
    const char* tframe,
    const char* abcorr,
    const char* observer,
    double et
    ) -> bool:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.fovtrg`

    Determine if a specified ephemeris object is within the field-of-view (FOV)
    of a specified instrument at a given time.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/fovtrg_c.html

    :param inst: Name or ID code string of the instrument.
    :param target: Name or ID code string of the target.
    :param tshape: Type of shape model used for the target.
    :param tframe: Body-fixed, body-centered frame for target body.
    :param abcorr: Aberration correction flag.
    :param observer: Name or ID code string of the observer.
    :param et: Time of the observation (seconds past J2000).
    :return: Visibility flag
    """
    # initialize c variables
    cdef double c_et = et
    cdef SpiceBoolean c_visibl = SPICEFALSE
    # convert the strings to pointers once
    cdef const char* c_inst     = inst
    cdef const char* c_target   = target
    cdef const char* c_tshape   = tshape
    cdef const char* c_tframe   = tframe
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_observer = observer
    # perform the call
    fovtrg_c(
        c_inst,
        c_target,
        c_tshape,
        c_tframe,
        c_abcorr,
        c_observer,
        &c_et,
        <SpiceBoolean *> &c_visibl
    )
    check_for_spice_error()
    # return
    return PyBool_FromLong(c_visibl)


@boundscheck(False)
@wraparound(False)
def fovtrg_v(
    const char* inst,
    const char* target,
    const char* tshape,
    const char* tframe,
    const char* abcorr,
    const char* observer,
    const np.double_t[::1] ets
    ) -> BoolArray:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.fovtrg`

    Determine if a specified ephemeris object is within the field-of-view (FOV)
    of a specified instrument at a given time.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/fovtrg_c.html

    :param inst: Name or ID code string of the instrument.
    :param target: Name or ID code string of the target.
    :param tshape: Type of shape model used for the target.
    :param tframe: Body-fixed, body-centered frame for target body.
    :param abcorr: Aberration correction flag.
    :param observer: Name or ID code string of the observer.
    :param ets: Times of the observation (seconds past J2000).
    :return: Visibility flags
    """
    # initialize c variables
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert the strings to pointers once
    cdef const char* c_inst     = inst
    cdef const char* c_target   = target
    cdef const char* c_tshape   = tshape
    cdef const char* c_tframe   = tframe
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_observer = observer
    # initialize output arrays
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_visibl = np.empty(n, dtype=np.int32, order='C')
    cdef np.int32_t[::1] c_visibl = p_visibl
    # perform the call
    with nogil:
        for i in range(n):
            fovtrg_c(
                c_inst,
                c_target,
                c_tshape,
                c_tframe,
                c_abcorr,
                c_observer,
                <SpiceDouble *> &c_ets[i],  # I got a warning converting const double * to SpiceDouble related to discard qualifiers without the cast here
                <SpiceBoolean *> &c_visibl[i]
            )
    check_for_spice_error()
    # return
    return p_visibl.astype(np.bool_)


def fovtrg(
    inst:   str | np.str_,
    target: str | np.str_,
    tshape: str | np.str_,
    tframe: str | np.str_,
    abcorr: str | np.str_,
    observer: str | np.str_,
    et: float | float[::1]
    ) -> bool | BoolArray:
    """
    Determine if a specified ephemeris object is within the field-of-view (FOV)
    of a specified instrument at a given time.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/fovtrg_c.html

    :param inst: Name or ID code string of the instrument.
    :param target: Name or ID code string of the target.
    :param tshape: Type of shape model used for the target.
    :param tframe: Body-fixed, body-centered frame for target body.
    :param abcorr: Aberration correction flag.
    :param observer: Name or ID code string of the observer.
    :param et: Time of the observation (seconds past J2000).
    :return: Visibility flag
    """
    if is_scalar(et):
        return fovtrg_s(inst, target, tshape, tframe, abcorr, observer, et)
    else:
        return fovtrg_v(inst, target, tshape, tframe, abcorr, observer, et)


def furnsh(
    const char* path
    ) -> None:
    """
    Load one or more SPICE kernels into a program.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/furnsh_c.html

    :param path: one or more paths to kernels
    """
    cdef const char* c_path = path
    if c_path == NULL:
        raise UnicodeError("Failed to encode file path in furnsh")
    furnsh_c(c_path)
    check_for_spice_error()


# G

@cyice_found_exception_thrower
def gcpool(
    const char* name,
    int start,
    int room,
    int lenout = _default_len_out
    ) -> tuple[String_N, bool] | String_N:
    """
    Return the character value of a kernel variable from the kernel pool.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gcpool_c.html

    :param name: Name of the variable whose value is to be returned.
    :param start: Which component to start retrieving for name.
    :param room: The largest number of values to return.
    :param lenout: The length of the output string.
    :return:
            Values associated with name,
            Found flag (possibly)
    """
    cdef SpiceInt c_start = start
    cdef SpiceInt c_room = room
    cdef SpiceInt c_lenout = lenout
    cdef SpiceInt c_n = 0
    cdef SpiceBoolean c_found = SPICEFALSE
    # at least one row of at least one byte, so the pointer handed to CSPICE is
    # always valid; gcpool_c signals SPICE(BADARRAYSIZE) for a room below 1 and
    # SPICE(STRINGTOOSHORT) for a lenout below 2 without writing to cvals
    cdef Py_ssize_t rows = max(c_room, 1)
    cdef Py_ssize_t width = max(c_lenout, 1)
    # zero-filled, so every row is a terminated string
    cdef np.ndarray[np.uint8_t, ndim=2, mode='c'] p_cvals = np.zeros((rows, width), dtype=np.uint8, order='C')
    cdef np.uint8_t[:, ::1] c_cvals = p_cvals
    gcpool_c(
        name,
        c_start,
        c_room,
        c_lenout,
        &c_n,
        <void *> &c_cvals[0, 0],
        &c_found
    )
    check_for_spice_error()
    # return only the c_n rows CSPICE wrote
    py_cvals = _c_string_rows_to_unicode(p_cvals[:c_n])
    return py_cvals, PyBool_FromLong(c_found)


@cyice_found_exception_thrower
def gdpool(
    const char* name,
    int start,
    int room
    ) -> tuple[Double_N, bool] | Double_N:
    """
    Return the d.p. value of a kernel variable from the kernel pool.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gdpool_c.html

    :param name: Name of the variable whose value is to be returned.
    :param start: Which component to start retrieving for name.
    :param room: The largest number of values to return.
    :return:
            Values associated with name,
            Found flag (possibly)
    """
    cdef SpiceInt c_start = start
    cdef SpiceInt c_room = room
    cdef SpiceInt c_n = 0
    cdef SpiceBoolean c_found = SPICEFALSE
    # at least one element, so the pointer handed to CSPICE is always valid;
    # gdpool_c signals SPICE(BADARRAYSIZE) itself for a room below 1
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_values = np.empty(max(c_room, 1), dtype=np.double, order='C')
    cdef np.double_t[::1] c_values = p_values
    gdpool_c(
        name,
        c_start,
        c_room,
        &c_n,
        &c_values[0],
        &c_found
    )
    check_for_spice_error()
    return p_values[:c_n], PyBool_FromLong(c_found)


@boundscheck(False)
cpdef np.ndarray[np.double_t, ndim=1, mode='c'] georec_s(
    double lon,
    double lat,
    double alt,
    double re,
    double f,
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.georec`

    Convert geodetic coordinates to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/georec_c.html

    :param lon: Geodetic longitude of point (radians).
    :param lat: Geodetic latitude  of point (radians).
    :param alt: Altitude of point above the reference spheroid.
    :param re: Equatorial radius of the reference spheroid.
    :param f: Flattening coefficient.
    :return: Rectangular coordinates of point.
    """
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_rec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_rec = p_rec
    georec_c(
        lon,
        lat,
        alt,
        re,
        f,
        &c_rec[0]
    )
    check_for_spice_error()
    return p_rec


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] georec_v(
    lon: Double_N,
    lat: Double_N,
    alt: Double_N,
    double re,
    double f,
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.georec`

    Convert geodetic coordinates to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/georec_c.html

    :param lon: Geodetic longitude of point (radians).
    :param lat: Geodetic latitude  of point (radians).
    :param alt: Altitude of point above the reference spheroid.
    :param re: Equatorial radius of the reference spheroid.
    :param f: Flattening coefficient.
    :return: Rectangular coordinates of point.
    """
    cdef const np.double_t[::1] c_lon = _as_double_array(lon, 1)
    cdef Py_ssize_t i, n = c_lon.shape[0]
    cdef const np.double_t[::1] c_lat = _as_double_array(lat, 1)
    cdef const np.double_t[::1] c_alt = _as_double_array(alt, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_rec = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_rec = p_rec
    # TODO fix strides lookups below
    _check_same_len(n, c_lat.shape[0], "lon", "lat")
    _check_same_len(n, c_alt.shape[0], "lon", "alt")
    with nogil:
        for i in range(n):
            georec_c(
                c_lon[i],
                c_lat[i],
                c_alt[i],
                re,
                f,  
                &c_rec[i, 0]
            )
    check_for_spice_error()
    return p_rec


def georec(
    lon: float | double[::1],
    lat: float | double[::1],
    alt: float | double[::1],
    re: float,
    f: float
    ) -> Vector | Geodetic_N:
    """
    Convert geodetic coordinates to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/georec_c.html

    :param lon: Geodetic longitude of point (radians).
    :param lat: Geodetic latitude  of point (radians).
    :param alt: Altitude of point above the reference spheroid.
    :param re: Equatorial radius of the reference spheroid.
    :param f: Flattening coefficient.
    :return: Rectangular coordinates of point.
    """
    if is_scalar(lon):
        return georec_s(lon, lat, alt, re, f)
    else:
        return georec_v(lon, lat, alt, re, f)


cpdef tuple[float, np.ndarray] getelm_s(
    int frstyr,  
    np.ndarray lines
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.getelm`

    Given a the "lines" of a two-line element set, parse the
    lines and return the elements in units suitable for use
    in SPICE software.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/getelm_c.html

    :param frstyr: Year of earliest representable two-line elements.
    :param lines: A pair of "lines" containing two-line elements.
    :return:
            The epoch of the elements in seconds past J2000,
            The elements converted to SPICE units (see naif docs for units).
    """
    # allocate outputs
    cdef double c_epoch = 0.0
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_elems = np.empty(10, dtype=np.double, order='C')
    cdef np.double_t[::1] c_elems = p_elems
    # get the char memory view, validated to hold exactly one pair of lines
    cdef const char[:,::1] c_lines = make_tle_array(lines)
    cdef const char* c_lines_ptr = &c_lines[0,0]
    # now call getelm
    getelm_c(
        frstyr,
        TLELEN,
        c_lines_ptr,
        &c_epoch,
        &c_elems[0]
    )
    check_for_spice_error()
    return c_epoch, p_elems


@boundscheck(False)
@wraparound(False)
def getelm_v(
    frstyr,
    np.ndarray lines
    ) -> tuple[np.ndarray, np.ndarray]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.getelm`

    Given a the "lines" of a two-line element set, parse the
    lines and return the elements in units suitable for use
    in SPICE software.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/getelm_c.html

    :param frstyr: Year of earliest representable two-line elements.
    :param lines: An array of pairs of "lines" containing two-line elements, shape is (n_pairs, 2).
    :return:
            The epoch of the elements in seconds past J2000,
            The elements converted to SPICE units (see naif docs for units).
    """
    # allocate outputs
    cdef const SpiceInt[::1] c_frstyr = np.asarray(frstyr).astype(np.int32, order='C', casting='same_kind', copy=False)
    cdef Py_ssize_t i, n = c_frstyr.shape[0]
    _check_same_len(n, lines.shape[0], "frstyr", "lines")
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_epochs = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_epochs = p_epochs
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_elems = np.empty((n,10), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_elems = p_elems
    # get the char memory view
    cdef char[:,::1] c_lines 
    cdef char* c_lines_ptr 
    # now call getelm in loop
    for i in range(n):
        c_lines = make_tle_array(lines[i])
        c_lines_ptr = &c_lines[0, 0]
        getelm_c(
            c_frstyr[i],
            TLELEN,
            c_lines_ptr,
            &c_epochs[i],
            &c_elems[i, 0]
        )
    check_for_spice_error()
    return p_epochs, p_elems


def getelm(
    frstyr: int | int[::1],  
    lines: np.ndarray,
    )-> tuple[np.ndarray, np.ndarray]:
    """

    Given a the "lines" of a two-line element set, parse the
    lines and return the elements in units suitable for use
    in SPICE software.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/getelm_c.html

    :param frstyr: Year of earliest representable two-line elements.
    :param lines: A pair of "lines" (shape (2,)) when frstyr is a scalar,
                  or an array of pairs of "lines" (shape (n_pairs, 2)) when frstyr is an array.
    :return:
            The epoch of the elements in seconds past J2000,
            The elements converted to SPICE units (see naif docs for units).
    """
    if is_scalar(frstyr):
        return getelm_s(frstyr, lines)
    else:
        return getelm_v(frstyr, lines)


def getfov(
    int instid,
    int room,
    int shapelen = _default_len_out,
    int framelen = _default_len_out
    ) -> tuple[str, str, Vector, int, Vector_N]:
    """
    This routine returns the field-of-view (FOV) parameters for a
    specified instrument.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/getfov_c.html

    :param instid: NAIF ID of an instrument.
    :param room: Maximum number of vectors that can be returned.
    :param shapelen: Space available in the string shape.
    :param framelen: Space available in the string frame.
    :return:
            Instrument FOV shape,
            Name of the frame in which FOV vectors are defined,
            Boresight vector,
            Number of boundary vectors returned,
            FOV boundary vectors.
    """
    cdef SpiceInt c_instid = instid
    cdef SpiceInt c_room = room
    cdef SpiceInt c_shapelen = shapelen
    cdef SpiceInt c_framelen = framelen
    cdef SpiceInt c_n = 0
    # outputs hold at least one element (and the strings at least one byte),
    # so every pointer handed to CSPICE is valid; getfov_c signals
    # SPICE(STRINGTOOSHORT) for a length below 2 without writing, and
    # SPICE(BOUNDARYTOOBIG) before writing more than room vectors
    cdef unsigned char[::1] p_shape = np.zeros(max(c_shapelen, 1), dtype=np.uint8)
    cdef unsigned char[::1] p_frame = np.zeros(max(c_framelen, 1), dtype=np.uint8)
    cdef char* c_shape = <char*> &p_shape[0]
    cdef char* c_frame = <char*> &p_frame[0]
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_bsight = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_bsight = p_bsight
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_bounds = np.empty((max(c_room, 1), 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_bounds = p_bounds
    getfov_c(
        c_instid,
        c_room,
        c_shapelen,
        c_framelen,
        c_shape,
        c_frame,
        &c_bsight[0],
        &c_n,
        <SpiceDouble (*)[3]> &c_bounds[0, 0]
    )
    check_for_spice_error()
    return (
        PyUnicode_DecodeUTF8(c_shape, strlen(c_shape), "replace"),
        PyUnicode_DecodeUTF8(c_frame, strlen(c_frame), "replace"),
        p_bsight,
        c_n,
        p_bounds[:c_n],
    )


def getfvn(
    const char* inst,
    int room,
    int shapelen = _default_len_out,
    int framelen = _default_len_out
    ) -> tuple[str, str, Vector, int, Vector_N]:
    """
    Return the field-of-view (FOV) parameters for a specified
    instrument. The instrument is specified by name.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/getfvn_c.html

    :param inst: Name of an instrument.
    :param room: Maximum number of vectors that can be returned.
    :param shapelen: Space available in the string shape.
    :param framelen: Space available in the string frame.
    :return:
            Instrument FOV shape,
            Name of the frame in which FOV vectors are defined,
            Boresight vector,
            Number of boundary vectors returned,
            FOV boundary vectors.
    """
    cdef SpiceInt c_room = room
    cdef SpiceInt c_shapelen = shapelen
    cdef SpiceInt c_framelen = framelen
    cdef SpiceInt c_n = 0
    # outputs hold at least one element (and the strings at least one byte),
    # so every pointer handed to CSPICE is valid; getfvn_c signals
    # SPICE(STRINGTOOSHORT) for a length below 2 without writing, and
    # SPICE(BOUNDARYTOOBIG) before writing more than room vectors
    cdef unsigned char[::1] p_shape = np.zeros(max(c_shapelen, 1), dtype=np.uint8)
    cdef unsigned char[::1] p_frame = np.zeros(max(c_framelen, 1), dtype=np.uint8)
    cdef char* c_shape = <char*> &p_shape[0]
    cdef char* c_frame = <char*> &p_frame[0]
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_bsight = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_bsight = p_bsight
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_bounds = np.empty((max(c_room, 1), 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_bounds = p_bounds
    getfvn_c(
        inst,
        c_room,
        c_shapelen,
        c_framelen,
        c_shape,
        c_frame,
        &c_bsight[0],
        &c_n,
        <SpiceDouble (*)[3]> &c_bounds[0, 0]
    )
    check_for_spice_error()
    return (
        PyUnicode_DecodeUTF8(c_shape, strlen(c_shape), "replace"),
        PyUnicode_DecodeUTF8(c_frame, strlen(c_frame), "replace"),
        p_bsight,
        c_n,
        p_bounds[:c_n],
    )


cpdef str getmsg(
    const char* option,
    int lenout
    ):
    """
    Retrieve the current short error message,
    the explanation of the short error message, or the
    long error message.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/getmsg_c.html

    :param option: Indicates type of error message.
    :param lenout: Available space in the output string msg.
    :return: The error message to be retrieved.
    """
    cdef Py_ssize_t length = _default_len_out
    cdef const char* c_option = option
    cdef int c_lenout = lenout
    # getmsg_c needs room for one character plus the null terminator; with less
    # (or an empty option) it returns without writing to msg at all
    if c_lenout < 2:
        raise ValueError("lenout must be at least 2")
    # zero-filled so the buffer is always null-terminated, even when getmsg_c
    # leaves msg unwritten (e.g. an invalid or empty option)
    cdef char* c_msgstr = <char*> calloc(lenout, sizeof(char))
    if c_msgstr == NULL:
        raise MemoryError("Unable to allocate memory for traceback string in getmsg.")
    try:
        getmsg_c(
            c_option,
            c_lenout,
            c_msgstr
        )
        length = strlen(c_msgstr)
        p_msgstr = PyUnicode_DecodeUTF8(c_msgstr, length, "replace")
        return p_msgstr
    finally:
        free(c_msgstr)


def gfdist(
    const char* target,
    const char* abcorr,
    const char* obsrvr,
    const char* relate,
    double refval,
    double adjust,
    double step,
    int nintvls,
    cnfine: stypes.SpiceCell,
    result: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Return the time window over which a specified constraint on
    observer-target distance is met.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gfdist_c.html

    :param target: Name of the target body.
    :param abcorr: Aberration correction flag.
    :param obsrvr: Name of the observing body.
    :param relate: Relational operator.
    :param refval: Reference value in km.
    :param adjust: Adjustment value for absolute extrema searches in km.
    :param step: Step size used for locating extrema and roots in TDB seconds.
    :param nintvls: Workspace window interval count.
    :param cnfine: SPICE window to which the search is confined.
    :param result: Window of the times found; a new double cell of 2000
        elements if not given, else emptied and refilled.
    :return: Window of the times found.
    """
    if result is None:
        result = stypes.SPICEDOUBLE_CELL(2000)
    cdef SpiceCell* c_cnfine = <SpiceCell*> _struct_ptr(cnfine, stypes.SpiceCell)
    cdef SpiceCell* c_result = <SpiceCell*> _struct_ptr(result, stypes.SpiceCell)
    cdef SpiceInt c_nintvls = nintvls
    with nogil:
        gfdist_c(
            target,
            abcorr,
            obsrvr,
            relate,
            refval,
            adjust,
            step,
            c_nintvls,
            c_cnfine,
            c_result
        )
    check_for_spice_error()
    return result


@boundscheck(False)
@wraparound(False)
def gfilum(
    const char* method,
    const char* angtyp,
    const char* target,
    const char* illumn,
    const char* fixref,
    const char* abcorr,
    const char* obsrvr,
    spoint: Vector,
    const char* relate,
    double refval,
    double adjust,
    double step,
    int nintvls,
    cnfine: stypes.SpiceCell,
    result: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Return the time window over which a specified constraint on
    the observed phase, solar incidence, or emission angle at
    a specifed target body surface point is met.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gfilum_c.html

    :param method: Shape model used to represent the surface of the target body.
    :param angtyp: The type of illumination angle for which a search is to be performed.
    :param target: Name of a target body.
    :param illumn: Name of the illumination source.
    :param fixref: Name of the body-fixed, body-centered reference frame associated with the target body.
    :param abcorr: The aberration corrections to be applied.
    :param obsrvr: Name of an observing body.
    :param spoint: Body-fixed coordinates of a target surface point.
    :param relate: Relational operator used to define a constraint on a specified illumination angle.
    :param refval: Reference value used with 'relate' to define an equality or inequality to be satisfied by the specified illumination angle.
    :param adjust: Parameter used to modify searches for absolute extrema.
    :param step: Step size to be used in the search.
    :param nintvls: Number of intervals that can be accommodated by each of the dynamically allocated workspace windows used internally by this routine.
    :param cnfine: SPICE window to which the search is confined.
    :param result: Window of the times found; a new double cell of 2000
        elements if not given, else emptied and refilled.
    :return: Window of the times found.
    """
    if result is None:
        result = stypes.SPICEDOUBLE_CELL(2000)
    cdef SpiceCell* c_cnfine = <SpiceCell*> _struct_ptr(cnfine, stypes.SpiceCell)
    cdef SpiceCell* c_result = <SpiceCell*> _struct_ptr(result, stypes.SpiceCell)
    cdef const np.double_t[::1] c_spoint = _as_double_array(spoint, 1)
    _check_dim(c_spoint.shape[0], 3, "spoint")
    cdef SpiceInt c_nintvls = nintvls
    with nogil:
        gfilum_c(
            method,
            angtyp,
            target,
            illumn,
            fixref,
            abcorr,
            obsrvr,
            &c_spoint[0],
            relate,
            refval,
            adjust,
            step,
            c_nintvls,
            c_cnfine,
            c_result
        )
    check_for_spice_error()
    return result


def gfoclt(
    const char* occtyp,
    const char* front,
    const char* fshape,
    const char* fframe,
    const char* back,
    const char* bshape,
    const char* bframe,
    const char* abcorr,
    const char* obsrvr,
    double step,
    cnfine: stypes.SpiceCell,
    result: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Determine time intervals when an observer sees one target
    occulted by, or in transit across, another.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gfoclt_c.html

    :param occtyp: Type of occultation.
    :param front: Name of body occulting the other.
    :param fshape: Type of shape model used for front body.
    :param fframe: Body-fixed, body-centered frame for front body.
    :param back: Name of body occulted by the other.
    :param bshape: Type of shape model used for back body.
    :param bframe: Body-fixed, body-centered frame for back body.
    :param abcorr: Aberration correction flag.
    :param obsrvr: Name of the observing body.
    :param step: Step size in seconds for finding occultation events.
    :param cnfine: SPICE window to which the search is confined.
    :param result: Window of the times found; a new double cell of 2000
        elements if not given, else emptied and refilled.
    :return: Window of the times found.
    """
    if result is None:
        result = stypes.SPICEDOUBLE_CELL(2000)
    cdef SpiceCell* c_cnfine = <SpiceCell*> _struct_ptr(cnfine, stypes.SpiceCell)
    cdef SpiceCell* c_result = <SpiceCell*> _struct_ptr(result, stypes.SpiceCell)
    with nogil:
        gfoclt_c(
            occtyp,
            front,
            fshape,
            fframe,
            back,
            bshape,
            bframe,
            abcorr,
            obsrvr,
            step,
            c_cnfine,
            c_result
        )
    check_for_spice_error()
    return result


def gfpa(
    const char* target,
    const char* illmin,
    const char* abcorr,
    const char* obsrvr,
    const char* relate,
    double refval,
    double adjust,
    double step,
    int nintvls,
    cnfine: stypes.SpiceCell,
    result: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Determine time intervals for which a specified constraint
    on the phase angle between an illumination source, a target,
    and observer body centers is met.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gfpa_c.html

    :param target: Name of the target body.
    :param illmin: Name of the illuminating body.
    :param abcorr: Aberration correction flag.
    :param obsrvr: Name of the observing body.
    :param relate: Relational operator.
    :param refval: Reference value.
    :param adjust: Adjustment value for absolute extrema searches.
    :param step: Step size used for locating extrema and roots.
    :param nintvls: Workspace window interval count.
    :param cnfine: SPICE window to which the search is confined.
    :param result: Window of the times found; a new double cell of 2000
        elements if not given, else emptied and refilled.
    :return: Window of the times found.
    """
    if result is None:
        result = stypes.SPICEDOUBLE_CELL(2000)
    cdef SpiceCell* c_cnfine = <SpiceCell*> _struct_ptr(cnfine, stypes.SpiceCell)
    cdef SpiceCell* c_result = <SpiceCell*> _struct_ptr(result, stypes.SpiceCell)
    cdef SpiceInt c_nintvls = nintvls
    with nogil:
        gfpa_c(
            target,
            illmin,
            abcorr,
            obsrvr,
            relate,
            refval,
            adjust,
            step,
            c_nintvls,
            c_cnfine,
            c_result
        )
    check_for_spice_error()
    return result


def gfposc(
    const char* target,
    const char* inframe,
    const char* abcorr,
    const char* obsrvr,
    const char* crdsys,
    const char* coord,
    const char* relate,
    double refval,
    double adjust,
    double step,
    int nintvls,
    cnfine: stypes.SpiceCell,
    result: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Determine time intervals for which a coordinate of an
    observer-target position vector satisfies a numerical constraint.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gfposc_c.html

    :param target: Name of the target body.
    :param inframe: Name of the reference frame for coordinate calculations.
    :param abcorr: Aberration correction flag.
    :param obsrvr: Name of the observing body.
    :param crdsys: Name of the coordinate system containing COORD
    :param coord: Name of the coordinate of interest
    :param relate: Relational operator.
    :param refval: Reference value.
    :param adjust: Adjustment value for absolute extrema searches.
    :param step: Step size used for locating extrema and roots.
    :param nintvls: Workspace window interval count.
    :param cnfine: SPICE window to which the search is confined.
    :param result: Window of the times found; a new double cell of 2000
        elements if not given, else emptied and refilled.
    :return: Window of the times found.
    """
    if result is None:
        result = stypes.SPICEDOUBLE_CELL(2000)
    cdef SpiceCell* c_cnfine = <SpiceCell*> _struct_ptr(cnfine, stypes.SpiceCell)
    cdef SpiceCell* c_result = <SpiceCell*> _struct_ptr(result, stypes.SpiceCell)
    cdef SpiceInt c_nintvls = nintvls
    with nogil:
        gfposc_c(
            target,
            inframe,
            abcorr,
            obsrvr,
            crdsys,
            coord,
            relate,
            refval,
            adjust,
            step,
            c_nintvls,
            c_cnfine,
            c_result
        )
    check_for_spice_error()
    return result


@boundscheck(False)
@wraparound(False)
def gfrfov(
    const char* inst,
    raydir: Vector,
    const char* rframe,
    const char* abcorr,
    const char* obsrvr,
    double step,
    cnfine: stypes.SpiceCell,
    result: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Determine time intervals when a specified ray intersects the
    space bounded by the field-of-view (FOV) of a specified
    instrument.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gfrfov_c.html

    :param inst: Name of the instrument.
    :param raydir: Ray's direction vector.
    :param rframe: Reference frame of ray's direction vector.
    :param abcorr: Aberration correction flag.
    :param obsrvr: Name of the observing body.
    :param step: Step size in seconds for finding FOV events.
    :param cnfine: SPICE window to which the search is confined.
    :param result: Window of the times found; a new double cell of 2000
        elements if not given, else emptied and refilled.
    :return: Window of the times found.
    """
    if result is None:
        result = stypes.SPICEDOUBLE_CELL(2000)
    cdef SpiceCell* c_cnfine = <SpiceCell*> _struct_ptr(cnfine, stypes.SpiceCell)
    cdef SpiceCell* c_result = <SpiceCell*> _struct_ptr(result, stypes.SpiceCell)
    cdef const np.double_t[::1] c_raydir = _as_double_array(raydir, 1)
    _check_dim(c_raydir.shape[0], 3, "raydir")
    with nogil:
        gfrfov_c(
            inst,
            &c_raydir[0],
            rframe,
            abcorr,
            obsrvr,
            step,
            c_cnfine,
            c_result
        )
    check_for_spice_error()
    return result


def gfrr(
    const char* target,
    const char* abcorr,
    const char* obsrvr,
    const char* relate,
    double refval,
    double adjust,
    double step,
    int nintvls,
    cnfine: stypes.SpiceCell,
    result: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Determine time intervals for which a specified constraint
    on the observer-target range rate is met.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gfrr_c.html

    :param target: Name of the target body.
    :param abcorr: Aberration correction flag.
    :param obsrvr: Name of the observing body.
    :param relate: Relational operator.
    :param refval: Reference value.
    :param adjust: Adjustment value for absolute extrema searches.
    :param step: Step size used for locating extrema and roots.
    :param nintvls: Workspace window interval count.
    :param cnfine: SPICE window to which the search is confined.
    :param result: Window of the times found; a new double cell of 2000
        elements if not given, else emptied and refilled.
    :return: Window of the times found.
    """
    if result is None:
        result = stypes.SPICEDOUBLE_CELL(2000)
    cdef SpiceCell* c_cnfine = <SpiceCell*> _struct_ptr(cnfine, stypes.SpiceCell)
    cdef SpiceCell* c_result = <SpiceCell*> _struct_ptr(result, stypes.SpiceCell)
    cdef SpiceInt c_nintvls = nintvls
    with nogil:
        gfrr_c(
            target,
            abcorr,
            obsrvr,
            relate,
            refval,
            adjust,
            step,
            c_nintvls,
            c_cnfine,
            c_result
        )
    check_for_spice_error()
    return result


def gfsep(
    const char* targ1,
    const char* shape1,
    const char* inframe1,
    const char* targ2,
    const char* shape2,
    const char* inframe2,
    const char* abcorr,
    const char* obsrvr,
    const char* relate,
    double refval,
    double adjust,
    double step,
    int nintvls,
    cnfine: stypes.SpiceCell,
    result: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Determine time intervals when the angular separation between
    the position vectors of two target bodies relative to an observer
    satisfies a numerical relationship.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gfsep_c.html

    :param targ1: Name of first body.
    :param shape1: Name of shape model describing the first body.
    :param inframe1: The body-fixed reference frame of the first body.
    :param targ2: Name of second body.
    :param shape2: Name of the shape model describing the second body.
    :param inframe2: The body-fixed reference frame of the second body
    :param abcorr: Aberration correction flag
    :param obsrvr: Name of the observing body.
    :param relate: Relational operator.
    :param refval: Reference value in radians.
    :param adjust: Absolute extremum adjustment value in radians.
    :param step: Step size in seconds for finding angular separation events, in TDB seconds.
    :param nintvls: Workspace window interval count.
    :param cnfine: SPICE window to which the search is confined.
    :param result: Window of the times found; a new double cell of 2000
        elements if not given, else emptied and refilled.
    :return: Window of the times found.
    """
    if result is None:
        result = stypes.SPICEDOUBLE_CELL(2000)
    cdef SpiceCell* c_cnfine = <SpiceCell*> _struct_ptr(cnfine, stypes.SpiceCell)
    cdef SpiceCell* c_result = <SpiceCell*> _struct_ptr(result, stypes.SpiceCell)
    cdef SpiceInt c_nintvls = nintvls
    with nogil:
        gfsep_c(
            targ1,
            shape1,
            inframe1,
            targ2,
            shape2,
            inframe2,
            abcorr,
            obsrvr,
            relate,
            refval,
            adjust,
            step,
            c_nintvls,
            c_cnfine,
            c_result
        )
    check_for_spice_error()
    return result


@boundscheck(False)
@wraparound(False)
def gfsntc(
    const char* target,
    const char* fixref,
    const char* method,
    const char* abcorr,
    const char* obsrvr,
    const char* dref,
    dvec: Vector,
    const char* crdsys,
    const char* coord,
    const char* relate,
    double refval,
    double adjust,
    double step,
    int nintvls,
    cnfine: stypes.SpiceCell,
    result: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Determine time intervals for which a coordinate of an
    surface intercept position vector satisfies a numerical constraint.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gfsntc_c.html

    :param target: Name of the target body.
    :param fixref: Body fixed frame associated with the target.
    :param method: Name of method type for surface intercept calculation.
    :param abcorr: Aberration correction flag
    :param obsrvr: Name of the observing body.
    :param dref: Reference frame of direction vector of dvec.
    :param dvec: Pointing direction vector from the observer.
    :param crdsys: Name of the coordinate system containing COORD.
    :param coord: Name of the coordinate of interest
    :param relate: Relational operator.
    :param refval: Reference value.
    :param adjust: Absolute extremum adjustment value.
    :param step: Step size in seconds for finding angular separation events.
    :param nintvls: Workspace window interval count.
    :param cnfine: SPICE window to which the search is confined.
    :param result: Window of the times found; a new double cell of 2000
        elements if not given, else emptied and refilled.
    :return: Window of the times found.
    """
    if result is None:
        result = stypes.SPICEDOUBLE_CELL(2000)
    cdef SpiceCell* c_cnfine = <SpiceCell*> _struct_ptr(cnfine, stypes.SpiceCell)
    cdef SpiceCell* c_result = <SpiceCell*> _struct_ptr(result, stypes.SpiceCell)
    cdef const np.double_t[::1] c_dvec = _as_double_array(dvec, 1)
    _check_dim(c_dvec.shape[0], 3, "dvec")
    cdef SpiceInt c_nintvls = nintvls
    with nogil:
        gfsntc_c(
            target,
            fixref,
            method,
            abcorr,
            obsrvr,
            dref,
            &c_dvec[0],
            crdsys,
            coord,
            relate,
            refval,
            adjust,
            step,
            c_nintvls,
            c_cnfine,
            c_result
        )
    check_for_spice_error()
    return result


def gfsubc(
    const char* target,
    const char* fixref,
    const char* method,
    const char* abcorr,
    const char* obsrvr,
    const char* crdsys,
    const char* coord,
    const char* relate,
    double refval,
    double adjust,
    double step,
    int nintvls,
    cnfine: stypes.SpiceCell,
    result: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Determine time intervals for which a coordinate of an
    subpoint position vector satisfies a numerical constraint.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gfsubc_c.html

    :param target: Name of the target body.
    :param fixref: Body fixed frame associated with the target.
    :param method: Name of method type for subpoint calculation.
    :param abcorr: Aberration correction flag
    :param obsrvr: Name of the observing body.
    :param crdsys: Name of the coordinate system containing COORD.
    :param coord: Name of the coordinate of interest
    :param relate: Relational operator.
    :param refval: Reference value.
    :param adjust: Adjustment value for absolute extrema searches.
    :param step: Step size used for locating extrema and roots.
    :param nintvls: Workspace window interval count.
    :param cnfine: SPICE window to which the search is confined.
    :param result: Window of the times found; a new double cell of 2000
        elements if not given, else emptied and refilled.
    :return: Window of the times found.
    """
    if result is None:
        result = stypes.SPICEDOUBLE_CELL(2000)
    cdef SpiceCell* c_cnfine = <SpiceCell*> _struct_ptr(cnfine, stypes.SpiceCell)
    cdef SpiceCell* c_result = <SpiceCell*> _struct_ptr(result, stypes.SpiceCell)
    cdef SpiceInt c_nintvls = nintvls
    with nogil:
        gfsubc_c(
            target,
            fixref,
            method,
            abcorr,
            obsrvr,
            crdsys,
            coord,
            relate,
            refval,
            adjust,
            step,
            c_nintvls,
            c_cnfine,
            c_result
        )
    check_for_spice_error()
    return result


def gftfov(
    const char* inst,
    const char* target,
    const char* tshape,
    const char* tframe,
    const char* abcorr,
    const char* obsrvr,
    double step,
    cnfine: stypes.SpiceCell,
    result: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Determine time intervals when a specified ephemeris object
    intersects the space bounded by the field-of-view (FOV) of a
    specified instrument.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gftfov_c.html

    :param inst: Name of the instrument.
    :param target: Name of the target body.
    :param tshape: Type of shape model used for target body.
    :param tframe: Body-fixed, body-centered frame for target body.
    :param abcorr: Aberration correction flag.
    :param obsrvr: Name of the observing body.
    :param step: Step size in seconds for finding FOV events.
    :param cnfine: SPICE window to which the search is confined.
    :param result: Window of the times found; a new double cell of 20000
        elements if not given, else emptied and refilled.
    :return: Window of the times found.
    """
    if result is None:
        result = stypes.SPICEDOUBLE_CELL(20000)
    cdef SpiceCell* c_cnfine = <SpiceCell*> _struct_ptr(cnfine, stypes.SpiceCell)
    cdef SpiceCell* c_result = <SpiceCell*> _struct_ptr(result, stypes.SpiceCell)
    with nogil:
        gftfov_c(
            inst,
            target,
            tshape,
            tframe,
            abcorr,
            obsrvr,
            step,
            c_cnfine,
            c_result
        )
    check_for_spice_error()
    return result



@cyice_found_exception_thrower
def gipool(
    const char* name,
    int start,
    int room
    ) -> tuple[Int_N, bool] | Int_N:
    """
    Return the integer value of a kernel variable from the kernel pool.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/gipool_c.html

    :param name: Name of the variable whose value is to be returned.
    :param start: Which component to start retrieving for name.
    :param room: The largest number of values to return.
    :return:
            Values associated with name,
            Found flag (possibly)
    """
    cdef SpiceInt c_start = start
    cdef SpiceInt c_room = room
    cdef SpiceInt c_n = 0
    cdef SpiceBoolean c_found = SPICEFALSE
    # at least one element, so the pointer handed to CSPICE is always valid;
    # gipool_c signals SPICE(BADARRAYSIZE) itself for a room below 1
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_ivals = np.empty(max(c_room, 1), dtype=np.int32, order='C')
    cdef SpiceInt[::1] c_ivals = p_ivals
    gipool_c(
        name,
        c_start,
        c_room,
        &c_n,
        &c_ivals[0],
        &c_found
    )
    check_for_spice_error()
    return p_ivals[:c_n], PyBool_FromLong(c_found)


# H

def halfpi() -> float:
    """
    Return half the value of pi (the ratio of the circumference of
    a circle to its diameter).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/halfpi_c.html

    :return: Half the value of pi.
    """
    return halfpi_c()

# I

@boundscheck(False)
@wraparound(False)
cpdef tuple[float, np.ndarray, float, float, float, bool, bool] illumf_s(
    const char * method,
    const char * target,
    const char * ilusrc,
    double et,
    const char * fixref,
    const char * abcorr,
    const char * obsrvr,
    spoint: Vector,
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.illumf`

    Compute the illumination angles---phase, incidence, and
    emission---at a specified point on a target body. Return logical
    flags indicating whether the surface point is visible from
    the observer's position and whether the surface point is
    illuminated.

    The target body's surface is represented using topographic data
    provided by DSK files, or by a reference ellipsoid.

    The illumination source is a specified ephemeris object.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/illumf_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param ilusrc: Name of illumination source.
    :param et: Epoch in ephemeris seconds past J2000.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Desired aberration correction.
    :param obsrvr: Name of observing body.
    :param spoint: Body-fixed coordinates of a target surface point.
    :return: 
        Target surface point epoch in seconds past J2000 TDB, 
        Vector from observer to target surface point in km,
        Phase angle at the surface point in radians, 
        Source incidence angle at the surface point in radians,
        Emission angle at the surface point in radians,
        Visibility flag, 
        Illumination flag
    """
    cdef const np.double_t[::1] c_spoint = _as_double_array(spoint, 1)
    _check_dim(c_spoint.shape[0], 3, "spoint")
    #allocate outputs
    cdef SpiceBoolean c_visibl = SPICEFALSE
    cdef SpiceBoolean c_lit = SPICEFALSE
    cdef double trgepc = 0.0
    cdef double phase  = 0.0
    cdef double incdnc = 0.0
    cdef double emissn = 0.0
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_srfvec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_srfvec = p_srfvec
    # make the call
    illumf_c(
        method, 
        target,
        ilusrc,
        et,
        fixref,
        abcorr,
        obsrvr,
        &c_spoint[0],
        &trgepc,
        &c_srfvec[0],
        &phase,
        &incdnc,
        &emissn,
        <SpiceBoolean *> &c_visibl,
        <SpiceBoolean *> &c_lit
    )
    check_for_spice_error()
    return trgepc, p_srfvec, phase, incdnc, emissn, PyBool_FromLong(c_visibl), PyBool_FromLong(c_lit) 


@boundscheck(False)
@wraparound(False)
cpdef tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray] illumf_v(
    const char* method,
    const char* target,
    const char* ilusrc,
    ets: Double_N,
    const char* fixref,
    const char* abcorr,
    const char* obsrvr,
    spoints: Vector_N,
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.illumf`

    Compute the illumination angles---phase, incidence, and
    emission---at a specified point on a target body. Return logical
    flags indicating whether the surface point is visible from
    the observer's position and whether the surface point is
    illuminated.

    The target body's surface is represented using topographic data
    provided by DSK files, or by a reference ellipsoid.

    The illumination source is a specified ephemeris object.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/illumf_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param ilusrc: Name of illumination source.
    :param ets: Epochs in ephemeris seconds past J2000.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Desired aberration correction.
    :param obsrvr: Name of observing body.
    :param spoints: Body-fixed coordinates of target surface points.
    :return: 
        Target surface point epoch in seconds past J2000 TDB, 
        Vector from observer to target surface point in km,
        Phase angle at the surface point in radians, 
        Source incidence angle at the surface point in radians,
        Emission angle at the surface point in radians,
        Visibility flag, 
        Illumination flag
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef const np.double_t[:,::1] c_spoints = _as_double_array(spoints, 2)
    _check_dim(c_spoints.shape[1], 3, "spoints")
    cdef Py_ssize_t i, j, n, m = 0
    n = c_ets.shape[0]
    m = c_spoints.shape[0]
    cdef double c_et_r = 0.0
    #allocate outputs
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_trgepc = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_trgepc = p_trgepc
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_phase  = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_phase = p_phase
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_incdnc = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_incdnc = p_incdnc
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_emissn = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_emissn = p_emissn
    cdef np.ndarray[np.int32_t, ndim=2, mode='c'] p_visibl = np.empty((n,m), dtype=np.int32, order='C')
    cdef np.int32_t[:,::1] c_visibl = p_visibl
    cdef np.ndarray[np.int32_t, ndim=2, mode='c'] p_lit    = np.empty((n,m), dtype=np.int32, order='C')
    cdef np.int32_t[:,::1] c_lit = p_lit
    cdef np.ndarray[np.double_t, ndim=3, mode='c'] p_srfvec = np.empty((n,m,3), dtype=np.double, order='C')
    cdef np.double_t[:,:,::1] c_srfvec = p_srfvec
    # make the call
    with nogil:
        for i in range(n):
            c_et_r = c_ets[i]
            for j in range(m):
                illumf_c(
                    method, 
                    target,
                    ilusrc,
                    c_et_r,
                    fixref,
                    abcorr,
                    obsrvr,
                    &c_spoints[j,0],
                    &c_trgepc[i,j],
                    &c_srfvec[i,j,0],
                    &c_phase[i,j],
                    &c_incdnc[i,j],
                    &c_emissn[i,j],
                    <SpiceBoolean *> &c_visibl[i,j],
                    <SpiceBoolean *> &c_lit[i,j]
                )
    check_for_spice_error()
    return p_trgepc, p_srfvec, p_phase, p_incdnc, p_emissn, p_visibl.astype(np.bool_), p_lit.astype(np.bool_) 


def illumf(
    method: str | np.str_,
    target: str | np.str_,
    ilusrc: str | np.str_,
    et: float | double[::1],
    fixref: str | np.str_,
    abcorr: str | np.str_,
    obsrvr: str | np.str_,
    spoint: double[::1] | double[:,::1],
    ) -> tuple[float, np.ndarray, float, float, float, bool, bool] | tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """
    Compute the illumination angles---phase, incidence, and
    emission---at a specified point on a target body. Return logical
    flags indicating whether the surface point is visible from
    the observer's position and whether the surface point is
    illuminated.

    The target body's surface is represented using topographic data
    provided by DSK files, or by a reference ellipsoid.

    The illumination source is a specified ephemeris object.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/illumf_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param ilusrc: Name of illumination source.
    :param et: Epoch in ephemeris seconds past J2000.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Desired aberration correction.
    :param obsrvr: Name of observing body.
    :param spoint: Body-fixed coordinates of a target surface point.
    :return: 
        Target surface point epoch in seconds past J2000 TDB, 
        Vector from observer to target surface point in km,
        Phase angle at the surface point in radians, 
        Source incidence angle at the surface point in radians,
        Emission angle at the surface point in radians,
        Visibility flag, 
        Illumination flag
    """
    if is_scalar(et):
        return illumf_s(method, target, ilusrc, et, fixref, abcorr, obsrvr, spoint)
    else:
        return illumf_v(method, target, ilusrc, et, fixref, abcorr, obsrvr, spoint)



@boundscheck(False)
@wraparound(False)
cpdef tuple[float, np.ndarray, float, float, float] illumg_s(
    const char* method,
    const char* target,
    const char* ilusrc,
    double et,
    const char* fixref,
    const char* abcorr,
    const char* obsrvr,
    spoint: Vector,
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.illumg`

    Find the illumination angles (phase, incidence, and
    emission) at a specified surface point of a target body.

    The surface of the target body may be represented by a triaxial
    ellipsoid or by topographic data provided by DSK files.

    The illumination source is a specified ephemeris object.
    param method: Computation method.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/illumg_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param ilusrc: Name of illumination source.
    :param et: Epoch in ephemeris seconds past J2000.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Desired aberration correction.
    :param obsrvr: Name of observing body.
    :param spoint: Body-fixed coordinates of a target surface point.
    :return: 
        Target surface point epoch in seconds past J2000 TDB, 
        Vector from observer to target surface point in km,
        Phase angle at the surface point in radians, 
        Source incidence angle at the surface point in radians, 
        Emission angle at the surface point in radians,
    """
    cdef const np.double_t[::1] c_spoint = _as_double_array(spoint, 1)
    _check_dim(c_spoint.shape[0], 3, "spoint")
    #allocate outputs
    cdef double trgepc = 0.0
    cdef double phase  = 0.0
    cdef double incdnc = 0.0
    cdef double emissn = 0.0
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_srfvec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_srfvec = p_srfvec
    # make the call
    illumg_c(
        method, 
        target,
        ilusrc,
        et,
        fixref,
        abcorr,
        obsrvr,
        &c_spoint[0],
        &trgepc,
        &c_srfvec[0],
        &phase,
        &incdnc,
        &emissn
    )
    check_for_spice_error()
    return trgepc, p_srfvec, phase, incdnc, emissn 


@boundscheck(False)
@wraparound(False)
cpdef tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray] illumg_v(
    const char* method,
    const char* target,
    const char* ilusrc,
    ets: Double_N,
    const char* fixref,
    const char* abcorr,
    const char* obsrvr,
    spoint: Vector_N,
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.illumg`

    Find the illumination angles (phase, incidence, and
    emission) at a specified surface point of a target body.

    The surface of the target body may be represented by a triaxial
    ellipsoid or by topographic data provided by DSK files.

    The illumination source is a specified ephemeris object.
    param method: Computation method.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/illumg_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param ilusrc: Name of illumination source.
    :param ets: Epochs in ephemeris seconds past J2000.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Desired aberration correction.
    :param obsrvr: Name of observing body.
    :param spoint: Body-fixed coordinates of a target surface point.
    :return: 
        Target surface point epoch in seconds past J2000 TDB, 
        Vector from observer to target surface point in km,
        Phase angle at the surface point in radians, 
        Source incidence angle at the surface point in radians, 
        Emission angle at the surface point in radians,
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef const np.double_t[:,::1] c_spoint = _as_double_array(spoint, 2)
    _check_dim(c_spoint.shape[1], 3, "spoint")
    cdef Py_ssize_t i, j, n, m = 0
    n = c_ets.shape[0]
    m = c_spoint.shape[0]
    cdef double c_et_r = 0.0
    #allocate outputs
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_trgepc = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_trgepc = p_trgepc
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_phase  = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_phase = p_phase
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_incdnc = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_incdnc = p_incdnc
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_emissn = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_emissn = p_emissn
    cdef np.ndarray[np.double_t, ndim=3, mode='c'] p_srfvec = np.empty((n,m,3), dtype=np.double, order='C')
    cdef np.double_t[:,:,::1] c_srfvec = p_srfvec
    # make the call
    with nogil:
        for i in range(n):
            c_et_r = c_ets[i]
            for j in range(m):
                illumg_c(
                    method, 
                    target,
                    ilusrc,
                    c_et_r,
                    fixref,
                    abcorr,
                    obsrvr,
                    &c_spoint[j,0],
                    &c_trgepc[i,j],
                    &c_srfvec[i,j,0],
                    &c_phase[i,j],
                    &c_incdnc[i,j],
                    &c_emissn[i,j]
                )
    check_for_spice_error()
    return p_trgepc, p_srfvec, p_phase, p_incdnc, p_emissn 


def illumg(
    method: str | np.str_,
    target: str | np.str_,
    ilusrc: str | np.str_,
    et: float | double[::1],
    fixref: str | np.str_,
    abcorr: str | np.str_,
    obsrvr: str | np.str_,
    spoint: double[::1] | double[:,::1],
    ) -> tuple[float, np.ndarray, float, float, float] | tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """
    Find the illumination angles (phase, incidence, and
    emission) at a specified surface point of a target body.

    The surface of the target body may be represented by a triaxial
    ellipsoid or by topographic data provided by DSK files.

    The illumination source is a specified ephemeris object.
    param method: Computation method.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/illumg_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param ilusrc: Name of illumination source.
    :param et: Epoch in ephemeris seconds past J2000.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Desired aberration correction.
    :param obsrvr: Name of observing body.
    :param spoint: Body-fixed coordinates of a target surface point.
    :return: 
        Target surface point epoch in seconds past J2000 TDB, 
        Vector from observer to target surface point in km,
        Phase angle at the surface point in radians, 
        Source incidence angle at the surface point in radians, 
        Emission angle at the surface point in radians,
    """
    if is_scalar(et):
        return illumg_s(method, target, ilusrc, et, fixref, abcorr, obsrvr, spoint)
    else:
        return illumg_v(method, target, ilusrc, et, fixref, abcorr, obsrvr, spoint)


@boundscheck(False)
@wraparound(False)
cpdef tuple[float, np.ndarray, float, float, float] ilumin_s(
    const char* method,
    const char* target,
    double et,
    const char* fixref,
    const char* abcorr,
    const char* obsrvr,
    spoint: Vector,
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.ilumin`

    Find the illumination angles (phase, solar incidence, and
    emission) at a specified surface point of a target body.

    This routine supersedes illum.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/ilumin_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Desired aberration correction.
    :param obsrvr: Name of observing body.
    :param spoint: Body-fixed coordinates of a target surface point.
    :return: Target surface point epoch, Vector from observer to target
     surface point, Phase angle, Solar incidence angle, and Emission
     angle at the surface point.
    """
    cdef const np.double_t[::1] c_spoint = _as_double_array(spoint, 1)
    _check_dim(c_spoint.shape[0], 3, "spoint")
    #allocate outputs
    cdef double trgepc = 0.0
    cdef double phase  = 0.0
    cdef double incdnc = 0.0
    cdef double emissn = 0.0
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_srfvec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_srfvec = p_srfvec
    # make the call
    ilumin_c(
        method, 
        target,
        et,
        fixref,
        abcorr,
        obsrvr,
        &c_spoint[0],
        &trgepc,
        &c_srfvec[0],
        &phase,
        &incdnc,
        &emissn
    )
    check_for_spice_error()
    return trgepc, p_srfvec, phase, incdnc, emissn 


@boundscheck(False)
@wraparound(False)
cpdef tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray] ilumin_v(
    const char* method,
    const char* target,
    ets: Double_N,
    const char* fixref,
    const char* abcorr,
    const char* obsrvr,
    spoint: Vector_N,
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.ilumin`

    Find the illumination angles (phase, solar incidence, and
    emission) at a specified surface point of a target body.

    This routine supersedes illum.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/ilumin_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param ets: Epochs in ephemeris seconds past J2000.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Desired aberration correction.
    :param obsrvr: Name of observing body.
    :param spoint: Body-fixed coordinates of a target surface point.
    :return: Target surface point epoch, Vector from observer to target
     surface point, Phase angle, Solar incidence angle, and Emission
     angle at the surface point.
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef const np.double_t[:,::1] c_spoint = _as_double_array(spoint, 2)
    _check_dim(c_spoint.shape[1], 3, "spoint")
    cdef Py_ssize_t i, j, n, m = 0
    n = c_ets.shape[0]
    m = c_spoint.shape[0]
    cdef double c_et_r = 0.0
    #allocate outputs
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_trgepc = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_trgepc = p_trgepc
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_phase  = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_phase = p_phase
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_incdnc = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_incdnc = p_incdnc
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_emissn = np.empty((n,m), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_emissn = p_emissn
    cdef np.ndarray[np.double_t, ndim=3, mode='c'] p_srfvec = np.empty((n,m,3), dtype=np.double, order='C')
    cdef np.double_t[:,:,::1] c_srfvec = p_srfvec
    # make the call
    with nogil:
        for i in range(n):
            c_et_r = c_ets[i]
            for j in range(m):
                ilumin_c(
                    method, 
                    target,
                    c_et_r,
                    fixref,
                    abcorr,
                    obsrvr,
                    &c_spoint[j,0],
                    &c_trgepc[i,j],
                    &c_srfvec[i,j,0],
                    &c_phase[i,j],
                    &c_incdnc[i,j],
                    &c_emissn[i,j]
                )
    check_for_spice_error()
    return p_trgepc, p_srfvec, p_phase, p_incdnc, p_emissn 


def ilumin(
    method: str | np.str_,
    target: str | np.str_,
    et: float | double[::1],
    fixref: str | np.str_,
    abcorr: str | np.str_,
    obsrvr: str | np.str_,
    spoint: double[::1] | double[:,::1],
    ) -> tuple[float, np.ndarray, float, float, float] | tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """
    Find the illumination angles (phase, solar incidence, and
    emission) at a specified surface point of a target body.

    This routine supersedes illum.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/ilumin_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Desired aberration correction.
    :param obsrvr: Name of observing body.
    :param spoint: Body-fixed coordinates of a target surface point.
    :return: Target surface point epoch, Vector from observer to target
     surface point, Phase angle, Solar incidence angle, and Emission
     angle 
    """
    if is_scalar(et):
        return ilumin_s(method, target, et, fixref, abcorr, obsrvr, spoint)
    else:
        return ilumin_v(method, target, et, fixref, abcorr, obsrvr, spoint)

# J


def j1900() -> float:
    """
    Return the Julian Date of 1899 DEC 31 12:00:00 (1900 JAN 0.5).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/j1900_c.html

    :return: Julian Date of 1899 DEC 31 12:00:00
    """
    return j1900_c()



def j1950() -> float:
    """
    Return the Julian Date of 1950 JAN 01 00:00:00 (1950 JAN 1.0).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/j1950_c.html

    :return: Julian Date of 1950 JAN 01 00:00:00
    """
    return j1950_c()



def j2000() -> float:
    """
    Return the Julian Date of 2000 JAN 01 12:00:00 (2000 JAN 1.5).
    
    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/j2000_c.html

    :return: Julian Date of 2000 JAN 01 12:00:00
    """
    return j2000_c()



def j2100() -> float:
    """
    Return the Julian Date of 2100 JAN 01 12:00:00 (2100 JAN 1.5).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/j2100_c.html

    :return: Julian Date of 2100 JAN 01 12:00:00
    """
    return j2100_c()


def jyear() -> float:
    """
    Return the number of seconds in a julian year.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/jyear_c.html

    :return: number of seconds in a julian year
    """
    return jyear_c()

# K

# L

cpdef tuple[double, double, double] latcyl_s(
    radius: float, 
    lon: float, 
    lat: float
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.latcyl`

    Convert from latitudinal coordinates to cylindrical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/latcyl_c.html

    :param radius: Distance of a point from the origin.
    :param lon: Angle of the point from the XZ plane in radians.
    :param lat: Angle of the point from the XY plane in radians.
    :return: (r, lonc, z)
    """
    cdef double r    = 0.0
    cdef double lonc = 0.0
    cdef double z    = 0.0
    latcyl_c(
        radius, 
        lon, 
        lat, 
        &r, 
        &lonc,
        &z
    )
    return r, lonc, z


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] latcyl_v(
    radius: Double_N, 
    lon: Double_N, 
    lat: Double_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.latcyl`

    Convert from latitudinal coordinates to cylindrical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/latcyl_c.html

    :param radius: Distance of a point from the origin.
    :param lon: Angle of the point from the XZ plane in radians.
    :param lat: Angle of the point from the XY plane in radians.
    :return: (r, lonc, z)
    """
    cdef const np.double_t[::1] c_radius = _as_double_array(radius, 1)
    cdef Py_ssize_t i, n = c_radius.shape[0]
    cdef const np.double_t[::1] c_lon = _as_double_array(lon, 1)
    cdef const np.double_t[::1] c_lat = _as_double_array(lat, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_cyl = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_cyl = p_cyl
    # TODO fix strides lookups below
    _check_same_len(n, c_lon.shape[0], "radius", "lon")
    _check_same_len(n, c_lat.shape[0], "radius", "lat")
    with nogil:
        for i in range(n):
            latcyl_c(
                c_radius[i], 
                c_lon[i], 
                c_lat[i], 
                <SpiceDouble *> &c_cyl[i,0], 
                <SpiceDouble *> &c_cyl[i,1],
                <SpiceDouble *> &c_cyl[i,2]
            )
    return p_cyl


def latcyl(
    radius: float | double[::1], 
    lon: float | double[::1], 
    lat: float | double[::1]
    ) -> tuple[float, float, float] | Cylindrical_N:
    """
    Convert from latitudinal coordinates to cylindrical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/latcyl_c.html

    :param radius: Distance of a point from the origin.
    :param lon: Angle of the point from the XZ plane in radians.
    :param lat: Angle of the point from the XY plane in radians.
    :return: (r, lonc, z)
    """
    if is_scalar(radius):
        return latcyl_s(radius, lon, lat)
    else:
        return latcyl_v(radius, lon, lat)


cpdef np.ndarray[np.double_t, ndim=1, mode='c'] latrec_s(
    radius: float, 
    longitude: float, 
    latitude: float
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.latrec`

    Convert from latitudinal coordinates to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/latrec_c.html

    :param radius: Distance of a point from the origin.
    :param longitude: Longitude of point in radians.
    :param latitude: Latitude of point in radians.
    :return: Rectangular coordinates of the point.
    """
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_rec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_rec = p_rec
    latrec_c(
        radius, 
        longitude, 
        latitude, 
        &c_rec[0],
    )
    return p_rec


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] latrec_v(
    radius: Double_N, 
    longitude: Double_N, 
    latitude: Double_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.latrec`

    Convert from latitudinal coordinates to cylindrical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/latrec_c.html

    :param radius: Distance of a point from the origin.
    :param longitude: Angle of the point from the XZ plane in radians.
    :param latitude: Angle of the point from the XY plane in radians.
    :return: (r, lonc, z)
    """
    cdef const np.double_t[::1] c_radius = _as_double_array(radius, 1)
    cdef Py_ssize_t i, n = c_radius.shape[0]
    cdef const np.double_t[::1] c_longitude = _as_double_array(longitude, 1)
    cdef const np.double_t[::1] c_latitude = _as_double_array(latitude, 1)
    # allocate output array
    cdef np.ndarray p_rec = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_rec = p_rec
    # TODO fix strides lookups below
    _check_same_len(n, c_longitude.shape[0], "radius", "longitude")
    _check_same_len(n, c_latitude.shape[0], "radius", "latitude")
    with nogil:
        for i in range(n):
            latrec_c(
                c_radius[i], 
                c_longitude[i], 
                c_latitude[i], 
                &c_rec[i, 0]
            )
    return p_rec


def latrec(
    radius: float | double[::1], 
    longitude: float | double[::1], 
    latitude: float | double[::1]
    ) -> Vector | Vector_N:
    """
    Convert from latitudinal coordinates to cylindrical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/latrec_c.html

    :param radius: Distance of a point from the origin.
    :param longitude: Angle of the point from the XZ plane in radians.
    :param latitude: Angle of the point from the XY plane in radians.
    :return: (r, lonc, z)
    """
    if is_scalar(radius):
        return latrec_s(radius, longitude, latitude)
    else:
        return latrec_v(radius, longitude, latitude)


cpdef tuple[double, double, double] latsph_s(
    radius: float, 
    lon: float, 
    lat: float
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.latsph`

    Convert from latitudinal coordinates to spherical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/latsph_c.html

    :param radius: Distance of a point from the origin.
    :param lon: Angle of the point from the XZ plane in radians.
    :param lat: Angle of the point from the XY plane in radians.
    :return: (rho colat, lons)
    """
    cdef double rho    = 0.0
    cdef double colat  = 0.0
    cdef double lons   = 0.0
    latsph_c(
        radius, 
        lon, 
        lat, 
        &rho, 
        &colat,
        &lons
    )
    return rho, colat, lons


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] latsph_v(
    radius: Double_N, 
    lon: Double_N, 
    lat: Double_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.latsph`

    Convert from latitudinal coordinates to spherical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/latsph_c.html

    :param radius: Distance of a point from the origin.
    :param lon: Angle of the point from the XZ plane in radians.
    :param lat: Angle of the point from the XY plane in radians.
    :return: (rho colat, lons)
    """
    cdef const np.double_t[::1] c_radius = _as_double_array(radius, 1)
    cdef Py_ssize_t i, n = c_radius.shape[0]
    cdef const np.double_t[::1] c_lon = _as_double_array(lon, 1)
    cdef const np.double_t[::1] c_lat = _as_double_array(lat, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_sph = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_sph = p_sph
    # TODO fix strides lookups below
    _check_same_len(n, c_lon.shape[0], "radius", "lon")
    _check_same_len(n, c_lat.shape[0], "radius", "lat")
    with nogil:
        for i in range(n):
            latsph_c(
                c_radius[i], 
                c_lon[i], 
                c_lat[i], 
                <SpiceDouble *> &c_sph[i,0], 
                <SpiceDouble *> &c_sph[i,1],
                <SpiceDouble *> &c_sph[i,2]
            )
    return p_sph


def latsph(
    radius: float | double[::1], 
    lon: float | double[::1], 
    lat: float | double[::1]
    ) -> tuple[float, float, float] | Cylindrical_N:
    """
    Convert from latitudinal coordinates to spherical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/latsph_c.html

    :param radius: Distance of a point from the origin.
    :param lon: Angle of the point from the XZ plane in radians.
    :param lat: Angle of the point from the XY plane in radians.
    :return: (rho colat, lons)
    """
    if is_scalar(radius):
        return latsph_s(radius, lon, lat)
    else:
        return latsph_v(radius, lon, lat)


@boundscheck(False)
@wraparound(False)
def latsrf(
    const char* method,
    const char* target,
    double et,
    const char* fixref,
    lonlat: Double_N_2
    ) -> Vector_N:
    """
    Map array of planetocentric longitude/latitude coordinate pairs
    to surface points on a specified target body.

    The surface of the target body may be represented by a triaxial
    ellipsoid or by topographic data provided by DSK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/latsrf_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in TDB seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param lonlat: Array of longitude/latitude coordinate pairs.
    :return: Array of surface points.
    """
    cdef np.ndarray p_lonlat = _as_double_array(lonlat, 2)
    _check_dim(p_lonlat.shape[1], 2, "lonlat")
    cdef Py_ssize_t n = p_lonlat.shape[0]
    cdef SpiceInt c_npts = n
    # may be empty (no points), which a memoryview cannot take an element
    # address of
    cdef const void* c_lonlat = np.PyArray_DATA(p_lonlat)
    # at least one row, so the pointer is valid when there are no points
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_srfpts = np.empty((max(n, 1), 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_srfpts = p_srfpts
    with nogil:
        latsrf_c(
            method,
            target,
            et,
            fixref,
            c_npts,
            c_lonlat,
            <SpiceDouble (*)[3]> &c_srfpts[0, 0]
        )
    check_for_spice_error()
    return p_srfpts[:n]


@boundscheck(False)
@wraparound(False)
cpdef tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray] limbpt_s(
    const char * method,
    const char * target,
    double et,
    const char * fixref,
    const char * abcorr,
    const char * corloc,
    const char * obsrvr,
    refvec: Vector,
    double rolstp,
    int ncuts,
    double schstp,
    double soltol,
    int maxn
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.limbpt`

    Find limb points on a target body. The limb is the set of points
    of tangency on the target of rays emanating from the observer.
    The caller specifies half-planes bounded by the observer-target
    center vector in which to search for limb points.

    The surface of the target body may be represented either by a
    triaxial ellipsoid or by topographic data.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/limbpt_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param corloc: Aberration correction locus.
    :param obsrvr: Name of observing body.
    :param refvec: Reference vector for cutting half-planes.
    :param rolstp: Roll angular step for cutting half-planes.
    :param ncuts: Number of cutting half-planes.
    :param schstp: Angular step size for searching.
    :param soltol: Solution convergence tolerance.
    :param maxn: Maximum number of entries in output arrays.
    :return: 
        Counts of limb points corresponding to cuts
        Limb points in km, 
        Times associated with limb points in seconds, 
        Tangent vectors emanating from the observer in km
    """
    # process inputs
    cdef Py_ssize_t c_maxn = maxn
    cdef const np.double_t[::1] c_refvec = _as_double_array(refvec, 1)
    _check_dim(c_refvec.shape[0], 3, "refvec")
    # allocate outputs
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_npts = np.empty(c_maxn, dtype=np.int32, order='C')
    cdef SpiceInt[::1] c_npts = p_npts
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_points = np.empty((c_maxn, 3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_points = p_points
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_epochs = np.empty(c_maxn, dtype=np.double, order='C')
    cdef np.double_t[::1] c_epochs = p_epochs
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_tangts = np.empty((c_maxn, 3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_tangts = p_tangts
    # call the c function
    with nogil:
        limbpt_c(
            method,
            target,
            et,
            fixref,
            abcorr,
            corloc,
            obsrvr,
            &c_refvec[0],
            rolstp,
            ncuts,
            schstp,
            soltol,
            maxn,
            &c_npts[0],
            <SpiceDouble (*)[3]> &c_points[0, 0],
            &c_epochs[0],
            <SpiceDouble (*)[3]> &c_tangts[0, 0]
        )
    check_for_spice_error()
    # return the results
    return p_npts, p_points, p_epochs, p_tangts


@boundscheck(False)
@wraparound(False)
cpdef tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray] limbpt_v(
    const char * method,
    const char * target,
    ets: Double_N,
    const char * fixref,
    const char * abcorr,
    const char * corloc,
    const char * obsrvr,
    refvec: Vector,
    double rolstp,
    int ncuts,
    double schstp,
    double soltol,
    int maxn
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.limbpt`

    Find limb points on a target body. The limb is the set of points
    of tangency on the target of rays emanating from the observer.
    The caller specifies half-planes bounded by the observer-target
    center vector in which to search for limb points.

    The surface of the target body may be represented either by a
    triaxial ellipsoid or by topographic data.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/limbpt_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param ets: Epochs in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param corloc: Aberration correction locus.
    :param obsrvr: Name of observing body.
    :param refvec: Reference vector for cutting half-planes.
    :param rolstp: Roll angular step for cutting half-planes.
    :param ncuts: Number of cutting half-planes.
    :param schstp: Angular step size for searching.
    :param soltol: Solution convergence tolerance.
    :param maxn: Maximum number of entries in output arrays.
    :return: 
        Counts of limb points corresponding to cuts
        Limb points in km, 
        Times associated with limb points in seconds, 
        Tangent vectors emanating from the observer in km
    """
    # process inputs
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef Py_ssize_t c_maxn = maxn
    cdef const np.double_t[::1] c_refvec = _as_double_array(refvec, 1)
    _check_dim(c_refvec.shape[0], 3, "refvec")
    cdef const SpiceDouble* c_refvec_ptr = &c_refvec[0]
    # allocate outputs
    cdef np.ndarray[np.int32_t, ndim=2, mode='c'] p_npts = np.empty((n, c_maxn), dtype=np.int32, order='C')
    cdef SpiceInt[:,::1] c_npts = p_npts
    cdef np.ndarray[np.double_t, ndim=3, mode='c'] p_points = np.empty((n, c_maxn, 3), dtype=np.double, order='C')
    cdef np.double_t[:,:,::1] c_points = p_points
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_epochs = np.empty((n, c_maxn), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_epochs = p_epochs
    cdef np.ndarray[np.double_t, ndim=3, mode='c'] p_tangts = np.empty((n, c_maxn, 3), dtype=np.double, order='C')
    cdef np.double_t[:,:,::1] c_tangts = p_tangts
    # call the c function
    with nogil:
        for i in range(n):
            limbpt_c(
                method,
                target,
                c_ets[i],
                fixref,
                abcorr,
                corloc,
                obsrvr,
                c_refvec_ptr,
                rolstp,
                ncuts,
                schstp,
                soltol,
                maxn,
                &c_npts[i, 0],
                <SpiceDouble (*)[3]> &c_points[i, 0, 0],
                &c_epochs[i, 0],
                <SpiceDouble (*)[3]> &c_tangts[i, 0, 0]
            )
    check_for_spice_error()
    # return the results
    return p_npts, p_points, p_epochs, p_tangts


def limbpt(
    method: str | np.str_,
    target: str | np.str_,
    et: float | double[::1],
    fixref: str | np.str_,
    abcorr: str | np.str_,
    corloc: str | np.str_,
    obsrvr: str | np.str_,
    refvec: np.ndarray,
    rolstp: float,
    ncuts: int,
    schstp: float,
    soltol: float,
    maxn: int,
    ) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """
    Find limb points on a target body. The limb is the set of points
    of tangency on the target of rays emanating from the observer.
    The caller specifies half-planes bounded by the observer-target
    center vector in which to search for limb points.

    The surface of the target body may be represented either by a
    triaxial ellipsoid or by topographic data.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/limbpt_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param corloc: Aberration correction locus.
    :param obsrvr: Name of observing body.
    :param refvec: Reference vector for cutting half-planes.
    :param rolstp: Roll angular step for cutting half-planes.
    :param ncuts: Number of cutting half-planes.
    :param schstp: Angular step size for searching.
    :param soltol: Solution convergence tolerance.
    :param maxn: Maximum number of entries in output arrays.
    :return: 
        Counts of limb points corresponding to cuts
        Limb points in km, 
        Times associated with limb points in seconds, 
        Tangent vectors emanating from the observer in km
    """
    if is_scalar(et):
        return limbpt_s(method, target, et, fixref, abcorr, corloc, obsrvr, refvec, rolstp, ncuts, schstp, soltol, maxn)
    else:
        return limbpt_v(method, target, et, fixref, abcorr, corloc, obsrvr, refvec, rolstp, ncuts, schstp, soltol, maxn)


def lspcn_s(
    const char* body,
    double et,
    const char* abcorr
    ) -> float:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.lspcn`

    Compute L_s, the planetocentric longitude of the sun, as seen
    from a specified body.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/lspcn_c.html

    :param body: Name of central body.
    :param et: Epoch in seconds past J2000 TDB.
    :param abcorr: Aberration correction.
    :return: planetocentric longitude of the sun in radians
    """
    cdef double l_s = 0.0
    cdef double c_et = et
    cdef const char* c_body   = body
    cdef const char* c_abcorr = abcorr
    l_s = lspcn_c(
        c_body,
        c_et,
        c_abcorr
    )
    check_for_spice_error()
    return l_s


@boundscheck(False)
@wraparound(False)
def lspcn_v(
    const char* body,
    ets: Double_N,
    const char* abcorr
    ) -> Double_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.lspcn`

    Compute L_s, the planetocentric longitude of the sun, as seen
    from a specified body.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/lspcn_c.html

    :param body: Name of central body.
    :param ets: Epochs in seconds past J2000 TDB.
    :param abcorr: Aberration correction.
    :return: planetocentric longitudes of the sun in radians
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef const char* c_body   = body
    cdef const char* c_abcorr = abcorr
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_l_s_s = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_l_s_s = p_l_s_s
    with nogil:
        for i in range(n):
            c_l_s_s[i] = lspcn_c(
                c_body,
                c_ets[i],
                c_abcorr
            )
    check_for_spice_error()
    return p_l_s_s


def lspcn(
    body: str | np.str_,
    et: float | float[::1],
    abcorr: str | np.str_
    ) -> float | Double_N:
    """
    Compute L_s, the planetocentric longitude of the sun, as seen
    from a specified body.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/lspcn_c.html

    :param body: Name of central body.
    :param et: Epoch in seconds past J2000 TDB.
    :param abcorr: Aberration correction.
    :return: planetocentric longitude of the sun in radians
    """
    if is_scalar(et):
        return lspcn_s(body, et, abcorr)
    else:
        return lspcn_v(body, et, abcorr)

# M

# N

# O

cpdef int occult_s(
    const char* target1,
    const char* shape1,
    const char* frame1,
    const char* target2,
    const char* shape2,
    const char* frame2,
    const char* abcorr,
    const char* observer,
    double et,
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.occult`

    Determines the occultation condition (not occulted, partially,
    etc.) of one target relative to another target as seen by
    an observer at a given time.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/occult_c.html

    :param target1: Name or ID of first target.
    :param shape1: Type of shape model used for first target.
    :param frame1: Body-fixed, body-centered frame for first body.
    :param target2: Name or ID of second target.
    :param shape2: Type of shape model used for second target.
    :param frame2: Body-fixed, body-centered frame for second body.
    :param abcorr: Aberration correction flag.
    :param observer: Name or ID of the observer.
    :param et: Time of the observation (seconds past J2000).
    :return: Occultation identification code.
    """
    cdef SpiceInt c_ocltid = 0
    occult_c(
        target1,
        shape1,
        frame1,
        target2,
        shape2,
        frame2,
        abcorr,
        observer,
        et,
        &c_ocltid
    )
    check_for_spice_error()
    return c_ocltid


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.int32_t, ndim=1, mode='c'] occult_v(
    const char* target1,
    const char* shape1,
    const char* frame1,
    const char* target2,
    const char* shape2,
    const char* frame2,
    const char* abcorr,
    const char* observer,
    ets: Double_N,
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.occult`

    Determines the occultation condition (not occulted, partially,
    etc.) of one target relative to another target as seen by
    an observer at a given time.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/occult_c.html

    :param target1: Name or ID of first target.
    :param shape1: Type of shape model used for first target.
    :param frame1: Body-fixed, body-centered frame for first body.
    :param target2: Name or ID of second target.
    :param shape2: Type of shape model used for second target.
    :param frame2: Body-fixed, body-centered frame for second body.
    :param abcorr: Aberration correction flag.
    :param observer: Name or ID of the observer.
    :param ets: Time of the observation (seconds past J2000).
    :return: Occultation identification code.
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # allocate output array
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_ocltids = np.empty(n, dtype=np.int32, order='C')
    cdef SpiceInt[::1] c_ocltids = p_ocltids
    with nogil:
        for i in range(n):
            occult_c(
                target1,
                shape1,
                frame1,
                target2,
                shape2,
                frame2,
                abcorr,
                observer,
                c_ets[i],
                &c_ocltids[i]
            )
    check_for_spice_error()
    return p_ocltids


def occult(
    target1: str | np.str_,
    shape1: str | np.str_,
    frame1: str | np.str_,
    target2: str | np.str_,
    shape2: str | np.str_,
    frame2: str | np.str_,
    abcorr: str | np.str_,
    observer: str | np.str_,
    et: float | float[::1]
    ) -> int | Int_N:
    """
    Determines the occultation condition (not occulted, partially,
    etc.) of one target relative to another target as seen by
    an observer at a given time.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/occult_c.html

    :param target1: Name or ID of first target.
    :param shape1: Type of shape model used for first target.
    :param frame1: Body-fixed, body-centered frame for first body.
    :param target2: Name or ID of second target.
    :param shape2: Type of shape model used for second target.
    :param frame2: Body-fixed, body-centered frame for second body.
    :param abcorr: Aberration correction flag.
    :param observer: Name or ID of the observer.
    :param et: Time(s) of the observation (seconds past J2000).
    :return: Occultation identification code.
    """
    if is_scalar(et):
        return occult_s(target1, shape1, frame1, target2, shape2, frame2, abcorr, observer, et)
    else:
        return occult_v(target1, shape1, frame1, target2, shape2, frame2, abcorr, observer, et)


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=1, mode='c'] oscelt_s(
    state: State,
    double et,
    double mu,
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.oscelt`

    Determine the set of osculating conic orbital elements that
    corresponds to the state (position, velocity) of a body at
    some epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/oscelt_c.html

    :param state: State of body at epoch of elements.
    :param et: Epoch of elements in ephemeris seconds past J2000.
    :param mu: Gravitational parameter (GM) of primary body in km**3/sec**2 units.
    :return: Equivalent conic elements in  km, rad, rad/sec units.
    """
    cdef const np.double_t[::1] c_state = _as_double_array(state, 1)
    if c_state.shape[0] != 6:
        raise ValueError(f'in oscelt_s, state vector had shape {c_state.shape[0]}, not 6 as expected')
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_elts = np.empty(8, dtype=np.double, order='C')
    cdef np.double_t[::1] c_elts = p_elts
    oscelt_c(
        &c_state[0],
        et,
        mu,
        &c_elts[0]
    )
    check_for_spice_error()
    return p_elts


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] oscelt_v(
    state: State_N,
    et: Double_N,
    double mu,
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.oscelt`

    Determine the set of osculating conic orbital elements that
    corresponds to the state (position, velocity) of a body at
    some epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/oscelt_c.html

    :param state: State of body at epoch of elements.
    :param et: Epoch of elements in ephemeris seconds past J2000.
    :param mu: Gravitational parameter (GM) of primary body in km**3/sec**2 units.
    :return: Equivalent conic elements in  km, rad, rad/sec units.
    """
    cdef const np.double_t[:,::1] c_state = _as_double_array(state, 2)
    cdef const np.double_t[::1] c_et = _as_double_array(et, 1)
    if c_state.shape[1] != 6:
        raise ValueError(f'in oscelt_v, state vector had shape {c_state.shape}, not Nx6 as expected')
    cdef Py_ssize_t i, n = c_state.shape[0]
    if c_et.shape[0] != n:
        raise ValueError(f'in oscelt_v, state and et vectors did not have the same length, state: {c_state.shape[0]} et: {c_et.shape[0]}')
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_elts = np.empty((n,8), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_elts = p_elts
    with nogil:
        for i in range(n):
            oscelt_c(
            &c_state[i, 0],
            c_et[i],
            mu,
            &c_elts[i, 0]
        )
    check_for_spice_error()
    return p_elts


cpdef oscelt(
    state: double[::1] | double[:,::1],
    et: float | double[::1],
    mu: float
    ):
    """
    Determine the set of osculating conic orbital elements that
    corresponds to the state (position, velocity) of a body at
    some epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/oscelt_c.html

    :param state: State of body at epoch of elements.
    :param et: Epoch of elements in ephemeris seconds past J2000.
    :param mu: Gravitational parameter (GM) of primary body in km**3/sec**2 units.
    :return: Equivalent conic elements in  km, rad, rad/sec units.
    """
    cdef Py_ssize_t ndim = _ndim(state)
    if ndim == 1:
        return oscelt_s(state, et, mu)
    elif ndim == 2:
        return oscelt_v(state, et, mu)
    else:
        raise RuntimeError(f'Oscelt provided wrong shape for state: {ndim}')

# P

@boundscheck(False)
cpdef np.ndarray[np.double_t, ndim=1, mode='c'] pgrrec_s(
    const char* body,
    double lon,
    double lat,
    double alt,
    double re,
    double f,
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.pgrrec`

    Convert planetographic coordinates to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/pgrrec_c.html

    :param body: Body with which coordinate system is associated.
    :param lon: Planetographic longitude of a point (radians).
    :param lat: Planetographic latitude of a point (radians).
    :param alt: Altitude of a point above reference spheroid.
    :param re: Equatorial radius of the reference spheroid.
    :param f: Flattening coefficient.
    :return: Rectangular coordinates of the point.
    """
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_rec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_rec = p_rec
    pgrrec_c(
        body,
        lon,
        lat,
        alt,
        re,
        f,
        &c_rec[0]
    )
    check_for_spice_error()
    return p_rec


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] pgrrec_v(
    const char* body,
    lon: Double_N,
    lat: Double_N,
    alt: Double_N,
    double re,
    double f,
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.pgrrec`

    Convert planetographic coordinates to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/pgrrec_c.html

    :param body: Body with which coordinate system is associated.
    :param lon: Planetographic longitude of each point (radians).
    :param lat: Planetographic latitude of each point (radians).
    :param alt: Altitude of each point above reference spheroid.
    :param re: Equatorial radius of the reference spheroid.
    :param f: Flattening coefficient.
    :return: Rectangular coordinates of the point.
    """
    cdef const np.double_t[::1] c_lon = _as_double_array(lon, 1)
    cdef Py_ssize_t i, n = c_lon.shape[0]
    cdef const np.double_t[::1] c_lat = _as_double_array(lat, 1)
    cdef const np.double_t[::1] c_alt = _as_double_array(alt, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_rec = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_rec = p_rec
    # TODO fix strides lookups below
    _check_same_len(n, c_lat.shape[0], "lon", "lat")
    _check_same_len(n, c_alt.shape[0], "lon", "alt")
    with nogil:
        for i in range(n):
            pgrrec_c(
                body,
                c_lon[i],
                c_lat[i],
                c_alt[i],
                re,
                f,  
                &c_rec[i, 0]
            )
    check_for_spice_error()
    return p_rec


def pckcov(
    const char* pck,
    int idcode,
    cover: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Find the coverage window for a specified reference frame in a
    specified binary PCK file.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/pckcov_c.html

    :param pck: Name of PCK file.
    :param idcode: Class ID code of PCK reference frame.
    :param cover: Window giving coverage for idcode; a new double cell of
        2000 elements if not given, else unioned with the new coverage.
    :return: coverage window for idcode
    """
    if cover is None:
        cover = stypes.SPICEDOUBLE_CELL(2000)
    cdef SpiceCell* c_cover = <SpiceCell*> _struct_ptr(cover, stypes.SpiceCell)
    cdef SpiceInt c_idcode = idcode
    with nogil:
        pckcov_c(pck, c_idcode, c_cover)
    check_for_spice_error()
    return cover


def pckfrm(
    const char* pck,
    ids: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Find the set of reference frame class ID codes of all frames
    in a specified binary PCK file.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/pckfrm_c.html

    :param pck: Name of PCK file.
    :param ids: Set of frame class ID codes of frames in the file; a new int
        cell of 1000 elements if not given, else the codes are added to it.
    :return: Set of frame class ID codes of frames in the file.
    """
    if ids is None:
        ids = stypes.SPICEINT_CELL(1000)
    cdef SpiceCell* c_ids = <SpiceCell*> _struct_ptr(ids, stypes.SpiceCell)
    with nogil:
        pckfrm_c(pck, c_ids)
    check_for_spice_error()
    return ids


def pgrrec(
    body: str | np.str_,
    lon: float | double[::1],
    lat: float | double[::1],
    alt: float | double[::1],
    re: float,
    f: float
    ) -> Vector | Geodetic_N:
    """
    Convert planetographic coordinates to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/pgrrec_c.html

    :param body: Body with which coordinate system is associated.
    :param lon: Planetographic longitude of a point (radians).
    :param lat: Planetographic latitude of a point (radians).
    :param alt: Altitude of a point above reference spheroid.
    :param re: Equatorial radius of the reference spheroid.
    :param f: Flattening coefficient.
    :return: Rectangular coordinates of the point.
    """
    cdef const char* c_body = body
    if is_scalar(lon):
        return pgrrec_s(c_body, lon, lat, alt, re, f)
    else:
        return pgrrec_v(c_body, lon, lat, alt, re, f)


cpdef double phaseq_s(
    double et,
    const char* target,
    const char* illmn,
    const char* obsrvr,
    const char* abcorr
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.phaseq`

    Compute the apparent phase angle for a target, observer,
    illuminator set of ephemeris objects.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/phaseq_c.html

    :param et: Ephemeris seconds past J2000 TDB.
    :param target: Target body name.
    :param illmn: Illuminating body name.
    :param obsrvr: Observer body.
    :param abcorr: Aberration correction flag.
    :return: Value of phase angle in radians.
    """
    cdef double c_phase = 0.0
    c_phase = phaseq_c(
        et,
        target,
        illmn,
        obsrvr,
        abcorr
    ) 
    check_for_spice_error()
    return c_phase


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=1, mode='c'] phaseq_v(
    et: Double_N,
    const char* target,
    const char* illmn,
    const char* obsrvr,
    const char* abcorr
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.phaseq`

    Compute the apparent phase angle for a target, observer,
    illuminator set of ephemeris objects.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/phaseq_c.html

    :param et: Ephemeris seconds past J2000 TDB.
    :param target: Target body name.
    :param illmn: Illuminating body name.
    :param obsrvr: Observer body.
    :param abcorr: Aberration correction flag.
    :return: Value of phase angle in radians.
    """
    cdef const np.double_t[::1] c_et = _as_double_array(et, 1)
    cdef Py_ssize_t i, n = c_et.shape[0]
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_phase = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_phase = p_phase
    # perform the call
    with nogil:
        for i in range(n):
            c_phase[i] = phaseq_c(
                c_et[i],
                target,
                illmn,
                obsrvr,
                abcorr
            ) 
    check_for_spice_error()
    return p_phase


def phaseq(
    et: float | double[::1] ,
    target : str | np.str_,
    illmn  : str | np.str_,
    obsrvr : str | np.str_,
    abcorr : str | np.str_
    ) -> float | Double_N:
    """
    Compute the apparent phase angle for a target, observer,
    illuminator set of ephemeris objects.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/phaseq_c.html

    :param et: Ephemeris seconds past J2000 TDB.
    :param target: Target body name.
    :param illmn: Illuminating body name.
    :param obsrvr: Observer body.
    :param abcorr: Aberration correction flag.
    :return: Value of phase angle in radians.
    """
    if is_scalar(et):
        return phaseq_s(et, target, illmn, obsrvr, abcorr)
    else:
        return phaseq_v(et, target, illmn, obsrvr, abcorr)


def pi() -> float:
    """
    Return the value of pi (the ratio of the circumference of
    a circle to its diameter).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/pi_c.html

    :return: value of pi.
    """
    return pi_c()


@boundscheck(False)
@wraparound(False)
def pxform_s(
    const char* fromstr,
    const char* tostr,
    double et
    ) -> Matrix_3:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.pxform`

    Return the matrix that transforms position vectors from one
    specified frame to another at a specified epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/pxform_c.html


    :param fromstr Name of the frame to transform from.
    :param tostr: Name of the frame to transform to.
    :param et: Epoch of the rotation matrix.
    :return: A rotation matrix.
    """
    # initialize c variables
    cdef double c_et = et
    cdef const char* c_fromstr = fromstr
    cdef const char* c_tostr = tostr
    # initialize output
    cdef np.ndarray[np.double_t, ndim=2, mode="c"] p_xrot = np.empty((3, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_xrot = p_xrot
    pxform_c(
        c_fromstr,
        c_tostr,
        c_et,
        <SpiceDouble (*)[3]> &c_xrot[0, 0]
    )
    check_for_spice_error()
    return p_xrot


@boundscheck(False)
@wraparound(False)
def pxform_v(
    const char* fromstr,
    const char* tostr,
    ets: Double_N
    ) -> Matrix_N_3:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.pxform`

    Return the matrix that transforms position vectors from one
    specified frame to another at a specified epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/pxform_c.html


    :param fromstr: Name of the frame to transform from.
    :param tostr: Name of the frame to transform to.
    :param ets: Epochs of the rotation matricies.
    :return: rotation matricies.
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef const char* c_fromstr = fromstr
    cdef const char* c_tostr = tostr
    # initialize output
    cdef np.ndarray[np.double_t, ndim=3, mode="c"] p_xrot = np.empty((n, 3, 3), dtype=np.double, order='C')
    cdef np.double_t[:, :, ::1] c_xrot = p_xrot
    with nogil:
        for i in range(n):
            pxform_c(
                c_fromstr,
                c_tostr,
                c_ets[i],
                <SpiceDouble (*)[3]> &c_xrot[i, 0, 0]
            )
    check_for_spice_error()
    return p_xrot


def pxform(
    fromstr: str | np.str_,
    tostr:   str | np.str_,
    et: float | float[::1]
    ) -> Matrix_3 | Matrix_N_3:
    """
    Return the matrix that transforms position vectors from one
    specified frame to another at a specified epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/pxform_c.html


    :param fromstr: Name of the frame to transform from.
    :param tostr: Name of the frame to transform to.
    :param et: Epoch of the rotation matrix.
    :return: A rotation matrix.
    """
    if is_scalar(et):
        return pxform_s(fromstr, tostr, et)
    else:
        return pxform_v(fromstr, tostr, et)


@boundscheck(False)
@wraparound(False)
def pxfrm2_s(
    const char* frame_from,
    const char* frame_to,
    double etfrom,
    double etto
    ) -> Matrix_3:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.pxfrm2`

    Return the 3x3 matrix that transforms position vectors from one
    specified frame at a specified epoch to another specified
    frame at another specified epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/pxfrm2_c.html

    :param frame_from: Name of the frame to transform from.
    :param frame_to: Name of the frame to transform to.
    :param etfrom: Evaluation time of frame_from.
    :param etto: Evaluation time of frame_to.
    :return: A position transformation matrix from frame_from to frame_to
    """
    cdef np.ndarray[np.double_t, ndim=2, mode="c"] p_rotate = np.empty((3, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_rotate = p_rotate
    pxfrm2_c(
        frame_from,
        frame_to,
        etfrom,
        etto,
        <SpiceDouble (*)[3]> &c_rotate[0, 0]
    )
    check_for_spice_error()
    return p_rotate


@boundscheck(False)
@wraparound(False)
def pxfrm2_v(
    const char* frame_from,
    const char* frame_to,
    etfroms: Double_N,
    ettos: Double_N
    ) -> Matrix_N_3:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.pxfrm2`

    Return the 3x3 matrices that transform position vectors from one
    specified frame at specified epochs to another specified
    frame at other specified epochs.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/pxfrm2_c.html

    :param frame_from: Name of the frame to transform from.
    :param frame_to: Name of the frame to transform to.
    :param etfroms: Evaluation times of frame_from.
    :param ettos: Evaluation times of frame_to.
    :return: Position transformation matrices from frame_from to frame_to
    """
    cdef const np.double_t[::1] c_etfroms = _as_double_array(etfroms, 1)
    cdef const np.double_t[::1] c_ettos = _as_double_array(ettos, 1)
    cdef Py_ssize_t i, n = c_etfroms.shape[0]
    _check_same_len(n, c_ettos.shape[0], "etfroms", "ettos")
    cdef np.ndarray[np.double_t, ndim=3, mode="c"] p_rotate = np.empty((n, 3, 3), dtype=np.double, order='C')
    cdef np.double_t[:, :, ::1] c_rotate = p_rotate
    with nogil:
        for i in range(n):
            pxfrm2_c(
                frame_from,
                frame_to,
                c_etfroms[i],
                c_ettos[i],
                <SpiceDouble (*)[3]> &c_rotate[i, 0, 0]
            )
    check_for_spice_error()
    return p_rotate


def pxfrm2(
    frame_from: str | np.str_,
    frame_to: str | np.str_,
    etfrom: float | float[::1],
    etto: float | float[::1]
    ) -> Matrix_3 | Matrix_N_3:
    """
    Return the 3x3 matrix that transforms position vectors from one
    specified frame at a specified epoch to another specified
    frame at another specified epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/pxfrm2_c.html

    :param frame_from: Name of the frame to transform from.
    :param frame_to: Name of the frame to transform to.
    :param etfrom: Evaluation time(s) of frame_from.
    :param etto: Evaluation time(s) of frame_to.
    :return: A position transformation matrix from frame_from to frame_to
    """
    if is_scalar(etfrom):
        return pxfrm2_s(frame_from, frame_to, etfrom, etto)
    else:
        return pxfrm2_v(frame_from, frame_to, etfrom, etto)

# Q


cpdef str qcktrc(
    int tracelen
    ):
    """
    Return a string containing a traceback.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/qcktrc_c.html

    :param tracelen: Maximum length of output traceback string.
    :return: A traceback string.
    """
    cdef int c_tracelen = tracelen
    cdef Py_ssize_t length = _default_len_out
    # qcktrc_c needs room for one character plus the null terminator; with less
    # it returns without writing to trace at all
    if c_tracelen < 2:
        raise ValueError("tracelen must be at least 2")
    # zero-filled so the buffer is always null-terminated
    cdef char* c_tracestr = <char*> calloc(tracelen, sizeof(char))
    if c_tracestr == NULL:
        raise MemoryError("Unable to allocate memory for traceback string in qcktrc.")
    try:
        qcktrc_c(
            c_tracelen,
            c_tracestr
        )
        length = strlen(c_tracestr)
        p_tracestr = PyUnicode_DecodeUTF8(c_tracestr, length, "strict")
        return p_tracestr
    finally:
        free(c_tracestr)

# R
@boundscheck(False)
cpdef np.ndarray[np.double_t, ndim=1, mode='c'] radrec_s(
    inrange: float, 
    ra: float, 
    dec: float
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.radrec`

    Convert from range, right ascension, and declination to rectangular
    coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/radrec_c.html

    :param inrange: Distance of a point from the origin.
    :param ra: Right ascension of point in radians.
    :param dec: Declination of point in radians.
    :return: Rectangular coordinates of the point.
    """
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_rec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_rec = p_rec
    radrec_c(
        inrange, 
        ra, 
        dec, 
        &c_rec[0],
    )
    return p_rec


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] radrec_v(
    inrange: Double_N, 
    ra: Double_N, 
    dec: Double_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.radrec`

    Convert from range, right ascension, and declination to rectangular
    coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/radrec_c.html

    :param inrange: Distance of a point from the origin.
    :param ra: Right ascension of point in radians.
    :param dec: Declination of point in radians.
    :return: Rectangular coordinates of the point.
    """
    cdef const np.double_t[::1] c_range = _as_double_array(inrange, 1)
    cdef Py_ssize_t i, n = c_range.shape[0]
    cdef const np.double_t[::1] c_ra = _as_double_array(ra, 1)
    cdef const np.double_t[::1] c_dec = _as_double_array(dec, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_rec = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_rec = p_rec
    # TODO fix strides lookups below
    _check_same_len(n, c_ra.shape[0], "inrange", "ra")
    _check_same_len(n, c_dec.shape[0], "inrange", "dec")
    with nogil:
        for i in range(n):
            radrec_c(
                c_range[i], 
                c_ra[i], 
                c_dec[i], 
                &c_rec[i, 0]
            )
    return p_rec


def radrec(
    inrange: float | double[::1], 
    ra: float | double[::1], 
    dec: float | double[::1]
    ) -> Vector | Rectangular_N:
    """
    Convert from range, right ascension, and declination to rectangular
    coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/radrec_c.html

    :param inrange: Distance of a point from the origin.
    :param ra: Right ascension of point in radians.
    :param dec: Declination of point in radians.
    :return: Rectangular coordinates of the point.
    """
    if is_scalar(inrange):
        return radrec_s(inrange, ra, dec)
    else:
        return radrec_v(inrange, ra, dec)


@boundscheck(False)
cpdef tuple[double, double, double] recazl_s(
    rectan: Vector,
    SpiceBoolean azccw,
    SpiceBoolean elplsz
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.recazl`

    Convert rectangular coordinates of a point to range, azimuth and
    elevation.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recazl_c.html

    :param rectan: Rectangular coordinates of a point.
    :param azccw: Flag indicating how Azimuth is measured.
    :param elplsz: Flag indicating how Elevation is measured.
    :return:
            Distance of the point from the origin,
            Azimuth in radians,
            Elevation in radians.
    """
    cdef const double[::1] rectan_arr = _as_double_array(rectan, 1)
    _check_dim(rectan_arr.shape[0], 3, "rectan")
    cdef const double* c_rectan = &rectan_arr[0]
    cdef double orange = 0.0
    cdef double az = 0.0
    cdef double el = 0.0
    recazl_c(
        c_rectan, 
        <SpiceBoolean> azccw, 
        <SpiceBoolean> elplsz, 
        &orange,
        &az,
        &el
    )
    return orange, az, el


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] recazl_v(
    rectan: Rectangular_N, 
    const SpiceBoolean azccw, 
    const SpiceBoolean elplsz
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.recazl`

    Convert rectangular coordinates points to range, azimuth and
    elevation.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recazl_c.html

    :param rectan: Rectangular coordinates of points.
    :param azccw: Flag indicating how Azimuth is measured.
    :param elplsz: Flag indicating how Elevation is measured.
    :return:
            Distance of the point from the origin,
            Azimuth in radians,
            Elevation in radians.
    """
    cdef const double[:,::1] c_rectan = _as_double_array(rectan, 2)
    _check_dim(c_rectan.shape[1], 3, "rectan")
    cdef Py_ssize_t i, n = c_rectan.shape[0]
    cdef SpiceBoolean c_azccw  = <SpiceBoolean> azccw 
    cdef SpiceBoolean c_elplsz = <SpiceBoolean> elplsz
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_azl = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_azl = p_azl
    # TODO fix strides lookups below
    with nogil:
        for i in range(n):
            recazl_c(
                &c_rectan[i, 0], 
                c_azccw,
                c_elplsz, 
                &c_azl[i, 0],
                &c_azl[i, 1],
                &c_azl[i, 2]
            )
    return p_azl


def recazl(
    rectan: double[::1] | double[:,::1], 
    azccw: bool | SpiceBoolean, 
    elplsz: bool | SpiceBoolean
    ) -> tuple[float, float, float] | Rectangular_N:
    """
    Convert rectangular coordinates points to range, azimuth and
    elevation.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recazl_c.html

    :param rectan: Rectangular coordinates of points.
    :param azccw: Flag indicating how Azimuth is measured.
    :param elplsz: Flag indicating how Elevation is measured.
    :return:
            Distance of the point from the origin,
            Azimuth in radians,
            Elevation in radians.
    """
    cdef Py_ssize_t ndim = _ndim(rectan)
    if ndim == 1:
        return recazl_s(rectan, azccw, elplsz)
    elif ndim == 2:
        return recazl_v(rectan, azccw, elplsz)
    else:
        raise RuntimeError(f'Rectan provided wrong shape of {ndim}')


@boundscheck(False)
cpdef tuple[double, double, double] reccyl_s(
    rectan: Vector
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.reccyl`

    Convert from rectangular to cylindrical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/reccyl_c.html

    :param rectan: Rectangular coordinates of a point.
    :return:
            Distance from z axis,
            Angle (radians) from xZ plane,
            Height above xY plane.
    """
    cdef const double[::1] rectan_arr = _as_double_array(rectan, 1)
    _check_dim(rectan_arr.shape[0], 3, "rectan")
    cdef const double* c_rectan = &rectan_arr[0]
    cdef double r = 0.0
    cdef double clon = 0.0
    cdef double z = 0.0
    reccyl_c(
        c_rectan, 
        &r,
        &clon,
        &z
    )
    return r, clon, z


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] reccyl_v(
    rectan: Rectangular_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.reccyl`

    Convert from rectangular to cylindrical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/reccyl_c.html

    :param rectan: Rectangular coordinates of a point.
    :return:
            Distance from z axis,
            Angle (radians) from xZ plane,
            Height above xY plane.
    """
    cdef const double[:,::1] c_rectan = _as_double_array(rectan, 2)
    _check_dim(c_rectan.shape[1], 3, "rectan")
    cdef Py_ssize_t i, n = c_rectan.shape[0]
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_cyl = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_cyl = p_cyl
    # TODO fix strides lookups below
    with nogil:
        for i in range(n):
            reccyl_c(
                &c_rectan[i, 0],  
                &c_cyl[i, 0],
                &c_cyl[i, 1],
                &c_cyl[i, 2]
            )
    return p_cyl


def reccyl(
    rectan: double[::1] | double[:,::1]
    ) -> tuple[float, float, float] | Cylindrical_N:
    """
    Convert from rectangular to cylindrical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/reccyl_c.html

    :param rectan: Rectangular coordinates of a point.
    :return:
            Distance from z axis,
            Angle (radians) from xZ plane,
            Height above xY plane.
    """
    cdef Py_ssize_t ndim = _ndim(rectan)
    if ndim == 1:
        return reccyl_s(rectan)
    elif ndim == 2:
        return reccyl_v(rectan)
    else:
        raise RuntimeError(f'Rectan provided wrong shape of {ndim}')


@boundscheck(False)
cpdef tuple[double, double, double] recgeo_s(
    rectan: Vector,
    double re,
    double f,
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.recgeo`

    Convert from rectangular coordinates to geodetic coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recgeo_c.html

    :param rectan: Rectangular coordinates of a point.
    :param re: Equatorial radius of the reference spheroid.
    :param f: Flattening coefficient.
    :return:
            Geodetic longitude (radians),
            Geodetic latitude (radians),
            Altitude above reference spheroid
    """
    cdef const double[::1] rectan_arr = _as_double_array(rectan, 1)
    _check_dim(rectan_arr.shape[0], 3, "rectan")
    cdef const double* c_rectan = &rectan_arr[0]
    cdef double lon = 0.0
    cdef double lat = 0.0
    cdef double alt = 0.0
    recgeo_c(
        c_rectan, 
        re,
        f,
        &lon,
        &lat,
        &alt
    )
    check_for_spice_error()
    return lon, lat, alt


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] recgeo_v(
    rectan: Rectangular_N,
    double re,
    double f,
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.recgeo`

    Convert from rectangular coordinates to geodetic coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recgeo_c.html

    :param rectan: Rectangular coordinates of a point.
    :param re: Equatorial radius of the reference spheroid.
    :param f: Flattening coefficient.
    :return:
            Geodetic longitude (radians),
            Geodetic latitude (radians),
            Altitude above reference spheroid
    """
    cdef const double[:,::1] c_rectan = _as_double_array(rectan, 2)
    _check_dim(c_rectan.shape[1], 3, "rectan")
    cdef Py_ssize_t i, n = c_rectan.shape[0]
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_geo = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_geo = p_geo
    # TODO fix strides lookups below
    with nogil:
        for i in range(n):
            recgeo_c(
                &c_rectan[i, 0],
                re,
                f,  
                &c_geo[i, 0],
                &c_geo[i, 1],
                &c_geo[i, 2]
            )
    check_for_spice_error()
    return p_geo


def recgeo(
    rectan: double[::1] | double[:,::1],
    re: float,
    f: float,
    ) -> tuple[float, float, float] | Geodetic_N:
    """
    Convert from rectangular coordinates to geodetic coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recgeo_c.html

    :param rectan: Rectangular coordinates of a point.
    :param re: Equatorial radius of the reference spheroid.
    :param f: Flattening coefficient.
    :return:
            Geodetic longitude (radians),
            Geodetic latitude (radians),
            Altitude above reference spheroid
    """
    cdef Py_ssize_t ndim = _ndim(rectan)
    if ndim == 1:
        return recgeo_s(rectan, re, f)
    elif ndim == 2:
        return recgeo_v(rectan, re, f)
    else:
        raise RuntimeError(f'Rectan provided wrong shape of {ndim}')


@boundscheck(False)
cpdef tuple[double, double, double] reclat_s(
    rectan: Vector
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.reclat`

    Convert from rectangular coordinates to latitudinal coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/reclat_c.html

    :param rectan: Rectangular coordinates of a point.
    :return: Distance from the origin, Longitude in radians, Latitude in radians
    """
    cdef const double[::1] rectan_arr = _as_double_array(rectan, 1)
    _check_dim(rectan_arr.shape[0], 3, "rectan")
    cdef const double* c_rectan = &rectan_arr[0]
    cdef double radius = 0.0
    cdef double lon = 0.0
    cdef double lat = 0.0
    reclat_c(
        c_rectan, 
        &radius,
        &lon,
        &lat
    )
    return radius, lon, lat


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] reclat_v(
    rectan: Rectangular_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.reclat`

    Convert from rectangular coordinates to latitudinal coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/reclat_c.html

    :param rectan: Rectangular coordinates of a point.
    :return: Distance from the origin, Longitude in radians, Latitude in radians
    """
    cdef const double[:,::1] c_rectan = _as_double_array(rectan, 2)
    _check_dim(c_rectan.shape[1], 3, "rectan")
    cdef Py_ssize_t i, n = c_rectan.shape[0]
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_lat = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_lat = p_lat
    # TODO fix strides lookups below
    with nogil:
        for i in range(n):
            reclat_c(
                &c_rectan[i, 0],  
                &c_lat[i, 0],
                &c_lat[i, 1],
                &c_lat[i, 2]
            )
    return p_lat


def reclat(
    rectan: double[::1] | double[:,::1]
    ) -> tuple[float, float, float] | Latitudinal_N:
    """
    Convert from rectangular coordinates to latitudinal coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/reclat_c.html

    :param rectan: Rectangular coordinates of a point.
    :return: Distance from the origin, Longitude in radians, Latitude in radians
    """
    cdef Py_ssize_t ndim = _ndim(rectan)
    if ndim == 1:
        return reclat_s(rectan)
    elif ndim == 2:
        return reclat_v(rectan)
    else:
        raise RuntimeError(f'Rectan provided wrong shape of {ndim}')


@boundscheck(False)
cpdef tuple[double, double, double] recpgr_s(
    const char* body,
    rectan: Vector,
    double re,
    double f,
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.recpgr`

    Convert rectangular coordinates to planetographic coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recpgr_c.html

    :param body: Body with which coordinate system is associated.
    :param rectan: Rectangular coordinates of a point.
    :param re: Equatorial radius of the reference spheroid.
    :param f: Flattening coefficient.
    :return:
            Planetographic longitude (radians),
            Planetographic latitude (radians),
            Altitude above reference spheroid
    """
    cdef const double[::1] rectan_arr = _as_double_array(rectan, 1)
    _check_dim(rectan_arr.shape[0], 3, "rectan")
    cdef const double* c_rectan = &rectan_arr[0]
    cdef double lon = 0.0
    cdef double lat = 0.0
    cdef double alt = 0.0
    # recpgr_c declares rectan non-const although it only reads it
    recpgr_c(
        body,
        <SpiceDouble *> c_rectan, 
        re,
        f,
        &lon,
        &lat,
        &alt
    )
    check_for_spice_error()
    return lon, lat, alt


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] recpgr_v(
    const char* body,
    rectan: Rectangular_N,
    double re,
    double f,
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.recpgr`

    Convert rectangular coordinates to planetographic coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recpgr_c.html

    :param body: Body with which coordinate system is associated.
    :param rectan: Rectangular coordinates of a point.
    :param re: Equatorial radius of the reference spheroid.
    :param f: Flattening coefficient.
    :return:
            Planetographic longitude (radians),
            Planetographic latitude (radians),
            Altitude above reference spheroid
    """
    cdef const double[:,::1] c_rectan = _as_double_array(rectan, 2)
    _check_dim(c_rectan.shape[1], 3, "rectan")
    cdef Py_ssize_t i, n = c_rectan.shape[0]
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_pgr = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_pgr = p_pgr
    # TODO fix strides lookups below
    with nogil:
        for i in range(n):
            # recpgr_c declares rectan non-const although it only reads it
            recpgr_c(
                body,
                <SpiceDouble *> &c_rectan[i, 0],
                re,
                f,  
                &c_pgr[i, 0],
                &c_pgr[i, 1],
                &c_pgr[i, 2]
            )
    check_for_spice_error()
    return p_pgr


def recpgr(
    body: str | np.str_,
    rectan: double[::1] | double[:,::1],
    re: float,
    f: float,
    ) -> tuple[float, float, float] | Planetographic_N:
    """
    Convert rectangular coordinates to planetographic coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recpgr_c.html

    :param body: Body with which coordinate system is associated.
    :param rectan: Rectangular coordinates of a/the point(s).
    :param re: Equatorial radius of the reference spheroid.
    :param f: Flattening coefficient.
    :return:
            Planetographic longitude (radians),
            Planetographic latitude (radians),
            Altitude above reference spheroid
    """
    cdef Py_ssize_t ndim = _ndim(rectan)
    if ndim == 1:
        return recpgr_s(body, rectan, re, f)
    elif ndim == 2:
        return recpgr_v(body, rectan, re, f)
    else:
        raise RuntimeError(f'Rectan provided wrong shape of {ndim}')


@boundscheck(False)
cpdef tuple[double, double, double] recrad_s(
    rectan: Vector
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.recrad`

    Convert rectangular coordinates to range, right ascension, and declination.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recrad_c.html

    :param rectan: Rectangular coordinates of a point.
    :return:
            Distance of the point from the origin,
            Right ascension in radians,
            Declination in radians
    """
    cdef const double[::1] rectan_arr = _as_double_array(rectan, 1)
    _check_dim(rectan_arr.shape[0], 3, "rectan")
    cdef const double* c_rectan = &rectan_arr[0]
    cdef double orange = 0.0
    cdef double ra = 0.0
    cdef double dec = 0.0
    recrad_c(
        c_rectan, 
        &orange,
        &ra,
        &dec
    )
    return orange, ra, dec


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] recrad_v(
    rectan: Rectangular_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.recrad`

    Convert rectangular coordinates to range, right ascension, and declination.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recrad_c.html

    :param rectan: Rectangular coordinates of a point.
    :return:
            Distance of the point from the origin,
            Right ascension in radians,
            Declination in radians
    """
    cdef const double[:,::1] c_rectan = _as_double_array(rectan, 2)
    _check_dim(c_rectan.shape[1], 3, "rectan")
    cdef Py_ssize_t i, n = c_rectan.shape[0]
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_rad = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_rad = p_rad
    # TODO fix strides lookups below
    with nogil:
        for i in range(n):
            recrad_c(
                &c_rectan[i, 0],  
                &c_rad[i, 0],
                &c_rad[i, 1],
                &c_rad[i, 2]
            )
    return p_rad


def recrad(
    rectan: double[::1] | double[:,::1]
    ) -> tuple[float, float, float] | Vector_N:
    """
    Convert rectangular coordinates to range, right ascension, and declination.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recrad_c.html

    :param rectan: Rectangular coordinates of a point.
    :return:
            Distance of the point from the origin,
            Right ascension in radians,
            Declination in radians
    """
    cdef Py_ssize_t ndim = _ndim(rectan)
    if ndim == 1:
        return recrad_s(rectan)
    elif ndim == 2:
        return recrad_v(rectan)
    else:
        raise RuntimeError(f'Rectan provided wrong shape of {ndim}')


@boundscheck(False)
cpdef tuple[double, double, double] recsph_s(
    rectan: Vector
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.recsph`

    Convert from rectangular coordinates to spherical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recrad_c.html

    :param rectan: Rectangular coordinates of a point.
    :return:
            Distance from the origin,
            Angle from the positive Z-axis,
            Longitude in radians.
    """
    cdef const double[::1] rectan_arr = _as_double_array(rectan, 1)
    _check_dim(rectan_arr.shape[0], 3, "rectan")
    cdef const double* c_rectan = &rectan_arr[0]
    cdef double r = 0.0
    cdef double colat = 0.0
    cdef double slon = 0.0
    recsph_c(
        c_rectan, 
        &r,
        &colat,
        &slon
    )
    return r, colat, slon


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] recsph_v(
    rectan: Rectangular_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.recsph`

    Convert from rectangular coordinates to spherical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recrad_c.html

    :param rectan: Rectangular coordinates of a point.
    :return:
            Distance from the origin,
            Angle from the positive Z-axis,
            Longitude in radians.
    """
    cdef const double[:,::1] c_rectan = _as_double_array(rectan, 2)
    _check_dim(c_rectan.shape[1], 3, "rectan")
    cdef Py_ssize_t i, n = c_rectan.shape[0]
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_sph = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_sph = p_sph
    # TODO fix strides lookups below
    with nogil:
        for i in range(n):
            recsph_c(
                &c_rectan[i, 0],  
                &c_sph[i, 0],
                &c_sph[i, 1],
                &c_sph[i, 2]
            )
    return p_sph


def recsph(
    rectan: double[::1] | double[:,::1]
    ) -> tuple[float, float, float] | Spherical_N:
    """
    Convert from rectangular coordinates to spherical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/recrad_c.html

    :param rectan: Rectangular coordinates of a point.
    :return:
            Distance from the origin,
            Angle from the positive Z-axis,
            Longitude in radians.
    """
    cdef Py_ssize_t ndim = _ndim(rectan)
    if ndim == 1:
        return recsph_s(rectan)
    elif ndim == 2:
        return recsph_v(rectan)
    else:
        raise RuntimeError(f'Rectan provided wrong shape of {ndim}')


cpdef void reset() noexcept:
    """
    Reset the SPICE error status to a value of "no error."
    As a result, the status routine, :py:meth:`~spiceypy.cyice.cyice.failed`, will return a value
    of False

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/reset_c.html

    """
    reset_c()


def rpd() -> float:
    """
    Return the number of radians per degree.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/rpd_c.html

    :return: The number of radians per degree, pi/180.
    """
    return rpd_c()


# S
def scdecd_s(
    int sc,
    double sclkdp
    ) -> str:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.scdecd`

    Convert double precision encoding of spacecraft clock time into
    a character representation.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/scdecd_c.html

    :param sc: NAIF spacecraft identification code.
    :param sclkdp: Encoded representation of a spacecraft clock count.
    :return: Character representation of a clock count.
    """
    cdef int c_sc = sc
    cdef double c_sclkdp = sclkdp
    cdef char[_default_len_out] c_buffer
    scdecd_c(
        c_sc,
        c_sclkdp,
        _default_len_out,
        &c_buffer[0]
    )
    check_for_spice_error()
    p_clkout = PyUnicode_DecodeUTF8(c_buffer, strlen(c_buffer), "strict")
    return p_clkout


@boundscheck(False)
@wraparound(False)
def scdecd_v(
    int sc,
    sclkdps: Double_N
    ) -> String_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.scdecd`

    Convert double precision encoding of spacecraft clock time into
    a character representation.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/scdecd_c.html

    :param sc: NAIF spacecraft identification code.
    :param sclkdps: Encoded representations of a spacecraft clock count.
    :return: Character representation of a clock count.
    """
    cdef int c_sc = sc
    cdef const np.double_t[::1] c_sclkdps = _as_double_array(sclkdps, 1)
    cdef Py_ssize_t i, n = c_sclkdps.shape[0]
    # initialize output arrays
    cdef np.ndarray[np.uint8_t, ndim=2, mode='c'] p_sclkchs = np.zeros((n, _default_len_out), dtype=np.uint8, order='C')
    cdef np.uint8_t[:, ::1] c_sclkchs = p_sclkchs
    with nogil:
        for i in range(n):
            scdecd_c(
                c_sc,
                c_sclkdps[i],
                _default_len_out,
                <char*> &c_sclkchs[i, 0]
            )
    check_for_spice_error()
    # return values
    py_sclkchs = _c_string_rows_to_unicode(p_sclkchs)
    return py_sclkchs


def scdecd(
    sc: int,
    sclkdp: float | float[::1]
    ) -> str | String_N:
    """
    Convert double precision encoding of spacecraft clock time into
    a character representation.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/scdecd_c.html

    :param sc: NAIF spacecraft identification code.
    :param sclkdp: Encoded representation of a spacecraft clock count.
    :return: Character representation of a clock count.
    """
    if is_scalar(sclkdp):
        return scdecd_s(sc, sclkdp)
    else:
        return scdecd_v(sc, sclkdp)


def scencd_s(
    int sc,
    const char* sclkch
    ) -> float:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.scencd`

    Encode character representation of spacecraft clock time into a
    double precision number.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/scencd_c.html

    :param sc: NAIF spacecraft identification code.
    :param sclkch: Character representation of a spacecraft clock.
    :return: Encoded representation of the clock count.
    """
    cdef int c_sc = sc
    cdef double c_sclkdp = 0.0
    scencd_c(
        c_sc,
        sclkch,
        &c_sclkdp
    )
    check_for_spice_error()
    return c_sclkdp


@boundscheck(False)
@wraparound(False)
def scencd_v(
    int sc,
    np.ndarray sclkchs
    ) -> Double_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.scencd`

    Encode character representation of spacecraft clock time into a
    double precision number.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/scencd_c.html

    :param sc: NAIF spacecraft identification code.
    :param sclkchs: Character representations of a spacecraft clock.
    :return: Encoded representations of the clock count.
    """
    if sclkchs.ndim != 1:
        raise ValueError(f'in scencd_v, sclkchs had ndim {sclkchs.ndim}, expected a 1-D array of strings')
    cdef int c_sc = sc
    cdef Py_ssize_t i, n = sclkchs.shape[0]
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_sclkdps = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_sclkdps = p_sclkdps
    # one null-terminated row per string, owned by the buffer
    cdef const unsigned char[:, ::1] c_rows = _c_string_rows(sclkchs)
    with nogil:
        for i in range(n):
            scencd_c(
                c_sc,
                <const char*> &c_rows[i, 0],
                &c_sclkdps[i]
            )
    check_for_spice_error()
    return p_sclkdps


def scencd(
    sc: int,
    sclkch: str | String_N
    ) -> float | Double_N:
    """
    Encode character representation of spacecraft clock time into a
    double precision number.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/scencd_c.html

    :param sc: NAIF spacecraft identification code.
    :param sclkch: Character representation of a spacecraft clock.
    :return: Encoded representation of the clock count.
    """
    s = scalar_string(sclkch)
    if s is not None:
        return scencd_s(sc, s)
    else:
        return scencd_v(sc, sclkch)


def sce2c_s(
    int sc,
    double et
    ) -> float:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.sce2c`

    Convert ephemeris seconds past J2000 (ET) to continuous encoded
    spacecraft clock "ticks".  Non-integral tick values may be
    returned.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sce2c_c.html

    :param sc: NAIF spacecraft ID code.
    :param et: Ephemeris time, seconds past J2000 TDB.
    :return:
            SCLK, encoded as ticks since spacecraft clock start.
            sclkdp need not be integral.
    """
    cdef int c_sc = sc
    cdef double c_et = et
    cdef double c_sclkdp = 0.0
    sce2c_c(
        c_sc,
        c_et,
        &c_sclkdp
    )
    check_for_spice_error()
    return c_sclkdp


@boundscheck(False)
@wraparound(False)
def sce2c_v(
    int sc,
    ets: Double_N
) -> Double_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.sce2c`

    Convert ephemeris seconds past J2000 (ET) to continuous encoded
    spacecraft clock "ticks".  Non-integral tick values may be
    returned.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sce2c_c.html

    :param sc: NAIF spacecraft ID code.
    :param ets: Ephemeris times, seconds past J2000 TDB.
    :return:
            SCLK, encoded as ticks since spacecraft clock start.
            sclkdp need not be integral.
    """
    cdef int c_sc = sc
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_sclkdps = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_sclkdps = p_sclkdps
    with nogil:
        for i in range(n):
            sce2c_c(
                c_sc,
                c_ets[i],
                &c_sclkdps[i]
            )
    check_for_spice_error()
    return p_sclkdps


def sce2c(
    sc: int,
    et: float | float[::1]
    ) -> float | Double_N:
    """
    Convert ephemeris seconds past J2000 (ET) to continuous encoded
    spacecraft clock "ticks".  Non-integral tick values may be
    returned.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sce2c_c.html

    :param sc: NAIF spacecraft ID code.
    :param et: Ephemeris time, seconds past J2000 TDB.
    :return:
            SCLK, encoded as ticks since spacecraft clock start.
            sclkdp need not be integral.
    """
    if is_scalar(et):
        return sce2c_s(sc, et)
    else:
        return sce2c_v(sc, et)


def sce2s_s(
    int sc,
    double et
    ) -> str:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.sce2s`

    Convert an epoch specified as ephemeris seconds past J2000 (ET) to a
    character string representation of a spacecraft clock value (SCLK).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sce2s_c.html

    :param sc: NAIF spacecraft clock ID code.
    :param et: Ephemeris time, specified as seconds past J2000 TDB.
    :return: An SCLK string.
    """
    cdef int c_sc = sc
    cdef double c_et = et
    cdef char[_default_len_out] c_buffer
    sce2s_c(
        c_sc,
        c_et,
        _default_len_out,
        &c_buffer[0]
    )
    check_for_spice_error()
    p_sclks = PyUnicode_DecodeUTF8(c_buffer, strlen(c_buffer), "strict")
    return p_sclks


@boundscheck(False)
@wraparound(False)
def sce2s_v(
    int sc,
    ets: Double_N
    ) -> String_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.sce2s`

    Convert an epoch specified as ephemeris seconds past J2000 (ET) to a
    character string representation of a spacecraft clock value (SCLK).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sce2s_c.html

    :param sc: NAIF spacecraft clock ID code.
    :param ets: Ephemeris times, specified as seconds past J2000 TDB.
    :param lenout: Maximum length of output string.
    :return: An SCLK string.
    """
    cdef int c_sc = sc
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # initialize output arrays
    cdef np.ndarray[np.uint8_t, ndim=2, mode='c'] p_sclkchs = np.zeros((n, _default_len_out), dtype=np.uint8, order='C')
    cdef np.uint8_t[:, ::1] c_sclkchs = p_sclkchs
    with nogil:
        for i in range(n):
            sce2s_c(
                c_sc,
                c_ets[i],
                _default_len_out,
                <char*> &c_sclkchs[i, 0]
            )
    check_for_spice_error()
    # return values
    py_sclkchs = _c_string_rows_to_unicode(p_sclkchs)
    return py_sclkchs


def sce2s(
    sc: int,
    et: float | float[::1]
    ) -> str | String_N:
    """
    Convert an epoch specified as ephemeris seconds past J2000 (ET) to a
    character string representation of a spacecraft clock value (SCLK).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sce2s_c.html

    :param sc: NAIF spacecraft clock ID code.
    :param et: Ephemeris time, specified as seconds past J2000 TDB.
    :return: An SCLK string.
    """
    if is_scalar(et):
        return sce2s_s(sc, et)
    else:
        return sce2s_v(sc, et)


def scs2e_s(
    int sc,
    const char* sclkch
    ) -> float:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.scs2e`

    Convert a spacecraft clock string to ephemeris seconds past J2000 (ET).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/scs2e_c.html

    :param sc: NAIF integer code for a spacecraft.
    :param sclkch: An SCLK string.
    :return: Ephemeris time, seconds past J2000.
    """
    cdef int c_sc = sc
    cdef double c_et = 0.0
    scs2e_c(
        c_sc,
        sclkch,
        &c_et
    )
    check_for_spice_error()
    return c_et


@boundscheck(False)
@wraparound(False)
def scs2e_v(
    int sc,
    np.ndarray sclkchs
    ) -> Double_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.scs2e`

    Convert a spacecraft clock string to ephemeris seconds past J2000 (ET).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/scs2e_c.html

    :param sc: NAIF integer code for a spacecraft.
    :param sclkchs: SCLK strings.
    :return: Ephemeris time, seconds past J2000.
    """
    if sclkchs.ndim != 1:
        raise ValueError(f'in scs2e_v, sclkchs had ndim {sclkchs.ndim}, expected a 1-D array of strings')
    cdef int c_sc = sc
    cdef Py_ssize_t i, n = sclkchs.shape[0]
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_ets = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_ets = p_ets
    # one null-terminated row per string, owned by the buffer
    cdef const unsigned char[:, ::1] c_rows = _c_string_rows(sclkchs)
    with nogil:
        for i in range(n):
            scs2e_c(
                c_sc,
                <const char*> &c_rows[i, 0],
                &c_ets[i]
            )
    check_for_spice_error()
    return p_ets


def scs2e(
    sc: int,
    sclkch: str | np.ndarray
    ) -> float | Double_N:
    """
    Convert a spacecraft clock string to ephemeris seconds past J2000 (ET).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/scs2e_c.html

    :param sc: NAIF integer code for a spacecraft.
    :param sclkch: An SCLK string.
    :return: Ephemeris time, seconds past J2000.
    """
    s = scalar_string(sclkch)
    if s is not None:
        return scs2e_s(sc, s)
    else:
        return scs2e_v(sc, sclkch)


def sct2e_s(
    int sc,
    double sclkdp
    ) -> float:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.sct2e`

    Convert encoded spacecraft clock ("ticks") to ephemeris
    seconds past J2000 (ET).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sct2e_c.html

    :param sc: NAIF spacecraft ID code.
    :param sclkdp: SCLK, encoded as ticks since spacecraft clock start.
    :return: Ephemeris time, seconds past J2000.
    """
    cdef double c_sclkdp = sclkdp
    cdef int c_sc = sc
    cdef double et = 0.0
    sct2e_c(
        c_sc,
        c_sclkdp,
        &et
    )
    check_for_spice_error()
    return et


@boundscheck(False)
@wraparound(False)
def sct2e_v(
    int sc,
    sclkdps: Double_N
    ) -> Double_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.sct2e`

    Convert encoded spacecraft clock ("ticks") to ephemeris
    seconds past J2000 (ET).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sct2e_c.html

    :param sc: NAIF spacecraft ID code.
    :param sclkdps: SCLKs, encoded as ticks since spacecraft clock start.
    :return: Ephemeris time, seconds past J2000.
    """
    cdef int c_sc = sc
    cdef const np.double_t[::1] c_sclkdps = _as_double_array(sclkdps, 1)
    cdef Py_ssize_t i, n = c_sclkdps.shape[0]
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_ets = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_ets = p_ets
    with nogil:
        for i in range(n):
            sct2e_c(
                c_sc,
                c_sclkdps[i],
                &c_ets[i]
            )
    check_for_spice_error()
    return p_ets


def sct2e(
    sc: int,
    sclkdp: float | float[::1]
    ) -> float | Double_N:
    """
    Convert encoded spacecraft clock ("ticks") to ephemeris
    seconds past J2000 (ET).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sct2e_c.html

    :param sc: NAIF spacecraft ID code.
    :param sclkdp: SCLK, encoded as ticks since spacecraft clock start.
    :return: Ephemeris time, seconds past J2000.
    """
    if is_scalar(sclkdp):
        return sct2e_s(sc, sclkdp)
    else:
        return sct2e_v(sc, sclkdp)


def spd() -> float:
    """
    Return the number of seconds in a day.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spd_c.html

    :return: The number of seconds in a day.
    """
    return spd_c()


cpdef tuple[double, double, double] sphcyl_s(
    radius: float, 
    colat: float, 
    slon: float
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.sphcyl`

    Convert from spherical coordinates to cylindrical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sphcyl_c.html

    :param radius: Distance of point from origin.
    :param colat: Polar angle (co-latitude in radians) of point.
    :param slon: Azimuthal angle (longitude) of point (radians).
    :return:
            Distance of point from z axis,
            angle (radians) of point from XZ plane,
            Height of point above XY plane.
    """
    cdef double r    = 0.0
    cdef double clon = 0.0
    cdef double z    = 0.0
    sphcyl_c(
        radius, 
        colat, 
        slon, 
        &r, 
        &clon,
        &z,
    )
    return r, clon, z


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] sphcyl_v(
    radius: Double_N, 
    colat: Double_N, 
    slon: Double_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.sphcyl`

    Convert from spherical coordinates to cylindrical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sphcyl_c.html

    :param radius: Distance of point from origin.
    :param colat: Polar angle (co-latitude in radians) of point.
    :param slon: Azimuthal angle (longitude) of point (radians).
    :return:
            Distance of point from z axis,
            angle (radians) of point from XZ plane,
            Height of point above XY plane.
    """
    cdef const np.double_t[::1] c_radius = _as_double_array(radius, 1)
    cdef Py_ssize_t i, n = c_radius.shape[0]
    cdef const np.double_t[::1] c_colat = _as_double_array(colat, 1)
    cdef const np.double_t[::1] c_slon = _as_double_array(slon, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_cyl = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_cyl = p_cyl
    # TODO fix strides lookups below
    _check_same_len(n, c_colat.shape[0], "radius", "colat")
    _check_same_len(n, c_slon.shape[0], "radius", "slon")
    with nogil:
        for i in range(n):
            sphcyl_c(
                c_radius[i], 
                c_colat[i], 
                c_slon[i], 
                <SpiceDouble *> &c_cyl[i,0], 
                <SpiceDouble *> &c_cyl[i,1],
                <SpiceDouble *> &c_cyl[i,2]
            )
    return p_cyl


def sphcyl(
    radius: float | double[::1], 
    colat: float | double[::1], 
    slon: float | double[::1]
    ) -> tuple[float, float, float] | Vector_N:
    """
    Convert from spherical coordinates to cylindrical coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sphcyl_c.html

    :param radius: Distance of point from origin.
    :param colat: Polar angle (co-latitude in radians) of point.
    :param slon: Azimuthal angle (longitude) of point (radians).
    :return:
            Distance of point from z axis,
            angle (radians) of point from XZ plane,
            Height of point above XY plane.
    """
    if is_scalar(radius):
        return sphcyl_s(radius, colat, slon)
    else:
        return sphcyl_v(radius, colat, slon)


cpdef tuple[double, double, double] sphlat_s(
    r: float, 
    colat: float, 
    lons: float
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.sphlat`

    Convert from spherical coordinates to latitudinal coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sphlat_c.html

    :param r: Distance of the point from the origin.
    :param colat: Angle of the point from positive z axis (radians).
    :param lons: Angle of the point from the XZ plane (radians).
    :return:
            Distance of a point from the origin,
            Angle of the point from the XZ plane in radians,
            Angle of the point from the XY plane in radians.
    """
    cdef double radius = 0.0
    cdef double lon    = 0.0
    cdef double lat    = 0.0
    sphlat_c(
        r, 
        colat,
        lons,
        &radius, 
        &lon, 
        &lat, 
    )
    return radius, lon, lat


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] sphlat_v(
    r: Double_N, 
    colat: Double_N, 
    lons: Double_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.sphlat`

    Convert from spherical coordinates to latitudinal coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sphlat_c.html

    :param r: Distance of the point from the origin.
    :param colat: Angle of the point from positive z axis (radians).
    :param lons: Angle of the point from the XZ plane (radians).
    :return:
            Distance of a point from the origin,
            Angle of the point from the XZ plane in radians,
            Angle of the point from the XY plane in radians.
    """
    cdef const np.double_t[::1] c_r = _as_double_array(r, 1)
    cdef Py_ssize_t i, n = c_r.shape[0]
    cdef const np.double_t[::1] c_colat = _as_double_array(colat, 1)
    cdef const np.double_t[::1] c_lons = _as_double_array(lons, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_lat = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_lat = p_lat
    # TODO fix strides lookups below
    _check_same_len(n, c_colat.shape[0], "r", "colat")
    _check_same_len(n, c_lons.shape[0], "r", "lons")
    with nogil:
        for i in range(n):
            sphlat_c(
                c_r[i], 
                c_colat[i], 
                c_lons[i], 
                <SpiceDouble *> &c_lat[i,0], 
                <SpiceDouble *> &c_lat[i,1],
                <SpiceDouble *> &c_lat[i,2]
            )
    return p_lat


def sphlat(
    r: float | double[::1], 
    colat: float | double[::1], 
    lons: float | double[::1]
    ) -> tuple[float, float, float] | Vector_N:
    """
    Convert from spherical coordinates to latitudinal coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sphlat_c.html

    :param r: Distance of the point from the origin.
    :param colat: Angle of the point from positive z axis (radians).
    :param lons: Angle of the point from the XZ plane (radians).
    :return:
            Distance of a point from the origin,
            Angle of the point from the XZ plane in radians,
            Angle of the point from the XY plane in radians.
    """
    if is_scalar(r):
        return sphlat_s(r, colat, lons)
    else:
        return sphlat_v(r, colat, lons)


cpdef np.ndarray[np.double_t, ndim=1, mode='c'] sphrec_s(
    r: float, 
    colat: float, 
    lons: float
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.sphrec`

    Convert from spherical coordinates to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sphrec_c.html

    :param r: Distance of a point from the origin.
    :param colat: Angle of the point from the positive Z-axis.
    :param lons: Angle of the point from the XZ plane in radians.
    :return: Rectangular coordinates of the point.
    """
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_rec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_rec = p_rec
    sphrec_c(
        r, 
        colat, 
        lons, 
        &c_rec[0],
    )
    return p_rec


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] sphrec_v(
    r: Double_N, 
    colat: Double_N, 
    lons: Double_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.sphrec`

    Convert from spherical coordinates to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sphrec_c.html

    :param r: Distance of a point from the origin.
    :param colat: Angle of the point from the positive Z-axis.
    :param slon: Angle of the point from the XZ plane in radians.
    :return: Rectangular coordinates of the point.
    """
    cdef const np.double_t[::1] c_r = _as_double_array(r, 1)
    cdef Py_ssize_t i, n = c_r.shape[0]
    cdef const np.double_t[::1] c_colat = _as_double_array(colat, 1)
    cdef const np.double_t[::1] c_lons = _as_double_array(lons, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_rec = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_rec = p_rec
    # TODO fix strides lookups below
    _check_same_len(n, c_colat.shape[0], "r", "colat")
    _check_same_len(n, c_lons.shape[0], "r", "lons")
    with nogil:
        for i in range(n):
            sphrec_c(
                c_r[i], 
                c_colat[i], 
                c_lons[i], 
                &c_rec[i, 0]
            )
    return p_rec


def sphrec(
    r: float | double[::1], 
    colat: float | double[::1], 
    lons: float | double[::1]
    ) -> Vector | Vector_N:
    """
    Convert from spherical coordinates to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sphrec_c.html

    :param r: Distance of a point from the origin.
    :param colat: Angle of the point from the positive Z-axis.
    :param lons: Angle of the point from the XZ plane in radians.
    :return: Rectangular coordinates of the point.
    """
    if is_scalar(r):
        return sphrec_s(r, colat, lons)
    else:
        return sphrec_v(r, colat, lons)


@boundscheck(False)
@wraparound(False)
def spkapo_s(
    int targ,
    double et,
    const char* ref,
    sobs: State,
    const char* abcorr
    ) -> tuple[Vector, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkapo`

    Return the position of a target body relative to an observer,
    optionally corrected for light time and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkapo_c.html

    :param targ: Target body.
    :param et: Observer epoch in seconds past J2000 TDB..
    :param ref: Inertial reference frame of observer's state.
    :param sobs: State of observer wrt. solar system barycenter.
    :param abcorr: Aberration correction flag.
    :return:
            Position of target in km,
            One way light time between observer and target in seconds.
    """
    cdef const double[::1] sobs_arr = _as_double_array(sobs, 1)
    _check_dim(sobs_arr.shape[0], 6, "sobs")
    # initialize c variables
    cdef int c_targ = targ
    cdef double c_et = et
    cdef double c_lt = 0.0
    cdef const double* c_sobs = &sobs_arr[0]
    # convert the strings to pointers once
    cdef const char* c_ref    = ref
    cdef const char* c_abcorr = abcorr
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_ptarg = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_ptarg = p_ptarg
    spkapo_c(
        c_targ,
        c_et,
        c_ref,
        c_sobs,
        c_abcorr,
        &c_ptarg[0],
        &c_lt
    )
    check_for_spice_error()
    return p_ptarg, c_lt


@boundscheck(False)
@wraparound(False)
def spkapo_v(
    int targ,
    ets: Double_N,
    const char* ref,
    sobs: State,
    const char* abcorr
    ) -> tuple[Vector_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkapo`

    Return the position of a target body relative to an observer,
    optionally corrected for light time and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkapo_c.html

    :param targ: Target body.
    :param ets: Observer epochs in seconds past J2000 TDB..
    :param ref: Inertial reference frame of observer's state.
    :param sobs: State of observer wrt. solar system barycenter.
    :param abcorr: Aberration correction flag.
    :return:
            Position of target in km,
            One way light time between observer and target in seconds.
    """
    # initialize c variables
    cdef int c_targ = targ
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef const np.double_t[::1] c_sobs = _as_double_array(sobs, 1)
    _check_dim(c_sobs.shape[0], 6, "sobs")
    # convert the strings to pointers once
    cdef const char* c_ref    = ref
    cdef const char* c_abcorr = abcorr
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_ptargs = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_ptargs = p_ptargs
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_lts = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_lts = p_lts
    # perform the call
    with nogil:
        for i in range(n):
            spkapo_c(
                c_targ,
                c_ets[i],
                c_ref,
                &c_sobs[0],
                c_abcorr,
                &c_ptargs[i, 0],
                &c_lts[i]
            )
    check_for_spice_error()
    return p_ptargs, p_lts


def spkapo(
    targ: int,
    et: float | float[::1],
    ref: str | np.str_,
    sobs: float[::1],
    abcorr: str | np.str_
    ) -> tuple[Vector, float] | tuple[Vector_N, Double_N]:
    """
    Return the position of a target body relative to an observer,
    optionally corrected for light time and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkapo_c.html

    :param targ: Target body.
    :param et: Observer epoch in seconds past J2000 TDB..
    :param ref: Inertial reference frame of observer's state.
    :param sobs: State of observer wrt. solar system barycenter.
    :param abcorr: Aberration correction flag.
    :return:
            Position of target in km,
            One way light time between observer and target in seconds.
    """
    if is_scalar(et):
        return spkapo_s(targ, et, ref, sobs, abcorr)
    else:
        return spkapo_v(targ, et, ref, sobs, abcorr)


def spkcov(
    const char* spk,
    int idcode,
    cover: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Find the coverage window for a specified ephemeris object in a
    specified SPK file.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcov_c.html

    :param spk: Name of SPK file.
    :param idcode: ID code of ephemeris object.
    :param cover: Window giving coverage for idcode; a new double cell of
        2000 elements if not given, else unioned with the new coverage.
    :return: coverage window for idcode
    """
    if cover is None:
        cover = stypes.SPICEDOUBLE_CELL(2000)
    cdef SpiceCell* c_cover = <SpiceCell*> _struct_ptr(cover, stypes.SpiceCell)
    cdef SpiceInt c_idcode = idcode
    with nogil:
        spkcov_c(spk, c_idcode, c_cover)
    check_for_spice_error()
    return cover


@boundscheck(False)
@wraparound(False)
def spkcpo_s(
    const char* target,
    double et,
    const char* outref,
    const char* refloc,
    const char* abcorr,
    obspos: Vector,
    const char* obsctr,
    const char* obsref
    ) -> tuple[State, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkcpo`

    Return the state of a specified target relative to an "observer,"
    where the observer has constant position in a specified reference
    frame. The observer's position is provided by the calling program
    rather than by loaded SPK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcpo_c.html

    :param target: Name of target ephemeris object.
    :param et: Observation epoch in ephemeris seconds past J2000 TDB.
    :param outref: Reference frame of output state.
    :param refloc: Output reference frame evaluation locus.
    :param abcorr: Aberration correction.
    :param obspos: Observer position relative to center of motion.
    :param obsctr: Center of motion of observer.
    :param obsref: Frame of observer position.
    :return:
            State of target with respect to observer in km and km/sec,
            One way light time between target and observer.
    """
    cdef const double[::1] obspos_arr = _as_double_array(obspos, 1)
    _check_dim(obspos_arr.shape[0], 3, "obspos")
    # convert the strings to pointers once
    cdef const char* c_target   = target
    cdef const char* c_outref   = outref
    cdef const char* c_refloc   = refloc
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_obsctr   = obsctr
    cdef const char* c_obsref   = obsref
    # convert input c arrays
    cdef const double* c_obspos = &obspos_arr[0]
    # initialize output arrays
    cdef double c_et = et
    cdef double c_lt = 0.0
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    # perform the call
    spkcpo_c(
        c_target,
        c_et,
        c_outref,
        c_refloc,
        c_abcorr,
        c_obspos,
        c_obsctr,
        c_obsref,
        &c_state[0],
        &c_lt
    )
    check_for_spice_error()
    # return output
    return p_state, c_lt


@boundscheck(False)
@wraparound(False)
def spkcpo_v(
    const char* target,
    ets: Double_N,
    const char* outref,
    const char* refloc,
    const char* abcorr,
    obspos: Vector,
    const char* obsctr,
    const char* obsref) -> tuple[State_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkcpo`

    Return the state of a specified target relative to an "observer,"
    where the observer has constant position in a specified reference
    frame. The observer's position is provided by the calling program
    rather than by loaded SPK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcpo_c.html

    :param target: Name of target ephemeris object.
    :param ets: Observation epochs in ephemeris seconds past J2000 TDB.
    :param outref: Reference frame of output state.
    :param refloc: Output reference frame evaluation locus.
    :param abcorr: Aberration correction.
    :param obspos: Observer position relative to center of motion.
    :param obsctr: Center of motion of observer.
    :param obsref: Frame of observer position.
    :return:
            State of target with respect to observer in km and km/sec,
            One way light time between target and observer.
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef const np.double_t[::1] c_obspos = _as_double_array(obspos, 1)
    _check_dim(c_obspos.shape[0], 3, "obspos")
    # convert the strings to pointers once
    cdef const char* c_target   = target
    cdef const char* c_outref   = outref
    cdef const char* c_refloc   = refloc
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_obsctr   = obsctr
    cdef const char* c_obsref   = obsref
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_states = np.empty((n, 6), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_states = p_states
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_lts = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_lts = p_lts
    # perform the call
    with nogil:
        for i in range(n):
            spkcpo_c(
                c_target,
                c_ets[i],
                c_outref,
                c_refloc,
                c_abcorr,
                &c_obspos[0],
                c_obsctr,
                c_obsref,
                &c_states[i, 0],
                &c_lts[i]
            )
    check_for_spice_error()
    # return output
    return p_states, p_lts


def spkcpo(
    target: str | np.str_,
    et: float | float[::1],
    outref: str | np.str_,
    refloc: str | np.str_,
    abcorr: str | np.str_,
    obspos: float[::1],
    obsctr: str | np.str_,
    obsref: str | np.str_
    ) -> tuple[State, float] | tuple[State_N, Double_N]:
    """
    Return the state of a specified target relative to an "observer,"
    where the observer has constant position in a specified reference
    frame. The observer's position is provided by the calling program
    rather than by loaded SPK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcpo_c.html

    :param target: Name of target ephemeris object.
    :param et: Observation epoch in ephemeris seconds past J2000 TDB.
    :param outref: Reference frame of output state.
    :param refloc: Output reference frame evaluation locus.
    :param abcorr: Aberration correction.
    :param obspos: Observer position relative to center of motion.
    :param obsctr: Center of motion of observer.
    :param obsref: Frame of observer position.
    :return:
            State of target with respect to observer in km and km/sec,
            One way light time between target and observer.
    """
    if is_scalar(et):
        return spkcpo_s(target, et, outref, refloc, abcorr, obspos, obsctr, obsref)
    else:
        return spkcpo_v(target, et, outref, refloc, abcorr, obspos, obsctr, obsref)


@boundscheck(False)
@wraparound(False)
def spkcpt_s(
    trgpos: Vector,
    const char* trgctr,
    const char* trgref,
    double et,
    const char* outref,
    const char* refloc,
    const char* abcorr,
    const char* obsrvr
    ) -> tuple[State, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkcpt`

    Return the state, relative to a specified observer, of a target
    having constant position in a specified reference frame. The
    target's position is provided by the calling program rather than by
    loaded SPK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcpt_c.html

    :param trgpos: Target position relative to center of motion.
    :param trgctr: Center of motion of target.
    :param trgref: Observation epoch.
    :param et: Observation epoch in ephemeris seconds past J2000 TDB.
    :param outref: Reference frame of output state.
    :param refloc: Output reference frame evaluation locus.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing ephemeris object.
    :return:
            State of target with respect to observer in km and km/sec,
            One way light time between target and observer.
    """
    cdef const double[::1] trgpos_arr = _as_double_array(trgpos, 1)
    _check_dim(trgpos_arr.shape[0], 3, "trgpos")
    # initialize c variables
    cdef double c_lt = 0.0
    cdef double c_et = et
    # convert the strings to pointers once
    cdef const char* c_trgctr   = trgctr
    cdef const char* c_trgref   = trgref
    cdef const char* c_outref   = outref
    cdef const char* c_refloc   = refloc
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_obsrvr   = obsrvr
    # convert input c arrays
    cdef const double* c_trgpos = &trgpos_arr[0]
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    # perform the call
    spkcpt_c(
        c_trgpos,
        c_trgctr,
        c_trgref,
        c_et,
        c_outref,
        c_refloc,
        c_abcorr,
        c_obsrvr,
        &c_state[0],
        &c_lt
    )
    check_for_spice_error()
    # return output
    return p_state, c_lt


@boundscheck(False)
@wraparound(False)
def spkcpt_v(
    trgpos: Vector,
    const char* trgctr,
    const char* trgref,
    ets: Double_N,
    const char* outref,
    const char* refloc,
    const char* abcorr,
    const char* obsrvr
    ) -> tuple[State_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkcpt`

    Return the state, relative to a specified observer, of a target
    having constant position in a specified reference frame. The
    target's position is provided by the calling program rather than by
    loaded SPK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcpt_c.html

    :param trgpos: Target position relative to center of motion.
    :param trgctr: Center of motion of target.
    :param trgref: Observation epoch.
    :param ets: Observation epochs in ephemeris seconds past J2000 TDB.
    :param outref: Reference frame of output state.
    :param refloc: Output reference frame evaluation locus.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing ephemeris object.
    :return:
            State of target with respect to observer in km and km/sec,
            One way light time between target and observer.
    """
    cdef const double[::1] trgpos_arr = _as_double_array(trgpos, 1)
    _check_dim(trgpos_arr.shape[0], 3, "trgpos")
    # initialize c variables
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert the strings to pointers once
    cdef const char* c_trgctr   = trgctr
    cdef const char* c_trgref   = trgref
    cdef const char* c_outref   = outref
    cdef const char* c_refloc   = refloc
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_obsrvr   = obsrvr
    # convert input c arrays
    cdef const double* c_trgpos = &trgpos_arr[0]
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_states = np.empty((n, 6), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_states = p_states
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_lts = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_lts = p_lts
    # perform the call
    with nogil:
        for i in range(n):
            spkcpt_c(
                c_trgpos,
                c_trgctr,
                c_trgref,
                c_ets[i],
                c_outref,
                c_refloc,
                c_abcorr,
                c_obsrvr,
                &c_states[i, 0],
                &c_lts[i]
            )
    check_for_spice_error()
    # return output
    return p_states, p_lts


def spkcpt(
    trgpos: float[::1],
    trgctr: str | np.str_,
    trgref: str | np.str_,
    et: float | float[::1],
    outref: str | np.str_,
    refloc: str | np.str_,
    abcorr: str | np.str_,
    obsrvr: str | np.str_
    ) -> tuple[State, float] | tuple[State_N, Double_N]:
    """
    Return the state, relative to a specified observer, of a target
    having constant position in a specified reference frame. The
    target's position is provided by the calling program rather than by
    loaded SPK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcpt_c.html

    :param trgpos: Target position relative to center of motion.
    :param trgctr: Center of motion of target.
    :param trgref: Observation epoch.
    :param et: Observation epoch in ephemeris seconds past J2000 TDB.
    :param outref: Reference frame of output state.
    :param refloc: Output reference frame evaluation locus.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing ephemeris object.
    :return:
            State of target with respect to observer in km and km/sec,
            One way light time between target and observer.
    """
    if is_scalar(et):
        return spkcpt_s(trgpos, trgctr, trgref, et, outref, refloc, abcorr, obsrvr)
    else:
        return spkcpt_v(trgpos, trgctr, trgref, et, outref, refloc, abcorr, obsrvr)


@boundscheck(False)
@wraparound(False)
def spkcvo_s(
    const char* target,
    double et,
    const char* outref,
    const char* refloc,
    const char* abcorr,
    obssta: State,
    double obsepc,
    const char* obsctr,
    const char* obsref)-> tuple[State, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkcvo`

    Return the state of a specified target relative to an "observer,"
    where the observer has constant velocity in a specified reference
    frame.  The observer's state is provided by the calling program
    rather than by loaded SPK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcvo_c.html

    :param target: Name of target ephemeris object.
    :param et: Observation epoch in ephemeris seconds past J2000 TDB.
    :param outref: Reference frame of output state.
    :param refloc: Output reference frame evaluation locus.
    :param abcorr: Aberration correction.
    :param obssta: Observer state relative to center of motion.
    :param obsepc: Epoch of observer state.
    :param obsctr: Center of motion of observer.
    :param obsref: Frame of observer state.
    :return:
            State of target with respect to observer in km and km/sec,
            One way light time between target and observer.
    """
    cdef const double[::1] obssta_arr = _as_double_array(obssta, 1)
    _check_dim(obssta_arr.shape[0], 6, "obssta")
    # initialize c variables
    cdef double c_et = et
    cdef double c_obsepc = obsepc
    cdef double c_lt = 0.0
    # convert the strings to pointers once
    cdef const char* c_target   = target
    cdef const char* c_outref   = outref
    cdef const char* c_refloc   = refloc
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_obsctr   = obsctr
    cdef const char* c_obsref   = obsref
    # convert input c arrays
    cdef const double* c_obssta = &obssta_arr[0]
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    # perform the call
    spkcvo_c(
        c_target,
        c_et,
        c_outref,
        c_refloc,
        c_abcorr,
        c_obssta,
        c_obsepc,
        c_obsctr,
        c_obsref,
        &c_state[0],
        &c_lt
    )
    check_for_spice_error()
    # return output
    return p_state, c_lt


@boundscheck(False)
@wraparound(False)
def spkcvo_v(
    const char* target,
    ets: Double_N,
    const char* outref,
    const char* refloc,
    const char* abcorr,
    obssta: State,
    double obsepc,
    const char* obsctr,
    const char* obsref)-> tuple[State_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkcvo`

    Return the state of a specified target relative to an "observer,"
    where the observer has constant velocity in a specified reference
    frame.  The observer's state is provided by the calling program
    rather than by loaded SPK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcvo_c.html

    :param target: Name of target ephemeris object.
    :param ets: Observation epochs in ephemeris seconds past J2000 TDB.
    :param outref: Reference frame of output state.
    :param refloc: Output reference frame evaluation locus.
    :param abcorr: Aberration correction.
    :param obssta: Observer state relative to center of motion.
    :param obsepc: Epoch of observer state.
    :param obsctr: Center of motion of observer.
    :param obsref: Frame of observer state.
    :return:
            State of target with respect to observer in km and km/sec,
            One way light time between target and observer.
    """
    cdef const double[::1] obssta_arr = _as_double_array(obssta, 1)
    _check_dim(obssta_arr.shape[0], 6, "obssta")
    # initialize c variables
    cdef double c_obsepc = obsepc
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert the strings to pointers once
    cdef const char* c_target   = target
    cdef const char* c_outref   = outref
    cdef const char* c_refloc   = refloc
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_obsctr   = obsctr
    cdef const char* c_obsref   = obsref
    # convert input c arrays
    cdef const double* c_obssta = &obssta_arr[0]
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_states = np.empty((n, 6), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_states = p_states
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_lts = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_lts = p_lts
    # perform the call
    with nogil:
        for i in range(n):
            spkcvo_c(
                c_target,
                c_ets[i],
                c_outref,
                c_refloc,
                c_abcorr,
                c_obssta,
                c_obsepc,
                c_obsctr,
                c_obsref,
                &c_states[i, 0],
                &c_lts[i]
            )
    check_for_spice_error()
    # return output
    return p_states, p_lts


def spkcvo(
    target: str | np.str_,
    et: float | float[::1],
    outref: str | np.str_,
    refloc: str | np.str_,
    abcorr: str | np.str_,
    obssta: float[::1],
    obsepc: float,
    obsctr: str | np.str_,
    obsref: str | np.str_
    )-> tuple[State, float] | tuple[State_N, Double_N]:
    """
    Return the state of a specified target relative to an "observer,"
    where the observer has constant velocity in a specified reference
    frame.  The observer's state is provided by the calling program
    rather than by loaded SPK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcvo_c.html

    :param target: Name of target ephemeris object.
    :param et: Observation epoch in ephemeris seconds past J2000 TDB.
    :param outref: Reference frame of output state.
    :param refloc: Output reference frame evaluation locus.
    :param abcorr: Aberration correction.
    :param obssta: Observer state relative to center of motion.
    :param obsepc: Epoch of observer state.
    :param obsctr: Center of motion of observer.
    :param obsref: Frame of observer state.
    :return:
            State of target with respect to observer in km and km/sec,
            One way light time between target and observer.
    """
    if is_scalar(et):
        return spkcvo_s(target, et, outref, refloc, abcorr, obssta, obsepc, obsctr, obsref)
    else:
        return spkcvo_v(target, et, outref, refloc, abcorr, obssta, obsepc, obsctr, obsref)


@boundscheck(False)
@wraparound(False)
def spkcvt_s(
    trgsta: State,
    double trgepc,
    const char* trgctr,
    const char* trgref,
    double et,
    const char* outref,
    const char* refloc,
    const char* abcorr,
    const char* obsrvr)-> tuple[State, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkcvt`

    Return the state, relative to a specified observer, of a target
    having constant velocity in a specified reference frame. The
    target's state is provided by the calling program rather than by
    loaded SPK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcvt_c.html

    :param trgsta: Target state relative to center of motion.
    :param trgepc: Epoch of target state.
    :param trgctr: Center of motion of target.
    :param trgref: Frame of target state.
    :param et: Observation epoch in ephemeris seconds past J2000 TDB.
    :param outref: Reference frame of output state.
    :param refloc: Output reference frame evaluation locus.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing ephemeris object.
    :return:
            State of target with respect to observer in km and km/sec,
            One way light time between target and observer.
    """
    cdef const double[::1] trgsta_arr = _as_double_array(trgsta, 1)
    _check_dim(trgsta_arr.shape[0], 6, "trgsta")
    # initialize c variables
    cdef double c_trgepc = trgepc
    cdef double c_et = et
    cdef double c_lt = 0.0
    # convert the strings to pointers once
    cdef const char* c_trgctr   = trgctr
    cdef const char* c_trgref   = trgref
    cdef const char* c_outref   = outref
    cdef const char* c_refloc   = refloc
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_obsrvr   = obsrvr
    # convert input c arrays
    cdef const double* c_trgsta = &trgsta_arr[0]
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    # perform the call
    spkcvt_c(
        c_trgsta,
        c_trgepc,
        c_trgctr,
        c_trgref,
        c_et,
        c_outref,
        c_refloc,
        c_abcorr,
        c_obsrvr,
        &c_state[0],
        &c_lt
    )
    check_for_spice_error()
    # return output
    return p_state, c_lt


@boundscheck(False)
@wraparound(False)
def spkcvt_v(
    trgsta: State,
    double trgepc,
    const char* trgctr,
    const char* trgref,
    ets: Double_N,
    const char* outref,
    const char* refloc,
    const char* abcorr,
    const char* obsrvr)-> tuple[State_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkcvt`

    Return the state, relative to a specified observer, of a target
    having constant velocity in a specified reference frame. The
    target's state is provided by the calling program rather than by
    loaded SPK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcvt_c.html

    :param trgsta: Target state relative to center of motion.
    :param trgepc: Epoch of target state.
    :param trgctr: Center of motion of target.
    :param trgref: Frame of target state.
    :param ets: Observation epochs in ephemeris seconds past J2000 TDB.
    :param outref: Reference frame of output state.
    :param refloc: Output reference frame evaluation locus.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing ephemeris object.
    :return:
            State of target with respect to observer in km and km/sec,
            One way light time between target and observer.
    """
    cdef const double[::1] trgsta_arr = _as_double_array(trgsta, 1)
    _check_dim(trgsta_arr.shape[0], 6, "trgsta")
    # initialize c variables
    cdef double c_trgepc = trgepc
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert the strings to pointers once
    cdef const char* c_trgctr   = trgctr
    cdef const char* c_trgref   = trgref
    cdef const char* c_outref   = outref
    cdef const char* c_refloc   = refloc
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_obsrvr   = obsrvr
    # convert input c arrays
    cdef const double* c_trgsta = &trgsta_arr[0]
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_states = np.empty((n, 6), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_states = p_states
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_lts = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_lts = p_lts
    # perform the call
    with nogil:
        for i in range(n):
            spkcvt_c(
                c_trgsta,
                c_trgepc,
                c_trgctr,
                c_trgref,
                c_ets[i],
                c_outref,
                c_refloc,
                c_abcorr,
                c_obsrvr,
                &c_states[i, 0],
                &c_lts[i]
            )
    check_for_spice_error()
    # return output
    return p_states, p_lts


def spkcvt(
    trgsta: float[::1],
    trgepc: float,
    trgctr: str | np.str_,
    trgref: str | np.str_,
    et: float | float[::1],
    outref: str | np.str_,
    refloc: str | np.str_,
    abcorr: str | np.str_,
    obsrvr: str | np.str_
    )-> tuple[State, float] | tuple[State_N, Double_N]:
    """
    Return the state, relative to a specified observer, of a target
    having constant velocity in a specified reference frame. The
    target's state is provided by the calling program rather than by
    loaded SPK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkcvt_c.html

    :param trgsta: Target state relative to center of motion.
    :param trgepc: Epoch of target state.
    :param trgctr: Center of motion of target.
    :param trgref: Frame of target state.
    :param et: Observation epoch in ephemeris seconds past J2000 TDB.
    :param outref: Reference frame of output state.
    :param refloc: Output reference frame evaluation locus.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing ephemeris object.
    :return:
            State of target with respect to observer in km and km/sec,
            One way light time between target and observer.
    """
    if is_scalar(et):
        return spkcvt_s(trgsta, trgepc, trgctr, trgref, et, outref, refloc, abcorr, obsrvr)
    else:
        return spkcvt_v(trgsta, trgepc, trgctr, trgref, et, outref, refloc, abcorr, obsrvr)


@boundscheck(False)
@wraparound(False)
def spkez_s(
    int targ,
    double et,
    const char* ref,
    const char* abcorr,
    int obs
    )-> tuple[State, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkez`

    Return the state (position and velocity) of a target body
    relative to an observing body, optionally corrected for light
    time (planetary aberration) and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkez_c.html

    :param targ: Target body.
    :param et: Observer epoch in seconds past J2000 TDB.
    :param ref: Reference frame of output state vector.
    :param abcorr: Aberration correction flag.
    :param obs: Observing body.
    :return:
            State of target in km and km/sec,
            One way light time between observer and target in seconds.
    """
    # initialize c variables
    cdef int c_targ  = targ
    cdef double c_et = et
    cdef int c_obs   = obs
    # convert the strings to pointers once
    cdef const char* c_ref    = ref
    cdef const char* c_abcorr = abcorr
    # allocate output variables
    cdef double c_lt = 0.0
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    spkez_c(
        c_targ,
        c_et,
        c_ref,
        c_abcorr,
        c_obs,
        &c_state[0],
        &c_lt
    )
    check_for_spice_error()
    return p_state, c_lt


@boundscheck(False)
@wraparound(False)
def spkez_v(
    int targ,
    et: Double_N,
    const char* ref,
    const char* abcorr,
    int obs)-> tuple[State_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkez`

    Return the state (position and velocity) of a target body
    relative to an observing body, optionally corrected for light
    time (planetary aberration) and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkez_c.html

    :param targ: Target body.
    :param et: Observer epoch in seconds past J2000 TDB.
    :param ref: Reference frame of output state vector.
    :param abcorr: Aberration correction flag.
    :param obs: Observing body.
    :return:
            State of target in km and km/sec,
            One way light time between observer and target in seconds.
    """
    # initialize c variables
    cdef const np.double_t[::1] c_ets = _as_double_array(et, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert the strings to pointers once
    cdef int c_targ        = targ
    cdef const char* c_ref    = ref
    cdef const char* c_abcorr = abcorr
    cdef int c_obs = obs
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_states = np.empty((n, 6), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_states = p_states
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_lts = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_lts = p_lts
    # main loop
    with nogil:
        for i in range(n):
            spkez_c(
                c_targ,
                c_ets[i],
                c_ref,
                c_abcorr,
                c_obs,
                &c_states[i, 0],
                &c_lts[i]
            )
    check_for_spice_error()

    return p_states, p_lts


def spkez(
    targ: int,
    et: float | float[::1],
    ref:      str | np.str_,
    abcorr:   str | np.str_,
    obs: int,
    )-> tuple[State, float] | tuple[State_N, Double_N]:
    """
    Return the state (position and velocity) of a target body
    relative to an observing body, optionally corrected for light
    time (planetary aberration) and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkez_c.html

    :param targ: Target body.
    :param et: Observer epoch in seconds past J2000 TDB.
    :param ref: Reference frame of output state vector.
    :param abcorr: Aberration correction flag.
    :param obs: Observing body.
    :return:
            State of target in km and km/sec,
            One way light time between observer and target in seconds.
    """
    if is_scalar(et):
        return spkez_s(targ, et, ref, abcorr, obs)
    else:
        return spkez_v(targ, et, ref, abcorr, obs)


@boundscheck(False)
@wraparound(False)
def spkezp_s(
    int targ,
    double et,
    const char* ref,
    const char* abcorr,
    int obs
    ) -> tuple[Vector, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkezp`

    Return the position of a target body relative to an observing
    body, optionally corrected for light time (planetary aberration)
    and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkezp_c.html

    :param targ: Target body NAIF ID code.
    :param et: Observer epoch in seconds past J2000 TDB.
    :param ref: Reference frame of output position vector.
    :param abcorr: Aberration correction flag.
    :param obs: Observing body NAIF ID code.
    :return:
            Position of target in km,
            One way light time between observer and target in seconds.
    """
    # initialize c variables
    cdef int c_targ = targ
    cdef double c_et = et
    cdef int c_obs = obs
    cdef double c_lt = 0.0
    # convert the strings to pointers once
    cdef const char* c_ref    = ref
    cdef const char* c_abcorr = abcorr
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_ptarg = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_ptarg = p_ptarg
    spkezp_c(
        c_targ,
        c_et,
        c_ref,
        c_abcorr,
        c_obs,
        &c_ptarg[0],
        &c_lt
    )
    check_for_spice_error()
    return p_ptarg, c_lt


@boundscheck(False)
@wraparound(False)
def spkezp_v(
    int targ,
    et: Double_N,
    const char* ref,
    const char* abcorr,
    int obs
    )-> tuple[Vector_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkezp`

    Return the position of a target body relative to an observing
    body, optionally corrected for light time (planetary aberration)
    and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkezp_c.html

    :param targ: Target body NAIF ID code.
    :param et: Observer epochs in seconds past J2000 TDB.
    :param ref: Reference frame of output position vector.
    :param abcorr: Aberration correction flag.
    :param obs: Observing body NAIF ID code.
    :return:
            Position of target in km,
            One way light time between observer and target in seconds.
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(et, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert the strings to pointers once
    cdef const char* c_ref    = ref
    cdef const char* c_abcorr = abcorr
    cdef int c_targ = targ
    cdef int c_obs  = obs
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_ptargs = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_ptargs = p_ptargs
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_lts = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_lts = p_lts
    # main loop
    with nogil:
        for i in range(n):
            spkezp_c(
                c_targ,
                c_ets[i],
                c_ref,
                c_abcorr,
                c_obs,
                &c_ptargs[i, 0],
                &c_lts[i]
            )
    check_for_spice_error()

    return p_ptargs, p_lts


def spkezp(
    targ: int,
    et: float | float[::1],
    ref:      str | np.str_,
    abcorr:   str | np.str_,
    obs: int,
    )-> tuple[Vector, float] | tuple[Vector_N, Double_N]:
    """
    Return the position of a target body relative to an observing
    body, optionally corrected for light time (planetary aberration)
    and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkezp_c.html

    :param targ: Target body NAIF ID code.
    :param et: Observer epoch in seconds past J2000 TDB.
    :param ref: Reference frame of output position vector.
    :param abcorr: Aberration correction flag.
    :param obs: Observing body NAIF ID code.
    :return:
            Position of target in km,
            One way light time between observer and target in seconds.
    """
    if is_scalar(et):
        return spkezp_s(targ, et, ref, abcorr, obs)
    else:
        return spkezp_v(targ, et, ref, abcorr, obs)


@boundscheck(False)
@wraparound(False)
def spkezr_s(
    const char* targ,
    double et,
    const char* ref,
    const char* abcorr,
    const char* obs
    )-> tuple[State, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkezr`

    Return the state (position and velocity) of a target body
    relative to an observing body, optionally corrected for light
    time (planetary aberration) and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkezr_c.html

    :param targ: Target body name.
    :param et: Observer epoch in seconds past J2000 TDB.
    :param ref: Reference frame of output state vector.
    :param abcorr: Aberration correction flag.
    :param obs: Observing body name.
    :return:
            State of target in km and km/sec,
            One way light time between observer and target in seconds.
    """
    cdef double c_epoch = et
    cdef double c_lt = 0.0
    # convert the strings to pointers once
    cdef const char* c_target   = targ
    cdef const char* c_frame    = ref
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_observer = obs
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    spkezr_c(
        c_target,
        c_epoch,
        c_frame,
        c_abcorr,
        c_observer,
        &c_state[0],
        &c_lt
    )
    check_for_spice_error()
    return p_state, c_lt


@boundscheck(False)
@wraparound(False)
def spkezr_v(
    const char* targ,
    et: Double_N,
    const char* ref,
    const char* abcorr,
    const char* obs)-> tuple[State_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkezr`

    Return the state (position and velocity) of a target body
    relative to an observing body, optionally corrected for light
    time (planetary aberration) and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkezr_c.html

    :param targ: Target body name.
    :param et: Observer epochs in seconds past J2000 TDB.
    :param ref: Reference frame of output state vector.
    :param abcorr: Aberration correction flag.
    :param obs: Observing body name.
    :return:
            State of target in km and km/sec,
            One way light time between observer and target in seconds.
    """
    # initialize c variables
    cdef const np.double_t[::1] c_epochs = _as_double_array(et, 1)
    cdef Py_ssize_t i, n = c_epochs.shape[0]
    # convert the strings to pointers once
    cdef const char* c_target   = targ
    cdef const char* c_frame    = ref
    cdef const char* c_abcorr   = abcorr
    cdef const char* c_observer = obs
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_states = np.empty((n, 6), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_states = p_states
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_lts = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_lts = p_lts
    # main loop
    with nogil:
        for i in range(n):
            spkezr_c(
                c_target,
                c_epochs[i],
                c_frame,
                c_abcorr,
                c_observer,
                &c_states[i, 0],
                &c_lts[i]
            )
    check_for_spice_error()

    return p_states, p_lts


def spkezr(
    targ:     str | np.str_,
    et:       float | float[::1],
    ref:      str | np.str_,
    abcorr:   str | np.str_,
    obs:      str | np.str_,
    )-> tuple[State, float]:
    """
    Return the state (position and velocity) of a target body
    relative to an observing body, optionally corrected for light
    time (planetary aberration) and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkezr_c.html

    :param targ: Target body name.
    :param et: Observer epoch in seconds past J2000 TDB.
    :param ref: Reference frame of output state vector.
    :param abcorr: Aberration correction flag.
    :param obs: Observing body name.
    :return:
            State of target in km and km/sec,
            One way light time between observer and target in seconds.
    """
    if is_scalar(et):
        return spkezr_s(targ, et, ref, abcorr, obs)
    else:
        return spkezr_v(targ, et, ref, abcorr, obs)


@boundscheck(False)
@wraparound(False)
def spkgeo_s(
    int targ,
    double et,
    const char* ref,
    int obs
    )-> tuple[State, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkgeo`

    Compute the geometric state (position and velocity) of a target
    body relative to an observing body.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkgeo_c.html

    :param targ: Target body.
    :param et: Target epoch.
    :param ref: Target reference frame.
    :param obs: Observing body.
    :return:
        State of target in km and km/sec,
        One way light time between observer and target in seconds.
    """
    # initialize c variables
    cdef int c_targ = targ
    cdef double c_et = et
    cdef double c_lt = 0.0
    cdef int c_obs  = obs
    # convert the strings to pointers once
    cdef const char* c_ref   = ref
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    # perform the call
    spkgeo_c(
        c_targ,
        c_et,
        c_ref,
        c_obs,
        &c_state[0],
        &c_lt
    )
    check_for_spice_error()
    # return output
    return p_state, c_lt


@boundscheck(False)
@wraparound(False)
def spkgeo_v(
    int targ,
    ets: Double_N,
    const char* ref,
    int obs,
    )-> tuple[State_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkgeo`

    Compute the geometric state (position and velocity) of a target
    body relative to an observing body.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkgeo_c.html

    :param targ: Target body.
    :param ets: Target epochs.
    :param ref: Target reference frame.
    :param obs: Observing body.
    :return:
        State of target in km and km/sec,
        One way light time between observer and target in seconds.
    """
    # initialize c variables
    cdef int c_targ = targ
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef int c_obs  = obs
    # convert the strings to pointers once
    cdef const char* c_ref   = ref
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_states = np.empty((n, 6), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_states = p_states
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_lts = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_lts = p_lts
    # perform the call
    with nogil:
        for i in range(n):
            spkgeo_c(
                c_targ,
                c_ets[i],
                c_ref,
                c_obs,
                &c_states[i, 0],
                &c_lts[i]
            )
    check_for_spice_error()
    # return output
    return p_states, p_lts


def spkgeo(
    targ: int,
    et: float | float[::1],
    ref: str | np.str_,
    obs: int
    )-> tuple[State, float] | tuple[State_N, Double_N]:
    """
    Compute the geometric state (position and velocity) of a target
    body relative to an observing body.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkgeo_c.html

    :param targ: Target body.
    :param et: Target epoch.
    :param ref: Target reference frame.
    :param obs: Observing body.
    :return:
        State of target in km and km/sec,
        One way light time between observer and target in seconds.
    """
    if is_scalar(et):
        return spkgeo_s(targ, et, ref, obs)
    else:
        return spkgeo_v(targ, et, ref, obs)


@boundscheck(False)
@wraparound(False)
def spkgps_s(
    int targ,
    double et,
    const char* ref,
    int obs
    ) -> tuple[Vector, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkgps`

    Compute the geometric position of a target body relative to an
    observing body.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkgps_c.html

    :param targ: Target body.
    :param et: Target epoch.
    :param ref: Target reference frame.
    :param obs: Observing body.
    :return: Position of target in km, Light time.
    """
    # initialize c variables
    cdef int c_targ = targ
    cdef double c_et = et
    cdef double c_lt = 0.0
    cdef int c_obs  = obs
    # convert the strings to pointers once
    cdef const char* c_ref = ref
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_pos = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_pos = p_pos
    # perform the call
    spkgps_c(
        c_targ,
        c_et,
        c_ref,
        c_obs,
        &c_pos[0],
        &c_lt
    )
    check_for_spice_error()
    # return output
    return p_pos, c_lt


@boundscheck(False)
@wraparound(False)
def spkgps_v(
    int targ,
    ets: Double_N,
    const char* ref,
    int obs,
    ) -> tuple[Vector_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkgps`

    Compute the geometric position of a target body relative to an
    observing body.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkgps_c.html

    :param targ: Target body.
    :param ets: Target epochs.
    :param ref: Target reference frame.
    :param obs: Observing body.
    :return: Position of target in km, Light time.
    """
    # initialize c variables
    cdef int c_targ = targ
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef int c_obs  = obs
    # convert the strings to pointers once
    cdef const char* c_ref = ref
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_pos = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_pos = p_pos
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_lts = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_lts = p_lts
    # perform the call
    with nogil:
        for i in range(n):
            spkgps_c(
                c_targ,
                c_ets[i],
                c_ref,
                c_obs,
                &c_pos[i, 0],
                &c_lts[i]
            )
    check_for_spice_error()
    # return output
    return p_pos, p_lts


def spkgps(
    targ: int,
    et: float | float[::1],
    ref: str | np.str_,
    obs: int
    ) -> tuple[Vector, float] | tuple[Vector_N, Double_N]:
    """
    Compute the geometric position of a target body relative to an
    observing body.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkgps_c.html

    :param targ: Target body.
    :param et: Target epoch.
    :param ref: Target reference frame.
    :param obs: Observing body.
    :return: Position of target in km, Light time.
    """
    if is_scalar(et):
        return spkgps_s(targ, et, ref, obs)
    else:
        return spkgps_v(targ, et, ref, obs)


def spkobj(
    const char* spk,
    out_cell: stypes.SpiceCell | None = None
    ) -> stypes.SpiceCell:
    """
    Find the set of ID codes of all objects in a specified SPK file.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkobj_c.html

    :param spk: Name of SPK file.
    :param out_cell: Set of ID codes of objects in the file; a new int cell
        of 1000 elements if not given, else the codes are added to it.
    :return: Set of ID codes of objects in the file.
    """
    if out_cell is None:
        out_cell = stypes.SPICEINT_CELL(1000)
    cdef SpiceCell* c_ids = <SpiceCell*> _struct_ptr(out_cell, stypes.SpiceCell)
    with nogil:
        spkobj_c(spk, c_ids)
    check_for_spice_error()
    return out_cell


@boundscheck(False)
@wraparound(False)
def spkpos_s(
    const char* targ,
    double et,
    const char* ref,
    const char* abcorr,
    const char* obs
    ) -> tuple[Vector, float]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkpos`

    Return the position of a target body relative to an observing
    body, optionally corrected for light time (planetary aberration)
    and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkpos_c.html

    :param targ: Target body name.
    :param et: Observer epoch in seconds past J2000 TDB.
    :param ref: Reference frame of output position vector.
    :param abcorr: Aberration correction flag.
    :param obs: Observing body name.
    :return:
            Position of target in km,
            One way light time between observer and target in seconds.
    """
    # initialize c variables
    cdef double c_et = et
    cdef double c_lt = 0.0
    # convert the strings to pointers once
    cdef const char* c_targ   = targ
    cdef const char* c_ref    = ref
    cdef const char* c_abcorr = abcorr
    cdef const char* c_obs    = obs
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_ptarg = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_ptarg = p_ptarg
    spkpos_c(
        c_targ,
        c_et,
        c_ref,
        c_abcorr,
        c_obs,
        &c_ptarg[0],
        &c_lt
    )
    check_for_spice_error()
    return p_ptarg, c_lt


@boundscheck(False)
@wraparound(False)
def spkpos_v(
    const char* targ,
    ets: Double_N,
    const char* ref,
    const char* abcorr,
    const char* obs
    )-> tuple[Vector_N, Double_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkpos`

    Return the position of a target body relative to an observing
    body, optionally corrected for light time (planetary aberration)
    and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkpos_c.html

    :param targ: Target body name.
    :param ets: Observer epochs in seconds past J2000 TDB.
    :param ref: Reference frame of output position vector.
    :param abcorr: Aberration correction flag.
    :param obs: Observing body name.
    :return:
            Position of target in km,
            One way light time between observer and target in seconds.
    """
    # initialize c variables
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert the strings to pointers once
    cdef const char* c_targ   = targ
    cdef const char* c_ref    = ref
    cdef const char* c_abcorr = abcorr
    cdef const char* c_obs    = obs
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_ptargs = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_lts = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_ptargs = p_ptargs
    cdef np.double_t[::1]   c_lts = p_lts
    # main loop
    with nogil:
        for i in range(n):
            spkpos_c(
                c_targ,
                c_ets[i],
                c_ref,
                c_abcorr,
                c_obs,
                &c_ptargs[i, 0],
                &c_lts[i]
            )
    check_for_spice_error()

    return p_ptargs, p_lts


def spkpos(
    targ: str | np.str_,
    et: float | float[::1],
    ref:    str | np.str_,
    abcorr: str | np.str_,
    obs:    str | np.str_
    ) -> tuple[Vector, float] | tuple[Vector_N, Double_N]:
    """
    Return the position of a target body relative to an observing
    body, optionally corrected for light time (planetary aberration)
    and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkpos_c.html

    :param targ: Target body name.
    :param et: Observer epoch in seconds past J2000 TDB.
    :param ref: Reference frame of output position vector.
    :param abcorr: Aberration correction flag.
    :param obs: Observing body name.
    :return:
            Position of target in km,
            One way light time between observer and target in seconds.
    """
    if is_scalar(et):
        return spkpos_s(targ, et, ref, abcorr, obs)
    else:
        return spkpos_v(targ, et, ref, abcorr, obs)


@boundscheck(False)
@wraparound(False)
def spkpvn_s(
    int handle,
    descr: Double_5,
    double et
    ) -> tuple[int, State, int]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkpvn`

    For a specified SPK segment and time, return the state (position and
    velocity) of the segment's target body relative to its center of
    motion.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkpvn_c.html

    :param handle: File handle.
    :param descr: Segment descriptor.
    :param et: Evaluation epoch.
    :return:
            Segment reference frame ID code,
            Output state vector,
            Center of state.
    """
    cdef const double[::1] descr_arr = _as_double_array(descr, 1)
    _check_dim(descr_arr.shape[0], 5, "descr")
    # initialize c variables
    cdef int c_handle = handle
    cdef double c_et = et
    # inititalize output variables
    cdef SpiceInt c_ref = 0
    cdef SpiceInt c_center = 0
    # convert input c arrays
    cdef const double* c_descr = &descr_arr[0]
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    # perform the call
    spkpvn_c(
        c_handle,
        c_descr,
        c_et,
        &c_ref,
        &c_state[0],
        &c_center
    )
    check_for_spice_error()
    # return output
    return c_ref, p_state, c_center


@boundscheck(False)
@wraparound(False)
def spkpvn_v(
    int handle,
    descr: Double_5,
    ets: Double_N
    ) -> tuple[Int_N, State_N, Int_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkpvn`

    For a specified SPK segment and time, return the state (position and
    velocity) of the segment's target body relative to its center of
    motion.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkpvn_c.html

    :param handle: File handle.
    :param descr: Segment descriptor.
    :param ets: Evaluation epochs.
    :return:
            Segment reference frame ID code,
            Output state vector,
            Center of state.
    """
    cdef const double[::1] descr_arr = _as_double_array(descr, 1)
    _check_dim(descr_arr.shape[0], 5, "descr")
    # initialize c variables
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef int c_handle = handle
    # convert input c arrays
    cdef const double* c_descr = &descr_arr[0]
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_states = np.empty((n, 6), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_states = p_states
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_refs = np.empty(n, dtype=np.int32, order='C')
    cdef np.int32_t[::1] c_refs = p_refs
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_centers = np.empty(n, dtype=np.int32, order='C')
    cdef np.int32_t[::1] c_centers = p_centers
    # perform the call
    with nogil:
        for i in range(n):
            spkpvn_c(
                c_handle,
                c_descr,
                c_ets[i],
                <SpiceInt *> &c_refs[i],
                &c_states[i, 0],
                <SpiceInt *> &c_centers[i]
            )
    check_for_spice_error()
    # return output
    return p_refs, p_states, p_centers


def spkpvn(
    handle: int,
    descr: float[::1],
    et: float | float[::1]
    ) -> tuple[int, State, int] | tuple[Int_N, State_N, Int_N]:
    """
    For a specified SPK segment and time, return the state (position and
    velocity) of the segment's target body relative to its center of
    motion.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkpvn_c.html

    :param handle: File handle.
    :param descr: Segment descriptor.
    :param et: Evaluation epoch.
    :return:
            Segment reference frame ID code,
            Output state vector,
            Center of state.
    """
    if is_scalar(et):
        return spkpvn_s(handle, descr, et)
    else:
        return spkpvn_v(handle, descr, et)


@boundscheck(False)
@wraparound(False)
def spkssb_s(
    int targ,
    double et,
    const char* ref,
    ) -> State:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.spkssb`

    Return the state (position and velocity) of a target body
    relative to the solar system barycenter.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkssb_c.html

    :param targ: Target body.
    :param et: Target epoch.
    :param ref: Target reference frame.
    :return: State of target.
    """
    # initialize c variables
    cdef int c_targ = targ
    cdef double c_et = et
    # convert the strings to pointers once
    cdef const char* c_ref = ref
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    # perform the call
    spkssb_c(
        c_targ,
        c_et,
        c_ref,
        &c_state[0],
    )
    check_for_spice_error()
    # return output
    return p_state


@boundscheck(False)
@wraparound(False)
def spkssb_v(
    int targ,
    ets: Double_N,
    const char* ref,
    ) -> State_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.spkssb`

    Return the state (position and velocity) of a target body
    relative to the solar system barycenter.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkssb_c.html

    :param targ: Target body.
    :param ets: Target epochs.
    :param ref: Target reference frame.
    :return: States of target.
    """
    # initialize c variables
    cdef int c_targ = targ
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert the strings to pointers once
    cdef const char* c_ref   = ref
    # initialize output arrays
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_states = np.empty((n, 6), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_states = p_states
    # perform the call
    with nogil:
        for i in range(n):
            spkssb_c(
                c_targ,
                c_ets[i],
                c_ref,
                &c_states[i, 0],
            )
    check_for_spice_error()
    # return output
    return p_states


def spkssb(
    targ: int,
    et: float | float[::1],
    ref: str | np.str_,
    ) -> State | State_N:
    """
    Return the state (position and velocity) of a target body
    relative to the solar system barycenter.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/spkssb_c.html

    :param targ: Target body.
    :param et: Target epoch.
    :param ref: Target reference frame.
    :return: State of target.
    """
    if is_scalar(et):
        return spkssb_s(targ, et, ref)
    else:
        return spkssb_v(targ, et, ref)


def str2et_s(
    const char* time
    ) -> float:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.str2et`

    Convert a string representing an epoch to a double precision
    value representing the number of TDB seconds past the J2000
    epoch corresponding to the input epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/str2et_c.html

    :param time: A string representing an epoch.
    :return: The equivalent value in seconds past J2000, TDB.
    """
    # initialize c variables
    cdef double c_et = 0.0
    str2et_c(
        time,
        &c_et
    )
    check_for_spice_error()
    return c_et


@boundscheck(False)
@wraparound(False)
def str2et_v(
    np.ndarray times
    ) -> Double_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.str2et`

    Convert a string representing an epoch to a double precision
    value representing the number of TDB seconds past the J2000
    epoch corresponding to the input epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/str2et_c.html

    :param times: Strings representing an epoch.
    :return: The equivalent values in seconds past J2000, TDB.
    """
    if times.ndim != 1:
        raise ValueError(f'in str2et_v, times had ndim {times.ndim}, expected a 1-D array of strings')
    # initialize c variables
    cdef Py_ssize_t i, n = times.shape[0]
    # initialize output
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_ets = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_ets = p_ets
    # one null-terminated row per string, owned by the buffer
    cdef const unsigned char[:, ::1] c_rows = _c_string_rows(times)
    with nogil:
        for i in range(n):
            str2et_c(
                <const char*> &c_rows[i, 0],
                &c_ets[i]
            )
    check_for_spice_error()

    return p_ets


def str2et(
    time: str | String_N
    ) -> float | Double_N:
    """
    Convert a string representing an epoch to a double precision
    value representing the number of TDB seconds past the J2000
    epoch corresponding to the input epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/str2et_c.html

    :param time: A string representing an epoch.
    :return: The equivalent value in seconds past J2000, TDB.
    """
    s = scalar_string(time)
    if s is not None:
        return str2et_s(s)
    else:
        return str2et_v(time)


@boundscheck(False)
@wraparound(False)
@cyice_found_exception_thrower
def sincpt_s(
    const char* method,
    const char* target,
    double et,
    const char* fixref,
    const char* abcorr,
    const char* obsrvr,
    const char* dref,
    dvec: Vector
    ) -> tuple[Vector, float, Vector, bool]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.sincpt`

    Given an observer and a direction vector defining a ray, compute
    the surface intercept of the ray on a target body at a specified
    epoch, optionally corrected for light time and stellar
    aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sincpt_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing body.
    :param dref: Reference frame of ray's direction vector.
    :param dvec: Ray's direction vector.
    :return:
            Surface intercept point on the target body in km,
            Intercept epoch,
            Vector from observer to intercept point in km.
    """
    cdef const double[::1] c_dvec = _as_double_array(dvec, 1)
    _check_dim(c_dvec.shape[0], 3, "dvec")
    # initialize c variables
    cdef double c_et = et
    # convert strings
    cdef const char* c_method = method
    cdef const char* c_target = target
    cdef const char* c_fixref = fixref
    cdef const char* c_abcorr = abcorr
    cdef const char* c_obsrvr = obsrvr
    cdef const char* c_dref   = dref
    # Allocate output floats and arrays with appropriate shapes.
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_spoint = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_spoint = p_spoint
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_srfvec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_srfvec = p_srfvec
    cdef double c_trgepc = 0.0
    cdef SpiceBoolean c_found = SPICEFALSE
    # perform the call
    sincpt_c(
        c_method,
        c_target,
        c_et,
        c_fixref,
        c_abcorr,
        c_obsrvr,
        c_dref,
        &c_dvec[0],
        &c_spoint[0],
        &c_trgepc,
        &c_srfvec[0],
        <SpiceBoolean *> &c_found
    )
    check_for_spice_error()

    return p_spoint, c_trgepc, p_srfvec, PyBool_FromLong(c_found)


@boundscheck(False)
@wraparound(False)
@cyice_found_exception_thrower
def sincpt_v(
    const char* method,
    const char* target,
    ets: Double_N,
    const char* fixref,
    const char* abcorr,
    const char* obsrvr,
    const char* dref,
    dvec: Vector
    ) -> tuple[Vector_N, Double_N, Vector_N, Found_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.sincpt`

    Given an observer and a direction vector defining a ray, compute
    the surface intercept of the ray on a target body at a specified
    epoch, optionally corrected for light time and stellar
    aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sincpt_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param ets: Epochs in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing body.
    :param dref: Reference frame of ray's direction vector.
    :param dvec: Ray's direction vector.
    :return:
            Surface intercept point on the target body in km,
            Intercept epoch,
            Vector from observer to intercept point in km.
    """
    cdef const double[::1] c_dvec = _as_double_array(dvec, 1)
    _check_dim(c_dvec.shape[0], 3, "dvec")
    # get size of input array
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert strings
    cdef const char* c_method = method
    cdef const char* c_target = target
    cdef const char* c_fixref = fixref
    cdef const char* c_abcorr = abcorr
    cdef const char* c_obsrvr = obsrvr
    cdef const char* c_dref   = dref
    # Allocate output floats and arrays with appropriate shapes.
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_spoint = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_spoint = p_spoint
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_srfvec = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_srfvec = p_srfvec
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_trgepc = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1]   c_trgepc = p_trgepc
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_found = np.empty(n, dtype=np.int32, order='C')
    cdef np.int32_t[::1] c_found = p_found
    # perform the call
    with nogil:
        for i in range(n):
            sincpt_c(
                c_method,
                c_target,
                c_ets[i],
                c_fixref,
                c_abcorr,
                c_obsrvr,
                c_dref,
                &c_dvec[0],
                &c_spoint[i, 0],
                &c_trgepc[i],
                &c_srfvec[i, 0],
                <SpiceBoolean *> &c_found[i]
            )
    check_for_spice_error()

    return p_spoint, p_trgepc, p_srfvec, p_found.astype(np.bool_)


def sincpt(
    method: str | np.str_,
    target: str | np.str_,
    et: float | float[::1],
    fixref: str | np.str_,
    abcorr: str | np.str_,
    obsrvr: str | np.str_,
    dref: str | np.str_,
    dvec: float[::1]
    ) -> tuple[Vector, float, Vector, bool] | tuple[Vector_N, Double_N, Vector_N, Found_N]:
    """
    Given an observer and a direction vector defining a ray, compute
    the surface intercept of the ray on a target body at a specified
    epoch, optionally corrected for light time and stellar
    aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sincpt_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing body.
    :param dref: Reference frame of ray's direction vector.
    :param dvec: Ray's direction vector.
    :return:
            Surface intercept point on the target body in km,
            Intercept epoch,
            Vector from observer to intercept point in km.
    """
    if is_scalar(et):
        return sincpt_s(method, target, et, fixref, abcorr, obsrvr, dref, dvec)
    else:
        return sincpt_v(method, target, et, fixref, abcorr, obsrvr, dref, dvec)


cpdef np.ndarray[np.double_t, ndim=1, mode='c'] srfrec_s(
    body: int, 
    longitude: float, 
    latitude: float
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.srfrec`

    Convert planetocentric latitude and longitude of a surface
    point on a specified body to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/srfrec_c.html

    :param body: NAIF integer code of an extended body.
    :param longitude: Longitude of point in radians.
    :param latitude: Latitude of point in radians.
    :return: Rectangular coordinates of the point, same units as used in radii definition (typically km).
    """
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_rec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_rec = p_rec
    srfrec_c(
        body, 
        longitude, 
        latitude, 
        &c_rec[0],
    )
    check_for_spice_error()
    return p_rec


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] srfrec_v(
    int body, 
    longitude: Double_N, 
    latitude: Double_N
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.srfrec`

    Convert planetocentric latitude and longitude of a surface
    point on a specified body to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/srfrec_c.html

    :param body: NAIF integer code of an extended body.
    :param longitude: Longitude of point in radians.
    :param latitude: Latitude of point in radians.
    :return: Rectangular coordinates of the point, same units as used in radii definition (typically km).
    """
    cdef SpiceInt c_body = body
    cdef const np.double_t[::1] c_lon = _as_double_array(longitude, 1)
    cdef Py_ssize_t i, n = c_lon.shape[0]
    cdef const np.double_t[::1] c_lat = _as_double_array(latitude, 1)
    # allocate output array
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_rec = np.empty((n,3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_rec = p_rec
    # TODO fix strides lookups below
    _check_same_len(n, c_lat.shape[0], "longitude", "latitude")
    with nogil:
        for i in range(n):
            srfrec_c(
                c_body, 
                c_lon[i], 
                c_lat[i], 
                &c_rec[i, 0]
            )
    check_for_spice_error()
    return p_rec


def srfrec(
    body: int, 
    longitude: float | double[::1], 
    latitude: float | double[::1]
    ) -> Vector | Vector_N:
    """
    Convert planetocentric latitude and longitudegitude of a surface
    point on a specified body to rectangular coordinates.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/srfrec_c.html

    :param body: NAIF integer code of an extended body.
    :param longitude: Longitude of point in radians.
    :param latitude: Latitude of point in radians.
    :return: Rectangular coordinates of the point, same units as used in radii definition (typically km).
    :return: Rectangular coordinates of the point.
    """
    if is_scalar(longitude):
        return srfrec_s(body, longitude, latitude)
    else:
        return srfrec_v(body, longitude, latitude)


@cyice_found_exception_thrower
def srfc2s(
    int code,
    int bodyid,
    int srflen = _default_len_out
    ) -> tuple[str, bool] | str:
    """
    Translate a surface ID code, together with a body ID code, to the
    corresponding surface name. If no such name exists, return a
    string representation of the surface ID code.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/srfc2s_c.html

    :param code: Integer surface ID code to translate to a string.
    :param bodyid: ID code of body associated with surface.
    :param srflen: Available space in output string.
    :return: String corresponding to surface ID code, Found flag (possibly).
    """
    cdef SpiceInt c_code = code
    cdef SpiceInt c_bodyid = bodyid
    cdef SpiceInt c_srflen = srflen
    cdef SpiceBoolean c_isname = SPICEFALSE
    # zero-filled and at least one byte, so the buffer is a valid, terminated
    # string even when srfc2s_c signals SPICE(STRINGTOOSHORT) for a srflen
    # below 2 and leaves it unwritten
    cdef char* c_srfstr = <char*> calloc(max(c_srflen, 1), sizeof(char))
    if c_srfstr == NULL:
        raise MemoryError("Unable to allocate memory for surface name string in srfc2s.")
    try:
        srfc2s_c(
            c_code,
            c_bodyid,
            c_srflen,
            c_srfstr,
            &c_isname
        )
        check_for_spice_error()
        p_srfstr = PyUnicode_DecodeUTF8(c_srfstr, strlen(c_srfstr), "replace")
        return p_srfstr, PyBool_FromLong(c_isname)
    finally:
        free(c_srfstr)


@cyice_found_exception_thrower
def srfcss(
    int code,
    const char* bodstr,
    int srflen = _default_len_out
    ) -> tuple[str, bool] | str:
    """
    Translate a surface ID code, together with a body string, to the
    corresponding surface name. If no such surface name exists,
    return a string representation of the surface ID code.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/srfcss_c.html

    :param code: Integer surface ID code to translate to a string.
    :param bodstr: Name or ID of body associated with surface.
    :param srflen: Available space in output string.
    :return: String corresponding to surface ID code, Found flag (possibly).
    """
    cdef SpiceInt c_code = code
    cdef SpiceInt c_srflen = srflen
    cdef SpiceBoolean c_isname = SPICEFALSE
    # zero-filled and at least one byte, so the buffer is a valid, terminated
    # string even when srfcss_c signals SPICE(STRINGTOOSHORT) for a srflen
    # below 2 and leaves it unwritten
    cdef char* c_srfstr = <char*> calloc(max(c_srflen, 1), sizeof(char))
    if c_srfstr == NULL:
        raise MemoryError("Unable to allocate memory for surface name string in srfcss.")
    try:
        srfcss_c(
            c_code,
            bodstr,
            c_srflen,
            c_srfstr,
            &c_isname
        )
        check_for_spice_error()
        p_srfstr = PyUnicode_DecodeUTF8(c_srfstr, strlen(c_srfstr), "replace")
        return p_srfstr, PyBool_FromLong(c_isname)
    finally:
        free(c_srfstr)


@boundscheck(False)
@wraparound(False)
def srfnrm(
    const char* method,
    const char* target,
    double et,
    const char* fixref,
    srfpts: Vector_N
    ) -> Vector_N:
    """
    Map array of surface points on a specified target body to
    the corresponding unit length outward surface normal vectors.

    The surface of the target body may be represented by a triaxial
    ellipsoid or by topographic data provided by DSK files.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/srfnrm_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in TDB seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param srfpts: Array of surface points.
    :return: Array of outward, unit length normal vectors.
    """
    cdef np.ndarray p_srfpts = _as_double_array(srfpts, 2)
    _check_dim(p_srfpts.shape[1], 3, "srfpts")
    cdef Py_ssize_t n = p_srfpts.shape[0]
    cdef SpiceInt c_npts = n
    # may be empty (no points), which a memoryview cannot take an element
    # address of
    cdef const void* c_srfpts = np.PyArray_DATA(p_srfpts)
    # at least one row, so the pointer is valid when there are no points
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_normls = np.empty((max(n, 1), 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_normls = p_normls
    with nogil:
        srfnrm_c(
            method,
            target,
            et,
            fixref,
            c_npts,
            c_srfpts,
            <SpiceDouble (*)[3]> &c_normls[0, 0]
        )
    check_for_spice_error()
    return p_normls[:n]


@cyice_found_exception_thrower
def srfs2c(
    const char* srfstr,
    const char* bodstr
    ) -> tuple[int, bool] | int:
    """
    Translate a surface string, together with a body string, to the
    corresponding surface ID code. The input strings may contain
    names or integer ID codes.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/srfs2c_c.html

    :param srfstr: Surface name or ID string.
    :param bodstr: Body name or ID string.
    :return: Integer surface ID code, Found flag (possibly).
    """
    cdef SpiceInt c_code = 0
    cdef SpiceBoolean c_found = SPICEFALSE
    srfs2c_c(
        srfstr,
        bodstr,
        &c_code,
        &c_found
    )
    check_for_spice_error()
    return c_code, PyBool_FromLong(c_found)


@cyice_found_exception_thrower
def srfscc(
    const char* srfstr,
    int bodyid
    ) -> tuple[int, bool] | int:
    """
    Translate a surface string, together with a body ID code, to the
    corresponding surface ID code. The input surface string may
    contain a name or an integer ID code.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/srfscc_c.html

    :param srfstr: Surface name or ID string.
    :param bodyid: Body ID code.
    :return: Integer surface ID code, Found flag (possibly).
    """
    cdef SpiceInt c_bodyid = bodyid
    cdef SpiceInt c_code = 0
    cdef SpiceBoolean c_found = SPICEFALSE
    srfscc_c(
        srfstr,
        c_bodyid,
        &c_code,
        &c_found
    )
    check_for_spice_error()
    return c_code, PyBool_FromLong(c_found)


@boundscheck(False)
@wraparound(False)
def subpnt_s(
    const char* method,
    const char* target,
    double et,
    const char* fixref,
    const char* abcorr,
    const char* obsrvr
    ) -> tuple[Vector, float, Vector]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.subpnt`

    Compute the rectangular coordinates of the sub-observer point on
    a target body at a specified epoch, optionally corrected for
    light time and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/subpnt_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing body.
    :return:
            Sub-observer point on the target body,
            Sub-observer point epoch,
            Vector from observer to sub-observer point.
    """
    cdef double c_et = et
    # convert strings
    cdef const char* c_method = method
    cdef const char* c_target = target
    cdef const char* c_fixref = fixref
    cdef const char* c_abcorr = abcorr
    cdef const char* c_obsrvr = obsrvr
    # Allocate output floats and arrays with appropriate shapes.
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_spoint = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_spoint = p_spoint
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_srfvec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_srfvec = p_srfvec
    cdef double c_trgepc = 0.0
    # perform the call
    subpnt_c(
        c_method,
        c_target,
        c_et,
        c_fixref,
        c_abcorr,
        c_obsrvr,
        &c_spoint[0],
        &c_trgepc,
        &c_srfvec[0]
        )
    check_for_spice_error()

    return p_spoint, c_trgepc, p_srfvec


@boundscheck(False)
@wraparound(False)
def subpnt_v(
    const char* method,
    const char* target,
    ets: Double_N,
    const char* fixref,
    const char* abcorr,
    const char* obsrvr
    ) -> tuple[Vector_N, Double_N, Vector_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.subpnt`

    Compute the rectangular coordinates of the sub-observer point on
    a target body at a specified epoch, optionally corrected for
    light time and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/subpnt_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param ets: Epochs in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing body.
    :return:
            Sub-observer point on the target body,
            Sub-observer point epoch,
            Vector from observer to sub-observer point.
    """
    # get size of input array
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert strings
    cdef const char* c_method = method
    cdef const char* c_target = target
    cdef const char* c_fixref = fixref
    cdef const char* c_abcorr = abcorr
    cdef const char* c_obsrvr = obsrvr
    # Allocate output floats and arrays with appropriate shapes.
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_spoint = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_spoint = p_spoint
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_srfvec = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_srfvec = p_srfvec
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_trgepc = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_trgepc = p_trgepc
    # perform the call
    with nogil:
        for i in range(n):
            subpnt_c(
                c_method,
                c_target,
                c_ets[i],
                c_fixref,
                c_abcorr,
                c_obsrvr,
                &c_spoint[i, 0],
                &c_trgepc[i],
                &c_srfvec[i, 0]
            )
    check_for_spice_error()

    return p_spoint, p_trgepc, p_srfvec


def subpnt(
    method: str | np.str_,
    target: str | np.str_,
    et: float | float[::1],
    fixref: str | np.str_,
    abcorr: str | np.str_,
    obsrvr: str | np.str_
    ) -> tuple[Vector, float, Vector] | tuple[Vector_N, Double_N, Vector_N]:
    """
    Compute the rectangular coordinates of the sub-observer point on
    a target body at a specified epoch, optionally corrected for
    light time and stellar aberration.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/subpnt_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing body.
    :return:
            Sub-observer point on the target body,
            Sub-observer point epoch,
            Vector from observer to sub-observer point.
    """
    if is_scalar(et):
        return subpnt_s(method, target, et, fixref, abcorr, obsrvr)
    else:
        return subpnt_v(method, target, et, fixref, abcorr, obsrvr)


@boundscheck(False)
@wraparound(False)
def subslr_s(
    const char* method,
    const char* target,
    double et,
    const char* fixref,
    const char* abcorr,
    const char* obsrvr
    ) -> tuple[Vector, float, Vector]:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.subslr`

    Compute the rectangular coordinates of the sub-solar point on
    a target body at a specified epoch, optionally corrected for
    light time and stellar aberration.

    This routine supersedes subsol_c.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/subslr_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing body.
    :return:
            Sub-solar point on the target body in km,
            Sub-solar point epoch,
            Vector from observer to sub-solar point in km.
    """
    # initialize c variables
    cdef double c_et = et
    # convert strings
    cdef const char* c_method = method
    cdef const char* c_target = target
    cdef const char* c_fixref = fixref
    cdef const char* c_abcorr = abcorr
    cdef const char* c_obsrvr = obsrvr
    # Allocate output floats and arrays with appropriate shapes.
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_spoint = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_spoint = p_spoint
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_srfvec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_srfvec = p_srfvec
    cdef double c_trgepc = 0.0
    # perform the call
    subslr_c(
        c_method,
        c_target,
        c_et,
        c_fixref,
        c_abcorr,
        c_obsrvr,
        &c_spoint[0],
        &c_trgepc,
        &c_srfvec[0]
        )
    check_for_spice_error()

    return p_spoint, c_trgepc, p_srfvec


@boundscheck(False)
@wraparound(False)
def subslr_v(
    const char* method,
    const char* target,
    ets: Double_N,
    const char* fixref,
    const char* abcorr,
    const char* obsrvr
    ) -> tuple[Vector_N, Double_N, Vector_N]:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.subslr`

    Compute the rectangular coordinates of the sub-solar point on
    a target body at a specified epoch, optionally corrected for
    light time and stellar aberration.

    This routine supersedes subsol_c.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/subslr_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param ets: Epochs in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing body.
    :return:
            Sub-solar point on the target body in km,
            Sub-solar point epoch,
            Vector from observer to sub-solar point in km.
    """
    # get size of input array
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert strings
    cdef const char* c_method = method
    cdef const char* c_target = target
    cdef const char* c_fixref = fixref
    cdef const char* c_abcorr = abcorr
    cdef const char* c_obsrvr = obsrvr
    # Allocate output floats and arrays with appropriate shapes.
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_spoint = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_spoint = p_spoint
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_srfvec = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_srfvec = p_srfvec
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_trgepc = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_trgepc = p_trgepc
    # perform the call
    with nogil:
        for i in range(n):
            subslr_c(
                c_method,
                c_target,
                c_ets[i],
                c_fixref,
                c_abcorr,
                c_obsrvr,
                &c_spoint[i, 0],
                &c_trgepc[i],
                &c_srfvec[i, 0]
            )
    check_for_spice_error()

    return p_spoint, p_trgepc, p_srfvec


def subslr(
    method: str | np.str_,
    target: str | np.str_,
    et: float | float[::1],
    fixref: str | np.str_,
    abcorr: str | np.str_,
    obsrvr: str | np.str_
    ) -> tuple[Vector, float, Vector] | tuple[Vector_N, Double_N, Vector_N]:
    """
    Compute the rectangular coordinates of the sub-solar point on
    a target body at a specified epoch, optionally corrected for
    light time and stellar aberration.

    This routine supersedes subsol_c.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/subslr_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param obsrvr: Name of observing body.
    :return:
            Sub-solar point on the target body in km,
            Sub-solar point epoch,
            Vector from observer to sub-solar point in km.
    """
    if is_scalar(et):
        return subslr_s(method, target, et, fixref, abcorr, obsrvr)
    else:
        return subslr_v(method, target, et, fixref, abcorr, obsrvr)


@boundscheck(False)
@wraparound(False)
def sxform_s(
    const char* instring,
    const char* tostring,
    double et
    ) -> Matrix_6:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.sxform`

    Return the state transformation matrix from one frame to
    another at a specified epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sxform_c.html


    :param instring: Name of the frame to transform from.
    :param tostring: Name of the frame to transform to.
    :param et: Epoch of the state transformation matrix.
    :return: A state transformation matrix.
    """
    # initialize c variables
    cdef double c_et = et
    cdef const char* c_instring = instring
    cdef const char* c_tostring = tostring
    # initialize output
    cdef np.ndarray[np.double_t, ndim=2, mode="c"] p_xform = np.empty((6, 6), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_xform = p_xform
    sxform_c(
        c_instring,
        c_tostring,
        c_et,
        <SpiceDouble (*)[6]> &c_xform[0, 0]
    )
    check_for_spice_error()
    return p_xform


@boundscheck(False)
@wraparound(False)
def sxform_v(
    const char* instring,
    const char* tostring,
    ets: Double_N
    ) -> Matrix_N_6:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.sxform`

    Return the state transformation matrix from one frame to
    another at a specified epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sxform_c.html


    :param instring: Name of the frame to transform from.
    :param tostring: Name of the frame to transform to.
    :param et: Epochs of the state transformation matrix.
    :return: A state transformation matrix.
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef const char* c_instring = instring
    cdef const char* c_tostring = tostring
    # initialize output
    cdef np.ndarray[np.double_t, ndim=3, mode="c"] p_xform = np.empty((n, 6, 6), dtype=np.double, order='C')
    cdef np.double_t[:, :, ::1] c_xform = p_xform
    with nogil:
        for i in range(n):
            sxform_c(
                c_instring,
                c_tostring,
                c_ets[i],
                <SpiceDouble (*)[6]> &c_xform[i, 0, 0]
            )
    check_for_spice_error()
    return p_xform


def sxform(
    instring: str | np.str_,
    tostring:   str | np.str_,
    et: float | float[::1]
    ) -> Matrix_6 | Matrix_N_6:
    """
    Return the state transformation matrix from one frame to
    another at a specified epoch.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/sxform_c.html


    :param instring: Name of the frame to transform from.
    :param tostring: Name of the frame to transform to.
    :param et: Epoch of the state transformation matrix.
    :return: A state transformation matrix.
    """
    if is_scalar(et):
        return sxform_s(instring, tostring, et)
    else:
        return sxform_v(instring, tostring, et)


# T

@boundscheck(False)
@wraparound(False)
def tangpt_s(
    const char* method,
    const char* target,
    double et,
    const char* fixref,
    const char* abcorr,
    const char* corloc,
    const char* obsrvr,
    const char* dref,
    dvec: Vector
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.tangpt`

    Compute, for a given observer, ray emanating from the observer,
    and target, the "tangent point": the point on the ray nearest
    to the target's surface. Also compute the point on the target's
    surface nearest to the tangent point.

    The locations of both points are optionally corrected for light
    time and stellar aberration.

    The surface shape is modeled as a triaxial ellipsoid.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/tangpt_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param corloc: Aberration correction locus: "TANGENT POINT" or
                   "SURFACE POINT".
    :param obsrvr: Name of observing body.
    :param dref: Reference frame of ray direction vector.
    :param dvec: Ray direction vector.
    :return: "Tangent point": point on ray nearest to surface, Altitude of
     tangent point above surface, Distance of tangent point from observer,
     Point on surface nearest to tangent point, Epoch associated with
     correction locus, Vector from observer to surface point 'srfpt'.
    """
    cdef const double[::1] c_dvec = _as_double_array(dvec, 1)
    _check_dim(c_dvec.shape[0], 3, "dvec")
    # initialize c variables
    cdef double c_et = et
    # convert strings
    cdef const char* c_method = method
    cdef const char* c_target = target
    cdef const char* c_fixref = fixref
    cdef const char* c_abcorr = abcorr
    cdef const char* c_corloc = corloc
    cdef const char* c_obsrvr = obsrvr
    cdef const char* c_dref   = dref
    # Allocate output floats and arrays with appropriate shapes.
    cdef double c_alt    = 0.0
    cdef double c_vrange = 0.0
    cdef double c_trgepc = 0.0
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_tanpt = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_tanpt = p_tanpt
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_srfpt = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_srfpt = p_srfpt
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_srfvec = np.empty(3, dtype=np.double, order='C')
    cdef np.double_t[::1] c_srfvec = p_srfvec
    # perform the call
    tangpt_c(
        c_method,
        c_target,
        c_et,
        c_fixref,
        c_abcorr,
        c_corloc,
        c_obsrvr,
        c_dref,
        &c_dvec[0],
        &c_tanpt[0],
        &c_alt,
        &c_vrange,
        &c_srfpt[0],
        &c_trgepc,
        &c_srfvec[0]
    )
    check_for_spice_error()
    # return values
    return p_tanpt, c_alt, c_vrange, p_srfpt, c_trgepc, p_srfvec


@boundscheck(False)
@wraparound(False)
def tangpt_v(
    const char* method,
    const char* target,
    ets: Double_N,
    const char* fixref,
    const char* abcorr,
    const char* corloc,
    const char* obsrvr,
    const char* dref,
    dvec: Vector
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.tangpt`

    Compute, for a given observer, ray emanating from the observer,
    and target, the "tangent point": the point on the ray nearest
    to the target's surface. Also compute the point on the target's
    surface nearest to the tangent point.

    The locations of both points are optionally corrected for light
    time and stellar aberration.

    The surface shape is modeled as a triaxial ellipsoid.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/tangpt_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param ets: Epochs in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param corloc: Aberration correction locus: "TANGENT POINT" or
                   "SURFACE POINT".
    :param obsrvr: Name of observing body.
    :param dref: Reference frame of ray direction vector.
    :param dvec: Ray direction vector.
    :return: "Tangent point": point on ray nearest to surface, Altitude of
     tangent point above surface, Distance of tangent point from observer,
     Point on surface nearest to tangent point, Epoch associated with
     correction locus, Vector from observer to surface point 'srfpt'.
    """
    cdef const double[::1] c_dvec = _as_double_array(dvec, 1)
    _check_dim(c_dvec.shape[0], 3, "dvec")
    # allocate sizes
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    # convert strings to ascii
    cdef const char* c_method = method
    cdef const char* c_target = target
    cdef const char* c_fixref = fixref
    cdef const char* c_abcorr = abcorr
    cdef const char* c_corloc = corloc
    cdef const char* c_obsrvr = obsrvr
    cdef const char* c_dref   = dref
    # Allocate output floats and arrays with appropriate shapes.
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_tanpt = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_tanpt = p_tanpt
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_alt = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_alt = p_alt
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_vrange = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_vrange = p_vrange
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_srfpt = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_srfpt = p_srfpt
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_srfvec = np.empty((n, 3), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_srfvec = p_srfvec
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_trgepc = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_trgepc = p_trgepc
    # perform the calls
    with nogil:
        for i in range(n):
            tangpt_c(
                c_method,
                c_target,
                c_ets[i],
                c_fixref,
                c_abcorr,
                c_corloc,
                c_obsrvr,
                c_dref,
                &c_dvec[0],
                &c_tanpt[i, 0],
                &c_alt[i],
                &c_vrange[i],
                &c_srfpt[i, 0],
                &c_trgepc[i],
                &c_srfvec[i, 0]
            )
    check_for_spice_error()
    # return values
    return p_tanpt, p_alt, p_vrange, p_srfpt, p_trgepc, p_srfvec


def tangpt(
    method: str | np.str_,
    target: str | np.str_,
    et: float | float[::1],
    fixref: str | np.str_,
    abcorr: str | np.str_,
    corloc: str | np.str_,
    obsrvr: str | np.str_,
    dref: str | np.str_,
    dvec: float[::1]
    ):
    """
    Compute, for a given observer, ray emanating from the observer,
    and target, the "tangent point": the point on the ray nearest
    to the target's surface. Also compute the point on the target's
    surface nearest to the tangent point.

    The locations of both points are optionally corrected for light
    time and stellar aberration.

    The surface shape is modeled as a triaxial ellipsoid.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/tangpt_c.html

    :param method: Computation method.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param corloc: Aberration correction locus: "TANGENT POINT" or
                   "SURFACE POINT".
    :param obsrvr: Name of observing body.
    :param dref: Reference frame of ray direction vector.
    :param dvec: Ray direction vector.
    :return: "Tangent point": point on ray nearest to surface, Altitude of
     tangent point above surface, Distance of tangent point from observer,
     Point on surface nearest to tangent point, Epoch associated with
     correction locus, Vector from observer to surface point 'srfpt'.
    """
    if is_scalar(et):
        return tangpt_s(method, target, et, fixref, abcorr, corloc, obsrvr, dref, dvec)
    else:
        return tangpt_v(method, target, et, fixref, abcorr, corloc, obsrvr, dref, dvec)


@boundscheck(False)
@wraparound(False)
cpdef tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray] termpt_s(
    const char * method,
    const char * ilusrc,
    const char * target,
    double et,
    const char * fixref,
    const char * abcorr,
    const char * corloc,
    const char * obsrvr,
    refvec: Vector,
    double rolstp,
    int ncuts,
    double schstp,
    double soltol,
    int maxn
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.termpt`

    Find terminator points on a target body. The caller specifies
    half-planes, bounded by the illumination source center-target center
    vector, in which to search for terminator points.

    The terminator can be either umbral or penumbral. The umbral
    terminator is the boundary of the region on the target surface
    where no light from the source is visible. The penumbral
    terminator is the boundary of the region on the target surface
    where none of the light from the source is blocked by the target
    itself.

    The surface of the target body may be represented either by a
    triaxial ellipsoid or by topographic data.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/termpt_c.html

    :param method: Computation method.
    :param ilusrc: Illumination source.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param corloc: Aberration correction locus.
    :param obsrvr: Name of observing body.
    :param refvec: Reference vector for cutting half-planes.
    :param rolstp: Roll angular step for cutting half-planes.
    :param ncuts: Number of cutting half-planes.
    :param schstp: Angular step size for searching.
    :param soltol: Solution convergence tolerance.
    :param maxn: Maximum number of entries in output arrays.
    :return: 
        Counts of terminator points corresponding to cuts, 
        Terminator points in km, 
        Times associated with terminator points in seconds, 
        Terminator vectors emanating from the observer in km
    """
    # process inputs
    cdef Py_ssize_t c_maxn = maxn
    cdef const np.double_t[::1] c_refvec = _as_double_array(refvec, 1)
    _check_dim(c_refvec.shape[0], 3, "refvec")
    # allocate outputs
    cdef np.ndarray[np.int32_t, ndim=1, mode='c'] p_npts = np.empty(c_maxn, dtype=np.int32, order='C')
    cdef SpiceInt[::1] c_npts = p_npts
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_points = np.empty((c_maxn, 3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_points = p_points
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_epochs = np.empty(c_maxn, dtype=np.double, order='C')
    cdef np.double_t[::1] c_epochs = p_epochs
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_trmvcs = np.empty((c_maxn, 3), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_trmvcs = p_trmvcs
    # call the c function
    with nogil:
        termpt_c(
            method,
            ilusrc,
            target,
            et,
            fixref,
            abcorr,
            corloc,
            obsrvr,
            &c_refvec[0],
            rolstp,
            ncuts,
            schstp,
            soltol,
            maxn,
            &c_npts[0],
            <SpiceDouble (*)[3]> &c_points[0, 0],
            &c_epochs[0],
            <SpiceDouble (*)[3]> &c_trmvcs[0, 0]
        )
    check_for_spice_error()
    # return the results
    return p_npts, p_points, p_epochs, p_trmvcs


@boundscheck(False)
@wraparound(False)
cpdef tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray] termpt_v(
    const char * method,
    const char * ilusrc,
    const char * target,
    ets: Double_N,
    const char * fixref,
    const char * abcorr,
    const char * corloc,
    const char * obsrvr,
    refvec: Vector,
    double rolstp,
    int ncuts,
    double schstp,
    double soltol,
    int maxn
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.termpt`

    Find terminator points on a target body. The caller specifies
    half-planes, bounded by the illumination source center-target center
    vector, in which to search for terminator points.

    The terminator can be either umbral or penumbral. The umbral
    terminator is the boundary of the region on the target surface
    where no light from the source is visible. The penumbral
    terminator is the boundary of the region on the target surface
    where none of the light from the source is blocked by the target
    itself.

    The surface of the target body may be represented either by a
    triaxial ellipsoid or by topographic data.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/termpt_c.html

    :param method: Computation method.
    :param ilusrc: Illumination source.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param corloc: Aberration correction locus.
    :param obsrvr: Name of observing body.
    :param refvec: Reference vector for cutting half-planes.
    :param rolstp: Roll angular step for cutting half-planes.
    :param ncuts: Number of cutting half-planes.
    :param schstp: Angular step size for searching.
    :param soltol: Solution convergence tolerance.
    :param maxn: Maximum number of entries in output arrays.
    :return: 
        Counts of terminator points corresponding to cuts, 
        Terminator points in km, 
        Times associated with terminator points in seconds, 
        Terminator vectors emanating from the observer in km
    """
    # process inputs
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef Py_ssize_t c_maxn = maxn
    cdef const np.double_t[::1] c_refvec = _as_double_array(refvec, 1)
    _check_dim(c_refvec.shape[0], 3, "refvec")
    cdef const SpiceDouble* c_refvec_ptr = &c_refvec[0]
    # allocate outputs
    cdef np.ndarray[np.int32_t, ndim=2, mode='c'] p_npts = np.empty((n, c_maxn), dtype=np.int32, order='C')
    cdef SpiceInt[:,::1] c_npts = p_npts
    cdef np.ndarray[np.double_t, ndim=3, mode='c'] p_points = np.empty((n, c_maxn, 3), dtype=np.double, order='C')
    cdef np.double_t[:,:,::1] c_points = p_points
    cdef np.ndarray[np.double_t, ndim=2, mode='c'] p_epochs = np.empty((n, c_maxn), dtype=np.double, order='C')
    cdef np.double_t[:,::1] c_epochs = p_epochs
    cdef np.ndarray[np.double_t, ndim=3, mode='c'] p_trmvcs = np.empty((n, c_maxn, 3), dtype=np.double, order='C')
    cdef np.double_t[:,:,::1] c_trmvcs = p_trmvcs
    # call the c function
    with nogil:
        for i in range(n):
            termpt_c(
                method,
                ilusrc,
                target,
                c_ets[i],
                fixref,
                abcorr,
                corloc,
                obsrvr,
                c_refvec_ptr,
                rolstp,
                ncuts,
                schstp,
                soltol,
                maxn,
                &c_npts[i, 0],
                <SpiceDouble (*)[3]> &c_points[i, 0, 0],
                &c_epochs[i, 0],
                <SpiceDouble (*)[3]> &c_trmvcs[i, 0, 0]
            )
    check_for_spice_error()
    # return the results
    return p_npts, p_points, p_epochs, p_trmvcs


def termpt(
    method: str | np.str_,
    ilusrc: str | np.str_,
    target: str | np.str_,
    et: float | double[::1],
    fixref: str | np.str_,
    abcorr: str | np.str_,
    corloc: str | np.str_,
    obsrvr: str | np.str_,
    refvec: np.ndarray,
    rolstp: float,
    ncuts: int,
    schstp: float,
    soltol: float,
    maxn: int,
    ) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """
    Find terminator points on a target body. The caller specifies
    half-planes, bounded by the illumination source center-target center
    vector, in which to search for terminator points.

    The terminator can be either umbral or penumbral. The umbral
    terminator is the boundary of the region on the target surface
    where no light from the source is visible. The penumbral
    terminator is the boundary of the region on the target surface
    where none of the light from the source is blocked by the target
    itself.

    The surface of the target body may be represented either by a
    triaxial ellipsoid or by topographic data.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/termpt_c.html

    :param method: Computation method.
    :param ilusrc: Illumination source.
    :param target: Name of target body.
    :param et: Epoch in ephemeris seconds past J2000 TDB.
    :param fixref: Body-fixed, body-centered target body frame.
    :param abcorr: Aberration correction.
    :param corloc: Aberration correction locus.
    :param obsrvr: Name of observing body.
    :param refvec: Reference vector for cutting half-planes.
    :param rolstp: Roll angular step for cutting half-planes.
    :param ncuts: Number of cutting half-planes.
    :param schstp: Angular step size for searching.
    :param soltol: Solution convergence tolerance.
    :param maxn: Maximum number of entries in output arrays.
    :return: 
        Counts of terminator points corresponding to cuts, 
        Terminator points in km, 
        Times associated with terminator points in seconds, 
        Terminator vectors emanating from the observer in km
    """
    if is_scalar(et):
        return termpt_s(method, ilusrc, target, et, fixref, abcorr, corloc, obsrvr, refvec, rolstp, ncuts, schstp, soltol, maxn)
    else:
        return termpt_v(method, ilusrc, target, et, fixref, abcorr, corloc, obsrvr, refvec, rolstp, ncuts, schstp, soltol, maxn)


def timout_s(
    double et,
    const char* pictur
    ) -> str:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.timout`

    This vectorized routine converts an input epoch represented in TDB seconds
    past the TDB epoch of J2000 to a character string formatted to
    the specifications of a user's format picture.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/timout_c.html

    :param et: An epoch in seconds past the ephemeris epoch J2000.
    :param pictur: A format specification for the output string.
    :return: A string representation of the input epoch.
    """
    # initialize c variables
    cdef double c_et = et
    cdef const char* c_pictur = pictur
    cdef char[TIMELEN] c_buffer
    timout_c(
        c_et,
        c_pictur,
        TIMELEN,
        &c_buffer[0]
    )
    check_for_spice_error()
    return PyUnicode_DecodeUTF8(c_buffer, strlen(c_buffer), "strict")


@boundscheck(False)
@wraparound(False)
def timout_v(
    ets: Double_N,
    const char* pictur
    ) -> String_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.timout`

    This routine converts an input epoch represented in TDB seconds
    past the TDB epoch of J2000 to a character string formatted to
    the specifications of a user's format picture.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/timout_c.html

    :param ets: Epochs in seconds past the ephemeris epoch J2000.
    :param pictur: A format specification for the output string.
    :return: A string representation of the input epoch.
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef const char* c_pictur = pictur
    # initialize output arrays
    cdef np.ndarray[np.uint8_t, ndim=2, mode='c'] p_outputs = np.zeros((n, TIMELEN), dtype=np.uint8, order='C')
    cdef np.uint8_t[:, ::1] c_outputs = p_outputs
    with nogil:
        for i in range(n):
            timout_c(
                c_ets[i],
                c_pictur,
                TIMELEN,
                <char*> &c_outputs[i, 0]
            )
    check_for_spice_error()
    # return values
    py_outputs = _c_string_rows_to_unicode(p_outputs)
    return py_outputs


def timout(
    et: float | float[::1],
    pictur: str | np.str_
    ) -> str | String_N:
    """
    This vectorized routine converts an input epoch represented in TDB seconds
    past the TDB epoch of J2000 to a character string formatted to
    the specifications of a user's format picture.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/timout_c.html

    :param et: An epoch in seconds past the ephemeris epoch J2000.
    :param pictur: A format specification for the output string.
    :return: A string representation of the input epoch.
    """
    if is_scalar(et):
        return timout_s(et, pictur)
    else:
        return timout_v(et, pictur)


def trgsep_s(
    double et,
    const char* targ1,
    const char* shape1,
    const char* frame1,
    const char* targ2,
    const char* shape2,
    const char* frame2,
    const char* obsrvr,
    const char* abcorr
    ) -> float:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.trgsep`

    Compute the angular separation in radians between two spherical
    or point objects.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/trgsep_c.html

    :param et: Ephemeris seconds past J2000 TDB.
    :param targ1: First target body name.
    :param shape1: First target body shape.
    :param frame1: Reference frame of first target (UNUSED).
    :param targ2: Second target body name.
    :param shape2: First target body shape.
    :param frame2: Reference frame of second target (UNUSED).
    :param obsrvr: Observing body name.
    :param abcorr: Aberration corrections flag.
    :return: angular separation in radians.
    """
    cdef double c_angsep = 0.0
    cdef double c_et = et
    cdef const char* c_targ1   = targ1
    cdef const char* c_shape1  = shape1
    cdef const char* c_frame1  = frame1
    cdef const char* c_targ2   = targ2
    cdef const char* c_shape2  = shape2
    cdef const char* c_frame2  = frame2
    cdef const char* c_obsrvr  = obsrvr
    cdef const char* c_abcorr  = abcorr
    c_angsep = trgsep_c(
        c_et,
        c_targ1,
        c_shape1,
        c_frame1,
        c_targ2,
        c_shape2,
        c_frame2,
        c_obsrvr,
        c_abcorr
    )
    check_for_spice_error()
    return c_angsep


@boundscheck(False)
@wraparound(False)
def trgsep_v(
    ets: Double_N,
    const char* targ1,
    const char* shape1,
    const char* frame1,
    const char* targ2,
    const char* shape2,
    const char* frame2,
    const char* obsrvr,
    const char* abcorr
    ) -> Double_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.trgsep`

    Compute the angular separation in radians between two spherical
    or point objects.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/trgsep_c.html

    :param ets: Ephemeris seconds past J2000 TDB.
    :param targ1: First target body name.
    :param shape1: First target body shape.
    :param frame1: Reference frame of first target (UNUSED).
    :param targ2: Second target body name.
    :param shape2: First target body shape.
    :param frame2: Reference frame of second target (UNUSED).
    :param obsrvr: Observing body name.
    :param abcorr: Aberration corrections flag.
    :return: angular separation in radians.
    """
    cdef const np.double_t[::1] c_ets = _as_double_array(ets, 1)
    cdef Py_ssize_t i, n = c_ets.shape[0]
    cdef const char* c_targ1   = targ1
    cdef const char* c_shape1  = shape1
    cdef const char* c_frame1  = frame1
    cdef const char* c_targ2   = targ2
    cdef const char* c_shape2  = shape2
    cdef const char* c_frame2  = frame2
    cdef const char* c_obsrvr  = obsrvr
    cdef const char* c_abcorr  = abcorr
    # initialize output
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_angseps = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_angseps = p_angseps
    with nogil:
        for i in range(n):
            c_angseps[i] = trgsep_c(
                c_ets[i],
                c_targ1,
                c_shape1,
                c_frame1,
                c_targ2,
                c_shape2,
                c_frame2,
                c_obsrvr,
                c_abcorr
            )
    check_for_spice_error()
    return p_angseps


def trgsep(
    et: float | float[::1],
    targ1:  str | np.str_,
    shape1: str | np.str_,
    frame1: str | np.str_,
    targ2:  str | np.str_,
    shape2: str | np.str_,
    frame2: str | np.str_,
    obsrvr: str | np.str_,
    abcorr: str | np.str_
    ) -> float:
    """
    Compute the angular separation in radians between two spherical
    or point objects.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/trgsep_c.html

    :param et: Ephemeris seconds past J2000 TDB.
    :param targ1: First target body name.
    :param shape1: First target body shape.
    :param frame1: Reference frame of first target (UNUSED).
    :param targ2: Second target body name.
    :param shape2: First target body shape.
    :param frame2: Reference frame of second target (UNUSED).
    :param obsrvr: Observing body name.
    :param abcorr: Aberration corrections flag.
    :return: angular separation in radians.
    """
    if is_scalar(et):
        return trgsep_s(et, targ1, shape1, frame1, targ2, shape2, frame2, obsrvr, abcorr)
    else:
        return trgsep_v(et, targ1, shape1, frame1, targ2, shape2, frame2, obsrvr, abcorr)


def twopi() -> float:
    """
    Return twice the value of pi
    (the ratio of the circumference of a circle to its diameter).

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/twopi_c.html

    :return: Twice the value of pi.
    """
    return twopi_c()


def tyear() -> float:
    """
    Return the number of seconds in a tropical year.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/tyear_c.html

    :return: The number of seconds in a tropical year.
    """
    return tyear_c()

# U


def unitim_s(
        double epoch,
        const char* insys,
        const char* outsys,
    ) -> float:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.unitim`

    Transform time from one uniform scale to another.  The uniform
    time scales are TAI, TDT, TDB, ET, JED, JDTDB, JDTDT.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/unitim_c.html

    :param epoch: An epoch to be converted.
    :param insys: The time scale associated with the input epoch.
    :param outsys: The time scale associated with the function value.
    :return:
            The float in outsys that is equivalent
            to the epoch on the insys time scale.
    """
    cdef double c_unitim = 0.0
    cdef double c_epoch = epoch
    cdef const char* c_insys = insys
    cdef const char* c_outsys = outsys
    c_unitim = unitim_c(
        c_epoch,
        c_insys,
        c_outsys
    )
    check_for_spice_error()
    return c_unitim


@boundscheck(False)
@wraparound(False)
def unitim_v(
        epochs: Double_N,
        insys: str | np.str_,
        outsys: str | np.str_,
    ) -> Double_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.unitim`

    Transform time from one uniform scale to another.  The uniform
    time scales are TAI, TDT, TDB, ET, JED, JDTDB, JDTDT.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/unitim_c.html

    :param epochs: Epochs to be converted.
    :param insys: The time scale associated with the input epoch.
    :param outsys: The time scale associated with the function value.
    :return:
            The float in outsys that is equivalent
            to the epoch on the insys time scale.
    """
    cdef const np.double_t[::1] c_epochs = _as_double_array(epochs, 1)
    cdef Py_ssize_t i, n = c_epochs.shape[0]
    cdef const char* c_insys = insys
    cdef const char* c_outsys = outsys
    # initialize output
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_unitims = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_unitims = p_unitims
    # perform the actual call
    with nogil:
        for i in range(n):
            c_unitims[i] = unitim_c(
                c_epochs[i],
                c_insys,
                c_outsys
            )
    check_for_spice_error()
    return p_unitims


def unitim(
        epoch: float | float[::1],
        insys: str | np.str_,
        outsys: str | np.str_,
    ) -> float | Double_N:
    """
    Transform time from one uniform scale to another.  The uniform
    time scales are TAI, TDT, TDB, ET, JED, JDTDB, JDTDT.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/unitim_c.html

    :param epoch: An epoch to be converted.
    :param insys: The time scale associated with the input epoch.
    :param outsys: The time scale associated with the function value.
    :return:
            The float in outsys that is equivalent
            to the epoch on the insys time scale.
    """
    if is_scalar(epoch):
        return unitim_s(epoch, insys, outsys)
    else:
        return unitim_v(epoch, insys, outsys)


def unload(str filename) -> None:
    """
    Unload a SPICE kernel.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/unload_c.html

    :param filename: The name of a kernel to unload.
    """
    cdef const char* c_file = filename
    unload_c(c_file)
    check_for_spice_error()


def utc2et_s(const char* utcstr)-> float:
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.utc2et`

    Convert an input time from Calendar or Julian Date format, UTC,
    to ephemeris seconds past J2000.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/utc2et_c.html

    :param utcstr: Input time string, UTC.
    :return: Output epoch, ephemeris seconds past J2000.
    """
    cdef double c_et = 0.0
    utc2et_c(
        utcstr,
        &c_et
    )
    check_for_spice_error()
    return c_et


@boundscheck(False)
@wraparound(False)
def utc2et_v(
    np.ndarray utcstr
    ) -> Double_N:
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.utc2et`

    Convert an input time from Calendar or Julian Date format, UTC,
    to ephemeris seconds past J2000.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/utc2et_c.html

    :param utcstr: Input time strings, UTC.
    :return: Output epochs, ephemeris seconds past J2000.
    """
    if utcstr.ndim != 1:
        raise ValueError(f'in utc2et_v, utcstr had ndim {utcstr.ndim}, expected a 1-D array of strings')
    cdef Py_ssize_t i, n = utcstr.shape[0]
    # initialize output
    cdef np.ndarray[np.double_t, ndim=1, mode='c'] p_ets = np.empty(n, dtype=np.double, order='C')
    cdef np.double_t[::1] c_ets = p_ets
    # one null-terminated row per string, owned by the buffer
    cdef const unsigned char[:, ::1] c_rows = _c_string_rows(utcstr)
    with nogil:
        for i in range(n):
            utc2et_c(
                <const char*> &c_rows[i, 0],
                &c_ets[i]
            )
    check_for_spice_error()
    return p_ets


def utc2et(utcstr: str | String_N)-> float | Double_N:
    """
    Convert an input time from Calendar or Julian Date format, UTC,
    to ephemeris seconds past J2000.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/utc2et_c.html

    :param utcstr: Input time string, UTC.
    :return: Output epoch, ephemeris seconds past J2000.
    """
    s = scalar_string(utcstr)
    if s is not None:
        return utc2et_s(s)
    else:
        return utc2et_v(utcstr)


#X 


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=1, mode='c'] xfmsta_s(
    input_state: State, 
    const char* input_coord_sys,
    const char* output_coord_sys,
    const char* body,
    ):
    """
    Scalar version of :py:meth:`~spiceypy.cyice.cyice.xfmsta`

    Transform a state between coordinate systems.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/xfmsta_c.html

    :param input_state: Input state.
    :param input_coord_sys: Current (input) coordinate system.
    :param output_coord_sys: Desired (output) coordinate system.
    :param body:
                Name or NAIF ID of body with which coordinates
                are associated (if applicable).
    :return: Converted output state
    """
    # initialize c variables
    cdef const np.double_t[::1] c_input_state = _as_double_array(input_state, 1)
    if c_input_state.shape[0] != 6:
        raise ValueError(f'in xfmsta_s, state vector had shape {c_input_state.shape[0]}, not 6 as expected')
    # initialize output
    cdef np.ndarray[np.double_t, ndim=1, mode="c"] p_state = np.empty(6, dtype=np.double, order='C')
    cdef np.double_t[::1] c_state = p_state
    xfmsta_c(
        &c_input_state[0],
        input_coord_sys,
        output_coord_sys,
        body,
        &c_state[0]    
    )
    check_for_spice_error()
    return p_state


@boundscheck(False)
@wraparound(False)
cpdef np.ndarray[np.double_t, ndim=2, mode='c'] xfmsta_v(
    input_state: State_N, 
    const char* input_coord_sys,
    const char* output_coord_sys,
    const char* body,
    ):
    """
    Vectorized version of :py:meth:`~spiceypy.cyice.cyice.xfmsta`

    Transform a state between coordinate systems.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/xfmsta_c.html

    :param input_state: Input states.
    :param input_coord_sys: Current (input) coordinate system.
    :param output_coord_sys: Desired (output) coordinate system.
    :param body:
                Name or NAIF ID of body with which coordinates
                are associated (if applicable).
    :return: Converted output states
    """
    # initialize c variables
    cdef const np.double_t[:, ::1] c_input_state = _as_double_array(input_state, 2)
    if c_input_state.shape[1] != 6:
        raise ValueError(f'in xfmsta_v, state vector had shape {c_input_state.shape[1]}, not 6 as expected')
    cdef Py_ssize_t i, n = c_input_state.shape[0]
    # initialize output
    cdef np.ndarray[np.double_t, ndim=2, mode="c"] p_states = np.empty((n,6), dtype=np.double, order='C')
    cdef np.double_t[:, ::1] c_states = p_states
    # pointer to element
    with nogil:
        for i in range(n):
            xfmsta_c(
                &c_input_state[i, 0],
                input_coord_sys,
                output_coord_sys,
                body,
                &c_states[i, 0]
            )
    check_for_spice_error()
    return p_states


def xfmsta(
    input_state: State | State_N,
    input_coord_sys: str | np.str_,
    output_coord_sys: str | np.str_,
    body:   str | np.str_
    ) -> State | State_N:
    """
    Transform a state between coordinate systems.

    https://naif.jpl.nasa.gov/pub/naif/misc/toolkit_docs_N0067/C/cspice/xfmsta_c.html

    :param input_state: Input state or states.
    :param input_coord_sys: Current (input) coordinate system.
    :param output_coord_sys: Desired (output) coordinate system.
    :param body:
                Name or NAIF ID of body with which coordinates
                are associated (if applicable).
    :return: Converted output state
    """
    cdef Py_ssize_t ndim = _ndim(input_state)
    if ndim == 1:
        return xfmsta_s(input_state, input_coord_sys, output_coord_sys, body)
    elif ndim == 2:
        return xfmsta_v(input_state, input_coord_sys, output_coord_sys, body)
    else:
        raise RuntimeError(f'xfmsta provided wrong shape for state: {ndim}')
