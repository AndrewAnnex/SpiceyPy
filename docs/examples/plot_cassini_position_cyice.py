"""
Cassini Position Example, with cyice
====================================

The :doc:`plot_cassini_position` example again, using the compiled
:doc:`cyice </cyice>` functions in place of their ctypes counterparts, and
array operations in place of Python loops. Where cyice isn't available
(spiceypy releases whose Pyodide wheel predates it), the example falls back to
the ctypes functions, so it runs either way.

Introduces :py:func:`~spiceypy.cyice.cyice.furnsh`,
:py:func:`~spiceypy.cyice.cyice.str2et`, :py:func:`~spiceypy.cyice.cyice.spkpos`
and :py:func:`~spiceypy.cyice.cyice.et2utc`.
"""

# %%
# Setup
# -----
# cyice ships inside the spiceypy package, so there is nothing extra to install.
# ``sp`` is cyice when it imports, and the ctypes functions otherwise; both
# take the same arguments. cyice has no :py:func:`~spiceypy.spiceypy.tkvrsn`,
# :py:func:`~spiceypy.spiceypy.ktotal` or :py:func:`~spiceypy.spiceypy.kclear`
# yet, so those come from ``spice``: both share one copy of CSPICE, and so one
# kernel pool.

import numpy as np
import matplotlib

matplotlib.use("AGG")
import matplotlib.pyplot as plt
from pyscript import display
import spiceypy as spice

try:
    from spiceypy import cyice
except ImportError:
    cyice = None
sp = cyice if cyice is not None else spice
backend = "cyice" if cyice is not None else "ctypes"

print(f'SpiceyPy for {spice.tkvrsn("TOOLKIT")} ready! using the {backend} functions')

# %%
# Load the kernels
# ----------------
# The same kernels as the :doc:`plot_cassini_position` example; see there for
# where to download them to run this outside the browser. The kernels with
# ``_s`` postfixes are subset from the NAIF hosted versions to make this page
# load faster. :py:func:`~spiceypy.cyice.cyice.furnsh` takes one path at a
# time, so load them one by one.

kernels = [
    "cassini_position/lsk/naif0008.tls",
    "cassini_position/sclk/cas00084.tsc",
    "cassini_position/pck/cpck05Mar2004.tpc",
    "cassini_position/fk/cas_v37.tf",
    "cassini_position/ik/cas_iss_v09.ti",
    "cassini_position/spk/020514_SE_SAT105_s.bsp",
    "cassini_position/spk/981005_PLTEPH-DE405S_s.bsp",
    "cassini_position/spk/030201AP_SK_SM546_T45_s.bsp",
]
for kernel in kernels:
    cyice.furnsh(kernel)
print(f'Loaded {spice.ktotal("ALL")} kernels')

# %%
# Pick the times
# --------------
# :py:func:`~spiceypy.cyice.cyice.str2et` converts a NumPy array of date
# strings in one call. :py:func:`numpy.linspace` then makes the 4000 evenly
# spaced times without a Python loop; ``endpoint=False`` matches the original
# example, which stops one step short of the end date.

etOne, etTwo = sp.str2et(np.array(["Jun 20, 2004", "Dec 1, 2005"]))
print(f"ET One: {etOne}, ET Two: {etTwo}")

step = 4000
times = np.linspace(etOne, etTwo, step, endpoint=False)

# check first few times:
print(times[0:3].tolist())

# %%
# Get the positions
# -----------------
# Given an array of times, :py:func:`~spiceypy.cyice.cyice.spkpos` loops over
# them in compiled code and returns all 4000 positions and light times at once.

positions, lightTimes = sp.spkpos(
    "Cassini", times, "J2000", "NONE", "SATURN BARYCENTER"
)

# Positions is a Nx3 array of XYZ positions
print("Positions: ")
print(positions[0])

# Light times is a N vector of time
print("Light Times: ")
print(lightTimes[0])

# %%
# Compare with the ctypes functions
# ---------------------------------
# The same positions come back from :py:func:`~spiceypy.spiceypy.spkpos`;
# cyice just skips the per-call ctypes overhead.

import time

if cyice is None:
    print("cyice isn't available in this spiceypy, so there is nothing to compare")
else:
    start = time.perf_counter()
    ctypes_positions, _ = spice.spkpos(
        "Cassini", times, "J2000", "NONE", "SATURN BARYCENTER"
    )
    ctypes_seconds = time.perf_counter() - start
    start = time.perf_counter()
    cyice.spkpos("Cassini", times, "J2000", "NONE", "SATURN BARYCENTER")
    cyice_seconds = time.perf_counter() - start
    print(f"positions match: {np.allclose(positions, ctypes_positions)}")
    print(
        f"spiceypy.spkpos: {ctypes_seconds:.3f} s, cyice.spkpos: {cyice_seconds:.3f} s"
    )

# %%
# Plot the positions
# ------------------
# matplotlib's 3D plotting takes the x, y and z columns, so unpack the
# transposed array straight into ``ax.plot``.
# :py:func:`~spiceypy.cyice.cyice.et2utc` converts the first and last times for
# the title in one call.

fig = plt.figure(figsize=(9, 9))
ax = fig.add_subplot(111, projection="3d")
ax.plot(*positions.T)
first, last = sp.et2utc(np.array([times[0], times[-1]]), "C", 0)
plt.title(f"SpiceyPy Cassini Position Example ({backend})\n{first} to {last} UTC")
display(fig, target="mpl_cassini_cyice", append=False)
spice.kclear()  # tidy the kernel pool
